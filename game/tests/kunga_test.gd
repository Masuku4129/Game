extends SceneTree
## Кунг: вход с задней двери, отдельная локация, действия, тепло, выход.
var fails := 0
func _ok(c: bool, t: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", t)
func _initialize() -> void:
	var m: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(m)
	for _i in 600:
		await process_frame
		if m.vehicle != null and m.hero != null and m.get("boot_done") == true:
			break
	await create_timer(1.0).timeout
	var v = m.vehicle
	var h = m.hero
	v.broken = false
	h.position = v.position + Basis(Vector3.UP, v.yaw) * Vector3(0, 0, 5.2)
	_ok(h.action_label() == "Войти в кунг", "метка у задней двери: «%s»" % h.action_label())
	h.do_action()
	for i in 10:
		await process_frame
	var k = v.kunga
	_ok(k.inside, "вошли в кунг")
	_ok(h.position.y > 500.0, "герой во внутренней локации: y=%.0f" % h.position.y)
	var acts: Array = m.camp.actions()
	var names: Array = acts.map(func(a): return a[0])
	_ok("Выйти" in names, "есть «Выйти»: %s" % str(names))
	# внутри ходьба упирается в стены
	h.position = k.org + Vector3(0, 0, 0.0)
	for i in 5:
		await process_frame
	_ok(m.blocked(k.org.x + 1.1, k.org.z, 0.3), "стена кунга — препятствие")
	_ok(m.blocked(k.org.x + 0.6, k.org.z - 1.0, 0.3), "нары — препятствие")
	_ok(k.warm_bonus() >= 0.3 and v.warm_bonus() >= 0.3, "в кунге тепло: %.2f" % k.warm_bonus())
	k.toggle_heater()
	_ok(k.warm_bonus() > 0.5, "с отопителем жарче: %.2f" % k.warm_bonus())
	if "-shot" in OS.get_cmdline_user_args() or true:
		h.position = k.org + Vector3(0, 0, 1.2)
		for i in 8:
			await process_frame
		DirAccess.make_dir_recursive_absolute("/tmp/kz")
		root.get_texture().get_image().save_png("/tmp/kz/k_in.png")
	k.leave()
	_ok(not k.inside and h.position.y < 100.0, "вышли: y=%.1f" % h.position.y)
	_ok(h.position.distance_to(v.position) < 8.0, "вышли у машины: %.1f м (h %s v %s out %s)" % [h.position.distance_to(v.position), str(h.position), str(v.position), str(k.outside_pos())])
	print("итого провалов: ", fails)
	quit(fails)
