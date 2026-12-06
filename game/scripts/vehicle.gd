extends Node3D
## КамАЗ-5350 6×6 с кунгом: сесть/выйти (двери открываются), вести (стик: руль и газ/тормоз), 1-я и 2-я передачи, блокировка дифференциала.
## Физика (всё в СИ, подробности — docs/KAMAZ_PHYSICS.md):
##  • масса 11,5 т, центр тяжести на высоте 1,45 м и смещён к кунгу; 6 пружинных подвесок с демпфером, ход вверх/вниз;
##    кузов качается (тангаж, крен, подскоки), колёса следуют за рельефом;
##  • двигатель 240 л. с. (кривая момента по оборотам), две передачи: 1-я — тяга, 2-я — скорость;
##  • сцепление и сопротивление зависят от снега под КАЖДЫМ колесом; открытые дифференциалы отдают тягу по слабому колесу,
##    блокировка — по сумме; колёса буксуют, машина зарывается и может сесть;
##  • руль по Аккерману (внутреннее колесо поворачивается сильнее), скорость вращения каждого колеса — из кинематики поворота;
##  • кузов сносит на скользком снегу (недостаточная поворачиваемость), следы колёс остаются на снегу.
const MODEL = preload("res://scripts/kamaz_model.gd")
const GEO = preload("res://scripts/vehicle_geo.gd")
const FUEL_MAX := 60.0
const BOARD_R := 4.2
# --- габариты, масса, подвеска ---
const MASS := 11500.0
const G := 9.81
const R := 0.597                       # радиус колеса, м (шина 1200 мм)
const AXLE_Z := [-2.31, 0.96, 2.27]    # оси: передняя, две в тележке
const TRACK := 0.93                    # половина колеи
const COG := Vector3(0.0, 1.45, 0.44)  # центр тяжести в системе машины
const WB := 3.925                      # от передней оси до середины тележки
const I_PITCH := 95000.0
const I_ROLL := 21000.0
const K_SPR := 157000.0                # жёсткость пружины, Н/м (на колесо)
const C_SPR := 15000.0                 # демпфирование, Н·с/м
const L0 := 0.12                       # статическое сжатие, м
const TRAVEL_UP := 0.2
const TRAVEL_DOWN := 0.24
const N_STATIC := MASS * G / 6.0
# --- трансмиссия ---
const RATIO := {1: 44.0, 2: 20.0}      # полное передаточное число (КПП × раздатка × главная)
const ETA := 0.85
const RPM_IDLE := 700.0
const RPM_MAX := 2600.0
const TORQUE := [[700.0, 430.0], [1000.0, 600.0], [1300.0, 667.0], [1700.0, 667.0], [2000.0, 600.0], [2300.0, 500.0], [2500.0, 330.0], [2600.0, 0.0]]
const DELTA_MAX := 0.36                # руль «центрального колеса», рад (радиус поворота ≈10,5 м)
const REVERSE_MAX := 2.5

var main: Node3D
var car: Node3D
var chassis: Node3D
var rig := false                       # модель из kmz (есть колёса/двери)
var driving := false
var fuel := FUEL_MAX
var speed := 0.0                       # скорость вдоль кузова, м/с (вперёд +)
var v_lat := 0.0                       # боковая скорость (вправо +)
var yaw := 0.0
var yaw_rate := 0.0
var lights_on := false
var broken := false                    # пока исправен (на испытаниях); детали и ремонт — позже, через задания
var missing: Array = []
var gear := 1
var reverse := false
var diff_lock := false
var rpm := RPM_IDLE
var snow_k := 0.0
var steer_c := 0.0                     # руль центрального колеса, рад (влево +)
var extra_sink := 0.0                  # зарылись: колёса прокопали яму
var stuck := false
# подвеска
var yc := 0.0                          # мировая высота центра тяжести
var vy := 0.0
var pitch := 0.0
var roll := 0.0
var pitch_v := 0.0
var roll_v := 0.0
var _s_prev := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _hub := PackedFloat64Array([R, R, R, R, R, R])    # высота ступицы над y машины
var _fz := PackedFloat64Array([0, 0, 0, 0, 0, 0])      # нагрузки на колёса
var _mu := PackedFloat64Array([0.6, 0.6, 0.6, 0.6, 0.6, 0.6])
var _sd := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _spin := PackedFloat64Array([0, 0, 0, 0, 0, 0])    # угол качения
var _wspd := PackedFloat64Array([0, 0, 0, 0, 0, 0])    # угловая скорость колёс, рад/с (для анимации и тестов)
var _steer_in := 0.0
var _door := [0.0, 0.0]                # 0..1: левая (водитель), правая
var _door_to := [0.0, 0.0]
var _door_timer := 0.0
var _last_rut := Vector3.ZERO
var _quiet := 0.0
var _stuck_said := false
var _primed := false
var _block_pending := true
var _slip := PackedFloat64Array([0, 0, 0, 0, 0, 0])
var _lights: Array = []
var _ui: CanvasLayer
var _lbl: Label
var _b_gear: Button
var _b_diff: Button
var _b_light: Button
var _in_gas := 0.0
var _in_brake := 0.0
var _a_long := 0.0
var _a_lat := 0.0
var _blocks: Array = []                # круги-препятствия для героя, пока машина стоит
var _eng: AudioStreamPlayer
var _eng_pb: AudioStreamGeneratorPlayback
var _eng_ph := 0.0
var _eng_lp := 0.0
const ENG_RATE := 22050.0

