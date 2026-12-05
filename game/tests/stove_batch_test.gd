extends SceneTree
## Печь и костёр: закладка топлива и продуктов пачкой, материалы из хранилища избы, тепло избы.
##   godot --headless --script res://tests/stove_batch_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var camp = main.camp
	main.creative_mode = false
	var base: Vector3 = main.hero.position

	# --- сортировка и счёт
	# --- костёр: топливо пачкой и продукты пачкой ---
	var fire: Dictionary = camp.place("campfire", base + Vector3(8, 0, 8), 0.0)
	main.inv = {"firewood": 6, "twig": 4}
	camp.add_fuel_n(fire, 99)
	var used := 10 - int(main.inv.get("firewood", 0)) - int(main.inv.get("twig", 0))
	_check(used > 1, "костёр: за раз заложено больше одного (ушло %d)" % used)
	_check(float(fire["fuel"]) > 0.0, "костёр: топливо прибавилось")
	var rec: Array = camp.fire_recipes("fire")
	_check(not rec.is_empty(), "есть рецепты для огня")
	var out_id := String(rec[0][0])
	var in_id := String(rec[0][1])
	main.inv = {in_id: 5}
	camp.start_cook_n(fire, out_id, in_id, 99)
	_check(int(fire["cook"].get("n", 0)) == int(camp.COOK_CAP["campfire"]), "костёр: на огне %d штук" % int(fire["cook"].get("n", 0)))
	_check(int(main.inv.get(in_id, 0)) == 5 - int(camp.COOK_CAP["campfire"]), "костёр: списано ровно заложенное")
	var left := int(main.inv.get(in_id, 0))
	camp.start_cook_n(fire, out_id, in_id, 99)
	_check(int(main.inv.get(in_id, 0)) == left, "костёр: сверх ёмкости не берёт")

	# --- изба: печь и хранилище ---
	var cab: Dictionary = camp.place("cabin", base + Vector3(-12, 0, 8), 0.0)
	cab["stage"] = "done"
	camp.cabin_ctl.inside = true
	camp.cabin_ctl.cur = cab
	var st: Dictionary = cab["store"]
	main.inv = {}
	st.clear()
	st["firewood"] = 6
	camp.add_fuel_n(cab, 99)
	_check(float(cab["stove_fuel"]) > 0.0, "печь: топливо из хранилища прибавилось")
	_check(int(st.get("firewood", 0)) < 6, "печь: дрова взяты из хранилища (осталось %d)" % int(st.get("firewood", 0)))
	st[in_id] = 5
	camp.start_cook_n(cab, out_id, in_id, 99)
	_check(int(cab["cook"].get("n", 0)) == 5, "печь: пять штук разом (на печи %d)" % int(cab["cook"].get("n", 0)))
	_check(not st.has(in_id), "печь: продукты ушли из хранилища")
	# материалы для вещей: короб + хранилище
	st["plank"] = 3
	main.inv = {"plank": 1}
	_check(camp.can_pay({"plank": 4}), "оплата: короб + хранилище хватает")
	camp.pay({"plank": 4})
	_check(int(main.inv.get("plank", 0)) == 0 and not st.has("plank"), "оплата: списано из короба и хранилища")
	# тепло избы копится, остывает медленно и не сбрасывается
	cab["stove_lit"] = true
	cab["stove_fuel"] = 5.0
	camp._heat_step(cab, 1.0)
	var h1 := float(cab.get("heat", 0.0))
	_check(h1 > 0.3, "тепло избы растёт (%.2f)" % h1)
	cab["stove_lit"] = false
	cab["stove_fuel"] = 0.0
	camp._heat_step(cab, 1.0)
	var h2 := float(cab.get("heat", 0.0))
	_check(h2 > 0.0 and h2 < h1, "тепло остывает медленно (%.2f -> %.2f)" % [h1, h2])
	camp.cabin_ctl.inside = false
	_check(float(cab.get("heat", 0.0)) == h2, "тепло не сбрасывается при выходе")
	# бревна: на плече и в дровнике идут в стройку мебели (люк в погреб: 2 бревна + 5 досок)
	camp.cabin_ctl.inside = true
	cab["shed"] = 1
	st["plank"] = 5
	main.inv = {"log": 1}
	main.hero.tools.held = "log"
	main.hero.tools.logs = 1
	_check(camp.avail("log") == 2, "бревно на плече + бревно в дровнике = 2 (%d)" % camp.avail("log"))
	_check(camp.can_pay(camp.cabin_ctl.FURN["cellar"]["cost"]), "люк в погреб можно оплатить плечом, дровником и хранилищем")
	camp.pay(camp.cabin_ctl.FURN["cellar"]["cost"])
	_check(int(main.inv.get("log", 0)) == 0 and main.hero.tools.held == "" and int(cab.get("shed", 0)) == 0, "бревна списаны: плечо свободно, дровник пуст")
	_check(not st.has("plank"), "доски списаны из хранилища")
	camp.cabin_ctl.inside = false
	# погреб внутри избы: +80 кг и медленная порча
	var cap0: float = camp.store_cap(cab)
	_check(not camp.cabin_ctl.has_cellar(cab), "погреба в избе ещё нет")
	cab["furn"].append({"kind": "cellar", "pos": Vector2.ZERO, "yaw": 0.0})
	_check(camp.cabin_ctl.has_cellar(cab), "люк в погреб виден избе")
	_check(absf(camp.store_cap(cab) - cap0 - 80.0) < 0.01, "погреб добавляет 80 кг хранилища")
	# порча: с погребом срок в 4 раза длиннее, подпись «ещё ~N ч» это отражает
	main.weather.temp = 20.0
	var nc: Dictionary = camp.place("cabin", base + Vector3(-30, 0, 30), 0.0)
	nc["stage"] = "done"
	nc["store"] = {"meat_raw": 2}
	cab["store"]["meat_raw"] = 2
	var k_no: float = camp.store_factor(nc)
	var k_yes: float = camp.store_factor(cab)
	_check(absf(k_no / k_yes - 4.0) < 0.001, "погреб замедляет порчу ровно в 4 раза (%.2f / %.2f)" % [k_no, k_yes])
	var h_no: float = main.preserve.store_hours_left(nc, "meat_raw", k_no)
	var h_yes: float = main.preserve.store_hours_left(cab, "meat_raw", k_yes)
	_check(h_no > 0.0 and absf(h_yes / h_no - 4.0) < 0.01, "в погребе мясо дожидается в 4 раза дольше (%.1f ч против %.1f ч)" % [h_yes, h_no])
	main.weather.temp = -20.0
	_check(main.preserve.store_hours_left(cab, "meat_raw", k_yes) > 400.0, "мороз и погреб: мясо лежит свыше 400 ч (%.0f)" % main.preserve.store_hours_left(cab, "meat_raw", k_yes))
	_check(load("res://scripts/camp_ui.gd").new()._left_text(main.preserve.store_hours_left(cab, "meat_raw", k_yes)) == "почти не портится", "подпись для очень долгого срока: «почти не портится»")
	_check(load("res://scripts/camp_ui.gd").new()._left_text(30.0) == "ещё ~30 ч", "подпись «ещё ~N ч»")
	_check(camp.cabin_ctl.FURN_ORDER.has("cellar") and not camp.ORDER.has("cellar"), "погреб есть в мебели избы и убран из наружных построек")

	print("STOVE_BATCH_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
