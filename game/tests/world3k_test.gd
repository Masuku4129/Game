extends SceneTree
## Карта «Станция» 3×3 км: фиксированный мир, дорога от края к станции, потоковый рельеф.
var fails := 0
func _ok(c: bool, t: String) -> void:
	print(("ok   " if c else "FAIL ") + t)
	if not c:
		fails += 1
func _initialize() -> void:
	var scn: PackedScene = load("res://scenes/main.tscn")
	var m: Node = scn.instantiate()
	root.add_child(m)
	for _i in 1500:
		await process_frame
		if m.hero != null and m.vehicle != null and m.road != null and m.road.on and m.wscene != null and m.wscene.stream.queue.is_empty():
			break
	await create_timer(1.0).timeout
	_ok(m.gen_ver == 5 and m.streamed, "gen_ver 5, потоковый мир")
	_ok(m.map_seed == 20261206, "фиксированное зерно")
	_ok(absf(m.world_half() - 1500.0) < 0.1, "мир 3×3 км (half=%.0f)" % m.world_half())
	var r = m.road
	var a: Vector2 = r.dense[0]
	var b: Vector2 = r.dense[r.dense.size() - 1]
	_ok(a.y > 1300.0, "старт у южного края (z=%.0f)" % a.y)
	_ok(absf(a.distance_to(r.STATION_POS) - 2005.0) < 40.0, "станция в 2 км от старта (%.0f м)" % a.distance_to(r.STATION_POS))
	_ok(b.distance_to(r.STATION_POS) < 90.0, "дорога доходит до станции (%.0f м)" % b.distance_to(r.STATION_POS))
	print("длина дороги: ", r.dense.size(), " м, броды ", r.fords, " насыпи ", r.banks)
	_ok(r.dense.size() > 2200 and r.dense.size() < 4200, "длина дороги 2.2–4.2 км")
	_ok(r.fords >= 1, "брод через реку")
	var maxg := 0.0
	var maxwd := 0.0
	for i in range(0, r.dense.size() - 6, 3):
		var p: Vector2 = r.dense[i]
		var q: Vector2 = r.dense[i + 3]
		var ha: float = m.ground_at(p.x, p.y)
		var hb: float = m.ground_at(q.x, q.y)
		maxg = maxf(maxg, absf(hb - ha) / 3.0)
		maxwd = maxf(maxwd, m.WATER_Y - ha)
	print("макс.уклон %.2f, глубина воды на дороге %.2f" % [maxg, maxwd])
	_ok(maxg < 0.3, "продольный уклон < 0.3")
	_ok(maxwd < 0.7, "вода на дороге мельче 0.7 м")
	# рельеф вокруг: перепад высот в 150 м от дороги
	var hmax := -99.0
	for i in range(0, r.dense.size(), 60):
		var p: Vector2 = r.dense[i]
		hmax = maxf(hmax, m.height(p.x + 120.0, p.y))
		hmax = maxf(hmax, m.height(p.x - 120.0, p.y))
	print("макс.высота у дороги ", hmax)
	_ok(hmax < 40.0, "рельеф у дороги проходим (%.1f)" % hmax)
	var st: Vector2 = r.STATION_POS
	_ok(m.ground_at(st.x, st.y) > m.WATER_Y + 1.5, "станция на сухом месте")
	# герой стоит на земле и не падает
	_ok(absf(m.hero.position.y - m.ground_at(m.hero.position.x, m.hero.position.z)) < 0.5, "герой на земле")
	# стриминг: перенос героя на 800 м, ждём загрузку, выгрузку старого
	var n0: int = m.wscene.tiles.size()
	m.hero.position = Vector3(-170, m.height(-170, 215) + 1.0, 215)
	var t0 := Time.get_ticks_msec()
	for _i in 600:
		await process_frame
		if m.wscene.stream.queue.is_empty() and m.wscene.loaded(-170, 215):
			break
	print("перенос: чанков было %d стало %d, %d мс" % [n0, m.wscene.tiles.size(), Time.get_ticks_msec() - t0])
	_ok(m.wscene.loaded(-170, 215), "чанк под героем загружен")
	_ok(not m.wscene.loaded(0, 1340), "дальний чанк выгружен")
	_ok(m.wscene.tiles.size() < 40, "в памяти ограниченное число чанков (%d)" % m.wscene.tiles.size())
	print("итого провалов: ", fails)
	quit(fails)
