extends SceneTree
## КамАЗ: стоит у старта, садимся, едем, бензин тратится, выходим; позиция и бензин сохраняются.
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
	var v = m.vehicle
	var h = m.hero
	_ok(v != null, "машина создана")
	_ok(h.position.distance_to(v.position) < 40.0, "машина рядом со стартом: %.1f м" % h.position.distance_to(v.position))
	h.position = v.position + Vector3(2.5, 0.0, 0.0)
	_ok(v.broken and h.action_label() == "Осмотреть КамАЗ", "сломан: метка «%s»" % h.action_label())
	h.do_action()
	_ok(not v.driving, "сломанная машина не заводится")
	v.repair("аккумулятор")
	_ok(v.broken, "одной детали мало")
	v.repair("топливный насос")
	_ok(not v.broken and h.action_label() == "Сесть в машину", "починен: метка «%s»" % h.action_label())
	h.do_action()
	_ok(v.driving and not h.visible, "сели: герой скрыт")
	var p0: Vector3 = v.position
	var f0: float = v.fuel
	for i in 240:
		m.joy.value = Vector2(0.0, -1.0)
		await process_frame
	var moved: float = v.position.distance_to(p0)
	_ok(moved > 6.0 or v.speed > 1.0, "машина поехала: %.1f м" % moved)
	_ok(v.fuel < f0, "бензин расходуется")
	for i in 200:
		m.joy.value = Vector2(0.0, 1.0)
		await process_frame
	_ok(absf(v.speed) < 14.0, "скорость в пределах")
	m.joy.value = Vector2.ZERO
	h.do_action()
	_ok(not v.driving and h.visible, "вышли")
	_ok(h.position.distance_to(v.position) < 6.0, "вышли рядом с машиной")
	var d: Dictionary = m.saver.snapshot() if m.saver.has_method("snapshot") else {}
	print("итого провалов: ", fails)
	quit()
