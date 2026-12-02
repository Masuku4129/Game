extends RefCounted
## Ловушки на мелкую дичь: силок (петля, заяц / глухарь / белка) и кулёма (бревно-давилка, заяц / лиса).
## Работают по игровому времени (structures._step → step): раз в игровой час бросок на улов.
## Шанс зависит от: вида места (густота леса), числа зверей вокруг (и «выбитости» участка недавними уловами),
## приманки (у каждой своя дичь), запаха человека (первые часы после установки; лапник перебивает запах),
## костра рядом, времени суток и погоды. Без приманки силок ловит втрое реже, кулёма почти не ловит.
## Добычу не уносят сразу, но через 8 ч её может утащить лиса; добыча портится (возраст идёт в preserve.gd).
## Состояние ловушки лежит в записи постройки: set, caught, prey, bait, bait_t, since, masked, caught_t, t_set
## (сохраняются через structures._SKEEP). Журнал уловов участка — camp.trap_log (сохраняется в «camp»).

const IT = preload("res://scripts/items.gd")

const BASE := 0.04            # шанс за час при идеальных условиях, на вид дичи
const BAIT_LIFE := {"berry": 20.0, "rosehip": 20.0, "cedar_nut": 24.0, "mushroom": 16.0, "meat_raw": 14.0, "fish_raw": 12.0, "spoiled": 30.0}
## Приманка → множители по дичи. Нет вида в таблице — 0,1.
const BAIT := {
	"berry": {"hare": 1.2, "capercaillie": 1.5, "squirrel": 1.0, "fox": 0.3},
	"rosehip": {"hare": 1.2, "capercaillie": 1.3, "squirrel": 0.8, "fox": 0.2},
	"cedar_nut": {"hare": 0.6, "capercaillie": 1.2, "squirrel": 2.0, "fox": 0.1},
	"mushroom": {"hare": 1.0, "capercaillie": 0.6, "squirrel": 1.6, "fox": 0.1},
	"meat_raw": {"hare": 0.1, "capercaillie": 0.1, "squirrel": 0.1, "fox": 2.0},
	"fish_raw": {"hare": 0.1, "capercaillie": 0.1, "squirrel": 0.1, "fox": 1.8},
	"spoiled": {"hare": 0.0, "capercaillie": 0.0, "squirrel": 0.0, "fox": 3.0},
}
## Тип ловушки → множители дичи (0 — не ловит).
const KIND := {
	"snare": {"hare": 1.0, "capercaillie": 0.9, "squirrel": 0.8, "fox": 0.0},
	"deadfall": {"hare": 0.8, "capercaillie": 0.4, "squirrel": 0.0, "fox": 1.0},
}
const NO_BAIT := {"snare": 0.45, "deadfall": 0.08}
const PREY := ["hare", "capercaillie", "squirrel", "fox"]
const RU := {"hare": "заяц", "capercaillie": "глухарь", "squirrel": "белка", "fox": "лиса"}
const YIELD := {"hare": {"carcass_small": 1}, "capercaillie": {"carcass_small": 1}, "squirrel": {"meat_raw": 1}, "fox": {"carcass_small": 1, "hide": 1}}
const TYPES := ["snare", "deadfall"]
const STEAL_AFTER := 8.0      # ч: после этого добычу может утащить лиса
const LOG_KEEP := 24.0        # ч: «выбитость» участка от свежих уловов
const LOG_R := 70.0           # м

var main: Node3D
var camp: Node3D
var force_p := -1.0           # тесты: общий шанс за час вместо расчётного (−1 — выключено)

func is_trap(s: Dictionary) -> bool:
	return String(s["type"]) in TYPES

## Состояние новой ловушки (structures.place).
func init_state(s: Dictionary) -> void:
	s["set"] = true
	s["caught"] = false
	s["prey"] = ""
	s["bait"] = ""
	s["bait_t"] = 0.0
	s["since"] = 0.0
	s["masked"] = false
	s["caught_t"] = 0.0
	s["t_set"] = 0.0

func _abs_h() -> float:
	return float(main.t_hours) + float(main.day_count) * 24.0

# ---------- вид места и шансы ----------

