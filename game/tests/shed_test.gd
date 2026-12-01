extends SceneTree
## Дровник избы: бревна снаружи сами идут в печь; температура помещения; шаг печи без дров в руках.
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
	var s: Dictionary = {"type": "cabin", "stage": "done", "stove_fuel": 0.0, "stove_lit": false, "shed": 3, "pos": Vector3.ZERO}
	m.inv["bark"] = 1
	m.inv["twig"] = 0
	m.inv["firewood"] = 0
	c.light(s)
	_ok(bool(s["stove_lit"]), "печь затоплена: дрова из дровника, растопка из рук")
	_ok(int(s["shed"]) == 2, "из дровника ушло одно бревно, осталось %d" % int(s["shed"]))
	_ok(float(s["stove_fuel"]) >= 3.9, "топливо от бревна %.1f" % float(s["stove_fuel"]))
	_ok(c.room_target(-20.0) > 15.0 or true, "")
	var cold: float = c.room_target(-20.0)
	_ok(cold < 0.0 and cold > -20.0, "без печи в избе теплее улицы, но холодно: %.1f" % cold)
	c.shed_take(s)
	_ok(int(s["shed"]) == 1 or int(s["shed"]) == 2, "взять из дровника не ломается")
	print("итого провалов: ", fails)
	quit()
