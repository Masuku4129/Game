extends Node3D
## Кунг изнутри: «Войти в кунг» — герой в отдельной внутренней локации (как изба), камера сверху-спереди,
## стена, за которой стоит камера, прячется. Внутри: нары, стол с лавкой, дизельный отопитель, полка с аппаратурой.
## Отопитель расходует бензин машины, в кунге тепло даже без него (утеплённый кузов), но с ним — жарко.

const LAYER_IN := 2
const FLOOR_UP := 800.0
const IX := 1.1          # полуширина салона
const IZ := 2.3          # полудлина
const H := 2.0

var vehicle
var main: Node3D
var inside := false
var heater := false
var org := Vector3.ZERO
var root_i: Node3D
var _walls: Array = []
var _w_blockers: Dictionary
var _w_solids: Dictionary
var _w_seats: Dictionary
var _hero_layers := {}
var _old_dist := 8.0
var _env_i: Environment
var _fire: OmniLight3D
var _t := 0.0

func _mat(c: Color, rough := 0.9, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

func _box(parent: Node3D, pos: Vector3, size: Vector3, c: Color, emit := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c, 0.9, emit)
	mi.position = pos
	parent.add_child(mi)
	return mi

func _wall(parent: Node3D, pos: Vector3, size: Vector3, nrm: Vector3, dist: float) -> void:
	var w := _box(parent, pos, size, Color(0.5, 0.47, 0.38))
	w.set_meta("nrm", nrm)
	w.set_meta("dist", dist)
	_walls.append(w)

## Геометрия салона (местные координаты, пол на y=0, дверь в +Z).
func _build_room() -> Node3D:
	var r := Node3D.new()
	_walls.clear()
	_box(r, Vector3(0, -0.04, 0), Vector3(IX * 2 + 0.2, 0.08, IZ * 2 + 0.2), Color(0.42, 0.33, 0.24))
	_wall(r, Vector3(0, H * 0.5, -IZ - 0.04), Vector3(IX * 2 + 0.2, H, 0.08), Vector3(0, 0, -1), IZ)
	_wall(r, Vector3(0, H * 0.5, IZ + 0.04), Vector3(IX * 2 + 0.2, H, 0.08), Vector3(0, 0, 1), IZ)
	_wall(r, Vector3(-IX - 0.04, H * 0.5, 0), Vector3(0.08, H, IZ * 2), Vector3(-1, 0, 0), IX)
	_wall(r, Vector3(IX + 0.04, H * 0.5, 0), Vector3(0.08, H, IZ * 2), Vector3(1, 0, 0), IX)
	# окна: светлые панели на боковых стенах
	for sx in [-1.0, 1.0]:
		for zz in [-1.2, 0.2, 1.4]:
			var wn := _box(r, Vector3(sx * (IX - 0.01), 1.35, zz), Vector3(0.03, 0.42, 0.62), Color(0.55, 0.68, 0.78), 0.5)
			wn.set_meta("glass", true)
	# нары справа: нижняя и верхняя полки
	_box(r, Vector3(0.62, 0.42, -1.2), Vector3(0.9, 0.08, 2.0), Color(0.36, 0.26, 0.17))
	_box(r, Vector3(0.62, 0.5, -1.2), Vector3(0.84, 0.1, 1.9), Color(0.33, 0.38, 0.3))
	_box(r, Vector3(0.62, 1.25, -1.2), Vector3(0.9, 0.08, 2.0), Color(0.36, 0.26, 0.17))
	_box(r, Vector3(0.62, 1.33, -1.2), Vector3(0.84, 0.1, 1.9), Color(0.4, 0.3, 0.28))
	# стол и лавка слева
	_box(r, Vector3(-0.62, 0.74, -0.3), Vector3(0.62, 0.05, 1.1), Color(0.5, 0.38, 0.24))
	_box(r, Vector3(-0.62, 0.37, -0.3), Vector3(0.08, 0.74, 0.9), Color(0.3, 0.22, 0.15))
	_box(r, Vector3(-0.2, 0.42, -0.3), Vector3(0.3, 0.05, 1.1), Color(0.42, 0.31, 0.2))
	# аппаратура метеостанции на задней стенке: стойка с индикаторами
	_box(r, Vector3(-0.2, 1.0, -IZ + 0.22), Vector3(1.5, 1.4, 0.36), Color(0.18, 0.2, 0.2))
	for i in 6:
		_box(r, Vector3(-0.78 + i * 0.22, 1.5, -IZ + 0.41), Vector3(0.1, 0.05, 0.02), Color(0.3, 0.9, 0.4) if i % 2 == 0 else Color(0.95, 0.7, 0.2), 1.4)
	_box(r, Vector3(-0.2, 1.05, -IZ + 0.41), Vector3(1.1, 0.35, 0.02), Color(0.1, 0.3, 0.2), 0.6)
	# отопитель (дизельный, «Планар»): корпус и труба
	var st := _box(r, Vector3(-0.8, 0.3, 1.55), Vector3(0.36, 0.6, 0.36), Color(0.22, 0.22, 0.24))
	st.name = "heater"
	_box(r, Vector3(-0.8, 1.2, 1.55), Vector3(0.07, 1.3, 0.07), Color(0.16, 0.16, 0.17))
	_fire = OmniLight3D.new()
	_fire.position = Vector3(-0.55, 0.45, 1.55)
	_fire.light_color = Color(1.0, 0.55, 0.25)
	_fire.omni_range = 3.0
	_fire.light_energy = 0.0
	r.add_child(_fire)
	# плафон и общий свет
	var rl := OmniLight3D.new()
	rl.name = "room_light"
	rl.position = Vector3(0, 1.8, 0)
	rl.light_color = Color(1.0, 0.82, 0.58)
	rl.omni_range = 6.0
	rl.light_energy = 1.1
	r.add_child(rl)
	_box(r, Vector3(0, 1.93, 0), Vector3(0.3, 0.05, 0.12), Color(1.0, 0.9, 0.7), 2.0)
	return r

func _set_layers(n: Node, m: int, store: bool) -> void:
	if n is VisualInstance3D:
		if store:
			_hero_layers[n] = (n as VisualInstance3D).layers
		(n as VisualInstance3D).layers = m
		if n is Light3D:
			(n as Light3D).light_cull_mask = m
	for c in n.get_children():
		_set_layers(c, m, store)

func _blk(lx: float, lz: float, r: float) -> void:
	var w := org + Vector3(lx, 0, lz)
	var k := Vector2i(floori(w.x / 8.0), floori(w.z / 8.0))
	if not main.blockers.has(k):
		main.blockers[k] = []
	main.blockers[k].append(Vector3(w.x, w.z, r))

func _register() -> void:
	main.blockers.clear()
	main.solids.clear()
	main.seats.clear()
	var z := -IZ
	while z <= IZ + 0.01:
		_blk(-IX, z, 0.2)
		_blk(IX, z, 0.2)
		z += 0.4
	var x := -IX
	while x <= IX + 0.01:
		_blk(x, -IZ, 0.2)
		if absf(x) > 0.55:
			_blk(x, IZ, 0.2)
		x += 0.4
	_blk(0.0, IZ + 0.15, 0.5)
	var bz := -2.1
	while bz <= -0.3:                    # нары
		_blk(0.6, bz, 0.42)
		bz += 0.45
	_blk(-0.62, -0.6, 0.38)              # стол
	_blk(-0.62, 0.0, 0.38)
	_blk(-0.8, 1.55, 0.3)                # отопитель
	_blk(-0.2, -IZ + 0.3, 0.5)           # стойка
	var fx := -1.0
	while fx <= 1.01:
		var fz := -2.4
		while fz <= 2.5:
			main._add_solid([2, org + Vector3(fx, 0, fz), Vector3.ZERO, 0.8, 0.0])
			fz += 1.0
		fx += 1.0

func enter() -> void:
	if inside or vehicle.driving:
		return
	inside = true
	org = Vector3(vehicle.position.x, vehicle.position.y + FLOOR_UP, vehicle.position.z)
	root_i = _build_room()
	root_i.position = org
	add_child(root_i)
	_set_layers(root_i, LAYER_IN, false)
	_w_blockers = main.blockers
	_w_solids = main.solids
	_w_seats = main.seats
	main.blockers = {}
	main.solids = {}
	main.seats = {}
	_register()
	var hero: Node3D = main.hero
	hero.position = org + Vector3(0, 0, IZ - 0.9)
	hero.body.rotation.y = PI
	hero.vel = Vector3.ZERO
	_set_layers(hero, LAYER_IN, true)
	var rig = main.rig
	_old_dist = rig.distance
	rig.distance = 6.0
	rig.position = hero.position
	rig.rotation.y = 0.0
	rig.cam.cull_mask = LAYER_IN
	_env_i = main.camp.cabin_ctl._make_env()
	_env_i.ambient_light_energy = 0.5
	_env_i.ambient_light_color = Color(0.7, 0.66, 0.6)
	rig.cam.environment = _env_i
	for p in [main.weather.rain, main.weather.flakes]:
		if p != null:
			p.visible = false
	main._say("В кунге: тепло и сухо. Нары, стол, отопитель.")

func leave() -> void:
	if not inside:
		return
	inside = false
	var hero: Node3D = main.hero
	if hero.state == "sit":
		hero._stand_up()
	for n in _hero_layers:
		if is_instance_valid(n):
			(n as VisualInstance3D).layers = int(_hero_layers[n])
	_hero_layers.clear()
	main.blockers = _w_blockers
	main.solids = _w_solids
	main.seats = _w_seats
	if root_i != null:
		root_i.queue_free()
		root_i = null
	var rig = main.rig
	rig.cam.cull_mask = 0xFFFFF
	rig.cam.environment = null
	rig.distance = _old_dist
	var p := outside_pos()
	hero.position = p
	hero.body.rotation.y = vehicle.yaw
	hero.vel = Vector3.ZERO
	rig.position = p
	for q in [main.weather.rain, main.weather.flakes]:
		if q != null:
			q.visible = true

## Точка снаружи у задней двери кунга.
func outside_pos() -> Vector3:
	var p: Vector3 = vehicle.position + Basis(Vector3.UP, vehicle.yaw) * Vector3(0, 0, 5.4)
	p.y = main.ground_at(p.x, p.z)
	return p

func warm_bonus() -> float:
	if not inside:
		return 0.0
	return 0.3 + (0.25 if heater and vehicle.fuel > 0.0 else 0.0)

func toggle_heater() -> void:
	heater = not heater
	main._say("Отопитель включён: расходует бензин" if heater else "Отопитель выключен")

func actions() -> Array:
	var out: Array = []
	var lp: Vector3 = main.hero.position - org
	if lp.z > IZ - 1.3 and absf(lp.x) < 0.9:
		out.append(["Выйти", leave])
	if Vector2(lp.x + 0.8, lp.z - 1.55).length() < 1.3:
		out.append(["Отопитель: " + ("выключить" if heater else "включить"), toggle_heater])
	if lp.x > 0.0 and lp.z < -0.2 and lp.z > -2.4:
		out.append(["Спать", func(): main.camp.sleep(0.75)])
	if lp.x < -0.1 and lp.z > -1.2 and lp.z < 0.6:
		out.append(["Поесть за столом", func(): main.camp.ui.open_table()])
	return out

func _process(delta: float) -> void:
	_t += delta
	if heater and vehicle.fuel > 0.0:
		vehicle.fuel = maxf(0.0, vehicle.fuel - vehicle.FUEL_MAX * 0.00003 * delta)
		if vehicle.fuel <= 0.0:
			heater = false
	if not inside or root_i == null:
		return
	if _fire != null:
		_fire.light_energy = (0.7 + 0.2 * sin(_t * 9.0)) if heater else 0.0
	var cp: Vector3 = main.rig.cam.global_position - org
	for w: Node3D in _walls:
		var nrm: Vector3 = w.get_meta("nrm")
		w.visible = cp.dot(nrm) < float(w.get_meta("dist")) + 0.2
