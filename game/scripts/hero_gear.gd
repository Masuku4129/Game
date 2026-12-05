extends RefCounted
## Видимая одежда и снаряжение героя на скелете модели (Superhero_Male_FullBody): шапки,
## куртки и парки, штаны, рукавицы, обувь, снегоступы и лыжи, рюкзаки. Детали строятся
## из примитивов в координатах скелета в позе покоя (Т-поза, рост ~1,7 м, лицо в +Z) и
## крепятся к костям через BoneAttachment3D, поэтому двигаются вместе с телом.
## apply(worn) пересобирает всё по main.worn (слоты head, body, legs, hands, feet, snow, back);
## tick(pack_stage) прячет штатный мешок за спиной, пока надет рюкзак.

const HS = preload("res://scripts/hero_skin.gd")

var hero: Node3D
var sk: Skeleton3D
var nodes: Array = []
var _mats := {}
var _back_worn := false

func setup(h: Node3D, s: Skeleton3D) -> void:
	hero = h
	sk = s

func _m(c: Color) -> ShaderMaterial:
	var key := c.to_html()
	if not _mats.has(key):
		_mats[key] = HS.mat(c)
	return _mats[key]

func _clear() -> void:
	_ski_nodes.clear()
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	nodes.clear()

## Лыжи на ногах держатся плоско (кость стопы качается в шаге — нос лыжи не должен зарываться):
## каждый кадр кладём их в позу «пол», сохраняя только положение стопы. {mi, att, off, bas}.
var _ski_nodes: Array = []
var _ski_back_shown := false

## Узел-крепление к кости (создаётся и запоминается).
func _bone(name: String) -> Dictionary:
	var bi := sk.find_bone(name)
	var ba := BoneAttachment3D.new()
	ba.bone_name = name
	sk.add_child(ba)
	nodes.append(ba)
	return {"att": ba, "inv": sk.get_bone_global_rest(bi).affine_inverse()}

func _put(b: Dictionary, mesh: Mesh, mat: Material, xf: Transform3D = Transform3D()) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = (b["inv"] as Transform3D) * xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(b["att"] as BoneAttachment3D).add_child(mi)
	return mi

