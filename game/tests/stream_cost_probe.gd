extends SceneTree
## Стоимость частей чанка на одном потоке (мкс/вызов и мс на чанк): что именно дорого при подгрузке.
##   STATION=1 godot --headless --path . --script res://tests/stream_cost_probe.gd
const WC = preload("res://scripts/world_chunk.gd")
var main: Node3D
func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	call_deferred("run")
func _t(name: String, f: Callable, n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		f.call(i)
	var us := float(Time.get_ticks_usec() - t0) / n
	print("%-26s %8.2f us/call" % [name, us])
	return us
func run() -> void:
	while main.get("boot_done") != true:
		await process_frame
	for i in 30:
		await process_frame
	var pts: Array = []
	var rg := RandomNumberGenerator.new()
	rg.seed = 5
	for i in 2000:
		pts.append(Vector2(rg.randf_range(-600, 600), rg.randf_range(-600, 900)))
	var n := 6000
	_t("height", func(i): main.height(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("forest_density", func(i): main.forest_density(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("zone", func(i): main.zone(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("swamp_depth_at", func(i): main.swamp_depth_at(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("n_detail.get_noise_2d", func(i): main.n_detail.get_noise_2d(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("biome", func(i): main.biome(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("cliff_k", func(i): main.cliff_k(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("river_dist", func(i): main.river_dist(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("wf_water", func(i): main.wf_water(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("_old_lake_k", func(i): main._old_lake_k(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("wet_k", func(i): main.wet_k(pts[i % 2000].x, pts[i % 2000].y, 0.0), n)
	_t("road.mod_h", func(i): main.road.mod_h(pts[i % 2000].x, pts[i % 2000].y, 3.0), n)
	_t("road.corridor_k", func(i): main.road.corridor_k(pts[i % 2000].x, pts[i % 2000].y), n)
	_t("wf.relief", func(i): main.wf.relief(pts[i % 2000].x, pts[i % 2000].y, 0.5, 0.0), n)
	var keys := [Vector2i(0, 5), Vector2i(-3, 2), Vector2i(4, -4), Vector2i(-6, 8), Vector2i(2, 10)]
	var tot_t := 0.0
	var tot_v := 0.0
	for k in keys:
		var t0 := Time.get_ticks_usec()
		var job := WC.tile_begin(main, k.x, k.y)
		while not WC.tile_step(job, 1 << 40):
			pass
		var t1 := Time.get_ticks_usec()
		var tile: Dictionary = job["tile"]
		var vc := {}
		for r in main.wscene.veg.rules:
			vc[r[0]] = main.wscene.veg.counts[r[0]]
		var vj := WC.veg_begin(main, k.x, k.y, main.wscene.veg.rules, vc, tile)
		while not WC.veg_step(vj, 1 << 40):
			pass
		var t2 := Time.get_ticks_usec()
		tot_t += float(t1 - t0) / 1000.0
		tot_v += float(t2 - t1) / 1000.0
		print("чанк %s: рельеф+поля %.1f мс, расстановка %.1f мс (%d экз.)" % [k, float(t1 - t0) / 1000.0, float(t2 - t1) / 1000.0, int((vj["out"] as Dictionary)["n"])])
	print("среднее: рельеф %.1f мс, расстановка %.1f мс" % [tot_t / keys.size(), tot_v / keys.size()])
	quit()