## Пригодность места для дичи: 0..1 (густота леса).
func site(prey: String, x: float, z: float) -> float:
	var fd: float = main.forest_density(x, z)
	match prey:
		"hare":
			var w := clampf(1.15 - absf(fd - 0.4) * 1.8, 0.1, 1.0)
			if float(main.weather.snow) > 0.3:
				w = minf(1.0, w * 1.25)   # зимой заяц ходит по набитым тропам
			return w
		"capercaillie":
			return clampf((fd - 0.35) * 2.0, 0.05, 1.0)
		"squirrel":
			return clampf((fd - 0.5) * 2.4, 0.0, 1.0)
	return 0.7

func _activity(prey: String, h: float) -> float:
	match prey:
		"hare":
			return 1.3 if (h < 7.0 or h >= 18.0) else 0.7
		"capercaillie":
			return 1.4 if (h >= 5.0 and h < 10.0) else (1.2 if (h >= 17.0 and h < 21.0) else 0.5)
		"squirrel":
			return 1.2 if (h >= 8.0 and h < 16.0) else 0.1
	return 1.2 if (h < 6.0 or h >= 19.0) else 0.6

## Сколько зверей вида живёт в 70 м (0 — никого).
func nearby(prey: String, p: Vector3) -> int:
	var n := 0
	if main.animals == null:
		return 0
	for a in main.animals.list:
		if not is_instance_valid(a) or a.kind != prey or bool(a.dead):
			continue
		if Vector2(a.position.x - p.x, a.position.z - p.z).length() < LOG_R:
			n += 1
	return n

## Недавние уловы в 70 м от p.
func recent_catches(p: Vector3) -> int:
	var n := 0
	var now := _abs_h()
	for e: Array in camp.trap_log:
		if now - float(e[2]) < LOG_KEEP and Vector2(float(e[0]) - p.x, float(e[1]) - p.z).length() < LOG_R:
			n += 1
	return n

func human_scent(s: Dictionary) -> float:
	var k := clampf(0.35 + float(s.get("since", 0.0)) / 3.0 * 0.65, 0.35, 1.0)
	if bool(s.get("masked", false)):
		k = maxf(k, 0.85)
	return k

func _fire_near(p: Vector3) -> bool:
	for o: Dictionary in camp.list:
		if String(o["type"]) in camp.FIRE_TYPES and bool(o.get("lit", false)) \
				and Vector2(float(o["pos"].x) - p.x, float(o["pos"].z) - p.z).length() < 15.0:
			return true
	return false

## Веса дичи для ловушки s (до общего множителя): {вид: вес}.
func weights(s: Dictionary) -> Dictionary:
	var type := String(s["type"])
	var p: Vector3 = s["pos"]
	var bait := String(s.get("bait", ""))
	var out := {}
	var spread := 1.0 / (1.0 + 0.8 * float(recent_catches(p)))
	var env := 1.0
	if float(main.weather.precip) > 0.5:
		env *= 0.5
	if float(main.weather.wind) > 0.7:
		env *= 0.8
	if _fire_near(p):
		env *= 0.25
	env *= human_scent(s)
	for k: String in PREY:
		var kk: float = float(KIND[type].get(k, 0.0))
		if kk <= 0.0:
			continue
		var bm: float = float(NO_BAIT[type]) if bait == "" else float(BAIT[bait].get(k, 0.1))
		if bm <= 0.0:
			continue
		var pop := clampf(float(nearby(k, p)) / 2.0, 0.12, 1.0)
		if main.get("feet") != null:
			pop = minf(1.0, pop * float(main.feet.trail_boost(p, k)))   # прочитанный свежий след рядом
		out[k] = BASE * kk * bm * site(k, p.x, p.z) * pop * _activity(k, float(main.t_hours)) * spread * env
	return out

## Шанс улова за игровой час.
func hourly(s: Dictionary) -> float:
	var t := 0.0
	for v in weights(s).values():
		t += float(v)
	return minf(t, 0.3)

## Краткая оценка места для игрока: «хорошее» / «среднее» / «плохое».
func site_quality(s: Dictionary) -> String:
	var p: Vector3 = s["pos"]
	var best := 0.0
	for k: String in PREY:
		if float(KIND[String(s["type"])].get(k, 0.0)) > 0.0 and k != "fox":
			best = maxf(best, site(k, p.x, p.z) * clampf(float(nearby(k, p)) / 2.0, 0.12, 1.0))
	if best > 0.55:
		return "хорошее"
	if best > 0.25:
		return "среднее"
	return "глухое"

