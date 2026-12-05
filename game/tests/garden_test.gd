extends SceneTree
## Огород (garden.gd): постройка «Грядка», посев, рост по дням, полив и дождь, заморозок, засуха, зайцы и изгородь, урожай и возврат семян,
## перезревание, сон и долгая пауза, порча овощей в рюкзаке и погребе, сохранение/загрузка, творческий режим, достижимость семян.
##   godot --headless --script res://tests/garden_test.gd

const IT = preload("res://scripts/items.gd")
const GA = preload("res://scripts/garden.gd")
const ST = preload("res://scripts/structures.gd")

var fails := 0
var main: Node3D
var camp
var ga
var bed: Dictionary

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## Прожить h игровых часов без смены погоды (она задана вручную): время и tick() по полчаса.
func _adv(h: float) -> void:
	var left := h
	while left > 0.0:
		var dh := minf(0.5, left)
		main.t_hours += dh
		if main.t_hours >= 24.0:
			main.t_hours -= 24.0
			main.day_count += 1
		left -= dh
		ga.tick(0.0)

func _summer(temp: float = 18.0) -> void:
	main.day_count = 40
	main.t_hours = 12.0
	var w = main.weather
	w.temp = temp
	w.snow = 0.0
	w.precip = 0.0
	w.frost = 0.0
	ga._last = ga.now_hours()
	ga._night = floori((ga.now_hours() - ga.NIGHT_HOUR) / 24.0)

