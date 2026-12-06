extends Node3D
## Полярная станция в конце дороги (карта «Станция»): жилой корпус с отдельным внутренним помещением (как изба и кунг),
## радиомачта с красными огнями, метеобудка, цистерна и бочки, сарай, ограда. Снаружи — на площадке рядом с (0, −665);
## внутри герой уходит в отдельную комнату высоко над миром, камера сверху, ближняя стена прячется.
## Внутри: радиорубка с журналом, нары, печь, стол, шкафы с припасами (разово).

const LAYER_IN := 2
const FLOOR_UP := 900.0
const IX := 4.0          # полуширина комнаты
const IZ := 2.8          # полуглубина
const H := 2.7
const DOOR_X := -2.0     # дверь в южной стене (+Z), и снаружи, и внутри

const LOG := [
	"Журнал смены. 12 ноября. Давление 731, ветер западный 3 м/с. Дизель работает ровно. Связь со «Станцией-2» в 06:00 и 18:00.",
	"Журнал. 19 ноября. Приборы расходятся: барограф пишет падение, хотя небо чистое. Лаборант перенёс самописец в сени — то же самое.",
	"Журнал. 27 ноября. В 03:10 радио само включилось на пустой частоте. Дыхание, потом счёт. Записал на ленту. Лента утром чистая.",
	"Журнал. 2 декабря. Следы вокруг станции ведут к дверям и не уходят обратно. Следов у нас — два человека. Следов на снегу — больше.",
	"Журнал. 5 декабря. Связи нет с 18:00. Собаки не заходят во двор. Мачта горит красным, хотя лампы мы отключили. Если кто-то читает — идите по дороге, не сходя с неё.",
]

var main: Node3D
var inside := false
var base_y := 0.0
var org := Vector3.ZERO
var spos := Vector2(0.0, -665.0)
var root_i: Node3D
var _walls: Array = []
var _w_blockers: Dictionary
var _w_solids: Dictionary
var _w_seats: Dictionary
var _hero_layers := {}
var _old_dist := 8.0
var _env_i: Environment
var _stove: OmniLight3D
var _t := 0.0
var _lamps: Array = []
var stove_t := 0.0       # секунд горения печи
var log_i := 0
var looted := {}         # id шкафа -> true

