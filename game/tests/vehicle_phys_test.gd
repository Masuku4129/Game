extends SceneTree
## Физика КамАЗа без кадров: прямой вызов _step(1/60). Проверяет подвеску, 1-ю/2-ю передачи, снег, дифференциал, руль, двери, следы.
var fails := 0
var _home := Vector3.ZERO
class SnowStub:
	var depth := 0.0
	var ruts := 0
	func snow_depth(_x: float, _z: float) -> float:
		return depth
	func drag_groove(_a, _b, _c, _d, _e, _f = 1.0) -> void:
		ruts += 1
	func add_wear(_a, _b, _c, _d, _e = 1.0) -> void:
		pass
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run_steps(v, n: int, gas: float, brake: float, steer: float) -> void:
	v.driving = true
	for i in n:
		v._in_gas = gas
		v._in_brake = brake
		v._steer_in = steer
		v._step(1.0 / 60.0)
func _flat(m, v) -> void:
	# ровный участок 60 × 6 м: перепад высот минимальный, без препятствий и воды
	var best := Vector3.ZERO
	var by := 1e9
	var c0: Vector3 = v.position
	for ix in range(-20, 21):
		for iz in range(-20, 21):
			var p: Vector3 = c0 + Vector3(ix * 10.0, 0, iz * 10.0)
			var mn := 1e9
			var mx := -1e9
			var ok := true
			for k in range(0, 13):
				for sx in [-3.0, 0.0, 3.0]:
					var q := p + Vector3(sx, 0, -5.0 * k)
					var h: float = m.ground_at(q.x, q.z)
					mn = minf(mn, h)
					mx = maxf(mx, h)
					if h < m.WATER_Y + 1.0:
						ok = false
				if m.blocked(p.x, p.z - 5.0 * k, 2.2, m.ground_at(p.x, p.z - 5.0 * k)):
					ok = false
			if ok and mx - mn < by:
				by = mx - mn
				best = p
	v.position = best
	v.yaw = 0.0
	print("ровное место: перепад %.2f м, seed %s, pos %s" % [by, str(m.map_seed), str(best)])
