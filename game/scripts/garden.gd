extends Node
## Огород (main.garden): постройка «Грядка» 2×1 м у избы или лагеря, посев семян, полив, рост по игровым дням,
## заморозок, засуха, зайцы и птицы ночью, урожай и семена на следующий год. Овощи портятся и лежат долго в погребе (preserve.gd).
##
## Состояние — в записи постройки s["bed"]: {crop, prog 0..1, water 0..1, dry (дней без воды подряд), thirst (всего),
## n (живых кустов из 6), dead ("" | "frost" | "drought" | "rot" | "eaten"), ripe_t (дней после спелости)}.
## Время считается по календарю игры (main.day_count, t_hours), а не по кадрам: сон, перемотка, достройка и загрузка
## проходят один и тот же путь — tick() берёт разницу с прошлым вызовом и считает её кусками по ≤0,5 ч (≈ раз в 19 с реального времени).
## Погода (weather.temp, frost, precip) берётся на момент куска; сон и «работу» ведёт skip(), чтобы ночной заморозок не пропустить.
## Растения — один общий меш на (культура, стадия, число кустов), кэшируется; на грядке один MeshInstance3D.
## Сохраняется в разделе «garden» (main.saver). Тест: tests/garden_test.gd.

const IT = preload("res://scripts/items.gd")

const PLANTS := 6            # кустов на грядке
const SIP := 0.4             # сколько воды даёт один глоток
const NIGHT_HOUR := 3.0      # когда ночью приходят зайцы и птицы
const MAX_CATCHUP := 200.0   # не считать больше часов за один раз

## days — игровых дней до спелости при тепле и воде; sow — с какой температуры можно сеять; tmin — ниже не растёт;
## kill — ниже этой температуры посев гибнет; yield — штук с целой грядки; seeds — семян с урожая; hold — дней стоит спелым до порчи;
## wild — вес при поиске дикого семени среди трав.
const CROPS := {
	"radish": {"name": "Редька", "seed": "seed_radish", "item": "radish", "days": 5.0, "sow": 2.0, "tmin": 1.0, "kill": -7.0, "yield": 4, "seeds": 2, "hold": 4.0, "wild": 0.28},
	"turnip": {"name": "Репа", "seed": "seed_turnip", "item": "turnip", "days": 8.0, "sow": 2.0, "tmin": 1.0, "kill": -8.0, "yield": 4, "seeds": 2, "hold": 8.0, "wild": 0.22},
	"onion": {"name": "Лук", "seed": "seed_onion", "item": "onion", "days": 9.0, "sow": 3.0, "tmin": 2.0, "kill": -4.0, "yield": 5, "seeds": 2, "hold": 9.0, "wild": 0.2},
	"carrot": {"name": "Морковь", "seed": "seed_carrot", "item": "carrot", "days": 10.0, "sow": 3.0, "tmin": 2.0, "kill": -6.0, "yield": 4, "seeds": 2, "hold": 8.0, "wild": 0.14},
	"pea": {"name": "Горох", "seed": "seed_pea", "item": "peas", "days": 9.0, "sow": 3.0, "tmin": 2.0, "kill": -4.0, "yield": 4, "seeds": 2, "hold": 5.0, "wild": 0.1},
	"cabbage": {"name": "Капуста", "seed": "seed_cabbage", "item": "cabbage", "days": 13.0, "sow": 3.0, "tmin": 2.0, "kill": -9.0, "yield": 3, "seeds": 2, "hold": 10.0, "wild": 0.06},
}
const ORDER := ["radish", "turnip", "onion", "carrot", "pea", "cabbage"]
const DEAD_TEXT := {"frost": "вымерзло", "drought": "засохло", "rot": "перезрело и сгнило", "eaten": "съели зайцы и птицы"}

var main: Node3D
var rng := RandomNumberGenerator.new()
var _last := -1.0        # календарное время прошлого расчёта, ч
var _night := -99999     # номер ночи, для которой уже были звери
var _meshes := {}        # "культура|стадия|n" → ArrayMesh

