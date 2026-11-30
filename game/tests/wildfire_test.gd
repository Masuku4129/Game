extends SceneTree
## Лесной пожар: распространение по горючему, вода и дождь гасят, постройки горят и спасаются, жар жжёт героя
## (в творческом режиме — нет), гарь и деревья, сохранение/загрузка (в т.ч. через JSON), стоимость тика.
##   godot --headless --path . --script res://tests/wildfire_test.gd
var fails := 0
var m: Node3D
var fire

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok:   ", msg)

func _boot() -> Node3D:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	var w := 0
	while not scene.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 30:
		await process_frame
	return scene

## погода без изменений во времени: лето, тихо
func _wx(rain: float, wet: float, wind: float) -> void:
	var w = m.weather
	m.day_count = 39
	m.t_hours = 13.0
	w.next_change = 9999.0
	w.precip = rain
	w.t_precip = rain
	w.wet = wet
	w.wind = wind
	w.t_wind = wind
	w.gust = 0.0
	w.gust_target = 0.0
	w.gust_timer = 999.0
	w.snow = 0.0
	w.cloud = 0.2
	w.t_cloud = 0.2
	w.frost = 0.0
	w.step(0.0)
	w.wet = wet
	w.wind = wind

func _sim(seconds: float) -> void:
	var n := int(seconds / 0.2)
	for i in n:
		_wx_keep()
		fire.advance(0.2 / 75.0)

var _keep := [0.0, 0.0, 0.5]
func _wx_keep() -> void:
	var w = m.weather
	w.precip = _keep[0]
	w.wet = _keep[1]
	w.wind = _keep[2]
	w.temp = 20.0
	w.snow = 0.0

func _wset(rain: float, wet: float, wind: float) -> void:
	_keep = [rain, wet, wind]
	_wx(rain, wet, wind)

## поджечь 3×3 клетки вокруг центра: проверяем механику распространения, а не удачу одной клетки
func _ignite_block(c: Vector3) -> void:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			fire.force_ignite(c.x + dx * 8.0, c.z + dz * 8.0)

## герой стоит на земле, жив, на суше, не в избе
func _hero_to(p: Vector3) -> void:
	m.hero.position = p
	m.hero.vel = Vector3.ZERO
	m.hero.state = "walk"
	m.hero.swimb = 0.0
	m.health = 1.0

func _reset_fire() -> void:
	fire.from_save({})
	for i in fire.NN:
		fire._fuel(i)
	fire._pf = fire.NN

## сухая густая лесная клетка с лесными соседями (не вода) вокруг радиуса 2
var used: Array = []
func _find_forest() -> int:
	var best := -1
	var bs := 0.0
	for cz in range(8, fire.N - 8):
		for cx in range(8, fire.N - 8):
			var i: int = cz * fire.N + cx
			var far := true
			for u: Vector3 in used:
				if Vector2(fire.center_of(i).x - u.x, fire.center_of(i).z - u.z).length() < 90.0:
					far = false
			if not far:
				continue
			var s := 0.0
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					s += fire._fuel(i + dz * fire.N + dx)
			if s > bs:
				bs = s
				best = i
	if best >= 0:
		used.append(fire.center_of(best))
	return best

