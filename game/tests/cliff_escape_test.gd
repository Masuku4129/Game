extends SceneTree
## Застревание на отвесе: герой, оказавшийся на почти вертикальном участке, всегда может уйти вниз
## или на более пологое — шаги не режутся «невидимой стеной».
##   godot --headless --path . --script res://tests/cliff_escape_test.gd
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
	for i in 20:
		await process_frame
	var h = m.hero
	var tested := 0
	var stuck := 0
	var h_half: float = m.world_half() - 20.0
	var x := -h_half
	while x < h_half and tested < 40:
		var z := -h_half
		while z < h_half and tested < 40:
			var n: Vector3 = m.ground_normal(x, z)
			if n.y < 0.2 and m.water_level(x, z) < m.ground_at(x, z):
				h.position = Vector3(x, m.ground_at(x, z), z)
				h.airborne = false
				h.depth = 0.0
				h.sliding = 0.0
				var down := Vector3(n.x, 0.0, n.z).normalized()
				tested += 1
				var ok := false
				for ang in [0.0, 0.6, -0.6, 1.2, -1.2]:
					var d := down.rotated(Vector3.UP, ang) * 0.3
					if h._can_walk(h.position + d):
						ok = true
						break
				if not ok:
					stuck += 1
					var q: Vector3 = h.position + down * 0.3
					print("  застрял: n.y=%.2f ahead n.y=%.2f dy=%.2f cliff=%s free=%s blocked=%s" % [n.y, m.ground_normal(q.x, q.z).y, m.ground_at(q.x, q.z) - h.position.y, h._cliff_ahead(q), h._free_at(q), m.blocked(q.x, q.z, 0.32, h.position.y)])
			z += 6.0
		x += 6.0
	print("отвесных точек проверено: %d, застревающих: %d" % [tested, stuck])
	_c(tested > 0, "в мире есть отвесные места")
	_c(stuck == 0, "с отвеса всегда есть шаг вниз/на пологое (застревающих: %d)" % stuck)
	quit(1 if fails > 0 else 0)
