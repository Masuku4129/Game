extends SceneTree
func _initialize(): call_deferred("_run")
func _run():
	var atm := Node3D.new(); atm.set_script(load("res://scripts/atmosphere.gd")); root.add_child(atm)
	var w := Node3D.new(); w.set_script(load("res://scripts/world.gd")); root.add_child(w)
	var fo := Node3D.new(); fo.set_script(load("res://scripts/forest.gd")); root.add_child(fo)
	await process_frame
	var rt: Dictionary = w.route
	var tr: Array = rt.get("track", rt.get("track_pts", []))
	var p := Vector3(-57.2, 0, -496.0)
	var t0 := Time.get_ticks_msec()
	w.start_at(p); fo.start_at(p)
	print("загрузка мс: ", Time.get_ticks_msec() - t0, " экз: ", fo.loaded_instances)
	var h: float = w.ground_h(p.x, p.z)
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 60; cam.far = 600
	cam.position = Vector3(p.x, h + 2.2, p.z + 10); cam.look_at(Vector3(p.x, h + 2.0, p.z - 40))
	for i in 8: await process_frame
	root.get_viewport().get_texture().get_image().save_png("/tmp/work/forest1.png")
	quit()
