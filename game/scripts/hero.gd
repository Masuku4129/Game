extends Node3D
## Путник: тело собрано из частей, ходит по джойстику; не идёт в глубокую воду, по отвесным обрывам и сквозь стволы.

var main: Node3D
var move_vec := Vector2.ZERO
var cam_yaw := 0.0
var speed := 1.7
var run_speed := 6.5 # ускоренный бег: +30% к прежней максимальной скорости
var running := false
var climbing := 0.0
var climb_t := 0.0  # время кадра клипа лазания: растёт при подъёме, убывает при спуске
var moving := false
var run_mag := 0.0
var phase := 0.0
var body := Node3D.new()
var torso := Node3D.new()
var leg_l := Node3D.new()
var leg_r := Node3D.new()
var knee_l := Node3D.new()
var knee_r := Node3D.new()
var ank_l := Node3D.new()
var ank_r := Node3D.new()
var head_n := Node3D.new()
var arm_l := Node3D.new()
var arm_r := Node3D.new()
var elb_l := Node3D.new()
var elb_r := Node3D.new()
var vel := Vector3.ZERO
var sliding := 0.0
var lean := 0.0
var tilt := 0.0
var last_sw := 0.0
# состояния: walk, sit, climb; плавание и брод внутри walk
var state := "walk"
var seat: Array = []
var stand_pos := Vector3.ZERO
var sitb := 0.0
var swimb := 0.0
var swim_spk := 0.0
var climbb := 0.0
var cphase := 0.0
var soaked := 0.0
var on_raft := false         # стоит на плоту (raft.gd ведёт положение)
var on_thin_ice := false     # идёт по тонкому льду над глубокой водой
var on_ice := false          # под ногами лёд: скользко
var depth_under_ice := 0.0
var ice_hole_t := 0.0        # полынья от провала: время жизни и место
var ice_hole_pos := Vector3.ZERO
var _ice_crack_t := 0.0
var depth := 0.0
var sink := 0.0      # погружение в снег, м
var mud_sink := 0.0  # погружение в грязь, м (модель опускается)
var swamp_sink := 0.0 # провал в трясину, м; требуется жердь для выхода
var swamp_escape_progress := 0.0
var swamp_depth := 0.0
var vy := 0.0
var airborne := false
var fallb := 0.0
var land_t := 0.0
var land_k := 0.0
var last_impact := 0.0
var skirt_l := Node3D.new()
var skirt_r := Node3D.new()
var last_yaw := 0.0
var turn := 0.0
var arm_lx := 0.0
var arm_rx := 0.0
var cloth_tex: Texture2D
var torch := OmniLight3D.new()
## Инструменты (hero_tools.gd): held — что в руке ("" / knife / axe / spear / shovel / log).
var tools: Node
var held := ""
var _wear_nodes: Array[Node] = []
var gear: RefCounted = null     # hero_gear.gd: видимая одежда на скелете

func has_tool(id: String) -> bool:
	return tools != null and tools.has_tool(id)

# --- combat: присед (кнопка HUD): медленнее, тише шаг, звери замечают позже (animal.gd) ---
var crouch := false
func toggle_crouch() -> void:
	if crouch:
		crouch = false
	elif state == "walk" and swimb < 0.3 and (tools == null or tools.can_crouch()):
		crouch = true
# --- /combat ---

## Живописный материал (тот же свет, что у мира).
var _pmats := {}
func _paint(c: Color) -> ShaderMaterial:
	var k := c.to_html()
	if _pmats.has(k):
		return _pmats[k]
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/paint/fur.gdshader")
	m.set_shader_parameter("use_vc", false)
	m.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
	_pmats[k] = m
	return m

