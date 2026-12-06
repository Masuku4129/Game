extends SceneTree
## Снимки мира «Станция»: старт, брод, станция. xvfb-run -a env STATION=1 SAVE_AUTO=new godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/world3k_shot.gd
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for _i in 2500:
		await process_frame
		if m.hero != null and m.vehicle != null and m.wscene != null and m.wscene.stream.queue.is_empty() and m.get("ready_to_play") != false:
			break
	for _i in 60:
		await process_frame
	var r = m.road
	var spots := {"a_start": 0, "b_mid": r.dense.size() / 3, "c_ford": -1, "d_station": r.dense.size() - 40, "e_side": 0, "f_seam": 0, "g_inside": 0, "h_yard": 0}
	for i in r.dense.size():
		var q: Vector2 = r.dense[i]
		if spots["c_ford"] == -1 and m.river_dist(q.x, q.y) < 6.0:
			spots["c_ford"] = i
	var only := OS.get_environment("W3SHOT")
	for k in spots:
		if only != "" and not (k in only.split(",")):
			continue
		var i: int = spots[k]
		var q: Vector2 = r.dense[i]
		var q2: Vector2 = r.dense[mini(i + 8, r.dense.size() - 1)]
		var d := (q2 - q).normalized()
		if k == "e_side":
			q = Vector2(q.x + 37.0, q.y - 20.0)
		if k == "h_yard":
			q = Vector2(m.station.door_world().x + 6.0, m.station.door_world().z + 7.0)
		if k == "g_inside":
			m.hero.position = m.station.door_world()
			m.station.enter()
			for _j in 60:
				await process_frame
			m.hero.position = m.station.org + Vector3(0.5, 0, 0.5)
			m.rig.position = m.hero.position
			for _j in 60:
				await process_frame
			get_root().get_viewport().get_texture().get_image().save_png("/tmp/w3_g_inside.png")
			print("shot g_inside")
			m.station.leave()
			continue
		if k == "f_seam":
			q = Vector2(0.0, 1180.0)
		m.hero.position = Vector3(q.x, m.ground_at(q.x, q.y) + 0.5, q.y)
		m.hero.body.rotation.y = atan2(-d.x, -d.y)
		m.rig.rotation.y = atan2(-d.x, -d.y)
		for _j in 400:
			await process_frame
			if m.wscene.stream.queue.is_empty():
				break
		for _j in 40:
			await process_frame
		var img := get_root().get_viewport().get_texture().get_image()
		img.save_png("/tmp/w3_%s.png" % k)
		print("shot ", k, " ", q)
	quit()
