extends SceneTree
## Снимки воды у бобровых плотин (xvfb + opengl3):
##   SHOT_DIR=/tmp/water xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/water_shot.gd
## SHOT_TAG — префикс файлов (before/after). Не входит в обязательный набор проверок.
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var out := OS.get_environment("SHOT_DIR") if OS.get_environment("SHOT_DIR") != "" else "/tmp/water"
	var tag := OS.get_environment("SHOT_TAG") if OS.get_environment("SHOT_TAG") != "" else "shot"
	DirAccess.make_dir_recursive_absolute(out)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	var cols: Array = main.beavers.colonies
	print("colonies ", cols.size(), " seed ", main.map_seed)
	var ci := 0
	for c: Dictionary in cols:
		var cp: Vector3 = c["c"]
		var t: Vector3 = c["t"]
		var k := 0
		for u: float in [-45.0, -25.0, -8.0, 10.0, 25.0]:
			var p := cp + t * u
			p.y = main.ground_at(p.x, p.z)
			main.hero.position = p
			main.rig.position = p
			main.rig.rotation.y = atan2(-t.x, -t.z) + (0.0 if k % 2 == 0 else PI)
			main.rig.distance = 16.0
			main.rig.pitch = 30.0
			await _frames(8)
			var img := root.get_viewport().get_texture().get_image()
			img.save_png("%s/%s_c%d_%d.png" % [out, tag, ci, k])
			k += 1
		ci += 1
	print("SHOTS done")
	quit(0)
