extends SceneTree
## Замер потоковой подгрузки при движении: «станция», герой едет по прямой на юг→север (z убывает) со скоростью V м/с.
##   STATION=1 BENCH_V=9 BENCH_SEC=40 BENCH_SLOW=4 godot --headless --path . --script res://tests/stream_speed_bench.gd
## BENCH_SLOW — во сколько раз «телефон» медленнее: бюджет подгрузки делится на это число (эмуляция слабого CPU).
## Печатает: худший кадр, худшие куски этапов, число кадров с «дырами» (нет детального чанка в радиусе видимости 150 м)
## и «настоящими» дырами (нет и детального, и грубого покрытия), минимальную дистанцию до недогруженного чанка.
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("STATION", "1")
	OS.set_environment("SAVE_AUTO", "new")
	Engine.max_fps = 60
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	for i in 60:
		await process_frame
	var ws = m.wscene
	var v := float(OS.get_environment("BENCH_V")) if OS.get_environment("BENCH_V") != "" else 9.0
	var secs := float(OS.get_environment("BENCH_SEC")) if OS.get_environment("BENCH_SEC") != "" else 40.0
	var slow := float(OS.get_environment("BENCH_SLOW")) if OS.get_environment("BENCH_SLOW") != "" else 1.0
	if "budget_scale" in ws:
		ws.budget_scale = 1.0 / slow
	var h = m.hero
	if OS.get_environment("BENCH_LITE") != "":
		m.veg_lite = true
	# BENCH_OFF=animals,weather,… — отключить обработку узлов main (поиск источника провалов кадра)
	for nm in OS.get_environment("BENCH_OFF").split(",", false):
		var nd = m.get(nm)
		if nd is Node:
			(nd as Node).process_mode = Node.PROCESS_MODE_DISABLED
			print("OFF ", nm)
	# ждём, пока очередь опустеет на старте
	for i in 600:
		await process_frame
		if ws.stream.queue.is_empty():
			break
	ws.stage_max.clear()
	ws.stage_sum.clear()
	# обёртки для замера вне этапов: создание списка этапов, хуки готовности, выгрузка
	var ext := {"loader": 0, "on_ready": 0, "unload": 0}
	var o_l: Callable = ws.stream.loader
	var o_r: Callable = ws.stream.on_ready
	var o_u: Callable = ws.stream.unloader
	ws.stream.loader = func(k):
		var t := Time.get_ticks_usec()
		var r = o_l.call(k)
		ext["loader"] = maxi(ext["loader"], Time.get_ticks_usec() - t)
		return r
	ws.stream.on_ready = func(k):
		var t := Time.get_ticks_usec()
		o_r.call(k)
		ext["on_ready"] = maxi(ext["on_ready"], Time.get_ticks_usec() - t)
	ws.stream.unloader = func(k):
		var t := Time.get_ticks_usec()
		o_u.call(k)
		ext["unload"] = maxi(ext["unload"], Time.get_ticks_usec() - t)
	ws.stream.stats["peak_pump_us"] = 0
	var vis := 150.0
	var holes_fine := 0
	var holes_real := 0
	var min_d := 1e9
	var frames := 0
	var worst_frame := 0.0
	var over20 := 0
	var over33 := 0
	var tot := 0.0
	var pos := Vector3(h.position.x, 0.0, minf(h.position.z, 1300.0))
	var last := Time.get_ticks_usec()
	var t_run := 0.0
	var dt_prev := 1.0 / 60.0
	var loads0: int = ws.stream.stats["loads"]
	while t_run < secs:
		var dt := clampf(dt_prev, 0.001, 0.2)
		pos.z -= v * dt
		if pos.z < -1300.0:
			break
		h.position = Vector3(pos.x, maxf(m.ground_at(pos.x, pos.z), m.WATER_Y + 0.1), pos.z)
		await process_frame
		var now := Time.get_ticks_usec()
		var d := float(now - last) / 1000.0
		last = now
		dt_prev = d / 1000.0
		t_run += d / 1000.0
		frames += 1
		tot += d
		if frames % 300 == 0:
			print("  t=%.1f pos.z=%.0f hero=%s ready=%d q=%d" % [t_run, pos.z, h.position.round(), ws.stream.ready.size(), ws.stream.queue.size()])
		if d > 100.0:
			print("  SPIKE %.0f мс at t=%.1f: process %.1f мс, physics %.1f мс, navigation %.1f" % [d, t_run, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0])
		worst_frame = maxf(worst_frame, d)
		if d > 20.0: over20 += 1
		if d > 33.0: over33 += 1
		# дыры: чанки в радиусе vis, которых нет среди готовых
		var fine_miss := 0
		var real_miss := 0
		var c0 := Vector2i(floori((h.position.x - vis) / 128.0), floori((h.position.z - vis) / 128.0))
		var c1 := Vector2i(floori((h.position.x + vis) / 128.0), floori((h.position.z + vis) / 128.0))
		for cz in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var k := Vector2i(cx, cz)
				if not ws.stream.in_world(k):
					continue
				var dd: float = ws.stream.dist_to(k, h.position.x, h.position.z)
				if dd >= vis:
					continue
				if not ws.stream.ready.has(k):
					fine_miss += 1
					min_d = minf(min_d, dd)
					if not (ws.has_method("covered") and ws.covered(k)):
						real_miss += 1
		if fine_miss > 0: holes_fine += 1
		if real_miss > 0: holes_real += 1
	print("=== V=%.1f м/с, SLOW=%.1f, пройдено %.0f м за %.1f с ===" % [v, slow, 1340.0 - pos.z if pos.z < 1340.0 else 0.0, t_run])
	print("кадров %d, средний %.1f мс, худший %.1f мс, >20мс: %d, >33мс: %d" % [frames, tot / maxf(frames, 1), worst_frame, over20, over33])
	print("потоки: ", ws.gen.stats, " inflight ", ws.gen.max_inflight, " hole_frames ", ws.hole_frames)
	print("чанков загружено %d, пик pump %.2f мс" % [int(ws.stream.stats["loads"]) - loads0, float(ws.stream.stats["peak_pump_us"]) / 1000.0])
	var sm: Dictionary = {}
	for k in ws.stage_max:
		sm[k] = snappedf(float(ws.stage_max[k]) / 1000.0, 0.01)
	print("худшие куски этапов, мс: ", sm)
	var ssum: Dictionary = {}
	var ld := maxi(int(ws.stream.stats["loads"]) - loads0, 1)
	for k in ws.stage_sum:
		ssum[k] = snappedf(float(ws.stage_sum[k]) / 1000.0 / ld, 0.1)
	print("средняя стоимость этапов на чанк, мс: ", ssum)
	print("вне этапов, худшее мс: загрузчик %.2f, on_ready %.2f, выгрузка %.2f" % [ext["loader"] / 1000.0, ext["on_ready"] / 1000.0, ext["unload"] / 1000.0])
	print("кадров с детальной дырой (<150 м): %d из %d (%.1f%%), без любого покрытия: %d, ближайший недогруженный чанк %.0f м" % [holes_fine, frames, 100.0 * holes_fine / maxf(frames, 1), holes_real, min_d])
	quit()