func setup(m: Node3D, at: Vector3, face: float) -> void:
	main = m
	car = MODEL.build()
	rig = car != null
	if car == null:
		car = GEO.build()
	add_child(car)
	if rig:
		chassis = Node3D.new()
		chassis.name = "chassis"
		add_child(chassis)
		for n in ["body", "door_l", "door_r"]:
			var nd := car.get_node_or_null(n)
			if nd != null:
				car.remove_child(nd)
				chassis.add_child(nd)
		_build_interior()
		_build_lights()
	else:
		_build_lights()
	position = Vector3(at.x, main.ground_at(at.x, at.z), at.z)
	yaw = face
	rotation.y = yaw
	_build_ui()
	_build_sound()
	_settle()

func _build_interior() -> void:
	# салон виден через открытые двери и окна: тёмная коробка с сиденьями
	var mk := func(pos: Vector3, size: Vector3, col: Color) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var mt := StandardMaterial3D.new()
		mt.albedo_color = col
		mt.roughness = 0.95
		mi.material_override = mt
		mi.position = pos
		chassis.add_child(mi)
	mk.call(Vector3(0, 1.95, -2.7), Vector3(2.15, 1.25, 1.5), Color(0.07, 0.07, 0.075))
	mk.call(Vector3(-0.55, 1.5, -2.45), Vector3(0.55, 0.2, 0.55), Color(0.16, 0.15, 0.13))
	mk.call(Vector3(0.55, 1.5, -2.45), Vector3(0.55, 0.2, 0.55), Color(0.16, 0.15, 0.13))
	mk.call(Vector3(-0.55, 1.95, -2.15), Vector3(0.55, 0.7, 0.14), Color(0.16, 0.15, 0.13))
	mk.call(Vector3(0.55, 1.95, -2.15), Vector3(0.55, 0.7, 0.14), Color(0.16, 0.15, 0.13))

func _build_lights() -> void:
	for sx in [-0.8, 0.8]:
		var l := SpotLight3D.new()
		l.position = Vector3(sx, 1.3, -3.95)
		l.rotation_degrees = Vector3(-4, 0, 0)
		l.spot_range = 38.0
		l.spot_angle = 32.0
		l.light_energy = 0.0
		l.shadow_enabled = false
		add_child(l)
		_lights.append(l)

func _build_sound() -> void:
	_eng = AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = ENG_RATE
	g.buffer_length = 0.2
	_eng.stream = g
	_eng.volume_db = -6.0
	add_child(_eng)

## Звук дизеля: частота вспышек = обороты × 4 (V8, 4 такта), гармоники и шум; громче под нагрузкой.
func _engine_sound() -> void:
	if _eng == null:
		return
	if driving and not _eng.playing:
		_eng.play()
		_eng_pb = _eng.get_stream_playback() as AudioStreamGeneratorPlayback
	elif not driving and _eng.playing:
		_eng.stop()
		_eng_pb = null
	if _eng_pb == null:
		return
	var n := mini(_eng_pb.get_frames_available(), 1200)
	var f := rpm / 60.0 * 4.0
	var load_k := 0.55 + 0.45 * _in_gas
	var vol := 0.22 * load_k
	var inc := f / ENG_RATE
	for _i in n:
		_eng_ph += inc
		if _eng_ph >= 1.0:
			_eng_ph -= 1.0
		var ph := _eng_ph
		var pulse := exp(-ph * 9.0) * 1.6 - 0.25               # короткий «такт» вспышки
		var tone := sin(TAU * ph) * 0.45 + sin(TAU * ph * 2.0) * 0.25 + sin(TAU * ph * 3.0) * 0.12
		var nz := randf() * 2.0 - 1.0
		_eng_lp += (nz - _eng_lp) * 0.15
		var sm := (pulse * 0.5 + tone + _eng_lp * 0.35) * vol
		_eng_pb.push_frame(Vector2(sm, sm))