func _mat(c: Color, rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

## Материал ткани: цвет + шумовая фактура (переплетение, потёртости).
func _cloth(c: Color, sc: float = 7.0) -> StandardMaterial3D:
	if cloth_tex == null:
		var nz := FastNoiseLite.new()
		nz.frequency = 0.09
		nz.fractal_octaves = 4
		var g := Gradient.new()
		g.set_color(0, Color(0.72, 0.72, 0.72))
		g.set_color(1, Color(1.0, 1.0, 1.0))
		var nt := NoiseTexture2D.new()
		nt.width = 128
		nt.height = 128
		nt.seamless = true
		nt.noise = nz
		nt.color_ramp = g
		nt.generate_mipmaps = true
		cloth_tex = nt
	var m := _mat(c, 0.95)
	m.albedo_texture = cloth_tex
	m.uv1_scale = Vector3(sc, sc, sc)
	return m

## Лофт: гладкое тело вращения по сечениям-эллипсам [y, rx, rz, смещение z]. Ось вдоль Y.
func _loft(rings: Array, seg: int = 20, cap_top: bool = true, cap_bot: bool = true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := rings.size()
	for i in n:
		var r: Array = rings[i]
		for j in seg + 1:
			var a := TAU * j / seg
			st.set_uv(Vector2(float(j) / seg, float(i) / (n - 1)))
			st.add_vertex(Vector3(cos(a) * r[1], r[0], sin(a) * r[2] + r[3]))
	for i in n - 1:
		for j in seg:
			var k := i * (seg + 1) + j
			st.add_index(k)
			st.add_index(k + 1)
			st.add_index(k + seg + 1)
			st.add_index(k + 1)
			st.add_index(k + seg + 2)
			st.add_index(k + seg + 1)
	var base := n * (seg + 1)
	if cap_bot:
		var r0: Array = rings[0]
		st.set_uv(Vector2(0.5, 0.0))
		st.add_vertex(Vector3(0, r0[0], r0[3]))
		for j in seg:
			st.add_index(base)
			st.add_index(j + 1)
			st.add_index(j)
		base += 1
	if cap_top:
		var r1: Array = rings[n - 1]
		st.set_uv(Vector2(0.5, 1.0))
		st.add_vertex(Vector3(0, r1[0], r1[3]))
		var o := (n - 1) * (seg + 1)
		for j in seg:
			st.add_index(base)
			st.add_index(o + j)
			st.add_index(o + j + 1)
	st.generate_normals()
	return st.commit()

func _lpart(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, sc: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = sc
	parent.add_child(mi)
	return mi

func _part(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _ell(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, sc: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := _part(parent, mesh, c, pos, rot)
	mi.scale = sc
	return mi

func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 16
	m.rings = 6
	return m

func _sph() -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 16
	m.rings = 8
	return m

func _cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = 18
	return m

func _tor(i: float, o: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = i
	m.outer_radius = o
	m.ring_segments = 8
	return m

func _ready() -> void:
	add_child(body)
	body.add_child(torso)
	torso.position = Vector3(0, 0.97, 0)
	# Первопроходец: овчинная куртка-полушубок до середины бедра с откинутым капюшоном,
	# широкий кожаный пояс с ножом и сумкой, суконные штаны, сапоги с обмоткой,
	# короб за спиной со скаткой и котелком. Без шапки: тёмные вихры и борода.
	var coat := _paint(Color(0.70, 0.27, 0.12))      # зимняя куртка полярника: заметная на снегу
	var coat_d := _paint(Color(0.46, 0.17, 0.08))
	var shear := _paint(Color(0.86, 0.8, 0.68))
	var pants := _paint(Color(0.15, 0.17, 0.23))
	var belt := _paint(Color(0.2, 0.13, 0.08))
	var boot := _paint(Color(0.09, 0.09, 0.10))
	var wrap := _paint(Color(0.42, 0.43, 0.45))
	var skin := _paint(Color(0.74, 0.54, 0.42))
	var hair := _paint(Color(0.22, 0.15, 0.1))
	var wood := _paint(Color(0.5, 0.38, 0.24))
	var roll := _paint(Color(0.42, 0.18, 0.13))
	var metal := _paint(Color(0.3, 0.3, 0.3))
	var dark := _paint(Color(0.06, 0.05, 0.04))
	# --- ноги: бедро, голень в сапоге с обмоткой, стопа; полы куртки на бёдрах
	for side in [-1.0, 1.0]:
		var leg: Node3D = leg_l if side < 0.0 else leg_r
		var knee: Node3D = knee_l if side < 0.0 else knee_r
		var ank: Node3D = ank_l if side < 0.0 else ank_r
		var sk: Node3D = skirt_l if side < 0.0 else skirt_r
		leg.position = Vector3(side * 0.1, 0.97, 0)
		body.add_child(leg)
		_lpart(leg, _loft([[-0.48, 0.062, 0.066, 0.0], [-0.4, 0.072, 0.078, 0.008], [-0.25, 0.085, 0.092, 0.012], [-0.08, 0.095, 0.1, 0.005], [0.04, 0.1, 0.1, 0.0]], 16), pants)
		knee.position = Vector3(0, -0.46, 0)
		leg.add_child(knee)
		_lpart(knee, _loft([[0.04, 0.066, 0.07, 0.0], [-0.08, 0.07, 0.078, -0.012], [-0.2, 0.066, 0.074, -0.018], [-0.32, 0.056, 0.062, -0.01]], 14), pants)
		# сапог с отворотом и обмоткой ремешком
		_lpart(knee, _loft([[-0.47, 0.058, 0.064, 0.0], [-0.36, 0.06, 0.068, -0.008], [-0.24, 0.07, 0.078, -0.012], [-0.2, 0.078, 0.084, -0.01]], 14), boot)
		for i in 3:
			_lpart(knee, _tor(0.058 + i * 0.004, 0.072 + i * 0.004), wrap, Vector3(0, -0.42 + i * 0.07, -0.005), Vector3(0.12 * (1 - i), 0, 0.1), Vector3(1, 0.5, 1.08))
		ank.position = Vector3(0, -0.48, 0)
		knee.add_child(ank)
		_lpart(ank, _loft([[-0.06, 0.05, 0.055, -0.02], [-0.02, 0.06, 0.08, 0.02], [0.02, 0.055, 0.1, 0.05], [0.04, 0.04, 0.09, 0.06]], 14), boot, Vector3(0, -0.02, 0), Vector3(0, 0, 0))
		_lpart(ank, BoxMesh.new(), dark, Vector3(0, -0.075, 0.05), Vector3.ZERO, Vector3(0.1, 0.022, 0.26))
		# пола: от пояса до середины бедра, расширяется книзу, с меховой оторочкой
		sk.position = Vector3(side * 0.1, 0.97, 0)
		body.add_child(sk)
		_lpart(sk, _loft([[-0.38, 0.2, 0.21, 0.0], [-0.26, 0.18, 0.19, 0.0], [-0.12, 0.155, 0.165, 0.0], [0.04, 0.135, 0.15, 0.0]], 18, false, false), coat, Vector3(side * 0.03, 0, 0))
		_lpart(sk, _tor(0.18, 0.225), shear, Vector3(side * 0.03, -0.38, 0), Vector3.ZERO, Vector3(1.0, 0.8, 1.04))
	# --- торс: полушубок с запахом и меховой каймой по борту
	_lpart(torso, _loft([[-0.12, 0.215, 0.175, 0.0], [0.0, 0.2, 0.155, 0.0], [0.1, 0.185, 0.14, 0.0], [0.22, 0.195, 0.145, 0.012], [0.36, 0.215, 0.15, 0.02], [0.48, 0.225, 0.14, 0.01], [0.56, 0.2, 0.12, -0.005], [0.62, 0.13, 0.09, -0.01], [0.66, 0.08, 0.07, 0.0]], 24), coat)
	_lpart(torso, BoxMesh.new(), shear, Vector3(0.05, 0.3, 0.158), Vector3(0, 0, 0.12), Vector3(0.06, 0.62, 0.02))
	# пояс, пряжка, нож в ножнах, сумка
	_lpart(torso, _loft([[0.02, 0.2, 0.16, 0.0], [0.09, 0.198, 0.158, 0.0]], 22, false, false), belt)
	_lpart(torso, BoxMesh.new(), metal, Vector3(0.0, 0.055, 0.162), Vector3.ZERO, Vector3(0.05, 0.05, 0.012))
	_lpart(torso, _loft([[-0.22, 0.012, 0.025, 0.0], [-0.05, 0.022, 0.032, 0.0], [0.0, 0.024, 0.034, 0.0]], 8), belt, Vector3(0.19, 0.03, 0.06), Vector3(0, 0, 0.15))
	_lpart(torso, _cyl(0.012, 0.014, 0.08), wood, Vector3(0.2, 0.1, 0.06), Vector3(0, 0, 0.15))
	_lpart(torso, _sph(), belt, Vector3(-0.17, -0.03, 0.09), Vector3.ZERO, Vector3(0.1, 0.12, 0.06))
	# откинутый капюшон с меховой опушкой лежит на плечах
	_lpart(torso, _sph(), coat_d, Vector3(0, 0.6, -0.12), Vector3(-0.3, 0, 0), Vector3(0.26, 0.17, 0.16))
	_lpart(torso, _tor(0.075, 0.115), shear, Vector3(0, 0.655, -0.02), Vector3(0.35, 0, 0), Vector3(1.1, 1.3, 1.0))
	# --- голова: шея, череп, лоб, нос, скулы, уши, глаза, брови, вихры, борода, усы
	_lpart(torso, _cyl(0.05, 0.058, 0.1), skin, Vector3(0, 0.73, 0.0))
	torso.add_child(head_n)
	head_n.position = Vector3(0, 0.87, 0.01)
	_lpart(head_n, _loft([[-0.1, 0.06, 0.07, 0.02], [-0.06, 0.085, 0.095, 0.015], [0.0, 0.098, 0.11, 0.008], [0.06, 0.1, 0.115, 0.0], [0.1, 0.09, 0.105, -0.005], [0.13, 0.06, 0.075, -0.01], [0.145, 0.02, 0.03, -0.01]], 20), skin)
	_lpart(head_n, _loft([[0.0, 0.016, 0.014, 0.0], [0.035, 0.012, 0.01, 0.006], [0.05, 0.004, 0.004, 0.006]], 8), skin, Vector3(0, -0.005, 0.105), Vector3(1.9, 0, 0))
	_lpart(head_n, _sph(), skin, Vector3(0, 0.045, 0.098), Vector3.ZERO, Vector3(0.12, 0.03, 0.03))
	for sd in [-1.0, 1.0]:
		_lpart(head_n, _sph(), skin, Vector3(sd * 0.098, 0.005, 0.0), Vector3(0, sd * 0.3, 0), Vector3(0.022, 0.05, 0.035))
		_lpart(head_n, _sph(), skin, Vector3(sd * 0.055, -0.01, 0.085), Vector3.ZERO, Vector3(0.045, 0.035, 0.035))
		_lpart(head_n, _sph(), dark, Vector3(sd * 0.038, 0.022, 0.1), Vector3.ZERO, Vector3(0.016, 0.012, 0.008))
		_lpart(head_n, BoxMesh.new(), hair, Vector3(sd * 0.04, 0.045, 0.104), Vector3(0, 0, -sd * 0.18), Vector3(0.042, 0.011, 0.014))
	# вихры: несколько сросшихся прядей, чуть растрёпаны
	_lpart(head_n, _sph(), hair, Vector3(0, 0.1, -0.012), Vector3(-0.2, 0, 0), Vector3(0.225, 0.16, 0.245))
	for i in 7:
		var a := -1.2 + i * 0.4
		_lpart(head_n, _sph(), hair, Vector3(sin(a) * 0.08, 0.15 + cos(a * 2.0) * 0.01, cos(a) * 0.05 - 0.02), Vector3(0.4, a, 0.3 * sin(a * 3.0)), Vector3(0.06, 0.04, 0.1))
	_lpart(head_n, _sph(), hair, Vector3(0, 0.02, -0.075), Vector3.ZERO, Vector3(0.2, 0.17, 0.12))
	# борода лопатой и усы
	_lpart(head_n, _loft([[-0.12, 0.04, 0.03, 0.06], [-0.08, 0.08, 0.055, 0.06], [-0.035, 0.1, 0.075, 0.045], [0.0, 0.098, 0.09, 0.02], [0.02, 0.095, 0.085, 0.0]], 16), hair, Vector3(0, -0.04, 0.01))
	for sd in [-1.0, 1.0]:
		_lpart(head_n, _sph(), hair, Vector3(sd * 0.022, -0.04, 0.108), Vector3(0, 0, sd * 0.5), Vector3(0.04, 0.014, 0.018))
	# Заплечный вещмешок строится отдельной системой pack, чтобы его можно было снять и анимировать.
	# --- руки: плечо, рукав, локоть, меховой обшлаг, кисть с пальцами
	for side in [-1.0, 1.0]:
		var arm: Node3D = arm_l if side < 0.0 else arm_r
		var elb: Node3D = elb_l if side < 0.0 else elb_r
		arm.position = Vector3(side * 0.24, 0.6, 0)
		torso.add_child(arm)
		_lpart(arm, _sph(), coat, Vector3(side * -0.02, -0.03, 0), Vector3.ZERO, Vector3(0.12, 0.11, 0.12))
		_lpart(arm, _loft([[-0.32, 0.052, 0.056, 0.0], [-0.15, 0.062, 0.066, 0.0], [0.0, 0.072, 0.072, 0.0]], 14), coat)
		elb.position = Vector3(0, -0.3, 0)
		arm.add_child(elb)
		_lpart(elb, _loft([[-0.25, 0.064, 0.064, 0.0], [-0.12, 0.056, 0.058, 0.0], [0.02, 0.055, 0.058, 0.0]], 14), coat)
		_lpart(elb, _tor(0.052, 0.082), shear, Vector3(0, -0.25, 0))
		_lpart(elb, _sph(), skin, Vector3(0, -0.31, 0.008), Vector3.ZERO, Vector3(0.05, 0.075, 0.07))
		for f in 4:
			_lpart(elb, _capsule(0.009, 0.06), skin, Vector3(side * -0.008, -0.36, -0.02 + f * 0.014), Vector3(0, 0, side * 0.1))
		_lpart(elb, _capsule(0.01, 0.05), skin, Vector3(side * -0.02, -0.31, 0.04), Vector3(0.6, 0, side * 0.5))
	_build_model()
	refresh_clothing()
	# факел-свет (ночью)
	torch.light_color = Color(1.0, 0.7, 0.4)
	torch.light_energy = 0.0
	torch.omni_range = 11.0
	torch.position = Vector3(0, 1.7, 0.5)
	add_child(torch)

## Применяет экипировку к визуальной модели, используя те же подвижные узлы тела.
func refresh_clothing() -> void:
	for n in _wear_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_wear_nodes.clear()
	if main == null:
		return
	# одежда и рюкзак — на костях скелета (hero_gear.gd); старые детали ниже висят на скрытом теле
	if m_sk != null:
		if gear == null:
			gear = preload("res://scripts/hero_gear.gd").new()
			gear.call("setup", self, m_sk)
		var gw: Dictionary = main.worn.duplicate()
		if main.skis_on:
			gw["snow"] = "skis"            # лыжи на ногах (вытесняют снегоступы)
		elif int(main.inv.get("skis", 0)) > 0:
			gw["ski_back"] = true          # лыжи в коробе — висят за спиной
		gear.call("apply", gw)
		return
	var worn: Dictionary = main.worn
	var fur := _paint(Color(0.72, 0.66, 0.53))
	var fur_light := _paint(Color(0.9, 0.84, 0.7))
	var hide := _paint(Color(0.42, 0.29, 0.19))
	var seam := _paint(Color(0.24, 0.16, 0.1))
	if String(worn.get("head", "")) == "fur_hat":
		var hat := Node3D.new()
		hat.name = "EquippedFurHat"
		head_n.add_child(hat)
		_lpart(hat, _loft([[0.105, 0.075, 0.08, 0.0], [0.13, 0.105, 0.11, 0.0], [0.18, 0.112, 0.115, -0.005], [0.23, 0.09, 0.095, -0.01], [0.25, 0.045, 0.05, -0.01]], 20), fur)
		_lpart(hat, _tor(0.085, 0.115), fur_light, Vector3(0, 0.125, 0.0), Vector3.ZERO, Vector3(1, 0.55, 1.0))
		for side in [-1.0, 1.0]:
			_lpart(hat, _loft([[-0.005, 0.025, 0.035, 0.0], [0.045, 0.035, 0.04, 0.0], [0.09, 0.028, 0.03, 0.0]], 12), fur, Vector3(side * 0.09, 0.0, -0.005), Vector3(0, 0, side * -0.12))
		_wear_nodes.append(hat)
	if String(worn.get("body", "")) == "fur_coat":
		var parka := Node3D.new()
		parka.name = "EquippedFurParka"
		torso.add_child(parka)
		_lpart(parka, _loft([[-0.16, 0.235, 0.19, 0.0], [-0.06, 0.225, 0.18, 0.0], [0.12, 0.205, 0.16, 0.0], [0.3, 0.225, 0.165, 0.0], [0.48, 0.235, 0.16, 0.0], [0.59, 0.17, 0.12, 0.0]], 24, false, false), fur)
		_lpart(parka, _tor(0.14, 0.205), fur_light, Vector3(0, 0.53, 0.0), Vector3.ZERO, Vector3(1.0, 0.75, 0.9))
		_lpart(parka, _cyl(0.012, 0.012, 0.43), seam, Vector3(0.035, 0.19, 0.17))
		for yy in [0.02, 0.16, 0.3, 0.43]:
			_lpart(parka, _cyl(0.009, 0.009, 0.17), hide, Vector3(0.0, yy, 0.178), Vector3(0, 0, PI * 0.5))
		_wear_nodes.append(parka)
		for arm in [arm_l, arm_r]:
			var sleeve := Node3D.new()
			sleeve.name = "EquippedParkaSleeve"
			arm.add_child(sleeve)
			_lpart(sleeve, _loft([[-0.3, 0.059, 0.064, 0.0], [-0.16, 0.07, 0.072, 0.0], [0.0, 0.078, 0.078, 0.0]], 16), fur)
			_wear_nodes.append(sleeve)
	if String(worn.get("feet", "")) == "fur_boots":
		for knee in [knee_l, knee_r]:
			var boot_layer := Node3D.new()
			boot_layer.name = "EquippedFurBoot"
			knee.add_child(boot_layer)
			_lpart(boot_layer, _loft([[-0.48, 0.067, 0.073, 0.0], [-0.4, 0.073, 0.082, -0.005], [-0.25, 0.08, 0.09, -0.01], [-0.2, 0.085, 0.09, -0.01]], 16), hide)
			_lpart(boot_layer, _tor(0.072, 0.092), fur_light, Vector3(0, -0.23, -0.008), Vector3.ZERO, Vector3(1.0, 0.65, 1.0))
			_wear_nodes.append(boot_layer)
## Нормаль, при которой подъём в полную силу (44°) и при которой он гаснет (≈68°); между — плавное замедление.
const SLIDE_NY := 0.55       # круче (n.y меньше) — теряем сцепление и тянет вниз
const GRIP_FULL_NY := 0.72
const GRIP_ZERO_NY := 0.36

## Множитель скорости подъёма по нормали n.y: 1 до 44°, ~0.7 на 60°, 0 на ~71°.
static func climb_grip(ny: float) -> float:
	if ny >= GRIP_FULL_NY:
		return 1.0
	if ny >= 0.5:
		return lerpf(0.7, 1.0, (ny - 0.5) / (GRIP_FULL_NY - 0.5))
	return clampf((ny - GRIP_ZERO_NY) / (0.5 - GRIP_ZERO_NY), 0.0, 1.0) * 0.7

## Шаг вдоль склона вместо упора: убираем составляющую шага «в гору» относительно крутого участка впереди.
## Vector3.INF — касательной нет (отвесная стена, лезть или стоять).
func _slide_step(p: Vector3, step: Vector3) -> Vector3:
	var q := p + step
	var nq: Vector3 = main.ground_normal(q.x, q.z)
	if nq.y >= 0.55:
		return Vector3.INF
	var hn := Vector3(nq.x, 0.0, nq.z)
	if hn.length() < 0.001:
		return Vector3.INF
	hn = hn.normalized()
	var comp := step.dot(hn)
	if comp >= 0.0:
		return Vector3.INF
	var ts := step - hn * comp
	if ts.length() < step.length() * 0.15:
		return Vector3.INF
	return ts if _can_walk(p + ts) else Vector3.INF

func _can_walk(p: Vector3) -> bool:
	var half: float = main.world_half() - 8.0
	if absf(p.x) > half or absf(p.z) > half:
		return false
	var y: float = main.ground_at(p.x, p.z)
	if y - position.y > 0.7:
		return false
	# остановка перед обрывом: пешком (не на скользком склоне) в отвесный обрыв глубже EDGE_DROP не шагнуть
	if not airborne and sliding < 0.35 and depth < 0.6 and _cliff_ahead(p):
		# уже стоим на отвесе — край позади, остановка «перед обрывом» тут лишь запирает героя
		if main.ground_normal(position.x, position.z).y >= 0.3:
			return false
	# обрыв вниз: шагнуть можно — дальше герой падает
	if y < position.y - 0.6 or airborne:
		return _free_at(p)
	# на лыжах в воду не войти (выйти на мелководье можно)
	if on_skis() and not airborne and float(main.weather.ice) < 0.85:
		var wd: float = main.water_level(p.x, p.z) - y
		if wd > 0.28 and wd > depth:
			return false
	var n: Vector3 = main.ground_normal(p.x, p.z)
	# Проходимые скальные склоны не должны превращаться в невидимую стену.
	# Почти отвесные участки остаются зоной отдельного лазания.
	if n.y < 0.25:
		# Уже стоим на отвесе (сползли или забрались): выход есть всегда — вниз и на более пологое.
		# Иначе любой шаг по отвесу — «стена», и герой застревает на обрыве навсегда.
		var cn: Vector3 = main.ground_normal(position.x, position.z)
		if cn.y >= 0.3 or not (y <= position.y + 0.02 or n.y > cn.y + 0.02):
			return false
	return _free_at(p)

var _vault_t := -1.0          # перелезание через бревно: время 0..VAULT_TIME, -1 — нет
var _vault_push := 0.0
var _vault_from := Vector3.ZERO
var _vault_to := Vector3.ZERO
var _vault_dur := 0.5
var _vault_arc := 0.45
const VAULT_TIME := 0.5

## Плавный скриптовый шаг-прыжок в точку (посадка на плот, сход на берег, перелезание через бревно).
func hop_to(to: Vector3, dur: float = 0.5, arc: float = 0.45) -> void:
	_vault_from = position
	_vault_to = to
	_vault_dur = maxf(dur, 0.05)
	_vault_arc = arc
	_vault_t = 0.0
	vel = Vector3.ZERO

func hopping() -> bool:
	return _vault_t >= 0.0

func _process_vault(delta: float) -> void:
	_vault_t += delta
	var k := clampf(_vault_t / _vault_dur, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var lift := maxf(0.0, _vault_to.y - _vault_from.y) + _vault_arc
	position = _vault_from.lerp(_vault_to, e)
	position.y += sin(k * PI) * lift
	var dv := _vault_to - _vault_from
	body.rotation.y = lerp_angle(body.rotation.y, atan2(dv.x, dv.z), minf(1.0, 10.0 * delta))
	vel = Vector3(dv.x, 0.0, dv.z).normalized() * 1.3 if Vector2(dv.x, dv.z).length() > 0.05 else Vector3.ZERO
	moving = vel.length() > 0.2
	running = false
	airborne = false
	vy = 0.0
	if k >= 1.0:
		_vault_t = -1.0
		position = _vault_to
		vel = Vector3.ZERO

const EDGE_DROP := 2.5       # глубже — «обрыв»: идущий останавливается у края (падает только на скользком склоне)
var _edge_msg_t := 0.0

## Впереди по ходу шага (0,55 м от целевой точки) земля ниже ног больше чем на EDGE_DROP и это не вода.
var _stuck_t := 0.0
var stuck_log := ""   # причина последней блокировки (для диагностики и тестов)

## Страховка от тупика: джойстик нажат, а героя не сдвинуло дольше 0,6 с — выносим на ближайшую проходимую точку.
func _unstick(delta: float, mag: float, moved: float, want: float) -> void:
	if mag < 0.6 or airborne or on_raft or state != "walk" or swamp_sink > 0.72 or want < 0.0001 or (tools != null and tools.busy()):
		_stuck_t = 0.0
		return
	if moved > want * 0.25:
		_stuck_t = 0.0
		return
	_stuck_t += delta
	if _stuck_t < 0.6:
		return
	_stuck_t = 0.0
	var best := Vector3.INF
	var bd := 1e9
	for r in [0.6, 1.0, 1.6, 2.4, 3.5]:
		for k in 16:
			var a := TAU * float(k) / 16.0
			var q: Vector3 = position + Vector3(cos(a), 0.0, sin(a)) * float(r)
			q.y = main.ground_at(q.x, q.z)
			if main.blocked(q.x, q.z, 0.32, q.y) or main.ground_normal(q.x, q.z).y < 0.45:
				continue
			var sc: float = r + absf(q.y - position.y) * 0.5
			if sc < bd:
				bd = sc
				best = q
		if best != Vector3.INF:
			break
	var qn: Vector3 = main.ground_normal(position.x, position.z)
	stuck_log = "тупик: нормаль.y=%.2f, обрыв=%s, цель=%s" % [qn.y, str(_cliff_ahead(position)), str(best)]
	if best != Vector3.INF:
		position = best
		vel = Vector3.ZERO

func _cliff_ahead(p: Vector3) -> bool:
	var dv := Vector3(p.x - position.x, 0.0, p.z - position.z)
	if dv.length() < 0.0001:
		return false
	dv = dv.normalized()
	var qx := p.x + dv.x * 0.55
	var qz := p.z + dv.z * 0.55
	var g: float = main.ground_fast(qx, qz)
	if g >= position.y - EDGE_DROP:
		return false
	if main.water_level(qx, qz) - g > 1.2:
		return false   # прыжок в глубокую воду допустим
	if _edge_msg_t <= 0.0:
		_edge_msg_t = 4.0
		main._say("Обрыв: дальше не пройти")
	return true

## Точка свободна от препятствий. Если герой уже внутри препятствия (на него поставили
## кровать, рядом выросла постройка), шаги, уменьшающие проникновение, разрешены: выход всегда есть.
func _free_at(p: Vector3) -> bool:
	if not main.blocked(p.x, p.z, 0.32, position.y):
		return true
	var cur: float = main.block_pen(position.x, position.z, 0.32, position.y)
	return cur > 0.0 and main.block_pen(p.x, p.z, 0.32, position.y) < cur - 0.0001

## Приземление: от скорости удара зависит, присядет ли герой, потеряет ли силы.
func _land(impact: float) -> void:
	last_impact = impact
	if depth > 1.0:
		return
	if impact > 3.0 and main.sfx != null:
		main.sfx.landed(impact)
	if impact > 5.0:
		land_t = clampf(impact * 0.07, 0.25, 1.2)
		land_k = clampf((impact - 5.0) / 8.0, 0.35, 1.0)
		vel *= 0.2
	if impact > 9.0:
		main.stamina = maxf(0.0, float(main.stamina) - (impact - 9.0) * 0.08)
	_fall_damage(impact)

const FALL_SAFE := 7.0   # м/с удара (≈2,5 м свободного падения) — без последствий

## Урон от падения: растёт с высотой; снег и мелкая вода смягчают удар, глубокая вода гасит совсем.
func _fall_damage(impact: float) -> void:

	var v := impact * (1.0 - clampf(maxf(sink, depth * 0.6), 0.0, 0.5) * 0.8)
	if v <= FALL_SAFE or bool(main.creative_mode):
		return
	var dmg := clampf((v - FALL_SAFE) * 0.045, 0.0, 0.95)
	main.health = maxf(0.0, float(main.health) - dmg)
	main.flash.color.a = clampf(0.2 + dmg, 0.0, 0.6)
	if v > 9.0:
		main.injuries["рана: нога"] = float(main.injuries.get("рана: нога", 0.0)) + 24.0 + dmg * 80.0
	if v > 12.5:
		main.injuries["перелом ноги"] = 96.0
	main._say("Тяжёлое падение" if v > 9.0 else "Ушиб при падении")
	if float(main.health) <= 0.0:
		main._die("fall")

## Подпись кнопки действия по обстановке ("" — кнопку скрыть).
func action_label() -> String:
	if state == "dead" or state == "climb" or state == "pack":
		return ""
	if state == "sit":
		return "Встать"
	if main.fishing != null:
		var fl0: String = main.fishing.action_label()
		if fl0 != "" and (fl0 != "Закинуть удочку" or not on_raft):
			return fl0
	if main.vehicle != null:
		var vl: String = main.vehicle.action_label()
		if vl != "":
			return vl
	if main.station != null:
		var stl: String = main.station.action_label()
		if stl != "":
			return stl
	if main.raft != null:
		var rl: String = main.raft.action_label()
		if rl != "":
			return rl
	if swimb > 0.3:
		return ""
	if swamp_sink > 0.72:
		return "Упереться жердью" if int(main.inv.get("bog_pole", 0)) > 0 else "Выбираться руками"
	if state == "butcher":
		return "Прервать"
	if tools != null:
		var tl: String = tools.action_label()
		if tl != "":
			return tl
	if main.bleed > 0.02:
		return "Перевязать"
	# --- hunt: туши (подобрать, разделать), вещи на земле (hunt.gd) ---
	if main.get("hunt") != null:
		var hl: String = main.hunt.action_label()
		if hl != "":
			return hl
	# --- /hunt ---
	# лесной пожар: тушить, расчистить полосу (wildfire.gd)
	if main.weather != null and main.weather.fire != null:
		var fl1: String = main.weather.fire.action_label()
		if fl1 != "":
			return fl1
	var it: Array = main.find_pick(position)
	if not it.is_empty():
		return "Собрать: " + main.PICK_NAME[it[1]]
	if main.thirst < 0.95 and main.near_water(position):
		return "Пить"
	if main.melt_ready():
		return "Топить снег"
	if not main.find_seat(position).is_empty():
		return "Сесть"
	return ""

func do_action() -> void:
	if state == "dead":
		return
	if state == "sit":
		_stand_up()
		return
	if main.fishing != null and main.fishing.action_label() != "" and not (on_raft and main.fishing.st == 0):
		main.fishing.do_action()
		return
	if main.vehicle != null and main.vehicle.action_label() != "":
		main.vehicle.do_action()
		return
	if main.station != null and main.station.action_label() != "":
		main.station.do_action()
		return
	if main.raft != null and main.raft.action_label() != "":
		main.raft.do_action()
		return
	if swamp_sink > 0.72:
		var pole := int(main.inv.get("bog_pole", 0)) > 0
		if main.stamina < (0.045 if pole else 0.07):
			main._say("Не хватает сил — отдышитесь" if not pole else "Не хватает сил упереться жердью")
			return
		# Inventory load is calculated at the moment this action is performed.
		var carried_load: float = 0.0
		if main.inventory != null:
			carried_load = clampf(main.inventory.weight() / main.inventory.capacity(), 0.0, 1.0)
		# жердь: быстро и дёшево по силам; руками — втрое слабее и дороже, зато выбраться можно всегда (не ловушка без выхода)
		var pole_effort: float = (0.045 + carried_load * 0.025) * (1.0 if pole else 1.6)
		var escape_gain := (0.24 + swamp_depth * 0.035) * (1.0 - carried_load * 0.38) * (1.0 if pole else 0.4)
		main.stamina = maxf(0.0, float(main.stamina) - pole_effort)
		swamp_escape_progress = minf(1.0, swamp_escape_progress + escape_gain)
		swamp_sink = maxf(0.0, swamp_sink - (0.13 + swamp_escape_progress * 0.045) * (1.0 - carried_load * 0.25) * (1.0 if pole else 0.45))
		mud_sink = minf(mud_sink, 0.2)
		vel = Vector3.ZERO
		land_t = 0.2
		land_k = 0.2
		if swamp_sink <= 0.72:
			swamp_escape_progress = 0.0
			main._say("Вы выбрались из трясины" + (", опираясь на жердь" if pole else ""))
		elif pole:
			main._say("Жердь держит вес. Нужно ещё несколько усилий")
		else:
			main._say("Без жерди тяжело: цепляйтесь ещё (жердь: 2 жерди и лыко)")
		return
	if tools != null and tools.action_label() != "" and main.bleed <= 0.02:
		tools.do_action()
		return
	var lbl := action_label()
	# --- hunt ---
	if main.get("hunt") != null and main.hunt.do_action(lbl):
		return
	# --- /hunt ---
	if (lbl.begins_with("Тушить") or lbl == "Расчистить полосу") and main.weather.fire.do_action(lbl):
		return
	if lbl == "Перевязать":
		main.bandage()
		land_t = 1.0
		land_k = 0.6
		return
	if lbl.begins_with("Собрать"):
		var got: bool = main.take_pick(main.find_pick(position))
		if not got:
			# отказ всегда объясняем (раньше молча играл звук подбора, а вещь не появлялась в рюкзаке)
			if main.msg_t <= 0.0 or main.msg == "":
				main._say("Не вышло подобрать: нет места в коробе или предмет уже забрали")
			return
		if main.sfx != null:
			main.sfx.play_at("pickup", position + Vector3(0, 0.4, 0), -2.0, randf_range(0.9, 1.15))
		land_t = 0.55
		land_k = 0.85
		return
	if lbl == "Топить снег":
		main.melt_snow()
		land_t = 1.2
		land_k = 1.0
		return
	if lbl == "Пить":
		main.drink()
		land_t = 1.1
		land_k = 1.0
		return
	var st: Array = main.find_seat(position)
	if st.is_empty():
		return
	seat = st
	stand_pos = position
	state = "sit"
	vel = Vector3.ZERO

## Гибель: герой оседает и ложится на бок.
var deadb := 0.0
func _process_dead(delta: float) -> void:
	deadb = minf(1.0, deadb + delta * 1.2)
	var k := deadb * deadb * (3.0 - 2.0 * deadb)
	body.rotation.z = lerpf(0.0, 1.5, k)
	body.position.y = lerpf(0.0, 0.18, k)
	knee_l.rotation.x = lerpf(knee_l.rotation.x, 0.8, delta * 3.0)
	knee_r.rotation.x = lerpf(knee_r.rotation.x, 0.4, delta * 3.0)
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.6, delta * 3.0)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.3, delta * 3.0)
	torso.rotation.x = lerpf(torso.rotation.x, 0.3, delta * 3.0)

func revive(p: Vector3) -> void:
	pack_abort()
	state = "walk"
	deadb = 0.0
	body.rotation.z = 0.0
	position = p
	vel = Vector3.ZERO
	vy = 0.0
	airborne = false

func _stand_up() -> void:
	state = "walk"
	position = stand_pos

const WORLD_HALF_EXTENT := 512.0
const WORLD_EDGE_MARGIN := 0.35

func _process(delta: float) -> void:
	if tools != null:
		tools.process(delta)
	if gear != null:
		gear.call("tick", pack_stage)
	_process_main(delta)
	# Diagnostic map is finite: prevent walking beyond the 1 km square edge.
	var lim: float = maxf(WORLD_HALF_EXTENT, float(main.world_half())) - WORLD_EDGE_MARGIN
	position.x = clampf(position.x, -lim, lim)
	position.z = clampf(position.z, -lim, lim)
	_animate_model(delta)

func _process_main(delta: float) -> void:
	if main == null:
		return
	# Считаем вес один раз за кадр: инвентарь влияет на разгон и скорость,
	# но не должен повторно обходить все предметы из разных участков движения.
	var carried_load := 0.0
	if main.inventory != null:
		carried_load = clampf(main.inventory.weight() / main.inventory.capacity(), 0.0, 1.0)
	_ski_tick(delta)
	# промокание и высыхание ведёт survival.gd (дождь, костёр, укрытие)
	if state == "dead":
		pack_abort()
		_process_dead(delta)
		return
	if state == "sit":
		_process_sit(delta)
		return
	if state == "pack":
		_process_pack(delta)
		return
	# --- hunt: разделка туши на коленях (hunt.gd) ---
	if state == "butcher":
		main.hunt.hero_tick(delta)
		return
	# --- /hunt ---
	if main.vehicle != null and main.vehicle.driving:
		main.vehicle.hero_tick(delta)
		return
	if on_raft:
		main.raft.hero_tick(delta)
		return
	if pack_stage != "":
		pack_abort()
	if state == "climb":
		_process_climb(delta)
		return
	if _vault_t >= 0.0:
		_process_vault(delta)
		return
	sitb = maxf(0.0, sitb - delta * 4.0)
	climbb = maxf(0.0, climbb - delta * 4.0)
	_edge_msg_t = maxf(0.0, _edge_msg_t - delta)
	if tools != null and tools.busy():
		move_vec = Vector2.ZERO
	leg_l.rotation.z = 0.0
	leg_r.rotation.z = 0.0
	var mag := minf(move_vec.length(), 1.0)
	swamp_depth = main.swamp_depth_at(position.x, position.z) if main.has_method("swamp_depth_at") and not on_raft and not _in_cabin() else 0.0
	if swamp_depth > 0.22 and not airborne and depth < 0.6:
		var exertion := 0.12 + mag * 0.34
		swamp_sink = minf(1.3, swamp_sink + delta * swamp_depth * exertion)
	else:
		swamp_sink = maxf(0.0, swamp_sink - delta * (0.5 if swamp_depth < 0.1 else 0.045))   # вышел на твёрдое — ноги быстро поднимаются из-под травы
		if swamp_sink < 0.35:
			swamp_escape_progress = 0.0
	_wade_fx(delta, mag)
	var n: Vector3 = main.ground_normal(position.x, position.z)
	var down := Vector3(n.x, 0, n.z)
	var slope := down.length() / maxf(n.y, 0.01)
	if down.length() > 0.001:
		down = down.normalized()
	var d := Vector3.ZERO
	var target := Vector3.ZERO
	var uphill_in := 0.0   # 0..1: насколько джойстик тянет вверх по склону (нужно лыжам: «ёлочка» держит, а не скатывает)
	if mag > 0.12:
		d = Vector3(move_vec.x, 0, move_vec.y).normalized().rotated(Vector3.UP, cam_yaw)
		var along := d.dot(down)
		uphill_in = clampf(-along, 0.0, 1.0) * clampf(mag, 0.0, 1.0)
		var f := 1.0
		if along < 0.0:
			f = clampf(1.0 + along * slope * 0.7, 0.5, 1.0)
		else:
			f = minf(1.0 + along * slope * 0.2, 1.15)
		if on_skis():
			# лыжи: под уклон по снегу катят (до 1.7x), в горку — «ёлочкой», тяжело
			var sc := ski_cover()
			if along > 0.0:
				f = lerpf(f, minf(1.0 + along * slope * 0.9, 1.7), sc)
			else:
				f = lerpf(f, clampf(1.0 + along * slope * 1.1, 0.3, 1.0), 0.5 + 0.5 * sc)
		# подъём круче ~44° плавно замедляется (не стенка): 44° → 30° ещё ползём, к ~68° подъём гаснет и уводит вдоль склона
		if along < 0.0 and n.y < 0.72:
			f *= lerpf(1.0, climb_grip(n.y), clampf(-along, 0.0, 1.0))
		var stam: float = main.stamina
		running = mag > 0.92 and stam > 0.08 and (tools == null or tools.can_run()) and not crouch and not _in_cabin()
		# Масса содержимого короба влияет на походку: пустой и перегруженный
		# путник не должны двигаться с одинаковой скоростью и инерцией.
		var sp_base := (run_speed if running else speed) * (1.0 - carried_load * 0.16)
		var wf := 1.0 / (1.0 + swamp_depth * 1.15)
		if swamp_sink > 0.72 and int(main.inv.get("bog_pole", 0)) <= 0:
			wf *= lerpf(0.22, 0.09, clampf((swamp_sink - 0.72) / 0.58, 0.0, 1.0))   # ползком, но выбраться можно
			running = false
		if depth > 1.25:
			wf = 0.45
			running = false
		elif depth > 0.3:
			wf = 1.0 - (depth - 0.3) * 0.55
		# край мира: последние метры — непролазный бурелом и топь, идти всё тяжелее
		var ek: float = main.edge_k(position.x, position.z)
		if ek > 0.0:
			wf *= 1.0 - ek * 0.85
			if ek > 0.6 and _edge_msg_t <= 0.0:
				_edge_msg_t = 6.0
				main._say("Дальше непролазный бурелом и топь. Вернитесь.")
		target = d * sp_base * mag * f * wf * _sink_slow() * main.move_factor() * (tools.speed_factor() if tools != null else 1.0) * (0.5 if crouch else 1.0)
	else:
		running = false
	# крутой склон: человека тянет вниз, он теряет управление и катится
	# Скользкая крутая поверхность: интенсивность зависит от уклона, а не обнуляется каждый кадр.
	var s := 0.0 if airborne or depth > 0.6 else clampf((SLIDE_NY - n.y) / (SLIDE_NY - 0.30), 0.0, 1.0)
	sliding = lerpf(sliding, s, minf(1.0, 5.0 * delta))
	# Тяжёлый короб снижает не только скорость, но и отзывчивость разгона/торможения.
	# на крутом склоне трение падает быстро: от ~50° герой уже не удерживается и скользит вниз
	# пока подъём ещё держит (n.y > 0.36) и джойстик тянет вверх, сцепление есть: не теряем управление и не откатываемся
	var grip_hold := uphill_in * clampf((n.y - GRIP_ZERO_NY) / 0.1, 0.0, 1.0)
	var sliding_eff := sliding * (1.0 - 0.85 * grip_hold)
	var accel := 11.0 * (1.0 - minf(sliding_eff * 2.2, 0.92)) * (1.0 - carried_load * 0.22)
	if on_ice:
		accel *= 0.45  # лёд скользкий: разгон и торможение вдвое длиннее
	if on_skis():
		# скольжение: на снегу разгон и торможение длиннее, на склоне доски сами едут
		var skc := ski_cover()
		# «ёлочка» в горку держит сцепление: ход вверх не душим разгоном, как на спуске
		accel *= lerpf(1.0, 0.55, skc) * (1.0 - clampf((slope - 0.2) * 1.6, 0.0, 0.8) * skc * (1.0 - uphill_in * 0.85))
	if airborne:
		accel = 0.5
		target = vel
	elif land_t > 0.0:
		target *= 0.2
	vel = vel.move_toward(target, accel * delta)
	vel.y = 0.0
	if on_skis() and not airborne and depth < 0.5 and ski_cover() > 0.3 and slope > 0.18:
		vel += down * minf(slope - 0.15, 0.6) * 5.0 * ski_cover() * delta * (1.0 - uphill_in * 0.85)   # доски сами едут под уклон; в горку «ёлочкой» держат
	# Герой внутри препятствия (вещь поставили на него, постройка выросла рядом): плавно выталкиваем
	# наружу, пока не освободится, — иначе все шаги внутрь блокировки запрещены и он стоит намертво.
	if not airborne and main.blocked(position.x, position.z, 0.32, position.y):
		var bp: Vector3 = main.block_push(position.x, position.z, 0.32, position.y)
		if bp.z > 0.0:
			var out_step := minf(bp.z + 0.02, 2.5 * delta)
			position.x += bp.x * out_step
			position.z += bp.y * out_step
	var step := vel * delta
	var p := position
	if step.length() > 0.00001:
		if _can_walk(p + step):
			p += step
		elif _slide_step(p, step) != Vector3.INF:
			# крутой склон/скала впереди: скользим вдоль склона по касательной, а не упираемся
			var ts := _slide_step(p, step)
			p += ts
			vel = ts / maxf(delta, 0.0001) * 0.9
		elif _can_walk(p + Vector3(step.x, 0, 0)):
			p.x += step.x
			vel.z = 0.0
		elif _can_walk(p + Vector3(0, 0, step.z)):
			p.z += step.z
			vel.x = 0.0
		else:
			# упёрлись в крутую стену: если это скала, а не дерево — начинаем лезть
			var q := position + d * 0.5
			var nq: Vector3 = main.ground_normal(q.x, q.z)
			if mag > 0.5 and nq.y < 0.25 and depth < 0.5 and not main.blocked(q.x, q.z, 0.2) and float(main.stamina) > 0.1 and main.ground_at(q.x, q.z) > position.y + 0.3:
				if on_skis():
					_ski_say("На лыжах не вскарабкаться. Снимите лыжи")
				else:
					state = "climb"
			vel = Vector3.ZERO
	# упёрлись в бревно выше колена: через 0,25 с упора — перелезаем (или встаём на него)
	if mag > 0.5 and step.length() > 0.00001 and Vector2(p.x - position.x, p.z - position.z).length() < step.length() * 0.45 and not airborne and depth < 0.6:
		_vault_push += delta
		if _vault_push > 0.25 and on_skis():
			_vault_push = 0.0
			_ski_say("На лыжах через бревно не перелезть. Снимите лыжи")
		elif _vault_push > 0.25:
			_vault_push = 0.0
			var vt: Vector3 = main.log_vault(position, d, 0.32)
			if vt.x < 1e8:
				hop_to(vt, VAULT_TIME, 0.45)
				main.stamina = maxf(0.0, float(main.stamina) - 0.01)
	else:
		_vault_push = 0.0
	var moved_h := Vector2(p.x - position.x, p.z - position.z).length()
	position.x = p.x
	position.z = p.z
	_unstick(delta, mag, moved_h, step.length())
	# На крутом склоне сила тяжести постепенно тянет вниз; не телепортируем героя через препятствия.
	if sliding_eff > 0.05 and depth < 0.5 and not airborne:
		vel += down * (2.6 + 9.2 * sliding_eff) * delta
		# Wet/icy slopes retain momentum downhill; soft ground damps the skid.
		var skid_surface := clampf((main.weather.ice * 0.7 + main.weather.wet * 0.3) - swamp_depth * 0.45, 0.0, 1.0)
		vel *= 1.0 - skid_surface * sliding * delta * 0.65
	var sp := vel.length()
	moving = sp > 0.25
	if moving and (mag > 0.12 or sliding > 0.2):
		var face: Vector3 = d if mag > 0.12 and sliding < 0.4 else vel.normalized()
		body.rotation.y = lerp_angle(body.rotation.y, atan2(face.x, face.z), minf(1.0, 9.0 * delta))
	var ground: float = main.ground_at(position.x, position.z)
	var iced: bool = main.weather.ice >= 0.85
	var wl: float = main.water_level(position.x, position.z)
	depth_under_ice = maxf(0.0, wl - ground)
	if iced and ice_hole_t > 0.0 and Vector2(position.x - ice_hole_pos.x, position.z - ice_hole_pos.z).length() < 2.4:
		iced = false  # полынья от провала: подо льдом вода
	ice_hole_t = maxf(0.0, ice_hole_t - delta)
	on_ice = iced and depth_under_ice > 0.25
	on_thin_ice = on_ice and float(main.weather.ice) < 0.93 and depth_under_ice > 0.5 and not airborne
	if on_thin_ice:
		_thin_ice_tick(delta, sp)
	depth = 0.0 if iced else maxf(0.0, wl - ground)
	var ty := ground
	if iced:
		ty = maxf(ground, wl)
	elif depth > 1.25:
		# на месте держится вертикально, над водой только голова и плечи; в гребке — спина у поверхности
		ty = wl - 1.0 - 0.5 * (1.0 - swim_spk) + sin(Time.get_ticks_msec() * 0.003) * 0.03
		soaked = 1.0
		# течение сносит вдоль реки: в стрежне сильнее, у берега и в озере слабее
		if main.raft != null:
			var fl: Vector2 = main.raft.flow_at(position.x, position.z)
			position.x += fl.x * delta
			position.z += fl.y * delta
	elif depth > 0.6:
		soaked = maxf(soaked, 0.5)
		# по пояс в проточной воде тоже сносит и холодит
		if main.raft != null:
			var fl2: Vector2 = main.raft.flow_at(position.x, position.z)
			var push := (depth - 0.6) * 0.35
			position.x += fl2.x * push * delta
			position.z += fl2.y * push * delta
	swimb = lerpf(swimb, 1.0 if depth > 1.25 else 0.0, minf(1.0, 4.0 * delta))
	# вертикаль: на подъёме ставим на опору; небольшой спуск — идём по земле;
	# обрыв — свободное падение с гравитацией и приземлением
	if ty >= position.y:
		if airborne:
			_land(-vy)
		position.y = ty
		vy = 0.0
		airborne = false
	elif not airborne and position.y - ty < maxf(0.8, sp * delta * 3.0 + 0.4) and depth <= 1.25:   # прилипание к земле на спуске: быстрый спуск по крутому не превращается в «полёт»
		position.y = ty
		vy = 0.0
	elif depth > 1.25 and not airborne:
		position.y = lerpf(position.y, ty, minf(1.0, 6.0 * delta))
	else:
		airborne = true
		vy -= 9.8 * delta
		position.y += vy * delta
		if position.y <= ty:
			position.y = ty
			_land(-vy)
			vy = 0.0
			airborne = false
	fallb = lerpf(fallb, 1.0 if (airborne and vy < -4.5) else 0.0, minf(1.0, 5.0 * delta))
	_update_sink(delta)
	land_t = maxf(0.0, land_t - delta)
	# походка: фаза от пройденного пути, размах от скорости
	var sn := clampf(sp / speed, 0.0, 1.6)
	run_mag = lerpf(run_mag, sn, minf(1.0, 8.0 * delta))
	var ph_prev := phase
	phase += sp * delta * 2.8
	# звук шага: каждый раз, когда нога касается земли (полупериод фазы)
	if floori(phase / PI) != floori(ph_prev / PI) and sp > 0.4 and (not airborne or swimb > 0.5) and main.sfx != null:
		main.sfx.step(swimb > 0.3, sp / speed * (0.35 if crouch else 1.0))
	var fwd := Vector3(sin(body.rotation.y), 0, cos(body.rotation.y))
	var incline := 0.0
	if sp > 0.1:
		incline = clampf(-fwd.dot(down) * slope, -0.8, 0.8)  # >0 вверх
	# крутой подъём: карабкается, помогая руками
	var want_climb := 1.0 if (incline > 0.55 and sp > 0.1) else 0.0
	climbing = lerpf(climbing, want_climb, minf(1.0, 6.0 * delta))
	lean = lerpf(lean, 0.05 * run_mag + maxf(incline, 0.0) * 0.5 - maxf(-incline, 0.0) * 0.15, minf(1.0, 5.0 * delta))
	var amp := 0.5 * minf(run_mag, 1.5)
	# В трясине шаг становится коротким и тяжёлым; чем глубже увязание,
	# тем сильнее герой пытается вытащить ноги, а не шагает обычной походкой.
	var bog_anim := clampf(swamp_sink / 1.05, 0.0, 1.0) * clampf(swamp_depth / 0.45, 0.0, 1.0)
	var bog_stride := 1.0 - bog_anim * 0.78
	var sw := sin(phase)
	if moving and signf(sw) != signf(last_sw) and main.feet != null and swimb < 0.2 and depth < 0.6 and not _in_cabin():
		var side := 1.0 if sw > 0.0 else -1.0
		var rgt := Vector3(cos(body.rotation.y), 0, -sin(body.rotation.y))
		main.feet.stamp(position + rgt * side * 0.11, body.rotation.y)
	last_sw = sw
	var cw := cos(phase)
	var up := 1.0 + maxf(incline, 0.0) * 0.8
	var br := sin(Time.get_ticks_msec() * 0.0017) * 0.012 * (1.0 - run_mag)
	leg_l.rotation.x = sw * amp * bog_stride
	leg_r.rotation.x = -sw * amp * bog_stride
	knee_l.rotation.x = maxf(0.0, -cw) * amp * (1.5 * up + bog_anim * 1.2) + 0.04
	knee_r.rotation.x = maxf(0.0, cw) * amp * (1.5 * up + bog_anim * 1.2) + 0.04
	ank_l.rotation.x = -(leg_l.rotation.x + knee_l.rotation.x) * 0.7 + maxf(0.0, sw) * amp * 0.5
	ank_r.rotation.x = -(leg_r.rotation.x + knee_r.rotation.x) * 0.7 + maxf(0.0, -sw) * amp * 0.5
	# руки с инерцией: догоняют нужный угол, а не прыгают
	arm_lx = lerpf(arm_lx, -sw * amp * 0.8, minf(1.0, 12.0 * get_process_delta_time()))
	arm_rx = lerpf(arm_rx, sw * amp * 0.8, minf(1.0, 12.0 * get_process_delta_time()))
	arm_l.rotation.x = arm_lx
	arm_r.rotation.x = arm_rx
	arm_l.rotation.z = 0.05
	arm_r.rotation.z = -0.05
	elb_l.rotation.x = -0.2 - maxf(0.0, sw) * amp * 0.5
	elb_r.rotation.x = -0.2 - maxf(0.0, -sw) * amp * 0.5
	# В глубокой жиже руки разводятся для равновесия и работают рывками.
	var bog_brace := bog_anim * (0.28 + 0.12 * absf(sin(Time.get_ticks_msec() * 0.006)))
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.85 - sw * 0.18, bog_brace)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.85 + sw * 0.18, bog_brace)
	arm_l.rotation.z = lerpf(arm_l.rotation.z, 0.42, bog_brace)
	arm_r.rotation.z = lerpf(arm_r.rotation.z, -0.42, bog_brace)
	elb_l.rotation.x = lerpf(elb_l.rotation.x, -0.75, bog_brace)
	elb_r.rotation.x = lerpf(elb_r.rotation.x, -0.75, bog_brace)
	var cl := climbing
	if cl > 0.01:
		# руки тянутся вперёд-вверх и перехватывают склон, колени высоко
		arm_l.rotation.x = lerpf(arm_l.rotation.x, -1.6 - sw * 0.5, cl)
		arm_r.rotation.x = lerpf(arm_r.rotation.x, -1.6 + sw * 0.5, cl)
		elb_l.rotation.x = lerpf(elb_l.rotation.x, -0.5 - maxf(0.0, sw) * 0.6, cl)
		elb_r.rotation.x = lerpf(elb_r.rotation.x, -0.5 - maxf(0.0, -sw) * 0.6, cl)
		leg_l.rotation.x = lerpf(leg_l.rotation.x, sw * 0.45 - 0.45, cl)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, -sw * 0.45 - 0.45, cl)
		knee_l.rotation.x = lerpf(knee_l.rotation.x, 0.6 + maxf(0.0, -cw) * 0.6, cl)
		knee_r.rotation.x = lerpf(knee_r.rotation.x, 0.6 + maxf(0.0, cw) * 0.6, cl)
	torso.rotation.x = lean + br + cl * 0.45 + bog_anim * 0.16
	# полы кафтана идут за ногой наполовину
	skirt_l.rotation.x = leg_l.rotation.x * 0.5
	skirt_r.rotation.x = leg_r.rotation.x * 0.5
	# крен в повороте, покачивание таза, голова держит горизонт
	var yaw_rate := wrapf(body.rotation.y - last_yaw, -PI, PI) / maxf(delta, 0.001)
	last_yaw = body.rotation.y
	turn = lerpf(turn, clampf(yaw_rate * 0.04 * run_mag, -0.18, 0.18), minf(1.0, 6.0 * delta))
	var idle := 1.0 - minf(run_mag * 2.0, 1.0)
	var t_ms := Time.get_ticks_msec() * 0.001
	torso.position.x = sw * 0.025 * run_mag + sin(t_ms * 0.4) * 0.015 * idle
	head_n.rotation.x = -(torso.rotation.x) * 0.6
	torso.rotation.y = -sw * 0.09 * run_mag
	torso.rotation.z = sw * 0.03 * run_mag - turn
	head_n.rotation.y = sw * 0.05 * run_mag
	body.position.y = (absf(cw) - 0.6) * 0.05 * run_mag + minf(slope, 1.0) * 0.08 - cl * 0.15 - swamp_sink * 0.42
	# хромота: при ране ноги корпус проседает на больную сторону
	var limp: float = 1.0 - main.move_factor()
	if limp > 0.05:
		torso.rotation.z += maxf(0.0, sin(phase)) * 0.2 * limp * minf(run_mag * 2.0, 1.0)
		body.position.y -= maxf(0.0, sin(phase)) * 0.06 * limp
	_pose_fall_land()
	_pose_swim(delta, sp)

## Тонкий лёд над глубокой водой: потрескивает при ходьбе, при беге и тяжёлой ноше может проломиться.
func _thin_ice_tick(delta: float, sp: float) -> void:
	var thin := clampf((0.93 - float(main.weather.ice)) / 0.08, 0.0, 1.0)
	var load := 0.0
	if main.survival != null:
		load = main.survival.load_k
	if sp > 0.3:
		_ice_crack_t -= delta
		if _ice_crack_t <= 0.0:
			_ice_crack_t = randf_range(0.9, 2.4) * (0.5 if running else 1.0)
			if main.sfx != null:
				main.sfx.play_at("icecrack", position, -4.0 + thin * 4.0, randf_range(0.85, 1.2))
		var risk := thin * (0.012 + 0.03 * load) * (4.0 if running else 1.0) * minf(sp / speed, 1.6)
		if randf() < risk * delta:
			break_ice()

## Провал: полынья вокруг, ледяная вода — рывок холода и испуг.
func break_ice() -> void:
	ice_hole_pos = position
	ice_hole_t = 14.0
	on_ice = false
	on_thin_ice = false
	soaked = 1.0
	vel = Vector3.ZERO
	main.warmth = maxf(0.0, float(main.warmth) - 0.15)
	main.stamina = maxf(0.0, float(main.stamina) - 0.2)
	main._say("Лёд проломился! Выбирайтесь на берег и обсушитесь у костра.")
	main.msg_t = 6.0
	if main.sfx != null:
		main.sfx.play_at("icecrack", position, 2.0, 0.7)
		main.sfx.play_at("splash", position, 0.0, 0.9)

## Насколько ноги ушли в снег и в грязь (по щиколотку, по колено, по пояс).
func _update_sink(delta: float) -> void:
	var sk := Vector2.ZERO
	if main.feet != null and not airborne and swimb < 0.2:
		sk = main.feet.sink_at(position) if not _in_cabin() else Vector2.ZERO
	# снегоступы и лыжи: меньше вязнешь в снегу
	if main.inventory != null and sk.x > 0.0:
		sk.x *= main.inventory.snow_k()
	sink = sk.x
	mud_sink = lerpf(mud_sink, sk.y, minf(1.0, 3.0 * delta))

func _sink_slow() -> float:
	if main.feet == null:
		return 1.0
	return main.feet.slow(Vector2(sink, mud_sink)) * ski_speed() / (1.0 + swamp_sink * 1.8)

# ---------- лыжи: обувь-инструмент зимы ----------
# Надеваются кнопкой (toggle_skis). На снегу: быстрее и не вязнут, под уклон катят. Без снега, на льду,
# в чаще — тяжело и медленно; на лыжах нельзя лазить, перелезать брёвна и входить в воду; в избе и на плоту снимаются.
const SKI_GROUND_K := 0.55      # скорость на лыжах по голой земле/камням
const SKI_COVER_DEPTH := 0.12   # глубина снега, с которой лыжи «едут» полностью
var _ski_msg_t := 0.0
var _ski_vis := ""

func on_skis() -> bool:
	return main != null and bool(main.skis_on)

func has_skis() -> bool:
	return main != null and int(main.inv.get("skis", 0)) > 0

## Покров под ногами для лыж: 0 — голая земля, 1 — снег в полную силу.
func ski_cover() -> float:
	if main == null or main.feet == null or _in_cabin():
		return 0.0
	return clampf(float(main.feet.snow_depth(position.x, position.z)) / SKI_COVER_DEPTH, 0.0, 1.0)

## Множитель скорости от лыж (1 — не надеты): снег — «snow_speed», земля — тяжело, лёд и чаща — хуже.
func ski_speed() -> float:
	if not on_skis():
		return 1.0
	var c := ski_cover()
	var k := lerpf(SKI_GROUND_K, main.inventory.snow_speed(), c)
	if on_ice:
		k *= 0.6
	var fd: float = main.forest_density(position.x, position.z)
	if fd > 0.45:
		k *= lerpf(1.0, 0.65, clampf((fd - 0.45) / 0.4, 0.0, 1.0))   # подлесок, бурелом
	return k

## Дополнительный расход сил на лыжах вне снега/льда/чащи (main._update_stats).
func ski_drain() -> float:
	if not on_skis() or not moving:
		return 0.0
	var fd: float = main.forest_density(position.x, position.z)
	return (1.0 - ski_cover()) * 0.005 + (0.003 if on_ice else 0.0) + clampf((fd - 0.45) / 0.4, 0.0, 1.0) * 0.002

func _ski_say(t: String) -> void:
	if _ski_msg_t <= 0.0:
		_ski_msg_t = 5.0
		main._say(t)

func _ski_block_reason() -> String:
	if _in_cabin():
		return "В избе лыжи не нужны"
	if on_raft:
		return "На плоту лыжи не надеть"
	if swimb > 0.2 or depth > 0.3:
		return "В воде лыжи не надеть"
	if swamp_sink > 0.3:
		return "В трясине лыжи не надеть"
	if airborne or state != "walk":
		return "Сейчас не получится"
	return ""

## Кнопка «Надеть лыжи» / «Снять лыжи» (HUD и рюкзак).
func toggle_skis() -> void:
	if main == null or state == "dead":
		return
	if on_skis():
		main.skis_on = false
		refresh_clothing()
		main._say("Лыжи сняты и закинуты за спину")
		land_t = 0.7
		land_k = 0.45
		return
	if not has_skis():
		main._say("Нет лыж")
		return
	var why := _ski_block_reason()
	if why != "":
		main._say(why)
		return
	main.skis_on = true
	refresh_clothing()
	var c := ski_cover()
	main._say("Лыжи надеты: по снегу легко, по земле и в чаще тяжело" if c > 0.5 else "Лыжи надеты, но снега мало: по земле идти тяжело")
	vel = Vector3.ZERO
	land_t = 0.9
	land_k = 0.5

## Каждый кадр: лыжи сами снимаются в избе, на плоту, в воде, при пропаже; вид (ноги/спина) обновляется.
func _ski_tick(delta: float) -> void:
	_ski_msg_t = maxf(0.0, _ski_msg_t - delta)
	if main.skis_on:
		var why := ""
		if not has_skis():
			why = "Лыж больше нет"
		elif _in_cabin():
			why = "Лыжи сняты у порога"
		elif on_raft:
			why = "Лыжи сняты: плот"
		elif depth > 0.45 or swimb > 0.2:
			why = "Лыжи сняты: вода"
		if why != "":
			main.skis_on = false
			main._say(why)
		elif move_vec.length() > 0.5 and not airborne and float(main.weather.ice) < 0.85:
			var q := position + Vector3(move_vec.x, 0, move_vec.y).normalized().rotated(Vector3.UP, cam_yaw) * 0.7
			if main.water_level(q.x, q.z) - main.ground_at(q.x, q.z) > 0.28:
				_ski_say("На лыжах в воду нельзя. Снимите лыжи")
	var key := "on" if main.skis_on else ("back" if has_skis() else "")
	if key != _ski_vis:
		_ski_vis = key
		refresh_clothing()

## Падение: руки в стороны и вверх, ноги поджаты. Приземление: глубокий присед.
func _pose_fall_land() -> void:
	var f := fallb
	if f > 0.01:
		# руки чуть вперёд и в стороны для равновесия, ноги готовятся к приземлению
		arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.7, f)
		arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.6, f)
		arm_l.rotation.z = lerpf(arm_l.rotation.z, 0.45, f)
		arm_r.rotation.z = lerpf(arm_r.rotation.z, -0.45, f)
		leg_l.rotation.x = lerpf(leg_l.rotation.x, -0.35, f)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, 0.05, f)
		knee_l.rotation.x = lerpf(knee_l.rotation.x, 0.6, f)
		knee_r.rotation.x = lerpf(knee_r.rotation.x, 0.35, f)
		torso.rotation.x = lerpf(torso.rotation.x, 0.12, f)
	if land_t > 0.0:
		var k := clampf(land_t * 3.0, 0.0, 1.0) * land_k
		leg_l.rotation.x = lerpf(leg_l.rotation.x, -1.0, k)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, -0.8, k)
		knee_l.rotation.x = lerpf(knee_l.rotation.x, 1.7, k)
		knee_r.rotation.x = lerpf(knee_r.rotation.x, 1.5, k)
		ank_l.rotation.x = lerpf(ank_l.rotation.x, -0.6, k)
		ank_r.rotation.x = lerpf(ank_r.rotation.x, -0.6, k)
		torso.rotation.x = lerpf(torso.rotation.x, 0.6, k)
		arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.9, k)
		arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.9, k)
		body.position.y -= 0.45 * k

