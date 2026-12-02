extends SceneTree
## Подлёдная рыбалка (fishing.gd): толщина льда, прорубь, затягивание, запас рыбы, трещины, оттепель, сохранение.
##   godot --headless --script res://tests/icefishing_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var fs = main.fishing
	var hero = main.hero
	main.creative_mode = false
	main.inv = {"fishing_rod": 1, "axe": 1}
	# --- толщина льда ---
	_check(fs.thickness_cm(0.5, 3.0, 4.0) == 0.0 and fs.thickness_cm(0.84, 3.0, 4.0) == 0.0, "льда нет до 0.85")
	var prev := 0.0
	var mono := true
	for k in 16:
		var ice := 0.85 + float(k) * 0.01
		var cm: float = fs.thickness_cm(ice, 10.0, 10.0)
		if cm < prev - 6.5:   # местная неровность ±3 см, но растёт в целом
			mono = false
		prev = cm
	_check(mono, "толщина растёт с льдом")
	_check(fs.thickness_cm(0.86, 5.0, 5.0) < fs.SAFE_CM, "только что вставший лёд тоньше 12 см")
	_check(fs.thickness_cm(1.0, 5.0, 5.0) > 25.0, "полный лёд толще 25 см")
	# --- метка кнопки ---
	main.weather.ice = 0.88
	hero.on_ice = true
	hero.depth_under_ice = 2.0
	hero.state = "walk"
	_check(fs.ice_label().begins_with("Лёд тонкий"), "тонкий лёд: предупреждение «%s»" % fs.ice_label())
	var n0: int = fs.holes.size()
	fs.ice_action()
	_check(fs.holes.size() == n0 and fs.st == fs.IDLE, "на тонком льду прорубь не рубится")
	main.weather.ice = 1.0
	var lab: String = fs.ice_label()
	_check(lab.begins_with("Прорубь: лёд "), "толстый лёд: «%s»" % lab)
	main.inv = {"fishing_rod": 1}
	_check(fs.ice_label() == "", "без топора и пешни рубить нечем")
	main.inv = {"fishing_rod": 1, "ice_pick": 1}
	_check(fs.ice_label() != "", "пешня годится вместо топора")
	hero.depth_under_ice = 0.4
	_check(fs.ice_label() == "", "на мелководье рубить бессмысленно")
	hero.depth_under_ice = 2.0
	# --- рубка ---
	main.stamina = 1.0
	var s0: float = main.stamina
	fs._begin_cut("new", hero.position + Vector3(1.2, 0, 0))
	_check(fs.st == fs.CUT, "рубка началась")
	var guard := 0
	while fs.st == fs.CUT and guard < 2000:
		fs._cut_step(0.1)
		guard += 1
	_check(fs.holes.size() == 1 and fs.st == fs.IDLE, "прорубь появилась")
	_check(float(main.stamina) < s0, "рубка тратит силы")
	var h: Dictionary = fs.holes[0]
	_check(h["node"] != null and is_instance_valid(h["node"]), "у проруби есть узел")
	# сразу после рубки (герой стоит там же, лунка в 1,3 м): «Удить», второй раз рубить не предлагают
	_check(hero.tools.act != "icecut" and hero.tools.ice_vis == "", "после рубки инструмент убран из руки")
	fs._ice_cache_t = 0.0
	_check(fs.ice_label() == "Удить в проруби", "прорубил → сразу удит: «%s»" % fs.ice_label())
	fs.ice_action()
	_check(fs.st == fs.WAIT and fs.ice_mode and fs.holes.size() == 1, "действие после рубки — леска в проруби, не вторая лунка")
	_check(hero.tools.held == "" and not (fs.rod_pose()).is_empty(), "удочка в руке (хват у героя)")
	fs._stop("")
	# лунка в 2,4 м — ещё «Удить»; в 2,7 м — уже можно рубить новую
	for dd: float in [0.9, 2.4]:
		hero.position = (h["pos"] as Vector3) + Vector3(dd, 0, 0)
		fs._ice_cache_t = 0.0
		_check(fs.ice_label() == "Удить в проруби", "лунка в %.1f м: «%s»" % [dd, fs.ice_label()])
	hero.position = (h["pos"] as Vector3) + Vector3(2.7, 0, 0)
	fs._ice_cache_t = 0.0
	_check(fs.ice_label().begins_with("Прорубь: лёд"), "лунка в 2,7 м: можно новую «%s»" % fs.ice_label())
	# топор при готовой лунке не нужен
	hero.position = (h["pos"] as Vector3) + Vector3(0.9, 0, 0)
	main.inv = {"fishing_rod": 1}
	fs._ice_cache_t = 0.0
	_check(fs.ice_label() == "Удить в проруби", "без топора у готовой лунки удим: «%s»" % fs.ice_label())
	# без удочки: нельзя ни удить, ни рубить вторую
	main.inv = {"axe": 1}
	fs._ice_cache_t = 0.0
	_check(fs.ice_label() == "Нужна удочка (прорубь)", "без удочки: «%s»" % fs.ice_label())
	var nh0: int = fs.holes.size()
	fs.ice_action()
	_check(fs.st == fs.IDLE and fs.holes.size() == nh0, "без удочки вторая лунка не рубится")
	main.inv = {"fishing_rod": 1, "axe": 1}
	fs._ice_cache_t = 0.0
	# --- лов в проруби ---
	main.inv = {"fishing_rod": 1, "axe": 1}
	fs._begin_ice_fish(h)
	_check(fs.st == fs.WAIT and fs.ice_mode, "удочка в проруби")
	var got := 0
	for i in 80:
		if fs.st == fs.IDLE:
			break
		fs.st = fs.BITE
		fs._hook()
		if fs.st == fs.REEL:
			fs.st = fs.IDLE
			fs.ice_mode = false
			h = fs.holes[0]
			fs._begin_ice_fish(h)
	got = int(main.inv.get("fish_raw", 0))
	_check(got >= 1 and got <= 6, "улов ограничен запасом лунки (%d)" % got)
	_check(float(h["fish"]) < 1.0 or fs.st != fs.IDLE, "запас рыбы в лунке кончается")
	fs._stop("")
	# запас восстанавливается со временем
	var f0: float = h["fish"]
	main.t_hours += 4.0
	fs._tick_holes(0.0)
	_check(float(h["fish"]) > f0, "рыба в лунке пополняется")
	# --- затягивание коркой ---
	main.weather.temp = -8.0
	main.weather.ice = 1.0
	h["skin"] = 0.0
	main.t_hours += 8.0
	fs._tick_holes(0.0)
	_check(float(h["skin"]) > 0.4 and float(h["skin"]) < 1.0, "за 8 ч мороза корка растёт (%.2f)" % float(h["skin"]))
	main.t_hours += 10.0
	fs._tick_holes(0.0)
	_check(float(h["skin"]) >= 1.0, "за 18 ч прорубь замёрзла")
	fs._ice_cache_t = 0.0
	hero.position = (h["pos"] as Vector3) + Vector3(0.9, 0, 0)
	_check(fs.ice_label() == "Расчистить прорубь", "замёрзшую можно расчистить: «%s»" % fs.ice_label())
	main.inv = {"fishing_rod": 1}
	fs._ice_cache_t = 0.0
	_check(fs.ice_label().begins_with("Прорубь замёрзла"), "замёрзшая без топора: «%s»" % fs.ice_label())
	fs.ice_action()
	_check(fs.st == fs.IDLE and fs.holes.size() == 1, "без топора замёрзшую не рубят и вторую не делают")
	main.inv = {"fishing_rod": 1, "axe": 1}
	fs.ice_action()
	_check(fs.st == fs.CUT and hero.tools.act == "icecut" and hero.tools.ice_vis == "axe", "расчистка: топор в руке, клип рубки")
	guard = 0
	while fs.st == fs.CUT and guard < 500:
		fs._cut_step(0.1)
		guard += 1
	_check(float(h["skin"]) == 0.0 and fs.holes.size() == 1, "расчистка не создаёт вторую прорубь")
	# замёрзла во время лова — леска смотана
	fs._begin_ice_fish(h)
	h["skin"] = 1.0
	fs.t = 0.0
	fs._start_wait()
	_check(fs.st == fs.IDLE, "затянуло во время лова: удочка смотана")
	h["skin"] = 0.0
	# --- лимит прорубей ---
	for i in 9:
		fs.add_hole(hero.position + Vector3(3 + i * 3, 0, 5))
	_check(fs.holes.size() == fs.HOLE_MAX, "не больше %d прорубей" % fs.HOLE_MAX)
	# --- сохранение ---
	fs.holes[0]["skin"] = 0.37
	fs.holes[0]["fish"] = 2.5
	var snap: Dictionary = JSON.parse_string(JSON.stringify(fs.to_save()))
	fs.from_save(snap)
	_check(fs.holes.size() == fs.HOLE_MAX and absf(float(fs.holes[0]["skin"]) - 0.37) < 0.001 and absf(float(fs.holes[0]["fish"]) - 2.5) < 0.001, "проруби сохранены")
	_check(is_instance_valid(fs.holes[0]["node"]), "после загрузки узлы пересозданы")
	fs.from_save({})
	_check(fs.holes.is_empty(), "пустое сохранение без прорубей")
	# --- трещины около проруби на молодом льду ---
	main.weather.ice = 0.93
	fs.add_hole(hero.position + Vector3(1.0, 0, 0))
	hero.ice_hole_t = 0.0
	hero.vel = Vector3.ZERO
	hero.on_ice = true
	hero.state = "walk"
	for i in 400:
		fs._tick_holes(3.0)
	_check(hero.ice_hole_t <= 0.0, "стоя у лунки (рюкзак, пауза) не проваливаешься: только треск")
	hero.vel = Vector3(1.0, 0, 0)
	for i in 400:
		fs._tick_holes(3.0)
		if hero.ice_hole_t > 0.0:
			break
	hero.vel = Vector3.ZERO
	_check(hero.ice_hole_t > 0.0, "рядом с лункой на тонком льду в движении можно провалиться")
	# --- оттепель: проруби исчезают ---
	hero.ice_hole_t = 0.0
	fs.add_hole(hero.position + Vector3(8.0, 0, 0))
	main.weather.ice = 0.2
	fs._tick_holes(0.1)
	_check(fs.holes.is_empty(), "оттепель убрала проруби")
	# обычный лов при льде не доступен
	main.weather.ice = 0.9
	_check(fs.find_cast() == Vector3.INF, "обычный заброс на льду отключён")
	main.weather.ice = 0.0
	await _test_pack_on_ice()
	print("icefishing_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

## Рюкзак на льду: герой не уходит под лёд (раньше короб опускал героя на дно под льдом) и не проваливается от стояния.
func _test_pack_on_ice() -> void:
	var hero = main.hero
	var fs = main.fishing
	var sp := Vector2.ZERO
	var found := false
	for xi in range(-200, 200, 4):
		for zi in range(-200, 200, 4):
			var d: float = float(main.water_level(xi, zi)) - float(main.ground_at(xi, zi))
			if d > 1.5 and main.lake_k(xi, zi) < 0.5 and not found:
				sp = Vector2(xi, zi)
				found = true
	_check(found, "найдена глубокая вода для льда")
	if not found:
		return
	for ice in [1.0, 0.95, 0.9, 0.86]:
		main.weather.ice = ice
		fs.holes.clear()
		hero.state = "walk"
		hero.ice_hole_t = 0.0
		hero.pack_abort()
		var wl: float = main.water_level(sp.x, sp.y)
		hero.position = Vector3(sp.x, wl, sp.y)
		hero.vel = Vector3.ZERO
		hero.move_vec = Vector2.ZERO
		hero.depth = 0.0
		hero.swimb = 0.0
		hero.airborne = false
		hero.land_t = 0.0
		for i in 30:
			hero._process_main(1.0 / 60.0)
		_check(bool(hero.on_ice), "лёд %.2f: герой на льду" % ice)
		var opened: bool = hero.pack_open()
		_check(opened, "лёд %.2f: рюкзак открывается" % ice)
		var min_y := 1e9
		for i in 600:   # 10 с с открытым рюкзаком
			hero._process_main(1.0 / 60.0)
			fs._tick_holes(1.0 / 60.0)
			min_y = minf(min_y, hero.position.y)
		_check(min_y > wl - 0.08, "лёд %.2f: открытый рюкзак не опускает под лёд (y=%.2f, лёд %.2f)" % [ice, min_y, wl])
		_check(hero.ice_hole_t <= 0.0, "лёд %.2f: стоя с рюкзаком не проваливаешься" % ice)
		hero.pack_abort()
		hero.state = "walk"
