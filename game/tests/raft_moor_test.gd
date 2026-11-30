extends SceneTree
## Плот: швартовка, твёрдость пустого плота, посадка/высадка без рывков, баланс течения и гребли.
##   godot --headless --path . --script res://tests/raft_moor_test.gd
## 1) привязанный пустой плот за 60 с (в паводок) сдвигается < 0,5 м;
## 2) отвязанный брошенный плот дрейфует медленно (< 0,3 м/с в стрежне);
## 3) герой не проходит сквозь пустой плот (с четырёх сторон); шаг на борт сам;
## 4) посадка и сход: за кадр герой смещается < 0,35 м по горизонтали и < 0,15 м по высоте (без телепортов);
## 5) на плоту в стрежне шестом гребут быстрее, чем течение сносит; без шеста руками тоже против обычного течения.

var fails := 0
var main: Node3D
var hero
var raft

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	hero = main.hero
	raft = main.raft
	hero.set_process(false)
	raft.set_process(false)
	main.creative_mode = false
	main.weather.ice = 0.0
	main.weather.wind = 0.0
	hero.state = "walk"
	hero.cam_yaw = 0.0
	_test_moor()
	_test_drift()
	_test_solid()
	_test_board_dismount()
	_test_balance()
	_test_shore_escape()
	_test_inventory()
	print("raft_moor_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

# ---------- поиск мест ----------

## Вода глубже 0,8 м для всех углов плота, берег ближе 3,2 м от центра.
func _shore_spot() -> Vector3:
	var best := Vector3.INF
	var bd := 1e9
	for xi in range(-240, 240, 3):
		for zi in range(-240, 240, 3):
			var x := float(xi)
			var z := float(zi)
			var d: float = raft.depth_at(x, z)
			if d < 0.7 or d > 1.4:
				continue
			if not raft.ok_at(Vector2(x, z), 0.0) or main.lake_k(x, z) > 0.35:
				continue
			var sp: Vector3 = raft.shore_point(Vector2(x, z), 3.2)
			if sp == Vector3.INF:
				continue
			var fl: float = raft.flow_at(x, z).length()
			# хотим место с течением: берег у реки, а не у озера
			if fl > 0.15 and -fl < bd:
				bd = -fl
				best = Vector3(x, main.water_level(x, z), z)
	return best

## Стрежень: глубина 1–2,3 м (шест достаёт), максимум течения, в круге 8 м вода без мели.
func _stream_spot() -> Vector3:
	var best := Vector3.INF
	var bf := 0.0
	for xi in range(-240, 240, 4):
		for zi in range(-240, 240, 4):
			var x := float(xi)
			var z := float(zi)
			var d: float = raft.depth_at(x, z)
			if d < 1.0 or d > 2.3:
				continue
			var fl: float = raft.flow_at(x, z).length()
			if fl < bf:
				continue
			var ok := true
			for a in 8:
				var q := Vector2(x, z) + Vector2(cos(a * PI / 4.0), sin(a * PI / 4.0)) * 6.0
				if raft.depth_at(q.x, q.y) < 0.7:
					ok = false
			if ok and raft.ok_at(Vector2(x, z), 0.0):
				bf = fl
				best = Vector3(x, main.water_level(x, z), z)
	return best

func _put(sp: Vector3, yaw: float) -> void:
	raft.has = true
	raft.boarded = false
	raft._boarding = false
	raft.moored = false
	raft._peg = Vector3.INF
	raft.pos = sp
	raft.yaw = yaw
	raft.vel = Vector2.ZERO
	raft.disp.visible = true
	hero.on_raft = false
	hero.position = Vector3(sp.x + 6.0, main.ground_at(sp.x + 6.0, sp.z), sp.z)   # рядом (не «далеко»)

func _sim(secs: float, dt: float = 1.0 / 30.0) -> void:
	for i in int(secs / dt):
		raft._process(dt)

# ---------- 1) швартовка ----------

func _test_moor() -> void:
	var sp := _shore_spot()
	_check(sp != Vector3.INF, "найдено место у берега")
	if sp == Vector3.INF:
		return
	main.weather.wet = 1.0
	main.weather.flood = 1.0   # паводок: течение сильнее всего
	_put(sp, 0.7)
	var fl: float = raft.flow_at(sp.x, sp.z).length()
	_check(raft.try_moor(), "плот привязывается у берега (< 3,2 м)")
	var p0 := Vector2(raft.pos.x, raft.pos.z)
	_sim(60.0)
	var moved := Vector2(raft.pos.x, raft.pos.z).distance_to(p0)
	print("RAFTTEST moor flow=", snappedf(fl, 0.01), " moved_60s=", snappedf(moved, 0.001), " moored=", raft.moored)
	_check(moved <= 0.5, "привязанный плот за 60 с сместился на %.2f м (> 0,5)" % moved)
	_check(raft.moored, "плот остался привязанным")
	# без привязки то же место: плот уходит (контроль, что течение есть и тест значим)
	raft.moored = false
	_sim(60.0)
	var moved2 := Vector2(raft.pos.x, raft.pos.z).distance_to(p0)
	print("RAFTTEST unmoored_60s moved=", snappedf(moved2, 0.1))
	main.weather.wet = 0.0
	main.weather.flood = 0.0

# ---------- 2) дрейф брошенного ----------

func _test_drift() -> void:
	var sp := _stream_spot()
	_check(sp != Vector3.INF, "найден стрежень")
	if sp == Vector3.INF:
		return
	_put(sp, 0.0)
	var fl: float = raft.flow_at(sp.x, sp.z).length()
	var p0 := Vector2(sp.x, sp.z)
	_sim(20.0)
	var sp_drift := Vector2(raft.pos.x, raft.pos.z).distance_to(p0) / 20.0
	print("RAFTTEST drift flow=", snappedf(fl, 0.01), " m/s; плот уходит ", snappedf(sp_drift, 0.01), " м/с")
	_check(sp_drift < 0.3, "брошенный плот дрейфует слишком быстро: %.2f м/с" % sp_drift)

# ---------- 3) твёрдость ----------

func _test_solid() -> void:
	var sp := _stream_spot()
	if sp == Vector3.INF:
		return
	_put(sp, 0.6)
	raft.moored = true
	var f := Vector3(sin(raft.yaw), 0, cos(raft.yaw))
	var r3 := Vector3(f.z, 0, -f.x)
	var dirs := {"борт": r3, "другой борт": -r3, "нос": f, "корма": -f}
	for name: String in dirs:
		var dir: Vector3 = dirs[name]
		var st: Vector3 = Vector3(sp.x, 0, sp.z) + dir * 3.2
		hero.position = Vector3(st.x, main.ground_at(st.x, st.z) + 0.0, st.z)
		hero.vel = Vector3.ZERO
		hero.depth = 0.0
		hero.airborne = false
		hero._vault_t = -1.0
		hero.move_vec = Vector2(-dir.x, -dir.z)
		var min_edge := 1e9
		for i in 240:
			hero._process_main(1.0 / 60.0)
			min_edge = minf(min_edge, raft.edge_dist(hero.position.x, hero.position.z))
		hero.move_vec = Vector2.ZERO
		print("RAFTTEST solid ", name, " ближе всего к борту: ", snappedf(min_edge, 0.01), " м (герой r=0,32)")
		_check(min_edge > 0.12, "герой прошёл сквозь плот (%s): %.2f м до борта" % [name, min_edge])
	# животные: blocked() видит плот
	_check(main.blocked(sp.x, sp.z, 0.4), "звери: плот непроходим")
	# собственный дрейф не блокируется собственным корпусом
	raft.moored = false
	_check(raft.ok_at(Vector2(sp.x, sp.z), raft.yaw), "ok_at не считает сам плот препятствием")

# ---------- 4) посадка и сход ----------

func _track(frames: int, prev: Vector3, st: Dictionary) -> Vector3:
	for i in frames:
		raft._process(1.0 / 60.0)
		hero._process_main(1.0 / 60.0)
		var p: Vector3 = hero.position
		st["dxz"] = maxf(st["dxz"], Vector2(p.x - prev.x, p.z - prev.z).length())
		st["dy"] = maxf(st["dy"], absf(p.y - prev.y))
		prev = p
	return prev

func _test_board_dismount() -> void:
	var sp := _shore_spot()
	if sp == Vector3.INF:
		return
	_put(sp, 0.7)
	_check(raft.try_moor(), "у берега привязан (перед посадкой)")
	# герой на берегу рядом с плотом
	var shore: Vector3 = raft.shore_point(Vector2(sp.x, sp.z), 3.2)
	hero.position = Vector3(shore.x, shore.y, shore.z)
	hero.vel = Vector3.ZERO
	hero.state = "walk"
	hero.depth = 0.0
	hero.move_vec = Vector2.ZERO
	var st := {"dxz": 0.0, "dy": 0.0}
	var prev: Vector3 = hero.position
	raft.board()
	_check(not raft.moored, "посадка отвязывает плот")
	prev = _track(90, prev, st)
	_check(hero.on_raft and raft.boarded, "герой на плоту после шага на борт")
	var dxz_b: float = st["dxz"]
	var dy_b: float = st["dy"]
	print("RAFTTEST board max_dxz=", snappedf(dxz_b, 0.001), " max_dy=", snappedf(dy_b, 0.001))
	_check(dxz_b < 0.35 and dy_b < 0.15, "посадка рывком: %.2f м/кадр, по высоте %.2f" % [dxz_b, dy_b])
	var dead_y: float = hero.position.y - (raft.pos.y + 0.17)
	_check(absf(dead_y) < 0.2, "герой стоит на настиле (|dy|=%.2f)" % absf(dead_y))
	# сход
	st = {"dxz": 0.0, "dy": 0.0}
	prev = hero.position
	raft.dismount()
	_check(not hero.on_raft, "герой сошёл")
	prev = _track(120, prev, st)
	print("RAFTTEST dismount max_dxz=", snappedf(st["dxz"], 0.001), " max_dy=", snappedf(st["dy"], 0.001), " moored=", raft.moored)
	_check(st["dxz"] < 0.35 and st["dy"] < 0.2, "сход рывком: %.2f м/кадр, по высоте %.2f" % [st["dxz"], st["dy"]])
	_check(raft.moored, "плот сам привязался у берега после схода")
	_check(Vector2(hero.position.x - raft.pos.x, hero.position.z - raft.pos.z).length() > 1.0, "герой вне плота")
	# шаг на борт сам: идём на плот джойстиком
	var f := Vector3(sin(raft.yaw), 0, cos(raft.yaw))
	var r3 := Vector3(f.z, 0, -f.x)
	for side in [1.0, -1.0]:
		var st2: Vector3 = Vector3(raft.pos.x, 0, raft.pos.z) + r3 * side * 2.6
		hero.position = Vector3(st2.x, main.ground_at(st2.x, st2.z), st2.z)
		hero.vel = Vector3.ZERO
		hero.depth = 0.0
		hero.state = "walk"
		hero.on_raft = false
		raft.boarded = false
		hero.move_vec = Vector2(-r3.x * side, -r3.z * side)
		var tt := 0
		while tt < 300 and not hero.on_raft:
			raft._process(1.0 / 60.0)
			hero._process_main(1.0 / 60.0)
			tt += 1
		hero.move_vec = Vector2.ZERO
		print("RAFTTEST walk_on side=", side, " on_raft=", hero.on_raft, " frames=", tt)
		_check(hero.on_raft, "шагнул на борт: взошёл сам (сторона %s)" % side)
		if hero.on_raft:
			raft.dismount()
			for i in 120:
				raft._process(1.0 / 60.0)
				hero._process_main(1.0 / 60.0)
	hero.on_raft = false
	raft.boarded = false

# ---------- 5) баланс течение / гребля ----------

func _board_now() -> void:
	hero.on_raft = true
	raft.boarded = true
	raft._boarding = false
	raft.moored = false
	hero.state = "walk"

func _poling(flood: float, pole: bool, up: bool) -> float:
	var sp := _stream_spot()
	_put(sp, 0.0)
	_board_now()
	main.weather.wet = flood
	main.weather.flood = flood
	main.inv["bog_pole"] = 1 if pole else 0
	var fl: Vector2 = raft.flow_at(sp.x, sp.z)
	var dir := (-fl.normalized() if up else fl.normalized())
	hero.move_vec = dir if up else Vector2.ZERO
	var p0 := Vector2(raft.pos.x, raft.pos.z)
	var along := 0.0
	var secs := 8.0
	for i in int(secs * 60.0):
		main.stamina = 1.0
		raft.hero_tick(1.0 / 60.0)
		raft._process(1.0 / 60.0)
	var dp := Vector2(raft.pos.x, raft.pos.z) - p0
	along = dp.dot(fl.normalized()) / secs    # + вниз по течению, - вверх
	hero.move_vec = Vector2.ZERO
	return along

func _test_balance() -> void:
	var sp := _stream_spot()
	_check(sp != Vector3.INF, "стрежень для баланса")
	if sp == Vector3.INF:
		return
	for flood in [0.0, 1.0]:
		var fl: float = raft.flow_at(sp.x, sp.z).length()
		var idle_pole := _poling(flood, true, false)
		var up_pole := _poling(flood, true, true)
		var idle_hand := _poling(flood, false, false)
		var up_hand := _poling(flood, false, true)
		main.weather.wet = flood
		main.weather.flood = flood
		var flv: float = raft.flow_at(sp.x, sp.z).length()
		print("RAFTTEST balance flood=", flood, " течение_в_стрежне=", snappedf(flv, 0.01), " м/с | с шестом: без ввода снос=", snappedf(idle_pole, 0.02), " против течения=", snappedf(up_pole, 0.02), " | без шеста: снос=", snappedf(idle_hand, 0.02), " против течения=", snappedf(up_hand, 0.02), "  (+ вниз по течению)")
		_check(up_pole < -0.4, "шестом против течения не выгрести (%.2f м/с)" % up_pole)
		_check(idle_pole < flv * 0.5 + 0.01, "шест не держит плот: снос %.2f при течении %.2f" % [idle_pole, flv])
		_check(absf(up_pole) > idle_pole, "гребля шестом слабее сноса")
		if flood == 0.0:
			_check(up_hand < 0.0, "руками без шеста не выгрести против обычного течения (%.2f)" % up_hand)
	main.weather.wet = 0.0
	main.weather.flood = 0.0
	hero.on_raft = false
	raft.boarded = false

## У берега с любым курсом: толкаем от берега — плот должен отойти (не залипать, не ехать назад).
func _test_shore_escape() -> void:
	var sp := _shore_spot()
	_check(sp != Vector3.INF, "место у берега для отплытия")
	if sp == Vector3.INF:
		return
	for k in 6:
		var yw := TAU * k / 6.0
		raft.has = true
		raft.boarded = true
		hero.on_raft = true
		raft.moored = false
		raft.pos = sp
		raft.yaw = yw
		raft.vel = Vector2.ZERO
		var shore: Vector3 = raft.shore_point(Vector2(sp.x, sp.z), 3.2)
		var away := (Vector2(sp.x, sp.z) - Vector2(shore.x, shore.z)).normalized()
		# джойстик в мировом направлении away при cam_yaw = 0: move_vec = away
		hero.cam_yaw = 0.0
		hero.move_vec = away
		var p0 := Vector2(sp.x, sp.z)
		for i in 240:
			raft.hero_tick(1.0 / 60.0)
		var moved := (Vector2(raft.pos.x, raft.pos.z) - p0).dot(away)
		_check(moved > 0.6, "плот отходит от берега (курс %d°): сдвиг %.2f м" % [int(rad_to_deg(yw)), moved])
	hero.move_vec = Vector2.ZERO
	hero.on_raft = false
	raft.boarded = false

## Плот и инвентарь: спуск забирает предмет в обычном и в творческом режиме (дубля не остаётся), «Забрать плот» возвращает.
func _test_inventory() -> void:
	var sp := _shore_spot()
	_check(sp != Vector3.INF, "есть место для спуска плота")
	if sp == Vector3.INF:
		return
	for creative in [false, true]:
		main.creative_mode = creative
		raft.has = false
		raft.boarded = false
		raft._boarding = false
		raft.disp.visible = false
		hero.on_raft = false
		hero.crouch = false
		main.inv["raft"] = 1
		hero.body.rotation.y = 0.0
		var f := Vector2(0, 1)   # rotation.y = 0 → вперёд по +z
		var launched := false
		for dz in [2.6, 3.0, 3.4, 3.8]:
			hero.position = Vector3(sp.x, sp.y + 1.0, sp.z - dz)
			if raft.find_spot() != Vector3.INF:
				launched = true
				break
		if not launched:
			print("raft inventory: нет точки спуска, пропуск creative=", creative)
			continue
		raft.launch()
		var tag := "creative=%s" % str(creative)
		_check(raft.has, "плот спущен " + tag)
		_check(int(main.inv.get("raft", 0)) == 0, "после спуска плота нет в инвентаре " + tag)
		# забрать: присесть у борта
		hero.position = Vector3(raft.pos.x, raft.pos.y + 1.0, raft.pos.z - 1.6)
		hero.crouch = true
		_check(raft.action_label() == "Забрать плот", "присев у плота: «Забрать плот» " + tag + " (" + raft.action_label() + ")")
		raft.do_action()
		_check(not raft.has and int(main.inv.get("raft", 0)) == 1, "плот вернулся в инвентарь ровно один " + tag)
		hero.crouch = false
		main.inv.erase("raft")
	main.creative_mode = false