## Эллипсоид с центром c и полуосями r.
func _blob(b: Dictionary, c: Vector3, r: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 14
	sph.rings = 8
	_put(b, sph, mat, Transform3D(Basis.from_euler(rot).scaled(r), c))

## Кольцо (воротник, оторочка, обвязка).
func _ring(b: Dictionary, c: Vector3, outer: float, thick: float, mat: Material, squash := Vector2(1, 1), tilt := Vector3.ZERO) -> void:
	var t := TorusMesh.new()
	t.outer_radius = outer
	t.inner_radius = maxf(outer - thick, 0.001)
	t.rings = 18
	t.ring_segments = 8
	_put(b, t, mat, Transform3D(Basis.from_euler(tilt).scaled(Vector3(squash.x, 1.0, squash.y)), c))

## Усечённый конус между точками p0 и p1 (рукав, штанина, голенище).
func _limb(b: Dictionary, p0: Vector3, p1: Vector3, r0: float, r1: float, mat: Material, sides: int = 14, sq := Vector2(1, 1)) -> void:
	var ax := p1 - p0
	var L := ax.length()
	if L < 0.001:
		return
	var tg := ax / L
	var ref := Vector3.UP if absf(tg.y) < 0.9 else Vector3.RIGHT
	var u := tg.cross(ref).normalized()
	var v := tg.cross(u).normalized()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in sides:
		var a0 := TAU * j / sides
		var a1 := TAU * (j + 1) / sides
		var d0 := (u * cos(a0) + v * sin(a0))
		var d1 := (u * cos(a1) + v * sin(a1))
		if absf(tg.y) > 0.9:
			d0 = Vector3(d0.x * sq.x, d0.y, d0.z * sq.y)
			d1 = Vector3(d1.x * sq.x, d1.y, d1.z * sq.y)
		var q00 := p0 + d0 * r0
		var q01 := p0 + d1 * r0
		var q10 := p1 + d0 * r1
		var q11 := p1 + d1 * r1
		for tri: Array in [[q00, d0, q10, d0, q11, d1], [q00, d0, q11, d1, q01, d1]]:
			for k in 3:
				st.set_normal(tri[k * 2 + 1])
				st.add_vertex(tri[k * 2])
	_put(b, st.commit(), mat)

## Тело вращения вокруг вертикали: кольца [y, rx, rz, смещение по z], снизу вверх.
func _loft(b: Dictionary, rings: Array, mat: Material, seg: int = 20, cap_top := false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var c: Array = rings[i + 1]
		for j in seg:
			var t0 := TAU * j / seg
			var t1 := TAU * (j + 1) / seg
			var p00 := Vector3(sin(t0) * float(a[1]), float(a[0]), cos(t0) * float(a[2]) + float(a[3]))
			var p01 := Vector3(sin(t1) * float(a[1]), float(a[0]), cos(t1) * float(a[2]) + float(a[3]))
			var p10 := Vector3(sin(t0) * float(c[1]), float(c[0]), cos(t0) * float(c[2]) + float(c[3]))
			var p11 := Vector3(sin(t1) * float(c[1]), float(c[0]), cos(t1) * float(c[2]) + float(c[3]))
			var n0 := Vector3(sin(t0), 0.15, cos(t0)).normalized()
			var n1 := Vector3(sin(t1), 0.15, cos(t1)).normalized()
			for tri: Array in [[p00, n0, p10, n0, p11, n1], [p00, n0, p11, n1, p01, n1]]:
				for k in 3:
					st.set_normal(tri[k * 2 + 1])
					st.add_vertex(tri[k * 2])
	if cap_top:
		var top: Array = rings[rings.size() - 1]
		for j in seg:
			var t0 := TAU * j / seg
			var t1 := TAU * (j + 1) / seg
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(0, float(top[0]), float(top[3])))
			st.add_vertex(Vector3(sin(t1) * float(top[1]), float(top[0]), cos(t1) * float(top[2]) + float(top[3])))
			st.add_vertex(Vector3(sin(t0) * float(top[1]), float(top[0]), cos(t0) * float(top[2]) + float(top[3])))
	_put(b, st.commit(), mat)

func _box(b: Dictionary, c: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	_put(b, bm, mat, Transform3D(Basis.from_euler(rot).scaled(size), c))

# ---------- сборка по слотам ----------

func apply(worn: Dictionary) -> void:
	if sk == null:
		return
	_clear()
	_head(String(worn.get("head", "")))
	_body(String(worn.get("body", "")))
	_legs(String(worn.get("legs", "")))
	_hands(String(worn.get("hands", "")))
	_feet(String(worn.get("feet", "")), String(worn.get("snow", "")))
	_ski_back(bool(worn.get("ski_back", false)), String(worn.get("back", "")))
	_back(String(worn.get("back", "")))
	_back_worn = String(worn.get("back", "")) != ""

func _head(id: String) -> void:
	if id == "":
		return
	var h := _bone("Head")
	var fur := _m(Color(0.72, 0.66, 0.53))
	var fur_l := _m(Color(0.9, 0.84, 0.7))
	var hide := _m(Color(0.42, 0.29, 0.19))
	match id:
		"fur_hat":
			_blob(h, Vector3(0, 1.725, -0.012), Vector3(0.138, 0.1, 0.145), fur)
			_ring(h, Vector3(0, 1.675, -0.012), 0.142, 0.05, fur_l, Vector2(1.0, 1.05))
			for sx: float in [-1.0, 1.0]:
				_blob(h, Vector3(sx * 0.125, 1.615, -0.01), Vector3(0.03, 0.06, 0.045), fur)
		"hide_cap":
			_blob(h, Vector3(0, 1.715, -0.012), Vector3(0.122, 0.085, 0.13), hide)
			_ring(h, Vector3(0, 1.672, -0.012), 0.125, 0.025, _m(Color(0.3, 0.2, 0.13)))
			_blob(h, Vector3(0, 1.675, 0.1), Vector3(0.09, 0.012, 0.06), hide)

func _body(id: String) -> void:
	if id == "":
		return
	var t := _bone("spine_02")
	var fur := _m(Color(0.72, 0.66, 0.53))
	var fur_l := _m(Color(0.9, 0.84, 0.7))
	var seam := _m(Color(0.24, 0.16, 0.1))
	var rings: Array = []
	var cloth: Material
	var sleeve_len := 2   # 0 нет, 1 до локтя, 2 до запястья
	var fur_trim := false
	match id:
		"fur_coat":
			cloth = fur
			fur_trim = true
			rings = [[0.78, 0.27, 0.2, -0.03], [0.93, 0.25, 0.19, -0.03], [1.08, 0.215, 0.165, -0.02], [1.3, 0.24, 0.17, 0.0], [1.46, 0.215, 0.15, 0.0], [1.53, 0.12, 0.1, 0.0]]
		"hide_jacket":
			cloth = _m(Color(0.5, 0.34, 0.2))
			rings = [[0.88, 0.235, 0.18, -0.02], [1.0, 0.215, 0.165, -0.02], [1.1, 0.2, 0.155, -0.01], [1.3, 0.228, 0.165, 0.0], [1.46, 0.208, 0.148, 0.0], [1.52, 0.115, 0.1, 0.0]]
		"bast_shirt":
			cloth = _m(Color(0.72, 0.62, 0.4))
			sleeve_len = 1
			rings = [[0.92, 0.22, 0.17, -0.02], [1.08, 0.202, 0.155, -0.01], [1.3, 0.225, 0.16, 0.0], [1.46, 0.205, 0.145, 0.0], [1.52, 0.115, 0.1, 0.0]]
		_:
			return
	_loft(t, rings, cloth, 22)
	_box(t, Vector3(0, 1.18, 0.168), Vector3(0.03, 0.62, 0.012), seam if id != "bast_shirt" else _m(Color(0.84, 0.74, 0.5)))
	if fur_trim:
		_ring(t, Vector3(0, 0.79, -0.03), 0.265, 0.06, fur_l, Vector2(1.0, 0.8))
		_ring(t, Vector3(0, 1.52, 0.0), 0.12, 0.05, fur_l, Vector2(1.05, 0.95))
	elif id == "hide_jacket":
		_ring(t, Vector3(0, 0.88, -0.02), 0.235, 0.02, _m(Color(0.3, 0.2, 0.12)), Vector2(1.0, 0.77))
	for sx: float in [-1.0, 1.0]:
		var sl := "l" if sx > 0.0 else "r"
		var ua := _bone("upperarm_" + sl)
		var s0 := Vector3(sx * 0.195, 1.4555, -0.0654)
		var s1 := Vector3(sx * 0.463, 1.4555, -0.073)
		_limb(ua, s0, s1, 0.082, 0.07, cloth)
		if sleeve_len >= 2:
			var la := _bone("lowerarm_" + sl)
			_limb(la, s1, Vector3(sx * 0.665, 1.4555, -0.0654), 0.07, 0.058, cloth)
			if fur_trim:
				_ring(la, Vector3(sx * 0.665, 1.4555, -0.0654), 0.062, 0.03, fur_l, Vector2(1, 1), Vector3(0, 0, PI * 0.5))

func _legs(id: String) -> void:
	if id == "":
		return
	var cloth := _m(Color(0.48, 0.33, 0.2)) if id == "hide_pants" else _m(Color(0.72, 0.64, 0.5))
	for sx: float in [-1.0, 1.0]:
		var sl := "l" if sx > 0.0 else "r"
		var x := sx * 0.114
		var th := _bone("thigh_" + sl)
		_limb(th, Vector3(x, 0.99, -0.036), Vector3(x, 0.55, -0.036), 0.108, 0.082, cloth)
		var ca := _bone("calf_" + sl)
		_limb(ca, Vector3(x, 0.55, -0.036), Vector3(x, 0.16, -0.075), 0.082, 0.062, cloth)
	var pb := _bone("pelvis")
	_ring(pb, Vector3(0, 0.99, -0.03), 0.19, 0.04, _m(Color(0.25, 0.17, 0.11)), Vector2(1.0, 0.8))

func _hands(id: String) -> void:
	if id == "":
		return
	var fur := id == "fur_mittens"
	var cloth := _m(Color(0.62, 0.55, 0.42)) if fur else _m(Color(0.46, 0.31, 0.19))
	var trim := _m(Color(0.9, 0.84, 0.7)) if fur else _m(Color(0.3, 0.2, 0.12))
	for sx: float in [-1.0, 1.0]:
		var sl := "l" if sx > 0.0 else "r"
		var hb := _bone("hand_" + sl)
		var c := Vector3(sx * 0.775, 1.452, -0.05)
		_blob(hb, c, Vector3(0.095, 0.05, 0.045) * (1.18 if fur else 1.0), cloth)
		_limb(hb, Vector3(sx * 0.67, 1.4555, -0.0654), Vector3(sx * 0.71, 1.4555, -0.0654), 0.062, 0.066, trim)

func _feet(id: String, snow: String) -> void:
	for sx: float in [-1.0, 1.0]:
		var sl := "l" if sx > 0.0 else "r"
		var x := sx * 0.114
		if id != "":
			var ca := _bone("calf_" + sl)
			var fb := _bone("foot_" + sl)
			var col := _m(Color(0.42, 0.28, 0.17))
			var top := _m(Color(0.62, 0.5, 0.34))
			match id:
				"fur_boots":
					col = _m(Color(0.66, 0.58, 0.44))
					top = _m(Color(0.9, 0.84, 0.7))
					_limb(ca, Vector3(x, 0.42, -0.04), Vector3(x, 0.14, -0.07), 0.09, 0.075, col)
					_ring(ca, Vector3(x, 0.42, -0.04), 0.094, 0.04, top)
					_blob(fb, Vector3(x, 0.055, 0.02), Vector3(0.062, 0.05, 0.13), col)
				"hide_boots":
					_limb(ca, Vector3(x, 0.38, -0.04), Vector3(x, 0.14, -0.07), 0.08, 0.07, col)
					_ring(ca, Vector3(x, 0.38, -0.04), 0.084, 0.02, top)
					_blob(fb, Vector3(x, 0.05, 0.02), Vector3(0.056, 0.045, 0.125), col)
				"bast_shoes":
					col = _m(Color(0.72, 0.6, 0.36))
					_blob(fb, Vector3(x, 0.04, 0.025), Vector3(0.056, 0.036, 0.12), col)
					_ring(ca, Vector3(x, 0.13, -0.07), 0.066, 0.012, _m(Color(0.5, 0.4, 0.24)))
		if snow == "snowshoes":
			var fb2 := _bone("foot_" + sl)
			var frame := _m(Color(0.4, 0.28, 0.17))
			_blob(fb2, Vector3(x, 0.01, 0.07), Vector3(0.1, 0.012, 0.3), frame)
			_blob(fb2, Vector3(x, 0.018, 0.07), Vector3(0.082, 0.012, 0.27), _m(Color(0.72, 0.62, 0.42)))
		elif snow == "skis":
			var fb3 := _bone("foot_" + sl)
			var wood := _m(Color(0.7, 0.58, 0.4))
			_ski_box(fb3, Vector3(x, 0.015, 0.22), Vector3(0.085, 0.02, 1.5), wood)
			_ski_box(fb3, Vector3(x, 0.05, 0.99), Vector3(0.085, 0.02, 0.16), wood, Vector3(-0.5, 0, 0))
			_ski_box(fb3, Vector3(x, 0.035, 0.02), Vector3(0.07, 0.02, 0.3), _m(Color(0.34, 0.22, 0.14)))

## Деталь лыжи на ноге: как _box, но запоминается для плоской постановки (tick).
func _ski_box(b: Dictionary, c: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	var bas := Basis.from_euler(rot).scaled(size)
	var mi := _put(b, bm, mat, Transform3D(bas, c))
	var r0: Vector3 = (b["inv"] as Transform3D).affine_inverse().origin
	_ski_nodes.append({"mi": mi, "att": b["att"], "off": c - r0, "bas": bas})

## Лыжи за спиной, пока не надеты: две доски стоймя, над пестерем.
func _ski_back(on: bool, back_id: String) -> void:
	if not on:
		return
	var b := _bone("spine_03")
	(b["att"] as BoneAttachment3D).set_meta("ski_back", true)
	var zb := -0.2 if back_id == "" else -0.62
	var wood := _m(Color(0.7, 0.58, 0.4))
	for sx: float in [-1.0, 1.0]:
		_box(b, Vector3(sx * 0.07, 1.18, zb), Vector3(0.08, 1.3, 0.024), wood, Vector3(0, 0, -sx * 0.1))
		_box(b, Vector3(sx * 0.1, 1.86, zb + 0.025), Vector3(0.08, 0.14, 0.022), wood, Vector3(0.45, 0, 0))
	# палки торчат из-за плеча рядом с лыжами: тонкие шесты с кольцами
	var cane := _m(Color(0.74, 0.6, 0.36))
	for sx: float in [-1.0, 1.0]:
		_limb(b, Vector3(sx * 0.2, 0.9, zb + 0.03), Vector3(sx * 0.17, 1.75, zb + 0.03), 0.011, 0.011, cane, 6)

func _back(id: String) -> void:
	if id == "":
		return
	var b := _bone("spine_03")
	var cloth: Material
	match id:
		"pack_bark":
			cloth = _m(Color(0.9, 0.86, 0.76))
			_loft(b, [[0.98, 0.09, 0.07, -0.27], [1.05, 0.15, 0.1, -0.27], [1.2, 0.16, 0.11, -0.27], [1.36, 0.14, 0.1, -0.27], [1.42, 0.11, 0.085, -0.27]], cloth, 18, true)
			_ring(b, Vector3(0, 1.42, -0.27), 0.115, 0.02, _m(Color(0.24, 0.18, 0.12)))
			_ring(b, Vector3(0, 1.12, -0.27), 0.165, 0.014, _m(Color(0.24, 0.18, 0.12)), Vector2(1.0, 0.7))
		"pack_hide":
			cloth = _m(Color(0.52, 0.36, 0.22))
			_loft(b, [[0.94, 0.12, 0.08, -0.28], [1.04, 0.19, 0.12, -0.28], [1.24, 0.21, 0.135, -0.28], [1.44, 0.18, 0.12, -0.28], [1.52, 0.12, 0.09, -0.28]], cloth, 20, true)
			_blob(b, Vector3(0, 1.5, -0.28), Vector3(0.16, 0.06, 0.1), _m(Color(0.4, 0.27, 0.16)))
			_box(b, Vector3(0, 1.2, -0.145), Vector3(0.1, 0.34, 0.012), _m(Color(0.28, 0.18, 0.11)))
		"pack_frame":
			var wood := _m(Color(0.5, 0.38, 0.24))
			cloth = _m(Color(0.5, 0.34, 0.2))
			for sx: float in [-1.0, 1.0]:
				_limb(b, Vector3(sx * 0.14, 0.88, -0.24), Vector3(sx * 0.14, 1.62, -0.24), 0.022, 0.02, wood, 8)
			for y: float in [0.92, 1.2, 1.58]:
				_limb(b, Vector3(-0.15, y, -0.24), Vector3(0.15, y, -0.24), 0.02, 0.02, wood, 8)
			_loft(b, [[0.98, 0.14, 0.1, -0.34], [1.1, 0.2, 0.14, -0.34], [1.34, 0.21, 0.15, -0.34], [1.52, 0.17, 0.12, -0.34], [1.6, 0.1, 0.08, -0.34]], cloth, 20, true)
			_blob(b, Vector3(0, 1.66, -0.34), Vector3(0.2, 0.05, 0.09), _m(Color(0.42, 0.18, 0.13)), Vector3(0, 0, PI * 0.5))
		_:
			return
	# лямки на плечах
	for sx: float in [-1.0, 1.0]:
		_limb(b, Vector3(sx * 0.12, 1.5, -0.15), Vector3(sx * 0.14, 1.28, 0.1), 0.02, 0.02, _m(Color(0.25, 0.17, 0.11)), 6)

## Штатный мешок за спиной прячем, пока надет рюкзак (кроме анимации открытия короба).
func tick(pack_stage: String) -> void:
	if hero == null or hero.get("pack") == null:
		return
	var sack: Node3D = hero.pack
	if sack == null or not is_instance_valid(sack):
		return
	var show_gear := _back_worn and pack_stage == ""
	sack.visible = not show_gear
	for n in nodes:
		if is_instance_valid(n) and n is BoneAttachment3D:
			var is_back: bool = (n as BoneAttachment3D).bone_name == "spine_03"
			if is_back:
				(n as BoneAttachment3D).visible = pack_stage == "" if (n as BoneAttachment3D).has_meta("ski_back") else show_gear
	if not _ski_nodes.is_empty():
		var ska: Basis = sk.global_transform.basis
		var fx = hero.get("ski_fx")
		for e: Dictionary in _ski_nodes:
			var mi: MeshInstance3D = e["mi"]
			if is_instance_valid(mi):
				var att := e["att"] as BoneAttachment3D
				var ao: Vector3 = att.global_transform.origin
				# «ёлочка» и «плуг»: доска поворачивается вместе со стопой (hero_ski.gd), остаётся плоской
				var yb := Basis(Vector3.UP, float(fx.foot_yaw(att.bone_name)) if fx != null else 0.0)
				mi.global_transform = Transform3D(ska * yb * (e["bas"] as Basis), ao + ska * (yb * (e["off"] as Vector3)))
