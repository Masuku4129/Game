extends SceneTree
const MODEL = preload("res://scripts/kamaz_model.gd")
func _initialize():
	call_deferred("_run")
func _run():
	var car := MODEL.build()
	root.add_child(car)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.6,0.65,0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color(0.7,0.7,0.7)
	root.add_child(env)
	var l := DirectionalLight3D.new(); root.add_child(l); l.rotation = Vector3(-0.9, 0.6, 0)
	var cam := Camera3D.new(); root.add_child(cam)
	var views := {"closefront": Vector3(3.4,2.3,-8.0), "driverwin": Vector3(-3.6,2.7,-3.6), "rear": Vector3(2.5,2.4,10.5), "under": Vector3(5.5,0.5,-4.0)}
	for k in views:
		cam.position = views[k]; cam.fov = 55; cam.look_at(Vector3(0,1.9,-3.0) if k != "rear" else Vector3(0,1.9,3.0))
		await process_frame; await process_frame
		root.get_viewport().get_texture().get_image().save_png("/tmp/work/model_%s.png" % k)
	var bb := AABB()
	for c in car.get_children():
		print(c.name, " ", c.position)
	quit()
