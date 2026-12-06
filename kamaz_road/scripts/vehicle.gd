extends Node3D
## КамАЗ-5350 (6×6, 11,5 т) на асфальте и в грязи.
## Подвеска: 6 пружин + демпферы, 3 степени свободы кузова (подъём, тангаж, крен). Трансмиссия — drivetrain.gd.
## Колёса идут по рельефу (с колеёй), задние по колее передних. Грязь: μ падает, сопротивление качению растёт
## пропорционально той колее, которую колесу ещё надо продавить; буксование углубляет колею.
##
## Мир (world) должен уметь: ground_h(x,z), ground_n(x,z), mud_at(x,z), rut_at(x,z), stamp_rut(x,z,r,depth).

const MODEL = preload("res://scripts/kamaz_model.gd")
const DRIVETRAIN = preload("res://scripts/drivetrain.gd")
const SND = preload("res://scripts/kamaz_sound.gd")

const MASS := 11500.0
const G := 9.81
const R := 0.597
const AXLE_Z := [-2.31, 0.96, 2.27]
const TRACK := 0.93
const Z_CG := 0.307                    # центр тяжести по Z: центроид осей → нагрузка поровну
const H_CG := 1.45
const WB := 3.925
const I_PITCH := 95000.0
const I_ROLL := 21000.0
const K_SPR := 157000.0
const C_SPR := 15000.0
const L0 := 0.12
const TRAVEL_UP := 0.20
const N_STATIC := MASS * G / 6.0
const DELTA_MAX := 0.52
const FUEL_MAX := 200.0

var world
var drive = DRIVETRAIN.new()
var car: Node3D            # корень модели (рыскание)
var chassis: Node3D        # кузов + двери (качается)
var wheels: Array = []     # 6 узлов
var _wx := PackedFloat64Array()
var rig := false
var driving := false
var fuel := FUEL_MAX
var speed := 0.0           # вдоль кузова, м/с (вперёд +)
var v_lat := 0.0
var yaw := 0.0
var yaw_rate := 0.0
var yc := 0.0              # высота начала координат кузова
var vy := 0.0
var pitch := 0.0
var roll := 0.0
var pitch_v := 0.0
var roll_v := 0.0
var steer_c := 0.0
var reverse := false
var diff_lock := false
var stuck := false
var snow_k := 0.0          # для звука: «тяжёлый грунт»
var lights_on := false
var _in_gas := 0.0
var _in_brake := 0.0
var _steer_in := 0.0
var _a_long := 0.0
var _a_lat := 0.0
var _door := [0.0, 0.0]
var _slip := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _fz := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _gh := PackedFloat64Array([0, 0, 0, 0, 0, 0])      # высота земли под колёсами
var _gh_prev := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _mud := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _spin := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _wspd := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _sink := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _primed := false
var _snd: Node
var _prev_speed := 0.0
var odometer := 0.0
var dbg_fres := 0.0
var dbg_freq := 0.0
var rpm: float:
	get: return drive.rpm
var gear: int:
	get: return drive.gear

func wheel_local(i: int) -> Vector2:
	return Vector2(-TRACK if i % 2 == 0 else TRACK, AXLE_Z[i / 2])

func setup(w, at: Vector3, face: float) -> void:
	world = w
	car = Node3D.new()
	add_child(car)
	var model := MODEL.build()
	rig = model != null
	chassis = Node3D.new()
	chassis.name = "chassis"
	car.add_child(chassis)
	if rig:
		for n in ["body", "door_l", "door_r"]:
			var nd := model.get_node_or_null(n)
			if nd != null:
				model.remove_child(nd)
				chassis.add_child(nd)
		for n in ["wheel_l0", "wheel_r0", "wheel_l1", "wheel_r1", "wheel_l2", "wheel_r2"]:
			var nd := model.get_node_or_null(n)
			model.remove_child(nd)
			car.add_child(nd)
			wheels.append(nd)
			_wx.append(nd.position.x)
		for n in ["fender_wheel_l0", "fender_wheel_r0"]:
			var nd := model.get_node_or_null(n)
			if nd != null:
				model.remove_child(nd)
				chassis.add_child(nd)
		model.queue_free()
	yaw = face
	position = Vector3(at.x, 0.0, at.z)
	yc = world.ground_h(at.x, at.z)
	drive.reset(2)
	_settle()
	_snd = SND.new()
	add_child(_snd)

func _settle() -> void:
	# выставить кузов на пружинах без дрожи
	for k in 120:
		_suspension(1.0 / 60.0, true)
	vy = 0.0
	pitch_v = 0.0
	roll_v = 0.0
	_apply()

func _wheel_world(i: int) -> Vector2:
	var l := wheel_local(i)
	var s := sin(yaw)
	var c := cos(yaw)
	# локальная ось -Z вперёд; поворот на yaw вокруг Y
	return Vector2(position.x + l.x * c + l.y * s, position.z - l.x * s + l.y * c)