func _block_off() -> void:
	for b in _blocks:
		var k := Vector2i(floori(b.x / 8.0), floori(b.y / 8.0))
		if main.blockers.has(k):
			main.blockers[k].erase(b)
	_blocks.clear()

## Стоящий КамАЗ — препятствие для героя: пять кругов вдоль кузова.
func _block_on() -> void:
	_block_off()
	var bas := Basis(Vector3.UP, yaw)
	for dz in [-3.0, -1.5, 0.0, 1.5, 3.0]:
		var q: Vector3 = position + bas * Vector3(0, 0, dz)
		var b := Vector3(q.x, q.z, 1.5)
		var k := Vector2i(floori(q.x / 8.0), floori(q.z / 8.0))
		if not main.blockers.has(k):
			main.blockers[k] = []
		main.blockers[k].append(b)
		_blocks.append(b)

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 6
	_ui.visible = false
	add_child(_ui)
	var box := VBoxContainer.new()
	box.anchor_left = 1.0
	box.anchor_right = 1.0
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -250.0
	box.offset_right = -20.0
	box.offset_top = -250.0
	box.offset_bottom = 60.0
	box.add_theme_constant_override("separation", 10)
	_ui.add_child(box)
	_lbl = Label.new()
	_lbl.add_theme_font_size_override("font_size", 28)
	_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_lbl)
	_b_gear = _btn(box, "Передача 1", shift_gear)
	_b_diff = _btn(box, "Диф: открыт", toggle_diff)
	_b_light = _btn(box, "Фары", toggle_lights)

