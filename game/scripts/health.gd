extends Node
## Болезни и лечение (main.ail): простуда, обморожение, переохлаждение и перегрев, отравление, раны и
## заражение ран, ожоги, недосып. Мягкая модель: у каждой напасти есть накопитель («знобит», «пальцы
## немеют») и предупреждение заранее; шансы низкие, лечение доступно с первых дней (повязка, подорожник,
## ромашка, зверобой, тепло и сон). Считает раз в STEP секунд из survival.tick; сутки = 1800 с (75 с на час).
## Что с чем связано:
##   отравление — inventory._eat: любое «несвежее/сырое/мухомор» (отрицательный e[2], см. preserve.eat_adjust);
##   раны — main.injuries["рана: …"], main.hurt() → on_hurt(); перевязка main.bandage()/припарка → on_dressed();
##   ожоги — injuries["ожог"], ["ожог от молнии"] (пожар, молния);
##   сон — structures.sleep() → on_sleep(); смерть — main._die("") берёт подпись из death_cause().
## Сохраняется в разделе «health» (main.saver); нет раздела — всё здоровое. Творческий режим — без болезней.
## Тесты: tests/health_test.gd.

var main: Node3D

const STEP := 0.5
const DAY := 1800.0            # секунд на игровые сутки

# --- накопители 0..1 ---
var chill_x := 0.0             # «знобит»: сырая одежда/холод копят, потом возможна простуда
var cold_t := 0.0              # простуда: сколько секунд ещё болеть (0 — здоров)
var frost_x := 0.0             # обморожение пальцев и лица
var hypo_x := 0.0              # переохлаждение
var heat_x := 0.0              # перегрев
var poison := 0.0              # отравление: тяжесть 0..1
var poison_t := 0.0            # …и сколько секунд ещё
var infect := 0.0              # заражение раны 0..1
var awake_h := 0.0             # часов без сна
var wage := {}                 # рана → секунд без повязки (−1 — перевязана)
var wdirty := {}               # рана → грязная (укус, когти)

var _acc := 0.0
var _cough_t := 60.0
var _sleeping := false         # идёт перемотка сна (on_sleep): окружение — постель

const COLD_LEN := 1.2 * DAY    # болеем простудой
const INF_AFTER := 600.0       # рана без повязки может загноиться через столько секунд
const POISON_FLOOR := 0.1      # отравление само не убивает

const CAUSE := {"infection": "заражение раны", "poison": "отравление", "hypothermia": "переохлаждение",
	"frost": "обморожение", "sick": "болезнь", "heat": "тепловой удар"}

# ---------- запросы ----------

func _off() -> bool:
	return main == null or bool(main.creative_mode) or main.hero == null or main.hero.state == "dead"

func is_sick() -> bool:
	return cold_t > 0.0

func hypo_on() -> bool:
	return hypo_x >= 0.45

## Тяжесть простуды 0..1 (0 — здоров).
func sick_sev() -> float:
	return 0.0 if cold_t <= 0.0 else clampf(0.3 + 0.7 * cold_t / COLD_LEN, 0.0, 1.0)

func fatigue() -> float:
	return clampf((awake_h - 18.0) / 18.0, 0.0, 1.0)

## Множитель скорости хода от болезней (1 — здоров): обмороженные ноги и пальцы, переохлаждение, простуда, недосып.
func move_k() -> float:
	if main != null and bool(main.creative_mode):
		return 1.0
	var k := 1.0 - 0.18 * frost_x - 0.2 * hypo_x - 0.08 * sick_sev() - 0.1 * fatigue() - 0.06 * poison - 0.12 * infect
	return clampf(k, 0.55, 1.0)

## Ловкость рук 0.7..1: обмороженные пальцы и жар болезни (для будущих действий; сейчас — подпись и скорость).
func dexterity() -> float:
	return clampf(1.0 - 0.3 * frost_x - 0.15 * infect, 0.6, 1.0)