## Плавание брассом: тело горизонтально, руки гребут, ноги толкаются.
func _pose_swim(delta: float, sp: float) -> void:
	var b := swimb
	if b < 0.01:
		body.rotation.x = 0.0
		body.position.x = 0.0
		body.position.z = 0.0
		return
	# брасс: гребок → подтягивание рук и ног → толчок ногами и скольжение; на месте — держится вертикально
	var spk := clampf(sp / 1.4, 0.0, 1.0)
	swim_spk = lerpf(swim_spk, spk, minf(1.0, delta * 3.0))
	spk = swim_spk
	cphase += delta * (1.5 + spk * 1.7)
	var ph := fposmod(cphase, TAU) / TAU
	var pull := smoothstep(0.0, 0.35, ph) * (1.0 - smoothstep(0.35, 0.6, ph))
	var tuck := smoothstep(0.3, 0.55, ph) * (1.0 - smoothstep(0.6, 0.72, ph))
	var glide := smoothstep(0.62, 0.75, ph)
	var pitch := b * lerpf(0.15, 1.35, spk)
	body.rotation.x = pitch
	var off := Vector3(0, 0.97 * (1.0 - cos(pitch)), -0.97 * sin(pitch))
	body.position = Basis(Vector3.UP, body.rotation.y) * off + Vector3(0, body.position.y * (1.0 - b) + pull * 0.05 * b, 0)
	var fwd := lerpf(-1.2, -2.8, spk)
	var ax := lerpf(fwd, -1.3, pull)
	var az := 0.15 + pull * 1.0 * (1.0 - tuck)
	var el := -pull * 1.3 - tuck * 0.6
	arm_l.rotation.x = lerpf(arm_l.rotation.x, ax, b)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, ax, b)
	arm_l.rotation.z = lerpf(arm_l.rotation.z, az, b)
	arm_r.rotation.z = lerpf(arm_r.rotation.z, -az, b)
	elb_l.rotation.x = lerpf(elb_l.rotation.x, el, b)
	elb_r.rotation.x = lerpf(elb_r.rotation.x, el, b)
	var hip := -tuck * 0.7 + glide * 0.1
	var kn := tuck * 1.5
	leg_l.rotation.x = lerpf(leg_l.rotation.x, hip, b)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, hip, b)
	leg_l.rotation.z = lerpf(leg_l.rotation.z, tuck * 0.35 + (1.0 - glide) * 0.1, b)
	leg_r.rotation.z = lerpf(leg_r.rotation.z, -tuck * 0.35 - (1.0 - glide) * 0.1, b)
	knee_l.rotation.x = lerpf(knee_l.rotation.x, kn, b)
	knee_r.rotation.x = lerpf(knee_r.rotation.x, kn, b)
	skirt_l.rotation.x = leg_l.rotation.x * 0.5
	skirt_r.rotation.x = leg_r.rotation.x * 0.5
	head_n.rotation.x = -pitch * 0.8

