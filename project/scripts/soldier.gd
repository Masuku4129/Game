class_name Soldier
extends Node3D
## Военнослужащий: форма цифровой камуфляж, каска с чехлом, разгрузка с магазинными подсумками, берцы, перчатки; на правом плече — АК-74
## (контуры деталей по чертежам: ствольная коробка, крышка, газовая трубка, цевьё, дульный тормоз АК-74, изогнутый магазин, приклад с выемками).
## Рост 1.78 м, ноль — под ногами, лицом в −Z. Суставы — Node3D (вращение по X: + = вперёд).
var j := {}                      # имя → сустав
var cam_mat: StandardMaterial3D
var skin: StandardMaterial3D
var dark: StandardMaterial3D
var leather: StandardMaterial3D
var web: StandardMaterial3D
var steel: StandardMaterial3D
var plum: StandardMaterial3D
var mag_mat: StandardMaterial3D
var rubber: StandardMaterial3D
var rifle: Node3D

func _m(c: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

func _mats() -> void:
	cam_mat = StandardMaterial3D.new()
	cam_mat.albedo_texture = load("res://assets/textures/camo_a.png")
	cam_mat.uv1_triplanar = true
	cam_mat.uv1_scale = Vector3(2.6, 2.6, 2.6)
	cam_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	cam_mat.albedo_color = Color(0.72, 0.74, 0.7)
	cam_mat.roughness = 0.92
	skin = _m(Color(0.74, 0.55, 0.43), 0.7)
	dark = _m(Color(0.07, 0.07, 0.065), 0.8)
	leather = _m(Color(0.08, 0.065, 0.05), 0.55)
	web = _m(Color(0.20, 0.22, 0.14), 0.95)
	steel = _m(Color(0.07, 0.07, 0.08), 0.42, 0.75)
	plum = _m(Color(0.30, 0.10, 0.065), 0.42)
	mag_mat = _m(Color(0.50, 0.17, 0.065), 0.5)
	rubber = _m(Color(0.04, 0.04, 0.04), 0.95)

func _node(name: String, parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = name
	n.position = pos
	parent.add_child(n)
	j[name] = n
	return n

func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _pf(pts: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for q in pts:
		p.append(Vector2(q[0], q[1]))
	return p

func _lathe(prof: Array, seg: int, sx := 1.0, sz := 1.0, caps := true) -> ArrayMesh:
	var b := MB.new()
	b.lathe(_pf(prof), seg, Transform3D.IDENTITY, sx, sz, Color.WHITE, 1.0, 1.0, caps)
	return b.commit()

## Конечность: сверху (y=0) вниз на длину len; радиусы r0 (сверху) → rm (середина) → r1 (низ)
func _limb(len: float, r0: float, rm: float, r1: float, sz := 0.92) -> ArrayMesh:
	return _lathe([[r1 * 0.55, -len], [r1, -len + 0.012], [rm, -len * 0.5], [r0, -0.012], [r0 * 0.6, 0.0]], 12, 1.0, sz)

var model: Node3D
var ap: AnimationPlayer
var sk: Skeleton3D
var _cur := ""

func build() -> void:
	_mats()
	var r := HeroSkin.build(self, {"jacket": Color(0.30, 0.34, 0.21), "pants": Color(0.27, 0.30, 0.21), "boots": Color(0.12, 0.10, 0.08), "fur": Color(0.22, 0.25, 0.17)})
	model = r["model"]
	ap = r["ap"]
	sk = r["sk"]
	# разгрузка (жилет с подсумками) — надутый слой поверх куртки
	_attach("spine_03", _vest_mesh(), _m(Color(0.20, 0.23, 0.15), 0.9), Vector3(0, 1.30, 0.01))
	_attach("pelvis", _belt_mesh(), _m(Color(0.16, 0.13, 0.09), 0.8), Vector3(0, 0.99, -0.03))
	# шлем
	var hm := SphereMesh.new()
	hm.radius = 0.125
	hm.height = 0.25
	hm.is_hemisphere = true
	hm.radial_segments = 20
	hm.rings = 8
	_attach("Head", hm, _m(Color(0.27, 0.31, 0.2), 0.7), Vector3(0, 1.70, -0.015), Vector3(-0.08, 0, 0), Vector3(1.0, 1.0, 1.1))
	var rim := TorusMesh.new()
	rim.inner_radius = 0.118
	rim.outer_radius = 0.138
	_attach("Head", rim, _m(Color(0.22, 0.25, 0.16), 0.7), Vector3(0, 1.705, -0.015), Vector3.ZERO, Vector3(1, 1.0, 1.1))
	rifle = _build_ak()
	var ba := BoneAttachment3D.new()
	ba.bone_name = "spine_03"
	sk.add_child(ba)
	ba.add_child(rifle)
	var rest := sk.get_bone_global_rest(sk.find_bone("spine_03"))
	# автомат на правом плече стволом вверх, чуть назад (ремень через плечо)
	rifle.transform = rest.affine_inverse() * Transform3D(Basis(Vector3.RIGHT, -0.14) * Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.BACK, PI / 2.0), Vector3(-0.24, 1.12, -0.08))
	play("Idle")

func _attach(bone: String, mesh: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO, sc := Vector3.ONE) -> void:
	var bi := sk.find_bone(bone)
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	sk.add_child(ba)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.transform = sk.get_bone_global_rest(bi).affine_inverse() * Transform3D(Basis.from_euler(rot).scaled(sc), pos)
	ba.add_child(mi)

func _vest_mesh() -> Mesh:
	var b := MB.new()
	b.box(Vector3(0, 0, 0.115), Vector3(0.34, 0.30, 0.04), Transform3D.IDENTITY, Color.WHITE)
	for i in 3:
		b.box(Vector3(-0.1 + i * 0.1, -0.1, 0.14), Vector3(0.075, 0.12, 0.05), Transform3D.IDENTITY, Color.WHITE)
	b.box(Vector3(0, 0, -0.105), Vector3(0.34, 0.30, 0.04), Transform3D.IDENTITY, Color.WHITE)
	return b.commit()

func _belt_mesh() -> Mesh:
	var b := MB.new()
	b.box(Vector3(0, 0, 0), Vector3(0.36, 0.05, 0.25), Transform3D.IDENTITY, Color.WHITE)
	return b.commit()

## Проиграть клип с плавным переходом; возвращает длину
func play(n: String, speed := 1.0, blend := 0.25) -> void:
	if ap == null or not ap.has_animation(n):
		return
	if n != _cur:
		ap.play(n, blend)
		_cur = n
	ap.speed_scale = speed

func walk(speed_scale := 1.4) -> void:
	play("Walk", speed_scale)

func stand() -> void:
	play("Idle")

func sit_enter() -> void:
	play("Sitting_Enter", 1.0, 0.2)

func sit() -> void:
	play("Sitting_Idle")

# совместимость со старым кодом
func set_pose_stand(_t: float) -> void:
	stand()

func _cylx(b: MB, prof: Array, seg := 14) -> void:
	# профиль: (радиус, x) → тело вращения вдоль оси X
	b.lathe(_pf(prof), seg, Transform3D(Basis(Vector3.BACK, -PI / 2.0)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)

func _build_ak() -> Node3D:
	var r := Node3D.new()
	r.name = "AK74"
	var st := MB.new()      # сталь
	var pl := MB.new()      # слива
	var mg := MB.new()      # магазин
	var ru := MB.new()      # резина
	# ствольная коробка и крышка
	st.extrude(_pf([[0.0, -0.032], [0.0, 0.030], [0.265, 0.030], [0.265, -0.032]]), -0.0175, 0.0175, Transform3D.IDENTITY, Color.WHITE, 6.0)
	st.extrude(_pf([[0.010, 0.030], [0.030, 0.043], [0.20, 0.048], [0.250, 0.041], [0.264, 0.030]]), -0.0165, 0.0165)
	for i in 5:
		st.box(Vector3(0.05 + 0.04 * i, 0.0475, 0.0), Vector3(0.006, 0.004, 0.036))
	# спусковая скоба
	st.tube(PackedVector3Array([Vector3(0.112, -0.03, 0), Vector3(0.115, -0.052, 0), Vector3(0.15, -0.064, 0), Vector3(0.19, -0.054, 0), Vector3(0.196, -0.03, 0)]), PackedFloat32Array([0.0035, 0.0035, 0.0035, 0.0035, 0.0035]), 5)
	st.box(Vector3(0.135, -0.045, 0), Vector3(0.006, 0.026, 0.004), Transform3D(Basis(Vector3.BACK, 0.35), Vector3.ZERO))
	# предохранитель, рукоятка затвора, прицельная планка и мушка
	st.extrude(_pf([[0.050, -0.030], [0.195, -0.030], [0.2, -0.018], [0.058, -0.012]]), 0.0175, 0.0215)
	st.box(Vector3(0.115, 0.002, 0.0245), Vector3(0.022, 0.011, 0.012))
	st.box(Vector3(0.305, 0.038, 0.0), Vector3(0.05, 0.012, 0.017))
	st.extrude(_pf([[0.30, 0.044], [0.375, 0.057], [0.38, 0.06], [0.30, 0.048]]), -0.0045, 0.0045)
	st.extrude(_pf([[0.552, 0.0], [0.552, 0.041], [0.565, 0.053], [0.577, 0.041], [0.577, 0.0]]), -0.0075, 0.0075)
	st.box(Vector3(0.565, 0.0625, 0.0), Vector3(0.003, 0.016, 0.003))
	st.box(Vector3(0.565, 0.048, 0.0095), Vector3(0.02, 0.016, 0.0025))
	st.box(Vector3(0.565, 0.048, -0.0095), Vector3(0.02, 0.016, 0.0025))
	# ствол, газовая трубка, газовый блок, дульный тормоз АК-74 (двухкамерный)
	_cylx(st, [[0.0078, 0.26], [0.0078, 0.552]], 10)
	_cylx(st, [[0.0108, 0.262], [0.0108, 0.43]], 12)
	st.box(Vector3(0.0, 0.024, 0.0), Vector3(0.001, 0.001, 0.001))
	_cylx(st, [[0.0115, 0.40], [0.0125, 0.404], [0.0125, 0.44], [0.0105, 0.444], [0.0078, 0.45]], 12)
	st.box(Vector3(0.42, -0.006, 0.0), Vector3(0.04, 0.026, 0.02))
	_cylx(st, [[0.0102, 0.552], [0.0125, 0.58], [0.0148, 0.588], [0.0148, 0.618], [0.0122, 0.622], [0.0148, 0.627], [0.0148, 0.656], [0.0105, 0.661]], 14)
	for i in 2:
		st.box(Vector3(0.604 + i * 0.039, 0.0, 0.0), Vector3(0.016, 0.008, 0.032), Transform3D.IDENTITY, Color(0.02, 0.02, 0.02))
	# крепление ремня
	st.box(Vector3(0.43, -0.022, 0.0), Vector3(0.012, 0.016, 0.006))
	# цевьё: нижнее и верхнее, рёбра
	pl.extrude(_pf([[0.215, 0.008], [0.215, -0.010], [0.222, -0.034], [0.372, -0.034], [0.386, -0.010], [0.386, 0.008]]), -0.0175, 0.0175, Transform3D.IDENTITY, Color.WHITE, 6.0)
	pl.extrude(_pf([[0.266, 0.010], [0.266, 0.040], [0.282, 0.050], [0.392, 0.046], [0.406, 0.030], [0.406, 0.010]]), -0.0165, 0.0165)
	for i in 5:
		ru.box(Vector3(0.245 + i * 0.03, -0.0, 0.0), Vector3(0.0035, 0.0035, 0.036), Transform3D.IDENTITY, Color(0.02, 0.02, 0.02))
	# пистолетная рукоятка и приклад с двумя выемками
	pl.extrude(_pf([[0.066, -0.030], [0.122, -0.030], [0.108, -0.080], [0.096, -0.127], [0.054, -0.122], [0.062, -0.080]]), -0.0165, 0.0165)
	pl.extrude(_pf([[0.0, 0.032], [-0.03, 0.034], [-0.265, 0.021], [-0.282, 0.0], [-0.287, -0.078], [-0.268, -0.086], [-0.03, -0.05], [0.0, -0.030]]), -0.018, 0.018)
	for sgn in [-1.0, 1.0]:
		ru.box(Vector3(-0.15, -0.012, 0.0185 * sgn), Vector3(0.14, 0.04, 0.003), Transform3D.IDENTITY, Color(0.06, 0.02, 0.012))
	ru.box(Vector3(-0.2865, -0.04, 0.0), Vector3(0.012, 0.09, 0.04))
	# магазин 5,45: дуга, рёбра
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var Rr := 0.36
	var ang := 0.66
	var steps := 10
	for i in steps + 1:
		var t := float(i) / float(steps)
		var cx := 0.200 + Rr * (1.0 - cos(ang * t))
		var cy := -0.030 - Rr * sin(ang * t)
		var nx := sin(ang * t)
		var ny := -cos(ang * t)
		# нормаль к центральной линии (в плоскости XY): вдоль +x при t=0
		var hw := 0.0225
		left.append(Vector2(cx - cos(ang * t) * hw, cy + sin(ang * t) * hw))
		right.append(Vector2(cx + cos(ang * t) * hw, cy - sin(ang * t) * hw))
	var poly := PackedVector2Array()
	for p in left:
		poly.append(p)
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	mg.extrude(poly, -0.0145, 0.0145, Transform3D.IDENTITY, Color.WHITE, 6.0)
	for i in range(1, steps, 1):
		var t := float(i) / float(steps)
		var cx := 0.200 + Rr * (1.0 - cos(ang * t))
		var cy := -0.030 - Rr * sin(ang * t)
		ru.box(Vector3(cx, cy, 0.0), Vector3(0.049, 0.006, 0.0305), Transform3D(Basis(Vector3.BACK, -ang * t), Vector3.ZERO) , Color(0.4, 0.13, 0.05))
	_mesh(r, st.commit(), steel)
	_mesh(r, pl.commit(), plum)
	_mesh(r, mg.commit(), mag_mat)
	_mesh(r, ru.commit(), rubber)
	return r

