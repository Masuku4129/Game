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

func build() -> void:
	_mats()
	var root := self
	var pelvis := _node("pelvis", root, Vector3(0, 0.93, 0))
	_mesh(pelvis, _lathe([[0.12, -0.12], [0.165, -0.04], [0.17, 0.04], [0.16, 0.10], [0.0, 0.10]], 14, 1.0, 0.68), cam_mat)
	# ремень и пряжка
	_mesh(pelvis, _lathe([[0.168, 0.075], [0.172, 0.08], [0.172, 0.125], [0.168, 0.13]], 16, 1.0, 0.7, false), dark)
	var bb := MB.new()
	bb.box(Vector3(0, 0.1, -0.126), Vector3(0.05, 0.045, 0.012))
	_mesh(pelvis, bb.commit(), steel)
	var spine := _node("spine", pelvis, Vector3(0, 0.10, 0))
	var chest := _node("chest", spine, Vector3(0, 0.12, 0))
	# китель: грудь/плечи
	_mesh(chest, _lathe([[0.15, -0.07], [0.19, 0.05], [0.205, 0.17], [0.195, 0.27], [0.15, 0.335], [0.07, 0.36], [0.0, 0.36]], 18, 1.0, 0.62), cam_mat)
	# разгрузка: нагрудная панель, подсумки под магазины АК, плечевые лямки, спина
	var wb := MB.new()
	wb.box(Vector3(0, 0.09, -0.118), Vector3(0.33, 0.25, 0.05))
	for i in 4:
		wb.box(Vector3(-0.115 + 0.077 * i, 0.075, -0.15), Vector3(0.066, 0.14, 0.045))
		wb.box(Vector3(-0.115 + 0.077 * i, 0.15, -0.16), Vector3(0.062, 0.018, 0.04))
	wb.box(Vector3(-0.125, 0.30, -0.095), Vector3(0.065, 0.12, 0.03), Transform3D(Basis(Vector3.BACK, 0.12)))
	wb.box(Vector3(0.125, 0.30, -0.095), Vector3(0.065, 0.12, 0.03), Transform3D(Basis(Vector3.BACK, -0.12)))
	wb.box(Vector3(0, 0.12, 0.112), Vector3(0.31, 0.3, 0.04))
	_mesh(chest, wb.commit(), web)
	# шея/голова
	var neck := _node("neck", chest, Vector3(0, 0.355, -0.01))
	_mesh(neck, _lathe([[0.052, -0.02], [0.05, 0.05], [0.046, 0.1]], 12, 1.0, 1.0), skin)
	_mesh(neck, _lathe([[0.06, -0.02], [0.062, 0.03], [0.055, 0.05]], 14, 1.0, 1.0, false), cam_mat)
	var head := _node("head", neck, Vector3(0, 0.1, 0))
	_mesh(head, _lathe([[0.0, -0.095], [0.048, -0.09], [0.074, -0.06], [0.086, -0.005], [0.088, 0.04], [0.078, 0.085], [0.05, 0.115], [0.0, 0.125]], 18, 1.0, 1.13), skin, Vector3(0, 0.1, 0.0))
	var face := MB.new()
	# нос, брови, глаза, рот, уши
	face.lathe(_pf([[0.014, 0.0], [0.011, 0.025], [0.004, 0.04]]), 8, Transform3D(Basis(Vector3.RIGHT, -PI / 2.0 - 0.25), Vector3(0, 0.085, -0.092)), 1.0, 1.0)
	_mesh(head, face.commit(), skin)
	var fd := MB.new()
	for s in [-1.0, 1.0]:
		fd.box(Vector3(0.033 * s, 0.1 + 0.03, -0.099), Vector3(0.034, 0.007, 0.01), Transform3D(Basis(Vector3.BACK, 0.12 * s)))
		fd.box(Vector3(0.033 * s, 0.1 + 0.014, -0.1), Vector3(0.016, 0.009, 0.006))
	fd.box(Vector3(0, 0.1 - 0.04, -0.097), Vector3(0.046, 0.006, 0.006))
	_mesh(head, fd.commit(), dark)
	for s in [-1.0, 1.0]:
		_mesh(head, _lathe([[0.0, -0.018], [0.014, -0.008], [0.016, 0.01], [0.0, 0.022]], 8, 0.6, 1.0), skin, Vector3(0.088 * s, 0.1, 0.0)).rotation.z = 1.4 * s
	# каска с чехлом, подбородочный ремень
	_mesh(head, _lathe([[0.124, 0.0], [0.128, 0.03], [0.119, 0.07], [0.095, 0.103], [0.05, 0.122], [0.0, 0.127]], 20, 1.0, 1.16), cam_mat, Vector3(0, 0.155, 0.01))
	_mesh(head, _lathe([[0.129, 0.0], [0.131, 0.012]], 20, 1.0, 1.16, false), dark, Vector3(0, 0.155, 0.01))
	var strap := MB.new()
	for s in [-1.0, 1.0]:
		strap.tube(PackedVector3Array([Vector3(0.09 * s, 0.17, -0.02), Vector3(0.088 * s, 0.1, -0.03), Vector3(0.05 * s, 0.045, -0.085), Vector3(0.0, 0.032, -0.1)]), PackedFloat32Array([0.004, 0.004, 0.004, 0.004]), 4)
	_mesh(head, strap.commit(), dark)
	var nv := MB.new()
	nv.box(Vector3(0, 0.255, -0.118), Vector3(0.05, 0.035, 0.02))
	_mesh(head, nv.commit(), dark)
	# руки
	for s in [-1.0, 1.0]:
		var nm := "L" if s < 0.0 else "R"
		var sh := _node("sh" + nm, chest, Vector3(0.195 * s, 0.31, 0.0))
		_mesh(sh, _lathe([[0.0, -0.01], [0.058, 0.0], [0.06, 0.03]], 12), cam_mat)
		_mesh(sh, _limb(0.30, 0.056, 0.05, 0.044), cam_mat)
		var el := _node("el" + nm, sh, Vector3(0, -0.30, 0))
		_mesh(el, _lathe([[0.0, -0.045], [0.046, -0.035], [0.047, 0.0]], 10), cam_mat)
		_mesh(el, _limb(0.27, 0.044, 0.038, 0.032), cam_mat)
		var wr := _node("wr" + nm, el, Vector3(0, -0.27, 0))
		# перчатка: ладонь + пальцы
		var gl := MB.new()
		gl.box(Vector3(0, -0.045, 0), Vector3(0.082, 0.085, 0.034))
		for f in 4:
			gl.box(Vector3(-0.03 + 0.02 * f, -0.105, -0.004), Vector3(0.017, 0.045, 0.026))
		gl.box(Vector3(0.05 * s * -1.0, -0.04, -0.012), Vector3(0.022, 0.06, 0.024), Transform3D(Basis(Vector3.BACK, 0.5 * s)))
		_mesh(wr, gl.commit(), dark)
	# ноги
	for s in [-1.0, 1.0]:
		var nm := "L" if s < 0.0 else "R"
		var hip := _node("hip" + nm, pelvis, Vector3(0.095 * s, -0.04, 0.0))
		_mesh(hip, _limb(0.46, 0.098, 0.08, 0.064, 0.95), cam_mat)
		var cargo := MB.new()
		cargo.box(Vector3(0.082 * s, -0.20, -0.012), Vector3(0.035, 0.16, 0.12))
		cargo.box(Vector3(0.1 * s, -0.17, -0.012), Vector3(0.008, 0.03, 0.05))
		_mesh(hip, cargo.commit(), cam_mat)
		var kn := _node("kn" + nm, hip, Vector3(0, -0.46, 0))
		_mesh(kn, _lathe([[0.0, -0.06], [0.062, -0.05], [0.066, 0.0]], 10), cam_mat)
		var kp := MB.new()
		kp.box(Vector3(0, -0.01, -0.062), Vector3(0.09, 0.1, 0.03))
		_mesh(kn, kp.commit(), dark)
		_mesh(kn, _limb(0.44, 0.064, 0.056, 0.05, 0.95), cam_mat)
		var an := _node("an" + nm, kn, Vector3(0, -0.44, 0))
		_boot(an)
	# АК-74 на правом плече
	rifle = _build_ak()
	chest.add_child(rifle)
	rifle.transform = Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), Vector3(0.30, -0.12, 0.02))
	_sling(chest)
	set_pose_stand(0.0)