## Подпись в экране смерти по самой тяжёлой напасти ("" — не болезнь).
func death_cause() -> String:
	if infect >= 0.6:
		return "infection"
	if poison >= 0.5:
		return "poison"
	if hypo_x >= 0.5:
		return "hypothermia"
	if frost_x >= 0.8:
		return "frost"
	if heat_x >= 0.8:
		return "heat"
	if cold_t > 0.0 and sick_sev() >= 0.6:
		return "sick"
	return ""

func has_wound() -> bool:
	for k in main.injuries.keys():
		if _is_wound(String(k)):
			return true
	return false

func has_burn() -> bool:
	for k in main.injuries.keys():
		if String(k).begins_with("ожог"):
			return true
	return false

func _is_wound(k: String) -> bool:
	return k.begins_with("рана") or k.begins_with("ожог")

func any_active() -> bool:
	return cold_t > 0.0 or frost_x > 0.05 or hypo_x > 0.05 or heat_x > 0.05 or poison_t > 0.0 or infect > 0.01 or has_burn()

# ---------- события ----------

## Удар зверя (main.hurt): рана «грязная» от когтей и клыков.
func on_hurt(part: String, kind: String) -> void:
	if main == null or bool(main.creative_mode):
		return
	var key := "рана: " + part
	wage[key] = 0.0
	wdirty[key] = kind in ["wolf", "bear", "tiger", "boar", "wolverine", "lynx", "fox", "moose"]

## Перевязка/припарка/мазь: все нынешние раны обработаны — не загноятся.
func on_dressed(strength: float = 1.0) -> void:
	if main == null:
		return
	for k in main.injuries.keys():
		if _is_wound(String(k)):
			wage[k] = -1.0
	infect = maxf(0.0, infect - 0.25 * strength)

## Съедено что-то с отрицательным здоровьем (сырое, несвежее, мухомор): отравление. sev — 0..1.
func on_poisoned(sev: float, strong: bool = false) -> void:
	if main == null or bool(main.creative_mode):
		return
	var s := clampf(sev, 0.15, 1.0)
	poison = maxf(poison, s)
	poison_t = maxf(poison_t, (0.25 + 0.4 * s) * DAY * (1.5 if strong else 1.0))
	_hint("poison", "Отравление: тошнит и слабеет здоровье. Пейте воду, заварите ромашку (отвар) и отдохните.")

func on_drink() -> void:
	if poison_t > 0.0:
		poison_t *= 0.85   # вода разбавляет яд

## Сон: перемотка часов — болезни идут своим чередом, но в тепле и покое быстрее проходят.
func on_sleep(hours: float, quality: float) -> void:
	if main == null or bool(main.creative_mode):
		return
	awake_h = maxf(0.0, awake_h - hours * (1.6 + 1.6 * quality))
	var secs := hours * 75.0
	var n := int(ceil(secs / 30.0))
	_sleeping = true
	for i in n:
		_step(secs / float(n), quality)
	_sleeping = false

func reset() -> void:
	chill_x = 0.0
	cold_t = 0.0
	frost_x = 0.0
	hypo_x = 0.0
	heat_x = 0.0
	poison = 0.0
	poison_t = 0.0
	infect = 0.0
	awake_h = 0.0
	wage.clear()
	wdirty.clear()

# ---------- лечение ----------

const REMEDY := {
	"plantain": "Подорожник",
	"chamomile": "Ромашка",
	"hypericum": "Зверобой",
}

## Можно ли применить лекарство сейчас (иначе вещь не тратится).
func can_use(kind: String) -> String:
	if main == null:
		return ""
	match kind:
		"plantain":
			if not (has_wound() or has_burn()):
				return "Ран и ожогов нет: подорожник пригодится позже"
		"hypericum":
			if not (has_wound() or infect > 0.01):
				return "Раны чистые: зверобой пригодится позже"
		"chamomile":
			if cold_t <= 0.0 and poison_t <= 0.0 and chill_x < 0.3:
				return "Вы здоровы: ромашка пригодится позже"
	return ""

