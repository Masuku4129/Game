extends SceneTree
## Герой внутри контура стройки избы выталкивается наружу.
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
	var c = m.camp
	var p := Vector3(10, m.ground_at(10, 10), 10)
	var s: Dictionary = c.place("cabin", p, 0.0, {"stage": "site", "have": {}})
	m.hero.position = p + Vector3(0.5, 0.0, 0.5)
	c.eject_hero(s)
	var lp: Vector3 = c._xf(s).affine_inverse() * m.hero.position
	_ok(absf(lp.x) >= 3.1 or absf(lp.z) >= 3.3, "герой вынесен за контур: %s" % str(lp))
	m.hero.position = p + Vector3(8.0, 0.0, 0.0)
	var before: Vector3 = m.hero.position
	c.eject_hero(s)
	_ok(m.hero.position == before, "снаружи не трогаем")
	print("итого провалов: ", fails)
	quit()
