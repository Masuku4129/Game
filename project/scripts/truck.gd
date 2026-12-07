class_name Truck
extends RigidBody3D
## КамАЗ-5350 (6×6, дизель 740.31-240): собственная модель «шасси + 6 пружинных колёс + шины с проскальзыванием + двигатель + КПП».
## Земля — аналитическая (Terrain.H), поэтому колёса не зависят от коллизий рельефа; препятствия (деревья) — обычные тела.
## Полуавтомат: педали газ/тормоз, руль, КПП вверх/вниз; сцепление автоматическое (трогание, переключение с разрывом момента).

const R_W := 0.612                 # радиус колеса, м
const MASS := 8500.0
const E_FREE := 0.329              # свободная длина хода подвески (до сжатия), м
const E_MAX := 0.40                # колесо «висит»
const E_REST := 0.203
const TOP_Y := 0.80                # верхняя точка хода (в системе кузова)
const K_SPR := 110000.0            # Н/м на колесо
const C_COMP := 8700.0
const C_REB := 12500.0
const IW := 32.0                   # момент инерции колеса, кг·м²
const IE := 3.5                    # маховик+двигатель, кг·м²
const FINAL := 7.22                # главная пара
const ETA := 0.88
const IDLE := 700.0
const RPM_MAX := 2500.0
const GEARS := [-7.38, 0.0, 7.82, 4.03, 2.50, 1.53, 1.00, 0.815]   # R, N, 1..6 (КПП-141 с выбранными ступенями)
const GEAR_NAMES := ["R", "N", "1", "2", "3", "4", "5", "6"]
const WHEELS := [
	[-0.927, -2.31, true], [0.934, -2.31, true], [-0.928, 0.9625, false], [0.917, 0.9625, false], [-0.943, 2.2715, false], [0.937, 2.2715, false],
]
const KX := 7.0
const KY := 6.0

# ---- ввод
var in_steer := 0.0                # -1..1 (вправо +)
var in_gas := 0.0
var in_brake := 0.0
var enabled := false               # игрок за рулём
# ---- состояние (для звука/интерфейса; имена совпадают с kamaz_sound.gd)
var driving := false
var fuel := 1.0
var rpm := 700.0
var speed := 0.0                   # м/с, со знаком вдоль кузова
var gear := 1                      # для звука: 1 — низшие, 2 — высшие
var reverse := false
var snow_k := 0.0
var stuck := false
var _in_gas := 0.0
var _in_brake := 0.0
var _slip := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _a_long := 0.0
var _a_lat := 0.0
var vy := 0.0
var pitch_v := 0.0
var roll_v := 0.0
var _door := [0.0, 0.0]
# ---- внутреннее
var gi := 1                        # индекс в GEARS (1 = N)
var _shift_t := -1.0               # >=0: идёт переключение
var _shift_to := 1
var _shift_done := false
var _clutch := 1.0
var rpm_vis := 700.0
var omega := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var ext := [E_REST, E_REST, E_REST, E_REST, E_REST, E_REST]
var steer := 0.0
var surf_under := [0, 0, 0, 0, 0, 0]
var grounded := 0
var _stuck_t := 0.0
var _flip_t := 0.0
var _prev_v := Vector3.ZERO
var model: Node3D
var _wheel_nodes: Array = []
var _spin := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var shift_log: Array = []          # для тестов: [время, из, в]
var _clock := 0.0
var dbg := {}
var drive_k := 1.0                 # множитель момента (для тестов)

func _init() -> void:
	mass = MASS
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 1.15, 0.3)
	inertia = Vector3(48000.0, 46000.0, 12000.0)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.5
	can_sleep = false
	continuous_cd = true
	custom_integrator = false
	var low := CollisionShape3D.new()
	var b1 := BoxShape3D.new()
	b1.size = Vector3(2.4, 1.3, 7.6)
	low.shape = b1
	low.position = Vector3(0, 1.0, 0.0)
	add_child(low)
	var cab := CollisionShape3D.new()
	var b2 := BoxShape3D.new()
	b2.size = Vector3(2.3, 1.7, 2.1)
	cab.shape = b2
	cab.position = Vector3(0, 2.45, -2.75)
	add_child(cab)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.3
	pm.bounce = 0.0
	physics_material_override = pm

