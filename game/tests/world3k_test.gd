extends SceneTree
## Карта «Станция» 3×3 км: фиксированный мир, дорога от края к станции, потоковый рельеф.
var fails := 0
func _ok(c: bool, t: String) -> void:
	print(("ok   " if c else "FAIL ") + t)
	if not c:
		fails += 1
func _initialize() -> void:
	OS.set_environment("STATION", "1")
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
	m.wscene.stage_max.clear()
	var n0: int = m.wscene.tiles.size()
	m.hero.position = Vector3(-170, m.height(-170, 215) + 1.0, 215)
	var t0 := Time.get_ticks_msec()
	for _i in 600:
		await process_frame
		if m.wscene.stream.queue.is_empty() and m.wscene.loaded(-170, 215):
			break
	print("перенос: чанков было %d стало %d, %d мс" % [n0, m.wscene.tiles.size(), Time.get_ticks_msec() - t0])
	print("худшие куски этапов, мкс: ", m.wscene.stage_max)
	_ok(m.wscene.loaded(-170, 215), "чанк под героем загружен")
	_ok(not m.wscene.loaded(0, 1340), "дальний чанк выгружен")
	_ok(m.wscene.tiles.size() < 40, "в памяти ограниченное число чанков (%d)" % m.wscene.tiles.size())
	# срубленное дерево не возвращается после выгрузки и повторной загрузки чанка
	var home := Vector3(-170, m.height(-170, 215) + 1.0, 215)
	m.hero.position = home
	for _i in 200:
		await process_frame
	var victim: Array = []
	for gk in m.tree_grid:
		if absf(gk.x * 16.0 - home.x) < 60.0 and absf(gk.y * 16.0 - home.z) < 60.0 and not (m.tree_grid[gk] as Array).is_empty():
			victim = m.tree_grid[gk][0]
			break
	_ok(not victim.is_empty(), "рядом есть деревья для рубки")
	if not victim.is_empty():
		var vo: Vector3 = (victim[2] as Transform3D).origin
		m.tools_world._hide_tree(victim, false)
		m.hero.position = Vector3(-170, m.height(-170, 215 + 700) + 1.0, 915)
		for _i in 400:
			await process_frame
		m.hero.position = home
		for _i in 600:
			await process_frame
			if m.wscene.loaded(vo.x, vo.z) and m.wscene.stream.queue.is_empty():
				break
		var back := false
		for gk in m.tree_grid:
			for rec: Array in m.tree_grid[gk]:
				var ro: Vector3 = (rec[2] as Transform3D).origin
				if ro.y > -400.0 and absf(ro.x - vo.x) < 0.05 and absf(ro.z - vo.z) < 0.05:
					back = true
		_ok(not back, "срубленное дерево не выросло заново")
	# станция: вход, вещи внутри, выход
	_ok(m.station != null, "станция создана")
	m.hero.position = m.station.door_world() + Vector3(0, 0.3, -0.2)
	for _i in 120:
		await process_frame
	_ok(m.station.action_label() == "Войти на станцию", "у двери — кнопка входа (%s)" % m.station.action_label())
	m.station.enter()
	for _i in 30:
		await process_frame
	_ok(m.station.inside and m.hero._in_cabin(), "герой внутри станции")
	_ok(m.station.actions().size() >= 1, "внутри есть действия: %d" % m.station.actions().size())
	var wb: float = m.station.warm_bonus()
	_ok(wb > 0.2, "внутри теплее (%.2f)" % wb)
	m.hero.position = m.station.org + Vector3(m.station.IX - 1.0, 0, -1.6)
	await process_frame
	var inv0: int = int(m.inv.get("bandage", 0))
	for act in m.station.actions():
		if String(act[0]).begins_with("Обыскать шкаф (аптечка"):
			act[1].call()
	_ok(int(m.inv.get("bandage", 0)) >= inv0 + 3 or int(m.inventory.count("bandage") if m.inventory.has_method("count") else 0) >= 3, "шкаф даёт повязки")
	m.station.leave()
	await process_frame
	_ok(not m.station.inside, "вышел обратно")
	_ok(absf(m.hero.position.y - m.ground_at(m.hero.position.x, m.hero.position.z)) < 1.0, "герой снова на земле")
	print("итого провалов: ", fails)
	quit(fails)
