extends Node
## События дня (main.weather.events): короткие случайные происшествия без текстовых квестов.
## На каждый игровой день из seed мира и номера дня составляется план (час, вид); детерминированно, не трогает
## ни rng погоды, ни раскладку мира. Виды:
##   howl     — ночью где-то воют волки (звук издалека + подсказка; в ответ второй вой);
##   windfall — в ветреный день упало дерево и перекрыло путь впереди (одно настоящее дерево с кроной и пнём; перелезть
##              или обойти; дерево-источник убрано из леса);
##   frost    — вечером ожидается ночной заморозок: до утра холоднее на 4–7 °C (weather.frost), осень и весна чаще.
## Часы идут от weather.step(dh): события срабатывают и при перемотке (сон), устаревшие (прошло > 4 ч) пропускаются.

const KINDS := ["howl", "windfall", "frost"]

var main: Node3D
var weather
var rng := RandomNumberGenerator.new()
var plan_day := -1
var plan: Array = []        # [час, вид, сделано]
var frost_on := false
var frost_goal := 0.0
var history := PackedStringArray()   # что случилось (для тестов): "день:вид"
var _last_windfall := Vector3(1e6, 0, 1e6)
var _howl_t := -1.0
var _howl_dir := 0.0

func _plan_day(day: int) -> void:
	plan_day = day
	plan = []
	rng.seed = int(main.map_seed) * 977 + day * 131 + 5
	var s: float = float(weather.year_pos()) * 4.0
	if rng.randf() < 0.35:
		plan.append([fposmod(20.5 + rng.randf() * 7.0, 24.0), "howl", false])
	if rng.randf() < 0.25:
		plan.append([9.0 + rng.randf() * 9.0, "windfall", false])
	var pf := 0.0
	if s < 1.0:
		pf = 0.25 + 0.3 * s
	elif s >= 2.0 and s < 3.0:
		pf = 0.4 - 0.25 * (s - 2.0)
	elif s >= 3.0 and s < 3.6:
		pf = 0.1
	if rng.randf() < pf:
		plan.append([21.0 + rng.randf() * 2.0, "frost", false])

func advance(dh: float) -> void:
	if main == null or main.get("hero") == null or not bool(main.boot_done):
		return
	var day := int(main.day_count)
	if day != plan_day:
		_plan_day(day)
	var h: float = main.t_hours
	for e: Array in plan:
		if e[2]:
			continue
		var dt := h - float(e[0])
		if dt < 0.0:
			continue
		if dt > 4.0:
			e[2] = true   # проспали или перемотали
			continue
		if _run(String(e[1])):
			e[2] = true
			history.append("%d:%s" % [day, e[1]])
	# заморозок: растёт к ночи и сходит к утру
	if frost_on and h >= 8.5 and h < 20.0:
		frost_on = false
		frost_goal = 0.0
	weather.frost = move_toward(float(weather.frost), frost_goal, dh * 0.8)

func _run(kind: String) -> bool:
	match kind:
		"howl":
			return howl()
		"windfall":
			return windfall()
		"frost":
			return frost()
	return false

func howl() -> bool:
	var sfx = main.get("sfx")
	if sfx == null:
		return false
	var hp: Vector3 = main.hero.position
	_howl_dir = rng.randf() * TAU
	sfx._play3d(sfx.howl, hp + Vector3(cos(_howl_dir), 0.04, sin(_howl_dir)) * rng.randf_range(80.0, 130.0), 3.0, rng.randf_range(0.9, 1.05))
	_howl_t = rng.randf_range(5.0, 9.0)
	main._say("Вдалеке воют волки")
	return true

func windfall() -> bool:
	if float(weather.wind) < 0.9 or float(weather.temp) < -20.0:
		return false   # ждём ветра (до конца окна)
	var hero = main.hero
	if hero.state == "dead" or (main.camp != null and main.camp.cabin_ctl != null and main.camp.cabin_ctl.inside):
		return false
	var tw = main.tools_world
	if tw == null:
		return false
	var hp: Vector3 = hero.position
	var yaw: float = hero.body.rotation.y
	for attempt in 8:
		var a := yaw + (0.0 if attempt == 0 else rng.randf_range(-0.9, 0.9))
		var fwd := Vector3(sin(a), 0.0, cos(a))
		var p := hp + fwd * rng.randf_range(20.0, 30.0)
		var lim: float = float(main.SIZE) * 0.5 - 8.0
		if absf(p.x) > lim or absf(p.z) > lim:
			continue
		p.y = main.ground_at(p.x, p.z)
		if p.y < main.WATER_Y + 0.8 or main.zone(p.x, p.z) == 2:
			continue
		if main.camp != null and main.camp.overlaps(p.x, p.z, 4.0):
			continue
		# Одно настоящее дерево падает поперёк пути (ствол с кроной, пень на месте) — через ту же валку, что и
		# топор: никаких стопок одинаковых брёвен. Не ближе 80 м к прошлому бурелому и не в воде/болоте.
		if _last_windfall.distance_to(p) < 80.0:
			continue
		var rec: Array = tw.find_tree(p, 14.0)
		if rec.is_empty() or tw.is_young(rec):
			continue
		var to: Vector3 = (rec[2] as Transform3D).origin
		if to.y < main.WATER_Y + 0.8 or main.zone(to.x, to.z) == 2:
			continue
		var axis := Vector3(fwd.z, 0.0, -fwd.x)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var fake := to - axis * side * 6.0   # дерево валится от этой точки, т. е. вдоль оси поперёк тропы
		if not tw.chop_tree(rec, fake, 1):
			var f = tw.fells.get(int(rec[4]), null)
			if f == null:
				continue
			f.hits = maxi(int(f.need) - 1, 0)
			tw.chop_tree(rec, fake, 2)
		_last_windfall = p
		if main.get("sfx") != null:
			main.sfx.play_at("crack", p + Vector3(0, 2, 0), 8.0, 0.9)
		main._say("Неподалёку с треском упало дерево: путь впереди перекрыт")
		return true
	return false

func frost() -> bool:
	frost_on = true
	frost_goal = rng.randf_range(0.6, 1.0)
	main._say("К ночи холодает: ждите заморозок. Оденьтесь теплее и держитесь у огня")
	return true

func _process(delta: float) -> void:
	if _howl_t > 0.0:
		_howl_t -= delta
		if _howl_t <= 0.0 and main != null and main.get("sfx") != null:
			var hp: Vector3 = main.hero.position
			var a := _howl_dir + rng.randf_range(-0.5, 0.5)
			main.sfx._play3d(main.sfx.howl, hp + Vector3(cos(a), 0.04, sin(a)) * rng.randf_range(100.0, 150.0), 0.0, rng.randf_range(1.0, 1.15))

func to_save() -> Dictionary:
	return {"day": plan_day, "plan": plan.duplicate(true), "frost_on": frost_on, "frost_goal": frost_goal, "frost": float(weather.frost) if weather != null else 0.0}

func from_save(d: Dictionary) -> void:
	plan_day = int(d.get("day", -1))
	plan = []
	for e in d.get("plan", []):
		plan.append([float(e[0]), String(e[1]), bool(e[2])])
	frost_on = bool(d.get("frost_on", false))
	frost_goal = float(d.get("frost_goal", 0.0))
	if weather != null:
		weather.frost = float(d.get("frost", 0.0))
