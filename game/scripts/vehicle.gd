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
const INV = preload("res://scripts/inventory.gd")
const UI = preload("res://scripts/ui_palette.gd")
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
const RATIO := {1: 44.0, 2: 20.0, 3: 88.0, 4: 12.0}   # полное передаточное число (КПП × раздатка × главная); 3 — пониженный ряд для подъёмов и глубокого снега (автоматически)
const ETA := 0.85
const RPM_IDLE := 700.0
const RPM_MAX := 2600.0
const TORQUE := [[700.0, 430.0], [1000.0, 600.0], [1300.0, 667.0], [1700.0, 667.0], [2000.0, 600.0], [2300.0, 500.0], [2500.0, 330.0], [2600.0, 0.0]]
const DELTA_MAX := 0.52                # руль «центрального колеса», рад: внутреннее колесо ≈35° (круг поворота ≈8 м)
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
var _boarding := 0.0
var _dig_t := 0.0                     # идёт откапывание колёс, с
var _grip_t := 0.0                    # подложены ветки: сцепление выше, убывает
var _b_dig            # DrivePedal: «Откопать» (виден только когда застряли)
var _p_gas            # DrivePedal
var _p_brake          # DrivePedal
var _p_exit           # DrivePedal
var _rev_hold := 0.0   # удержание тормоза на месте: переключает задний ход
var _rev_lock := false
var _gear_t := 0.0
var _lowacc_t := 0.0
var _lock_t := 0.0
var _light_auto_t := 0.0
var _stuck_t := 0.0
const PEDAL = preload("res://scripts/drive_pedal.gd")
var _last_rut := Vector3.ZERO
var _quiet := 0.0
var _stuck_said := false
var heater := true
var kunga: Node3D
var _b_heat: Control
var _primed := false
var _hub_ok := false
var _wd := PackedFloat64Array([0, 0, 0, 0, 0, 0])   # глубина воды под колесом
const WATER_Y_LOCAL := -2.0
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
const SND = preload("res://scripts/kamaz_sound.gd")
var _snd: Node                           # kamaz_sound.gd: процедурный звук (двигатель, трансмиссия, снег, кузов, двери)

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
		_build_lights()
	else:
		_build_lights()
	position = Vector3(at.x, main.ground_at(at.x, at.z), at.z)
	yaw = face
	rotation.y = yaw
	_build_ui()
	_build_sound()
	_build_fx()
	kunga = preload("res://scripts/kunga_in.gd").new()
	kunga.vehicle = self
	kunga.main = main
	main.add_child(kunga)
	_settle()

## Салон кабины (виден сверху через стёкла и открытые двери): две колонки мелких деталей слиты в 2 меша
## (цвет в вершинах + светящиеся приборы) — почти бесплатно для отрисовки.
class PrimAcc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var i := PackedInt32Array()

func _prim(arrs: PrimAcc, m: PrimitiveMesh, xf: Transform3D, col: Color) -> void:
	var a: Array = m.get_mesh_arrays()
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var base: int = arrs.v.size()
	var nb := xf.basis.inverse().transposed()
	for i in vs.size():
		arrs.v.append(xf * vs[i])
		arrs.n.append((nb * ns[i]).normalized())
		arrs.c.append(col)
	for i in ix.size():
		arrs.i.append(base + ix[i])

func _prim_mesh(arrs: PrimAcc) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = arrs.v
	arr[Mesh.ARRAY_NORMAL] = arrs.n
	arr[Mesh.ARRAY_COLOR] = arrs.c
	arr[Mesh.ARRAY_INDEX] = arrs.i
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am

