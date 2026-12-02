extends SceneTree
## Снимки выживания: плот на реке, топь (кочки/окна/пузыри), значки состояний, половодье, лёд.
##   SHOT_DIR=/tmp/shots_surv SHOT_SCENES=raft,swamp,chips,flood,ice xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/survival_shot.gd
const RP := preload("res://scripts/river_path.gd")
var main: Node3D
var out_dir := "/tmp/shots_surv"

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
		names = PackedStringArray(["raft", "swamp", "chips", "flood", "ice"])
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
	_put(main.hero.position, yaw + PI, 7.0)
	await _frames(10)
	await _shot("raft_a")
	main.joy.value = Vector2(0.0, -1.0)
	main.hero.cam_yaw = main.rig.rotation.y
	await _frames(90)
	await _shot("raft_b")
	main.joy.value = Vector2.ZERO
	main.raft.dismount()

func _scene_swamp() -> void:
	var best := Vector3.INF
	var bd := 0.0
	for gx in range(-220, 220, 6):
		for gz in range(-220, 220, 6):
			var dd: float = main.swamp_depth_at(gx, gz)
			if dd > bd and main.height(gx, gz) > main.WATER_Y + 0.2:
				bd = dd
				best = Vector3(gx, 0, gz)
	best.y = main.ground_at(best.x, best.z)
	_put(best + Vector3(6, 0, 0), 0.5, 10.0)
	main.hero.position = best + Vector3(6, 0, 0)
	main.hero.position.y = main.ground_at(best.x + 6, best.z)
	await _frames(20)
	await _shot("swamp_a")
	_put(best, 1.2, 6.0)
	main.hero.position = best
	await _frames(120)
	await _shot("swamp_b")
	main.hero.swamp_sink = 0.0

func _scene_chips() -> void:
	main.weather.temp = 2.0
	main.weather.precip = 0.7
	main.hero.soaked = 0.8
	main.warmth = 0.2
	main.thirst = 0.2
	main.bleed = 0.2
	main.survival._gap = 0.0
	main.survival.seen.clear()
	await _frames(20)
	await _shot("chips")
	main.weather.precip = 0.0
	main.hero.soaked = 0.0
	main.warmth = 0.8
	main.thirst = 1.0
	main.bleed = 0.0

func _scene_flood() -> void:
	var sh := _shore()
	var sp: Vector3 = sh["shore"]
	_put(sp + Vector3(0, 0, 0), 0.6, 12.0)
	main.hero.position = sp
	await _frames(10)
	await _shot("flood_0")
	main.weather.flood = 1.0
	main.set_flood(1.0)
	await _frames(10)
	await _shot("flood_1")
	main.weather.flood = 0.0
	main.set_flood(0.0)

func _scene_ice() -> void:
	main.weather.temp = -12.0
	main.weather.ice = 0.9
	main.weather.snow = 0.6
	var sh := _shore()
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	var p := sp + Vector3(dir.x * 3.0, 0.0, dir.y * 3.0)
	p.y = main.water_level(p.x, p.z)
	_put(p, atan2(dir.x, dir.y) + PI, 9.0)
	main.hero.position = p
	await _frames(60)
	await _shot("ice_a")
	main.weather.ice = 0.0
	main.weather.snow = 0.0
	main.weather.temp = 10.0

func _scene_fish() -> void:
	main.weather.temp = 12.0
	main.weather.ice = 0.0
	var sh := _shore()
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	main.inv["fishing_rod"] = 1
	main.hero.position = sp
	main.hero.body.rotation.y = atan2(dir.x, dir.y)
	_put(sp, atan2(dir.x, dir.y) + 0.9, 6.0)
	await _frames(6)
	main.fishing.do_action()
	await _frames(70)
	await _shot("fish_wait")
	main.fishing.st = main.fishing.BITE
	main.fishing.t = 5.0
	await _frames(10)
	await _shot("fish_bite")
	main.fishing._stop("")