## Лечебное действие вещи (inventory._cure). Возвращает true, если вид лечения известен.
func cure(kind: String) -> bool:
	if main == null:
		return false
	match kind:
		"wound":   # припарка, мазь: останавливают кровь, обрабатывают рану
			on_dressed(1.4)
			main._say("Рана обработана: не загниёт")
		"plantain":
			main.bleed = maxf(0.0, float(main.bleed) - 0.15)
			for k in main.injuries.keys():
				if String(k).begins_with("ожог"):
					main.injuries[k] = minf(float(main.injuries[k]), 6.0)
			on_dressed(0.8)
			main._say("Лист подорожника приложен: ожог и ранка успокоились")
		"chamomile":
			poison_t *= 0.7
			cold_t *= 0.85
			chill_x = minf(chill_x, 0.3)
			main._say("Пожевали ромашку: легче. Настоем было бы вернее")
		"hypericum":
			infect = maxf(0.0, infect - 0.25)
			on_dressed(0.6)
			main._say("Зверобой на рану: чище и спокойнее")
		"tea_chamomile":
			poison_t *= 0.35
			cold_t *= 0.5
			chill_x = 0.0
			awake_h = maxf(0.0, awake_h - 2.0)
			main._say("Ромашковый отвар: тепло и спокойнее")
		"tea_hypericum":
			infect = maxf(0.0, infect - 0.55)
			cold_t *= 0.7
			on_dressed(1.0)
			main._say("Зверобойный отвар: жар спадает")
		_:
			return false
	return true

## Дополнительный сбор при «Собрать травы»: подорожник, ромашка, зверобой (по сезону). Возвращает id или "".
func gather_bonus(rng: RandomNumberGenerator) -> String:
	var season: int = main.weather.season_index() if main != null and main.weather != null else 3
	var r := rng.randf()
	match season:
		3:   # лето
			if r < 0.3:
				return "chamomile"
			if r < 0.55:
				return "plantain"
			if r < 0.75:
				return "hypericum"
		2:   # весна
			if r < 0.25:
				return "plantain"
			if r < 0.35:
				return "chamomile"
		0:   # осень
			if r < 0.2:
				return "hypericum"
			if r < 0.3:
				return "plantain"
	return ""

# ---------- шаг ----------

func tick(dt: float) -> void:
	if main == null:
		return
	if _off():
		if bool(main.creative_mode) and any_active():
			reset()
		return
	_acc += dt
	if _acc < STEP:
		return
	var d := minf(_acc, 2.0)
	_acc = 0.0
	_step(d, -1.0)

## Окружение героя: [одежда тепла, у огня/в укрытии, мокрый, в избе].
func _env(bed: float) -> Dictionary:
	var m := main
	var sv = m.survival
	var worn: Dictionary = m.worn
	var IT = preload("res://scripts/items.gd")
	var clothes := 0.0
	var hands := false
	var head := false
	for slot: String in worn:
		var w := float(IT.DEF.get(String(worn[slot]), {}).get("warm", 0.0))
		clothes += w
		if slot == "hands" and w > 0.0:
			hands = true
		if slot == "head" and w > 0.0:
			head = true
	var wet := float(sv.body_wet()) if sv != null else float(m.hero.soaked)
	var cosy := false
	var indoor := false
	if bed >= 0.0:
		cosy = bed > 0.5
		indoor = true
		wet = 0.0
	elif sv != null:
		cosy = float(sv.fire) > 0.1 or bool(sv.sheltered)
		indoor = bool(sv.sheltered)
	return {"clothes": clothes * (1.0 - wet * 0.45), "hands": hands, "head": head, "wet": wet, "cosy": cosy, "indoor": indoor}

