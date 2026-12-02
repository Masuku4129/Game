extends SceneTree
## Гроза и события дня: молнии (цели, риск для героя, укрытия, безопасный режим), гром с задержкой по расстоянию,
## звук в sfx, поджог (сухо / под дождём), события дня (вой, бурелом, заморозок), сохранение.
##   godot --headless --path . --script res://tests/storm_test.gd
var fails := 0
var m: Node3D
var storm
var fire

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok:   ", msg)

func _boot() -> Node3D:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	var w := 0
	while not scene.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 30:
		await process_frame
	return scene

func _storm_wx() -> void:
	var w = m.weather
	m.day_count = 39
	m.t_hours = 15.0
	w.next_change = 9999.0
	w.cloud = 1.0
	w.t_cloud = 1.0
	w.wind = 2.0
	w.t_wind = 2.0
	w.precip = 0.3
	w.t_precip = 0.3
	w.wet = 0.0
	w.temp = 18.0
	w.gust_timer = 999.0

func _find_spot(open: bool) -> Vector3:
	for i in 4000:
		var x := randf_range(-200.0, 200.0)
		var z := randf_range(-200.0, 200.0)
		var fd: float = m.forest_density(x, z)
		if m.ground_at(x, z) < m.WATER_Y + 1.0:
			continue
		if open and fd < 0.12 and m.nearest_tree(Vector3(x, 0, z), 14.0) == Vector3.INF:
			return Vector3(x, m.ground_at(x, z), z)
		if not open and fd > 0.8 and m.nearest_tree(Vector3(x, 0, z), 6.0) != Vector3.INF:
			return Vector3(x, m.ground_at(x, z), z)
	return Vector3.INF

func _hero_hits(n: int) -> int:
	var k := 0
	for i in n:
		var t: Array = storm.pick_target(m.hero.position)
		if int(t[1]) == 2:
			k += 1
	return k