## Сидит на пне или бревне: ноги согнуты, руки на коленях, лёгкое дыхание.
func _process_sit(delta: float) -> void:
	if move_vec.length() > 0.6:
		_stand_up()
		return
	var sp: Vector3 = seat[0]
	var tgt := Vector3(sp.x, sp.y - 0.93, sp.z)
	position = position.lerp(tgt, minf(1.0, 8.0 * delta))
	body.rotation.y = lerp_angle(body.rotation.y, float(seat[1]), minf(1.0, 8.0 * delta))
	sitb = minf(1.0, sitb + delta * 3.0)
	moving = false
	running = false
	run_mag = 0.0
	climbing = 0.0
	var b := sitb
	var br := sin(Time.get_ticks_msec() * 0.0015)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, -1.45, b)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, -1.4, b)
	leg_l.rotation.z = -0.12 * b
	leg_r.rotation.z = 0.12 * b
	knee_l.rotation.x = lerpf(knee_l.rotation.x, 1.45, b)
	knee_r.rotation.x = lerpf(knee_r.rotation.x, 1.35, b)
	ank_l.rotation.x = lerpf(ank_l.rotation.x, 0.0, b)
	ank_r.rotation.x = lerpf(ank_r.rotation.x, 0.0, b)
	skirt_l.rotation.x = leg_l.rotation.x * 0.75
	skirt_r.rotation.x = leg_r.rotation.x * 0.75
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.75, b)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.7, b)
	arm_l.rotation.z = 0.12
	arm_r.rotation.z = -0.12
	elb_l.rotation.x = lerpf(elb_l.rotation.x, -0.55, b)
	elb_r.rotation.x = lerpf(elb_r.rotation.x, -0.6, b)
	torso.rotation.x = 0.22 + br * 0.015
	torso.rotation.y = 0.0
	torso.rotation.z = 0.0
	torso.position.x = 0.0
	head_n.rotation.x = -0.15
	head_n.rotation.y = sin(Time.get_ticks_msec() * 0.0004) * 0.35
	body.position = Vector3.ZERO
	body.rotation.x = 0.0

