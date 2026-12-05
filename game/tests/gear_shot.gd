extends SceneTree
## Снимки: новые постройки, одежда/рюкзак/снегоступы на герое, инвентарь и ремесло.
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1920x864 --script res://tests/gear_shot.gd
var main: Node3D
var out_dir := "/tmp/shots_gear"

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(8)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("SHOT ", name, " ", img.get_size())

func _put(p: Vector3, yaw: float, dist: float, pitch: float = 20.0) -> void:
	p.y = main.ground_at(p.x, p.z)
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch

func _find_flat(near: Vector3) -> Vector3:
	for r in range(6, 70, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if main.ground_normal(p.x, p.z).y > 0.97 and main.height(p.x, p.z) > main.WATER_Y + 1.0 and not main.blocked(p.x, p.z, 6.0):
				return p
	return near

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	main.creative_mode = true
	var base := _find_flat(main.hero.position)
	# постройки в ряд
	var types := ["drying_rack", "smokehouse", "clay_oven", "cellar", "fence", "well", "snare"]
	var i := 0
	for t in types:
		var p: Vector3 = base + Vector3(-9.0 + 3.0 * i, 0, 0)
		p.y = main.height(p.x, p.z)
		var s: Dictionary = main.camp.place(t, p, 0.0)
		if t in ["clay_oven", "smokehouse"]:
			s["fuel"] = 1.0
			s["lit"] = true
		i += 1
	await _frames(10)
	_put(base + Vector3(0, 0, 0), 0.0, 14.0, 35.0)
	await _shot("camp_row")
	_put(base + Vector3(-3, 0, 4), 0.2, 7.0, 25.0)
	await _shot("camp_left")
	_put(base + Vector3(3, 0, 4), -0.3, 7.0, 25.0)
	await _shot("camp_right")
	# одежда
	main.inv = {}
	main.worn = {"head": "fur_hat", "body": "hide_jacket", "legs": "fur_pants", "hands": "fur_mittens", "feet": "hide_boots", "back": "pack_hide", "snow": "snowshoes"}
	main.hero.refresh_clothing()
	await _frames(10)
	var hp: Vector3 = base + Vector3(0, 0, 8)
	_put(hp, 0.0, 3.4, 8.0)
	await _shot("gear_front")
	_put(hp, 3.14, 3.4, 8.0)
	await _shot("gear_back")
	_put(hp, 1.57, 3.4, 8.0)
	await _shot("gear_side")
	main.worn = {"head": "hide_cap", "body": "bast_shirt", "legs": "hide_pants", "hands": "hide_gloves", "feet": "bast_shoes", "back": "pack_frame"}
	main.hero.refresh_clothing()
	await _frames(10)
	_put(hp, 0.5, 3.4, 8.0)
	await _shot("gear_summer")
	# инвентарь
	var inv = main.inventory
	main.inv = {"twig": 6, "firewood": 4, "fiber": 7, "knife": 1, "axe": 1, "berry": 5, "mushroom": 3, "fur_hat": 1, "hide_jacket": 1, "torch": 2, "flask": 1, "rope": 2, "resin": 3, "yarrow": 2, "snowshoes": 1, "pebble": 8}
	inv.open()
	await _frames(40)
	await _shot("inv_bag")
	inv.tab = 1
	await _frames(10)
	await _shot("inv_craft")
	inv.tab = 1
	inv.cfilter = "wear"
	await _frames(10)
	await _shot("inv_craft_wear")
	quit(0)