func _build_interior() -> void:
	var A := PrimAcc.new()
	var G := PrimAcc.new()
	var seat := Color(0.20, 0.21, 0.16)       # защитный дерматин
	var seat_hi := Color(0.26, 0.27, 0.20)
	var dark := Color(0.09, 0.09, 0.085)
	var panel := Color(0.16, 0.17, 0.14)
	var metal := Color(0.30, 0.31, 0.30)
	var rubber := Color(0.05, 0.05, 0.05)
	var T := func(p: Vector3, rx := 0.0, ry := 0.0, rz := 0.0) -> Transform3D:
		return Transform3D(Basis.from_euler(Vector3(rx, ry, rz)), p)
	var box := func(sz: Vector3) -> BoxMesh:
		var b := BoxMesh.new()
		b.size = sz
		return b
	# пол с резиновым ковриком и туннель двигателя между сиденьями
	_prim(A, box.call(Vector3(2.05, 0.05, 1.7)), T.call(Vector3(0, 1.17, -2.65)), rubber)
	_prim(A, box.call(Vector3(0.42, 0.36, 1.35)), T.call(Vector3(0, 1.38, -2.9)), panel)
	_prim(A, box.call(Vector3(0.30, 0.06, 0.5)), T.call(Vector3(0, 1.58, -3.0)), dark)       # подлокотник-ящик
	# сиденья: подушка, спинка, подголовник, боковые валики
	for sx in [-0.62, 0.62]:
		_prim(A, box.call(Vector3(0.58, 0.18, 0.58)), T.call(Vector3(sx, 1.46, -2.42)), seat)
		_prim(A, box.call(Vector3(0.58, 0.10, 0.20)), T.call(Vector3(sx, 1.57, -2.30)), seat_hi)
		_prim(A, box.call(Vector3(0.56, 0.78, 0.15)), T.call(Vector3(sx, 1.95, -2.08), -0.12), seat)
		_prim(A, box.call(Vector3(0.40, 0.22, 0.12)), T.call(Vector3(sx, 2.43, -2.01), -0.12), seat_hi)
		_prim(A, box.call(Vector3(0.07, 0.36, 0.5)), T.call(Vector3(sx - 0.30, 1.62, -2.42)), seat_hi)
		_prim(A, box.call(Vector3(0.07, 0.36, 0.5)), T.call(Vector3(sx + 0.30, 1.62, -2.42)), seat_hi)
		_prim(A, box.call(Vector3(0.40, 0.3, 0.4)), T.call(Vector3(sx, 1.28, -2.42)), dark)  # основание
	# приборная панель: козырёк, середина, нижняя часть, воздуховоды
	_prim(A, box.call(Vector3(2.05, 0.30, 0.38)), T.call(Vector3(0, 1.88, -3.22), 0.15), panel)
	_prim(A, box.call(Vector3(2.05, 0.38, 0.30)), T.call(Vector3(0, 1.55, -3.3)), dark)
	_prim(A, box.call(Vector3(0.55, 0.26, 0.20)), T.call(Vector3(0.0, 1.70, -3.0)), dark)       # блок радио/реле
	for gx in [-0.2, 0.2]:
		_prim(A, box.call(Vector3(0.16, 0.05, 0.1)), T.call(Vector3(gx, 2.02, -3.15)), dark)     # дефлекторы
	# рулевая колонка и руль (слева): обод-тор, спицы, ступица
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.035
	cyl.bottom_radius = 0.045
	cyl.height = 0.5
	cyl.radial_segments = 8
	cyl.rings = 1
	_prim(A, cyl, T.call(Vector3(-0.62, 1.78, -3.0), 1.0), dark)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.19
	tor.outer_radius = 0.235
	tor.rings = 14
	tor.ring_segments = 6
	_prim(A, tor, T.call(Vector3(-0.62, 1.98, -2.82), 1.0), rubber)
	_prim(A, box.call(Vector3(0.40, 0.025, 0.04)), T.call(Vector3(-0.62, 1.98, -2.82), 1.0), metal)
	_prim(A, box.call(Vector3(0.04, 0.025, 0.40)), T.call(Vector3(-0.62, 1.98, -2.82), 1.0), metal)
	var hub := CylinderMesh.new()
	hub.top_radius = 0.06
	hub.bottom_radius = 0.06
	hub.height = 0.05
	hub.radial_segments = 8
	hub.rings = 1
	_prim(A, hub, T.call(Vector3(-0.62, 1.98, -2.82), 1.0), metal)
	# рычаги: КПП (по центру на туннеле), ручник, раздатка
	var lever := CylinderMesh.new()
	lever.top_radius = 0.014
	lever.bottom_radius = 0.02
	lever.height = 0.4
	lever.radial_segments = 6
	lever.rings = 1
	_prim(A, lever, T.call(Vector3(0.05, 1.77, -3.0), 0.0, 0.0, 0.18), metal)
	var knob := SphereMesh.new()
	knob.radius = 0.05
	knob.height = 0.1
	knob.radial_segments = 8
	knob.rings = 4
	_prim(A, knob, T.call(Vector3(0.11, 1.98, -3.0)), rubber)
	_prim(A, lever, T.call(Vector3(0.13, 1.7, -2.65), 0.0, 0.0, -0.55), dark)
	_prim(A, lever, T.call(Vector3(-0.1, 1.68, -2.75), 0.0, 0.0, 0.3), metal)
	# дверные карты, потолок, козырьки, задняя стенка со стеклом спального места
	for sx in [-1.02, 1.02]:
		_prim(A, box.call(Vector3(0.06, 0.8, 1.35)), T.call(Vector3(sx, 1.85, -2.7)), panel)
		_prim(A, box.call(Vector3(0.09, 0.07, 1.0)), T.call(Vector3(sx * 0.985, 1.98, -2.7)), dark)   # подлокотник
	_prim(A, box.call(Vector3(1.9, 0.05, 1.45)), T.call(Vector3(0, 2.84, -2.65)), Color(0.34, 0.35, 0.30))
	for sx in [-0.55, 0.55]:
		_prim(A, box.call(Vector3(0.5, 0.03, 0.22)), T.call(Vector3(sx, 2.76, -3.2), 0.25), dark)
	_prim(A, box.call(Vector3(2.05, 1.5, 0.08)), T.call(Vector3(0, 2.0, -1.88)), panel)
	# коврики и ящики за сиденьями: спальник, аптечка, ящик с инструментом
	_prim(A, box.call(Vector3(1.9, 0.2, 0.5)), T.call(Vector3(0, 1.55, -1.64)), seat)
	_prim(A, box.call(Vector3(0.32, 0.22, 0.22)), T.call(Vector3(0.75, 1.36, -3.0)), Color(0.55, 0.12, 0.10))
	# приборы: светящиеся круглые циферблаты на щитке перед водителем и лампа у потолка
	for k in 4:
		var d := CylinderMesh.new()
		d.top_radius = 0.052
		d.bottom_radius = 0.052
		d.height = 0.012
		d.radial_segments = 10
		d.rings = 1
		_prim(G, d, T.call(Vector3(-0.78 + 0.1 * k, 1.78, -3.07), 1.2), Color(1.0, 0.72, 0.30))
	_prim(G, box.call(Vector3(0.14, 0.012, 0.07)), T.call(Vector3(0.0, 2.92, -2.75)), Color(1.0, 0.92, 0.7))
	var mi := MeshInstance3D.new()
	mi.mesh = _prim_mesh(A)
	var mt := StandardMaterial3D.new()
	mt.vertex_color_use_as_albedo = true
	mt.roughness = 0.9
	mi.material_override = mt
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chassis.add_child(mi)
	var mg := MeshInstance3D.new()
	mg.mesh = _prim_mesh(G)
	var gm := StandardMaterial3D.new()
	gm.vertex_color_use_as_albedo = true
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mg.material_override = gm
	mg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chassis.add_child(mg)

