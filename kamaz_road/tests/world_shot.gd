extends SceneTree
## Снимки мира без игры: камера в заданных точках. Запуск: xvfb-run … --script res://tests/world_shot.gd
const WORLD = preload("res://scripts/world.gd")
const ATM = preload("res://scripts/atmosphere.gd")
func _initialize(): call_deferred("_run")
func _run():
	var atm := Node3D.new(); atm.set_script(ATM); root.add_child(atm)
	var w := Node3D.new(); w.set_script(WORLD); root.add_child(w)
	await process_frame
	var st: Dictionary = w.route.start
	var j: Array = w.route.junction
	var p0 := Vector3(st.x, 0, st.z)
	w.start_at(Vector3(j[0], 0, j[1]))
	print("плиток загружено: ", w.tiles.size())
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 70; cam.far = 600
	var shots := {
		"hwy": [Vector3(j[0] + 2, 0, j[1] + 40), Vector3(j[0] - 6, 0, j[1] - 60), 2.2],
		"junction": [Vector3(j[0] - 6, 0, j[1] + 14), Vector3(j[0] + 40, 0, j[1] - 8), 2.4],
		"track": [Vector3(j[0] + 36, 0, j[1] + 4), Vector3(j[0] + 90, 0, j[1] - 12), 2.0],
	}
	for k in shots:
		var s: Array = shots[k]
		var a: Vector3 = s[0]; var b: Vector3 = s[1]
		w.focus = a
		w.load_around(a, 330.0, 400)
		a.y = w.ground_h(a.x, a.z) + s[2]; b.y = w.ground_h(b.x, b.z) + 1.5
		cam.position = a; cam.look_at(b)
		for i in 4: await process_frame
		root.get_viewport().get_texture().get_image().save_png("/tmp/work/world_%s.png" % k)
	quit()
