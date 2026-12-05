extends SceneTree
## Порча еды, вяление и копчение (preserve.gd, вешало, коптильня), жир и кости с туши, пеммикан.
##   godot --headless --script res://tests/preserve_test.gd

const IT = preload("res://scripts/items.gd")
const HUNT = preload("res://scripts/hunt.gd")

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
	var pr = main.preserve
	main.creative_mode = false
	main.inv = {}
	_check(pr != null, "preserve создан")
	# данные: все портящиеся и новые вещи описаны
	for id: String in pr.PERISH:
		_check(IT.DEF.has(id), "портящаяся вещь есть в items: " + id)
	for id in ["bone", "spoiled", "pemmican", "ice_pick"]:
		_check(IT.DEF.has(id), "предмет " + id)
	_check(not pr.PERISH.has("meat_dried") and not pr.PERISH.has("smoked_meat") and not pr.PERISH.has("fish_dried") and not pr.PERISH.has("pemmican"), "вяленое, копчёное, пеммикан не портятся")
	_check(pr.temp_rate(-15.0) < pr.temp_rate(0.0) and pr.temp_rate(0.0) < pr.temp_rate(20.0), "жара портит быстрее мороза")
	_check(pr.temp_rate(-30.0) >= 0.1 and pr.temp_rate(40.0) <= 1.9, "скорость в разумных пределах")
	# --- порча в коробе ---
	main.weather.temp = 10.0
	main.inv = {"meat_raw": 2, "fish_raw": 1, "meat_dried": 1}
	pr.sync()
	_check(pr.freshness("meat_raw") == 0.0 and pr.freshness("meat_dried") < 0.0, "свежее и «не портится»")
	pr.tick(10.0)
	_check(int(main.inv["meat_raw"]) == 2 and pr.freshness("meat_raw") > 0.3, "10 ч в тепле: мясо лежит давно")
	_check(pr.fresh_text("meat_raw") != "", "текст свежести есть")
	pr.tick(15.0)   # ~28 ч с поправкой на температуру
	_check(int(main.inv.get("fish_raw", 0)) == 0 and int(main.inv.get("spoiled", 0)) >= 1, "рыба испортилась первой (18 ч): " + str(main.inv))
	pr.tick(30.0)
	_check(int(main.inv.get("meat_raw", 0)) == 0 and int(main.inv.get("spoiled", 0)) == 3, "всё сырое стало тухлятиной: " + str(main.inv))
	_check(int(main.inv.get("meat_dried", 0)) == 1, "вяленое не тронуто")
	# мороз: в три раза дольше
	main.inv = {"meat_raw": 1}
	pr.ages.clear()
	main.weather.temp = -15.0
	pr.tick(60.0)
	_check(int(main.inv.get("meat_raw", 0)) == 1 and pr.freshness("meat_raw") < 0.5, "на морозе 60 ч — ещё лежит")
	# новая штука свежая, самая старая списывается при убыли
	main.weather.temp = 10.0
	main.inv = {"meat_raw": 1}
	pr.ages.clear()
	pr.sync()
	pr.tick(12.0)
	var old_f: float = pr.freshness("meat_raw")
	main.inv["meat_raw"] = 2
	pr.sync()
	_check(absf(pr.freshness("meat_raw") - old_f) < 0.001, "самая старая штука определяет свежесть")
	main.inv["meat_raw"] = 1   # съели самую старую
	pr.sync()
	_check(pr.freshness("meat_raw") < 0.01, "съели старую — осталась свежая")
	# несвежее: хуже кормит и травит
	var e: Array = [0.28, 0.0, 0.02]
	var bad: Array = pr.eat_adjust(e, 0.9)
	var good: Array = pr.eat_adjust(e, 0.2)
	_check(float(bad[0]) < float(e[0]) and float(bad[2]) < 0.0 and good == e, "несвежее травит, свежее без изменений")
	# --- хранилища ---
	var base: Vector3 = main.hero.position
	var cel: Dictionary = camp.place("cellar", base + Vector3(30, 0, 30), 0.0)
	var cac: Dictionary = camp.place("cache", base + Vector3(36, 0, 30), 0.0)
	cel.erase("bprog")
	cac.erase("bprog")
	main.weather.temp = 10.0
	main.inv = {"meat_raw": 2}
	pr.ages.clear()
	pr.sync()
	pr.tick(10.0)
	var age_in: float = pr.freshness("meat_raw")
	camp.to_store(cel, "meat_raw", 1)
	camp.to_store(cac, "meat_raw", 1)
	_check(main.inv.is_empty() and not (cel.get("ages", {}) as Dictionary).is_empty(), "возраст ушёл в хранилище")
	pr.step_store(cel, 30.0, pr.store_k("cellar"))
	pr.step_store(cac, 30.0, pr.store_k("cache"))
	_check(int(cel["store"].get("meat_raw", 0)) == 1, "погреб держит мясо 30 ч")
	_check(int(cac["store"].get("meat_raw", 0)) == 0 and int(cac["store"].get("spoiled", 0)) == 1, "схрон дольше не удержал: " + str(cac["store"]))
	camp.from_store(cel, "meat_raw", 1)
	_check(int(main.inv.get("meat_raw", 0)) == 1 and pr.freshness("meat_raw") > age_in, "возраст вернулся в короб, не обнулился")
	# сохранение/загрузка возрастов
	pr.sync()
	var f0: float = pr.freshness("meat_raw")
	var snap: Dictionary = JSON.parse_string(JSON.stringify(pr.to_save()))
	pr.ages.clear()
	pr.from_save(snap)
	_check(absf(pr.freshness("meat_raw") - f0) < 0.001, "возраст в коробе пережил сохранение")
	cel["store"] = {"meat_raw": 2}
	cel["ages"] = {"meat_raw": [7.5, 3.0]}
	var csnap: Dictionary = JSON.parse_string(JSON.stringify(camp.to_save()))
	camp.from_save(csnap)
	var cel2: Dictionary = {}
	for s: Dictionary in camp.list:
		if s["type"] == "cellar":
			cel2 = s
	_check(not cel2.is_empty() and (cel2["ages"]["meat_raw"] as Array).size() == 2 and float(cel2["ages"]["meat_raw"][0]) == 7.5, "возрасты хранилища сохранены")
	for s: Dictionary in camp.list.duplicate():
		camp.dismantle(s)
	# --- вешало: до 4 штук ---
	main.inv = {"meat_raw": 6}
	var rack: Dictionary = camp.place("drying_rack", base + Vector3(30, 0, 40), 0.0)
	rack.erase("bprog")
	for i in 6:
		camp.cabin_ctl.rack_put(rack, "meat_dried", "meat_raw")
	_check(int(rack["rack"]["n"]) == 4 and int(main.inv["meat_raw"]) == 2, "на вешале 4 куска, лишние не взяты")
	camp.cabin_ctl.rack_step(rack, 3.0)
	_check(not bool(rack["rack"]["done"]), "за 3 ч ещё не высохло")
	camp.cabin_ctl.rack_put(rack, "meat_dried", "fish_raw")
	_check(String(rack["rack"]["in"]) == "meat_raw", "другой вид на занятое вешало не кладётся")
	camp.cabin_ctl.rack_step(rack, 1.5)
	_check(bool(rack["rack"]["done"]), "через 4 ч готово")
	var csn: Dictionary = JSON.parse_string(JSON.stringify(camp.to_save()))
	camp.from_save(csn)
	rack = {}
	for s: Dictionary in camp.list:
		if s["type"] == "drying_rack":
			rack = s
	_check(not rack.is_empty() and int(rack["rack"]["n"]) == 4 and bool(rack["rack"]["done"]), "вешало после загрузки: 4 готовых")
	main.inv = {"plank": 4, "firewood": 2, "pebble": 1}   # свободно 0,5 кг: влезет только пара кусков
	camp.cabin_ctl.rack_take(rack)
	_check(int(main.inv.get("meat_dried", 0)) == 2 and int(rack["rack"].get("n", 0)) == 2, "часть снята, остальное на вешале")
	main.inv = {}
	camp.cabin_ctl.rack_take(rack)
	_check(int(main.inv.get("meat_dried", 0)) == 2 and (rack["rack"] as Dictionary).is_empty(), "остаток снят, вешало пусто")
	# --- коптильня: 3 куска ---
	var sm: Dictionary = camp.place("smokehouse", base + Vector3(40, 0, 40), 0.0)
	sm.erase("bprog")
	main.inv = {"meat_raw": 5}
	for i in 3:
		camp.start_cook(sm, "smoked_meat", "meat_raw")
	_check(int(sm["cook"]["n"]) == 3 and int(main.inv["meat_raw"]) == 2, "в коптильне 3 куска")
	main.inv = {}
	camp.take_cooked(sm)
	_check(int(main.inv.get("meat_raw", 0)) == 3 and sm["cook"].is_empty(), "недокопчённое вернулось целиком")
	for s: Dictionary in camp.list.duplicate():
		camp.dismantle(s)
	# --- жир и кости с туши ---
	var ex: Dictionary = HUNT.carcass_extras("moose", 10)
	_check(int(ex.get("fat", 0)) >= 1 and int(ex.get("bone", 0)) >= 1, "лось даёт жир и кость")
	_check(HUNT.carcass_extras("hare", 2).is_empty() and HUNT.carcass_extras("capercaillie", 3).is_empty(), "мелочь без жира и костей")
	_check(not HUNT.carcass_extras("wolf", 3).has("fat") and HUNT.carcass_extras("wolf", 3).has("bone"), "волк: кость без жира")
	# --- рецепты материалов ---
	var inv = main.inventory
	for id in ["pemmican", "ice_pick"]:
		_check(not inv.recipe(id).is_empty(), "рецепт " + id)
	main.inv = {"meat_dried": 2, "fat": 1, "berry": 1}
	_check(inv.missing("pemmican").is_empty(), "пеммикан: всё есть")
	main.inv = {"branch": 1, "bone": 2, "fiber": 1}
	_check(inv.missing("ice_pick").is_empty(), "пешня: всё есть")
	# --- сырое: надпись о порче в справочнике и описании ---
	_check(String(IT.DEF["meat_raw"]["desc"]).contains("тухнет"), "описание сырого мяса про порчу")
	print("preserve_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