# ------------------------------------------------------------------ эффекты: выхлоп, снег, грязь, брызги
var _fx_wheel: Array = []
var _fx_smoke: CPUParticles3D
var _fx_mat: StandardMaterial3D

func _mk_fx(amount: int, life: float, size: float, grow: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	if _fx_mat == null:
		_fx_mat = StandardMaterial3D.new()
		_fx_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fx_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_fx_mat.vertex_color_use_as_albedo = true
		_fx_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fx_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var gt := GradientTexture2D.new()      # мягкое круглое пятно вместо квадрата
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		var gg := Gradient.new()
		gg.set_color(0, Color(1, 1, 1, 1))
		gg.set_color(1, Color(1, 1, 1, 0))
		gt.gradient = gg
		_fx_mat.albedo_texture = gt
	q.material = _fx_mat
	p.mesh = q
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.0 + grow
	var c := Curve.new()
	c.add_point(Vector2(0, 0.4))
	c.add_point(Vector2(1, 1.0 + grow))
	p.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.85))
	g.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

func _build_fx() -> void:
	for i in 6:
		var p := _mk_fx(16, 0.9, 0.34, 1.2)
		p.direction = Vector3(0, 1, 0.6)
		p.spread = 35.0
		p.gravity = Vector3(0, -7.0, 0)
		p.initial_velocity_min = 1.0
		p.initial_velocity_max = 3.0
		chassis.add_child(p)
		_fx_wheel.append(p)
	_fx_smoke = _mk_fx(26, 1.8, 0.45, 2.6)
	_fx_smoke.direction = Vector3(0, 1, 0.5)
	_fx_smoke.spread = 14.0
	_fx_smoke.gravity = Vector3(0, 0.5, 0)
	_fx_smoke.initial_velocity_min = 0.8
	_fx_smoke.initial_velocity_max = 1.6
	_fx_smoke.position = Vector3(1.08, 3.15, -1.35)
	chassis.add_child(_fx_smoke)

