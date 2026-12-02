extends SceneTree
## Площадки малых построек: закладка без оплаты, внесение из рюкзака по ресурсам, «Строить», разборка возвращает всё,
## сохранение площадки, площадка не преграда и не работает как готовая постройка.
##   godot --headless --script res://tests/site_test.gd

var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var camp = main.camp
	main.creative_mode = false
	main.inv = {}
	var pos: Vector3 = main.hero.position + Vector3(8, 0, 8)
	for t: String in camp.SITE_TYPES:
		var s: Dictionary = camp.place(t, pos + Vector3(float(camp.SITE_TYPES.find(t)) * 5.0, 0, 0), 0.2, {"stage": "site", "have": {}})
		_check(camp.small_site(s), "%s: площадка" % t)
		_check((s["blockers"] as Array).is_empty() and (s["solids"] as Array).is_empty(), "%s: площадка без преград" % t)
		_check(not s.has("bprog"), "%s: работа не начата до «Строить»" % t)
		main.inv = {}
		var need: Dictionary = camp.need_of(s)
		_check(not need.is_empty(), "%s: нужды из цены" % t)
		_check(not camp.site_ready(s), "%s: пустая не готова" % t)
		for id: String in need:
			if id == "log":
				continue
			camp.deposit_res(s, id)
			_check(int((s["have"] as Dictionary).get(id, 0)) == 0, "%s: без запаса в рюкзаке ничего не легло (%s)" % [t, id])
			main.inv[id] = int(need[id]) + 2
		var main_ok := true
		for id2: String in need:
			if id2 == "log":
				continue
			camp.deposit_res(s, id2)
			if int((s["have"] as Dictionary).get(id2, 0)) != int(need[id2]):
				main_ok = false
			_check(int(main.inv.get(id2, 0)) == 2, "%s: %s — лишнее осталось в рюкзаке" % [t, id2])
		_check(main_ok, "%s: всё внесено" % t)
		if need.has("log"):
			_check(not camp.site_ready(s), "%s: без брёвен не готова" % t)
			camp.deposit_item(s, "log", int(need["log"]))
		_check(camp.site_ready(s), "%s: готова к стройке" % t)
		var acts: Array = []
		main.hero.position = s["pos"] + Vector3(0, 0, 1.2)
		acts = camp.actions()
		_check(acts.size() >= 1 and String(acts[0][0]).begins_with("Стройка"), "%s: кнопка меню стройки" % t)
		camp.start_building(s)
		_check(not camp.small_site(s) and not s.has("have"), "%s: площадка закрыта" % t)
		_check(not (s["blockers"] as Array).is_empty() or not (s["solids"] as Array).is_empty() or t == "cache", "%s: после стройки есть габариты" % t)
	# разборка площадки возвращает всё внесённое; сохранение площадки
	main.inv = {}
	var s2: Dictionary = camp.place("leanto", pos + Vector3(-10, 0, 0), 0.0, {"stage": "site", "have": {}})
	main.inv = {"branch": 3, "spruce_twigs": 4}
	camp.deposit_res(s2, "branch")
	camp.deposit_res(s2, "spruce_twigs")
	var saved: Dictionary = camp.to_save()
	_check(JSON.stringify(saved).contains("site"), "площадка в сохранении")
	camp.dismantle(s2)
	_check(int(main.inv.get("branch", 0)) == 3 and int(main.inv.get("spruce_twigs", 0)) == 4, "разборка вернула всё внесённое")
	print("site_test done fails=", fails)
	quit(1 if fails > 0 else 0)