func _step(dt: float, bed: float) -> void:
	var m := main
	var hero = m.hero
	var temp: float = m.weather.temp
	var wind: float = m.weather.wind
	var e := _env(bed)
	var wet: float = e["wet"]
	var cosy: bool = e["cosy"]
	var warmth: float = m.warmth if bed < 0.0 else 0.6
	var clothes: float = e["clothes"]
	var moving: bool = bool(hero.moving) and bed < 0.0
	# --- простуда ---
	if wet > 0.45 and temp < 12.0 and not cosy:
		chill_x += dt / 420.0 * (1.0 + wind * 0.6) * (0.5 + wet)
	elif warmth < 0.25 and temp < 3.0 and not cosy:
		chill_x += dt / 600.0
	else:
		chill_x -= dt / (200.0 if cosy else 900.0)
	chill_x = clampf(chill_x, 0.0, 1.0)
	if cold_t <= 0.0 and chill_x >= 1.0 and randf() < 0.008 * dt:
		cold_t = COLD_LEN
		chill_x = 0.5
		m._say("Простудились: кашель, слабость. Тепло, сон и травяной чай помогут")
		_hint("sick", "Простуда проходит за день-полтора. Грейтесь у огня, спите в избе или шалаше, заваривайте ромашку.", true)
	if cold_t > 0.0:
		var rec := 1.0
		if cosy:
			rec = 1.6
		if bed > 0.5:
			rec = 2.4
		if wet > 0.6 and temp < 8.0 and not cosy:
			rec = -0.5   # на холоде в мокром болезнь затягивается
		cold_t = clampf(cold_t - dt * rec, 0.0, COLD_LEN)
		if bed < 0.0 and not moving:
			m.stamina = maxf(0.0, float(m.stamina) - 0.012 * sick_sev() * dt)
		m.warmth = maxf(0.0, float(m.warmth) - 0.004 * sick_sev() * dt)
		if cold_t <= 0.0:
			m._say("Простуда прошла")
	# --- обморожение ---
	var eff := temp - wind * 5.0
	var cold_idx := clampf((-12.0 - eff) / 12.0, 0.0, 1.0)
	var guard := clampf(clothes / 0.6, 0.0, 1.0)
	if cold_idx > 0.0 and not cosy:
		var rate := cold_idx * (1.0 - 0.5 * guard) * (0.5 if bool(e["hands"]) else 1.0) * (0.6 if bool(e["head"]) else 1.0)
		if guard >= 0.8 and bool(e["hands"]) and bool(e["head"]):
			rate = 0.0
		frost_x += rate * dt / 240.0
	else:
		frost_x -= dt / (240.0 if cosy else 900.0)
	frost_x = clampf(frost_x, 0.0, 1.0)
	# --- переохлаждение ---
	if warmth < 0.2:
		hypo_x += (0.2 - warmth) / 0.2 * dt / 300.0
	elif warmth > 0.4 or cosy:
		hypo_x -= dt / 240.0
	else:
		hypo_x -= dt / 600.0
	hypo_x = clampf(hypo_x, 0.0, 1.0)
	if hypo_x > 0.0 and bed < 0.0:
		m.stamina = maxf(0.0, float(m.stamina) - 0.006 * hypo_x * dt)
	# --- перегрев ---
	var hot := clampf((temp - 22.0) / 8.0, 0.0, 1.0)
	var in_water: bool = float(hero.depth) > 0.35 or float(hero.swimb) > 0.3
	if hot > 0.0 and not in_water and not bool(e["indoor"]):
		var forest: float = m.forest_density(hero.position.x, hero.position.z) if bed < 0.0 else 0.0
		heat_x += hot * (0.4 + 0.6 * clampf(clothes / 0.5, 0.0, 1.0)) * (1.6 if hero.running else 1.0) * (1.0 - 0.5 * clampf(forest, 0.0, 1.0)) * dt / 500.0
	else:
		heat_x -= dt / (150.0 if in_water else 300.0)
	heat_x = clampf(heat_x, 0.0, 1.0)
	if heat_x > 0.0:
		m.thirst = maxf(0.0, float(m.thirst) - 0.0005 * heat_x * dt)
		if bed < 0.0 and not moving:
			m.stamina = maxf(0.0, float(m.stamina) - 0.01 * heat_x * dt)
	# --- отравление ---
	if poison_t > 0.0:
		poison_t = maxf(0.0, poison_t - dt)
		poison = minf(poison, 0.15 + poison_t / (0.65 * DAY))
		if float(m.health) > POISON_FLOOR:
			m.health = maxf(POISON_FLOOR, float(m.health) - 0.0006 * poison * dt)
		m.thirst = maxf(0.0, float(m.thirst) - 0.0005 * poison * dt)
		if bed < 0.0:
			m.stamina = maxf(0.0, float(m.stamina) - 0.01 * poison * dt)
		if poison_t <= 0.0:
			poison = 0.0
			m._say("Отравление отступило")
	# --- раны: возраст без повязки, заражение ---
	_wounds(dt, wet, bed)
	if infect > 0.0:
		var sev := infect
		m.health = float(m.health) - 0.00027 * minf(1.0, sev * 2.0) * dt   # рана не даёт телу восстанавливаться
		if sev > 0.4:
			m.health = float(m.health) - 0.0004 * (sev - 0.4) / 0.6 * dt
		m.warmth = maxf(0.0, float(m.warmth) - 0.004 * sev * dt)
	# --- недосып ---
	if not _sleeping and bed < 0.0:
		awake_h += dt / 75.0 * (0.5 if hero.state == "sit" else 1.0)
	var f := fatigue()
	if f > 0.0 and bed < 0.0 and not moving:
		m.stamina = maxf(0.0, float(m.stamina) - 0.01 * f * dt)
	# --- сообщения заранее (не при перемотке сна) ---
	if bed < 0.0:
		_warnings(dt, moving)