## Рёв дизеля пугает зверей: радиус растёт с оборотами и скоростью; хищники реже уходят.
var _scare_t := 0.0
func _scare(delta: float) -> void:
	if not driving or main.animals == null:
		return
	_scare_t -= delta
	if _scare_t > 0.0:
		return
	_scare_t = 0.6
	var r := 26.0 + (rpm - 700.0) / 1900.0 * 22.0 + absf(speed) * 1.5
	for a in main.animals.near(position, r):
		if a.dead or a.state == "flee" or a.state == "inlodge":
			continue
		if a.kind in ["wolf", "bear", "lynx", "wolverine"] and randf() < 0.6:
			continue
		a._flee_from(self, 8.0)

func _update_fx() -> void:
	if _fx_smoke == null:
		return
	var run := driving and not broken
	_fx_smoke.emitting = run
	var thr := _in_gas if driving else 0.0
	_fx_smoke.color = Color(0.2, 0.2, 0.2, 0.55 + 0.4 * thr) if thr > 0.5 else Color(0.62, 0.64, 0.68, 0.5)
	_fx_smoke.initial_velocity_max = 1.2 + thr * 1.8
	var sp := absf(speed)
	for i in 6:
		var p: CPUParticles3D = _fx_wheel[i]
		var lp := _wheel_pos(i)
		p.position = Vector3(lp.x, _hub[i] - 0.5, lp.y)
		var wet := _wd[i] > 0.04
		var slipping := _slip[i] > 1.0 and _in_gas > 0.2
		var on := false
		if _dig_t > 0.0:
			on = true
			p.color = Color(0.95, 0.97, 1.0, 0.8)
			p.initial_velocity_min = 1.5
			p.initial_velocity_max = 3.5
			p.direction = Vector3(0, 1, 0.2)
		elif wet and sp > 0.8:
			on = true
			p.color = Color(0.85, 0.93, 1.0, 0.8)
			p.initial_velocity_min = 1.5 + sp * 0.3
			p.initial_velocity_max = 3.0 + sp * 0.6
			p.direction = Vector3(0, 1, 0.3)
		elif driving and (slipping or extra_sink > 0.06):
			on = true
			var mud := _sd[i] < 0.12 or extra_sink > 0.18
			p.color = Color(0.36, 0.29, 0.22, 0.9) if mud else Color(0.95, 0.97, 1.0, 0.9)
			p.initial_velocity_min = 2.0
			p.initial_velocity_max = 5.0 + minf(sp, 6.0) * 0.4
			p.direction = Vector3(0, 1, 0.9)
		elif sp > 3.5 and _sd[i] > 0.05 and i >= 2:
			on = true
			p.color = Color(0.93, 0.95, 1.0, 0.55)
			p.initial_velocity_min = 0.6
			p.initial_velocity_max = 1.5 + sp * 0.15
			p.direction = Vector3(0, 0.8, 1.0)
		p.emitting = on

func _build_lights() -> void:
	# Фары: узкий дальний пучок + широкий ближний, наклонённый вниз — при виде сверху под 45° освещает землю перед машиной,
	# а не уходит «в горизонт» (раньше наклон -4° давал тонкую полоску).
	for sx in [-0.8, 0.8]:
		var far := SpotLight3D.new()
		far.position = Vector3(sx, 1.3, -3.95)
		far.rotation_degrees = Vector3(-9, 0, 0)
		far.spot_range = 48.0
		far.spot_angle = 26.0
		far.spot_attenuation = 1.0
		far.light_energy = 0.0
		far.light_specular = 0.2
		far.shadow_enabled = false
		add_child(far)
		_lights.append(far)
		var near := SpotLight3D.new()
		near.position = Vector3(sx, 1.2, -3.95)
		near.rotation_degrees = Vector3(-28, 0, 0)
		near.spot_range = 24.0
		near.spot_angle = 52.0
		near.spot_attenuation = 0.9
		near.light_energy = 0.0
		near.light_specular = 0.0
		near.shadow_enabled = false
		near.set_meta("near", true)
		add_child(near)
		_lights.append(near)

## Звук КамАЗа целиком в scripts/kamaz_sound.gd (ассет assets/audio/kamaz.ksnd, генератор tools/kamaz_sound_gen.py).
func _build_sound() -> void:
	_snd = SND.new()
	_snd.setup(self)

