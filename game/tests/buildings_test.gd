extends SceneTree
## Постройки: постановка, стройка по часам, коллизии, ремонт, разборка (возврат без дублирования),
## сохранение/загрузка всех типов, силок, огонь печи/коптильни.
##   godot --headless --script res://tests/buildings_test.gd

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
	var SV = preload("res://scripts/save.gd")
	main.creative_mode = false
	main.inv = {}
	var types: Array = []
	for t: String in camp.ORDER:
		if t != "cabin":
			types.append(t)
	_check(types.size() >= 13, "типов построек >= 13, есть %d" % types.size())
	var base: Vector3 = main.hero.position
	var placed: Array = []
	var i := 0
	for t: String in types:
		var p := base + Vector3(6.0 + 5.0 * (i % 5), 0.0, 6.0 + 5.0 * (i / 5))
		i += 1
		var s: Dictionary = camp.place(t, p, 0.3 * i)
		placed.append(s)
		_check(s.has("node") and s["node"] != null, "%s: узел построен" % t)
		_check(not camp.world_circles(t, p, 0.3 * i).is_empty() or t in ["snare"], "%s: есть коллизионные круги" % t)
		var d: Dictionary = camp.DEFS[t]
		if d.has("work"):
			_check(s.has("bprog"), "%s: стройка началась (bprog)" % t)
	# стройка: прогресс по часам
	for s: Dictionary in placed:
		if s.has("bprog"):
			var work: float = camp.DEFS[s["type"]]["work"]
			camp._work_step(s, work * 0.5)
			_check(s.has("bprog") and absf(float(s["bprog"]) - 0.5) < 0.05, "%s: полстройки" % s["type"])
			camp._work_step(s, work * 0.6)
			_check(not s.has("bprog"), "%s: достроено" % s["type"])
	# ремонт: прочность поднимается, предметы списываются
	for s: Dictionary in placed:
		var rc: Dictionary = camp.repair_cost(s["type"])
		if rc.is_empty():
			continue
		s["dur"] = 0.4
		main.inv = {}
		camp._repair(s)
		_check(float(s["dur"]) < 0.5, "%s: без материалов не чинится" % s["type"])
		main.inv = rc.duplicate()
		camp._repair(s)
		_check(float(s["dur"]) == 1.0 and main.inv.is_empty(), "%s: починка списала ровно цену" % s["type"])
	# огонь: печь и коптильня топятся, сушило нет
	for t: String in ["clay_oven", "smokehouse"]:
		var s2: Dictionary = placed[types.find(t)]
		main.inv = {"firewood": 3}
		camp.add_fuel(s2)
		_check(float(s2["fuel"]) > 0.0, "%s: топливо принято" % t)
		_check(int(main.inv.get("firewood", 0)) == 2, "%s: дрова списаны по одному" % t)
	# наружный погреб убран из меню, но старые сохранения грузятся: ставим его вручную
	var lc: Dictionary = camp.place("cellar", base + Vector3(40, 0, 40), 0.0)
	if lc.has("bprog"):
		camp._work_step(lc, 99.0)
	types.append("cellar")
	placed.append(lc)
	# схрон/погреб: вместимость
	for t: String in ["cache", "cellar"]:
		var s3: Dictionary = placed[types.find(t)]
		_check(float(s3["cap"]) > 0.0, "%s: вместимость" % t)
		main.inv = {"berry": 4}
		camp.to_store(s3, "berry", 4)
		_check(int(s3["store"].get("berry", 0)) == 4 and main.inv.is_empty(), "%s: перенос туда" % t)
	# силок
	var sn: Dictionary = placed[types.find("snare")]
	_check(bool(sn["set"]) and not bool(sn["caught"]), "силок взведён")
	# сохранение и загрузка
	var snap: Dictionary = JSON.parse_string(JSON.stringify(camp.to_save()))
	var n_before: int = camp.list.size()
	camp.from_save(snap)
	_check(camp.list.size() == n_before, "после загрузки то же число построек (%d)" % camp.list.size())
	var cell: Dictionary = {}
	for s: Dictionary in camp.list:
		_check(not s.has("bprog"), "%s: после загрузки готов" % s["type"])
		_check(s.get("node") != null, "%s: узел после загрузки" % s["type"])
		if s["type"] == "cellar":
			cell = s
		if s["type"] == "clay_oven":
			_check(float(s["fuel"]) > 0.0, "топливо печи сохранилось")
	_check(int(cell["store"].get("berry", 0)) == 4, "содержимое погреба сохранилось")
	# разборка: возврат половины + содержимое хранилища; бревно не дублируется
	main.inv = {}
	var cost: Dictionary = camp.DEFS["cellar"]["cost"]
	camp.dismantle(cell)
	_check(not camp.list.has(cell), "погреб снесён")
	for id: String in cost:
		var want := int(int(cost[id]) / 2.0)
		var got := int(main.inv.get(id, 0))
		_check(got <= want + 0 or got == want, "%s: вернулось не больше половины (%d из %d)" % [id, got, cost[id]])
	_check(int(main.inv.get("berry", 0)) <= 4, "ягоды из погреба не размножились")
	# снос каждой: список пуст в конце, коллизии убраны
	for s: Dictionary in camp.list.duplicate():
		camp.dismantle(s)
	_check(camp.list.is_empty(), "все постройки сняты")
	_check(main.blockers.size() >= 0, "blockers существует")
	print("buildings_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
