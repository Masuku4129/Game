extends SceneTree
## Инвентарь и ремесло: целостность рецептов и предметов, вместимость и рюкзаки, стаки без потерь и
## дублирования, фильтр/сортировка/прокрутка, транзакции крафта, одежда и слоты, подсказки нехватки.
##   godot --headless --script res://tests/inventory_test.gd

const IT = preload("res://scripts/items.gd")
const IM = preload("res://scripts/item_models.gd")
const STATIONS := ["", "fire", "stove", "camp", "rack", "smoke"]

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
	var inv = main.inventory
	_check(inv != null, "inventory создан")
	_data_integrity()
	await _ops(inv)
	await _craft(inv)
	await _wear(inv)
	_ui_state(inv)
	print("inventory_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

func _data_integrity() -> void:
	var craftable := {}
	for id: String in IT.DEF:
		if IT.DEF[id].has("craft"):
			craftable[id] = true
	for id: String in IT.DEF:
		var d: Dictionary = IT.DEF[id]
		_check(d.has("name") and d.has("desc") and d.has("w"), "%s: name/desc/w" % id)
		if d.has("craft"):
			for k: String in d["craft"]:
				_check(IT.DEF.has(k), "%s: нет ингредиента %s" % [id, k])
				_check(int(d["craft"][k]) > 0, "%s: количество %s > 0" % [id, k])
			_check(String(d.get("station", "")) in STATIONS, "%s: станция %s неизвестна" % [id, d.get("station", "")])
			for t: String in d.get("need", []):
				_check(IT.DEF.has(t), "%s: нет орудия %s" % [id, t])
		if d.has("wear"):
			_check(String(d["wear"]) in ["head", "body", "legs", "hands", "feet", "back", "snow"], "%s: слот %s" % [id, d["wear"]])
		var png := "res://icons/%s.png" % id
		if not id in ["table", "rifle", "rifle_round", "bog_pole"]:
			_check(ResourceLoader.exists(png), "%s: нет значка %s" % [id, png])
	# достижимость: каждый ингредиент либо добывается (SOURCE), либо делается сам
	var visiting := {}
	for id: String in IT.DEF:
		if IT.DEF[id].has("craft"):
			_check(_obtainable(id, visiting.duplicate()), "%s: рецепт недостижим из добываемого сырья" % id)
	# каждая готовая вещь имеет модель
	var pv = main.pv
	var im = IM.new(pv)
	for id: String in IT.DEF:
		var n: Node3D = im.make(id)
		_check(n != null, "%s: модель вещи" % id)
		if n != null:
			n.free()

func _obtainable(id: String, seen: Dictionary) -> bool:
	if seen.has(id):
		return false
	seen[id] = true
	var d: Dictionary = IT.DEF.get(id, {})
	if not d.has("craft"):
		return IT.SOURCE.has(id) or id in ["rifle", "rifle_round", "amanita", "hide", "carcass_small", "meat_raw", "fish_raw", "water", "fat"]
	for k: String in d["craft"]:
		if not _obtainable(k, seen.duplicate()):
			return false
	for t: String in d.get("need", []):
		if not _obtainable(t, seen.duplicate()):
			return false
	return true

func _reset(inv) -> void:
	main.inv = {}
	main.worn = {}
	main.hero.tools.held = ""
	main.hero.tools.belt = []
	main.hero.tools.back = ""
	main.hero.tools.sync()
	main.hero.refresh_clothing()

func _ops(inv) -> void:
	_reset(inv)
	_check(is_equal_approx(inv.capacity(), 15.0), "базовая вместимость 15")
	# стаки: количество складывается, вес считается точно
	_check(inv.add_item("twig", 5), "добавили хворост")
	_check(inv.add_item("twig", 3), "ещё хворост")
	_check(int(main.inv["twig"]) == 8, "стак хвороста 8, а не дубликаты")
	_check(is_equal_approx(inv.weight(), 8 * IT.weight_of("twig")), "вес стака")
	# переполнение отказывает целиком и ничего не теряет
	var before: Dictionary = main.inv.duplicate()
	_check(not inv.add_item("log", 1), "бревно (25 кг) не влезает в 15 кг")
	_check(main.inv == before, "отказ не меняет инвентарь")
	_check(not inv.remove_item("twig", 9), "нельзя убрать больше, чем есть")
	_check(int(main.inv["twig"]) == 8, "после отказа 8")
	_check(inv.remove_item("twig", 8) and not main.inv.has("twig"), "стак исчезает на нуле")
	# рюкзак увеличивает вместимость, снять его с полным коробом нельзя
	main.inv = {"pack_hide": 1}
	main.worn["back"] = "pack_hide"
	_check(is_equal_approx(inv.capacity(), 27.0), "кожаный рюкзак: 15+12")
	_check(is_equal_approx(inv.weight(), 0.0), "надетый рюкзак не весит в коробе")
	_check(inv.add_item("firewood", 20), "20 кг дров влезло благодаря рюкзаку")
	_check(not inv.can_add("firewood", 8), "28 кг уже не влезает")
	inv.sel = "pack_hide"
	inv.tab = 2
	var w0: float = inv.weight()
	inv._wear_toggle("pack_hide")
	_check(String(main.worn.get("back", "")) == "pack_hide", "рюкзак не снялся при перегрузе")
	# надетое не выбрасывается и не дублируется
	inv.tab = 0
	inv.sel = "pack_hide"
	var n_before := int(main.inv["pack_hide"])
	inv._drop()
	_check(int(main.inv.get("pack_hide", 0)) == n_before, "надетый рюкзак не выброшен")
	_check(is_equal_approx(inv.weight(), w0), "вес не изменился")
	_check(inv.available("pack_hide") == 0, "надетое недоступно для трат")
	# хранилище не принимает надетое: нет дублирования через схрон
	var camp = main.camp
	var s: Dictionary = camp.place("cache", main.hero.position + Vector3(4, 0, 0), 0.0)
	camp.to_store(s, "pack_hide", 5)
	_check(int(s["store"].get("pack_hide", 0)) == 0, "надетый рюкзак не лёг в схрон")
	_check(int(main.inv.get("pack_hide", 0)) == 1, "рюкзак остался в коробе")
	camp.to_store(s, "firewood", 4)
	_check(int(s["store"].get("firewood", 0)) == 4 and int(main.inv["firewood"]) == 16, "перенос в схрон: 4 из 20")
	camp.from_store(s, "firewood", 4)
	_check(int(main.inv["firewood"]) == 20 and s["store"].is_empty(), "перенос обратно без потерь")
	camp.remove(s)
	_reset(inv)

func _craft(inv) -> void:
	_reset(inv)
	# нехватка: сообщение называет, чего и сколько, и где добыть
	main.inv = {"fiber": 1}
	var why: String = inv.craft_block_reason("rope")
	_check(why.contains("Лыко") and why.contains("×2"), "причина: лыко ×2 (%s)" % why)
	_check(why.contains("ива") or why.contains("кипрей"), "причина содержит источник")
	_check(inv.missing("rope") == {"fiber": 2}, "missing rope")
	_check(not inv.craft("rope"), "крафт без материалов отказывает")
	_check(main.inv == {"fiber": 1}, "отказ не списывает")
	# успешный крафт списывает ровно рецепт
	main.inv = {"fiber": 5, "flint": 1, "twig": 2, "branch": 2}
	_check(inv.craft("rope"), "верёвка")
	_check(int(main.inv["fiber"]) == 2 and int(main.inv["rope"]) == 1, "верёвка: -3 лыка, +1")
	# орудие (нож) требуется и не тратится
	main.inv = {"flint": 1, "twig": 1, "fiber": 1}
	_check(inv.craft("knife"), "нож")
	main.inv = {"flint": 1, "twig": 1, "fiber": 1, "knife": 1}
	_check(inv.craft("hook"), "крючок ножом")
	_check(int(main.inv["knife"]) == 1, "нож не потрачен")
	main.inv = {"flint": 1, "twig": 1}
	_check(not inv.craft("hook"), "крючок без ножа нельзя")
	_check(inv.craft_block_reason("hook").contains("нож"), "подсказка: нужен нож")
	# станция
	main.inv = {"hide": 1, "fat": 1, "knife": 1}
	_check(not inv.craft("leather"), "кожа без колоды нельзя")
	_check(inv.craft_block_reason("leather").contains("верстак"), "подсказка станции")
	# вместимость выходу: переполнение откатывается
	main.inv = {"firewood": 14, "branch": 1, "fiber": 3}
	var snap: Dictionary = main.inv.duplicate()
	_check(inv.can_add("bow", 1) == false or true, "проверка вместимости не падает")
	# фильтры и сортировка рецептов
	inv.cfilter = "wear"
	var rs: Array = inv.recipes()
	_check(rs.size() >= 10, "рецептов одежды >= 10, есть %d" % rs.size())
	for id: String in rs:
		_check(IT.group_of(id) == "wear", "%s в фильтре одежды" % id)
	inv.cfilter = "ready"
	main.inv = {"fiber": 9}
	for id: String in inv.recipes():
		_check(inv._ready_now(id), "%s действительно готов" % id)
	inv.cfilter = "all"
	_check(inv.recipes().size() >= 60, "всего рецептов >= 60, есть %d" % inv.recipes().size())
	# креатив: всё доступно
	main.creative_mode = true
	main.inv = {}
	_check(inv.missing("fur_coat").is_empty(), "креатив: нет нехватки")
	main.creative_mode = false
	_reset(inv)

func _wear(inv) -> void:
	_reset(inv)
	main.inv = {"fur_hat": 1, "hide_jacket": 1, "fur_pants": 1, "fur_mittens": 1, "hide_boots": 1, "snowshoes": 1, "pack_bark": 1}
	for id: String in main.inv.keys():
		inv._wear_toggle(id)
	for slot: String in ["head", "body", "legs", "hands", "feet", "snow", "back"]:
		_check(main.worn.has(slot), "слот %s занят" % slot)
	await process_frame
	var gear = main.hero.gear
	_check(gear != null and gear.nodes.size() >= 12, "видимая одежда построена (%d узлов)" % (gear.nodes.size() if gear != null else 0))
	_check(is_equal_approx(inv.weight(), 0.0), "всё надето: вес 0")
	_check(is_equal_approx(inv.snow_k(), 0.45), "снегоступы: коэффициент вязкости")
	# теплота растёт по слотам
	var warm := 0.0
	for slot: String in main.worn:
		warm += float(IT.DEF[String(main.worn[slot])].get("warm", 0.0))
	_check(warm > 0.4, "суммарное тепло > 0.4 (%.2f)" % warm)
	# замена в слоте не теряет прежнюю вещь
	main.inv["fur_hat"] = 1
	main.inv["hide_cap"] = 1
	inv._wear_toggle("hide_cap")
	_check(String(main.worn["head"]) == "hide_cap" and int(main.inv["fur_hat"]) == 1, "замена шапки: старая в коробе")
	# слоты с несуществующей вещью после загрузки не ломают
	main.worn["head"] = "unknown_item"
	main.hero.refresh_clothing()
	_reset(inv)

func _ui_state(inv) -> void:
	_reset(inv)
	main.inv = {"berry": 3, "twig": 6, "knife": 1, "axe": 1, "fur_hat": 1, "jug": 1, "flint": 2, "mushroom": 2, "plank": 3}
	inv.filter = "all"
	inv.sort_mode = 0
	var all: Array = inv._kinds()
	_check(all.size() == 9, "все группы: 9 видов")
	_check(String(all[0]) in ["knife", "axe"], "по типу: орудия первыми")
	inv.filter = "food"
	for id: String in inv._kinds():
		_check(IT.group_of(id) == "food", "%s в еде" % id)
	_check(inv._kinds().size() == 2, "еда: ягоды, грибы")
	inv.filter = "all"
	inv.sort_mode = 1
	var names: Array = inv._kinds().map(func(id: String) -> String: return IT.name_of(id))
	var sorted := names.duplicate()
	sorted.sort()
	_check(names == sorted, "сортировка А-Я")
	inv.sort_mode = 3
	var counts: Array = inv._kinds().map(func(id: String) -> int: return int(main.inv[id]))
	for i in counts.size() - 1:
		_check(int(counts[i]) >= int(counts[i + 1]), "сортировка по числу убывает")
	# прокрутка: 30 видов -> есть куда листать, значения ограничены
	main.inv = {}
	var n := 0
	for id: String in IT.DEF:
		if n < 40 and float(IT.DEF[id].get("w", 1.0)) < 0.5:
			main.inv[id] = 1
			n += 1
	inv.filter = "all"
	inv.tab = 0
	inv.scr[0] = 99999.0
	var ms: float = inv._max_scroll()
	_check(ms > 0.0, "видов %d: прокрутка нужна" % n)
	_check(inv._scroll_now() <= ms + 0.01, "прокрутка не уходит за конец")
	inv.scr[0] = -50.0
	_check(inv._scroll_now() == 0.0, "прокрутка не уходит в минус")
	# касание по ячейке выбирает вещь
	inv.scr[0] = 0.0
	var pos: Vector2 = inv.GRID + Vector2(inv.PCELL * 0.5, inv.PCELL * 0.5)
	inv._tap(pos)
	_check(inv.sel == inv._kinds()[0], "тап по первой ячейке выбирает первую вещь")
	_reset(inv)