## Лазание по скале: лицом к стене, руки перехватывают выше, ноги ищут упор.
func _process_climb(delta: float) -> void:
	var n: Vector3 = main.ground_normal(position.x, position.z)
	var up_dir := -Vector3(n.x, 0, n.z)
	if up_dir.length() < 0.05:
		state = "walk"
		return
	up_dir = up_dir.normalized()
	var right := up_dir.cross(Vector3.UP).normalized()
	var mag := minf(move_vec.length(), 1.0)
	var d := Vector3.ZERO
	if mag > 0.12:
		d = Vector3(move_vec.x, 0, move_vec.y).normalized().rotated(Vector3.UP, cam_yaw)
	var climb_in := d.dot(up_dir) * mag
	var side := d.dot(right) * mag
	var stam: float = main.stamina
	if stam <= 0.01:
		# силы кончились — срыв
		state = "walk"
		position -= up_dir * 0.6
		return
	var slope := Vector3(n.x, 0, n.z).length() / maxf(n.y, 0.05)
	var dy := climb_in * 0.85 * delta
	var p := position + up_dir * (dy / maxf(slope, 0.6)) + right * side * 0.6 * delta
	var nn: Vector3 = main.ground_normal(p.x, p.z)
	if nn.y > 0.08 and not main.blocked(p.x, p.z, 0.25):
		position.x = p.x
		position.z = p.z
	position.y = main.ground_at(position.x, position.z)
	cphase += absf(dy) * 7.0 + absf(side) * delta * 5.0
	climb_t += climb_in * delta * 1.15 + side * delta * 0.4
	moving = absf(climb_in) > 0.1 or absf(side) > 0.1
	climbing = 1.0
	running = false
	# выбрались наверх или спустились на пологое
	if nn.y >= 0.6 or main.ground_normal(position.x, position.z).y >= 0.6:
		state = "walk"
		position += up_dir * (0.4 if climb_in > 0.0 else -0.2)
		return
	body.rotation.y = lerp_angle(body.rotation.y, atan2(up_dir.x, up_dir.z), minf(1.0, 8.0 * delta))
	climbb = minf(1.0, climbb + delta * 4.0)
	var c := sin(cphase)
	var b := climbb
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -2.5 - c * 0.45, b)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, -2.5 + c * 0.45, b)
	arm_l.rotation.z = 0.15
	arm_r.rotation.z = -0.15
	elb_l.rotation.x = lerpf(elb_l.rotation.x, -0.5 - maxf(0.0, c) * 0.8, b)
	elb_r.rotation.x = lerpf(elb_r.rotation.x, -0.5 - maxf(0.0, -c) * 0.8, b)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, -0.5 + c * 0.45, b)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, -0.5 - c * 0.45, b)
	knee_l.rotation.x = lerpf(knee_l.rotation.x, 0.9 - c * 0.5, b)
	knee_r.rotation.x = lerpf(knee_r.rotation.x, 0.9 + c * 0.5, b)
	skirt_l.rotation.x = leg_l.rotation.x * 0.5
	skirt_r.rotation.x = leg_r.rotation.x * 0.5
	torso.rotation.x = 0.4
	torso.rotation.z = c * 0.05
	head_n.rotation.x = -0.6
	body.position = Vector3(0, -0.1, -0.15)
	body.rotation.x = 0.0


