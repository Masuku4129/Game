extends SceneTree
## Ловушки (traps.gd): состояние, шансы (приманка, запах, костёр), улов и добыча, кража, сохранение, коллизии.
##   godot --headless --script res://tests/trapping_test.gd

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
	var tr = camp.traps
	main.creative_mode = false
	main.inv = {}
	var base: Vector3 = main.hero.position
	_check(tr != null, "traps создан")
	_check("deadfall" in camp.ORDER and camp.DEFS.has("deadfall"), "кулёма в постройках")
	var sn: Dictionary = camp.place("snare", base + Vector3(30, 0, 30), 0.2)
	var df: Dictionary = camp.place("deadfall", base + Vector3(36, 0, 30), 0.4)
	for s: Dictionary in [sn, df]:
		_check(bool(s["set"]) and not bool(s["caught"]) and String(s["bait"]) == "", "%s: новое состояние" % s["type"])
		_check(s["node"] != null and (s["node"] as Node3D).get_node_or_null("caught") != null, "%s: узел с «caught»" % s["type"])
		_check(not (s["node"].get_node("caught") as Node3D).visible, "%s: добыча скрыта" % s["type"])
	# коллизии: только тонкие колышки, не стена
	for s: Dictionary in [sn, df]:
		var r := 0.0
		for c in camp.world_circles(String(s["type"]), s["pos"], float(s["yaw"])):
			r = maxf(r, float(c[2]) if c is Array and c.size() > 2 else 0.0)
		_check(r <= 0.35, "%s: блокирует не шире колышка (r=%.2f)" % [s["type"], r])
	# --- шансы ---
	main.weather.precip = 0.0
	main.weather.wind = 0.0
	sn["since"] = 10.0
	var p_none: float = tr.hourly(sn)
	sn["bait"] = "berry"
	var p_berry: float = tr.hourly(sn)
	_check(p_berry > p_none, "приманка поднимает шанс силка (%.4f > %.4f)" % [p_berry, p_none])
	_check(p_berry <= 0.3 and p_none >= 0.0, "шанс в пределах 0..0.3")
	var wsn: Dictionary = tr.weights(sn)
	_check(float(wsn.get("fox", 0.0)) == 0.0, "силок не ловит лису")
	df["since"] = 10.0
	var d_none: float = tr.hourly(df)
	df["bait"] = "meat_raw"
	var wdf: Dictionary = tr.weights(df)
	_check(tr.hourly(df) > d_none * 3.0, "кулёма без приманки почти не ловит")
	_check(float(wdf.get("squirrel", 0.0)) == 0.0, "кулёма не ловит белку")
	df["bait"] = "spoiled"
	var wsp: Dictionary = tr.weights(df)
	_check(float(wsp.get("hare", 0.0)) == 0.0 and float(wsp.get("fox", 0.0)) > 0.0, "тухлятина зовёт только лису")
	sn["since"] = 0.0
	var p_fresh: float = tr.hourly(sn)
	sn["masked"] = true
	var p_mask: float = tr.hourly(sn)
	_check(p_fresh < p_berry and p_mask > p_fresh, "запах человека режет шанс, лапник помогает")
	sn["masked"] = false
	sn["since"] = 10.0
	# костёр рядом
	var fire: Dictionary = camp.place("campfire", sn["pos"] + Vector3(3, 0, 0), 0.0)
	fire["lit"] = true
	_check(tr.hourly(sn) < p_berry * 0.5 or p_berry == 0.0, "костёр рядом отпугивает")
	camp.remove(fire)
	# выбитость участка
	var before: float = tr.hourly(sn)
	for i in 4:
		camp.trap_log.append([sn["pos"].x, sn["pos"].z, float(main.t_hours) + float(main.day_count) * 24.0, "hare"])
	_check(tr.hourly(sn) <= before, "недавние уловы снижают шанс")
	camp.trap_log.clear()
	# --- улов, добыча, возраст ---
	tr.force_p = 1.0
	main.hero.position = base   # далеко: 12-метровое правило не мешает
	sn["bait"] = "berry"
	sn["bait_t"] = 10.0
	var log_n := (camp.trap_log as Array).size()
	var animals_n: int = main.animals.list.size() if main.animals != null else 0
	tr.step(sn, 1.0)
	_check(bool(sn["caught"]) and not bool(sn["set"]) and String(sn["bait"]) == "", "силок сработал, приманка съедена")
	_check(String(sn["prey"]) != "", "вид добычи записан: " + String(sn["prey"]))
	_check((camp.trap_log as Array).size() == log_n + 1, "улов в журнале")
	_check((sn["node"].get_node("caught") as Node3D).visible, "добыча видна в петле")
	_check((main.animals.list.size() if main.animals != null else 0) == animals_n, "зверь в мире не заспавнился")
	tr.force_p = -1.0
	# полный короб: добыча остаётся
	main.inv = {"plank": 6}
	tr.take(sn)
	_check(bool(sn["caught"]) and int(main.inv.get("carcass_small", 0)) == 0, "полный короб: добыча осталась в ловушке")
	main.inv = {}
	sn["prey"] = "hare"
	sn["caught_t"] = 6.0
	var dur0: float = sn["dur"]
	tr.take(sn)
	_check(not bool(sn["caught"]) and int(main.inv.get("carcass_small", 0)) == 1, "добыча в коробе")
	_check(float(sn["dur"]) < dur0, "силок износился")
	_check(main.preserve.freshness("carcass_small") > 0.2, "тушка пришла уже не свежей (возраст ловушки)")
	# перевзвод
	main.inv = {}
	tr.arm(sn)
	_check(not bool(sn["set"]), "без лыка не взводится")
	main.inv = {"fiber": 1}
	tr.arm(sn)
	_check(bool(sn["set"]) and main.inv.is_empty(), "взвёл за 1 лыко")
	# приманка и маскировка
	main.inv = {"berry": 2, "spruce_twigs": 1}
	tr.set_bait(sn, "berry")
	_check(String(sn["bait"]) == "berry" and int(main.inv["berry"]) == 1, "приманка наживлена")
	tr.set_bait(sn, "berry")
	_check(int(main.inv.get("berry", 0)) == 1 and String(sn["bait"]) == "berry", "та же приманка второй раз не списывается")
	tr.mask(sn)
	_check(bool(sn["masked"]) and int(main.inv.get("spruce_twigs", 0)) == 0, "лапник списан")
	tr.unbait(sn)
	_check(String(sn["bait"]) == "" and int(main.inv.get("berry", 0)) == 2, "приманка снята и вернулась")
	_check(tr.panel_rows(sn).size() >= 3, "строки панели приманок")
	# время жизни приманки
	tr.set_bait(sn, "berry")
	tr.step(sn, 30.0)
	_check(String(sn["bait"]) == "", "приманка выдохлась за 20+ ч")
	# кража добычи
	tr._caught(df, "fox")
	df["caught_t"] = 9.0
	var stolen := false
	for i in 400:
		tr.step(df, 1.0)
		if not bool(df["caught"]):
			stolen = true
			break
	_check(stolen, "добычу рано или поздно утаскивают")
	# --- сохранение ---
	tr._caught(sn, "squirrel")
	sn["caught_t"] = 3.5
	df["set"] = true
	df["bait"] = "spoiled"
	df["bait_t"] = 12.0
	df["masked"] = true
	df["since"] = 1.25
	camp.trap_log.append([1.0, 2.0, 99.0, "hare"])
	var snap: Dictionary = JSON.parse_string(JSON.stringify(camp.to_save()))
	camp.from_save(snap)
	var sn2: Dictionary = {}
	var df2: Dictionary = {}
	for s: Dictionary in camp.list:
		if s["type"] == "snare":
			sn2 = s
		elif s["type"] == "deadfall":
			df2 = s
	_check(bool(sn2["caught"]) and String(sn2["prey"]) == "squirrel" and absf(float(sn2["caught_t"]) - 3.5) < 0.01, "улов сохранён: " + str(sn2.get("prey")))
	_check(String(df2["bait"]) == "spoiled" and absf(float(df2["bait_t"]) - 12.0) < 0.01 and bool(df2["masked"]) and absf(float(df2["since"]) - 1.25) < 0.01, "приманка, маскировка и запах сохранены")
	_check((camp.trap_log as Array).size() >= 1 and float(camp.trap_log[camp.trap_log.size() - 1][2]) == 99.0, "журнал уловов сохранён")
	_check((sn2["node"].get_node("caught") as Node3D).visible, "после загрузки добыча видна")
	# старое сохранение без новых полей: безопасные значения
	var old := {"list": [{"type": "snare", "pos": {"_t": "v3", "v": [base.x + 40, 0, base.z + 40]}, "yaw": 0.0, "dur": 0.8, "caught": true, "set": false}]}
	camp.from_save(old)
	var o: Dictionary = camp.list[0]
	_check(String(o["prey"]) == "" and bool(o["caught"]), "старый формат: добыча без вида")
	main.inv = {}
	tr.take(o)
	_check(int(main.inv.get("carcass_small", 0)) == 1, "старый улов отдаёт тушку")
	for s: Dictionary in camp.list.duplicate():
		camp.dismantle(s)
	print("trapping_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