func _wounds(dt: float, wet: float, bed: float) -> void:
	var inj: Dictionary = main.injuries
	# забыть зажившие, завести новые
	for k in wage.keys():
		if not inj.has(k):
			wage.erase(k)
			wdirty.erase(k)
	var untreated := false
	for k in inj.keys():
		if not _is_wound(String(k)):
			continue
		if not wage.has(k):
			wage[k] = 0.0
			wdirty[k] = false
		var a: float = wage[k]
		if a >= 0.0:
			a += dt
			wage[k] = a
			untreated = true
			if a > INF_AFTER and infect < 0.05:
				var p := 0.004 * (2.0 if bool(wdirty.get(k, false)) else 1.0) * (1.0 + wet) * (0.5 if String(k).begins_with("ожог") else 1.0)
				if randf() < p * dt:
					infect = 0.06
					main._say("Рана воспалилась: краснеет и горит. Нужны зверобой или мазь, тепло и покой")
					_hint("infect", "Заражение раны. Зверобой, припарка или мазь остановят его; в тепле и во сне идёт легче. Запущенное опасно.", true)
	if infect > 0.0:
		if untreated or not has_wound():
			# нелеченое: нарастает за ~сутки; рана зажила — болезнь отступает
			infect += dt / (DAY * 0.9) if untreated else -dt / (DAY * 0.4)
		else:
			# рана перевязана: идёт на убыль, во сне быстрее
			infect -= dt / (DAY * (0.5 if bed > 0.5 else 1.2))
		infect = clampf(infect, 0.0, 1.0)
		if infect <= 0.0:
			infect = 0.0
			main._say("Воспаление спало")

func _hint(id: String, text: String, force: bool = false) -> void:
	if main == null or main.survival == null or _sleeping:
		return
	main.survival.hint("ail_" + id, text, force)

func _rearm(id: String, ok: bool) -> void:
	if ok and main.survival != null:
		main.survival.seen.erase("ail_" + id)

func _warnings(dt: float, moving: bool) -> void:
	_rearm("chill", chill_x < 0.2)
	_rearm("frost", frost_x < 0.1)
	_rearm("hypo", hypo_x < 0.15)
	_rearm("heat", heat_x < 0.15)
	_rearm("wound", not has_wound())
	_rearm("tired", fatigue() < 0.05)
	_rearm("poison", poison_t <= 0.0)
	if chill_x >= 0.6 and cold_t <= 0.0:
		_hint("chill", "Знобит: мокрая одежда на холоде. Просушитесь у костра или укройтесь, иначе можно простыть.")
	elif frost_x >= 0.35:
		_hint("frost", "Пальцы и лицо немеют и белеют: обморожение. В тепло, к огню! Рукавицы и шапка защищают.")
	elif hypo_x >= 0.35:
		_hint("hypo", "Тело остывает: переохлаждение. Скорее к огню или в укрытие, горячий отвар поможет.")
	elif heat_x >= 0.45:
		_hint("heat", "Жарко: перегрев. Уйдите в тень или к воде, пейте, снимите тёплую одежду.")
	elif fatigue() >= 0.15:
		_hint("tired", "Клонит в сон: давно не спали. Отдохните в избе или шалаше, сон лечит.")
	else:
		var old := 0.0
		for k in wage.keys():
			old = maxf(old, float(wage[k]))
		if old > INF_AFTER * 0.6 and infect <= 0.0:
			_hint("wound", "Рана без повязки может загноиться: перевяжите её или приложите подорожник.")
	# кашель болеющего: раз в минуту-две
	if cold_t > 0.0:
		_cough_t -= dt
		if _cough_t <= 0.0:
			_cough_t = randf_range(70.0, 130.0)
			if main.sfx != null and main.hero.state != "dead":
				main.sfx.play_at("whoosh", main.hero.position + Vector3(0, 1.4, 0), -24.0, randf_range(1.4, 1.7))