# ---------- готовая модель с анимациями (Quaternius, CC0) ----------
const SK = preload("res://scripts/skin.gd")
const HA = preload("res://scripts/hero_anim.gd")      # выбор походки и переходы клипов
const HSKI = preload("res://scripts/hero_ski.gd")     # лыжная походка, палки, снежная пыль
const HS = preload("res://scripts/hero_skin.gd")
var model: Node3D
var m_ap: AnimationPlayer
var m_cur := ""
var _last_pos := Vector3.ZERO
var _hspeed := 0.0
var _lean_x := 0.0
var _lean_z := 0.0
var _lean_yaw := 0.0

## Герой внутри избы (отдельная локация): только ходьба, мир не трогаем.
func _in_cabin() -> bool:
	var c = main.camp.cabin_ctl if main != null and main.get("camp") != null else null
	if main != null and main.vehicle != null and main.vehicle.kunga != null and main.vehicle.kunga.inside:
		return true
	if main != null and main.station != null and main.station.inside:
		return true
	return c != null and c.inside

var m_sk: Skeleton3D

## Высота таза в текущем кадре анимации (в метрах модели).
func _pelvis_y() -> float:
	return m_sk.get_bone_global_pose(m_sk.find_bone("pelvis")).origin.y

func _build_model() -> void:
	var pal := {}
	if main.gen_ver >= 6:   # «Холм»: осень, дождь — тёмно-оливковая куртка-дождевик, тёмные штаны, резиновые сапоги
		pal = {"jacket": Color(0.20, 0.27, 0.15), "pants": Color(0.17, 0.19, 0.16), "boots": Color(0.08, 0.08, 0.07), "hair": Color(0.28, 0.2, 0.14)}
	var r := HS.build(self, pal)
	model = r["model"]
	m_ap = r["ap"]
	body.visible = false
	var sk: Skeleton3D = r["sk"]
	m_sk = sk
	var tsk := Transform3D()
	var belt := HS.mat(Color(0.2, 0.13, 0.08))
	var wood := HS.mat(Color(0.5, 0.38, 0.24))
	var roll := HS.mat(Color(0.42, 0.18, 0.13))
	var metal := HS.mat(Color(0.3, 0.3, 0.3))
	var ty: float = sk.get_bone_global_rest(sk.find_bone("spine_02")).origin.y
	var hipy: float = sk.get_bone_global_rest(sk.find_bone("pelvis")).origin.y
	# пояс с ножом, короб за спиной со скаткой и котелком
	_attach(sk, tsk, "pelvis", _loft([[0.0, 0.2, 0.165, 0.0], [0.07, 0.195, 0.16, 0.0]], 22, false, false), belt, Vector3(0, hipy + 0.07, 0.0))
	_build_pack(sk, ty, wood, roll, metal, belt)
	ski_fx = HSKI.new()
	ski_fx.setup(self, sk)
	# нож, топор, копьё: в руке и на поясе (после модификатора короба — поверх его позы)
	tools = preload("res://scripts/hero_tools.gd").new()
	add_child(tools)
	tools.setup(self, sk)

## Прикрепить меш к кости так, чтобы в позе покоя он стоял в точке pos (в метрах героя).
func _attach(sk: Skeleton3D, tsk: Transform3D, bone: String, mesh: Mesh, m: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, sc: Vector3 = Vector3.ONE) -> void:
	var bi := sk.find_bone(bone)
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	sk.add_child(ba)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	var want := Transform3D(Basis.from_euler(rot).scaled(sc), pos)
	mi.transform = (tsk * sk.get_bone_global_rest(bi)).affine_inverse() * want
	ba.add_child(mi)

func _play(n: String, sc: float = 1.0, blend: float = -1.0) -> void:
	var a := SK.find_anim(m_ap, [n])
	if a != "" and a != m_cur:
		# время перехода — по паре клипов (hero_anim.gd); шаг ↔ бег переносит фазу, а не начинает с нуля
		var from_n := m_cur.get_slice("/", m_cur.get_slice_count("/") - 1)
		var to_n := a.get_slice("/", a.get_slice_count("/") - 1)
		var bt := blend if blend >= 0.0 else HA.blend_time(from_n, to_n)
		var ph := -1.0
		if m_cur != "" and HA.keeps_phase(from_n, to_n) and m_ap.current_animation_length > 0.0:
			ph = m_ap.current_animation_position / m_ap.current_animation_length
		m_ap.play(a, bt)
		if ph >= 0.0:
			m_ap.seek(ph * m_ap.get_animation(a).length, false)
		m_cur = a
	m_ap.speed_scale = sc

## Скорость земли клипов (м/с при speed_scale = 1), см. tests/hero_stride_probe.gd.
const STRIDE_WALK := 0.97
const STRIDE_JOG := 4.2
var _gait := "idle"       # походка с гистерезисом (hero_anim.gd)
var _air_t := 0.0         # сколько в воздухе: клип прыжка не мигает на кочках
var ski_fx                # hero_ski.gd: лыжная походка (создаётся вместе с моделью)