func _engine_sound() -> void:
	if _snd != null:
		_snd.update(self, get_process_delta_time())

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
	# За рулём на экране только: скорость, педали газа и тормоза, «Выйти» и стик руля (джойстик слева).
	# Передача, блокировка дифференциала, фары и печка — автоматические (см. _auto).
	_ui = CanvasLayer.new()
	_ui.layer = 6
	_ui.visible = false
	add_child(_ui)
	_lbl = Label.new()
	_lbl.anchor_left = 0.5
	_lbl.anchor_right = 0.5
	_lbl.offset_left = -330.0
	_lbl.offset_right = 330.0
	_lbl.offset_top = 14.0
	_lbl.add_theme_font_size_override("font_size", 30)
	_lbl.add_theme_color_override("font_color", UI.TEXT)
	_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_lbl)
	_p_gas = _pedal("gas", "Газ", -250.0, -430.0, 190.0, 330.0)
	_p_brake = _pedal("brake", "Тормоз", -480.0, -330.0, 210.0, 230.0)
	_p_exit = _pedal("exit", "Выйти", -330.0, -690.0, 270.0, 110.0)
	_p_exit.activated.connect(func() -> void:
		if driving:
			_leave())
	_b_dig = _pedal("exit", "Откопать", -620.0, -690.0, 270.0, 110.0)
	_b_dig.visible = false
	_b_dig.activated.connect(dig_out)
	_b_heat = _pedal("exit", "Печка: вкл", -620.0, -560.0, 270.0, 110.0)
	_b_heat.activated.connect(toggle_heater)

func _pedal(kind: String, cap: String, l: float, t: float, w: float, h: float) -> Control:
	var p: Control = PEDAL.new()
	p.kind = kind
	p.caption = cap
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = l
	p.offset_right = l + w
	p.offset_top = t
	p.offset_bottom = t + h
	_ui.add_child(p)
	return p

