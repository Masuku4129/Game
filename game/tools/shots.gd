extends SceneTree
## Снимки сцены через Xvfb+Mesa (gl_compatibility): godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --script res://tools/shots.gd
## SHOT_OUT=/tmp/sh  SHOT_HOUR=12  SHOT_SET=start,road,station,sites
var main: Node3D
func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	call_deferred("run")
func _shot(name: String, frames := 150) -> void:
	for i in frames:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png("%s/%s.png" % [OS.get_environment("SHOT_OUT"), name])
	print("SHOT ", name)
func _put(p: Vector3) -> void:
	main.hero.position = Vector3(p.x, main.ground_at(p.x, p.z) + 0.2, p.z)
	main.hero.vel = Vector3.ZERO
	var w := 0
	for k in 60:
		await process_frame
	while (not main.chunk_stream.loading.is_empty() or not main.chunk_stream.queue.is_empty()) and w < 900:
		await process_frame
		w += 1
	main.hero.position = Vector3(p.x, main.ground_at(p.x, p.z) + 0.2, p.z)
func run() -> void:
	while main.get("boot_done") != true:
		await process_frame
	var hr := float(OS.get_environment("SHOT_HOUR")) if OS.get_environment("SHOT_HOUR") != "" else 12.0
	main.t_hours = hr
	var set_ := (OS.get_environment("SHOT_SET") if OS.get_environment("SHOT_SET") != "" else "start,road,station").split(",")
	if "start" in set_:
		await _shot("start", 200)
	if "road" in set_:
		for i in [900]:
			var rp: Dictionary = main.road.at(i)
			var q: Vector2 = rp["pos"]
			await _put(Vector3(q.x, 0, q.y))
			await _shot("road_%d" % i, 260)
	if "station" in set_:
		await _put(Vector3(0, 0, -652))
		await _shot("station", 300)
	if "sites" in set_:
		var n := 0
		for s in main.road.sites:
			var c: Vector3 = s["pos"]
			await _put(c + Vector3(0, 0, 8))
			await _shot("site_%s" % str(s["id"]), 260)
			n += 1
			if n >= 8:
				break
	quit()