func _suspension(dt: float, quiet := false) -> float:
	var sum_f := 0.0
	var tp := 0.0
	var tr := 0.0
	var sp := sin(pitch)
	var sr := sin(roll)
	for i in 6:
		var wp := _wheel_world(i)
		var g: float = world.ground_h(wp.x, wp.y)
		_gh[i] = g
		if not _primed:
			_gh_prev[i] = g
		var l := wheel_local(i)
		var zr: float = l.y - Z_CG
		var c: float = L0 + g - yc + zr * sp - l.x * sr
		var cdot: float = ((g - _gh_prev[i]) / dt) - vy + zr * cos(pitch) * pitch_v - l.x * cos(roll) * roll_v
		_gh_prev[i] = g
		var f := 0.0
		if c > 0.0:
			f = K_SPR * c + C_SPR * cdot
			if c > L0 + TRAVEL_UP:
				f += 6.0 * K_SPR * (c - (L0 + TRAVEL_UP))
			f = clampf(f, 0.0, 190000.0)
		_fz[i] = f
		sum_f += f
		tp += -zr * f
		tr += l.x * f
	_primed = true
	vy += (sum_f / MASS - G) * dt
	pitch_v += (tp / I_PITCH) * dt
	roll_v += (tr / I_ROLL) * dt
	if not quiet:
		pitch_v += (MASS * _a_long * H_CG / I_PITCH) * dt
		roll_v += (-MASS * _a_lat * H_CG / I_ROLL) * dt
	# вязкость самого кузова (резина/втулки) — гасит остаточную качку
	pitch_v *= exp(-0.35 * dt)
	roll_v *= exp(-0.35 * dt)
	yc += vy * dt
	pitch += pitch_v * dt
	roll += roll_v * dt
	pitch = clampf(pitch, -0.35, 0.35)
	roll = clampf(roll, -0.45, 0.45)
	return sum_f

func set_input(gas: float, brake: float, steer: float) -> void:
	_in_gas = clampf(gas, 0.0, 1.0)
	_in_brake = clampf(brake, 0.0, 1.0)
	_steer_in = clampf(steer, -1.0, 1.0)

## Ручной выбор направления (пока стоим).
func set_reverse(r: bool) -> void:
	if absf(speed) < 0.6:
		reverse = r

func _physics_process(dt: float) -> void:
	step(dt)