# ---------- значки HUD ----------

## Кружки состояний [[текст, цвет, id, значение]] для survival._chips(); не больше limit штук.
func chips(limit: int = 8) -> Array:
	var c: Array = []
	if main == null or bool(main.creative_mode):
		return c
	if cold_t > 0.0:
		c.append(["Простуда", Color(0.55, 0.7, 0.55), "sick", sick_sev()])
	elif chill_x >= 0.6:
		c.append(["Знобит", Color(0.5, 0.65, 0.8), "sick", chill_x])
	if frost_x >= 0.2:
		c.append(["Обморожение", Color(0.6, 0.8, 0.95), "frost", frost_x])
	if hypo_x >= 0.45:
		c.append(["Переохлаждение", Color(0.35, 0.5, 0.9), "hypo", hypo_x])
	if heat_x >= 0.3:
		c.append(["Перегрев", Color(0.9, 0.5, 0.2), "heat", heat_x])
	if poison_t > 0.0:
		c.append(["Отравление", Color(0.5, 0.65, 0.2), "poison", poison])
	if infect >= 0.05:
		c.append(["Заражение раны", Color(0.75, 0.45, 0.25), "infect", infect])
	if has_burn():
		var t := 0.0
		for k in main.injuries.keys():
			if String(k).begins_with("ожог"):
				t = maxf(t, float(main.injuries[k]))
		c.append(["Ожог", Color(0.85, 0.35, 0.15), "burn", clampf(t / 40.0, 0.1, 1.0)])
	if fatigue() >= 0.25:
		c.append(["Недосып", Color(0.55, 0.5, 0.75), "drowsy", fatigue()])
	if c.size() > limit:
		# места мало (три ряда кружков): оставляем самые тяжёлые
		c.sort_custom(func(a: Array, b: Array) -> bool: return float(a[3]) > float(b[3]))
		c.resize(limit)
	return c

# ---------- сохранение ----------

func to_save() -> Dictionary:
	return {"chill": chill_x, "cold_t": cold_t, "frost": frost_x, "hypo": hypo_x, "heat": heat_x, "poison": poison,
		"poison_t": poison_t, "infect": infect, "awake_h": awake_h, "wage": wage.duplicate(), "wdirty": wdirty.duplicate()}

func from_save(d: Dictionary) -> void:
	reset()
	chill_x = clampf(float(d.get("chill", 0.0)), 0.0, 1.0)
	cold_t = clampf(float(d.get("cold_t", 0.0)), 0.0, COLD_LEN)
	frost_x = clampf(float(d.get("frost", 0.0)), 0.0, 1.0)
	hypo_x = clampf(float(d.get("hypo", 0.0)), 0.0, 1.0)
	heat_x = clampf(float(d.get("heat", 0.0)), 0.0, 1.0)
	poison_t = clampf(float(d.get("poison_t", 0.0)), 0.0, 2.0 * DAY)
	poison = clampf(float(d.get("poison", 0.0)), 0.0, 1.0) if poison_t > 0.0 else 0.0
	infect = clampf(float(d.get("infect", 0.0)), 0.0, 1.0)
	awake_h = clampf(float(d.get("awake_h", 0.0)), 0.0, 72.0)
	var w = d.get("wage", {})
	if w is Dictionary:
		for k in w:
			wage[String(k)] = float(w[k])
	var wd = d.get("wdirty", {})
	if wd is Dictionary:
		for k in wd:
			wdirty[String(k)] = bool(wd[k])