func attach_model(m: Node3D) -> void:
	model = m
	add_child(m)
	_wheel_nodes.clear()
	for n in ["wheel_l0", "wheel_r0", "wheel_l1", "wheel_r1", "wheel_l2", "wheel_r2"]:
		_wheel_nodes.append(m.get_node_or_null(n))

func place(x: float, z: float, yaw: float) -> void:
	var y := Terrain.H(x, z) + 0.04
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y, z))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for i in 6:
		omega[i] = 0.0
		ext[i] = E_REST

# ------------------------------------------------------------------ двигатель
static func t_full(r: float) -> float:
	# внешняя скоростная характеристика, Н·м (740.31-240: макс. ~880 при 1200–1500)
	const P := [[500.0, 420.0], [800.0, 700.0], [1000.0, 810.0], [1250.0, 880.0], [1500.0, 870.0], [1800.0, 830.0], [2000.0, 790.0], [2200.0, 740.0], [2350.0, 520.0], [2500.0, 120.0], [2600.0, 0.0]]
	if r <= P[0][0]:
		return P[0][1]
	for i in P.size() - 1:
		if r <= P[i + 1][0]:
			var t: float = (r - P[i][0]) / (P[i + 1][0] - P[i][0])
			return lerpf(P[i][1], P[i + 1][1], t)
	return 0.0

static func t_fric(r: float) -> float:
	return 70.0 + 0.085 * r

## Обороты маховика меняются не мгновенно: до ~1300 об/мин/с вверх, ~1700 вниз, с плавным подходом к цели
func _slew(cur: float, target: float, dt: float) -> float:
	var d := target - cur
	var mx := (1300.0 if d > 0.0 else 1700.0) * dt
	var step := clampf(d * (1.0 - exp(-10.0 * dt)), -mx, mx)
	return cur + step

func total_ratio() -> float:
	return GEARS[gi] * FINAL

# ------------------------------------------------------------------ переключение
func shift_up() -> void:
	_request(gi + 1)

func shift_down() -> void:
	_request(gi - 1)

func _request(to: int) -> void:
	if to < 0 or to >= GEARS.size() or _shift_t >= 0.0:
		return
	var v := absf(speed)
	if to == 0 and v > 1.5:
		return                                   # на ходу заднюю не включить
	if gi == 0 and to == 1:
		pass
	if to > 1 and gi > 1 and to < gi:
		# понижающая: не допускаем «перекрут»
		var w := v / R_W
		if absf(GEARS[to] * FINAL) * w * 9.549 > 2450.0:
			return
	_shift_to = to
	_shift_t = 0.0
	_shift_done = false

func gear_name() -> String:
	return GEAR_NAMES[gi]

