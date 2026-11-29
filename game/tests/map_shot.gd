extends SceneTree
## Снимки карты и края мира (xvfb + программный OpenGL):
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1920x864 --script res://tests/map_shot.gd
## SHOT_DIR — куда класть png (по умолчанию /tmp/shots), SHOT_SCENES — map_whole, map_close, edge, seams
var main: Node3D
var out_dir := "/tmp/shots"

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out_dir = d
	DirAccess.make_dir_recursive_absolute(out_dir)
	load("res://scripts/save.gd").delete_save()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 30:
		await process_frame
	var names := OS.get_environment("SHOT_SCENES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(["edge", "seams", "map"])
	for n in names:
		await call("_scene_" + n)
	quit(0)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(8)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("SHOT ", name, " ", img.get_size())

func _put(p: Vector3, yaw: float, dist: float = 12.0) -> void:
	p.y = main.ground_at(p.x, p.z)
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist

func _scene_edge() -> void:
	# у восточного края, взгляд наружу (+x), затем в углу
	main.hero.set_process(false)
	_put(Vector3(238.0, 0, 20.0), -PI * 0.5, 12.0)
	main.hero.set_process(true)
	await _frames(30)
	await _shot("edge_east")
	_put(Vector3(-236.0, 0, -236.0), PI * 0.75, 12.0)
	await _frames(30)
	await _shot("edge_corner")
	main.rig.pitch = 20.0
	_put(Vector3(20.0, 0, 238.0), PI, 6.0)
	await _frames(30)
	await _shot("edge_south_low")
	main.rig.pitch = 45.0

func _scene_seams() -> void:
	# швы кусков рельефа (куски по 42.7 м) и воды: у русла, у озера, на границе куска
	var spots := [Vector3(-256.0 + 42.667 * 3, 0, -10.0), Vector3(-174.0, 0, -80.0), Vector3(148.0, 0, 100.0), Vector3(0.0, 0, 0.0)]
	var i := 0
	for p: Vector3 in spots:
		_put(p, 0.6 + i, 18.0)
		await _frames(25)
		await _shot("seam_%d" % i)
		i += 1

func _scene_map() -> void:
	# «исследуем» кусок мира: открываем диски по ломаной, ставим ориентиры, открываем лист → вкладка «Карта»
	var f = main.fog_map()
	var path := [Vector3(0, 0, 0), Vector3(40, 0, 20), Vector3(90, 0, 40), Vector3(140, 0, 30), Vector3(150, 0, -20), Vector3(100, 0, -60), Vector3(40, 0, -50), Vector3(-30, 0, -60), Vector3(-80, 0, -20), Vector3(-60, 0, 40), Vector3(-100, 0, 90)]
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		for k in 12:
			f.reveal(a.lerp(b, float(k) / 12.0))
	main.creative_mode = true
	var hp: Vector3 = main.hero.position
	main.camp.place("campfire", Vector3(hp.x + 6, main.ground_at(hp.x + 6, hp.z), hp.z), 0.0)
	var c: Dictionary = main.camp.place("cabin", Vector3(hp.x - 20, main.ground_at(hp.x - 20, hp.z + 10), hp.z + 10), 0.0)
	c["stage"] = "done"
	main.camp.place("cache", Vector3(hp.x + 40, main.ground_at(hp.x + 40, hp.z + 20), hp.z + 20), 0.0)
	main.camp.place("well", Vector3(hp.x + 90, main.ground_at(hp.x + 90, hp.z + 40), hp.z + 40), 0.0)
	main.raft.has = true
	main.raft.pos = Vector3(hp.x + 100, main.WATER_Y, hp.z - 60)
	for s in main.locations.sites:
		if Vector2(s["pos"].x, s["pos"].z).length() < 150.0:
			s["seen"] = true
	main.creative_mode = false
	main.hero.position = Vector3(40, main.ground_at(40, 20), 20)
	main.inventory.toggle()
	await _frames(240)
	main.inventory.tab = 3
	main.inventory.map_zoom = 0
	await _frames(10)
	await _shot("map_whole")
	main.inventory.map_zoom = 1
	main.inventory.map_pan = Vector2.ZERO
	await _frames(10)
	await _shot("map_close")