func _mat(c: Color, rough := 0.9, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

func _box(parent: Node3D, pos: Vector3, size: Vector3, c: Color, emit := 0.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c, 0.9, emit)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, pos: Vector3, r: float, h: float, c: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = _mat(c, 0.7)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

# ---------- снаружи ----------

func setup(m: Node3D) -> void:
	main = m
	name = "Station"
	spos = main.road.STATION_POS
	base_y = float(main.road.plats[1][3])
	position = Vector3(spos.x, base_y, spos.y)
	_build_exterior()
	main.wscene.ready_hooks.append(_on_chunk)
	for k in main.wscene.tiles:
		_on_chunk(k, main.wscene.tiles[k])

func _build_exterior() -> void:
	var wall := Color(0.36, 0.40, 0.36)
	var snow := Color(0.9, 0.93, 0.97)
	var dark := Color(0.16, 0.17, 0.18)
	# фундамент и корпус 12×7, высота 3,2; дверь в южной стене (z=+3,5) на x=−2
	_box(self, Vector3(0, 0.15, 0), Vector3(12.6, 0.3, 7.6), Color(0.3, 0.3, 0.3))
	_box(self, Vector3(0, 1.9, -3.5), Vector3(12.0, 3.2, 0.3), wall)
	_box(self, Vector3(-5.85, 1.9, 0), Vector3(0.3, 3.2, 7.0), wall)
	_box(self, Vector3(5.85, 1.9, 0), Vector3(0.3, 3.2, 7.0), wall)
	_box(self, Vector3(-4.25, 1.9, 3.5), Vector3(3.5, 3.2, 0.3), wall)      # южная стена слева от двери (x −6..−2.5)
	_box(self, Vector3(1.75, 1.9, 3.5), Vector3(7.5, 3.2, 0.3), wall)       # справа от двери (x −1.5..6)
	_box(self, Vector3(DOOR_X, 3.05, 3.5), Vector3(1.0, 0.5, 0.3), wall)    # перемычка над дверью
	_box(self, Vector3(DOOR_X, 1.2, 3.35), Vector3(0.9, 2.2, 0.08), Color(0.22, 0.14, 0.1))   # открытая тёмная дверь-проём
	# окна: тёплый свет
	for wx in [1.0, 3.2, 5.0]:
		_box(self, Vector3(wx, 1.9, 3.66), Vector3(0.9, 0.8, 0.04), Color(1.0, 0.78, 0.45), 1.6)
	for wx in [-4.0, -1.0, 2.0]:
		_box(self, Vector3(wx, 1.9, -3.66), Vector3(0.9, 0.8, 0.04), Color(0.55, 0.8, 1.0), 0.9)
	# двускатная крыша с шапкой снега
	for sg in [-1.0, 1.0]:
		_box(self, Vector3(0, 4.2, sg * 2.0), Vector3(12.8, 0.18, 4.4), dark, 0.0, Vector3(sg * 0.42, 0, 0))
		_box(self, Vector3(0, 4.33, sg * 2.0), Vector3(12.9, 0.12, 4.5), snow, 0.0, Vector3(sg * 0.42, 0, 0))
	_box(self, Vector3(3.5, 5.0, -1.0), Vector3(0.7, 2.2, 0.7), Color(0.3, 0.27, 0.25))     # труба
	# навес и крыльцо
	_box(self, Vector3(DOOR_X, 2.9, 4.4), Vector3(2.6, 0.12, 1.8), dark)
	for sx in [-1.2, 1.2]:
		_box(self, Vector3(DOOR_X + sx, 1.45, 5.1), Vector3(0.12, 2.9, 0.12), Color(0.3, 0.22, 0.15))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(DOOR_X, 2.6, 4.6)
	lamp.light_color = Color(1.0, 0.8, 0.5)
	lamp.omni_range = 9.0
	lamp.light_energy = 1.0
	add_child(lamp)
	_box(self, Vector3(DOOR_X + 0.9, 2.6, 4.2), Vector3(0.18, 0.18, 0.18), Color(1.0, 0.85, 0.5), 2.5)
	# радиомачта: решётчатая, красные огни
	var mx := 9.5
	var mz := -4.5
	for cx in [-0.4, 0.4]:
		for cz in [-0.4, 0.4]:
			_box(self, Vector3(mx + cx, 11.0, mz + cz), Vector3(0.1, 22.0, 0.1), Color(0.55, 0.57, 0.6))
	for yy in range(1, 22, 3):
		_box(self, Vector3(mx, float(yy), mz - 0.4), Vector3(0.9, 0.05, 0.05), Color(0.5, 0.52, 0.55))
		_box(self, Vector3(mx, float(yy), mz + 0.4), Vector3(0.9, 0.05, 0.05), Color(0.5, 0.52, 0.55))
	for ly in [10.0, 21.5]:
		var lm := _box(self, Vector3(mx, ly, mz), Vector3(0.3, 0.3, 0.3), Color(1.0, 0.1, 0.05), 3.0)
		_lamps.append(lm)
	var ml := OmniLight3D.new()
	ml.position = Vector3(mx, 21.5, mz)
	ml.light_color = Color(1.0, 0.2, 0.1)
	ml.omni_range = 14.0
	ml.light_energy = 1.2
	add_child(ml)
	_lamps.append(ml)
	# метеобудка на ножках и флюгер
	_box(self, Vector3(-9.0, 1.4, 4.0), Vector3(1.0, 0.9, 0.7), Color(0.92, 0.93, 0.9))
	for lx in [-0.4, 0.4]:
		for lz in [-0.25, 0.25]:
			_box(self, Vector3(-9.0 + lx, 0.5, 4.0 + lz), Vector3(0.08, 1.0, 0.08), Color(0.8, 0.8, 0.78))
	_box(self, Vector3(-9.0, 2.5, 4.0), Vector3(0.05, 1.2, 0.05), Color(0.6, 0.6, 0.62))
	_box(self, Vector3(-9.0, 3.1, 4.0), Vector3(0.9, 0.05, 0.05), Color(0.7, 0.2, 0.15))
	# цистерна на опорах, бочки
	_cyl(self, Vector3(9.0, 1.2, 5.5), 1.0, 4.0, Color(0.5, 0.2, 0.15), Vector3(0, 0, PI * 0.5))
	for sx in [-1.4, 1.4]:
		_box(self, Vector3(9.0 + sx, 0.5, 5.5), Vector3(0.3, 1.0, 1.5), Color(0.25, 0.25, 0.27))
	for i in 4:
		_cyl(self, Vector3(6.2 + (i % 2) * 0.9, 0.6, 7.5 + (i / 2) * 0.9), 0.38, 1.1, Color(0.2, 0.35, 0.5) if i % 2 == 0 else Color(0.5, 0.2, 0.15))
	# сарай-дизельная
	_box(self, Vector3(-9.5, 1.5, -2.5), Vector3(4.0, 3.0, 3.2), Color(0.3, 0.3, 0.28))
	_box(self, Vector3(-9.5, 3.25, -2.5), Vector3(4.4, 0.18, 3.6), dark)
	_box(self, Vector3(-9.5, 3.4, -2.5), Vector3(4.5, 0.12, 3.7), snow)
	_box(self, Vector3(-9.5, 1.3, -0.88), Vector3(1.4, 2.2, 0.06), Color(0.55, 0.78, 1.0), 0.8)   # синяя щель двери: что-то горит внутри
	# приборная площадка и ограда из столбиков с проволокой
	for i in 14:
		var a := TAU * float(i) / 14.0
		var fx := cos(a) * 17.0
		var fz := sin(a) * 17.0
		if Vector2(fx, fz).distance_to(Vector2(DOOR_X, 17.0)) < 5.0 or Vector2(fx, fz).distance_to(Vector2(0.0, 17.0)) < 6.0:
			continue
		_box(self, Vector3(fx, 0.9, fz), Vector3(0.14, 1.8, 0.14), Color(0.34, 0.25, 0.17))
	# collision
	# (регистрируется при загрузке чанка станции — _on_chunk)

func _on_chunk(k: Vector2i, _t2: Dictionary) -> void:
	var c0 := Vector2i(floori((spos.x - 20.0) / 128.0), floori((spos.y - 20.0) / 128.0))
	var c1 := Vector2i(floori((spos.x + 20.0) / 128.0), floori((spos.y + 20.0) / 128.0))
	if k.x < c0.x or k.x > c1.x or k.y < c0.y or k.y > c1.y:
		return
	_register_exterior(k)

func _wblk(lx: float, lz: float, r: float, k: Vector2i) -> void:
	var w := Vector2(spos.x + lx, spos.y + lz)
	if Vector2i(floori(w.x / 128.0), floori(w.y / 128.0)) != k:
		return
	main._add_blocker(w.x, w.y, r)

func _register_exterior(k: Vector2i) -> void:
	var x := -6.0
	while x <= 6.0:
		_wblk(x, -3.5, 0.35, k)
		if x < -2.6 or x > -1.4:
			_wblk(x, 3.5, 0.35, k)
		x += 0.6
	var z := -3.5
	while z <= 3.5:
		_wblk(-5.9, z, 0.35, k)
		_wblk(5.9, z, 0.35, k)
		z += 0.6
	_wblk(9.5, -4.5, 0.8, k)           # мачта
	_wblk(-9.0, 4.0, 0.7, k)           # метеобудка
	for cx in [-1.4, 0.0, 1.4]:
		_wblk(9.0 + cx, 5.5, 0.9, k)   # цистерна
	for i in 4:
		_wblk(6.2 + (i % 2) * 0.9, 7.5 + (i / 2) * 0.9, 0.4, k)
	for cx in [-1.8, -0.6, 0.6, 1.8]:
		_wblk(-9.5 + cx, -2.5, 1.2, k)  # сарай
		_wblk(-9.5 + cx, -3.4, 1.0, k)

# ---------- вход ----------

func door_world() -> Vector3:
	return Vector3(spos.x + DOOR_X, base_y, spos.y + 4.2)

func action_label() -> String:
	if inside or main.hero == null or main.hero.on_raft:
		return ""
	var hp: Vector3 = main.hero.position
	if Vector2(hp.x - (spos.x + DOOR_X), hp.z - (spos.y + 4.0)).length() < 1.8 and absf(hp.y - base_y) < 2.5:
		return "Войти на станцию"
	# контейнеры мест вдоль дороги (route_sites.gd): общая система обыска и сохранения — looted
	if main.route != null:
		return main.route.action_label()
	return ""

func do_action() -> void:
	var lb := action_label()
	if lb == "":
		return
	if lb == "Войти на станцию":
		enter()
	elif main.route != null:
		main.route.do_action()

func _hall() -> Node3D:
	var r := Node3D.new()
	_walls.clear()
	var wc := Color(0.46, 0.5, 0.45)
	_box(r, Vector3(0, -0.04, 0), Vector3(IX * 2 + 0.2, 0.08, IZ * 2 + 0.2), Color(0.35, 0.29, 0.23))
	var specs := [
		[Vector3(0, H * 0.5, -IZ - 0.04), Vector3(IX * 2 + 0.2, H, 0.08), Vector3(0, 0, -1), IZ],
		[Vector3(0, H * 0.5, IZ + 0.04), Vector3(IX * 2 + 0.2, H, 0.08), Vector3(0, 0, 1), IZ],
		[Vector3(-IX - 0.04, H * 0.5, 0), Vector3(0.08, H, IZ * 2), Vector3(-1, 0, 0), IX],
		[Vector3(IX + 0.04, H * 0.5, 0), Vector3(0.08, H, IZ * 2), Vector3(1, 0, 0), IX],
	]
	for sp in specs:
		var w := _box(r, sp[0], sp[1], wc)
		w.set_meta("nrm", sp[2])
		w.set_meta("dist", sp[3])
		_walls.append(w)
	# дверной проём в южной стене: светлая полоса
	_box(r, Vector3(DOOR_X, 1.0, IZ - 0.02), Vector3(0.9, 2.0, 0.04), Color(0.75, 0.82, 0.9), 0.7)
	# радиорубка у северной стены: стол, приёмники, журнал
	_box(r, Vector3(1.8, 0.75, -IZ + 0.5), Vector3(3.6, 0.06, 0.9), Color(0.42, 0.3, 0.2))
	_box(r, Vector3(1.8, 0.37, -IZ + 0.5), Vector3(3.4, 0.74, 0.7), Color(0.3, 0.22, 0.16))
	_box(r, Vector3(1.8, 1.35, -IZ + 0.2), Vector3(3.2, 1.1, 0.3), Color(0.15, 0.17, 0.17))
	for i in 7:
		_box(r, Vector3(0.5 + i * 0.45, 1.65, -IZ + 0.36), Vector3(0.1, 0.05, 0.02), Color(0.3, 0.9, 0.4) if i % 2 == 0 else Color(0.95, 0.65, 0.2), 1.5)
	_box(r, Vector3(1.8, 1.25, -IZ + 0.36), Vector3(2.4, 0.4, 0.02), Color(0.1, 0.35, 0.25), 0.7)
	_box(r, Vector3(0.7, 0.8, -IZ + 0.6), Vector3(0.4, 0.03, 0.3), Color(0.85, 0.82, 0.7))    # журнал
	# нары вдоль западной стены
	for i in 2:
		_box(r, Vector3(-IX + 0.6, 0.45 + i * 0.8, -0.6), Vector3(1.0, 0.08, 2.4), Color(0.34, 0.25, 0.17))
		_box(r, Vector3(-IX + 0.6, 0.53 + i * 0.8, -0.6), Vector3(0.94, 0.1, 2.3), Color(0.33, 0.38, 0.3) if i == 0 else Color(0.4, 0.3, 0.28))
	# стол и лавки по центру
	_box(r, Vector3(0.2, 0.74, 0.7), Vector3(1.6, 0.05, 0.8), Color(0.5, 0.38, 0.24))
	_box(r, Vector3(0.2, 0.37, 0.7), Vector3(0.15, 0.74, 0.6), Color(0.3, 0.22, 0.15))
	for sz in [0.1, 1.3]:
		_box(r, Vector3(0.2, 0.42, sz), Vector3(1.5, 0.05, 0.3), Color(0.42, 0.31, 0.2))
	# печь у восточной стены
	_box(r, Vector3(IX - 0.5, 0.55, 0.6), Vector3(0.8, 1.1, 0.8), Color(0.22, 0.2, 0.2))
	_box(r, Vector3(IX - 0.5, 1.9, 0.6), Vector3(0.16, 1.7, 0.16), Color(0.16, 0.16, 0.17))
	_stove = OmniLight3D.new()
	_stove.position = Vector3(IX - 1.1, 0.5, 0.6)
	_stove.light_color = Color(1.0, 0.55, 0.25)
	_stove.omni_range = 4.5
	_stove.light_energy = 0.0
	r.add_child(_stove)
	# шкафы у восточной стены (северная часть)
	for i in 2:
		_box(r, Vector3(IX - 0.4, 1.0, -1.7 + i * 0.9), Vector3(0.6, 2.0, 0.8), Color(0.28, 0.3, 0.27))
	var rl := OmniLight3D.new()
	rl.position = Vector3(0, 2.3, 0)
	rl.light_color = Color(1.0, 0.86, 0.62)
	rl.omni_range = 8.0
	rl.light_energy = 1.1
	r.add_child(rl)
	_box(r, Vector3(0, 2.62, 0), Vector3(0.4, 0.05, 0.15), Color(1.0, 0.9, 0.7), 2.0)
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

func _register_interior() -> void:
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
		if absf(x - DOOR_X) > 0.65:
			_blk(x, IZ, 0.2)
		x += 0.4
	_blk(DOOR_X, IZ + 0.2, 0.5)
	var bz := -1.7
	while bz <= 0.5:                      # нары
		_blk(-IX + 0.6, bz, 0.5)
		bz += 0.5
	var rx := 0.3
	while rx <= 3.4:                      # радиостол
		_blk(rx, -IZ + 0.5, 0.45)
		rx += 0.6
	_blk(0.2, 0.7, 0.55)                  # стол
	_blk(1.0, 0.7, 0.4)
	_blk(-0.6, 0.7, 0.4)
	_blk(IX - 0.5, 0.6, 0.55)             # печь
	_blk(IX - 0.4, -1.7, 0.45)            # шкафы
	_blk(IX - 0.4, -0.8, 0.45)
	var fx := -4.0
	while fx <= 4.01:
		var fz := -2.9
		while fz <= 3.0:
			main._add_solid([2, org + Vector3(fx, 0, fz), Vector3.ZERO, 0.8, 0.0])
			fz += 1.0
		fx += 1.0

func enter() -> void:
	if inside:
		return
	inside = true
	org = Vector3(spos.x, base_y + FLOOR_UP, spos.y)
	root_i = _hall()
	root_i.top_level = true     # станция стоит на площадке мира: комната висит над ней в мировых координатах
	root_i.position = org
	add_child(root_i)
	_set_layers(root_i, LAYER_IN, false)
	_w_blockers = main.blockers
	_w_solids = main.solids
	_w_seats = main.seats
	main.blockers = {}
	main.solids = {}
	main.seats = {}
	_register_interior()
	var hero: Node3D = main.hero
	hero.position = org + Vector3(DOOR_X, 0, IZ - 1.0)
	hero.body.rotation.y = PI
	hero.vel = Vector3.ZERO
	_set_layers(hero, LAYER_IN, true)
	var rig = main.rig
	_old_dist = rig.distance
	rig.distance = 7.5
	rig.position = hero.position
	rig.rotation.y = 0.0
	rig.cam.cull_mask = LAYER_IN
	_env_i = main.camp.cabin_ctl._make_env()
	_env_i.ambient_light_energy = 0.5
	_env_i.ambient_light_color = Color(0.7, 0.68, 0.64)
	rig.cam.environment = _env_i
	for p in [main.weather.rain, main.weather.flakes]:
		if p != null:
			p.visible = false
	main._say("Станция. Тихо. На столе открыт журнал смены.")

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
	hero.body.rotation.y = 0.0
	hero.vel = Vector3.ZERO
	rig.position = p
	for q in [main.weather.rain, main.weather.flakes]:
		if q != null:
			q.visible = true

func outside_pos() -> Vector3:
	var p := Vector3(spos.x + DOOR_X, 0.0, spos.y + 5.6)
	p.y = main.ground_at(p.x, p.z)
	return p

func warm_bonus() -> float:
	if not inside:
		return 0.0
	return 0.3 + (0.3 if stove_t > 0.0 else 0.0)

func _stoke() -> void:
	var have: int = int(main.inv.get("firewood", 0))
	if have <= 0:
		main._say("Нет дров. Топить нечем")
		return
	main.inv["firewood"] = have - 1
	if main.inv["firewood"] <= 0:
		main.inv.erase("firewood")
	stove_t += 600.0
	main._say("Печь растоплена")

func _read_log() -> void:
	main._say(String(LOG[log_i % LOG.size()]))
	log_i += 1

func _search(id: String, items: Dictionary, label: String) -> void:
	if looted.has(id):
		main._say("Здесь уже пусто")
		return
	looted[id] = true
	var parts: Array = []
	for k in items:
		main.inventory.add_item(String(k), int(items[k]))
		parts.append("%s ×%d" % [String(preload("res://scripts/items.gd").DEF.get(k, {}).get("name", k)), int(items[k])])
	main._say("%s: %s" % [label, ", ".join(parts)])

func actions() -> Array:
	var out: Array = []
	var lp: Vector3 = main.hero.position - org
	if lp.z > IZ - 1.4 and absf(lp.x - DOOR_X) < 1.2:
		out.append(["Выйти", leave])
	if lp.x > IX - 1.8 and absf(lp.z - 0.6) < 1.3:
		out.append(["Печь: подбросить дров", _stoke])
	if lp.z < -IZ + 1.5 and lp.x > -0.4:
		out.append(["Читать журнал смены", _read_log])
	if lp.x < -IX + 2.0 and lp.z < 0.8 and lp.z > -2.4:
		out.append(["Спать", func(): main.camp.sleep(0.85)])
	if absf(lp.x - 0.2) < 1.8 and lp.z > -0.2 and lp.z < 2.0:
		out.append(["Поесть за столом", func(): main.camp.ui.open_table()])
	if lp.x > IX - 1.8 and lp.z < -0.6 and lp.z > -2.5:
		if lp.z < -1.25:
			out.append(["Обыскать шкаф (аптечка)", func(): _search("med", {"bandage": 3, "salve": 1}, "В шкафу")])
		else:
			out.append(["Обыскать шкаф (склад)", func(): _search("store", {"pemmican": 2, "firewood": 6, "torch": 2, "rifle_round": 4}, "На полках")])
	return out

func _process(delta: float) -> void:
	_t += delta
	if stove_t > 0.0:
		stove_t = maxf(0.0, stove_t - delta)
	# красные огни мачты мигают, как у настоящей радиомачты
	var on := fmod(_t, 2.0) < 1.0
	for l in _lamps:
		if l is OmniLight3D:
			(l as OmniLight3D).light_energy = 1.2 if on else 0.15
		elif l is MeshInstance3D:
			((l as MeshInstance3D).material_override as StandardMaterial3D).emission_energy_multiplier = 3.0 if on else 0.3
	if not inside or root_i == null:
		return
	if _stove != null:
		_stove.light_energy = (0.8 + 0.2 * sin(_t * 8.0)) if stove_t > 0.0 else 0.0
	var cp: Vector3 = main.rig.cam.global_position - org
	for w: Node3D in _walls:
		var nrm: Vector3 = w.get_meta("nrm")
		w.visible = cp.dot(nrm) < float(w.get_meta("dist")) + 0.2

func to_save() -> Dictionary:
	return {"looted": looted.keys(), "stove_t": stove_t, "log_i": log_i}

func from_save(d: Dictionary) -> void:
	looted = {}
	for k in d.get("looted", []):
		looted[String(k)] = true
	stove_t = float(d.get("stove_t", 0.0))
	log_i = int(d.get("log_i", 0))