func _run() -> void:
	var SV = load("res://scripts/save.gd")
	OS.set_environment("SAVE_AUTO", "new")
	SV.delete_save()
	m = await _boot()
	storm = m.weather.storm
	fire = m.weather.fire
	seed(7)
	_storm_wx()
	_c(m.weather.storm_k() > 0.9, "гроза определяется по тучам и ветру (%.2f)" % m.weather.storm_k())
	m.weather.cloud = 0.3
	_c(m.weather.storm_k() == 0.0, "ясно — грозы нет")
	_storm_wx()
	m.weather.temp = -5.0
	_c(m.weather.storm_k() == 0.0, "в мороз молний нет (метель)")
	_storm_wx()
	_c(storm._lazy(), "гроза инициализирована")
	var sy: Dictionary = m.sfx.synth
	_c(sy.has("thunder_near") and sy.has("thunder_far") and (sy["thunder_far"] as AudioStreamWAV).data.size() > 20000, "гром есть в sfx")
	# --- риск героя
	var open := _find_spot(true)
	var forest := _find_spot(false)
	print("открытое: ", open, " лес: ", forest)
	_c(open != Vector3.INF and forest != Vector3.INF, "найдены открытое место и лес")
	m.creative_mode = false
	m.hero.position = open
	var r_open: float = storm.hero_risk()
	m.hero.position = forest
	var r_forest: float = storm.hero_risk()
	print("риск открытое %.4f, лес %.4f" % [r_open, r_forest])
	_c(r_open > r_forest * 8.0 and r_open > 0.003, "на открытом риск выше леса (%.4f против %.4f)" % [r_open, r_forest])
	m.hero.position = open
	var sh: Dictionary = m.camp.place("leanto", open + Vector3(0.0, 0.0, 0.0), 0.0)
	var r_shel: float = storm.hero_risk()
	_c(r_shel < r_open * 0.5, "в шалаше риск ниже (%.4f)" % r_shel)
	m.camp.remove(sh)
	var in_water: float = m.hero.swimb
	m.hero.swimb = 1.0
	_c(storm.hero_risk() > r_open, "в воде риск выше")
	m.hero.swimb = in_water
	var hits_open := _hero_hits(3000)
	m.hero.position = forest
	var hits_forest := _hero_hits(3000)
	print("попаданий в героя из 3000: открытое %d, лес %d" % [hits_open, hits_forest])
	_c(hits_open > hits_forest, "выбор цели чаще падает на героя в поле")
	m.creative_mode = true
	m.hero.position = open
	_c(storm.hero_risk() == 0.0, "в творческом режиме риск 0")
	m.creative_mode = false
	# --- цели: высокое дерево
	var far: Array = storm.pick_target(forest)
	_c(far.size() == 2 and (far[0] as Vector3).is_finite(), "цель выбрана")
	var trees := 0
	var n_tests := 60
	for i in n_tests:
		var t: Array = storm.pick_target(open)
		if int(t[1]) == 1:
			trees += 1
	_c(trees > n_tests / 3, "чаще всего бьёт в деревья (%d из %d)" % [trees, n_tests])
	# --- удар в героя
	m.hero.position = open
	m.health = 1.0
	m.creative_mode = false
	storm.strike(open + Vector3(0.5, 0, 0.0), 2)
	_c(float(m.health) < 0.7, "прямой удар ранит героя (%.2f)" % float(m.health))
	_c(m.injuries.has("ожог от молнии"), "ожог от молнии записан")
	m.health = 1.0
	m.creative_mode = true
	storm.strike(open, 2)
	_c(float(m.health) >= 0.999, "в творческом режиме молния не ранит")
	m.creative_mode = false
	m.health = 1.0
	# близкий удар сбоку: слабее
	m.hero.position = open
	storm.strike(open + Vector3(8.0, 0, 0.0), 1)
	_c(float(m.health) < 1.0 and float(m.health) > 0.7, "ток по земле ранит слабее (%.2f)" % float(m.health))
	m.health = 1.0
	# далёкий удар не ранит
	storm.strike(open + Vector3(120.0, 0, 0.0), 0)
	_c(float(m.health) >= 0.999, "далёкая молния безвредна")
	# --- гром с задержкой
	for i in 6:
		storm.th_on[i] = 0
	storm.strike(open + Vector3(200.0, 0, 0.0), 0)
	var tmax := 0.0
	for i in 6:
		if storm.th_on[i] != 0:
			tmax = maxf(tmax, storm.th_t[i])
	storm.strike(open + Vector3(30.0, 0, 0.0), 0)
	var tmin := 99.0
	for i in 6:
		if storm.th_on[i] != 0:
			tmin = minf(tmin, storm.th_t[i])
	print("задержка грома: далеко %.2f с, близко %.2f с" % [tmax, tmin])
	_c(tmax > 1.4 and tmin < 0.2, "гром идёт с задержкой по расстоянию")
	# воспроизведение: после задержки очередь пустеет
	m.weather.cloud = 0.0   # без новых молний
	for i in 60:
		storm._process(0.1)
	_c(not storm._any_thunder(), "гром отыгран")
	# --- гроза идёт сама (60 c реального времени)
	_storm_wx()
	m.weather.temp = 18.0
	m.hero.position = forest
	m.health = 1.0
	var s0: int = storm.strikes
	for i in 900:
		m.weather.cloud = 1.0
		m.weather.wind = 2.0
		m.weather.temp = 18.0
		storm._process(0.1)
		m.health = 1.0
	_c(storm.strikes - s0 >= 3, "за 90 с грозы случилось несколько молний (%d)" % (storm.strikes - s0))
	# --- поджог: сухо / дождь
	var dry_n := 0
	var wet_n := 0
	var tp: Vector3 = Vector3.INF
	for i in 400:
		var t: Array = storm.pick_target(open)
		if int(t[1]) == 1 and fire._fuel(fire.idx_of(t[0].x, t[0].z)) >= 0.4:
			tp = t[0]
			break
	_c(tp != Vector3.INF, "найдено дерево-цель")
	m.weather.wet = 0.0
	m.weather.precip = 0.2
	m.weather.temp = 18.0
	for i in 150:
		fire.from_save({})
		if fire.ignite_at(tp, 0.8):
			dry_n += 1
	m.weather.wet = 1.0
	m.weather.precip = 1.0
	for i in 150:
		fire.from_save({})
		if fire.ignite_at(tp, 0.8):
			wet_n += 1
	fire.from_save({})
	print("поджигов из 150: сухо %d, ливень %d" % [dry_n, wet_n])
	_c(dry_n > 20 and wet_n < dry_n / 3, "сухая гроза поджигает чаще ливня (%d против %d)" % [dry_n, wet_n])
	# --- события дня
	var ev = m.weather.events
	ev._plan_day(12)
	var p1: Array = ev.plan.duplicate(true)
	ev._plan_day(12)
	_c(str(p1) == str(ev.plan), "план дня детерминирован: " + str(p1))
	var kinds := {}
	for d in range(1, 120):
		ev._plan_day(d)
		for e: Array in ev.plan:
			kinds[e[1]] = int(kinds.get(e[1], 0)) + 1
	print("события за 120 дней: ", kinds)
	_c(kinds.has("howl") and kinds.has("windfall") and kinds.has("frost"), "все три вида событий случаются")
	_c(ev.howl(), "вой работает")
	_storm_wx()
	m.weather.wind = 1.5
	m.hero.position = _find_spot(false)   # падает настоящее дерево: нужен лес рядом
	var logs0: int = m.tools_world.fells.size()
	_c(ev.windfall(), "упавшее дерево: событие сработало")
	_c(m.tools_world.fells.size() == logs0 + 1, "упало одно настоящее дерево (+%d), а не стопка брёвен" % (m.tools_world.fells.size() - logs0))
	m.day_count = 40
	m.t_hours = 21.5
	
	ev.frost()
	for i in 12:
		m.weather.step(0.25)
		ev.advance(0.0)
	_c(m.weather.frost > 0.5, "заморозок нарастает (%.2f)" % m.weather.frost)
	# сохранение событий и грозы
	var sv: Dictionary = fire.to_save()
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(sv))
	var fr: float = m.weather.frost
	m.weather.frost = 0.0
	fire.from_save(parsed)
	_c(absf(m.weather.frost - fr) < 0.01, "заморозок сохраняется (%.2f)" % m.weather.frost)
	_c(parsed.has("storm") and parsed.has("events"), "в разделе wild есть гроза и события")
	print("итого провалов: ", fails)
	quit(1 if fails > 0 else 0)