func _boot(an: Node3D) -> void:
	# берец: голенище-цилиндр, носок/задник по контуру, подошва с протектором, шнуровка
	_mesh(an, _lathe([[0.056, 0.0], [0.058, 0.09], [0.054, 0.19], [0.052, 0.2], [0.0, 0.2]], 14, 1.0, 1.0, false), leather, Vector3(0, 0.02, 0.0))
	var b := MB.new()
	var pts := _pf([[0.0, 0.055], [0.0, 0.0], [-0.11, 0.0], [-0.115, 0.012], [-0.125, 0.04], [-0.1, 0.075], [-0.06, 0.085], [0.0, 0.1], [0.062, 0.1], [0.07, 0.04], [0.066, 0.0], [0.0, 0.0]])
	pts = _pf([[0.07, 0.0], [0.072, 0.03], [0.062, 0.1], [-0.03, 0.095], [-0.1, 0.075], [-0.135, 0.04], [-0.14, 0.012], [-0.12, 0.0]])
	b.extrude(pts, -0.05, 0.05, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(0, -0.075, 0)), Color.WHITE, 4.0)
	_mesh(an, b.commit(), leather)
	var sole := MB.new()
	sole.box(Vector3(0, -0.085, -0.04), Vector3(0.108, 0.026, 0.235))
	for i in 7:
		sole.box(Vector3(0, -0.103, -0.14 + 0.035 * i), Vector3(0.112, 0.012, 0.014))
	_mesh(an, sole.commit(), rubber)
	var lace := MB.new()
	for i in 5:
		lace.box(Vector3(0, 0.16 - i * 0.026, -0.05), Vector3(0.05, 0.006, 0.008))
	_mesh(an, lace.commit(), dark, Vector3(0, -0.02, 0.0))