func _run() -> void:
	var SV = load("res://scripts/save.gd")
	OS.set_environment("SAVE_AUTO", "new")
	SV.delete_save()
	# фиксированный мир: seed читается из pending-файла до генерации рельефа
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string(OS.get_environment("WF_SEED") if OS.get_environment("WF_SEED") != "" else "424242")
	sf.close()
	seed(1)
	m = await _boot()
	m.creative_mode = false
	m.hero.swimb = 0.0
	fire = m.weather.fire
	_c(fire != null and fire.inited, "wildfire инициализирован")
	# --- где лес
	_wset(0.0, 0.0, 0.6)
	var cell := _find_forest()
	var cc: Vector3 = fire.center_of(cell)
	print("лесная клетка ", cell, " fuel=", fire.fuel[cell], " центр ", cc)
	_c(fire.fuel[cell] > 0.5, "найден густой лес (fuel %.2f)" % fire.fuel[cell])
	# --- вода не горит
	var water_cell := -1
	for i in fire.NN:
		if fire._fuel(i) == 0.0:
			water_cell = i
			break
	_c(water_cell >= 0, "есть клетки без горючего (вода)")
	_c(not fire.force_ignite(fire.center_of(water_cell).x, fire.center_of(water_cell).z), "вода не загорается")
	# --- распространение
	_reset_fire()
	_c(fire.force_ignite(cc.x, cc.z), "поджог леса")
	var t0 := Time.get_ticks_usec()
	_sim(150.0)
	var us := float(Time.get_ticks_usec() - t0) / 750.0
	var spread: int = fire.ignited_total
	print("за 150 c загорелось клеток: ", spread, ", выгорело ", fire.burnt_total, ", активных ", fire.act_n, ", тик %.0f мкс" % us)
	_c(spread >= 8, "огонь распространяется по лесу (>= 8 клеток): %d" % spread)
	_c(fire.burnt_total >= 1, "клетки выгорают")
	_c(us < 3000.0, "тик пожара < 3 мс (%.0f мкс)" % us)
	# деревья и гарь
	var hidden := 0
	for k in m.tree_grid:
		for rec: Array in m.tree_grid[k]:
			if (rec[2] as Transform3D).origin.y < -100.0:
				hidden += 1
	_c(hidden > 0, "в выгоревших клетках деревья исчезли (%d)" % hidden)
	_c(fire.burn_img.get_pixel((cell & 63) * 2, (cell >> 6) * 2).r > 0.9, "гарь нарисована на карте гари")
	# --- сохранение/загрузка
	var snap: Dictionary = fire.to_save()
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(snap))
	var burnt_a: int = (snap["burnt"] as Array).size()
	var act_a: int = fire.act_n
	_c(burnt_a > 0, "в сохранении есть гарь (%d клеток)" % burnt_a)
	fire.from_save({})
	_c(fire.act_n == 0 and fire.st[cell] == 0, "после сброса пожара нет")
	fire.from_save(parsed)
	var burnt_b := 0
	for i in fire.NN:
		if fire.st[i] == 2:
			burnt_b += 1
	_c(burnt_b == burnt_a, "гарь после загрузки совпадает: %d / %d" % [burnt_b, burnt_a])
	_c(fire.act_n == act_a, "активные очаги после загрузки: %d / %d" % [fire.act_n, act_a])
	# через настоящий saver: snapshot → JSON → apply, гарь и очаги не множатся
	var sn: Dictionary = JSON.parse_string(JSON.stringify(m.saver.snapshot()))
	_c(sn.has("wild") and (sn["wild"]["burnt"] as Array).size() == burnt_a, "в save.json раздел wild с гарью")
	m.saver.apply(sn)
	m.saver.apply(sn)
	var burnt_c := 0
	for i in fire.NN:
		if fire.st[i] == 2:
			burnt_c += 1
	_c(burnt_c == burnt_a and fire.act_n == act_a, "saver.apply дважды: гарь %d, очагов %d" % [burnt_c, fire.act_n])
	# --- дождь гасит
	_wset(1.0, 1.0, 0.6)
	_sim(60.0)
	_c(fire.act_n == 0, "ливень гасит пожар (осталось %d)" % fire.act_n)
	# --- дождь не даёт разгореться
	_reset_fire()
	cell = _find_forest()
	cc = fire.center_of(cell)
	fire.force_ignite(cc.x, cc.z)
	var ig0: int = fire.ignited_total
	_wset(0.9, 0.8, 0.4)
	_sim(90.0)
	_c(fire.ignited_total - ig0 <= 3, "под дождём почти не распространяется (%d)" % (fire.ignited_total - ig0))
	# --- мороз/снег
	_reset_fire()
	_wset(0.0, 0.0, 0.5)
	fire.force_ignite(cc.x, cc.z)
	m.weather.snow = 0.6
	fire._acc = 0.0
	for i in 20:
		m.weather.snow = 0.6
		m.weather.temp = -5.0
		fire._tick(0.2)
	_c(fire.act_n == 0, "снег и мороз гасят огонь")
	# --- сухо, ветер: летом быстрее, чем осенью/весной
	_wset(0.0, 0.0, 0.6)
	_reset_fire()
	cell = _find_forest()
	cc = fire.center_of(cell)
	var ig1: int = fire.ignited_total
	_ignite_block(cc)
	_sim(100.0)
	var summer_n: int = fire.ignited_total - ig1
	m.day_count = 5   # осень, начало
	_wx(0.0, 0.0, 0.6)
	_reset_fire()
	cell = _find_forest()
	cc = fire.center_of(cell)
	var ig2: int = fire.ignited_total
	_ignite_block(cc)
	_keep = [0.0, 0.0, 0.6]
	_sim(100.0)
	var autumn_n: int = fire.ignited_total - ig2
	print("лето: ", summer_n, ", осень: ", autumn_n)
	_c(summer_n >= 4 and autumn_n >= 4, "сухим летом и осенью горит (лето %d, осень %d)" % [summer_n, autumn_n])
	m.day_count = 39
	# --- расчищенная полоса
	_wset(0.0, 0.0, 0.6)
	_reset_fire()
	fire.add_break(cc.x, cc.z, 12.0)
	_c(not fire.force_ignite(cc.x, cc.z), "в расчищенную полосу огонь не заходит")
	_reset_fire()
	# --- постройки
	cell = _find_forest()
	cc = fire.center_of(cell)
	_hero_to(Vector3(cc.x + 60.0, m.ground_at(cc.x + 60.0, cc.z), cc.z))
	var lp := Vector3(cc.x + 2.0, m.ground_at(cc.x + 2.0, cc.z), cc.z)
	var sh: Dictionary = m.camp.place("leanto", lp, 0.0)
	var sh_cab: int = m.camp.list.size()
	m.camp.place("clay_oven", Vector3(cc.x - 2.0, m.ground_at(cc.x - 2.0, cc.z), cc.z + 2.0), 0.0)
	fire.force_ignite(cc.x, cc.z)
	for i in 400:
		fire.advance(0.2 / 75.0)
		_wx_keep()
		if not m.camp.list.has(sh):
			break
	print("шалаш: burn=", sh.get("burn"), " wcool=", sh.get("wcool"), " heat=", fire.heat_at(lp.x, lp.z, 7.0), " act=", fire.act_n)
	_c(not m.camp.list.has(sh), "шалаш в огне сгорел")
	var oven_alive := false
	for s: Dictionary in m.camp.list:
		if s["type"] == "clay_oven":
			oven_alive = true
	_c(oven_alive, "глиняная печь не горит")
	# защита: дождь + полоса
	_reset_fire()
	var sh2: Dictionary = m.camp.place("leanto", lp, 0.0)
	fire.add_break(lp.x, lp.z, 10.0)
	fire.force_ignite(cc.x - 8.0, cc.z)
	_sim(80.0)
	_c(m.camp.list.has(sh2), "шалаш в расчищенной полосе уцелел (burn %.2f)" % float(sh2.get("burn", 0.0)))
	# тушение вручную
	_reset_fire()
	m.camp.remove(sh2)
	var sh3: Dictionary = m.camp.place("leanto", lp, 0.0)
	sh3["burn"] = 0.6
	_hero_to(lp + Vector3(1.0, 0.0, 0.0))
	m.inv["water"] = 3
	_c(fire.action_label() == "Тушить постройку", "у горящей постройки предложено тушить: " + fire.action_label())
	fire.do_action("Тушить постройку")
	_c(float(sh3["burn"]) < 0.3, "вода сбавляет огонь постройки (%.2f)" % float(sh3["burn"]))
	m.camp.remove(sh3)
	# --- герой
	_reset_fire()
	cell = _find_forest()
	cc = fire.center_of(cell)
	var hp := Vector3(cc.x, m.ground_at(cc.x, cc.z), cc.z)
	_hero_to(hp)
	m.creative_mode = false
	_c(fire.force_ignite(cc.x, cc.z), "поджог под героем")
	_sim(4.0)
	_c(float(m.health) < 0.98, "огонь рядом жжёт героя (здоровье %.2f)" % float(m.health))
	_c(fire.action_label() in ["Тушить огонь", "Расчистить полосу"], "рядом с огнём — действие: " + fire.action_label())
	_hero_to(hp)
	m.creative_mode = true
	_reset_fire()
	fire.force_ignite(cc.x, cc.z)
	_sim(4.0)
	# main._update_stats в творческом режиме держит 1.0, но урона из пожара быть не должно вообще
	_c(float(m.health) >= 0.999, "в творческом режиме урона от огня нет")
	m.creative_mode = false
	# --- нагрузка узлов
	var own := _count(fire) + _count(fire.fx) - 1
	print("узлов пожара (логика + картинка): ", own)
	_c(own < 40, "пожар сам добавляет немного узлов (%d)" % own)
	_reset_fire()
	# --- новый мир: загрузка с диска (гарь, очаги, исчезнувшие деревья)
	_wset(0.0, 0.0, 0.6)
	_reset_fire()
	cell = _find_forest()
	cc = fire.center_of(cell)
	fire.force_ignite(cc.x, cc.z)
	_sim(70.0)
	var burnt_s := 0
	for i in fire.NN:
		if fire.st[i] == 2:
			burnt_s += 1
	var act_s: int = fire.act_n
	var hid_s := _hidden(m)
	m.hero.position = Vector3(-150.0, m.ground_at(-150.0, -150.0), -150.0)
	m.saver.enabled = true
	_c(m.saver.save_game(), "игра сохранена")
	m.queue_free()
	for i in 10:
		await process_frame
	OS.set_environment("SAVE_AUTO", "load")
	var b: Node3D = await _boot()
	var f2 = b.weather.fire
	var burnt_l := 0
	for i in f2.NN:
		if f2.st[i] == 2:
			burnt_l += 1
	print("сохранено: гарь ", burnt_s, ", очагов ", act_s, ", скрыто деревьев ", hid_s, "; загружено: ", burnt_l, ", ", f2.act_n, ", ", _hidden(b))
	_c(burnt_l >= burnt_s and burnt_l + f2.act_n <= burnt_s + act_s + 6 and burnt_l + f2.act_n >= burnt_s + act_s, "новый мир: гарь и очаги восстановлены (за кадры загрузки очаг мог догореть)")
	_c(_hidden(b) >= hid_s, "новый мир: выгоревшие деревья не вернулись (%d / %d)" % [_hidden(b), hid_s])
	_c(f2.burn_img.get_pixel((cell & 63) * 2, (cell >> 6) * 2).r > 0.4, "новый мир: гарь нарисована")
	SV.delete_save()
	print("итого провалов: ", fails)
	quit(1 if fails > 0 else 0)

func _hidden(w: Node3D) -> int:
	var n := 0
	for k in w.tree_grid:
		for rec: Array in w.tree_grid[k]:
			if (rec[2] as Transform3D).origin.y < -100.0:
				n += 1
	return n

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