# ------------------------------------------------------------------ физика
func _integrate_forces(s: PhysicsDirectBodyState3D) -> void:
	var dt := s.step
	_clock += dt
	var xf := s.transform
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var com := xf * center_of_mass
	var lv := s.linear_velocity
	var av := s.angular_velocity
	# --- руль: скорость-зависимый предел
	var sp := lv.dot(fwd)
	speed = sp
	var smax := lerpf(0.52, 0.11, clampf(absf(sp) / 18.0, 0.0, 1.0))
	var st_t := in_steer * smax
	steer = move_toward(steer, st_t, dt * (1.6 + 0.8 * (1.0 - absf(sp) / 20.0)))
	var thr := clampf(in_gas, 0.0, 1.0) if (enabled and fuel > 0.0) else 0.0
	var brk := clampf(in_brake, 0.0, 1.0) if enabled else 0.0
	_in_gas = thr
	_in_brake = brk
	driving = enabled
	# --- КПП: переключение с разрывом момента
	var c_target := 1.0
	if _shift_t >= 0.0:
		_shift_t += dt
		if not _shift_done and _shift_t >= 0.14:
			shift_log.append([_clock, gi, _shift_to])
			gi = _shift_to
			_shift_done = true
		c_target = 0.0
		if _shift_t >= 0.34:
			_shift_t = -1.0
			_clutch = 0.0
	if _shift_t < 0.0:
		_clutch = minf(_clutch + dt / 0.28, 1.0)
	else:
		_clutch = 0.0
	var ratio := total_ratio()
	var in_gear := gi != 1
	# --- обороты «на входе» (если сцепление замкнуто)
	var wsum := 0.0
	for i in 6:
		wsum += omega[i]
	var wmean: float = wsum / 6.0
	var rpm_in := absf(ratio) * absf(wmean) * 9.549 if (in_gear and signf(wmean) * signf(ratio) >= 0.0) else 0.0
	# --- момент двигателя
	var rpm_eff := rpm_in
	var tw_total := 0.0
	var engaged := in_gear and _shift_t < 0.0
	if engaged:
		var slip_rpm := IDLE + (950.0 * thr + 100.0) * (1.0 - smoothstep(1.2, 4.5, absf(sp)))
		if rpm_in < slip_rpm:
			rpm_eff = slip_rpm                      # сцепление пробуксовывает при трогании / двигатель не глохнет
		var tq := thr * t_full(rpm_eff) * drive_k
		if rpm_eff > 2300.0:
			tq *= clampf((2560.0 - rpm_eff) / 260.0, 0.0, 1.0)
		var tf := t_fric(rpm_in)
		if thr < 0.05:
			if rpm_in < 750.0:
				tq = 130.0 * (1.0 - rpm_in / 750.0)          # регулятор холостого: «ползёт» на 1-й
			elif rpm_in > 900.0:
				tq = -tf * clampf((rpm_in - 900.0) / 500.0, 0.0, 1.0)   # торможение двигателем
		else:
			tq -= tf * (1.0 - thr) * 0.3
		tq *= _clutch
		if rpm_in > 2530.0 and tq > 0.0:
			tq = 0.0
		tw_total = tq * ratio * ETA
	# отображаемые обороты
	var target_rpm := rpm_vis
	if engaged:
		target_rpm = rpm_eff
		rpm_vis = _slew(rpm_vis, clampf(target_rpm, IDLE, RPM_MAX + 80.0), dt)
	elif in_gear:
		# идёт переключение: плавно к оборотам новой передачи (без «перегазовки»)
		var rn := absf(GEARS[_shift_to if _shift_done else gi] * FINAL) * absf(sp) / R_W * 9.549
		rpm_vis = _slew(rpm_vis, clampf(maxf(rn, IDLE), IDLE, RPM_MAX), dt)
	else:
		var free_t := IDLE + thr * (2300.0 - IDLE)
		rpm_vis = _slew(rpm_vis, free_t, dt)
	rpm = rpm_vis
	reverse = GEARS[gi] < 0.0
	gear = 1 if gi <= 3 else 2

	# --- колёса
	var Ns := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var cps: Array = []
	var fx_eff := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var sumN := 0.0
	grounded = 0
	var data: Array = []
	for i in 6:
		var wp: Array = WHEELS[i]
		var local_top := Vector3(wp[0], TOP_Y, wp[1])
		var T := xf * local_top
		# расстояние до земли вдоль «вниз» кузова (2 итерации)
		var d := maxf((T.y - Terrain.H(T.x, T.z)) / maxf(up.y, 0.3), 0.0)
		for _k in 2:
			var px := T.x - up.x * d
			var pz := T.z - up.z * d
			d = maxf((T.y - Terrain.H(px, pz)) / maxf(up.y, 0.3), 0.0)
		var contact := T - up * d
		var e := d - R_W
		var e_prev: float = ext[i]
		var comp := E_FREE - e
		var N := 0.0
		if e < E_MAX:
			var cr := clampf((e_prev - e) / dt, -3.0, 3.0)
			var Fs := K_SPR * comp
			if e < 0.0:
				Fs += 400000.0 * (-e)                     # ограничитель хода
			var Fd := (C_COMP if cr > 0.0 else C_REB) * cr
			N = maxf(Fs + Fd, 0.0)
			grounded += 1
		ext[i] = minf(maxf(e, -0.05), E_MAX + 0.1)
		Ns[i] = N
		sumN += N
		cps.append(contact)
		data.append(e)
	var f_total := Vector3.ZERO
	var tq_total := Vector3.ZERO
	var slip_a := 0.0
	for i in 6:
		var N: float = Ns[i]
		var contact: Vector3 = cps[i]
		var r_arm := contact - com
		var vc := lv + av.cross(r_arm)
		var n := Terrain.normal(contact.x, contact.z)
		n = (n + up * 0.5).normalized()
		var fw := fwd
		if WHEELS[i][2]:
			fw = fwd.rotated(up, -steer)
		var f := (fw - n * fw.dot(n)).normalized()
		var rt := f.cross(n)
		var vl := vc.dot(f)
		var vt := vc.dot(rt)
		var sf := Terrain.surface(contact.x, contact.z)
		surf_under[i] = sf
		var mu: float = Terrain.MU[sf]
		var rr: float = Terrain.RR[sf]
		var w: float = omega[i]
		var den := maxf(absf(vl), 2.5)
		var kap := (R_W * w - vl) / den
		var ay := vt / den
		var Fx := 0.0
		var Fy := 0.0
		var G := 0.0
		if N > 0.0:
			var ux := kap * KX
			var uy := ay * KY
			var m := sqrt(ux * ux + uy * uy)
			if m > 1e-5:
				var fm := tanh(1.5 * m) * (1.0 - 0.12 * smoothstep(1.0, 3.0, m))
				Fx = mu * N * fm * ux / m
				Fy = -mu * N * fm * uy / m
				var ux2 := (kap + 0.02) * KX
				var m2 := sqrt(ux2 * ux2 + uy * uy)
				var fm2 := tanh(1.5 * m2) * (1.0 - 0.12 * smoothstep(1.0, 3.0, m2))
				G = maxf((mu * N * fm2 * ux2 / m2 - Fx) / 0.02, 0.0) * R_W / den
			Fx -= rr * N * tanh(vl / 0.5)
		# привод: момент пропорционально нагрузке
		var T_drive := 0.0
		if sumN > 1.0 and engaged:
			T_drive = tw_total * N / sumN
		var Ii := IW
		if engaged:
			Ii += IE * ratio * ratio / 6.0
		var w_new: float = w + dt * (T_drive - R_W * Fx) / (Ii + dt * R_W * G)
		# при N=0 колесо крутится по инерции с лёгким сопротивлением
		if N <= 0.0:
			w_new = w + dt * T_drive / Ii
			w_new *= (1.0 - 0.15 * dt)
		var Fx_a := Fx + G * (w_new - w)
		# тормоз
		var bt := brk * 9000.0
		if gi == 1 and speed < 0.6 and thr < 0.05:
			bt += 2500.0                               # на нейтрали «стоянка»
		if bt > 0.0 and N > 0.0:
			var dw := bt * dt / IW
			if absf(w_new) <= dw:
				w_new = 0.0
			else:
				w_new -= signf(w_new) * dw
		omega[i] = w_new
		if N > 0.0:
			var F := f * Fx_a + rt * Fy + n * 0.0
			F += up * N
			f_total += F
			tq_total += r_arm.cross(F)
			s.apply_force(F, contact - xf.origin)
		slip_a = maxf(slip_a, absf(kap))
		_slip[i] = minf(absf(kap) * 4.0, 3.0)
		_spin[i] -= w_new * dt
	# --- контакт днища/бамперов с землёй (мягкие упоры)
	for p in [Vector3(-1.2, 0.35, -3.8), Vector3(1.2, 0.35, -3.8), Vector3(-1.2, 0.35, 3.8), Vector3(1.2, 0.35, 3.8), Vector3(0.0, 0.3, -0.6), Vector3(0.0, 0.3, 1.8)]:
		var wpn: Vector3 = xf * p
		var pen := Terrain.H(wpn.x, wpn.z) - wpn.y
		if pen > 0.0:
			var rr_a := wpn - com
			var vp := lv + av.cross(rr_a)
			var Fn := minf(300000.0 * pen + 30000.0 * maxf(-vp.y, 0.0), 400000.0)
			s.apply_force(Vector3(-vp.x, 0.0, -vp.z) * 4000.0 + Vector3.UP * Fn, wpn - xf.origin)
	dbg = {"tw": tw_total, "fx": f_total.dot(fwd), "rpm_in": rpm_in, "rpm_eff": rpm_eff, "sumN": sumN, "cl": _clutch}
	# --- сопротивление воздуха
	s.apply_central_force(-lv * lv.length() * 3.2)
	# --- телеметрия
	var acc := (lv - _prev_v) / dt
	_prev_v = lv
	var a_l := acc.dot(fwd)
	var a_t := acc.dot(xf.basis.x)
	_a_long = lerpf(_a_long, a_l, 1.0 - exp(-6.0 * dt))
	_a_lat = lerpf(_a_lat, a_t, 1.0 - exp(-6.0 * dt))
	vy = lv.y
	pitch_v = av.dot(xf.basis.x)
	roll_v = av.dot(fwd)
	# застряла?
	if thr > 0.5 and absf(sp) < 0.5 and engaged:
		_stuck_t += dt
	else:
		_stuck_t = 0.0
	stuck = _stuck_t > 1.2
	# опрокинулась: ставим на колёса
	if up.y < 0.25:
		_flip_t += dt
		if _flip_t > 2.5:
			_flip_t = 0.0
			var yaw := atan2(-xf.basis.z.x, -xf.basis.z.z)
			s.transform = Transform3D(Basis(Vector3.UP, yaw), xf.origin + Vector3(0, 1.2, 0))
			s.linear_velocity = Vector3.ZERO
			s.angular_velocity = Vector3.ZERO
	else:
		_flip_t = 0.0

