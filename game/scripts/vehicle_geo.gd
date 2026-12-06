extends RefCounted
## КамАЗ-5350 «Мустанг» 6×6 с кунгом, в метрах (1 ед. = 1 м). Размеры — по открытым данным:
## длина ≈7,85, ширина 2,5, высота ≈3,3 (с кунгом), колёсная база 3,69 + 1,32, колёса 1,25 м.
## Модель собирается из примитивов с цветами/материалами; ось X — вправо, −Z — вперёд (кабина впереди).
const OLIVE := Color(0.27, 0.31, 0.2)
const OLIVE_D := Color(0.19, 0.22, 0.14)
const FRAME := Color(0.1, 0.1, 0.11)
const RUBBER := Color(0.05, 0.05, 0.055)
const GLASS := Color(0.12, 0.17, 0.2)
const STEEL := Color(0.5, 0.52, 0.54)
const LAMP := Color(1.0, 0.92, 0.7)

static func _mat(c: Color, rough := 0.85, metal := 0.05, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

static func _box(root: Node3D, pos: Vector3, size: Vector3, col: Color, name := "", rough := 0.85, metal := 0.05) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(col, rough, metal)
	mi.position = pos
	if name != "":
		mi.name = name
	root.add_child(mi)
	return mi

static func _cyl(root: Node3D, pos: Vector3, r: float, h: float, col: Color, axis_x := false, name := "", seg := 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = seg
	mi.mesh = cm
	mi.material_override = _mat(col, 0.9, 0.0)
	mi.position = pos
	if axis_x:
		mi.rotation.z = PI * 0.5
	if name != "":
		mi.name = name
	root.add_child(mi)
	return mi

static func _wheel(root: Node3D, pos: Vector3, left: bool, nm: String) -> Node3D:
	var w := Node3D.new()
	w.name = nm
	w.position = pos
	root.add_child(w)
	var tire := _cyl(w, Vector3.ZERO, 0.62, 0.42, RUBBER, true, "tire", 28)
	var hub := _cyl(w, Vector3(0.22 if not left else -0.22, 0, 0), 0.3, 0.06, STEEL, true, "hub", 16)
	_cyl(w, Vector3(0.235 if not left else -0.235, 0, 0), 0.11, 0.05, FRAME, true, "cap", 12)
	# протектор: поперечные «лапки» из тонких боксов по окружности (читается силуэт зимней резины)
	for i in 14:
		var a := TAU * float(i) / 14.0
		var lug := _box(w, Vector3(0, sin(a) * 0.625, cos(a) * 0.625), Vector3(0.43, 0.05, 0.1), RUBBER, "lug")
		lug.rotation.x = a
	return w

## Корень: Node3D с детьми. Колёса (wheel_*) — отдельные узлы для вращения; фары light_l/light_r — SpotLight3D.
static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "Kamaz5350"
	# --- рама и мосты: оси на z = -2.0 (передний), +1.69 и +3.01 (задние тележки); колея 2,0 м
	var axles := [-2.1, 1.59, 2.91]
	_box(root, Vector3(0, 0.95, 0.35), Vector3(1.0, 0.28, 7.2), FRAME, "frame")
	for i in axles.size():
		var az: float = axles[i]
		_box(root, Vector3(0, 0.62, az), Vector3(2.0, 0.22, 0.28), FRAME, "axle%d" % i)
		_wheel(root, Vector3(-1.08, 0.62, az), true, "wheel_l%d" % i)
		_wheel(root, Vector3(1.08, 0.62, az), false, "wheel_r%d" % i)
		# крылья-арки над колёсами
		for sx in [-1.0, 1.0]:
			_box(root, Vector3(1.08 * sx, 1.33, az), Vector3(0.55, 0.07, 1.45), OLIVE_D, "fender")
	# --- кабина: бескапотная, переднее расположение, 3 места
	var cab_z := -3.0
	_box(root, Vector3(0, 1.55, cab_z), Vector3(2.35, 0.55, 2.05), OLIVE, "cab_low")     # нижняя часть, под ней мотор
	_box(root, Vector3(0, 2.28, cab_z + 0.12), Vector3(2.3, 1.1, 1.85), OLIVE, "cab_up")  # верх с остеклением
	_box(root, Vector3(0, 2.92, cab_z + 0.1), Vector3(2.28, 0.1, 1.8), OLIVE_D, "cab_roof")
	# лобовое стекло (двухсекционное) и боковые окна
	_box(root, Vector3(-0.55, 2.35, cab_z - 0.82), Vector3(1.0, 0.7, 0.04), GLASS, "ws_l", 0.15, 0.2)
	_box(root, Vector3(0.55, 2.35, cab_z - 0.82), Vector3(1.0, 0.7, 0.04), GLASS, "ws_r", 0.15, 0.2)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(1.16 * sx, 2.38, cab_z + 0.1), Vector3(0.04, 0.62, 1.2), GLASS, "side_glass", 0.15, 0.2)
		_box(root, Vector3(1.17 * sx, 1.7, cab_z + 0.1), Vector3(0.05, 0.1, 0.5), STEEL, "step_door")
		_box(root, Vector3(1.22 * sx, 0.95, cab_z), Vector3(0.12, 0.08, 0.7), STEEL, "step")
	# бампер, решётка, фары, зеркала, козырёк
	_box(root, Vector3(0, 1.0, cab_z - 1.1), Vector3(2.45, 0.3, 0.28), FRAME, "bumper")
	_box(root, Vector3(0, 1.62, cab_z - 1.03), Vector3(1.3, 0.38, 0.05), FRAME, "grille")
	_box(root, Vector3(0, 2.0, cab_z - 1.0), Vector3(2.0, 0.08, 0.06), FRAME, "visor_line")
	_box(root, Vector3(0, 2.98, cab_z - 0.9), Vector3(2.0, 0.08, 0.35), OLIVE_D, "sun_visor")
	for sx in [-1.0, 1.0]:
		var hl := _box(root, Vector3(0.82 * sx, 1.62, cab_z - 1.05), Vector3(0.4, 0.18, 0.05), LAMP, "headlamp")
		hl.material_override = _mat(LAMP, 0.2, 0.0, 1.2)
		var sp := SpotLight3D.new()
		sp.name = "light_l" if sx < 0 else "light_r"
		sp.position = Vector3(0.82 * sx, 1.62, cab_z - 1.1)
		sp.rotation.x = deg_to_rad(-4.0)
		sp.spot_range = 38.0
		sp.spot_angle = 32.0
		sp.light_energy = 0.0
		sp.light_color = Color(1, 0.93, 0.78)
		root.add_child(sp)
		_box(root, Vector3(1.3 * sx, 2.45, cab_z - 0.9), Vector3(0.08, 0.5, 0.2), FRAME, "mirror")
		_box(root, Vector3(1.4 * sx, 2.45, cab_z - 0.85), Vector3(0.05, 0.4, 0.22), FRAME, "mirror_head")
	# выхлопная труба за кабиной и воздухозаборник
	_cyl(root, Vector3(-1.0, 2.5, cab_z + 1.05), 0.07, 1.7, STEEL, false, "snorkel", 10)
	_cyl(root, Vector3(1.05, 1.5, cab_z + 1.0), 0.09, 1.2, STEEL, false, "exhaust", 10)
	# --- кунг (кузов-фургон КУН): 4,9 × 2,45 × 2,3 на раме
	var kz := 1.6
	_box(root, Vector3(0, 1.22, kz), Vector3(2.45, 0.18, 5.0), FRAME, "kung_floor")
	_box(root, Vector3(0, 2.5, kz), Vector3(2.45, 2.2, 4.9), OLIVE, "kung")
	_box(root, Vector3(0, 3.63, kz), Vector3(2.5, 0.08, 4.95), OLIVE_D, "kung_roof")
	# рёбра жёсткости на стенках, дверь сзади со ступенью, окошко, вентиляция, антенна, труба печки
	for i in 5:
		for sx in [-1.0, 1.0]:
			_box(root, Vector3(1.24 * sx, 2.5, kz - 2.0 + float(i) * 1.0), Vector3(0.04, 2.1, 0.07), OLIVE_D, "rib")
	_box(root, Vector3(0, 2.4, kz + 2.47), Vector3(1.0, 1.7, 0.04), OLIVE_D, "door_back")
	_box(root, Vector3(0, 1.0, kz + 2.65), Vector3(1.1, 0.1, 0.5), STEEL, "step_back")
	_box(root, Vector3(1.255, 2.9, kz - 0.4), Vector3(0.03, 0.55, 0.9), GLASS, "kung_win_r", 0.15, 0.2)
	_box(root, Vector3(-1.255, 2.9, kz - 0.4), Vector3(0.03, 0.55, 0.9), GLASS, "kung_win_l", 0.15, 0.2)
	_box(root, Vector3(0, 3.72, kz - 1.0), Vector3(0.7, 0.14, 0.7), STEEL, "roof_vent")
	_cyl(root, Vector3(0.7, 3.95, kz + 0.9), 0.07, 0.7, STEEL, false, "stove_pipe", 10)
	_cyl(root, Vector3(-1.0, 4.4, kz - 1.8), 0.015, 1.6, FRAME, false, "antenna", 6)
	# запасное колесо на задней стенке и канистры сбоку, багажный ящик под кузовом
	var spare := _cyl(root, Vector3(0, 2.1, kz + 2.52), 0.55, 0.3, RUBBER, false, "spare", 24)
	spare.rotation.x = PI * 0.5
	_box(root, Vector3(1.0, 0.8, 0.5), Vector3(0.45, 0.4, 1.1), FRAME, "tool_box")
	_box(root, Vector3(-1.0, 0.8, 0.5), Vector3(0.45, 0.5, 0.8), OLIVE_D, "fuel_tank")
	# стоп-сигналы
	for sx in [-1.0, 1.0]:
		var tl := _box(root, Vector3(1.0 * sx, 1.4, kz + 2.5), Vector3(0.2, 0.14, 0.04), Color(0.8, 0.05, 0.05), "taillight")
		tl.material_override = _mat(Color(0.8, 0.05, 0.05), 0.3, 0.0, 0.5)
	return root
