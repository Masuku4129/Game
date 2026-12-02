extends Node
## Связка выживания: промокание и высыхание тела, груз, подсказки «что делать дальше»
## (первый голод, жажда, холод, кровь, трясина, тонкий лёд…) и значки состояний на HUD.
## Считает раз в 0,25 с из main._update_stats; сохраняется в разделе «main» (ключ surv).
## Числа подобраны под сутки в 1800 с (75 с на игровой час): см. tests/survival_test.gd.

var main: Node3D

## Рост влажности под осадками, 1/с при осадках 1.0 (всё тело открыто небу).
const RAIN_SOAK := 0.0055
## Базовое высыхание, 1/с: одежда сохнет ~12 игровых часов в тихую погоду.
const DRY_BASE := 0.0011
## Дополнительное высыхание у костра на единицу тепла костра (0,32 у вплотную горящего).
const DRY_FIRE := 0.05
const HINT_GAP := 25.0

var seen := {}          # id подсказки → показана и ещё не «перевзведена»
var _gap := 0.0
var chips: Array = []   # [[текст, цвет]]
var sheltered := false
var under_tree := 0.0   # 0..1: укрытие кроной хвойного дерева от дождя (main.conifer_cover)
var _tree_t := 0.0
var fire := 0.0
var load_k := 0.0
var _last_kind := ""
var _last_season := -1

func setup(m: Node3D) -> void:
	main = m

## Доля нагрузки на короб 0..1.
func load_frac() -> float:
	if main.inventory == null:
		return 0.0
	return clampf(main.inventory.weight() / main.inventory.capacity(), 0.0, 1.0)

## Насколько тело промокло с учётом мокрого мира вокруг (0..1).
func body_wet() -> float:
	var w: float = main.weather.wet
	var open := 0.0 if sheltered else 1.0
	return clampf(float(main.hero.soaked) + w * 0.2 * open, 0.0, 1.0)

func _exposure() -> float:
	## Доля осадков, долетающих до героя: укрытие и густая крона.
	var k := 1.0
	if main.camp != null and float(main.camp.wind_k()) < 0.6:
		k = 0.0
	else:
		k -= clampf(main.forest_density(main.hero.position.x, main.hero.position.z), 0.0, 1.0) * 0.35
		k *= 1.0 - under_tree * 0.95
	return k

func tick(dt: float) -> void:
	var hero = main.hero
	var w = main.weather
	_gap = maxf(0.0, _gap - dt)
	var fire_b := 0.0
	var shel := false
	if main.camp != null:
		fire_b = float(main.camp.warm_bonus())
		shel = float(main.camp.wind_k()) < 0.6
	fire = fire_b
	sheltered = shel
	load_k = load_frac()
	# --- промокание и высыхание ---
	var s: float = hero.soaked
	_tree_t -= dt
	if _tree_t <= 0.0:
		_tree_t = 0.3
		under_tree = main.conifer_cover(hero.position) if float(w.precip) > 0.05 else 0.0
		if under_tree > 0.5 and float(w.precip) > 0.2 and not sheltered:
			if not seen.has("under_tree"):
				seen["under_tree"] = true   # не через hint(): не занимает паузу между подсказками о жажде, холоде и т. п.
				main._say("Под густой елью дождь почти не достаёт")
		_rearm("under_tree", under_tree < 0.2)
	var exp_k := _exposure()
	var temp: float = w.temp
	var rain: float = float(w.precip)
	if rain > 0.12 and exp_k > 0.0:
		# дождь пропитывает быстро, мокрый снег — втрое слабее
		s += rain * dt * RAIN_SOAK * exp_k * (1.0 if temp >= 0.5 else 0.3)
	var dry := DRY_BASE * (1.0 + maxf(temp, 0.0) * 0.08 + float(w.wind) * 0.35)
	if temp < -3.0:
		dry *= 0.3  # на морозе одежда схватывается коркой и сохнет медленно
	if shel:
		dry *= 1.4
	dry += fire_b * DRY_FIRE
	if hero.depth > 0.3 and hero.depth <= 0.6:
		s = maxf(s, 0.25)  # вброд — ноги мокрые
	if rain > 0.12 and exp_k > 0.0:
		dry *= 0.25
	s = clampf(s - dry * dt, 0.0, 1.0)
	# роса: ходьба по мокрой траве чуть промачивает обувь и штанины (потолок ниже порога простуды, без новых болезней)
	var dew: float = float(w.dew_k)
	if dew > 0.2 and hero.moving and not shel and hero.depth < 0.3:
		var dcap := 0.14 * dew
		if s < dcap:
			s = minf(dcap, s + dew * dt * 0.004)
	if hero.state != "dead":
		hero.soaked = s
	if main.get("ail") != null:
		main.ail.tick(dt)   # болезни и лечение (health.gd)
	_notices()
	_hints(dt)
	_chips()