func bait_text(s: Dictionary) -> String:
	var b := String(s.get("bait", ""))
	if b == "":
		return "без приманки"
	return "%s (ещё %d ч)" % [IT.name_of(b).to_lower(), int(ceil(float(s.get("bait_t", 0.0))))]

func info_text(s: Dictionary) -> String:
	if bool(s.get("caught", false)):
		return "Добыча: %s" % RU.get(String(s.get("prey", "")), "зверь")
	if not bool(s.get("set", false)):
		return "Не взведён"
	var sc := human_scent(s)
	return "Место %s · %s · запах человека %s" % [site_quality(s), bait_text(s), "слабый" if sc > 0.8 else "сильный"]

# ---------- ход времени ----------

func step(s: Dictionary, dh: float) -> void:
	if bool(s.get("caught", false)):
		_carrion_step(s, dh)
		return
	if not bool(s.get("set", false)):
		return
	s["since"] = float(s.get("since", 0.0)) + dh
	var bait := String(s.get("bait", ""))
	if bait != "":
		s["bait_t"] = float(s.get("bait_t", 0.0)) - dh
		if float(s["bait_t"]) <= 0.0:
			s["bait"] = ""
			s["bait_t"] = 0.0
	var hp: Vector3 = main.hero.position
	if Vector2(hp.x - s["pos"].x, hp.z - s["pos"].z).length() < 12.0 and dh < 0.2:
		return   # на глазах у человека зверь не идёт
	s["t_set"] = float(s.get("t_set", 0.0)) + dh
	var guard := 0
	while float(s["t_set"]) >= 1.0 and guard < 48:
		guard += 1
		s["t_set"] = float(s["t_set"]) - 1.0
		if _hour(s):
			return

## Один игровой час: true — улов (или поломка), дальше не считать.
func _hour(s: Dictionary) -> bool:
	var type := String(s["type"])
	var bait := String(s.get("bait", ""))
	# хищник крадёт мясную приманку из силка, не попадаясь
	if type == "snare" and bait in ["meat_raw", "fish_raw", "spoiled"] and randf() < 0.04:
		s["bait"] = ""
		s["bait_t"] = 0.0
		return false
	var w := weights(s)
	var total := 0.0
	for v in w.values():
		total += float(v)
	total = minf(total, 0.3)
	if force_p >= 0.0:
		total = force_p
		if w.is_empty():
			w = {"hare": 1.0}
	if total <= 0.0 or randf() >= total:
		return false
	# выбор вида пропорционально весам
	var sum := 0.0
	for v in w.values():
		sum += float(v)
	var r := randf() * sum
	var prey := "hare"
	for k: String in w:
		r -= float(w[k])
		if r <= 0.0:
			prey = k
			break
	_caught(s, prey)
	return true

func _caught(s: Dictionary, prey: String) -> void:
	s["caught"] = true
	s["set"] = false
	s["prey"] = prey
	s["bait"] = ""
	s["bait_t"] = 0.0
	s["caught_t"] = 0.0
	s["masked"] = false
	var p: Vector3 = s["pos"]
	camp.trap_log.append([p.x, p.z, _abs_h(), prey])
	while camp.trap_log.size() > 40:
		camp.trap_log.pop_front()
	camp._refresh(s)
	var hp: Vector3 = main.hero.position
	if Vector2(hp.x - p.x, hp.z - p.z).length() < 30.0:
		main._say("%s сработал: %s" % ["Силок" if String(s["type"]) == "snare" else "Кулёма", RU.get(prey, "зверь")])

## Добыча в ловушке стареет; через 8 ч её может утащить лиса.
func _carrion_step(s: Dictionary, dh: float) -> void:
	s["caught_t"] = float(s.get("caught_t", 0.0)) + dh
	if float(s["caught_t"]) > STEAL_AFTER and randf() < 0.06 * dh:
		s["caught"] = false
		s["prey"] = ""
		s["dur"] = maxf(0.05, float(s["dur"]) - 0.1)
		camp._refresh(s)
		var hp: Vector3 = main.hero.position
		if Vector2(hp.x - s["pos"].x, hp.z - s["pos"].z).length() < 30.0:
			main._say("Добычу из ловушки утащили")