# ------------------------------------------------------------------ АК-74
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

func _sling(chest: Node3D) -> void:
	var s := MB.new()
	# ремень: от крепления на газовом блоке через плечо к тыльной антабке приклада
	var front := Vector3(0.30 + 0.0, -0.12 + 0.43, 0.02)
	var back := Vector3(0.30, -0.12 - 0.26, 0.02)
	var pts := PackedVector3Array([front, Vector3(0.24, 0.30, -0.03), Vector3(0.19, 0.36, 0.0), Vector3(0.15, 0.32, 0.10), Vector3(0.20, 0.10, 0.12), back])
	s.tube(pts, PackedFloat32Array([0.006, 0.01, 0.012, 0.012, 0.01, 0.006]), 4, Color.WHITE, 1.0)
	_mesh(chest, s.commit(), web)

# ------------------------------------------------------------------ позы
func _rot(n: String, x: float, z := 0.0, y := 0.0) -> void:
	(j[n] as Node3D).rotation = Vector3(x, y, z)

func set_pose_stand(t: float) -> void:
	var br := sin(t * 1.6) * 0.012
	_rot("chest", br)
	_rot("head", -br * 0.5)
	for nm in ["L", "R"]:
		_rot("hip" + nm, 0.0)
		_rot("kn" + nm, 0.0)
		_rot("an" + nm, 0.0)
		_rot("sh" + nm, 0.0, (-0.06 if nm == "L" else 0.06))
		_rot("el" + nm, -0.12)
	# правая рука придерживает ремень
	_rot("shR", -0.15, 0.2)
	_rot("elR", -1.15)
	(j["pelvis"] as Node3D).position.y = 0.93

func set_pose_walk(phase: float, amp := 1.0) -> void:
	var a := sin(phase) * 0.62 * amp
	var b := -sin(phase) * 0.62 * amp
	_rot("hipL", a)
	_rot("hipR", b)
	_rot("knL", -maxf(0.0, -cos(phase)) * 0.9 * amp - 0.05)
	_rot("knR", -maxf(0.0, cos(phase)) * 0.9 * amp - 0.05)
	_rot("anL", 0.0)
	_rot("anR", 0.0)
	_rot("shL", -a * 0.7, -0.06)
	_rot("elL", -0.25 - maxf(0.0, a) * 0.25)
	_rot("shR", -0.15, 0.2)
	_rot("elR", -1.15)
	_rot("chest", 0.04, 0.0, sin(phase) * 0.05 * amp)
	_rot("head", 0.0)
	(j["pelvis"] as Node3D).position.y = 0.93 - absf(cos(phase)) * 0.025 * amp

## Посадка в кабину: бёдра вперёд, колени согнуты, руки на руль
func set_pose_sit() -> void:
	for nm in ["L", "R"]:
		_rot("hip" + nm, 1.5)
		_rot("kn" + nm, -1.5)
		_rot("an" + nm, 0.1)
		_rot("sh" + nm, 0.55, (-0.1 if nm == "L" else 0.1))
		_rot("el" + nm, -1.1)
	_rot("chest", -0.05)
	_rot("head", 0.0)

## Постановка ноги/посадка: плавный переход от ходьбы к сидению, k=0..1
func set_pose_enter(k: float) -> void:
	var s := smoothstep(0.0, 1.0, k)
	for nm in ["L", "R"]:
		(j["hip" + nm] as Node3D).rotation.x = lerpf(0.5 if nm == "R" else -0.1, 1.5, s)
		(j["kn" + nm] as Node3D).rotation.x = lerpf(-1.0 if nm == "R" else -0.1, -1.5, s)
		(j["sh" + nm] as Node3D).rotation.x = lerpf(-0.1, 0.55, s)
		(j["el" + nm] as Node3D).rotation.x = lerpf(-0.3, -1.1, s)
	_rot("chest", lerpf(0.15, -0.05, s))
	(j["pelvis"] as Node3D).position.y = lerpf(1.0, 0.55, s)
