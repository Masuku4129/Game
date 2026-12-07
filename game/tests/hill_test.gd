extends SceneTree
## Карта «Холм»: шоссе, 3,7 км грунтовки на вершину, осень и дождь, поляна.
var fails := 0
func _ok(c: bool, t: String) -> void:
	print(("ok   " if c else "FAIL ") + t)
	if not c:
		fails += 1
func _initialize() -> void:
	OS.set_environment("HILL", "1")
	var m: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(m)
	for _i in 2500:
		await process_frame
		if m.hero != null and m.vehicle != null and m.road != null and m.road.on and m.wscene != null and m.wscene.stream.queue.is_empty():
			break
	await create_timer(1.0).timeout
	_ok(m.gen_ver == 6 and m.streamed, "gen_ver 6, потоковый мир")
	var r = m.road
	_ok(r.dense.size() > 3400 and r.dense.size() < 4100, "длина подъёма %d м (цель ≈3700)" % r.dense.size())
	var top: Vector2 = Road.HILL_TOP
	var ht: float = m.ground_at(top.x, top.y)
	var h0: float = m.ground_at(0.0, 1230.0)
	print("высота вершины %.1f, у развилки %.1f" % [ht, h0])
	_ok(ht - h0 > 70.0, "набор высоты ≥ 70 м (%.0f)" % (ht - h0))
	var maxg := 0.0
	var maxwd := 0.0
	var steep := 0
	for i in range(0, r.dense.size() - 6, 3):
		var p: Vector2 = r.dense[i]
		var q: Vector2 = r.dense[i + 3]
		var ha: float = m.height(p.x, p.y)
		var hb: float = m.height(q.x, q.y)
		maxg = maxf(maxg, absf(hb - ha) / 3.0)
		if absf(hb - ha) / 3.0 > 0.14:
			steep += 1
		maxwd = maxf(maxwd, m.WATER_Y - ha)
	print("макс.уклон %.2f, участков круче 14%%: %d, вода на колее %.2f, ямы %d, брёвна %d, броды %d" % [maxg, steep, maxwd, r.hill_pits.size(), r.hill_logs.size(), r.fords])
	_ok(maxg < 0.22, "продольный уклон < 22%")
	_ok(maxwd < 0.7, "вода на колее мельче 0.7 м")
	# шоссе сухое и ровное
	var wet_road := 0
	for x in range(-1300, 1300, 20):
		if m.ground_at(float(x), Road.zroad(float(x))) < m.WATER_Y + 1.2:
			wet_road += 1
	_ok(wet_road == 0, "шоссе вне воды")
	_ok(absf(m.hero.position.y - m.ground_at(m.hero.position.x, m.hero.position.z)) < 0.5, "герой на земле")
	_ok(m.forest_density(top.x, top.y) < 0.05, "вершина — открытая поляна")
	_ok(m.forest_density(top.x + 400.0, top.y + 200.0) > 0.3 or m.forest_density(top.x - 300.0, top.y + 300.0) > 0.3, "по бокам подъёма — лес")
	_ok(m.weather.autumn_lock and m.weather.snow < 0.01 and m.weather.precip > 0.3, "осень, дождь, снега нет")
	_ok(m.weather.temp > 0.5, "температура выше нуля")
	print("HILL_FAILS=", fails)
	quit(1 if fails > 0 else 0)
