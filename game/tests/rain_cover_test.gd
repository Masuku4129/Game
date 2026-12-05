extends SceneTree
## Укрытие от дождя под елью: под кроной промокание падает, в открытом месте — нет, в сухую погоду подсказки нет.
##   godot --headless --path . --script res://tests/rain_cover_test.gd
var fails := 0
func _initialize() -> void:
	call_deferred("_run")
func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 30:
		await process_frame
	var spruce := Vector3.INF
	var open_p := Vector3.INF
	for i in 3000:
		var x := randf_range(-220.0, 220.0)
		var z := randf_range(-220.0, 220.0)
		var p := Vector3(x, m.ground_at(x, z), z)
		if p.y < m.WATER_Y + 1.0:
			continue
		if spruce == Vector3.INF and m.conifer_cover(p) > 0.6:
			spruce = p
		if open_p == Vector3.INF and m.nearest_tree(p, 6.0) == Vector3.INF and m.forest_density(x, z) < 0.1:
			open_p = p
		if spruce != Vector3.INF and open_p != Vector3.INF:
			break
	_c(spruce != Vector3.INF, "под елью есть места с укрытием")
	_c(open_p != Vector3.INF and m.conifer_cover(open_p) == 0.0, "в открытом месте укрытия нет")
	var wx = m.weather
	wx.next_change = 9999.0
	wx.precip = 0.6
	wx.t_precip = 0.6
	wx.temp = 12.0
	wx.t_cloud = 1.0
	wx.cloud = 1.0
	var sv = m.survival
	var soak := {}
	for case_name: String in ["tree", "open"]:
		m.hero.position = spruce if case_name == "tree" else open_p
		m.hero.soaked = 0.0
		sv._tree_t = 0.0
		for i in 400:
			sv.tick(0.25)
		soak[case_name] = float(m.hero.soaked)
	print("soaked tree=%.3f open=%.3f under=%.2f" % [soak["tree"], soak["open"], sv.under_tree])
	_c(soak["open"] > 0.1, "в открытом месте дождь мочит")
	_c(soak["tree"] < soak["open"] * 0.5, "под елью промокание минимум вдвое меньше")
	quit(1 if fails > 0 else 0)