## Показать подсказку, если она ещё не «взведена».
func hint(id: String, text: String, force: bool = false) -> void:
	if seen.has(id) and not force:
		return
	if _gap > 0.0 and not force:
		return
	seen[id] = true
	_gap = HINT_GAP
	main._say(text)
	main.msg_t = 8.0

## Подсказка взведена снова, когда причина исчезла.
func _rearm(id: String, ok: bool) -> void:
	if ok:
		seen.erase(id)

const SEASON_NOTE := [
	"Осень: дни короче, листва желтеет, ночи холоднее. Запасайтесь едой и дровами.",
	"Зима: реки замерзают (лёд тонкий — осторожно), снег глубок. Нужны тёплая одежда, костёр и запас еды.",
	"Весна: снег тает, река разливается (половодье), в низинах сыро и топко.",
	"Лето: тепло и сухо, много ягод и грибов. Хорошее время для стройки и запасов.",
]
const WEATHER_NOTE := {
	"Дождь": "Пошёл дождь: одежда мокнет и греет хуже. Укройтесь (шалаш, густая крона) или разведите костёр.",
	"Гроза": "Гроза! Ливень и ветер: укройтесь и держитесь подальше от одиноких высоких деревьев.",
	"Метель": "Метель: холод сильнее, снег заносит следы. Укройтесь и разведите огонь.",
	"Снег": "Пошёл снег: идти тяжелее, следы заметнее. Одевайтесь теплее.",
	"Туман": "Туман: видимость мала, звери ближе, чем кажется. Держитесь ориентиров.",
}

## Смена сезона и погоды: короткое сообщение о том, что это значит для игрока.
func _notices() -> void:
	if main.creative_mode or main.hero.state == "dead":
		return
	var si: int = main.weather.season_index()
	if _last_season == -1:
		_last_season = si
	elif si != _last_season:
		_last_season = si
		hint("season%d" % si, SEASON_NOTE[si], true)
	var k: String = main.weather.kind
	if k != _last_kind:
		_last_kind = k
		if WEATHER_NOTE.has(k) and not sheltered:
			hint("w_" + k, WEATHER_NOTE[k])

func _hints(_dt: float) -> void:
	var hero = main.hero
	if main.creative_mode or hero.state == "dead":
		return
	var m = main
	_rearm("hunger", m.hunger > 0.6)
	_rearm("thirst", m.thirst > 0.6)
	_rearm("cold", m.warmth > 0.55)
	_rearm("wet", body_wet() < 0.2)
	_rearm("tired", m.stamina > 0.6)
	_rearm("bleed", m.bleed < 0.01)
	_rearm("heavy", load_k < 0.7)
	if m.bleed > 0.05:
		hint("bleed", "Кровотечение! Нажмите «Перевязать» (повязка: 2 лыка в «Рюкзаке»). Без перевязки теряете здоровье.")
	elif m.thirst < 0.3:
		hint("thirst", "Хочется пить: подойдите к воде и нажмите «Пить». Кувшин (глина) даёт запас, хвойный чай — у костра.")
	elif m.hunger < 0.3:
		hint("hunger", "Голод: съешьте ягоды или гриб (Рюкзак → Еда), пожарьте мясо или рыбу на костре. Рыба — в мелкой воде руками.")
	elif m.warmth < 0.3:
		hint("cold", "Замерзаете: разведите костёр («Стройка»), укройтесь в шалаше или оденьтесь теплее. Сухая одежда греет лучше.")
	elif body_wet() > 0.6 and m.weather.temp < 8.0:
		hint("wet", "Одежда промокла и холодит: просушитесь у костра или укройтесь от дождя.")
	elif m.stamina < 0.12:
		hint("tired", "Выдохлись: остановитесь или присядьте — силы вернутся. В снегу, грязи и воде устаёте быстрее.")
	elif load_k > 0.9:
		hint("heavy", "Короб почти полон: тяжесть замедляет и утомляет. Оставьте лишнее в тайнике или избе.")
	elif hero.swamp_sink > 0.5:
		hint("bog", "Трясина затягивает! Жердь для трясины (2 жерди + лыко) помогает выбраться: нажимайте «Упереться жердью». Избегайте тёмных окон воды.")
	elif m.weather.ice >= 0.85 and m.weather.ice < 0.93 and hero.depth_under_ice > 0.5:
		hint("thin_ice", "Лёд тонкий, трещит. Идите шагом, без бега и с лёгким коробом — или обойдите по берегу.")
	elif m.t_hours >= 21.0 or m.t_hours < 4.0:
		if main.camp != null and fire < 0.05 and not sheltered and m.warmth < 0.6:
			hint("night", "Ночью холодно и опасно: разведите костёр или отдохните в укрытии (шалаш, изба).")

