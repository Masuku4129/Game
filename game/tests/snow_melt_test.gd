extends SceneTree
## Зимой у костра снег топится в воду, если есть ёмкость; без костра/ёмкости — нет.
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	m.hero.position = Vector3(5, m.ground_at(5, 5), 5)
	m.inv["flask"] = 1
	m.inv["water"] = 0
	_ok(not m.melt_ready(), "без снега и костра топить нельзя")
	_ok(m.water_space() == 2, "туесок вмещает 2 глотка, а не %d" % m.water_space())
	m.melt_snow()
	_ok(int(m.inv.get("water", 0)) == 2, "после топки 2 воды, а не %s" % str(m.inv.get("water", 0)))
	m.melt_snow()
	_ok(int(m.inv.get("water", 0)) == 2, "сверх ёмкости не набирается")
	print("итого провалов: ", fails)
	quit()