func _new_bed() -> Dictionary:
	for s: Dictionary in camp.list.duplicate():
		camp.remove(s)
	var p: Vector3 = main.hero.position + Vector3(8.0, 0.0, 8.0)
	var s2: Dictionary = camp.place("garden_bed", p, 0.2)
	s2.erase("bprog")
	camp._refresh(s2)
	return s2

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w0 := 0
	while not main.boot_done and w0 < 4000:
		await process_frame
		w0 += 1
	for i in 20:
		await process_frame
	camp = main.camp
	ga = main.garden
	main.creative_mode = false
	main.inv = {}
	_check(ga != null, "garden создан")
	# --- данные ---
	_check(ST.DEFS.has("garden_bed") and "garden_bed" in ST.ORDER, "постройка «Грядка» в DEFS и ORDER")
	_check(GA.ORDER.size() >= 5 and GA.ORDER.size() <= 7, "5–6 культур")
	for c: String in GA.ORDER:
		var d: Dictionary = GA.CROPS[c]
		_check(IT.DEF.has(String(d["seed"])) and IT.DEF.has(String(d["item"])), "вещи культуры " + c)
		_check(float(d["kill"]) < float(d["sow"]) and float(d["days"]) >= 4.0 and float(d["days"]) <= 14.0, "параметры " + c)
		_check(int(d["seeds"]) >= 2, "семян с урожая хватает на цикл: " + c)
		_check(main.preserve.is_perishable(String(d["item"])), "овощ портится: " + c)
	# --- грядка: постановка, круги, сохранение пустой ---
	bed = _new_bed()
	_check(bed.get("node") != null and bed["node"].get_node_or_null("plants") != null, "узел грядки с растениями")
	_check(not camp.world_circles("garden_bed", bed["pos"], 0.2).is_empty(), "у грядки есть след на земле")
	# --- посев ---
	_summer()
	main.inv = {}
	_check(not ga.sow(bed, "radish"), "без семян не посеять")
	main.inv = {"seed_radish": 2}
	var w = main.weather
	w.temp = 0.0
	_check(ga.sow_block(bed, "radish") != "", "при 0 °C посев закрыт")
	w.temp = 18.0
	main.day_count = 15
	_check(ga.sow_block(bed, "radish") != "", "зимой посев закрыт")
	_summer()
	w.snow = 0.5
	_check(ga.sow_block(bed, "radish") != "", "под снегом посев закрыт")
	_summer()
	_check(ga.sow(bed, "radish") and int(main.inv.get("seed_radish", 0)) == 1, "посеяли, списано одно семя")
	_check(not ga.sow(bed, "turnip") and String(ga.st(bed)["crop"]) == "radish", "на занятую не сеют")
	_check(ga.stage_of(ga.st(bed)) == 0 and bed["node"].get_node("plants").mesh == null, "сразу после посева видна голая земля")
	# --- рост по дням, при поливе ---
	ga.st(bed)["water"] = 1.0
	_adv(24.0 * 1.0)
	var b: Dictionary = ga.st(bed)
	_check(float(b["prog"]) > 0.12 and float(b["prog"]) < 0.3, "за сутки редька выросла на ~20%%: %.3f" % float(b["prog"]))
	_check(ga.stage_of(b) == 1 and bed["node"].get_node("plants").mesh != null, "росток виден")
	for d in 3:
		b["water"] = 1.0
		_adv(24.0)
	_check(ga.stage_of(b) == 2 and bed["node"].get_node("plants").mesh != null, "через 4 дня — зелень: prog=%.2f" % float(b["prog"]))
	b["water"] = 1.0
	_adv(24.0 * 1.3)
	_check(ga.is_ripe(bed), "через ~5,3 дня — спелая редька")
	# --- кнопки ---
	main.hero.position = (bed["pos"] as Vector3) + Vector3(0.0, 0.0, 1.4)
	var labels: Array = []
	for a: Array in camp.actions():
		labels.append(String(a[0]))
	_check("Собрать урожай" in labels and labels.size() <= 5, "у спелой грядки есть «Собрать урожай»: " + str(labels))
	# --- урожай и семена ---
	var seeds0 := int(main.inv.get("seed_radish", 0))
	_check(ga.harvest(bed), "урожай собран")
	_check(int(main.inv.get("radish", 0)) >= 3, "редька в рюкзаке: " + str(main.inv))
	_check(int(main.inv.get("seed_radish", 0)) >= seeds0 + 2, "семена вернулись (цикл замкнут): " + str(main.inv))
	_check(String(ga.st(bed)["crop"]) == "" and ga.stage_of(ga.st(bed)) == 0, "грядка снова пуста")
	# цикл: из собранных семян можно посеять снова
	_check(ga.sow(bed, "radish"), "второй посев из собранных семян")
	# --- засуха ---
	b = ga.st(bed)
	b["water"] = 0.0
	_adv(24.0 * 2.0)
	_check(String(b["dead"]) == "" and float(b["prog"]) > 0.0 and float(b["prog"]) < 0.15, "без воды растёт медленно: %.3f" % float(b["prog"]))
	_adv(24.0 * 1.5)
	_check(String(b["dead"]) == "drought" and ga.stage_of(b) == 4, "три сухих дня — посев засох")
	labels.clear()
	for a2: Array in camp.actions():
		labels.append(String(a2[0]))
	_check("Убрать погибшее" in labels, "у погибшего посева кнопка «Убрать погибшее»: " + str(labels))
	_check(String(ga.sow_block(bed, "radish")) != "", "на погибшее не сеют")
	ga.clear_bed(bed)
	_check(String(ga.st(bed)["crop"]) == "", "грядка расчищена")
	# --- полив: из рюкзака, у воды, дождь ---
	main.inv = {"seed_turnip": 1, "water": 1}
	_summer()
	_check(ga.sow(bed, "turnip"), "репа посеяна")
	b = ga.st(bed)
	b["water"] = 0.0
	_check(ga.water_bed(bed) and int(main.inv.get("water", 0)) == 0 and absf(float(b["water"]) - ga.SIP) < 0.01, "полив расходует глоток воды")
	var wb := float(b["water"])
	_check(not ga.water_bed(bed) or float(b["water"]) > wb, "без воды (и вдали от реки) второй полив не идёт или идёт у воды")
	b["water"] = 0.0
	w.precip = 0.7
	_adv(2.0)
	_check(float(b["water"]) > 0.3, "дождь поливает грядку: %.2f" % float(b["water"]))
	w.precip = 0.0
	# --- заморозок ---
	b["water"] = 1.0
	w.temp = -3.0
	_adv(1.0)
	_check(String(b["dead"]) == "", "репа держит −3 °C")
	w.temp = -12.0
	_adv(0.5)
	_check(String(b["dead"]) == "frost", "ниже −8 °C репа вымерзла")
	ga.clear_bed(bed)
	# нежный лук и горох гибнут раньше
	_summer()
	main.inv = {"seed_onion": 1}
	_check(ga.sow(bed, "onion"), "лук посеян")
	ga.st(bed)["water"] = 1.0
	w.temp = -5.0
	_adv(0.5)
	_check(String(ga.st(bed)["dead"]) == "frost", "лук гибнет ниже −4 °C")
	ga.clear_bed(bed)
	# --- холод тормозит рост ---
	_summer(1.5)
	main.inv = {"seed_turnip": 1}
	ga.sow(bed, "turnip")
	b = ga.st(bed)
	b["water"] = 1.0
	_adv(24.0)
	_check(float(b["prog"]) < 0.03, "при +1,5 °C репа почти не растёт: %.3f" % float(b["prog"]))
	ga.clear_bed(bed)
	# --- зайцы, изгородь ---
	_summer()
	var hits_open := 0
	var hits_fenced := 0
	for round in 2:
		if round == 1:
			var fp: Vector3 = bed["pos"]
			camp.place("fence", fp + Vector3(-1.5, 0, 1.5), 0.0).erase("bprog")
			camp.place("fence", fp + Vector3(1.5, 0, 1.5), 0.0).erase("bprog")
			_check(ga.fence_cover(bed) >= 0.99, "два звена изгороди закрывают грядку")
		for k in 150:
			main.inv = {"seed_pea": 1}
			ga._reset(ga.st(bed))
			ga.sow(bed, "pea")
			ga._pests([bed])
			if int(ga.st(bed)["n"]) < ga.PLANTS:
				if round == 0:
					hits_open += 1
				else:
					hits_fenced += 1
	_check(hits_open > 15 and hits_open < 60, "без ограды ростки грызут примерно раз в пять ночей: %d из 150" % hits_open)
	_check(hits_fenced < hits_open * 0.6, "с изгородью грызут втрое реже: %d против %d" % [hits_fenced, hits_open])
	ga._reset(ga.st(bed))
	# спелое не грызут
	main.inv = {"seed_pea": 1}
	ga.sow(bed, "pea")
	ga.st(bed)["prog"] = 0.9
	for k in 100:
		ga._pests([bed])
	_check(int(ga.st(bed)["n"]) == ga.PLANTS, "зрелое зайцы не трогают")
	ga._reset(ga.st(bed))
	# --- перезревание ---
	_summer()
	main.inv = {"seed_radish": 1}
	ga.sow(bed, "radish")
	b = ga.st(bed)
	b["prog"] = 1.0
	b["water"] = 1.0
	_adv(24.0 * 2.0)
	_check(String(b["dead"]) == "" and ga.is_ripe(bed), "спелая редька ещё стоит")
	_adv(24.0 * 3.0)
	_check(String(b["dead"]) == "rot", "перезрела и сгнила на грядке")
	ga._reset(b)
	# --- сон и долгая пауза ---
	_summer()
	main.inv = {"seed_carrot": 1}
	ga.sow(bed, "carrot")
	b = ga.st(bed)
	b["water"] = 1.0
	var p0 := float(b["prog"])
	ga.skip(8.0)
	_check(float(b["prog"]) > p0 + 0.01, "за ночь сна грядка выросла: %.3f" % float(b["prog"]))
	var last0: float = ga._last
	main.t_hours = fposmod(main.t_hours + 3.0, 24.0)
	ga._last = last0   # будто 3 часа прошло мимо tick (перемотка)
	var p1 := float(b["prog"])
	ga.tick(0.0)
	_check(float(b["prog"]) > p1, "перемотка времени досчитывается")
	# очень долгая пауза не вешает и не уходит в минус
	main.day_count += 40
	ga.tick(0.0)
	_check(ga._last > 0.0 and float(b["prog"]) <= 1.0 and float(b["water"]) >= 0.0, "долгая пауза: расчёт ограничен")
	ga._reset(b)
	# --- порча овощей: рюкзак и погреб ---
	w.temp = 10.0
	main.inv = {"turnip": 2, "onion": 1}
	main.preserve.ages.clear()
	main.preserve.sync()
	main.preserve.tick(100.0)
	_check(main.preserve.fresh_text("turnip") == "лежит давно" or main.preserve.fresh_text("turnip") == "свежее", "репа за 100 ч в рюкзаке: " + main.preserve.fresh_text("turnip"))
	main.preserve.tick(200.0)
	_check(int(main.inv.get("turnip", 0)) == 0 and int(main.inv.get("spoiled", 0)) >= 2, "репа в рюкзаке пропала за ~12 суток: " + str(main.inv))
	var cel: Dictionary = camp.place("cellar", main.hero.position + Vector3(-12, 0, 12), 0.0)
	cel.erase("bprog")
	main.inv = {"turnip": 3}
	main.preserve.ages.clear()
	main.preserve.sync()
	camp.to_store(cel, "turnip", 3)
	main.preserve.step_store(cel, 300.0, main.preserve.store_k("cellar"))
	_check(int(cel["store"].get("turnip", 0)) == 3, "в погребе репа держит 300 ч: " + str(cel["store"]))
	_check(main.preserve.store_text(cel, "turnip") != "", "в погребе видна свежесть")
	main.preserve.step_store(cel, 600.0, main.preserve.store_k("cellar"))
	_check(int(cel["store"].get("turnip", 0)) == 0, "через ещё 600 ч и в погребе пропала")
	camp.remove(cel)
	# --- сохранение / загрузка ---
	_summer()
	main.inv = {"seed_cabbage": 1}
	ga.sow(bed, "cabbage")
	b = ga.st(bed)
	b["prog"] = 0.55
	b["water"] = 0.7
	b["n"] = 4
	var snap_c: Dictionary = JSON.parse_string(JSON.stringify(camp.to_save()))
	var snap_g: Dictionary = JSON.parse_string(JSON.stringify(ga.to_save()))
	camp.from_save(snap_c)
	var beds_now: Array = ga.beds()
	_check(beds_now.size() == 1 and String(ga.st(beds_now[0])["crop"]) == "", "грядка без раздела «garden» — старое сохранение: пустая")
	ga.from_save(snap_g)
	var bed2: Dictionary = ga.beds()[0]
	var b2: Dictionary = ga.st(bed2)
	_check(String(b2["crop"]) == "cabbage" and absf(float(b2["prog"]) - 0.55) < 0.001 and absf(float(b2["water"]) - 0.7) < 0.001 and int(b2["n"]) == 4, "посев пережил сохранение: " + str(b2))
	_check(bed2["node"].get_node("plants").mesh != null, "после загрузки растения нарисованы")
	bed = bed2
	# старое сохранение без раздела не падает
	ga.from_save({})
	# --- творческий режим ---
	main.creative_mode = true
	ga._reset(ga.st(bed))
	main.inv = {}
	_summer()
	_check(ga.sow(bed, "carrot") and main.inv.is_empty(), "творческий режим: сев без расхода семян")
	ga.st(bed)["prog"] = 0.2
	_adv(24.0)
	_check(float(ga.st(bed)["prog"]) < 0.5, "творческий режим: рост мгновенно не идёт")
	main.creative_mode = false
	ga._reset(ga.st(bed))
	# --- дикие семена ---
	var rg := RandomNumberGenerator.new()
	rg.seed = 7
	var got := {}
	for i in 600:
		var sd: String = ga.roll_wild_seed(rg)
		if sd != "":
			got[sd] = int(got.get(sd, 0)) + 1
	_check(got.size() >= 5, "в траве попадаются разные семена: " + str(got))
	var total := 0
	for k in got:
		total += int(got[k])
	_check(total > 80 and total < 250, "семена попадаются не часто и не редко: %d из 600 сборов" % total)
	main.day_count = 15
	var none := 0
	for i in 200:
		if ga.roll_wild_seed(rg) != "":
			none += 1
	_check(none == 0, "зимой в траве семян нет")
	_summer()
	# --- постановка: лопата и место ---
	main.inv = {"branch": 4, "fiber": 2}
	main.hero.held = ""
	var bm = camp.build
	bm.select("garden_bed")
	bm.gpos = main.hero.position + Vector3(0, 0, 3.0)
	var r: Array = bm._validate()
	_check(not r[0] and r[1] == "Нужна лопата", "без лопаты грядку не поставить: " + str(r))
	main.inv["shovel"] = 1
	_check(camp.has_shovel(), "лопата в рюкзаке видна постройке")
	bm.select("")
	# --- дух: огонь ---
	var WF = load("res://scripts/wildfire.gd")
	_check(not WF.FLAMMABLE.has("garden_bed") and WF.FLAMMABLE.has("fence"), "грядка не горит, изгородь горит")
	# --- разбор ---
	main.inv = {}
	camp.dismantle(bed)
	_check(int(main.inv.get("branch", 0)) == 2 and int(main.inv.get("fiber", 0)) == 1, "разбор вернул половину: " + str(main.inv))
	print("garden_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