func _ready() -> void:
	rng.randomize()

static func crop_of_seed(id: String) -> String:
	for c: String in ORDER:
		if String(CROPS[c]["seed"]) == id:
			return c
	return ""

func now_hours() -> float:
	return float(main.day_count - 1) * 24.0 + float(main.t_hours)

## Грядки в мире.
func beds() -> Array:
	var out: Array = []
	if main == null or main.camp == null:
		return out
	for s: Dictionary in main.camp.list:
		if String(s["type"]) == "garden_bed":
			out.append(s)
	return out

func st(s: Dictionary) -> Dictionary:
	if not s.has("bed"):
		s["bed"] = {"crop": "", "prog": 0.0, "water": 0.0, "dry": 0.0, "thirst": 0.0, "n": PLANTS, "dead": "", "ripe_t": 0.0}
	return s["bed"]

## 0 пусто, 1 росток, 2 зелень, 3 спелость, 4 погибло (для меша и текста).
func stage_of(b: Dictionary) -> int:
	if String(b["crop"]) == "":
		return 0
	if String(b["dead"]) != "":
		return 4
	var p := float(b["prog"])
	if p >= 1.0:
		return 3
	if p >= 0.4:
		return 2
	if p >= 0.08:
		return 1
	return 0

func is_ripe(s: Dictionary) -> bool:
	return stage_of(st(s)) == 3

# ---------- время ----------

## Звать каждый кадр (structures._step): дёшево — считает только когда прошло ≥ 0,25 игрового часа.
func tick(_dh: float) -> void:
	if main == null or main.weather == null or main.camp == null:
		return
	var now := now_hours()
	if _last < 0.0 or now < _last - 0.001:
		_last = now
		_night = floori((now - NIGHT_HOUR) / 24.0)
		return
	var d := now - _last
	if d < 0.25:
		return
	_advance(minf(d, MAX_CATCHUP))
	_last = now

## Прожить d часов погоды сразу (сон, достройка): погода идёт по получасам, грядки считаются после каждого.
func skip(hours: float) -> void:
	var left := hours
	while left > 0.0:
		var dh := minf(0.5, left)
		main.weather.fast_forward(dh)
		left -= dh
		_force()

## Досчитать до «сейчас» без порога 0,25 ч.
func _force() -> void:
	if main == null or main.camp == null:
		return
	var now := now_hours()
	if _last < 0.0 or now < _last - 0.001:
		_last = now
		return
	if now - _last > 0.0:
		_advance(minf(now - _last, MAX_CATCHUP))
	_last = now

func _advance(d: float) -> void:
	var list := beds()
	var t := _last
	var left := d
	while left > 0.0:
		var h := minf(0.5, left)
		left -= h
		t += h
		if list.is_empty():
			continue
		var ni := floori((t - NIGHT_HOUR) / 24.0)
		if ni != _night:
			_night = ni
			_pests(list)
		_grow(list, h)

func _near_hero(s: Dictionary, r: float) -> bool:
	if main.hero == null:
		return false
	var hp: Vector3 = main.hero.position
	return Vector2(hp.x - s["pos"].x, hp.z - s["pos"].z).length() < r

func _say_near(s: Dictionary, msg: String) -> void:
	if _near_hero(s, 60.0):
		main._say(msg)

