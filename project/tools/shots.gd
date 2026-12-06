extends SceneTree
## Снимки через Xvfb+Mesa (gl_compatibility; на телефоне — Mobile, поэтому картинка лишь приближённая):
##   SHOT_OUT=/tmp/sh SHOT_SET="start:7.9:0:0,mud:60:..." xvfb-run -a godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --script res://tools/shots.gd
var main
func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.test_mode = true
	root.add_child(main)
	call_deferred("run")
func _shot(name: String, frames: int) -> void:
	for i in frames:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png("%s/%s.png" % [OS.get_environment("SHOT_OUT"), name])
	print("SHOT ", name)
func run() -> void:
	var guard := 0
	while main.st == 0 and guard < 6000:
		await process_frame
		guard += 1
	var set_ := OS.get_environment("SHOT_SET").split(";")
	for s in set_:
		var p := s.split(":")
		if p.size() < 4:
			continue
		var x := float(p[1])
		var z := Terrain.zc(x) if p[2] == "T" else float(p[2])
		var yaw := float(p[3]) * PI / 180.0
		main.truck.place(x, z, yaw)
		main.truck.enabled = false
		main.cam_yaw = yaw
		main._cam_pos = main.truck.global_position + Vector3(0, 6, 9)
		await _shot(p[0], 25)
	if OS.get_environment("SHOT_SOLDIER") != "":
		main.free_cam = true
		var sd := Soldier.new()
		sd.build()
		main.add_child(sd)
		var c := Vector3(3.0, 0, -60.0)
		main.truck.place(60.0, -90.0, 0.0)
		sd.global_position = Vector3(c.x, Terrain.H(c.x, c.z), c.z)
		sd.rotation.y = -PI / 2.0
		sd.set_pose_stand(1.0)
		var views := {"sol_front": [Vector3(-2.3, 1.3, -61.0), Vector3(3, 1.1, -60.0)], "sol_side": [Vector3(3.0, 1.5, -57.6), Vector3(3, 1.0, -60.0)], "sol_back": [Vector3(5.5, 1.5, -58.2), Vector3(3.2, 1.2, -60.0)], "sol_rifle": [Vector3(4.2, 1.45, -59.2), Vector3(3.3, 1.2, -60.0)]}
		for k in views:
			main.cam.global_position = views[k][0]
			main.cam.look_at(views[k][1], Vector3.UP)
			await _shot(k, 20)
		sd.set_pose_walk(0.9, 1.0)
		main.cam.global_position = Vector3(3.0, 1.2, -57.0)
		main.cam.look_at(Vector3(3, 0.9, -60.0), Vector3.UP)
		await _shot("sol_walk", 12)
	quit()