var _v_prev := Vector3.ZERO
var _sw := Vector2.ZERO          # визуальные крен (x) и дифферент (y) кузова на мягкой подвеске кабины/кузова
var _swv := Vector2.ZERO
var _shake_t := 0.0

## Живой кузов: крен в повороте, клевок при торможении/приседание при разгоне, дрожь двигателя на холостых.
## Только визуальные узлы (кузов, двери, герой) — физика не затронута.
func _sway(dt: float) -> void:
	if model == null or dt <= 0.0:
		return
	var a := (linear_velocity - _v_prev) / dt
	_v_prev = linear_velocity
	var bz := global_transform.basis
	var a_r := clampf(a.dot(bz.x), -7.0, 7.0)
	var a_f := clampf(a.dot(-bz.z), -7.0, 7.0)
	var tg := Vector2(a_r * 0.0065, a_f * 0.0055)       # рад
	_swv += ((tg - _sw) * 95.0 - _swv * 7.5) * dt        # ~1.5 Гц, затухание ~0.6
	_sw += _swv * dt
	_shake_t += dt * rpm / 60.0 * TAU * 0.5
	var run := 1.0 if driving else 0.0
	var sh := Vector3(sin(_shake_t) * 0.0016, sin(_shake_t * 1.37 + 1.0) * 0.0022, 0.0) * run * (0.6 + 0.4 * clampf((rpm - 700.0) / 1500.0, 0.0, 1.0))
	for nm in ["body", "door_l", "door_r"]:
		var n := model.get_node_or_null(nm) as Node3D
		if n:
			if not _sway_base.has(nm):
				_sway_base[nm] = n.position
			n.rotation.z = _sw.x + sin(_shake_t * 0.71) * 0.0007 * run
			n.rotation.x = _sw.y
			n.position = (_sway_base[nm] as Vector3) + sh
var _sway_base := {}

func _process(_dt: float) -> void:
	_sway(_dt)
	# визуальные колёса: по ходу подвески
	for i in 6:
		var n: Node3D = _wheel_nodes[i] if i < _wheel_nodes.size() else null
		if n == null:
			continue
		var e: float = clampf(ext[i], -0.05, E_MAX)
		n.position.y = TOP_Y - e
		n.rotation.y = -steer if WHEELS[i][2] else 0.0
		var sp := n.get_node_or_null("spin") as Node3D
		if sp:
			sp.rotation.x = fmod(_spin[i], TAU)