## Один кусок времени h часов для всех грядок: вода, заморозок, рост, перезревание.
func _grow(list: Array, h: float) -> void:
	var w = main.weather
	var temp := float(w.temp)
	var rain := float(w.precip) if temp > 0.5 else 0.0
	var evap := 0.010 * (0.4 + float(main.day_factor)) * clampf((temp + 5.0) / 18.0, 0.1, 1.3)
	for s: Dictionary in list:
		if s.has("bprog"):
			continue
		var b := st(s)
		var before := stage_of(b)
		var wet_before := float(b["water"]) > 0.25
		# вода: дождь поливает сам, солнце и ветер сушат
		var water := float(b["water"])
		if rain > 0.15:
			water += rain * 0.3 * h
		water = clampf(water - evap * h, 0.0, 1.0)
		b["water"] = water
		var crop := String(b["crop"])
		if crop != "" and String(b["dead"]) == "":
			var c: Dictionary = CROPS[crop]
			if temp < float(c["kill"]):
				_die(s, b, "frost")
			elif float(b["prog"]) < 1.0:
				var tk := clampf((temp - float(c["tmin"])) / 6.0, 0.0, 1.0)
				var wk := lerpf(0.3, 1.0, clampf(water / 0.15, 0.0, 1.0))
				b["prog"] = minf(1.0, float(b["prog"]) + h / 24.0 / float(c["days"]) * tk * wk)
				if water < 0.02:
					b["dry"] = float(b["dry"]) + h / 24.0
					b["thirst"] = float(b["thirst"]) + h / 24.0
					if float(b["dry"]) >= 3.0:
						_die(s, b, "drought")
				else:
					b["dry"] = maxf(0.0, float(b["dry"]) - h / 48.0)
				if float(b["prog"]) >= 1.0 and String(b["dead"]) == "":
					b["ripe_t"] = 0.0
					_say_near(s, "Созрело: %s" % String(c["name"]).to_lower())
			else:
				b["ripe_t"] = float(b["ripe_t"]) + h / 24.0
				if float(b["ripe_t"]) > float(c["hold"]):
					_die(s, b, "rot")
		if stage_of(b) != before or (float(b["water"]) > 0.25) != wet_before:
			refresh(s)

func _die(s: Dictionary, b: Dictionary, why: String) -> void:
	b["dead"] = why
	_say_near(s, "На грядке %s: %s" % [String(CROPS[String(b["crop"])]["name"]).to_lower(), DEAD_TEXT[why]])

## Ночью зайцы и птицы щиплют ростки; изгородь рядом и огонь защищают.
func _pests(list: Array) -> void:
	var w = main.weather
	if float(w.temp) < 0.0:
		return
	for s: Dictionary in list:
		if s.has("bprog"):
			continue
		var b := st(s)
		if String(b["crop"]) == "" or String(b["dead"]) != "" or float(b["prog"]) >= 0.5:
			continue
		var chance := 0.2 * (1.0 - 0.75 * fence_cover(s))
		if _fire_near(s):
			chance *= 0.5
		if rng.randf() >= chance:
			continue
		var lose := 1 + (1 if rng.randf() < 0.3 else 0)
		b["n"] = maxi(0, int(b["n"]) - lose)
		if int(b["n"]) <= 0:
			_die(s, b, "eaten")
		else:
			_say_near(s, "На грядке погрызли ростки")
		refresh(s)

## Доля защиты изгородью 0..1: два звена рядом закрывают грядку.
func fence_cover(s: Dictionary) -> float:
	var n := 0
	var p: Vector3 = s["pos"]
	for o: Dictionary in main.camp.list:
		if String(o["type"]) == "fence" and Vector2(o["pos"].x - p.x, o["pos"].z - p.z).length() < 4.0:
			n += 1
	return clampf(float(n) * 0.5, 0.0, 1.0)

func _fire_near(s: Dictionary) -> bool:
	var p: Vector3 = s["pos"]
	for o: Dictionary in main.camp.list:
		if bool(o.get("lit", false)) and Vector2(o["pos"].x - p.x, o["pos"].z - p.z).length() < 10.0:
			return true
	return false

# ---------- действия ----------

## Почему сюда сейчас нельзя сеять семена культуры crop ("" — можно).
func sow_block(s: Dictionary, crop: String) -> String:
	if s.has("bprog"):
		return "Грядка ещё не достроена"
	var b := st(s)
	if String(b["crop"]) != "":
		return "На грядке уже растёт" if String(b["dead"]) == "" else "Сначала уберите погибшее"
	var w = main.weather
	if int(w.season_index()) == 1:
		return "Зимой земля промёрзла"
	var p: Vector3 = s["pos"]
	if float(w.snow) > 0.15 or (main.feet != null and main.feet.snow_depth(p.x, p.z) > 0.12):
		return "Под снегом сеять нельзя"
	var c: Dictionary = CROPS[crop]
	if float(w.temp) < float(c["sow"]):
		return "Холодно для посева: нужно от %d °C" % int(c["sow"])
	return ""