func _fresh(v, gear: int, snow: float, stub) -> void:
	v.reverse = false
	v.gear = gear
	v.diff_lock = false
	v.fuel = v.FUEL_MAX
	v.driving = false
	stub.depth = snow
	v.speed = 0.0
	v.steer_c = 0.0
	v.position = _home
	v.yaw = 0.0
	v._settle()
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	var v = m.vehicle
	_ok(v.rig, "модель kmz загружена (колёса/двери)")
	var real_feet = m.feet
	var stub := SnowStub.new()
	m.feet = stub
	_flat(m, v)
	_home = v.position
	# 1. стоит на подвеске
	_fresh(v, 1, 0.0, stub)
	var sum_f := 0.0
	for i in 6:
		sum_f += v._fz[i]
	_ok(absf(sum_f - v.MASS * v.G) < v.MASS * v.G * 0.12, "нагрузка на подвески ≈ вес: %.0f кН" % (sum_f / 1000.0))
	_ok(absf(v.pitch) < 0.08 and absf(v.roll) < 0.08, "стоит почти ровно: тангаж %.3f крен %.3f" % [v.pitch, v.roll])
	# 2. передачи на чистой земле
	_fresh(v, 2, 0.0, stub)
	_run_steps(v, 600, 1.0, 0.0, 0.0)
	var v2: float = v.speed
	_fresh(v, 1, 0.0, stub)
	_run_steps(v, 600, 1.0, 0.0, 0.0)
	var v1: float = v.speed
	print("предел скорости: 1-я %.1f м/с, 2-я %.1f м/с" % [v1, v2])
	_ok(v2 > v1 * 1.5 and v1 > 2.0, "2-я быстрее 1-й: %.1f > %.1f" % [v2, v1])
	# разгон: 1-я с места быстрее набирает 2 м/с
	var t1 := 0
	_fresh(v, 1, 0.0, stub)
	for i in 900:
		_run_steps(v, 1, 1.0, 0.0, 0.0)
		if v.speed > 2.0:
			t1 = i
			break
	var t2 := 0
	_fresh(v, 2, 0.0, stub)
	for i in 900:
		_run_steps(v, 1, 1.0, 0.0, 0.0)
		if v.speed > 2.0:
			t2 = i
			break
	print("до 2 м/с: 1-я %d кадров, 2-я %d кадров" % [t1, t2])
	_ok(t1 > 0 and (t2 == 0 or t1 < t2), "1-я разгоняется бодрее 2-й")
	# 3. снег 0,3 м
	_fresh(v, 1, 0.3, stub)
	var p0: Vector3 = v.position
	_run_steps(v, 480, 1.0, 0.0, 0.0)
	var d1: float = v.position.distance_to(p0)
	_fresh(v, 2, 0.3, stub)
	p0 = v.position
	_run_steps(v, 480, 1.0, 0.0, 0.0)
	var d2: float = v.position.distance_to(p0)
	print("снег 0.3 м за 8 с: 1-я %.1f м, 2-я %.1f м" % [d1, d2])
	_ok(d1 > 6.0, "по снегу 0,3 м едет на 1-й: %.1f м" % d1)
	_ok(d1 > d2 * 0.7, "в снегу 1-я не хуже 2-й")
	_ok(stub.ruts > 0, "оставляет следы колёс")
	# 4. глубокий снег 0,9 м — садимся
	_fresh(v, 1, 0.9, stub)
	p0 = v.position
	_run_steps(v, 600, 1.0, 0.0, 0.0)
	var d3: float = v.position.distance_to(p0)
	print("снег 0.9 м за 10 с: %.1f м, зарылись на %.2f м" % [d3, v.extra_sink])
	_ok(d3 < 8.0 and v.speed < 1.0, "в 0,9 м снега не проехать: %.1f м" % d3)
	# 5. тормоз: клевок носом
	_fresh(v, 2, 0.0, stub)
	_run_steps(v, 400, 1.0, 0.0, 0.0)
	var pmax := 0.0
	for i in 90:
		_run_steps(v, 1, 0.0, 1.0, 0.0)
		pmax = minf(pmax, v.pitch)
	_ok(pmax < -0.003, "при торможении кузов клюёт носом: тангаж %.4f" % pmax)
	# 6. поворот: крен наружу, наружное колесо быстрее, внутреннее руль круче
	_fresh(v, 2, 0.0, stub)
	_run_steps(v, 300, 1.0, 0.0, 0.0)
	_run_steps(v, 120, 0.6, 0.0, 1.0)     # руль вправо
	var wl: float = v._wspd[4]            # левое заднее (внешнее при правом повороте)
	var wr: float = v._wspd[5]
	print("поворот вправо: колёса зад. л/пр %.2f / %.2f рад/с, руль л/пр %.3f / %.3f, крен %.4f, yaw_rate %.3f" % [wl, wr, v._steer_w[0], v._steer_w[1], v.roll, v.yaw_rate])
	_ok(wl > wr, "дифференциал: внешнее колесо вращается быстрее")
	_ok(absf(v._steer_w[1]) > absf(v._steer_w[0]) and v._steer_w[1] < 0.0, "Аккерман: внутреннее (правое) колесо поворачивается сильнее")
	_ok(v.yaw_rate < -0.05, "поворачивает вправо")
	_ok(v.roll > 0.001, "при повороте вправо кузов кренится влево, наружу: крен %.4f" % v.roll)
	# 7. блокировка дифференциала помогает на разной лёд/снег — проверяем буксование
	_fresh(v, 1, 0.5, stub)
	v.diff_lock = true
	p0 = v.position
	_run_steps(v, 480, 1.0, 0.0, 0.0)
	var dl: float = v.position.distance_to(p0)
	_fresh(v, 1, 0.5, stub)
	v.diff_lock = false
	p0 = v.position
	_run_steps(v, 480, 1.0, 0.0, 0.0)
	var dn: float = v.position.distance_to(p0)
	print("снег 0.5 м: блок %.1f м, открытый %.1f м" % [dl, dn])
	_ok(dl >= dn * 0.95, "блокировка не хуже открытого диффа")
	# 8. двери
	m.feet = real_feet
	_fresh(v, 1, 0.0, stub)
	v.broken = false
	v.missing = []
	m.hero.position = v.position + Vector3(3.0, 0.0, 0.0)
	m.hero.do_action()
	for i in 25:
		await process_frame
	var d_open: float = absf(v._door[0])
	_ok(d_open > 0.05, "дверь открывается: %.2f" % d_open)   # посадка может успеть завершиться за 25 кадров — это не ошибка
	for i in 60:
		await process_frame
	_ok(v.driving, "сели")
	for i in 160:
		await process_frame
	_ok(v._door[0] < 0.05, "дверь закрылась после посадки: %.2f" % v._door[0])
	# 9. откапывание: яма убрана, сцепление подбавлено, во время работы машина стоит
	v.extra_sink = 0.3
	v.speed = 0.0
	v.dig_out()
	for i in 360:
		v._step(1.0 / 60.0, false)
	_ok(v.extra_sink < 0.01 and v._grip_t > 0.0, "откопали: яма %.2f, ветки %.1f" % [v.extra_sink, v._grip_t])
	m.hero.do_action()
	_ok(not v.driving, "вышли")
	print("итого провалов: ", fails)
	quit()
