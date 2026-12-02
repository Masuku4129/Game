extends SceneTree
## Микробенч запросов мира (мкс/вызов): height, zone, swamp_depth_at, blocked, grid_height, solid_top, water_level.
## godot --headless --script res://tests/cpu_world_bench.gd
var main: Node3D
func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	call_deferred("run")
func _bench(name: String, f: Callable, n: int) -> void:
	var t0 := Time.get_ticks_usec()
	for i in n:
		f.call(i)
	print("BENCH %-18s %.2f us/call" % [name, float(Time.get_ticks_usec() - t0) / n])
## Копия zone() до оптимизации (height считалась всегда) — для сравнения в одном прогоне.
func _zone_old(x: float, z: float) -> int:
	var jx: float = x + main.n_detail.get_noise_2d(x * 0.7, z * 0.7) * 9.0
	var jz: float = z + main.n_detail.get_noise_2d(z * 0.7 + 50.0, x * 0.7) * 9.0
	var v: float = main.n_zone.get_noise_2d(jx, jz)
	var y: float = main.height(x, z)
	if v < -0.86:
		return 1
	if v < -0.5 and y < main.WATER_Y + 4.5:
		return 2
	if v > 0.2 and v < 0.3:
		return 4
	return 0

func run() -> void:
	while main.get("boot_done") != true:
		await process_frame
	for i in 60:
		await process_frame
	var hp: Vector3 = main.hero.position
	var pts: Array = []
	var rg := RandomNumberGenerator.new()
	rg.seed = 3
	for i in 2000:
		pts.append(Vector2(hp.x + rg.randf_range(-60, 60), hp.z + rg.randf_range(-60, 60)))
	var n := 20000
	_bench("height", func(i): main.height(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("zone (старый, с height)", func(i): _zone_old(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("zone", func(i): main.zone(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("swamp_depth_at", func(i): main.swamp_depth_at(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("blocked", func(i): main.blocked(pts[i % 2000].x, pts[i % 2000].y, 0.4), n)
	_bench("grid_height", func(i): main.grid_height(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("solid_top", func(i): main.solid_top(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("water_level", func(i): main.water_level(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("ground_at", func(i): main.ground_at(pts[i % 2000].x, pts[i % 2000].y), n)
	_bench("(empty callable)", func(i): pass, n)
	quit()