func sow(s: Dictionary, crop: String) -> bool:
	var why := sow_block(s, crop)
	if why != "":
		main._say(why)
		return false
	var c: Dictionary = CROPS[crop]
	if not main.camp.take(String(c["seed"]), 1):
		main._say("Нет семян: %s" % String(IT.name_of(String(c["seed"]))).to_lower())
		return false
	var b := st(s)
	b["crop"] = crop
	b["prog"] = 0.0
	b["dry"] = 0.0
	b["thirst"] = 0.0
	b["n"] = PLANTS
	b["dead"] = ""
	b["ripe_t"] = 0.0
	if not bool(main.get("creative_mode")):
		main.stamina = maxf(0.0, float(main.stamina) - 0.03)
	main._say("Посеяно: %s. Поливайте, если нет дождя" % String(c["name"]).to_lower())
	refresh(s)
	return true

func _water_source_near() -> bool:
	var hp: Vector3 = main.hero.position
	if main.near_water(hp):
		return true
	for o: Dictionary in main.camp.list:
		if String(o["type"]) == "well" and not o.has("bprog") and String(o.get("stage", "")) != "site" and Vector2(o["pos"].x - hp.x, o["pos"].z - hp.z).length() < 5.0:
			return true
	return false

func can_water(s: Dictionary) -> bool:
	var b := st(s)
	return String(b["crop"]) != "" and String(b["dead"]) == "" and float(b["prog"]) < 1.0 and float(b["water"]) < 0.9

func water_bed(s: Dictionary) -> bool:
	var b := st(s)
	if String(b["crop"]) == "" or String(b["dead"]) != "":
		main._say("Поливать нечего")
		return false
	if float(b["water"]) >= 0.9:
		main._say("Земля и так мокрая")
		return false
	if int(main.inv.get("water", 0)) > 0 or bool(main.get("creative_mode")):
		main.camp.take("water", 1)
	elif _water_source_near():
		main.stamina = maxf(0.0, float(main.stamina) - 0.025) if not bool(main.get("creative_mode")) else float(main.stamina)
	else:
		main._say("Нужна вода: глоток из кувшина или вода рядом")
		return false
	b["water"] = minf(1.0, float(b["water"]) + SIP)
	main._say("Полито: земля %d%%" % int(float(b["water"]) * 100.0))
	refresh(s)
	return true

## Отдать вещи: в короб, что не влезло — на землю у грядки.
func _hand(id: String, n: int, pos: Vector3) -> int:
	var dropped := 0
	var hunt = main.get("hunt")
	for i in n:
		if main.camp.can_carry(id):
			main.camp.give(id, 1)
		elif hunt != null and hunt.has_method("drop_item"):
			hunt.drop_item(id, pos + Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.3, 0.3)))
			dropped += 1
	return dropped

## Сколько штук даст грядка сейчас.
func yield_of(b: Dictionary) -> int:
	var c: Dictionary = CROPS[String(b["crop"])]
	var q := clampf(1.0 - float(b["thirst"]) * 0.12, 0.5, 1.0)
	return maxi(1, roundi(float(c["yield"]) * float(b["n"]) / float(PLANTS) * q))

func seeds_of(b: Dictionary) -> int:
	var c: Dictionary = CROPS[String(b["crop"])]
	var q := clampf(1.0 - float(b["thirst"]) * 0.12, 0.5, 1.0)
	return int(c["seeds"]) if (q > 0.7 and int(b["n"]) >= 3) else 1

