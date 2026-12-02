extends SceneTree
## Чанки мира 10×10 км (gen_ver 4): детерминизм от (seed, chunk), независимость от порядка загрузки, стыки,
## время генерации, узлы без утечек при выгрузке, менеджер подгрузки (бюджет кадра, гистерезис, край мира),
## разрежённое сохранение изменённого. Этап 2/6 плана (docs/WORLD_10KM_DESIGN.md).
##   godot --headless --script res://tests/world_chunk_test.gd
const MainS := preload("res://scripts/main.gd")
const WC := preload("res://scripts/world_chunk.gd")
const WS := preload("res://scripts/world_stream.gd")
const NR := preload("res://scripts/nature_rules.gd")
var fails := 0
var main: Node3D

func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var t00 := Time.get_ticks_msec()
	main = MainS.new()
	main.map_seed = 20261127
	main.gen_ver = 4
	main._setup_noise()
	main.eco = preload("res://scripts/ecology.gd").new()
	main.eco.setup(main)
	var rules: Array = NR.RULES
	var vc := {}
	var variants := {}
	var lods := {}
	for r in rules:
		var k: String = r[0]
		if not variants.has(k):
			variants[k] = main._variants(k)
			vc[k] = (variants[k] as Array).size()
			if k in main.TREE_KINDS:
				main.pv.lod = true
				lods[k] = main._variants(k)
				main.pv.lod = false
	print("CHUNK variants ready ms=", Time.get_ticks_msec() - t00)
	# 1) детерминизм и порядок
	var far := Vector2i(19, -15)
	var east := Vector2i(20, -15)
	var t0 := Time.get_ticks_usec()
	var ta: Dictionary = WC.terrain_tile(main, far.x, far.y)
	var terr_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var tb: Dictionary = WC.terrain_tile(main, east.x, east.y)
	t0 = Time.get_ticks_usec()
	var a1: Dictionary = WC.veg_chunk(main, far.x, far.y, rules, vc, ta)
	var veg_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var b1: Dictionary = WC.veg_chunk(main, east.x, east.y, rules, vc, tb)
	var b2: Dictionary = WC.veg_chunk(main, east.x, east.y, rules, vc, tb)   # сначала «чужой» чанк, потом тот же
	t0 = Time.get_ticks_usec()
	var a2: Dictionary = WC.veg_chunk(main, far.x, far.y, rules, vc, ta)
	var veg_warm_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_c(a1["data"] == a2["data"], "veg_chunk зависит от порядка/повтора")
	_c(b1["data"] == b2["data"], "veg_chunk соседа не детерминирован")
	_c(int(a1["n"]) > 500, "в дальнем чанке подозрительно мало растительности: %d" % int(a1["n"]))
	var start_c: Dictionary = WC.veg_chunk(main, 0, 0, rules, vc, WC.terrain_tile(main, 0, 0))
	print("CHUNK veg warm(env cached) ms=%.0f" % veg_warm_ms)
	print("CHUNK veg far n=%d trees=%d ms=%.0f | start n=%d trees=%d" % [int(a1["n"]), int(a1["trees"]), veg_ms, int(start_c["n"]), int(start_c["trees"])])
	# 1б) поэтапная генерация (по кадрам) даёт тот же результат, шаг укладывается в бюджет
	var tj := WC.tile_begin(main, far.x, far.y)
	var worst_step := 0
	var steps := 0
	while true:
		var ts := Time.get_ticks_usec()
		var done := WC.tile_step(tj, 2000)
		worst_step = maxi(worst_step, int(Time.get_ticks_usec() - ts))
		steps += 1
		if done:
			break
	_c(tj["tile"]["hs"] == ta["hs"] and tj["tile"]["col"] == ta["col"] and tj["tile"]["zone2"] == ta["zone2"], "поэтапный рельеф != цельный")
	var vj := WC.veg_begin(main, far.x, far.y, rules, vc, tj["tile"])
	var vsteps := 0
	var worst_vstep := 0
	while true:
		var ts2 := Time.get_ticks_usec()
		var done2 := WC.veg_step(vj, 2000)
		worst_vstep = maxi(worst_vstep, int(Time.get_ticks_usec() - ts2))
		vsteps += 1
		if done2:
			break
	_c(vj["out"]["data"] == a1["data"], "поэтапная расстановка != цельной")
	print("CHUNK staged tile steps=%d worst_step_us=%d | veg steps=%d worst_step_us=%d (бюджет 2000)" % [steps, worst_step, vsteps, worst_vstep])
	_c(worst_step < 6000 and worst_vstep < 9000, "шаг генерации слишком крупный: tile %d veg %d мкс" % [worst_step, worst_vstep])
	# 2) стык: деревья по разные стороны границы чанка не ближе суммы радиусов крон
	var bad := 0
	var checked := 0
	var da: PackedFloat32Array = a1["data"]
	var db: PackedFloat32Array = b1["data"]
	var border_x := float(east.x) * WC.CH
	var eco = main.eco
	for i in int(a1["n"]):
		var o := i * WC.STRIDE
		if da[o + 8] < 0.0 or border_x - da[o] > 4.0:
			continue
		var ka: String = rules[int(da[o + 7])][0]
		var ra: float = eco.crown_r(ka, da[o + 3])
		for j in int(b1["n"]):
			var p := j * WC.STRIDE
			if db[p + 8] < 0.0 or db[p] - border_x > 4.0:
				continue
			var kb: String = rules[int(db[p + 7])][0]
			var rb: float = eco.crown_r(kb, db[p + 3])
			checked += 1
			if Vector2(da[o] - db[p], da[o + 2] - db[p + 2]).length() < ra + rb - 0.01:
				bad += 1
	_c(bad == 0, "стык чанков: %d пар крон слиплись (проверено %d)" % [bad, checked])
	# 3) рельеф чанка: стык высот с соседом совпадает (общие вершины), детерминизм
	var n := WC.SEG + 1
	var hsa: PackedFloat32Array = ta["hs"]
	var hsb: PackedFloat32Array = tb["hs"]
	var seam_err := 0.0
	var nrm_err := 0.0
	var nra: PackedVector3Array = ta["nrm"]
	var nrb: PackedVector3Array = tb["nrm"]
	for iz in n:
		# правый край A (ix=96) и левый край B (ix=0) — одна и та же линия вершин
		seam_err = maxf(seam_err, absf(hsa[iz * n + n - 1] - hsb[iz * n]))
		nrm_err = maxf(nrm_err, (nra[iz * n + n - 1] - nrb[iz * n]).length())
	_c(seam_err < 1e-4, "стык рельефа: расхождение высот %.5f" % seam_err)
	_c(nrm_err < 1e-4, "стык рельефа: расхождение нормалей %.5f" % nrm_err)
	var ta2: Dictionary = WC.terrain_tile(main, far.x, far.y)
	_c(ta["hs"] == ta2["hs"] and ta["col"] == ta2["col"], "terrain_tile не детерминирован")
	print("CHUNK terrain tile ms=%.0f seam_err=%.6f nrm_err=%.6f" % [terr_ms, seam_err, nrm_err])
	# 4) узлы: создание и выгрузка без утечек
	var holder := Node3D.new()
	root.add_child(holder)
	var mat := ShaderMaterial.new()
	var base_objs := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var base_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var mem0 := OS.get_static_memory_usage()
	var peak_ms := 0.0
	for cycle in 3:
		t0 = Time.get_ticks_usec()
		var nodes: Array = WC.build_veg_nodes(main, holder, a1, rules, variants, lods)
		nodes.append_array(WC.build_terrain_nodes(holder, ta, mat))
		peak_ms = maxf(peak_ms, float(Time.get_ticks_usec() - t0) / 1000.0)
		_c(nodes.size() > 20, "мало узлов чанка: %d" % nodes.size())
		if cycle == 0:
			print("CHUNK nodes=%d build_ms=%.1f" % [nodes.size(), peak_ms])
		WC.free_nodes(nodes)
	await process_frame
	await process_frame
	var objs := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var nodes_n := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var mem1 := OS.get_static_memory_usage()
	_c(objs - base_objs <= 2, "утечка объектов после выгрузки: %d" % (objs - base_objs))
	_c(nodes_n == base_nodes, "утечка узлов: %d" % (nodes_n - base_nodes))
	_c(mem1 - mem0 < 4 * 1024 * 1024, "память выросла на %d КБ после 3 циклов" % ((mem1 - mem0) / 1024))
	print("CHUNK leak check objs_delta=%d nodes_delta=%d mem_delta_kb=%d" % [objs - base_objs, nodes_n - base_nodes, (mem1 - mem0) / 1024])
	# 5) менеджер: прогулка по 3 направлениям по 3 км, бюджет кадра, выгрузка, край мира
	var created: Array = []
	var live := {}
	var peak_ready := 0
	var worst_pump := 0
	var stage_work_us := 150
	for dir in [Vector2(1, 0), Vector2(0, 1), Vector2(-0.7071, 0.7071)]:
		var ws := WS.new()
		live.clear()
		ws.loader = func(k: Vector2i) -> Array:
			var st: Array = []
			for s in 12:
				st.append(func(_left: int) -> void:
					var t := Time.get_ticks_usec()
					while Time.get_ticks_usec() - t < stage_work_us:
						pass
					if s == 0:
						var nd := Node3D.new()
						holder.add_child(nd)
						live[k] = nd)
			return st
		ws.unloader = func(k: Vector2i) -> void:
			if live.has(k):
				(live[k] as Node).free()
				live.erase(k)
		var p := Vector3(0, 0, 0)
		var frames := 0
		while p.length() < 3000.0:
			p += Vector3(dir.x, 0, dir.y) * (6.0 / 60.0)   # бег 6 м/с, 60 кадров/с
			if frames % 6 == 0:
				ws.update(p)
			var used := ws.pump(2500)
			worst_pump = maxi(worst_pump, used)
			peak_ready = maxi(peak_ready, ws.ready.size() + ws.loading.size())
			frames += 1
		for i in 600:
			ws.pump(2500)
		_c(ws.ready.has(WS.key_of(p)), "под героем не загружен чанк на дальности %.0f" % p.length())
		_c(live.size() == ws.ready.size() + ws.loading.size() - ws.queue.size() or live.size() <= ws.ready.size() + ws.loading.size(), "узлов больше, чем загружено")
		var unl := int(ws.stats["unloads"])
		_c(unl > 10, "не выгружались чанки при ходьбе: %d" % unl)
		# выгрузили всё — ни одного узла
		ws.update(Vector3(9.0e4, 0, 9.0e4))
		_c(live.is_empty() and ws.ready.is_empty(), "после ухода остались чанки: %d" % live.size())
	print("CHUNK stream walk 3x3km worst_pump_us=%d peak_loaded=%d" % [worst_pump, peak_ready])
	_c(worst_pump < 2500 + 3 * stage_work_us + 800, "кадр загрузки превысил бюджет: %d мкс" % worst_pump)
	_c(peak_ready <= 30, "слишком много чанков в памяти: %d" % peak_ready)
	# край мира: у границы загружаются только чанки внутри мира
	var we := WS.new()
	we.loader = func(_k: Vector2i) -> Array: return []
	we.update(Vector3(4990, 0, 4990))
	we.pump(5000)
	var outside := 0
	for k: Vector2i in we.ready:
		if float(k.x + 1) * 128.0 > 5000.0 or float(k.y + 1) * 128.0 > 5000.0:
			outside += 1
	_c(outside == 0 and we.ready.size() > 0, "чанки за краем мира: %d (всего %d)" % [outside, we.ready.size()])
	# 6) разрежённое сохранение
	var ws2 := WS.new()
	ws2.write_state(Vector3(-4321.0, 0, 3900.0), "tree_state", {"123:456": {"hidden": true}})
	ws2.write_state(Vector3(10.0, 0, 10.0), "picked", {"a": 1})
	ws2.write_state(Vector3(10.0, 0, 10.0), "picked", {})
	var js := JSON.stringify(ws2.to_save())
	var ws3 := WS.new()
	ws3.from_save(JSON.parse_string(js))
	_c(ws3.read_state(Vector3(-4300.0, 0, 3900.0), "tree_state").has("123:456"), "состояние чанка не пережило сохранение")
	_c(ws3.state.size() == 1 and js.length() < 200, "в сейве лишнее: чанков %d, %d байт" % [ws3.state.size(), js.length()])
	print("CHUNK done ms=%d fails=%d" % [Time.get_ticks_msec() - t00, fails])
	holder.queue_free()
	quit(1 if fails > 0 else 0)