func _chips() -> void:
	var c: Array = []
	var m = main
	var hero = m.hero
	var bw := body_wet()
	if m.creative_mode:
		c.append(["Творческий режим", Color(0.55, 0.45, 0.75), "creative", -1.0])
	if hero.on_raft:
		c.append(["На плоту", Color(0.35, 0.55, 0.7), "raft", -1.0])
	if bw > 0.7:
		c.append(["Промок насквозь", Color(0.3, 0.5, 0.75), "wet", bw])
	elif bw > 0.3:
		c.append(["Промокли", Color(0.38, 0.55, 0.72), "wet", bw])
	if m.warmth < 0.25 and not (m.get("ail") != null and m.ail.hypo_on()):
		c.append(["Мёрзнете", Color(0.35, 0.55, 0.85), "cold", clampf(1.0 - m.warmth / 0.25, 0.0, 1.0)])
	elif fire > 0.1:
		c.append(["Тепло у огня" if not sheltered else "В тепле", Color(0.8, 0.45, 0.22), "warm", -1.0])
	elif under_tree > 0.5 and not sheltered:
		c.append(["Под елью", Color(0.5, 0.58, 0.38), "shelter", -1.0])
	elif sheltered:
		c.append(["В укрытии", Color(0.5, 0.58, 0.38), "shelter", -1.0])
	if m.thirst < 0.25:
		c.append(["Жажда", Color(0.33, 0.52, 0.72), "thirst", -1.0])
	if m.hunger < 0.25:
		c.append(["Голод", Color(0.74, 0.6, 0.27), "hunger", -1.0])
	if m.bleed > 0.02:
		c.append(["Кровотечение", Color(0.75, 0.2, 0.18), "bleed", clampf(m.bleed * 4.0, 0.0, 1.0)])
	if m.injuries.has("перелом ноги"):
		c.append(["Перелом ноги", Color(0.7, 0.25, 0.2), "fracture", -1.0])
	elif m.injuries.has("рана: нога"):
		c.append(["Хромота", Color(0.7, 0.4, 0.25), "limp", -1.0])
	if load_k > 0.8:
		c.append(["Тяжёлая ноша", Color(0.6, 0.5, 0.35), "heavy", clampf(load_k, 0.0, 1.0)])
	if hero.swamp_sink > 0.3:
		c.append(["Вязнете в топи", Color(0.35, 0.42, 0.2), "swamp", clampf(hero.swamp_sink, 0.0, 1.0)])
	if hero.on_thin_ice:
		c.append(["Тонкий лёд", Color(0.5, 0.7, 0.85), "thin_ice", -1.0])
	if m.get("ail") != null:
		c.append_array(m.ail.chips(maxi(3, 16 - c.size())))   # не больше трёх рядов кружков; простуда, обморожение, отравление, заражение, ожог, недосып
	chips = c
	if m.hud != null and m.hud.has_method("set_chips"):
		m.hud.set_chips(c)

func to_save() -> Dictionary:
	return {"seen": seen.duplicate(), "soaked": float(main.hero.soaked)}

func from_save(d: Dictionary) -> void:
	seen = {}
	var sd: Dictionary = d.get("seen", {})
	for k: String in sd:
		seen[k] = true
	main.hero.soaked = clampf(float(d.get("soaked", 0.0)), 0.0, 1.0)