func harvest(s: Dictionary) -> bool:
	var b := st(s)
	if stage_of(b) != 3:
		main._say("Ещё не созрело")
		return false
	var c: Dictionary = CROPS[String(b["crop"])]
	var cnt := yield_of(b)
	var sd := seeds_of(b)
	var pos: Vector3 = s["pos"]
	var lost := _hand(String(c["item"]), cnt, pos)
	lost += _hand(String(c["seed"]), sd, pos)
	main._say("Собрано: %s ×%d, семена ×%d%s" % [String(c["name"]).to_lower(), cnt, sd, " (часть осталась на земле)" if lost > 0 else ""])
	_reset(b)
	if not bool(main.get("creative_mode")):
		main.stamina = maxf(0.0, float(main.stamina) - 0.04)
	refresh(s)
	return true

## Убрать погибшее (или бросить посев).
func clear_bed(s: Dictionary) -> void:
	var b := st(s)
	if String(b["crop"]) == "":
		return
	_reset(b)
	main._say("Грядка расчищена")
	refresh(s)

func _reset(b: Dictionary) -> void:
	var water := float(b["water"])
	b.clear()
	b.merge({"crop": "", "prog": 0.0, "water": water, "dry": 0.0, "thirst": 0.0, "n": PLANTS, "dead": "", "ripe_t": 0.0})

## Кнопки у грядки для structures.actions(): [[подпись, Callable], ...].
func actions(s: Dictionary) -> Array:
	var out: Array = []
	var b := st(s)
	var stg := stage_of(b)
	if stg == 3:
		out.append(["Собрать урожай", harvest.bind(s)])
	elif stg == 4:
		out.append(["Убрать погибшее", clear_bed.bind(s)])
	elif stg > 0 or String(b["crop"]) != "":
		if can_water(s):
			out.append(["Полить", water_bed.bind(s)])
		out.append(["Грядка", func(): main.camp.ui.open_garden(s)])
	else:
		out.append(["Посеять", func(): main.camp.ui.open_garden(s)])
	return out

func info_text(s: Dictionary) -> String:
	var b := st(s)
	if s.has("bprog"):
		return "достраивается"
	var crop := String(b["crop"])
	if crop == "":
		return "пусто · земля %d%%" % int(float(b["water"]) * 100.0)
	var c: Dictionary = CROPS[crop]
	var stg := stage_of(b)
	if stg == 4:
		return "%s: %s" % [String(c["name"]), DEAD_TEXT[String(b["dead"])]]
	var names := ["", "росток", "зелень", "спелость"]
	var left := ""
	if stg < 3:
		left = " · ещё ~%d дн." % maxi(1, int(ceil((1.0 - float(b["prog"])) * float(c["days"]))))
	else:
		left = " · урожай ~%d" % yield_of(b)
	return "%s: %s%s · земля %d%% · кустов %d из %d" % [String(c["name"]), names[stg], left, int(float(b["water"]) * 100.0), int(b["n"]), PLANTS]

## Строки панели «Грядка»: [[подпись, включено, Callable], ...] и текстовые подсказки.
func panel_rows(s: Dictionary) -> Array:
	var rows: Array = []
	var b := st(s)
	var stg := stage_of(b)
	if stg == 3:
		rows.append(["Собрать урожай: %s ×%d, семена ×%d" % [String(CROPS[String(b["crop"])]["name"]).to_lower(), yield_of(b), seeds_of(b)], true, harvest.bind(s)])
	if stg == 4:
		rows.append(["Убрать погибшее", true, clear_bed.bind(s)])
	if String(b["crop"]) == "":
		var any := false
		for crop: String in ORDER:
			var c: Dictionary = CROPS[crop]
			var have: int = main.camp.count(String(c["seed"]))
			if have <= 0 and not bool(main.get("creative_mode")):
				continue
			any = true
			var why := sow_block(s, crop)
			rows.append(["Посеять: %s (семян %d) — %d дн.%s" % [String(c["name"]).to_lower(), have, int(c["days"]), "" if why == "" else " · " + why], why == "", sow.bind(s, crop)])
		if not any:
			rows.append(["Нет семян. Они попадаются при сборе трав на лугах"])
	elif stg < 3:
		rows.append(["Полить (воды %d)" % int(main.inv.get("water", 0)), can_water(s), water_bed.bind(s)])
		rows.append(["Выкопать посев", true, clear_bed.bind(s)])
	rows.append(["Дождь поливает сам. Зайцы щиплют ростки — изгородь рядом спасает."])
	return rows