func _btn(parent: Control, t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(230, 78)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

# ------------------------------------------------------------------ интерфейс игрока
func repair(part: String) -> void:
	missing.erase(part)
	if missing.is_empty():
		broken = false
		main._say("КамАЗ исправен: двигатель завёлся")

func action_label() -> String:
	if driving:
		return "Выйти из машины"
	if main.hero != null and not main.hero.on_raft and main.hero.position.distance_to(position) < BOARD_R:
		return "Осмотреть КамАЗ" if broken else "Сесть в машину"
	return ""

func do_action() -> void:
	if driving:
		_leave()
	else:
		_board()

func shift_gear() -> void:
	gear = 2 if gear == 1 else 1
	_refresh_ui()

func toggle_diff() -> void:
	diff_lock = not diff_lock
	_refresh_ui()
	if main != null:
		main._say("Блокировка дифференциалов %s" % ("включена: тяга по сумме сцепления всех колёс" if diff_lock else "выключена"))

func toggle_lights() -> void:
	lights_on = not lights_on
	for l in _lights:
		(l as SpotLight3D).light_energy = 7.0 if lights_on else 0.0
	if rig:
		MODEL.set_headlights(lights_on)
	_refresh_ui()

func _refresh_ui() -> void:
	if _b_gear == null:
		return
	_b_gear.text = "Передача %d" % gear
	_b_diff.text = "Диф: блок." if diff_lock else "Диф: открыт"
	_b_light.text = "Фары вкл." if lights_on else "Фары"

func _board() -> void:
	if broken:
		main._say("Двигатель не заводится. Нужно: %s. В кунге можно укрыться от ветра." % ", ".join(missing))
		return
	if fuel <= 0.0:
		main._say("В баке пусто: машина не едет, но в кунге можно укрыться")
	driving = true
	_block_off()
	_door_to[0] = 1.0
	_door_timer = 0.9      # сели — дверь закрывается
	var h = main.hero
	h.visible = false
	h.vel = Vector3.ZERO
	_ui.visible = true
	_refresh_ui()
	main._say("Вы за рулём КамАЗа. Стик: руль и газ. Кнопки справа: передача, диф, фары. Бензин: %d%%" % int(fuel / FUEL_MAX * 100.0))

func _leave() -> void:
	driving = false
	_ui.visible = false
	_block_pending = true
	_door_to[0] = 1.0
	_door_timer = 1.6
	var h = main.hero
	var bas := Basis(Vector3.UP, yaw)
	var q: Vector3 = position + bas * Vector3(-2.7, 0.0, -2.6)    # слева у двери водителя
	q.y = main.ground_at(q.x, q.z)
	h.position = q
	h.visible = true
	main._say("Вы вышли из машины")

## Подставить машину на рельеф и обнулить колебания подвески.
func _settle() -> void:
	var g: float = main.ground_at(position.x, position.z)
	position.y = g
	yc = g + COG.y
	vy = 0.0
	pitch = 0.0
	roll = 0.0
	pitch_v = 0.0
	roll_v = 0.0
	speed = 0.0
	v_lat = 0.0
	yaw_rate = 0.0
	_quiet = 0.0
	rotation.y = yaw
	extra_sink = 0.0
	_primed = false
	_last_rut = position
	# прогон подвески на месте: машина мягко «оседает» на рельеф (без следов и расхода)
	var drv := driving
	driving = false
	_in_gas = 0.0
	_in_brake = 1.0
	for _i in 90:
		_step(1.0 / 60.0, false)
	driving = drv
	_quiet = 0.0
	_last_rut = position
	_apply_visual(0.0)
	if not driving:
		_block_on()
		_block_pending = false

# ------------------------------------------------------------------ управление и физика
## Вызывается из hero._process_main, пока driving: читает стик, ведёт героя вместе с машиной.
func hero_tick(delta: float) -> void:
	var h = main.hero
	var mv: Vector2 = h.move_vec
	var up := -mv.y if absf(mv.y) > 0.12 else 0.0     # стик вверх — вперёд
	_steer_in = mv.x if absf(mv.x) > 0.1 else 0.0
	# направление: стик вниз у стоящей машины включает задний ход
	if up < 0.0 and speed < 0.3:
		reverse = true
	elif up > 0.0 and speed > -0.3:
		reverse = false
	var pedal := up if not reverse else -up      # >0 — газ в текущем направлении, <0 — тормоз
	_in_gas = maxf(0.0, pedal) if fuel > 0.0 else 0.0
	_in_brake = maxf(0.0, -pedal)
	h.position = position + Vector3(0, 1.4, 0)
	h.visible = false
	h.vel = Vector3.ZERO

func _process(delta: float) -> void:
	if main == null:
		return
	delta = minf(delta, 0.1)
	_doors(delta)
	_engine_sound()
	if not driving:
		if _block_pending and _quiet > 0.5:
			_block_on()
			_block_pending = false
		_in_gas = 0.0
		_in_brake = 1.0
		_steer_in = 0.0
		if _quiet > 1.2:
			return
	var n := maxi(1, ceili(delta / 0.0167))
	for _i in n:
		_step(delta / n)
	_apply_visual(delta)
	if driving:
		_lbl.text = "%d км/ч\n%d об/мин" % [int(absf(speed) * 3.6), int(rpm)]
		if reverse:
			_lbl.text += "\nзадняя"
		if stuck:
			_lbl.text += "\nбуксуем"

func _doors(delta: float) -> void:
	if _door_timer > 0.0:
		_door_timer -= delta
		if _door_timer <= 0.0:
			_door_to[0] = 0.0
	for i in 2:
		_door[i] = move_toward(_door[i], _door_to[i], delta * 1.5)
	if rig:
		var dl := chassis.get_node_or_null("door_l")
		var dr := chassis.get_node_or_null("door_r")
		var e := func(t: float) -> float: return t * t * (3.0 - 2.0 * t)
		if dl != null:
			dl.rotation.y = -1.2 * float(e.call(_door[0]))
		if dr != null:
			dr.rotation.y = 1.2 * float(e.call(_door[1]))

func _torque(r: float) -> float:
	if r <= TORQUE[0][0]:
		return TORQUE[0][1]
	for i in range(1, TORQUE.size()):
		if r <= TORQUE[i][0]:
			var a: Array = TORQUE[i - 1]
			var b: Array = TORQUE[i]
			return lerpf(a[1], b[1], (r - a[0]) / (b[0] - a[0]))
	return 0.0

func _wheel_pos(i: int) -> Vector2:
	# локально: ось i//2, сторона i%2 (0 — левое, −X)
	var ax: int = i / 2
	var side := -1.0 if i % 2 == 0 else 1.0
	return Vector2(side * TRACK, AXLE_Z[ax])

## Опрос рельефа и снега под всеми колёсами. true — есть контакт.
func _sample_wheels(use_snow := true) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var yref := yc - COG.y
	for i in 6:
		var lp := _wheel_pos(i)
		var wp: Vector3 = position + bas * Vector3(lp.x, 0.0, lp.y)
		var gh: float = main.ground_at(wp.x, wp.z)
		var sd := 0.0
		if use_snow and main.feet != null:
			sd = float(main.feet.snow_depth(wp.x, wp.z))
		_sd[i] = sd
		var sink := clampf(sd * 0.45 + extra_sink, 0.0, 0.45)
		_hub[i] = gh + R - sink - yref
		_mu[i] = lerpf(0.72, 0.34, clampf(sd / 0.3, 0.0, 1.0)) * (1.0 - 0.3 * clampf(extra_sink / 0.3, 0.0, 1.0))

func _step(dt: float, ruts := true) -> void:
	if not _blocks.is_empty():
		_block_off()          # свои круги-препятствия не должны мешать самой машине
		_block_pending = true
	var bas := Basis(Vector3.UP, yaw)
	_sample_wheels()
	# --- подвеска ---
	var yref := yc - COG.y
	var sum_f := 0.0
	var tx := 0.0
	var tz := 0.0
	for i in 6:
		var lp := _wheel_pos(i)
		var rx := lp.x - COG.x
		var rz := lp.y - COG.z
		var ya := yc - (COG.y - R) - rz * pitch + rx * roll       # мировая высота точки крепления
		var hub_w := _hub[i] + yref                                 # мировая высота ступицы по рельефу
		var s := ya - hub_w
		var f := 0.0
		if s > TRAVEL_DOWN:
			_hub[i] = ya - TRAVEL_DOWN - yref                       # колесо висит
			s = TRAVEL_DOWN
		else:
			var ds := (s - _s_prev[i]) / dt if _primed else 0.0
			f = K_SPR * (L0 - s) - C_SPR * ds
			if s < -TRAVEL_UP:
				f += K_SPR * 5.0 * (-TRAVEL_UP - s)
			f = maxf(0.0, f)
		_s_prev[i] = s
		_fz[i] = f
		sum_f += f
		tx += -rz * f
		tz += rx * f
	_primed = true
	# --- продольная и поперечная динамика ---
	var n_g: Vector3 = main.ground_normal(position.x, position.z)
	var fwd := bas * Vector3(0, 0, -1)
	var ratio: float = RATIO[gear]
	var rpm_w := absf(speed) / R * ratio * 60.0 / TAU
	var thr := _in_gas
	rpm = clampf(maxf(rpm_w, RPM_IDLE + 450.0 * thr), RPM_IDLE, RPM_MAX)
	var dir := -1.0 if reverse else 1.0
	var f_req := _torque(rpm) * thr * ratio * ETA / R
	if reverse and absf(speed) > REVERSE_MAX:
		f_req = 0.0
	# сцепление каждого колеса
	var cap_min := 1e9
	var cap_sum := 0.0
	var roll_f := 0.0
	var sd_avg := 0.0
	for i in 6:
		var cap: float = _mu[i] * maxf(0.5 * _fz[i] + 0.5 * sum_f / 6.0, 0.3 * N_STATIC)   # балансиры тележки выравнивают нагрузку
		cap_min = minf(cap_min, cap)
		cap_sum += cap
		var sd_eff := _sd[i] * 0.9 + extra_sink
		roll_f += (0.03 + 0.5 * pow(maxf(sd_eff, 0.0), 1.2) + 0.12 * absf(steer_c)) * _fz[i]
		sd_avg += _sd[i] / 6.0
	snow_k = clampf(sd_avg / 0.7, 0.0, 1.0)
	var f_drive := 0.0
	var wheel_slip := 0.0
	for i in 6:
		var cap_i: float = _mu[i] * maxf(0.5 * _fz[i] + 0.5 * sum_f / 6.0, 0.3 * N_STATIC)
		var lim := cap_i
		var fi := 0.0
		if diff_lock:
			fi = cap_i * minf(1.0, f_req / maxf(cap_sum, 1.0))      # блок: каждое колесо тянет по своему сцеплению
			_slip[i] = f_req / maxf(cap_sum, 1.0)
		else:
			lim = minf(cap_i, cap_min * 2.0)                         # открытый дифф: слабое колесо ограничивает остальные (самоблок ×2)
			fi = minf(f_req / 6.0, lim)
			_slip[i] = (f_req / 6.0) / maxf(lim, 1.0)
		f_drive += fi
		wheel_slip = maxf(wheel_slip, _slip[i])
	stuck = absf(speed) < 0.6 and thr > 0.3 and (wheel_slip > 1.2 or absf(f_drive) <= roll_f * 1.05)
	f_drive *= dir
	var f_slope: float = MASS * G * n_g.y * n_g.dot(fwd)
	var f_aero := 3.3 * speed * absf(speed)
	var f_brake := _in_brake * minf(cap_sum * 0.9, 90000.0)
	var f_eb := 0.0
	if thr < 0.05:
		f_eb = 0.06 * _torque(rpm) * ratio * ETA / R * clampf(rpm_w / 1500.0, 0.0, 1.0)
	var pushing := f_drive + f_slope - f_aero
	var a_before := speed
	if absf(speed) < 0.06:
		var res := roll_f * 1.05 + f_brake
		if absf(pushing) <= res:
			speed = 0.0
		else:
			speed += (pushing - signf(pushing) * res) / MASS * dt
	else:
		var sg := signf(speed)
		speed += (pushing - sg * (roll_f + f_brake + f_eb)) / MASS * dt
		if signf(speed) != sg and absf(pushing) < roll_f + f_brake + f_eb:
			speed = 0.0
	speed += -yaw_rate * v_lat * dt
	# ограничение скорости (регулятор оборотов)
	var vmax: float = RPM_MAX * 0.98 / 60.0 * TAU * R / ratio
	speed = clampf(speed, -minf(vmax, REVERSE_MAX), vmax)
	_a_long = (speed - a_before) / dt
	# руль
	var dmax: float = DELTA_MAX / (1.0 + 0.05 * speed * speed)
	var cmd := -_steer_in * dmax
	var rate := 0.6 if absf(cmd) > absf(steer_c) else 0.95
	steer_c = move_toward(steer_c, cmd, rate * dt)
	steer_c = clampf(steer_c, -dmax, dmax)
	var w_t := speed * tan(steer_c) / WB
	yaw_rate = lerpf(yaw_rate, w_t, 1.0 - exp(-5.0 * dt))
	# боковое трение: колёса держат до предела μN, дальше — снос
	var fric := cap_sum / MASS * 0.85 * sqrt(maxf(0.0, 1.0 - pow(minf(absf(f_drive) / maxf(cap_sum, 1.0), 1.0), 2.0)))
	var a_f := clampf(-v_lat * 14.0, -fric, fric)
	v_lat += (yaw_rate * speed + a_f) * dt
	_a_lat = a_f
	yaw += yaw_rate * dt
	rotation.y = yaw
	# --- перемещение с проверкой препятствий ---
	var b2 := Basis(Vector3.UP, yaw)
	var vel := b2 * Vector3(v_lat, 0.0, -speed)
	var np := position + vel * dt
	if _hits(np, b2):
		speed = -speed * 0.15
		v_lat *= 0.2
		pitch_v += (0.5 if speed > 0.0 else -0.5) * 0.4
	else:
		position.x = np.x
		position.z = np.z
	# --- расход топлива ---
	if driving:
		fuel = maxf(0.0, fuel - (0.02 + 0.11 * thr * rpm / RPM_MAX) * dt)
	# --- кузов ---
	vy += (sum_f / MASS - G) * dt
	yc += vy * dt
	tx += _a_long * MASS * COG.y
	tz += MASS * _a_lat * COG.y
	pitch_v += tx / I_PITCH * dt
	roll_v += tz / I_ROLL * dt
	pitch_v *= exp(-0.6 * dt)
	roll_v *= exp(-0.6 * dt)
	pitch = clampf(pitch + pitch_v * dt, -0.6, 0.6)
	roll = clampf(roll + roll_v * dt, -0.5, 0.5)
	position.y = yc - COG.y
	# --- буксование и зарывание ---
	if stuck:
		extra_sink = minf(0.35, extra_sink + 0.015 * dt)
		if extra_sink > 0.2 and not _stuck_said:
			_stuck_said = true
			main._say("КамАЗ зарылся: колёса буксуют. Включите блокировку диф. и 1-ю передачу, дайте назад и вперёд.")
	else:
		extra_sink = maxf(0.0, extra_sink - (0.03 if absf(speed) > 0.8 else 0.004) * dt)
		if extra_sink < 0.05:
			_stuck_said = false
	if reverse and thr > 0.3 and extra_sink > 0.0:
		extra_sink = maxf(0.0, extra_sink - 0.02 * dt)
	# --- следы колёс ---
	if ruts and position.distance_to(_last_rut) > 0.35:
		_ruts(b2)
		_last_rut = position
	# --- угловая скорость колёс (дифференциал: наружное колесо едет быстрее) ---
	_wheels_kin(dir, dt)
	# сон: стоит и успокоился
	if not driving and absf(speed) < 0.02 and absf(vy) < 0.02 and absf(pitch_v) < 0.01 and absf(roll_v) < 0.01:
		_quiet += dt
	else:
		_quiet = 0.0

func _hits(np: Vector3, b2: Basis) -> bool:
	var half: float = main.world_half() - 12.0
	if absf(np.x) > half or absf(np.z) > half:
		return true
	var gh: float = main.ground_at(np.x, np.z)
	if gh < main.WATER_Y + 0.1:
		return true
	if 1.0 - main.ground_normal(np.x, np.z).y > 0.42:
		return true
	for dz in [-3.2, 0.0, 3.2]:
		var p: Vector3 = np + b2 * Vector3(0, 0, dz)
		if main.blocked(p.x, p.z, 1.25, position.y):
			return true
	return false

## Скорости колёс: точка колеса движется как v + ω×r; углы передних — по Аккерману (внутреннее колесо круче).
func _wheels_kin(dir: float, dt: float) -> void:
	var tan_c := tan(steer_c)
	var turn_r := WB / tan_c if absf(tan_c) > 0.002 else 1e6      # радиус по оси задней тележки (влево +)
	for i in 6:
		var lp := _wheel_pos(i)
		var a := lp.x
		var b := -lp.y                # вперёд +
		var ang := 0.0
		if i / 2 == 0 and absf(turn_r) < 1e5:
			ang = atan(WB / (a + turn_r))
		var vx := v_lat - yaw_rate * b
		var vz := speed + yaw_rate * a
		var s := -vx * sin(ang) + vz * cos(ang)       # скорость вдоль качения
		var extra := 0.0
		if _slip[i] > 1.02 and _in_gas > 0.2:
			extra = clampf((_slip[i] - 1.0) * 3.0, 0.0, 8.0) * dir
		if stuck:
			extra = 3.0 * dir
		_wspd[i] = (s + extra) / R
		_spin[i] = fposmod(_spin[i] + _wspd[i] * dt, TAU)
		if i / 2 == 0:
			_steer_w[i % 2] = ang

var _steer_w := [0.0, 0.0]

func _ruts(b2: Basis) -> void:
	if main.feet == null:
		return
	var f = main.feet
	for ax in [0, 2]:
		for side in [-1.0, 1.0]:
			var lp := Vector3(side * TRACK, 0.0, AXLE_Z[ax])
			var cur: Vector3 = position + b2 * lp
			var prev: Vector3 = _last_rut + Basis(Vector3.UP, yaw - yaw_rate * 0.02) * lp
			if prev.distance_to(cur) > 2.0:
				continue
			f.drag_groove(prev.x, prev.z, cur.x, cur.z, 0.27, 4.0)
			if ax == 2:
				f.add_wear(cur.x, cur.z, 0.4, 0.12, 0.75)

func _apply_visual(delta: float) -> void:
	rotation.y = yaw
	if not rig:
		rotation.x = pitch
		rotation.z = roll
		return
	# кузов качается вокруг центра тяжести
	var b := Basis(Vector3.RIGHT, pitch) * Basis(Vector3(0, 0, 1), roll)
	chassis.transform = Transform3D(b, COG - b * COG)
	for i in 6:
		var nm := "wheel_%s%d" % ["l" if i % 2 == 0 else "r", i / 2]
		var w := car.get_node_or_null(nm)
		if w == null:
			continue
		var lp := _wheel_pos(i)
		w.position = Vector3(lp.x, _hub[i], lp.y)
		if i / 2 == 0:
			w.rotation.y = _steer_w[i % 2]
		var sp := w.get_node_or_null("spin") as Node3D
		if sp != null:
			sp.rotation.x = -_spin[i]
