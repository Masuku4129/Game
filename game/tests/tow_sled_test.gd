extends SceneTree
## Верёвка и сани: тушу и сани тащат за героем, на сани грузят тушу и вещи, при сохранении всё снимается.
##   godot --headless --script res://tests/tow_sled_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _flat(p: Vector3, r: float) -> bool:
	return not main.blocked(p.x, p.z, 1.0) and main.height(p.x, p.z) > main.water_level(p.x, p.z) + 0.5

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var tow = main.tow
	_check(tow != null, "модуль буксировки создан")
	var base: Vector3 = main.hero.position
	# чистая площадка без деревьев и воды: ход верёвки проверяем там
	var half: float = float(main.SIZE) * 0.5
	var found := false
	var gx := -half + 60.0
	while gx < half - 60.0 and not found:
		var gz := -half + 60.0
		while gz < half - 60.0 and not found:
			var ok := true
			for dx in range(-25, 26, 5):
				for dz in range(-5, 6, 5):
					var px: float = gx + dx
					var pz: float = gz + dz
					if main.blocked(px, pz, 1.0) or main.height(px, pz) < main.water_level(px, pz) + 0.6:
						ok = false
			if ok:
				base = Vector3(gx, main.height(gx, gz), gz)
				found = true
			gz += 25.0
		gx += 25.0
	_check(found, "найдена чистая площадка")
	main.hero.position = base
	main.hero.state = "walk"
	main.weather.ice = 0.0
	# --- туша оленя ---
	var dp := base + Vector3(3, 0, 0)
	var a: Node3D = main.animals._spawn("deer", dp, 1.0, -1)
	a.kill()
	await create_timer(1.2).timeout   # сетка зверей перестраивается раз в 0,75 с
	main.inv = {}
	_check(tow.label() == "", "без верёвки тащить нельзя")
	main.inv = {"rope": 1}
	_check(tow.label() == "Привязать тушу", "с верёвкой рядом с тушей — «Привязать тушу» (%s)" % tow.label())
	tow.press()
	_check(tow.t_kind == "carcass", "туша привязана")
	_check(tow.speed_k() < 1.0, "ходьба замедлена (%.2f)" % tow.speed_k())
	# уходим на 12 м: туша должна идти следом
	var far: Vector3 = base + Vector3(15, 0, 0)
	for i in 60:   # герой идёт 3 м/с: верёвка не должна рваться
		main.hero.position = base + Vector3(0.3 * float(i + 1) - 0.3, 0, 0)
		tow._process(0.1)
	far = main.hero.position
	var dd := Vector2(a.position.x - far.x, a.position.z - far.z).length()
	_check(dd < tow.ROPE_LEN + 0.6, "туша следует за героем (%.1f м)" % dd)
	tow.release("")
	_check(tow.t_kind == "", "туша отвязана")
	# --- сани ---
	main.hero.position = base
	var sp := base + Vector3(-4, 0, 0)
	var s: Dictionary = main.camp.place("sled", sp, 0.0)
	_check(not s.is_empty() and s.get("node") != null, "сани поставлены")
	_check(float(s["cap"]) >= 80.0, "у саней есть хранилище")
	main.inv = {"firewood": 4}
	main.camp.to_store(s, "firewood", 4)
	_check(int(s["store"].get("firewood", 0)) == 4, "груз погружен на сани")
	var acts: Array = tow.sled_actions(s)
	_check(acts.size() >= 1 and String(acts[0][0]) == "Взять сани на верёвку", "в меню саней есть «Взять на верёвку»")
	acts[0][1].call()
	_check(tow.t_kind == "sled", "сани привязаны")
	_check(tow.speed_k() < 0.92, "гружёные сани замедляют сильнее пустых (%.2f)" % tow.speed_k())
	for i in 80:
		main.hero.position = base + Vector3(-0.25 * float(i + 1), 0, 0)
		tow._process(0.1)
	var sd := Vector2(s["pos"].x - main.hero.position.x, s["pos"].z - main.hero.position.z).length()
	_check(sd < tow.ROPE_LEN + 0.6, "сани следуют за героем (%.1f м)" % sd)
	_check(absf(s["node"].position.x - s["pos"].x) < 0.01, "узел саней там же, где постройка")
	tow.release("")
	# брёвна на санях: с плеча в хранилище и обратно на землю
	main.inv = {"log": 2}
	main.hero.tools.held = "log"
	main.hero.tools.logs = 2
	main.camp.to_store(s, "log", 2)
	_check(int(s["store"].get("log", 0)) == 2, "два бревна с плеча погружены на сани (%d)" % int(s["store"].get("log", 0)))
	_check(main.hero.tools.held == "" and int(main.inv.get("log", 0)) == 0, "плечо свободно после погрузки")
	main.camp.from_store(s, "log", 1)
	_check(int(s["store"].get("log", 0)) == 1, "бревно снято с саней")
	_check(main.camp._near_logs().size() >= 1, "снятое бревно лежит на земле рядом")
	# --- туша на сани ---
	a.position = Vector3(s["pos"].x + 1.0, a.position.y, s["pos"].z)
	tow.load_carcass(s, a)
	_check(tow.loaded.size() == 1, "туша погружена на сани")
	for i in 5:
		tow._process(0.1)
	_check(Vector2(a.position.x - s["pos"].x, a.position.z - s["pos"].z).length() < 0.2, "туша лежит на санях")
	# сохранение: туша снята, верёвки нет
	tow.settle()
	_check(tow.loaded.is_empty() and tow.t_kind == "", "перед сохранением всё снято")
	_check(Vector2(a.position.x - s["pos"].x, a.position.z - s["pos"].z).length() > 0.8, "туша снята рядом с санями")
	var snap: Dictionary = main.camp.to_save()
	_check(JSON.stringify(snap).find("sled") >= 0, "сани есть в сохранении")
	print("TOW_SLED_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
