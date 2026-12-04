extends SceneTree
## Кружки состояний (hud.rings) скрываются в режимах: стройка, пауза/настройки, справочник и показываются снова после выхода;
## в рюкзаке/ремесле и внутри избы они остаются на экране. Реальный мир (main.tscn), SAVE_AUTO=new.
##   godot --headless --script res://tests/hud_modes_test.gd
var fails := 0
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(20)
	var rings: Control = main.hud.rings
	_check(rings.visible, "в обычной игре кружки видны")
	# стройка
	main.camp.build.start()
	await _frames(3)
	_check(not rings.visible, "стройка: кружки скрыты")
	main.camp.build.stop()
	await _frames(3)
	_check(rings.visible, "после стройки кружки видны")
	# рюкзак
	main.inventory.open()
	await _frames(5)
	_check(rings.visible, "рюкзак: кружки остаются на экране")
	main.inventory.close()
	await _frames(40)
	_check(rings.visible, "после рюкзака кружки видны")
	# изба изнутри
	if main.camp.cabin_ctl != null:
		main.camp.cabin_ctl.inside = true
		await _frames(3)
		_check(rings.visible, "изба изнутри: кружки остаются на экране")
		main.camp.cabin_ctl.inside = false
		await _frames(3)
		_check(rings.visible, "после избы кружки видны")
	else:
		_check(false, "нет cabin_ctl")
	# пауза: настройки
	main.settings.open()
	await _frames(5)
	_check(get_root_paused(), "настройки ставят паузу")
	_check(not rings.visible, "настройки/пауза: кружки скрыты")
	main.settings.close()
	await _frames(3)
	_check(rings.visible, "после настроек кружки видны")
	# справочник
	main.guide.open()
	await _frames(3)
	_check(not rings.visible, "справочник: кружки скрыты")
	main.guide.close()
	await _frames(3)
	_check(rings.visible, "после справочника кружки видны")
	print("hud_modes_test: провалов ", fails)
	quit(1 if fails > 0 else 0)

func get_root_paused() -> bool:
	return paused