func step(dt: float) -> void:
	var dir := -1.0 if reverse else 1.0
	var gas := _in_gas if (driving and fuel > 0.0) else 0.0
	# ---------------- руль: плавный ход, на скорости угол меньше
	var dmax: float = DELTA_MAX / (1.0 + pow(absf(speed) / 9.0, 2.0))
	var steer_to := -_steer_in * dmax          # вправо (+вход) → отрицательный угол (влево +)
	steer_c = move_toward(steer_c, steer_to, 0.9 * dt)
	var sum_f := _suspension(dt)
	# ---------------- сцепление и сопротивление
	var n_g: Vector3 = world.ground_n(position.x, position.z)
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var cap_sum := 0.0
	var cap_min := 1e9
	var roll_f := 0.0
	var mud_avg := 0.0
	var caps := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	for i in 6:
		var wp := _wheel_world(i)
		var m: float = world.mud_at(wp.x, wp.y)
		_mud[i] = m
		var mu := lerpf(0.82, 0.56, m)
		var load_i: float = maxf(0.5 * _fz[i] + 0.5 * sum_f / 6.0, 0.3 * N_STATIC)   # балансиры тележки выравнивают нагрузку
		caps[i] = mu * load_i
		cap_sum += caps[i]
		cap_min = minf(cap_min, caps[i])
		var cur: float = world.rut_at(wp.x, wp.y)
		var target: float = m * (0.035 + 0.115 * clampf(_fz[i] / (1.6 * N_STATIC), 0.0, 1.0))
		var to_press := maxf(0.0, target - cur)
		_sink[i] = cur
		var crr := 0.016 + 0.04 * m + 0.5 * to_press + 0.12 * cur * m
		roll_f += crr * _fz[i]
		mud_avg += m / 6.0
	snow_k = mud_avg
	roll_f += 0.10 * absf(steer_c) * N_STATIC * 6.0 * clampf(absf(speed) / 6.0, 0.0, 1.0)
	var f_slope := MASS * G * n_g.y * n_g.dot(fwd)
	var f_aero := 3.3 * speed * absf(speed)
	var slope_res := maxf(0.0, -f_slope * dir)
	var f_res_est := roll_f + slope_res + absf(f_aero)
	var f_req := drive.step(dt, absf(speed), gas, f_res_est, _in_brake, reverse)
	dbg_fres = f_res_est
	dbg_freq = f_req
	if reverse and absf(speed) > 2.8:
		f_req = 0.0
	# автоблокировка дифференциала в грязи / при пробуксовке
	var any_slip := false
	for i in 6:
		if _slip[i] > 0.95:
			any_slip = true
	diff_lock = mud_avg > 0.3 or any_slip or stuck
	var f_drive := 0.0
	var wheel_slip := 0.0
	for i in 6:
		var fi := 0.0
		if diff_lock:
			fi = caps[i] * minf(1.0, f_req / maxf(cap_sum, 1.0))
			_slip[i] = f_req / maxf(cap_sum, 1.0)
		else:
			var lim := minf(caps[i], cap_min * 2.0)
			fi = minf(f_req / 6.0, lim)
			_slip[i] = (f_req / 6.0) / maxf(lim, 1.0)
		f_drive += fi
		wheel_slip = maxf(wheel_slip, _slip[i])
	var f_brake := _in_brake * minf(cap_sum * 0.9, 95000.0)
	var f_eb := drive.engine_brake(absf(speed), gas, reverse)
	var pushing := f_drive * dir + f_slope - f_aero
	stuck = absf(speed) < 0.4 and gas > 0.3 and (wheel_slip > 1.15 or absf(f_drive) <= (roll_f + slope_res) * 1.02)
	_prev_speed = speed
	if absf(speed) < 0.08:
		var res := roll_f * 1.05 + f_brake
		if absf(pushing) <= res:
			speed = 0.0
		else:
			speed += (pushing - signf(pushing) * res) / MASS * dt
	else:
		var sg := signf(speed)
		var drag := roll_f + f_brake + f_eb
		var ds := (pushing - sg * drag) / MASS * dt
		var ns := speed + ds
		if signf(ns) != sg and absf(speed) < 0.6:
			ns = 0.0
		speed = ns
	speed = clampf(speed, -4.0, 30.0)
	# колея: штампуем за задней кромкой пятна контакта (иначе колесо мгновенно проваливается в только что созданную яму)
	var dig := clampf(wheel_slip - 0.9, 0.0, 1.5)
	var back := -signf(speed) * 0.42
	for i in 6:
		if _mud[i] > 0.05:
			var wp := _wheel_world(i) + Vector2(fwd.x, fwd.z) * back
			var target: float = _mud[i] * (0.035 + 0.115 * clampf(_fz[i] / (1.6 * N_STATIC), 0.0, 1.0))
			world.stamp_rut(wp.x, wp.y, 0.30, minf(target + dig * 0.08 * _mud[i], 0.28), dt)
	# ---------------- поворот: Аккерман + предел по поперечному сцеплению
	var mu_lat := lerpf(0.78, 0.40, mud_avg)
	var yr_t := speed * tan(steer_c) / WB
	var yr_max := mu_lat * G / maxf(absf(speed), 1.0)
	yr_t = clampf(yr_t, -yr_max, yr_max)
	yaw_rate = lerpf(yaw_rate, yr_t, 1.0 - exp(-7.0 * dt))
	yaw += yaw_rate * dt
	# боковой снос на косогоре (если μ не удерживает)
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var side_s := n_g.dot(right)
	var slide_a: float = G * side_s
	var hold: float = mu_lat * G * n_g.y
	if absf(slide_a) > hold:
		v_lat += (slide_a - signf(slide_a) * hold) * dt
	else:
		v_lat *= exp(-5.0 * dt)
	v_lat = clampf(v_lat, -3.0, 3.0)
	# ---------------- перенос
	position.x += (fwd.x * speed + right.x * v_lat) * dt
	position.z += (fwd.z * speed + right.z * v_lat) * dt
	odometer += absf(speed) * dt
	_a_long = (speed - _prev_speed) / dt
	_a_lat = speed * yaw_rate
	# расход топлива
	if driving:
		fuel = maxf(0.0, fuel - (0.004 + 0.016 * drive.last_thr * drive.rpm / 2600.0) * dt)
	# колёса: скорость вращения и проворот
	for i in 6:
		_wspd[i] = speed / R
		_spin[i] += _wspd[i] * dt * (1.0 + clampf(_slip[i] - 0.9, 0.0, 1.0) * 0.8 * signf(speed + 0.001) * (1.0 if f_req > 0 else 0.0))
	_apply()
	if _snd != null:
		_snd.update(self, dt)

func _apply() -> void:
	position.y = 0.0
	car.rotation = Vector3(0, yaw, 0)
	car.position = Vector3(0, 0, 0)
	# кузов: качание вокруг оси через центр тяжести
	var pivot := Vector3(0, H_CG, Z_CG)
	var bas := Basis.from_euler(Vector3(pitch, 0, roll), EULER_ORDER_YXZ)
	chassis.transform = Transform3D(bas, Vector3(0, yc, 0) + pivot - bas * pivot)
	for i in 6:
		if i >= wheels.size():
			break
		var l := wheel_local(i)
		var w: Node3D = wheels[i]
		var cy: float = _gh[i] + R
		w.position = Vector3(_wx[i], cy, l.y)
		var st := steer_c if i < 2 else 0.0
		# внутреннее колесо круче (Аккерман)
		if i < 2 and absf(steer_c) > 0.001:
			var inner := (steer_c > 0.0) == (i == 0)
			st = atan(tan(absf(steer_c)) * (1.0 + (0.28 if inner else -0.22))) * signf(steer_c)
		w.rotation = Vector3(0, st, 0)
		var sp := w.get_node_or_null("spin")
		if sp != null:
			sp.rotation.x = -_spin[i]
