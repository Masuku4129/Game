extends SceneTree
## Карта: туман войны открывает только пройденное, ориентиры видны лишь в исследованном, маска переживает
## сохранение/загрузку и перевод из старого формата; край мира — мягкий (замедление, непроходимость).
##   godot --headless --path . --script res://tests/map_fog_test.gd
var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 40:
		await process_frame
	var fog = main.fog_map()
	var hp: Vector3 = main.hero.position
	# 1) вокруг героя открыто, вдали — нет
	_c(fog.is_explored(hp.x, hp.z), "клетка под героем исследована")
	var far := Vector3(hp.x + 150.0 if hp.x < 0.0 else hp.x - 150.0, 0.0, hp.z)
	_c(not fog.is_explored(far.x, far.z), "далёкая точка скрыта туманом")
	var n0: int = fog.count
	_c(n0 > 10, "открыто больше 10 клеток (%d)" % n0)
	_c(n0 < 120, "открыт только круг вокруг героя, а не вся карта (%d)" % n0)
	# 2) радиус открытия: клетка на 20 м открыта, на 60 м — нет
	_c(fog.is_explored(hp.x + 20.0, hp.z) or fog.is_explored(hp.x - 20.0, hp.z), "20 м от героя открыто")
	_c(not fog.is_explored(hp.x + 60.0, hp.z) and not fog.is_explored(hp.x - 60.0, hp.z), "60 м от героя не открыто")
	# 3) картинка: пиксель открытой клетки непрозрачен и цветной, закрытой — прозрачен
	var tex: Texture2D = fog.texture()
	fog.texture()
	var img: Image = fog.img
	var ix := int((hp.x + 256.0) / 2.0)
	var iz := int((hp.z + 256.0) / 2.0)
	_c(img.get_pixel(ix, iz).a > 0.99, "пиксель карты под героем непрозрачен")
	var fx := int((far.x + 256.0) / 2.0)
	var fz := int((far.z + 256.0) / 2.0)
	_c(img.get_pixel(fx, fz).a < 0.01, "пиксель вдали прозрачен (туман)")
	# 4) шаг героя на 100 м открывает новое; старое остаётся
	var t0 := Vector3(clampf(hp.x + 100.0, -230.0, 230.0), 0.0, hp.z)
	if absf(t0.x - hp.x) < 50.0:
		t0.x = hp.x - 100.0
	t0.y = main.ground_at(t0.x, t0.z)
	main.hero.position = t0
	main.fog_map().reveal(t0)
	_c(fog.count > n0, "после перехода число клеток выросло (%d → %d)" % [n0, fog.count])
	_c(fog.is_explored(hp.x, hp.z), "ранее открытое осталось открытым")
	# 5) ориентиры: костёр рядом с героем виден, в неисследованном — нет
	main.creative_mode = true
	var near_p := Vector3(t0.x + 6.0, main.ground_at(t0.x + 6.0, t0.z), t0.z)
	var s1: Dictionary = main.camp.place("campfire", near_p, 0.0)
	var far_p := Vector3(-t0.x * 0.9 if absf(t0.x) > 60.0 else 200.0, 0.0, t0.z + 150.0 if t0.z < 0.0 else t0.z - 150.0)
	far_p.y = main.ground_at(far_p.x, far_p.z)
	var s2: Dictionary = main.camp.place("cabin", far_p, 0.0)
	var kinds := {}
	for lm: Dictionary in fog.landmarks():
		kinds[String(lm["kind"])] = true
	_c(kinds.has("fire"), "костёр в исследованной зоне есть на карте")
	_c(not kinds.has("cabin"), "изба в неисследованной зоне на карте не показана")
	main.fog_map().reveal(far_p, 30.0)
	kinds = {}
	for lm: Dictionary in fog.landmarks():
		kinds[String(lm["kind"])] = true
	_c(kinds.has("cabin"), "после открытия местности изба появилась на карте")
	# место-локация видно только после посещения
	var sites: Array = main.locations.sites
	if not sites.is_empty():
		sites[0]["seen"] = false
		var has_site := false
		for lm: Dictionary in fog.landmarks():
			if String(lm["kind"]) == "site":
				has_site = true
		_c(not has_site, "непосещённое место не показано")
		sites[0]["seen"] = true
		has_site = false
		for lm: Dictionary in fog.landmarks():
			if String(lm["kind"]) == "site":
				has_site = true
		_c(has_site, "посещённое место показано")
	main.camp.dismantle(s1)
	main.camp.dismantle(s2)
	# 6) сохранение: маска туда-обратно совпадает, повторно тоже
	var before: PackedByteArray = fog.bits.duplicate()
	var cnt: int = fog.count
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fog.to_save()))
	fog.clear()
	_c(fog.count == 0, "после clear карта пуста")
	fog.from_save(saved)
	_c(fog.bits == before and fog.count == cnt, "маска после загрузки совпадает (%d клеток)" % cnt)
	fog.from_save(JSON.parse_string(JSON.stringify(fog.to_save())))
	_c(fog.bits == before, "и после второго круга сохранение–загрузка")
	_c(fog.img.get_pixel(ix, iz).a > 0.99, "картинка восстановлена из маски")
	# 7) перевод старого сохранения (клетки 16 м): клетка "0,0" = мир x,z ∈ [0,16)
	var SV = load("res://scripts/save.gd")
	var old := {"version": 2, "main": {"inv": {}, "worn": {}, "belt": [], "held": "", "explored_map": {"0,0": {"zone": 0}, "-1,-1": {"zone": 1}}}}
	var mig: Dictionary = SV.migrate(old)
	_c(not mig["main"].has("explored_map") and mig["main"].has("fog"), "migrate: explored_map заменён на fog")
	fog.from_save(mig["main"]["fog"])
	_c(fog.count == 8, "две старые клетки 16 м → восемь клеток 8 м (%d)" % fog.count)
	_c(fog.is_explored(4.0, 4.0) and fog.is_explored(-4.0, -4.0) and not fog.is_explored(40.0, 40.0), "старые клетки на своих местах")
	var again: Dictionary = SV.migrate(mig.duplicate(true))
	_c(again["main"]["fog"] == mig["main"]["fog"], "migrate идемпотентна")
	# 8) край мира: туман сгущается, ходьба замедляется, дальше стены не пройти
	_c(main.edge_k(0.0, 0.0) == 0.0 and main.edge_k(250.0, 0.0) >= 0.99 and main.edge_k(150.0, 100.0) == 0.0, "edge_k: 0 в глубине, 1 у края")
	var hero = main.hero
	main.blockers.clear()   # без деревьев на пути: проверяем именно границу мира
	main.solids.clear()
	hero.set_process(false)
	main.creative_mode = false
	hero.state = "walk"
	hero.cam_yaw = -PI * 0.5   # движение «вперёд» (0,-1) → +x
	var half: float = main.SIZE * 0.5
	var z0 := 0.0
	for zc in range(-200, 201, 10):
		var okl := true
		for xx in range(int(half) - 64, int(half) - 4, 4):
			if main.height(float(xx), float(zc)) < main.WATER_Y + 1.2 or main.normal_at(float(xx), float(zc)).y < 0.9 or main.zone(float(xx), float(zc)) == 2:
				okl = false
				break
		if okl:
			z0 = float(zc)
			break
	hero.position = Vector3(half - 60.0, main.ground_at(half - 60.0, z0), z0)
	hero.vel = Vector3.ZERO
	var sp_open := 0.0
	var sp_edge := 0.0
	for i in 600:
		hero.move_vec = Vector2(0, -1)
		hero._process_main(1.0 / 60.0)
		if i == 100:
			sp_open = Vector2(hero.vel.x, hero.vel.z).length()
	sp_edge = Vector2(hero.vel.x, hero.vel.z).length()
	_c(absf(hero.position.x) <= half - 7.9, "герой не вышел за край мира (x=%.1f)" % hero.position.x)
	_c(hero.position.x > half - 30.0, "герой дошёл к краю (x=%.1f)" % hero.position.x)
	print("MAP: клеток=%d край: скорость в глубине %.2f, у края %.2f, x=%.1f" % [fog.count, sp_open, sp_edge, hero.position.x])
	_c(sp_edge < sp_open * 0.6, "у края ходьба заметно замедлена")
	print("map_fog_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(fails)
