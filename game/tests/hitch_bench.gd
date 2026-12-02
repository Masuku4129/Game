extends SceneTree
## Поиск подвисаний: герой бежит по лесу, затем гроза/бурелом. Печатает кадры дольше 25 мс и метки событий.
##   godot --headless --path . --script res://tests/hitch_bench.gd      (HITCH_SEC=40 — длительность бега)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	for i in 60:
		await process_frame
	var h = m.hero
	var secs := float(OS.get_environment("HITCH_SEC")) if OS.get_environment("HITCH_SEC") != "" else 30.0
	var worst: Array = []
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	var frames := 0
	var tot := 0.0
	var label := "бег"
	var events := {"storm": false, "wind": false}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() < t_end:
		var ang := 0.6 + 0.4 * sin(float(Time.get_ticks_msec() - t0) / 3000.0)
		var stp := Vector3(sin(ang), 0.0, -cos(ang)) * 6.5 * (1.0 / 60.0)
		var np: Vector3 = h.position + stp
		if absf(np.x) < m.world_half() - 20.0 and absf(np.z) < m.world_half() - 20.0:
			h.position = Vector3(np.x, maxf(m.ground_at(np.x, np.z), m.WATER_Y + 0.1), np.z)
		var el := float(Time.get_ticks_msec() - t0) / 1000.0
		if el > secs * 0.5 and not events["storm"]:
			events["storm"] = true
			label = "гроза: первый удар"
			var st = m.weather.storm
			st._lazy()
			st.strike(h.position + Vector3(30, 0, -30), 0)
		if el > secs * 0.75 and not events["wind"]:
			events["wind"] = true
			label = "бурелом"
			if m.get("events") != null and m.events.has_method("windfall"):
				m.events.windfall()
		await process_frame
		var now := Time.get_ticks_usec()
		var d := float(now - last) / 1000.0
		last = now
		frames += 1
		tot += d
		if d > 25.0:
			worst.append([snappedf(d, 0.1), label, snapped(el, 0.1), h.position.round()])
	print("кадров %d, средний %.1f мс" % [frames, tot / maxf(frames, 1)])
	worst.sort_custom(func(a, b): return a[0] > b[0])
	for i in mini(worst.size(), 25):
		print("ПОДВИС %s мс · %s · t=%s с · %s" % [worst[i][0], worst[i][1], worst[i][2], worst[i][3]])
	print("всего подвисов >25 мс: ", worst.size())
	quit()