func _btn(parent: Control, t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(150, 64)
	b.focus_mode = Control.FOCUS_NONE
	INV.style_button(b, 22)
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
	if _boarding > 0.0:
		return ""
	if kunga != null and kunga.inside:
		return ""
	if main.hero != null and not main.hero.on_raft and main.hero.position.distance_to(position + Basis(Vector3.UP, yaw) * Vector3(0, 0, 5.2)) < 1.9:
		return "Войти в кунг"
	if main.hero != null and not main.hero.on_raft and main.hero.position.distance_to(position) < BOARD_R:
		return "Осмотреть КамАЗ" if broken else "Сесть в машину"
	return ""

func do_action() -> void:
	if not driving and action_label() == "Войти в кунг":
		kunga.enter()
		return
	if driving:
		_leave()
	else:
		_board()

func shift_gear() -> void:
	gear = 2 if gear == 1 else 1   # ручное переключение: понижающая/обычная; 4-ю включает автомат
	_refresh_ui()

func toggle_diff() -> void:
	diff_lock = not diff_lock
	_refresh_ui()
	if main != null:
		main._say("Блокировка дифференциалов %s" % ("включена: тяга по сумме сцепления всех колёс" if diff_lock else "выключена"))

## Обогрев кабины: печка работает при заведённом двигателе, пока герой в машине.
func warm_bonus() -> float:
	var w := 0.0
	if driving and heater and not broken:
		w = 0.8   # печка кабины реально прогревает: при -25 °C держит около 0.5 тепла (раньше +0.22 не хватало даже до «не мёрзнете»)
	if kunga != null:
		w = maxf(w, kunga.warm_bonus())
	return w

## Откопать колёса: ~5 с работы лопатой/руками, затем подкладка веток даёт сцепление.
func dig_out() -> void:
	if _dig_t > 0.0 or absf(speed) > 1.0:
		return
	_dig_t = 5.0
	_dig_nudge = _stall_t > 2.5 or stuck
	main._say("Откапываем колёса…")

func toggle_heater() -> void:
	heater = not heater
	if _b_heat != null:
		_b_heat.caption = "Печка: вкл" if heater else "Печка: выкл"
		_b_heat.queue_redraw()
	main._say("Печка включена: в кабине тепло" if heater else "Печка выключена")

func toggle_lights() -> void:
	lights_on = not lights_on
	_apply_lights()

func _apply_lights() -> void:
	for l in _lights:
		var sl := l as SpotLight3D
		sl.light_energy = (0.0 if not lights_on else (3.2 if sl.has_meta("near") else 5.0))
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
	if _boarding > 0.0:
		return
	# сначала дверь открывается, герой подходит и только потом садится
	_door_to[0] = 1.0
	_boarding = 0.75

func _board_done() -> void:
	driving = true
	heater = true      # печка включается сама при посадке; кнопка «Печка» — выключить
	if _b_heat != null:
		_b_heat.caption = "Печка: вкл"
	_block_off()
	_door_to[0] = 1.0
	_door_timer = 0.5      # сели — дверь закрывается
	var h = main.hero
	h.visible = false
	h.vel = Vector3.ZERO
	_ui.visible = true
	_refresh_ui()
	if main.mission != null:
		main.mission.on_board()
	main._say("Вы за рулём КамАЗа. Стик — руль, педали справа — газ и тормоз (удержать тормоз на месте — задний ход). Бензин: %d%%" % int(fuel / FUEL_MAX * 100.0))

func _leave() -> void:
	driving = false
	_ui.visible = false
	for p in [_p_gas, _p_brake, _p_exit, _b_dig]:
		if p != null:
			p.release_all()
	_in_gas = 0.0
	_steer_in = 0.0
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
	_hub_ok = false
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
	# стик — только руль (вправо/влево); газ и тормоз — отдельные педали, поэтому вывернутые колёса газ не отключают
	var sx := mv.x
	var ax := maxf(0.0, (absf(sx) - 0.06) / 0.94)
	_steer_in = clampf(signf(sx) * minf(1.0, ax * 1.1), -1.0, 1.0)
	var gas: float = _p_gas.value if _p_gas != null else 0.0
	var brk: float = _p_brake.value if _p_brake != null else 0.0
	# на месте: удержать тормоз ~0,6 с — переключение «вперёд ↔ назад» (на педали газа подпись «Назад»)
	if brk > 0.3 and absf(speed) < 0.3 and gas < 0.05:
		if not _rev_lock:
			_rev_hold += delta
			if _rev_hold > 0.6:
				reverse = not reverse
				_rev_lock = true
				_rev_hold = 0.0
	else:
		_rev_hold = 0.0
	if brk < 0.05:
		_rev_lock = false
	_in_gas = gas if fuel > 0.0 else 0.0
	_in_brake = brk
	_auto(delta)
	h.position = position + Vector3(0, 1.4, 0)
	h.visible = false
	h.vel = Vector3.ZERO

## Автоматика водителя: передача (1-я / 2-я / пониженная), блокировка дифференциала, фары по освещённости.
func _auto(delta: float) -> void:
	var v := absf(speed)
	_gear_t -= delta
	if _in_gas > 0.6 and v < 5.0 and _a_long < 0.04:
		_lowacc_t += delta
	else:
		_lowacc_t = maxf(0.0, _lowacc_t - delta * 2.0)
	var slope := 0.0
	var ng: Vector3 = main.ground_normal(position.x, position.z)
	slope = 1.0 - ng.y
	if _gear_t <= 0.0:
		var want := gear
		if gear == 2:
			if v < 1.9 or (snow_k > 0.75 and v < 4.5) or _lowacc_t > 0.8:
				want = 1
			elif v > 6.6 and snow_k < 0.3 and not stuck and slope < 0.05:
				want = 4
		elif gear == 4:
			if v < 4.3 or snow_k > 0.5 or stuck or slope > 0.08 or _lowacc_t > 0.6:
				want = 2
		elif gear == 1:
			if v > 3.3 and snow_k < 0.55 and not stuck and slope < 0.06:
				want = 2
			elif (_lowacc_t > 1.2 and v < 1.2) or stuck or (slope > 0.12 and v < 1.6):
				want = 3
		elif gear == 3:
			if v > 1.5 and slope < 0.10 and not stuck:
				want = 1
		if want != gear:
			gear = want
			_gear_t = 1.0
	# блокировка дифференциала: глубокий снег на малой скорости, буксование, подъём
	var need_lock := stuck or wheel_slip_max() > 1.0 or (snow_k > 0.35 and v < 4.0) or (slope > 0.08 and v < 3.0)
	if need_lock:
		_lock_t = 1.5
	else:
		_lock_t = maxf(0.0, _lock_t - delta)
	diff_lock = _lock_t > 0.0
	# фары: сумерки, ночь, метель
	_light_auto_t -= delta
	if _light_auto_t <= 0.0:
		_light_auto_t = 0.5
		var dark: bool = main.t_hours < 8.0 or main.t_hours > 16.2
		if dark != lights_on:
			toggle_lights()
		elif _lights.size() > 0 and (_lights[0] as SpotLight3D).light_energy != (5.0 if lights_on else 0.0):
			_apply_lights()   # состояние света всегда совпадает с флагом (раньше пучок мог остаться погашенным)
	# подписи педалей
	if _p_gas != null:
		_p_gas.caption = "Назад" if reverse else "Газ"
		_p_brake.caption = "Тормоз"
		_p_brake.sub = "держать — %s" % ("вперёд" if reverse else "назад") if absf(speed) < 0.3 and _in_gas < 0.05 else ""

var _dig_nudge := false
var _stall_t := 0.0     # газ нажат, а машина стоит (любая причина: снег, уклон, препятствие)
var _ice_t := 0.0
var _ice_br_t := 0.0    # после провала льда колёса в воде: сцепление хуже, время, с

func _stall_tick(dt: float) -> void:
	main.veg_lite = driving and absf(speed) > 2.0
	if driving and _in_gas > 0.3 and absf(speed) < 0.25 and _dig_t <= 0.0:
		_stall_t += dt
	else:
		_stall_t = maxf(0.0, _stall_t - dt * 2.0)

## Если после откапывания машина всё ещё упирается (кочка, ветка, край сугроба) — сдвигаем её на 1.5–3 м назад по колее.
func _unstick_nudge() -> void:
	var back := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
	for d in [2.0, 3.0, 1.2, 4.0]:
		var np: Vector3 = position + back * d
		np.y = main.ground_at(np.x, np.z)
		if not _hits(np, Basis(Vector3.UP, yaw)):
			position = np
			_stall_t = 0.0
			return

## Лёд не держит КамАЗ (9 т): над водой глубже ~0,25 м он трещит, а через секунду-другую проламывается.
func _ice_tick(dt: float) -> void:
	_ice_br_t = maxf(0.0, _ice_br_t - dt)
	if not driving or main.weather == null or float(main.weather.ice) < 0.85:
		_ice_t = 0.0
		return
	var over := false
	for i in 6:
		if _wd[i] > 0.25:
			over = true
	if not over or absf(speed) < 0.5 or _ice_br_t > 0.0:
		if not over:
			_ice_t = 0.0
		return
	if _ice_t == 0.0 and main.sfx != null:
		main.sfx.play_at("icecrack", position, 2.0, 0.7)
	_ice_t += dt
	if _ice_t > 1.2:
		_ice_t = 0.0
		_ice_br_t = 25.0
		extra_sink = maxf(extra_sink, 0.25)
		if main.sfx != null:
			main.sfx.play_at("icecrack", position, 6.0, 0.55)
		main._say("Лёд проломился под тяжестью КамАЗа! Колёса в воде — выбирайтесь назад на берег.")

func wheel_slip_max() -> float:
	var m := 0.0
	for i in 6:
		m = maxf(m, _slip[i])
	return m

func _process(delta: float) -> void:
	if main == null:
		return
	delta = minf(delta, 0.1)
	if _boarding > 0.0:
		_boarding -= delta
		var hh = main.hero
		if hh != null:
			var dp: Vector3 = position + Basis(Vector3.UP, yaw) * Vector3(-1.55, 0.0, -2.7)
			hh.position = hh.position.move_toward(Vector3(dp.x, hh.position.y, dp.z), 3.0 * delta)
		if _boarding <= 0.0:
			_board_done()
	if kunga != null and kunga.inside:
		return      # хозяин в кунге: машина стоит на месте (внутренняя локация висит над ней, физику не трогаем)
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
	_update_fx()
	_scare(delta)
	_stall_tick(delta)
	_ice_tick(delta)
	if _b_dig != null:
		_b_dig.visible = driving and (stuck or extra_sink > 0.08 or _dig_t > 0.0 or _stall_t > 2.5)
		_b_dig.caption = "Копаем…" if _dig_t > 0.0 else "Откопать"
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
func _sample_wheels(use_snow := true, dt := 0.0) -> void:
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
		var mk := 0.0
		if main.gen_ver >= 6:
			mk = main.hill_mud(wp.x, wp.z)     # «Холм»: мокрая глина — скользко, в ямах колёса тонут
		var sink := clampf(sd * 0.45 + extra_sink + mk * 0.16, 0.0, 0.45)
		var tgt: float = gh + R - sink - yref
		if dt <= 0.0 or not _hub_ok:
			_hub[i] = tgt
		else:
			# ступица не прыгает мгновенно (камень, бревно, край сугроба): подъём до 4 м/с, опускание до 7 м/с
			_hub[i] = move_toward(_hub[i], tgt, (4.0 if tgt > _hub[i] else 7.0) * dt)
		var wd := maxf(0.0, WATER_Y_LOCAL - gh)
		_wd[i] = wd
		_mu[i] = lerpf(0.72, 0.34, clampf(sd / 0.3, 0.0, 1.0)) * (1.0 - 0.35 * clampf(wd / 0.5, 0.0, 1.0)) * (1.0 - 0.3 * clampf(extra_sink / 0.3, 0.0, 1.0)) * (1.0 + 0.3 * clampf(_grip_t / 6.0, 0.0, 1.0)) * (0.55 if _ice_br_t > 0.0 and wd > 0.2 else 1.0) * (1.0 - 0.5 * mk)

func _step(dt: float, ruts := true) -> void:
	if not _blocks.is_empty():
		_block_off()          # свои круги-препятствия не должны мешать самой машине
		_block_pending = true
	var bas := Basis(Vector3.UP, yaw)
	if _dig_t > 0.0:
		# откапываем колёса: машина стоит на тормозе, яма вокруг колёс засыпается, под колёса — ветки
		_dig_t -= dt
		_in_gas = 0.0
		_in_brake = 1.0
		extra_sink = maxf(0.0, extra_sink - dt * 0.09)
		if _dig_t <= 0.0:
			extra_sink = 0.0
			_grip_t = 10.0
			main._say("Колёса откопаны, под них подложены ветки. Тихо, 1-я передача, без рывков")
			if _dig_nudge:
				_unstick_nudge()
	_grip_t = maxf(0.0, _grip_t - dt)
	_sample_wheels(true, dt)
	_hub_ok = true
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
			f = clampf(f, 0.0, 130000.0)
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
		roll_f += (0.03 + 0.5 * pow(maxf(sd_eff, 0.0), 1.2) + 0.12 * absf(steer_c) + 0.35 * _wd[i]) * _fz[i]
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
	var f_slope: float = MASS * G * n_g.y * n_g.dot(fwd)
	var slope_res := maxf(0.0, -f_slope * dir)       # составляющая веса против движения (подъём в сторону хода)
	stuck = absf(speed) < 0.6 and thr > 0.3 and (wheel_slip > 1.2 or absf(f_drive) <= (roll_f + slope_res) * 1.05)
	f_drive *= dir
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
	_a_long = clampf((speed - a_before) / dt, -6.0, 6.0)
	# руль
	var dmax: float = DELTA_MAX / (1.0 + 0.035 * speed * speed)
	var cmd := -_steer_in * dmax
	var rate := 0.85 if absf(cmd) > absf(steer_c) else 1.2
	steer_c = move_toward(steer_c, cmd, rate * dt)
	steer_c = clampf(steer_c, -dmax, dmax)
	var w_t := speed * tan(steer_c) / WB
	yaw_rate = lerpf(yaw_rate, w_t, 1.0 - exp(-5.0 * dt))
	# боковое трение: колёса держат до предела μN, дальше — снос
	var fric := cap_sum / MASS * 0.85 * sqrt(maxf(0.0, 1.0 - pow(minf(absf(f_drive) / maxf(cap_sum, 1.0), 1.0), 2.0)))
	var a_f := clampf(-v_lat * 14.0, -fric, fric)
	v_lat += (yaw_rate * speed + a_f) * dt
	_a_lat = clampf(a_f, -9.0, 9.0)
	yaw += yaw_rate * dt
	rotation.y = yaw
	# --- перемещение с проверкой препятствий ---
	var b2 := Basis(Vector3.UP, yaw)
	var vel := b2 * Vector3(v_lat, 0.0, -speed)
	var np := position + vel * dt
	if _hits(np, b2):
		speed = -speed * 0.1 if absf(speed) > 0.6 else 0.0
		v_lat *= 0.2
	else:
		position.x = np.x
		position.z = np.z
	# --- расход топлива ---
	if driving:
		fuel = maxf(0.0, fuel - (0.02 + 0.11 * thr * rpm / RPM_MAX) * dt)
	# --- кузов ---
	vy = clampf(vy + (sum_f / MASS - G) * dt, -6.0, 6.0)
	yc += vy * dt
	tx += _a_long * MASS * COG.y
	tz += MASS * _a_lat * COG.y
	pitch_v += tx / I_PITCH * dt
	roll_v += tz / I_ROLL * dt
	pitch_v *= exp(-0.6 * dt)
	roll_v *= exp(-0.6 * dt)
	pitch = clampf(pitch + pitch_v * dt, -0.45, 0.45)
	roll = clampf(roll + roll_v * dt, -0.4, 0.4)
	if absf(pitch) >= 0.45:
		pitch_v = 0.0
	if absf(roll) >= 0.4:
		roll_v = 0.0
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
	if gh < main.WATER_Y - 0.75:      # глубже ~0,75 м не проехать (брод — можно)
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