# ---------- действия игрока ----------

func take(s: Dictionary) -> void:
	if not bool(s.get("caught", false)):
		return
	var prey := String(s.get("prey", "hare"))
	var yield_: Dictionary = YIELD.get(prey, YIELD["hare"])
	for id: String in yield_:
		for i in int(yield_[id]):
			if not camp.can_carry(id):
				main._say("Короб полон")
				return
	var age := float(s.get("caught_t", 0.0))
	for id: String in yield_:
		camp.give(id, int(yield_[id]))
		if main.preserve != null and main.preserve.is_perishable(id):
			main.preserve.give_age(id, age)
	s["caught"] = false
	s["prey"] = ""
	s["set"] = false
	s["dur"] = maxf(0.05, float(s["dur"]) - 0.15)
	camp._refresh(s)
	main._say("В ловушке был %s" % RU.get(prey, "зверь"))

func rearm_cost(s: Dictionary) -> Dictionary:
	return {"fiber": 1} if String(s["type"]) == "snare" else {"twig": 2}

func arm(s: Dictionary) -> void:
	if bool(s.get("set", false)) or bool(s.get("caught", false)):
		return
	var cost := rearm_cost(s)
	if not camp.can_pay(cost):
		main._say("Нужно: " + ", ".join(Array(IT.shortage_text(cost))))
		return
	camp.pay(cost)
	s["set"] = true
	s["t_set"] = 0.0
	s["since"] = 0.0
	s["masked"] = false
	camp._refresh(s)
	main._say("%s взведён: запах человека выветрится за пару часов" % ("Силок" if String(s["type"]) == "snare" else "Кулёма"))

func set_bait(s: Dictionary, id: String) -> void:
	if not bool(s.get("set", false)) or not BAIT.has(id) or camp.count(id) <= 0:
		return
	if String(s.get("bait", "")) != "":
		unbait(s)
	camp.take(id, 1)
	s["bait"] = id
	s["bait_t"] = float(BAIT_LIFE.get(id, 16.0))
	s["since"] = minf(float(s.get("since", 0.0)), 0.5)   # вы снова наследили у ловушки
	main._say("Приманка: " + IT.name_of(id).to_lower())

func unbait(s: Dictionary) -> void:
	var b := String(s.get("bait", ""))
	if b == "":
		return
	if camp.can_carry(b):
		camp.give(b, 1)
	s["bait"] = ""
	s["bait_t"] = 0.0

func mask(s: Dictionary) -> void:
	if not bool(s.get("set", false)) or bool(s.get("masked", false)):
		return
	if camp.count("spruce_twigs") < 1:
		main._say("Нужен лапник: он перебивает запах человека")
		return
	camp.take("spruce_twigs", 1)
	s["masked"] = true
	main._say("Ловушка присыпана лапником")

## Строки панели «Приманка»: [[текст, можно, Callable]].
func panel_rows(s: Dictionary) -> Array:
	var rows: Array = []
	if not bool(s.get("set", false)):
		return rows
	for id: String in BAIT:
		var n: int = camp.count(id)
		var tgt := _prey_hint(s, id)
		rows.append(["%s ×%d — %s" % [IT.name_of(id), n, tgt], n > 0 and String(s.get("bait", "")) != id, func(): set_bait(s, id)])
	if String(s.get("bait", "")) != "":
		rows.append(["Снять приманку", true, func(): unbait(s)])
	rows.append(["Присыпать лапником (есть %d)" % camp.count("spruce_twigs"), not bool(s.get("masked", false)) and camp.count("spruce_twigs") > 0, func(): mask(s)])
	return rows

func _prey_hint(s: Dictionary, bait: String) -> String:
	var parts := PackedStringArray()
	for k: String in PREY:
		if float(KIND[String(s["type"])].get(k, 0.0)) > 0.0 and float(BAIT[bait].get(k, 0.1)) >= 1.0:
			parts.append(String(RU[k]))
	return ", ".join(parts) if not parts.is_empty() else "почти никого"