func _animate_model(delta: float) -> void:
	if model == null:
		return
	var d := position - _last_pos
	_last_pos = position
	_hspeed = lerpf(_hspeed, Vector2(d.x, d.z).length() / maxf(delta, 0.001), minf(1.0, delta * 8.0))
	# только поворот: наклоны старого тела (присед при остановке, крен) модели не нужны
	model.rotation = Vector3(0, body.rotation.y, 0)
	# GLB-модель должна опускаться вместе с физическим провалом в трясину,
	# а не только с мелкой грязью из карты следов.
	model.position = Vector3(0, -mud_sink - swamp_sink * 0.72, 0)
	_air_t = _air_t + delta if airborne else 0.0
	if ski_fx != null:
		ski_fx.update(delta, _hspeed)   # лыжи: веса режимов, наклон по склону, палки, пыль, звук
	if state == "dead":
		_play("Death01", 1.0, 0.2)
		return
	if tools != null and state == "walk" and swimb < 0.5 and tools.anim_override():
		return
	# --- hunt: разделка — на колене, руки работают (время кадра считает hunt.gd) ---
	if state == "butcher":
		_play("Fixing_Kneeling", 0.0, 0.0)
		m_ap.seek(main.hunt.kneel_time(), true)
		return
	# --- /hunt ---
	if state == "pack":
		# опускание на колено ведём сами по времени последовательности; руки — модификатор
		_play("Fixing_Kneeling", 0.0, 0.0)
		m_ap.seek(_pk_anim_time(), true)
		return
	if state == "sit":
		_play("Sitting_Idle", 1.0, 0.4)
		model.rotation = Vector3(0, body.rotation.y, 0)
		# таз точно над сиденьем: смещение позы анимации убираем
		var pl: Vector3 = m_sk.get_bone_global_pose(m_sk.find_bone("pelvis")).origin
		model.position = Vector3(0, 1.03, 0) - model.basis * Vector3(pl.x, pl.y, pl.z + 0.04)
		return
	if on_raft:
		_play("Idle", 1.0, 0.3)
		return
	if swimb > 0.5:
		# поза плавания уже в анимации: только поворот и высота над водой
		model.rotation = Vector3(0, body.rotation.y, 0)
		model.position = Vector3(0, main.water_level(position.x, position.z) - 0.12 - position.y - _pelvis_y(), 0)
		if _hspeed > 0.3:
			_play("Swim_Fwd", clampf(_hspeed / 1.6, 0.6, 1.3))
		else:
			_play("Swim_Idle")
		return
	if state == "climb":
		# подъём: клип ClimbUp_1m идёт вперёд по ходу лазания, спуск — тот же клип назад
		_play("ClimbUp_1m", 0.0, 0.12)
		var cl_a := m_ap.get_animation(m_cur)
		if cl_a != null and cl_a.length > 0.0:
			m_ap.seek(fposmod(climb_t, cl_a.length), true)
		return
	if airborne and vy < -2.5 and _air_t > 0.1:
		_play("Jump", 1.0, 0.15)
		return
	# --- combat: присед ---
	if crouch:
		if swimb > 0.3 or (tools != null and not tools.can_crouch()):
			crouch = false
		elif _hspeed > 0.15:
			_play("Crouch_Fwd", clampf(_hspeed / 0.85, 0.3, 1.5), 0.3)
			return
		else:
			_play("Crouch_Idle", 1.0, 0.3)
			return
	# --- /combat ---
	# лыжи надеты: база — Idle, ноги, таз, корпус и руки с палками ведёт модификатор hero_ski.gd
	if ski_fx != null and ski_fx.active:
		_play("Idle", 1.0, 0.3)
		model.rotation = Vector3(ski_fx.pitch, body.rotation.y, ski_fx.roll)
		return
	# Темп клипа = скорость тела / скорость земли клипа (замер tests/hero_stride_probe.gd:
	# Walk ≈ 0.97 м/с, Jog_Fwd ≈ 4.2 м/с при масштабе 1), иначе ноги скользят по земле.
	_gait = HA.gait(_gait, _hspeed)
	if _gait == "sprint":
		_play("Sprint", HA.scale_for("sprint", _hspeed))
	elif _gait == "jog":
		_play("Jog_Fwd", HA.scale_for("jog", _hspeed))
	elif _gait == "walk":
		_play("Walk", HA.scale_for("walk", _hspeed))
	else:
		_play("Idle")
	# наклон корпуса вперёд на бегу и крен на поворотах: тело «входит» в движение, а не скользит прямым
	var yaw_now: float = body.rotation.y
	var yaw_rate: float = wrapf(yaw_now - _lean_yaw, -PI, PI) / maxf(delta, 0.001)
	_lean_yaw = yaw_now
	var want_x: float = clampf((_hspeed - 1.0) / 5.5, 0.0, 1.0) * 0.13
	var want_z: float = clampf(yaw_rate * 0.025, -0.1, 0.1) * clampf(_hspeed / 3.0, 0.0, 1.0)
	var kl: float = minf(1.0, delta * 6.0)
	_lean_x = lerpf(_lean_x, want_x, kl)
	_lean_z = lerpf(_lean_z, want_z, kl)
	model.rotation = Vector3(_lean_x + (ski_fx.pitch if ski_fx != null else 0.0), yaw_now, _lean_z)


# ---------- короб: снять со спины, поставить перед собой, открыть; обратно — закинуть на плечи ----------
# Как это делают люди: выскользнуть левым плечом из лямки, правой рукой перехватить лямку,
# перекинуть короб вокруг правого бока вперёд, подхватить второй рукой, опуститься на колено
# и поставить на землю; открыть крышку. Надевают обратно в обратном порядке: закрыть,
# поднять, закинуть за правое плечо, просунуть левую руку в лямку, подбросить и встать ровно.
# Основа позы — анимация Fixing_Kneeling (опускание на колено), руки, корпус и голова
# дорабатываются поверх неё модификатором скелета (двухзвенная ИК к точкам хвата на коробе).

const PK_OPEN_T := 2.8
const PK_CLOSE_T := 2.7
const PK_KNEEL_T := 1.15        # кадр Fixing_Kneeling, где герой уже стоит на колене
var pack: Node3D                # весь короб, начало координат — середина дна
var pack_lid: Node3D            # крышка на петлях у дальней от спины стенки
var pack_straps: Array = []     # [левая, правая] лямки-петли
var pack_back: BoneAttachment3D # крепление к spine_03, пока короб на спине
var pack_stage := ""            # "", opening, open, closing
var pack_t := 0.0
var pack_eat_t := 0.0           # жест «в рот» при еде из короба
var _pk_off := Transform3D()    # короб относительно spine_03
var _pk_gy := 0.0               # высота земли перед героем (в осях скелета)
var _pk_mod: PackMod
var _pk_u := 0.0
var _pk_bones := {}
var _pk_head_fwd := Vector3.FORWARD

## Модификатор скелета: вызывается после применения анимации.
class PackMod extends SkeletonModifier3D:
	var hero: Node3D
	func _process_modification() -> void:
		hero._pk_modify(get_skeleton())

func _ss(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)

## Берестяная фактура: косое плетение из полос коры с тёмными чечевичками.
func _bark_tex() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for y in 64:
		for x in 64:
			var a := ((x + y) / 8) % 2
			var b := ((x - y + 64) / 8) % 2
			var over := (a + b) % 2 == 0
			var t := float((x + y) % 8 if over else (x - y + 64) % 8) / 8.0
			var c := Color(0.8, 0.66, 0.44) if over else Color(0.7, 0.55, 0.34)
			c = c.darkened(0.25 * absf(t - 0.5) * 2.0 * 0.6)
			if rng.randf() < 0.04:
				c = c.darkened(0.45)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

