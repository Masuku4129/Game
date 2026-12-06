extends SceneTree
## КамАЗ: стоит у старта, садимся, едем, бензин тратится, выходим; позиция и бензин сохраняются.
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	var v = m.vehicle
	var h = m.hero
	_ok(v != null, "машина создана")
	_ok(h.position.distance_to(v.position) < 40.0, "машина рядом со стартом: %.1f м" % h.position.distance_to(v.position))
	_ok(m.road != null and m.road.dense.size() > 2000, "полевая дорога построена: %d м оси" % (m.road.dense.size() if m.road != null else 0))
	_ok(m.road.dist(v.position.x, v.position.z) < 6.0, "КамАЗ стоит на дороге: %.1f м от оси" % m.road.dist(v.position.x, v.position.z))
	_ok(m.road.dist(h.position.x, h.position.z) < 6.0, "герой стартует у дороги: %.1f м" % m.road.dist(h.position.x, h.position.z))
	var clear := true
	for i in range(-40, 120, 8):
		var rp: Dictionary = m.road.at(i)
		var q: Vector2 = rp["pos"]
		if m.blocked(q.x, q.y, 1.6, m.ground_at(q.x, q.y)) and not (v.position.distance_to(Vector3(q.x, v.position.y, q.y)) < 6.0):
			clear = false
	_ok(clear, "дорога свободна от деревьев")
	_ok(not v.broken, "КамАЗ исправен с начала")
	_ok(m.blocked(v.position.x, v.position.z, 0.5, v.position.y), "стоящий КамАЗ — препятствие для героя")
	h.position = v.position + Basis(Vector3.UP, v.yaw) * Vector3(3.0, 0.0, 0.0)
	_ok(h.action_label() == "Сесть в машину", "метка у исправного: «%s»" % h.action_label())
	# ремонт: сломанный не заводится, после деталей — заводится
	v.broken = true
	v.missing = ["аккумулятор", "топливный насос"]
	_ok(h.action_label() == "Осмотреть КамАЗ", "сломан: метка «%s»" % h.action_label())
	h.do_action()
	_ok(not v.driving, "сломанная машина не заводится")
	v.repair("аккумулятор")
	_ok(v.broken, "одной детали мало")
	v.repair("топливный насос")
	_ok(not v.broken and h.action_label() == "Сесть в машину", "починен: метка «%s»" % h.action_label())
	h.do_action()
	for i in 70:
		await process_frame
	_ok(v.driving and not h.visible, "сели: герой скрыт")
	_ok(not m.blocked(v.position.x, v.position.z, 0.5, v.position.y), "за рулём своё препятствие снято")
	await process_frame
	await process_frame
	_ok(v._snd != null and v._snd.audible(), "двигатель звучит")
	var fp: Vector3 = v.position + Basis(Vector3.UP, v.yaw) * Vector3(0, 0, -20.0)
	fp.y = m.ground_at(fp.x, fp.z)
	var roe = m.animals._spawn("roe", fp, 1.0, -1)
	for i in 120:
		await process_frame
	_ok(roe != null and roe.state == "flee", "рёв дизеля пугает зверя: состояние %s" % (roe.state if roe != null else "нет"))
	var p0: Vector3 = v.position
	var f0: float = v.fuel
	for i in 240:
		v._p_gas._target = 1.0      # педаль газа (стик теперь только руль)
		await process_frame
	var moved: float = v.position.distance_to(p0)
	_ok(moved > 6.0 or v.speed > 1.0, "машина поехала: %.1f м" % moved)
	_ok(v.fuel < f0, "бензин расходуется")
	v._p_gas._target = 0.0
	for i in 200:
		v._p_brake._target = 1.0    # тормоз
		await process_frame
	v._p_brake._target = 0.0
	_ok(absf(v.speed) < 9.0, "скорость в пределах")
	m.joy.value = Vector2.ZERO
	# удар о препятствие на ходу: не подбрасывает и не кувыркает
	h.do_action()
	h.position = v.position + Vector3(0, 0, 0)
	h.do_action()
	for i in 70:
		await process_frame
	var fw := Basis(Vector3.UP, v.yaw) * Vector3(0, 0, -1)
	var bp: Vector3 = v.position + fw * 14.0
	var bk := Vector2i(floori(bp.x / 8.0), floori(bp.z / 8.0))
	if not m.blockers.has(bk):
		m.blockers[bk] = []
	m.blockers[bk].append(Vector3(bp.x, bp.z, 1.2))
	v.speed = 8.0
	var y0: float = v.position.y
	var maxdy := 0.0
	var maxp := 0.0
	var pt0: float = maxf(absf(v.pitch), absf(v.roll))   # уклон дороги сам по себе не удар
	for i in 150:
		v._p_gas._target = 1.0
		await process_frame
		maxdy = maxf(maxdy, absf(v.position.y - y0))
		maxp = maxf(maxp, maxf(absf(v.pitch), absf(v.roll)))
	m.blockers[bk].pop_back()
	v._p_gas._target = 0.0
	_ok(maxdy < 2.0 and maxp - pt0 < 0.4, "удар не подбрасывает: dy %.2f м, угол %.2f рад" % [maxdy, maxp])
	m.joy.value = Vector2.ZERO
	h.do_action()
	_ok(not v.driving and h.visible, "вышли")
	_ok(h.position.distance_to(v.position) < 6.0, "вышли рядом с машиной")
	var d: Dictionary = m.saver.snapshot() if m.saver.has_method("snapshot") else {}
	print("итого провалов: ", fails)
	quit()
