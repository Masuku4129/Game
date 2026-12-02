extends SceneTree
## Брёвна: герой не проходит сквозь высокое бревно (капсула вдоль оси), низкое (< LOG_STEP) переступает без
## застревания, высокое можно перелезть (hop) и не застрять; звери (blocked без высоты) бревно обходят;
## бревно на земле (world_tools._spawn_log) твёрдое и снимается при подборе; валежник/мшистая валежина из
## GLB получают капсулу по размеру меша; гребень бобровой плотины остаётся проходимым.
##   godot --headless --path . --script res://tests/log_collision_test.gd

var fails := 0
var main: Node3D
var hero

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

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
	for i in 20:
		await process_frame
	hero = main.hero
	hero.set_process(false)
	hero.state = "walk"
	hero.cam_yaw = 0.0
	main.creative_mode = false
	await _test_synthetic()
	await _test_ground_logs()
	await _test_world_logs()
	_test_glb_fit()
	print("log_collision_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

func _flat() -> Vector3:
	for r in range(4, 160, 3):
		for k in 24:
			var a := TAU * k / 24.0
			var p := Vector3(cos(a) * r, 0, sin(a) * r)
			if main.height(p.x, p.z) < main.WATER_Y + 1.5:
				continue
			var ok := true
			for dx in range(-8, 9, 2):
				for dz in range(-8, 9, 2):
					var q := p + Vector3(dx, 0, dz)
					if main.blocked(q.x, q.z, 0.8) or main.ground_normal(q.x, q.z).y < 0.985 or main.height(q.x, q.z) < main.WATER_Y + 1.0 or main.solid_top(q.x, q.z) > -1e8:
						ok = false
			if ok:
				p.y = main.height(p.x, p.z)
				return p
	return Vector3(0, main.height(0, 0), 0)

func _log(c: Vector3, ang: float, half: float, r: float) -> Array:
	var ax := Vector3(cos(ang), 0, sin(ang))
	var sd := [1, c - ax * half + Vector3(0, r * 0.92, 0), c + ax * half + Vector3(0, r * 0.92, 0), r, 0.0]
	main._add_solid(sd)
	return sd

func _unlog(sd: Array) -> void:
	for arr: Array in main.solids.values():
		arr.erase(sd)

## Ведём героя секунду за секундой: вернуть [проникновение_max, был_hop, дошёл_до_цели_шагов, застрял].
func _run_hero(start: Vector3, dir: Vector3, secs: float) -> Dictionary:
	hero.position = Vector3(start.x, main.ground_at(start.x, start.z), start.z)
	hero.vel = Vector3.ZERO
	hero.airborne = false
	hero.sliding = 0.0
	hero._vault_t = -1.0
	hero.crouch = false
	main.stamina = 1.0
	hero.move_vec = Vector2(dir.x, dir.z)   # cam_yaw = 0: вектор джойстика = мировое направление
	var pen_max := 0.0   # проникновение, державшееся дольше 8 кадров подряд (спуск с бревна выталкивает 2-3 кадра)
	var pen_run := 0
	var hopped := false
	var still := 0
	var maxstill := 0
	var prev: Vector3 = hero.position
	for i in int(secs * 60.0):
		hero._process_main(1.0 / 60.0)
		if hero.hopping():
			hopped = true
		else:
			var pen: Vector3 = main._cap_pen(hero.position.x, hero.position.z, 0.32, hero.position.y)
			pen_run = pen_run + 1 if pen.z > 0.06 else 0
			if pen_run > 8:
				pen_max = maxf(pen_max, pen.z)
		var mv := Vector2(hero.position.x - prev.x, hero.position.z - prev.z).length()
		still = still + 1 if mv < 0.002 else 0
		maxstill = maxi(maxstill, still)
		prev = hero.position
	hero.move_vec = Vector2.ZERO
	return {"pen": pen_max, "hop": hopped, "maxstill": maxstill, "pos": hero.position}

func _test_synthetic() -> void:
	var c := _flat()
	# --- высокое бревно: r = 0,34 (верх 0,6 м над землёй), длина 4 м вдоль X ---
	var tall := _log(c, 0.0, 2.0, 0.34)
	var dirs := {"с севера": Vector3(0, 0, 1), "с юга": Vector3(0, 0, -1), "с торца запад": Vector3(1, 0, 0), "с торца восток": Vector3(-1, 0, 0), "по диагонали": Vector3(0.7, 0, 0.7)}
	for name: String in dirs:
		var dir: Vector3 = dirs[name]
		var st: Vector3 = c - dir * 3.0
		var res := await _run_hero(st, dir, 5.0)
		print("LOGTEST tall ", name, " pen_max=", snappedf(res["pen"], 0.001), " hop=", res["hop"], " maxstill_frames=", res["maxstill"])
		_check(res["pen"] < 0.06, "высокое бревно %s: герой вошёл в бревно (проникновение %.2f м)" % [name, res["pen"]])
		_check(res["hop"] or name.begins_with("с торца") or name == "по диагонали", "высокое бревно %s: перелезть не удалось" % name)
		_check(res["maxstill"] < 200, "высокое бревно %s: герой застрял на %d кадров" % [name, res["maxstill"]])
	# звери: blocked без высоты — бревно непроходимо, рядом свободно
	_check(main.blocked(c.x, c.z, 0.4), "звери: центр высокого бревна непроходим")
	_check(main.blocked(c.x + 1.0, c.z + 0.5, 0.4), "звери: бок бревна непроходим (радиус 0,4)")
	_check(not main.blocked(c.x, c.z + 2.0, 0.4), "звери: в 2 м от оси свободно")
	_unlog(tall)
	# --- низкое бревно: r = 0,12 (верх 0,22 м) — переступают, не застревая ---
	var low := _log(c, 0.0, 2.0, 0.12)
	for name: String in dirs:
		var dir2: Vector3 = dirs[name]
		var res2 := await _run_hero(c - dir2 * 3.0, dir2, 5.0)
		var moved: float = Vector2(res2["pos"].x - c.x, res2["pos"].z - c.z).length()
		print("LOGTEST low ", name, " pen_max=", snappedf(res2["pen"], 0.001), " hop=", res2["hop"], " end_dist=", snappedf(moved, 0.1))
		_check(not res2["hop"], "низкое бревно %s: герой лез, а должен переступать" % name)
		_check(res2["pen"] < 0.01, "низкое бревно %s: блокирует" % name)
		_check(moved > 3.5, "низкое бревно %s: герой не прошёл (%.1f м от центра)" % [name, moved])
	_check(not main.blocked(c.x, c.z, 0.4), "звери: низкое бревно не препятствие")
	_unlog(low)

func _test_ground_logs() -> void:
	var wt = main.tools_world
	if wt == null:
		for ch in main.get_children():
			if ch.has_method("_spawn_log"):
				wt = ch
	_check(wt != null, "world_tools найден")
	if wt == null:
		return
	var c := _flat()
	# толстое бревно (после рубки сосны) 1,25 м, r 0,26: твёрдое
	wt._spawn_log(c, Vector3(1, 0, 0), 1.25, 0.26, Color(0.4, 0.3, 0.2))
	var it: Dictionary = wt.items.back()
	_check(it.has("solid"), "бревно на земле получило твёрдое тело")
	_check(main.blocked(c.x, c.z, 0.4), "звери: бревно-ресурс непроходимо")
	var res: Dictionary = await _run_hero(c + Vector3(0, 0, -3), Vector3(0, 0, 1), 4.0)
	print("LOGTEST ground_log pen_max=", snappedf(res["pen"], 0.001), " hop=", res["hop"])
	_check(res["pen"] < 0.06, "бревно-ресурс: герой вошёл сквозь бревно")
	# подобрали: тело исчезает
	wt.take_item(it)
	_check(not main.blocked(c.x, c.z, 0.4), "после подбора бревно не блокирует")
	_check(main.solid_top(c.x, c.z) < -1e8, "после подбора опоры нет")
	# тонкое (r 0,13) переступают
	wt._spawn_log(c, Vector3(1, 0, 0), 1.25, 0.13, Color(0.4, 0.3, 0.2))
	var it2: Dictionary = wt.items.back()
	var res2: Dictionary = await _run_hero(c + Vector3(0, 0, -3), Vector3(0, 0, 1), 4.0)
	_check(not res2["hop"] and res2["pos"].z > c.z + 1.0, "тонкое бревно переступают (z=%.1f)" % (res2["pos"].z - c.z))
	wt.take_item(it2)

func _test_world_logs() -> void:
	# реальные брёвна мира: валежины и валежник (r > 0,2). Для каждого — подход герою перпендикулярно оси.
	var seen := {}
	var tested := 0
	var kinds := 0
	var near: Vector3 = hero.position
	for k in main.solids.keys():
		for sd in main.solids[k]:
			if int(sd[0]) != 1 or float(sd[3]) > main.LOG_CAP_RMAX or float(sd[3]) <= 0.2 or seen.has(sd):
				continue
			seen[sd] = true
			kinds += 1
	print("LOGTEST world_logs_tall=", kinds)
	var list: Array = seen.keys()
	list.sort_custom(func(a, b): return Vector2(a[1].x, a[1].z).length() < Vector2(b[1].x, b[1].z).length())
	for sd: Array in list:
		if tested >= 8:
			break
		var a: Vector3 = sd[1]
		var b: Vector3 = sd[2]
		var mid := (a + b) * 0.5
		if absf(mid.x) > 200.0 or absf(mid.z) > 200.0 or main.water_level(mid.x, mid.z) > mid.y - 0.2:
			continue
		var ax := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var perp := Vector3(-ax.z, 0, ax.x)
		var st := mid - perp * 2.5
		if main.blocked(st.x, st.z, 0.5) or main.height(st.x, st.z) < main.WATER_Y + 0.5:
			continue
		var res := await _run_hero(st, perp, 3.0)
		tested += 1
		print("LOGTEST world r=", snappedf(sd[3], 0.01), " len=", snappedf(a.distance_to(b), 0.1), " pen_max=", snappedf(res["pen"], 0.001), " hop=", res["hop"])
		_check(res["pen"] < 0.06, "мировое бревно: герой прошёл сквозь (проникновение %.2f м)" % res["pen"])
	_check(tested >= 1 or kinds == 0, "проверено мировых брёвен: %d" % tested)

func _test_glb_fit() -> void:
	# капсула валежника из GLB совпадает с размером меша (радиус ~ половина высоты/ширины)
	for kind: String in ["windfall", "mosslog"]:
		var vars: Array = main._variants(kind)
		if vars.is_empty():
			continue
		var before := 0
		for kk in main.solids.keys():
			before += main.solids[kk].size()
		var t := Transform3D(Basis().scaled(Vector3(1.0, 1.0, 1.0)), Vector3(500.0, 0.0, 500.0))
		main._add_log_solid(t, vars[0], kind)
		var sd: Array = main.solids[Vector2i(floori(500.0 / 8.0), floori(500.0 / 8.0))].back()
		var bd: AABB = (vars[0][0] as Mesh).get_aabb()
		var len: float = (sd[1] as Vector3).distance_to(sd[2])
		print("LOGTEST glb ", kind, " mesh=", bd.size, " capsule_r=", snappedf(sd[3], 0.01), " len=", snappedf(len, 0.1))
		_check(float(sd[3]) > 0.08 and float(sd[3]) <= main.LOG_CAP_RMAX, "%s: радиус капсулы в разумных пределах" % kind)
		_check(len > 0.6 * maxf(bd.size.x, bd.size.z) - 0.5, "%s: длина капсулы по меша" % kind)
		_unlog(sd)
	# гребень плотины (r 1,2) не блокирует
	var dam := [1, Vector3(520, 0, 520), Vector3(524, 0, 520), 1.2, 0.0]
	main._add_solid(dam)
	_check(not main.blocked(522.0, 520.0, 0.32, 0.0), "гребень плотины проходим")
	_unlog(dam)