## Лента-петля лямки: полуэллипс в плоскости YZ (ширина по X), двусторонняя.
func _strap_mesh(ry: float, rz: float, w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 14
	for i in n + 1:
		var f := PI * float(i) / n
		# петля «коробкой»: сверху сразу уходит вперёд через плечо, вниз по груди, под мышку
		var sz := pow(sin(f), 0.4)
		var p := Vector3(0, cos(f) * ry, sz * rz)
		var nr := Vector3(0, cos(f) / ry, sz / rz).normalized()
		st.set_normal(nr)
		st.add_vertex(p + Vector3(-w * 0.5, 0, 0))
		st.set_normal(nr)
		st.add_vertex(p + Vector3(w * 0.5, 0, 0))
	for i in n:
		var k := i * 2
		for tri in [[k, k + 1, k + 2], [k + 1, k + 3, k + 2]]:
			st.add_index(tri[0]); st.add_index(tri[1]); st.add_index(tri[2])
			st.add_index(tri[0]); st.add_index(tri[2]); st.add_index(tri[1])
	return st.commit()

func _pk_part(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, sc: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.transform = Transform3D(Basis.from_euler(rot).scaled(sc), pos)
	parent.add_child(mi)
	return mi

## Мягкий заплечный вещмешок: объёмный корпус из ткани, горловина, клапан,
## кожаные усиления, прошитые швы и регулируемые плечевые ремни.
func _build_pack(sk: Skeleton3D, ty: float, wood: Material, roll: Material, metal: Material, belt: Material) -> void:
	var canvas := HS.mat(Color(0.48, 0.31, 0.18))
	var canvas_dark := HS.mat(Color(0.29, 0.19, 0.12))
	var leather := HS.mat(Color(0.19, 0.12, 0.075))
	var seam := HS.mat(Color(0.72, 0.55, 0.34))
	var inner := HS.mat(Color(0.12, 0.085, 0.055))
	pack = Node3D.new()
	pack.name = "ClothTravelSack"
	# Мешок имеет мягкое округлое сечение, расширяется в середине и стягивается у горловины.
	var sack := _loft([
		[0.015, 0.075, 0.065, 0.0],
		[0.055, 0.125, 0.085, 0.0],
		[0.15, 0.16, 0.105, 0.0],
		[0.27, 0.155, 0.105, 0.0],
		[0.345, 0.125, 0.09, 0.0],
		[0.385, 0.105, 0.078, 0.0]
	], 24, true, true)
	_pk_part(pack, sack, canvas, Vector3(0, 0, 0))
	# Тёмное дно и усиленная кожаная нижняя окантовка.
	_pk_part(pack, _tor(0.105, 0.125), leather, Vector3(0, 0.045, 0), Vector3.ZERO, Vector3(1, 0.42, 0.82))
	# Горловина: ткань собирается под шнуром, а не заканчивается жёсткой крышкой.
	_pk_part(pack, _tor(0.078, 0.105), canvas_dark, Vector3(0, 0.374, 0), Vector3.ZERO, Vector3(1, 0.55, 0.78))
	_pk_part(pack, _tor(0.087, 0.096), leather, Vector3(0, 0.39, 0), Vector3.ZERO, Vector3(1, 0.42, 0.78))
	_pk_part(pack, _cyl(0.009, 0.009, 0.22), seam, Vector3(0.105, 0.375, 0.0), Vector3(0, 0, PI * 0.5))
	# Два вертикальных шва и короткие поперечные закрепки на передней стороне.
	for sx in [-1.0, 1.0]:
		_pk_part(pack, _cyl(0.006, 0.006, 0.27), seam, Vector3(sx * 0.105, 0.19, 0.092), Vector3(0, 0, PI * 0.5))
		for yy in [0.075, 0.31]:
			_pk_part(pack, _cyl(0.004, 0.004, 0.09), seam, Vector3(sx * 0.105, yy, 0.092), Vector3(PI * 0.5, 0, 0))
	# Кожаные вертикальные накладки и ремни, охватывающие мешок.
	for sx in [-1.0, 1.0]:
		var strap := BoxMesh.new()
		strap.size = Vector3(0.035, 0.34, 0.012)
		_pk_part(pack, strap, leather, Vector3(sx * 0.115, 0.2, 0.096))
		var buckle := _tor(0.018, 0.024)
		_pk_part(pack, buckle, metal, Vector3(sx * 0.115, 0.29, 0.108), Vector3(PI * 0.5, 0, 0), Vector3(1, 1, 0.35))
	# Скатка/плед сверху и небольшой котелок сбоку сохраняют походный силуэт.
	_pk_part(pack, _cyl(0.065, 0.065, 0.32), roll, Vector3(0, 0.425, -0.015), Vector3(0, 0, PI * 0.5))
	_pk_part(pack, _cyl(0.052, 0.048, 0.09), metal, Vector3(0.205, 0.19, 0.0))
	_pk_part(pack, _tor(0.05, 0.058), leather, Vector3(0.205, 0.235, 0.0), Vector3(0, 0, PI * 0.5), Vector3(1, 1, 0.55))
	# Мягкий клапан на шарнире: его можно поднять при открытии вещмешка.
	pack_lid = Node3D.new()
	pack_lid.position = Vector3(0, 0.365, -0.075)
	pack.add_child(pack_lid)
	var flap := _loft([
		[0.0, 0.105, 0.025, 0.0],
		[0.025, 0.14, 0.035, 0.0],
		[0.045, 0.13, 0.03, 0.0]
	], 20, true, true)
	_pk_part(pack_lid, flap, canvas_dark, Vector3(0, 0.025, -0.015))
	_pk_part(pack_lid, _tor(0.105, 0.115), leather, Vector3(0, 0.035, -0.015), Vector3.ZERO, Vector3(1, 0.35, 0.65))
	# Лямки — широкие мягкие петли с кожаными концами; сохраняется прежняя IK-анимация снятия.
	var sm := _strap_mesh(0.26, 0.36, 0.055)
	for sx in [-1.0, 1.0]:
		var sn := Node3D.new()
		sn.position = Vector3(-sx * 0.12, 0.2, 0.1)
		pack.add_child(sn)
		_pk_part(sn, sm, leather, Vector3.ZERO)
		pack_straps.append(sn)
	pack_straps.reverse()
	var bi := sk.find_bone("spine_03")
	pack_back = BoneAttachment3D.new()
	pack_back.bone_name = "spine_03"
	sk.add_child(pack_back)
	var want := Transform3D(Basis(), Vector3(0, ty - 0.14, -0.28))
	_pk_off = sk.get_bone_global_rest(bi).affine_inverse() * want
	pack.transform = _pk_off
	pack_back.add_child(pack)
	for bn in ["spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "Head", "neck_01"]:
		_pk_bones[bn] = sk.find_bone(bn)
	var hb: int = _pk_bones["Head"]
	_pk_head_fwd = (sk.get_bone_global_rest(hb).basis.inverse() * Vector3(0, 0, 1)).normalized()
	_pk_mod = PackMod.new()
	_pk_mod.hero = self
	sk.add_child(_pk_mod)
func can_open_pack() -> bool:
	return state == "walk" and pack != null and not airborne and swimb < 0.2 and depth < 0.3 and land_t <= 0.0

func pack_open() -> bool:
	if not can_open_pack():
		return false
	if tools != null:
		tools.free_hands()
	state = "pack"
	pack_stage = "opening"
	pack_t = 0.0
	vel = Vector3.ZERO
	# земля перед героем: короб ставится на неё, а не в воздух/в склон
	_pk_gy = 0.0
	if main != null:
		var f := Vector3(sin(body.rotation.y), 0, cos(body.rotation.y))
		var gp := position + f * 0.78
		_pk_gy = clampf(stand_y(gp.x, gp.z) - position.y, -0.25, 0.25) + mud_sink
	pack.reparent(m_sk, true)
	_play("Fixing_Kneeling", 0.0, 0.0)
	return true

func pack_close() -> void:
	if pack_stage == "open" or pack_stage == "opening":
		# закрываем с того же места, где остановились
		var u := pack_t / PK_OPEN_T if pack_stage == "opening" else 1.0
		pack_stage = "closing"
		pack_t = (1.0 - u) * PK_CLOSE_T

func pack_eat() -> void:
	if pack_stage == "open":
		pack_eat_t = 1.3

## Сбросить сразу (удар зверя, гибель): короб снова на спине.
func pack_abort() -> void:
	if pack_stage == "":
		return
	pack_stage = ""
	pack_eat_t = 0.0
	pack.reparent(pack_back, false)
	pack.transform = _pk_off
	pack_lid.rotation = Vector3.ZERO
	for s: Node3D in pack_straps:
		s.scale = Vector3.ONE
	if state == "pack":
		state = "walk"
	m_cur = ""

func _process_pack(delta: float) -> void:
	moving = false
	running = false
	run_mag = 0.0
	climbing = 0.0
	vel = Vector3.ZERO
	pack_t += delta
	pack_eat_t = maxf(0.0, pack_eat_t - delta)
	if pack_stage == "opening":
		_pk_u = clampf(pack_t / PK_OPEN_T, 0.0, 1.0)
		if pack_t >= PK_OPEN_T:
			pack_stage = "open"
			pack_t = 0.0
	elif pack_stage == "open":
		_pk_u = 1.0
	elif pack_stage == "closing":
		_pk_u = clampf(1.0 - pack_t / PK_CLOSE_T, 0.0, 1.0)
		if pack_t >= PK_CLOSE_T:
			pack_abort()
			_play("Idle", 1.0, 0.3)
			return
	if main != null:
		position.y = lerpf(position.y, stand_y(position.x, position.z), minf(1.0, 8.0 * delta))

## Высота, на которой герой стоит в точке: земля, а на льду над водой — поверхность льда (а не дно под ним).
func stand_y(x: float, z: float) -> float:
	var g: float = main.ground_at(x, z)
	if float(main.weather.ice) >= 0.85:
		var wl: float = main.water_level(x, z)
		var in_hole := ice_hole_t > 0.0 and Vector2(x - ice_hole_pos.x, z - ice_hole_pos.z).length() < 2.4
		if wl - g > 0.25 and not in_hole:
			return maxf(g, wl)
	return g

## Время в Fixing_Kneeling: опускание на колено, пока короб идёт вниз.
func _pk_anim_time() -> float:
	return PK_KNEEL_T * _ss(0.45, 0.84, _pk_u)

## Короб в осях скелета для прогресса u (0 — на спине, 1 — стоит открытый перед героем).
func _pk_xf(u: float, k_back: Transform3D) -> Transform3D:
	var s1 := _ss(0.0, 0.2, u)
	var s2 := _ss(0.18, 0.48, u)
	var s3 := _ss(0.5, 0.82, u)
	# 1) левая лямка слетает: короб виснет на правом плече и заваливается влево-вниз
	var piv := Vector3(-0.16, 1.44, -0.06)
	var roll := 0.5 * s1 * (1.0 - s2)
	var rb := Basis(Vector3(0, 0, 1), -roll) * Basis(Vector3(0, 1, 0), -0.25 * s1 * (1.0 - s2))
	var t := Transform3D(rb, piv - rb * piv) * k_back
	# 2) перекидывает вокруг правого бока вперёд: оборот вокруг вертикали через героя
	var th := PI * s2
	var ob := Basis(Vector3.UP, th)
	t = Transform3D(ob, Vector3.ZERO) * t
	var dir := ob * Vector3(0, 0, -1)
	t.origin += dir * (0.09 * sin(th) + 0.1 * s2) + Vector3(0, -0.38 * s2 - 0.08 * sin(th), 0)
	# выравниваем наклон спины и ставим ровно
	var up_b := Basis(Vector3.UP, PI)
	t.basis = t.basis.slerp(up_b, s2 * s2)
	# 3) опускает на землю перед собой
	if s3 > 0.0:
		var g := Transform3D(up_b, Vector3(-0.03, _pk_gy, 0.78))
		var mid := t.interpolate_with(g, s3)
		# сначала вниз у живота, вперёд — вместе с шагом на колено
		mid.origin.z = lerpf(t.origin.z, g.origin.z, _ss(0.55, 0.74, u))
		t = mid
	return t

## Повернуть кость в осях скелета вокруг её начала.
func _pk_rot(sk: Skeleton3D, b: int, q: Quaternion) -> void:
	var par := sk.get_bone_parent(b)
	var gp := sk.get_bone_global_pose(par)
	var lp := sk.get_bone_pose_rotation(b)
	var g := gp.basis.get_rotation_quaternion() * lp
	sk.set_bone_pose_rotation(b, (gp.basis.get_rotation_quaternion().inverse() * (q * g)).normalized())

## Двухзвенная ИК руки: кисть в target, локоть в сторону pole; w — доля.
func _pk_ik(sk: Skeleton3D, side: String, target: Vector3, pole: Vector3, w: float) -> void:
	if w <= 0.001:
		return
	var bu: int = _pk_bones["upperarm_" + side]
	var bl: int = _pk_bones["lowerarm_" + side]
	var bh: int = _pk_bones["hand_" + side]
	var gp := sk.get_bone_global_pose(sk.get_bone_parent(bu))
	var lu := sk.get_bone_pose(bu)
	var ll := sk.get_bone_pose(bl)
	var lh := sk.get_bone_pose(bh)
	var gu := gp * lu
	var gl := gu * ll
	var gh := gl * lh
	var s := gu.origin
	var e := gl.origin
	var h := gh.origin
	var a := s.distance_to(e)
	var b := e.distance_to(h)
	var tv := target - s
	var c := clampf(tv.length(), absf(a - b) + 0.02, (a + b) * 0.995)
	var d := tv.normalized()
	var x := (a * a - b * b + c * c) / (2.0 * c)
	var hh := sqrt(maxf(a * a - x * x, 0.0))
	var pv := pole - s
	var perp := pv - d * pv.dot(d)
	if perp.length() < 0.0001:
		perp = Vector3(0, -1, 0)
	perp = perp.normalized()
	var e2 := s + d * x + perp * hh
	var t2 := s + d * c
	var q1 := Quaternion((e - s).normalized(), (e2 - s).normalized())
	var gu2 := Transform3D(Basis(q1) * gu.basis, s)
	var gl2 := gu2 * ll
	var wc := (gl2 * lh).origin
	var q2 := Quaternion((wc - gl2.origin).normalized(), (t2 - gl2.origin).normalized())
	var gl3 := Transform3D(Basis(q2) * gl2.basis, gl2.origin)
	var nu := (gp.basis.inverse() * gu2.basis).get_rotation_quaternion()
	var nl := (gu2.basis.inverse() * gl3.basis).get_rotation_quaternion()
	sk.set_bone_pose_rotation(bu, lu.basis.get_rotation_quaternion().slerp(nu, w))
	sk.set_bone_pose_rotation(bl, ll.basis.get_rotation_quaternion().slerp(nl, w))

func _pk_modify(sk: Skeleton3D) -> void:
	if pack_stage == "" or pack == null:
		return
	var u := _pk_u
	var closing := pack_stage == "closing"
	var tm := Time.get_ticks_msec() * 0.001
	# корпус: при снятии плечо уходит назад, при перекидывании — поворот вправо за коробом
	var s2b := sin(PI * _ss(0.15, 0.5, u))
	var twist := -0.38 * s2b
	var shrug := 0.0
	if closing and u < 0.14:
		# подбросить короб на спине, чтобы сел: короткий рывок плечами вверх
		shrug = sin(PI * u / 0.14) * 0.25
	var breathe := sin(tm * 1.6) * 0.02 * _ss(0.9, 1.0, u)
	_pk_rot(sk, _pk_bones["spine_02"], Quaternion(Vector3.UP, twist * 0.5))
	_pk_rot(sk, _pk_bones["spine_03"], Quaternion(Vector3.UP, twist * 0.5) * Quaternion(Vector3.RIGHT, breathe - shrug * 0.3))
	var lb := sin(PI * _ss(0.0, 0.24, u))  # левое плечо выкручивается из лямки
	_pk_rot(sk, _pk_bones["clavicle_l"], Quaternion(Vector3.RIGHT, -0.25 * lb) * Quaternion(Vector3.FORWARD, -0.2 * shrug))
	_pk_rot(sk, _pk_bones["clavicle_r"], Quaternion(Vector3.FORWARD, 0.2 * shrug))
	# короб
	var k_back := sk.get_bone_global_pose(_pk_bones["spine_03"]) * _pk_off
	var p := _pk_xf(u, k_back)
	pack.transform = p
	var lid_open := _ss(0.84, 0.99, u)
	pack_lid.rotation = Vector3(-2.05 * lid_open, 0, 0)
	# лямки: на плечах — петли, снятые — прижаты к коробу
	(pack_straps[0] as Node3D).scale = Vector3(1, lerpf(1.0, 0.85, _ss(0.02, 0.18, u)), lerpf(1.0, 0.2, _ss(0.02, 0.18, u)))
	(pack_straps[1] as Node3D).scale = Vector3(1, lerpf(1.0, 0.85, _ss(0.3, 0.5, u)), lerpf(1.0, 0.2, _ss(0.3, 0.5, u)))
	var lid_g := p * pack_lid.transform
	# правая рука: лямка у груди → корень лямки (держит короб на весу) → бок короба → край крышки → обод
	var hr := sk.get_bone_global_pose(_pk_bones["hand_r"]).origin
	var strap_f := p * Vector3(-0.1, 0.3, 0.38)
	var strap_top := p * Vector3(-0.1, 0.43, 0.1)
	var side_r := p * Vector3(0.2, 0.26, 0.03)
	var lid_edge := lid_g * Vector3(0.0, 0.03, 0.22)
	var rim_r := p * Vector3(0.12, 0.42, 0.13)
	var tr := strap_f.lerp(strap_top, _ss(0.17, 0.3, u))
	tr = tr.lerp(side_r, _ss(0.44, 0.56, u))
	tr = tr.lerp(lid_edge, _ss(0.8, 0.86, u))
	tr = tr.lerp(rim_r, _ss(0.95, 1.0, u))
	# еда: горсть ко рту и обратно
	if pack_eat_t > 0.0:
		var hp := sk.get_bone_global_pose(_pk_bones["Head"])
		var mouth := hp.origin + Vector3(-0.02, -0.02, 0.14)
		tr = tr.lerp(mouth, sin(PI * clampf(1.0 - pack_eat_t / 1.3, 0.0, 1.0)))
	var wr := _ss(0.0, 0.12, u)
	tr = hr.lerp(tr, minf(1.0, wr * 2.0))
	var sr := sk.get_bone_global_pose(_pk_bones["upperarm_r"]).origin
	_pk_ik(sk, "r", tr, sr + Vector3(-0.45, -0.35, -0.25 + 0.3 * _ss(0.5, 0.8, u)), wr)
	# левая рука: выскальзывает из лямки назад → ловит короб спереди → держит бок → обод
	var hl := sk.get_bone_global_pose(_pk_bones["hand_l"]).origin
	var back_l := Vector3(0.3, 1.02, -0.2)
	var side_l := p * Vector3(-0.2, 0.26, 0.03)
	var rim_l := p * Vector3(-0.13, 0.42, 0.12)
	var e := sin(PI * _ss(0.0, 0.3, u))
	var tl := hl.lerp(back_l, e)
	var f := _ss(0.3, 0.46, u)
	tl = tl.lerp(side_l, f)
	tl = tl.lerp(rim_l, _ss(0.93, 1.0, u))
	var wl := maxf(e, f)
	var sl := sk.get_bone_global_pose(_pk_bones["upperarm_l"]).origin
	_pk_ik(sk, "l", tl, sl + Vector3(0.45, -0.35, -0.3 + 0.3 * _ss(0.5, 0.8, u)), wl)
	# голова смотрит на короб
	var hb: int = _pk_bones["Head"]
	var hg := sk.get_bone_global_pose(hb)
	var look := (p * Vector3(0, 0.3, 0) - hg.origin).normalized()
	var fwd := (hg.basis * _pk_head_fwd).normalized()
	var wlook := 0.5 * _ss(0.38, 0.55, u)
	if wlook > 0.01 and fwd.dot(look) > -0.5:
		var q := Quaternion(fwd, look)
		_pk_rot(sk, hb, Quaternion.IDENTITY.slerp(q, wlook))


## Бредёт по трясине: тёмные комья и мутные круги у ног, видно, что это топь.
var _wade_p: CPUParticles3D = null
var _wade_ring: MeshInstance3D = null
func _wade_fx(delta: float, mag: float) -> void:
	var on := swamp_depth > 0.22 and not airborne
	if on and _wade_p == null:
		_wade_p = CPUParticles3D.new()
		_wade_p.amount = 28
		_wade_p.lifetime = 0.7
		_wade_p.emitting = false
		_wade_p.direction = Vector3.UP
		_wade_p.spread = 55.0
		_wade_p.initial_velocity_min = 0.9
		_wade_p.initial_velocity_max = 2.0
		_wade_p.gravity = Vector3(0, -7.0, 0)
		_wade_p.scale_amount_min = 0.5
		_wade_p.scale_amount_max = 1.2
		var pm := SphereMesh.new()
		pm.radius = 0.06; pm.height = 0.12; pm.radial_segments = 6; pm.rings = 3
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(0.12, 0.10, 0.06)
		mm.roughness = 0.4
		pm.material = mm
		_wade_p.mesh = pm
		add_child(_wade_p)
		_wade_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.42; tm.outer_radius = 0.5; tm.rings = 16; tm.ring_segments = 4
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(0.10, 0.14, 0.09, 0.55)
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.roughness = 0.2
		tm.material = rm
		_wade_ring.mesh = tm
		_wade_ring.scale = Vector3(1, 0.12, 1)
		add_child(_wade_ring)
	if _wade_p == null:
		return
	var moving_in := on and mag > 0.12
	_wade_p.emitting = moving_in
	_wade_p.position = Vector3(0, 0.05 - swamp_sink * 0.3, 0)
	_wade_ring.visible = on
	if on:
		var t := Time.get_ticks_msec() * 0.001
		var k := fmod(t * (0.6 + mag), 1.0)
		var sc := 1.0 + k * 1.4
		_wade_ring.scale = Vector3(sc, 0.12, sc)
		_wade_ring.position = Vector3(0, 0.04, 0)
		(_wade_ring.mesh.material as StandardMaterial3D).albedo_color.a = 0.55 * (1.0 - k) * clampf(swamp_depth / 0.5, 0.3, 1.0)
