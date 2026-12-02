extends SceneTree
## Снимки плота: 4 ракурса, день/ночь, у берега и на течении.
##   SHOT_DIR=/tmp/raft_shots xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/raft_shot.gd
const RP := preload("res://scripts/river_path.gd")
var main: Node3D
var out_dir := "/tmp/raft_shots"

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
	print("SHOT ", name)

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out_dir = d
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	main.weather.next_change = 1.0e9
	var names := OS.get_environment("SHOT_SCENES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(["raft"])
	for n in names:
		await call("_scene_" + n)
	quit(0)

func _put(p: Vector3, yaw: float, dist: float) -> void:
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist

func _shore() -> Dictionary:
	var sd: int = main.map_seed
	for x in range(-200, 201, 10):
		var zc := RP.zc(float(x), sd)
		for side: float in [-1.0, 1.0]:
			var z := zc
			var st := 0
			while st < 80:
				z += side * 0.5
				st += 1
				if main.ground_at(float(x), z) > main.water_level(float(x), z) + 0.25:
					break
			if st >= 80 or st < 6:
				continue
			var dep: float = main.water_level(float(x), z - side * 4.0) - main.ground_at(float(x), z - side * 4.0)
			if dep > 0.55 and not main.blocked(float(x), z, 1.0):
				return {"shore": Vector3(float(x), main.ground_at(float(x), z), z), "dir": Vector2(0.0, -side)}
	return {}

func _scene_raft() -> void:
	main.weather.temp = 12.0
	main.weather.ice = 0.0
	var sh := _shore()
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	main.inv["raft"] = 1
	main.inv["bog_pole"] = 1
	main.hero.position = sp
	main.hero.body.rotation.y = atan2(dir.x, dir.y)
	await _frames(4)
	main.raft.launch()
	main.raft.vel = Vector2.ZERO
	main.raft.board()
	var yaw := atan2(dir.x, dir.y)
	for tt: Array in [["day", 12.0], ["night", 23.0]]:
		main.t_hours = tt[1]
		for k in 4:
			_put(main.hero.position, yaw + k * PI * 0.5, 6.0)
			await _frames(12)
			await _shot("%s_shore_%d" % [tt[0], k])
	# на течении: отплыли от берега, едем
	main.joy.value = Vector2(0.0, -1.0)
	main.hero.cam_yaw = main.rig.rotation.y
	await _frames(150)
	for tt: Array in [["day", 12.0], ["night", 23.0]]:
		main.t_hours = tt[1]
		for k in [0, 2]:
			_put(main.hero.position, yaw + k * PI * 0.5 + 0.6, 6.0)
			await _frames(12)
			await _shot("%s_river_%d" % [tt[0], k])
	main.joy.value = Vector2.ZERO
	main.raft.dismount()

## Ночь у берега: с пеной и без неё (проверка, что белое свечение вокруг плота — это пена, а не вода).
func _scene_raftnight() -> void:
	main.weather.temp = 12.0
	main.weather.ice = 0.0
	var sh := _shore()
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	main.inv["raft"] = 1
	main.hero.position = sp
	main.hero.body.rotation.y = atan2(dir.x, dir.y)
	await _frames(4)
	main.raft.launch()
	main.raft.vel = Vector2.ZERO
	main.raft.board()
	var yaw := atan2(dir.x, dir.y)
	main.t_hours = 23.0
	_put(main.hero.position, yaw, 6.0)
	await _frames(20)
	await _shot("n_foam")
	main.raft._foam.visible = false
	main.raft.set_process(false)
	await _frames(6)
	await _shot("n_nofoam")
