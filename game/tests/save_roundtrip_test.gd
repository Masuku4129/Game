extends SceneTree
## Сохранение → загрузка в НОВОМ мире → сравнение, затем ещё два круга snapshot→apply в том же мире:
## seed и gen_ver, исследованные клетки, подобранные ресурсы, срубленные деревья (и их коллизия), постройки и
## их содержимое, плот, животные (убит/сдвинут), короб. Дублей ресурсов, построек и зверей быть не должно.
##   godot --headless --path . --script res://tests/save_roundtrip_test.gd
var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)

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

func _count_picks(m: Node3D) -> int:
	var n := 0
	for k in m.pickables:
		n += (m.pickables[k] as Array).size()
	return n

func _count_blockers(m: Node3D) -> int:
	var n := 0
	for k in m.blockers:
		n += (m.blockers[k] as Array).size()
	return n

func _hidden_trees(m: Node3D) -> Dictionary:
	var out := {}
	for cell in m.tree_grid.values():
		for rec: Array in cell:
			if (rec[2] as Transform3D).origin.y < -100.0:
				out[int(rec[4])] = true
	return out

func _run() -> void:
	var SV = load("res://scripts/save.gd")
	OS.set_environment("SAVE_AUTO", "new")
	SV.delete_save()
	var a: Node3D = await _boot()
	var seed_a: int = a.map_seed
	var gen_a: int = a.gen_ver
	_c(gen_a >= 2, "новый мир: gen_ver >= 2 (%d)" % gen_a)
	# --- меняем мир ---
	var hp: Vector3 = a.hero.position
	a.fog_map().reveal(hp)
	a.fog_map().reveal(Vector3(hp.x + 60.0, 0.0, hp.z + 40.0), 30.0)
	var picks_before := _count_picks(a)
	var taken := 0
	var taken_keys: Array = []
	for k in a.pickables.keys():
		if taken >= 6:
			break
		for it: Array in (a.pickables[k] as Array):
			var kind := String(it[1])
			if kind in ["berry", "mushroom", "amanita", "twig", "pebble", "flint", "cones"] or true:
				var q: Vector3 = it[0]
				if a.take_pick(it):
					taken += 1
					taken_keys.append(a._pick_key(q, kind))
				break
	_c(taken >= 3, "подобрано ресурсов: %d" % taken)
	var picks_after := _count_picks(a)
	_c(picks_after == picks_before - taken, "ресурсы убраны из мира (%d → %d)" % [picks_before, picks_after])
	# деревья: срубить три стоящих с коллизией
	var felled: Array = []
	for cell in a.tree_grid.values():
		if felled.size() >= 3:
			break
		for rec: Array in cell:
			var kind: String = a.tools_world.kind_of(rec)
			if float(a.BLOCK_R.get(kind, 0.0)) > 0.0 and (rec[2] as Transform3D).origin.y > -100.0 and (rec[2] as Transform3D).basis.x.length() > 0.6:
				felled.append(int(rec[4]))
				a.tools_world._hide_tree(rec)
				break
	var blockers_a := _count_blockers(a)
	var hidden_a := _hidden_trees(a)
	_c(hidden_a.size() >= 3, "срублено деревьев: %d" % hidden_a.size())
	# постройки
	var base := Vector3(hp.x + 8.0, 0.0, hp.z + 8.0)
	base.y = a.ground_at(base.x, base.z)
	var cache_s: Dictionary = a.camp.place("cache", base, 0.0)
	cache_s["store"] = {"berry": 3}
	var fire_s: Dictionary = a.camp.place("campfire", Vector3(base.x + 6.0, a.ground_at(base.x + 6.0, base.z), base.z), 0.0)
	var camp_n: int = a.camp.list.size()
	blockers_a = _count_blockers(a)
	# плот
	a.raft.has = true
	a.raft.pos = Vector3(hp.x - 5.0, a.WATER_Y, hp.z - 5.0)
	# звери
	var an_n: int = a.animals.list.size()
	var an0 = a.animals.list[0]
	var an1 = a.animals.list[1]
	an0.position += Vector3(3.0, 0.0, 2.0)
	var an0_id: String = an0.world_id
	var an0_pos: Vector3 = an0.position
	an1.kill()
	var an1_id: String = an1.world_id
	a.inv["twig"] = 7
	var fog_bits_a: PackedByteArray = a.fog_map().bits.duplicate()
	var fog_count_a: int = a.fog_map().count
	a.saver.enabled = true
	_c(a.saver.save_game(), "сохранение записано")
	a.saver.enabled = false
	# --- закрываем мир A, поднимаем B ---
	root.remove_child(a)
	a.queue_free()
	for i in 10:
		await process_frame
	OS.set_environment("SAVE_AUTO", "load")
	var b: Node3D = await _boot()
	_c(b.map_seed == seed_a, "seed сохранён (%d / %d)" % [b.map_seed, seed_a])
	_c(b.gen_ver == gen_a, "gen_ver сохранён")
	_c(b.fog_map().bits == fog_bits_a and b.fog_map().count == fog_count_a, "исследованные клетки совпадают (%d)" % fog_count_a)
	_c(_count_picks(b) == picks_after, "ресурсы не вернулись и не продублировались (%d, ждали %d)" % [_count_picks(b), picks_after])
	for key: String in taken_keys:
		_c(b._picked.has(key), "подобранное помнится: " + key)
	var hidden_b := _hidden_trees(b)
	_c(hidden_b.size() == hidden_a.size(), "срубленные деревья на месте (%d / %d)" % [hidden_b.size(), hidden_a.size()])
	for id in felled:
		_c(hidden_b.has(id), "дерево %d срублено и после загрузки" % id)
	_c(_count_blockers(b) == blockers_a, "коллизии: у срубленных нет невидимых стволов (%d, было %d)" % [_count_blockers(b), blockers_a])
	_c(b.camp.list.size() == camp_n, "постройки: %d из %d" % [b.camp.list.size(), camp_n])
	var cache_b: Dictionary = {}
	for s: Dictionary in b.camp.list:
		if s["type"] == "cache":
			cache_b = s
	_c(not cache_b.is_empty() and int(cache_b["store"].get("berry", 0)) == 3, "содержимое схрона сохранено")
	_c(b.raft.has and absf(b.raft.pos.x - (hp.x - 5.0)) < 0.1, "плот на месте")
	_c(b.animals.list.size() == an_n, "число зверей не изменилось (%d / %d)" % [b.animals.list.size(), an_n])
	var an0_b = null
	var an1_b = null
	for an in b.animals.list:
		if an.world_id == an0_id:
			an0_b = an
		if an.world_id == an1_id:
			an1_b = an
	_c(an0_b != null and an0_b.position.distance_to(an0_pos) < 6.0, "зверь на сохранённом месте")
	_c(an1_b != null and an1_b.dead, "убитый зверь остался убитым")
	_c(int(b.inv.get("twig", 0)) == 7, "короб сохранён")
	# --- ещё два круга snapshot → JSON → apply в том же мире: ничего не множится ---
	var counts := [_count_picks(b), _count_blockers(b), b.camp.list.size(), b.animals.list.size(), _hidden_trees(b).size(), b.fog_map().count, int(b.inv.get("twig", 0))]
	var snaps: Array = []
	for round in 2:
		var snap: Dictionary = JSON.parse_string(JSON.stringify(b.saver.snapshot()))
		b.saver.apply(snap)
		for i in 5:
			await process_frame
		var now := [_count_picks(b), _count_blockers(b), b.camp.list.size(), b.animals.list.size(), _hidden_trees(b).size(), b.fog_map().count, int(b.inv.get("twig", 0))]
		_c(now == counts, "круг %d: счётчики не изменились %s → %s" % [round + 1, str(counts), str(now)])
		snaps.append(JSON.parse_string(JSON.stringify(b.saver.snapshot())))
	_c(snaps[0]["main"]["fog"] == snaps[1]["main"]["fog"], "карта в двух снимках идентична")
	_c(snaps[0]["main"]["picked"] == snaps[1]["main"]["picked"] or (snaps[0]["main"]["picked"] as Array).size() == (snaps[1]["main"]["picked"] as Array).size(), "список подобранного не растёт")
	_c((snaps[0]["tools"]["hidden"] as Array).size() == (snaps[1]["tools"]["hidden"] as Array).size(), "список срубленных не растёт")
	_c((snaps[0]["camp"]["list"] as Array).size() == (snaps[1]["camp"]["list"] as Array).size(), "список построек не растёт")
	_c((snaps[0]["animals"]["list"] as Array).size() == (snaps[1]["animals"]["list"] as Array).size(), "список зверей не растёт")
	SV.delete_save()
	print("save_roundtrip_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(fails)
