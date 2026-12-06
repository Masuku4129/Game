extends SceneTree
## Снимки КамАЗа с четырёх ракурсов: xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/vehicle_shot.gd
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var G = preload("res://scripts/vehicle_geo.gd")
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.72, 0.78, 0.84)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.75, 0.8)
	e.ambient_light_energy = 0.8
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.92, 0.94, 0.97)
	ground.material_override = gm
	root.add_child(ground)
	var car := G.build()
	root.add_child(car)
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	cam.make_current()
	var views := {"front34": Vector3(-9, 4.5, -11), "rear34": Vector3(9, 4.5, 11), "side": Vector3(-14, 2.6, 0.5), "top45": Vector3(0, 10, 10)}
	for k in views:
		cam.position = views[k]
		cam.look_at(Vector3(0, 1.8, 0.2))
		for i in 4:
			await process_frame
		get_root().get_texture().get_image().save_png("/tmp/kamaz_%s.png" % k)
	quit()