# ---------- дикие семена ----------

## При сборе трав на лугу: дикое семя (id) или "".
func roll_wild_seed(r: RandomNumberGenerator) -> String:
	var si := int(main.weather.season_index())
	var p: float = [0.28, 0.0, 0.14, 0.28][si]
	if float(main.weather.snow) > 0.2:
		p = 0.0
	if r.randf() >= p:
		return ""
	var tot := 0.0
	for c: String in ORDER:
		tot += float(CROPS[c]["wild"])
	var x := r.randf() * tot
	for c2: String in ORDER:
		x -= float(CROPS[c2]["wild"])
		if x <= 0.0:
			return String(CROPS[c2]["seed"])
	return String(CROPS["radish"]["seed"])

# ---------- модели ----------

## Обновить вид грядки: меш растений по стадии и тёмная влажная земля.
func refresh(s: Dictionary) -> void:
	var n: Node3D = s.get("node")
	if n == null:
		return
	var b := st(s)
	var pl := n.get_node_or_null("plants") as MeshInstance3D
	if pl != null:
		pl.mesh = _mesh_for(b)
	var wet := n.get_node_or_null("wet") as Node3D
	if wet != null:
		wet.visible = float(b["water"]) > 0.25

func _mesh_for(b: Dictionary) -> Mesh:
	var stg := stage_of(b)
	if stg == 0:
		return null
	var crop := String(b["crop"]) if stg != 4 else "x"
	var cnt := int(b["n"])
	var key := "%s|%d|%d" % [crop, stg, cnt]
	if not _meshes.has(key):
		_meshes[key] = main.camp.geo.plant_mesh(crop, stg, cnt)
	return _meshes[key]

# ---------- сохранение ----------

func to_save() -> Dictionary:
	var SV = preload("res://scripts/save.gd")
	var out: Array = []
	for s: Dictionary in beds():
		if not s.has("bed"):
			continue
		var b: Dictionary = (s["bed"] as Dictionary).duplicate()
		b["pos"] = SV.enc(s["pos"])
		out.append(b)
	return {"v": 1, "abs": now_hours(), "last": _last, "beds": out}

func from_save(d: Dictionary) -> void:
	var SV = preload("res://scripts/save.gd")
	_meshes.clear()
	for e: Dictionary in d.get("beds", []):
		var p: Vector3 = SV.dec(e["pos"])
		var best: Dictionary = {}
		var bd := 0.3
		for s: Dictionary in beds():
			var dd := Vector2(s["pos"].x - p.x, s["pos"].z - p.z).length()
			if dd < bd:
				bd = dd
				best = s
		if best.is_empty():
			continue
		var crop := String(e.get("crop", ""))
		if crop != "" and not CROPS.has(crop):
			crop = ""
		best["bed"] = {"crop": crop, "prog": clampf(float(e.get("prog", 0.0)), 0.0, 1.0), "water": clampf(float(e.get("water", 0.0)), 0.0, 1.0),
			"dry": float(e.get("dry", 0.0)), "thirst": float(e.get("thirst", 0.0)), "n": clampi(int(e.get("n", PLANTS)), 0, PLANTS),
			"dead": String(e.get("dead", "")), "ripe_t": float(e.get("ripe_t", 0.0))}
		refresh(best)
	# время, прошедшее между сохранением и этим моментом (обычно ноль), досчитается первым же tick()
	var saved_abs := float(d.get("abs", -1.0))
	var now := now_hours()
	_last = saved_abs if (saved_abs >= 0.0 and now - saved_abs > 0.25 and now - saved_abs <= MAX_CATCHUP) else now
	_night = floori((_last - NIGHT_HOUR) / 24.0)
