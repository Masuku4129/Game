class_name Trees
extends RefCounted
## Детальные деревья и растительность лесополосы: ель (ствол с корой + мутовки лап), берёза (белая кора, кроны из листвы), куст, пучок травы.
## Две степени детализации для ели/берёзы (ближняя — как есть, дальняя — упрощённая). Всё — реальная геометрия + текстуры, без примитивов-«конусов».
const TEX := "res://assets/textures/"

static var _mats := {}

static func tex(n: String) -> Texture2D:
	return load(TEX + n) as Texture2D

static func mat_bark() -> StandardMaterial3D:
	if _mats.has("bark"):
		return _mats["bark"]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex("bark_a.png")
	m.normal_enabled = true
	m.normal_texture = tex("bark_n.png")
	m.normal_scale = 1.4
	m.roughness = 0.9
	m.vertex_color_use_as_albedo = true
	_mats["bark"] = m
	return m

static func mat_birch() -> StandardMaterial3D:
	if _mats.has("birch"):
		return _mats["birch"]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex("birch_a.png")
	m.roughness = 0.75
	m.vertex_color_use_as_albedo = true
	_mats["birch"] = m
	return m

static func _foliage(texname: String, scissor := 0.45) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex(texname)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = scissor
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.8
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func mat_spruce() -> StandardMaterial3D:
	if not _mats.has("spruce"):
		var m := _foliage("spruce_branch.png", 0.4)
		m.albedo_color = Color(0.50, 0.58, 0.50)
		_mats["spruce"] = m
	return _mats["spruce"]

static func mat_leaf() -> StandardMaterial3D:
	if not _mats.has("leaf"):
		var m := _foliage("leaf_cluster.png", 0.5)
		m.albedo_color = Color(0.56, 0.62, 0.50)
		_mats["leaf"] = m
	return _mats["leaf"]

static func mat_tuft() -> StandardMaterial3D:
	if not _mats.has("tuft"):
		var m := _foliage("grass_tuft.png", 0.5)
		m.albedo_color = Color(0.5, 0.56, 0.42)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats["tuft"] = m
	return _mats["tuft"]

static func _prof(pts: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for q in pts:
		p.append(Vector2(q[0], q[1]))
	return p

## Ель, ~11 м. near=true — до 270 треугольников; false — упрощённая
static func spruce(near: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 if near else 12
	var trunk := MB.new()
	var seg := 8 if near else 5
	trunk.lathe(_prof([[0.36, 0.0], [0.27, 0.3], [0.21, 0.9], [0.17, 2.0], [0.12, 4.5], [0.075, 8.0], [0.03, 11.0]]), seg, Transform3D.IDENTITY, 1.0, 1.0, Color.WHITE, 1.0, 0.28)
	var br := MB.new()
	var whorls := 15 if near else 6
	var ncards := 6 if near else 4
	var y0 := 1.9
	var y1 := 10.4
	for w in whorls:
		var t := float(w) / float(whorls - 1)
		var y := lerpf(y0, y1, t)
		var L := (3.0 * pow(1.0 - t, 0.85) + 0.55) * (1.0 if near else 1.12)
		var droop := lerpf(0.55, 0.15, t)
		var off := rng.randf() * TAU
		for k in ncards:
			var a := off + TAU * float(k) / float(ncards) + rng.randf_range(-0.2, 0.2)
			var dir := Vector3(cos(a), -droop + (0.1 if t > 0.75 else 0.0), sin(a)).normalized()
			var rt := dir.cross(Vector3.UP).normalized()
			var Lk := L * rng.randf_range(0.82, 1.1)
			var base := Vector3(0, y + rng.randf_range(-0.2, 0.2), 0) + dir * 0.1
			br.card(base + dir * Lk * 0.5, rt, dir, Lk * 0.95, Lk, (Vector3.UP * 0.75 + dir * 0.25).normalized(), Color.WHITE)
	# вершинка
	br.card(Vector3(0, 10.7, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), 0.9, 1.7, Vector3.UP)
	br.card(Vector3(0, 10.7, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), 0.9, 1.7, Vector3.UP)
	var m := ArrayMesh.new()
	trunk.commit(mat_bark(), m)
	br.commit(mat_spruce(), m)
	return m

## Берёза ~9 м
static func birch(near: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21 if near else 22
	var trunk := MB.new()
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var steps := 9 if near else 5
	for i in steps + 1:
		var t := float(i) / float(steps)
		pts.append(Vector3(0.28 * sin(t * 3.1) * t, t * 8.6, 0.18 * sin(t * 2.3 + 1.0) * t))
		rad.append(lerpf(0.17, 0.035, pow(t, 0.85)))
	trunk.tube(pts, rad, 7 if near else 5, Color.WHITE, 0.25)
	var leaves := MB.new()
	var nclu := 46 if near else 14
	for i in nclu:
		var t := rng.randf()
		var ang := rng.randf() * TAU
		var rr := sin(t * PI) * 2.3 * (0.35 + 0.65 * rng.randf()) + 0.2
		var c := Vector3(cos(ang) * rr, 4.2 + t * 5.0, sin(ang) * rr) + Vector3(pts[steps].x * 0.6, 0, pts[steps].z * 0.6)
		var sz := rng.randf_range(1.5, 2.2) * (1.0 if near else 1.55)
		var tilt := rng.randf() * TAU
		var rt := Vector3(cos(tilt), 0, sin(tilt))
		var up := Vector3(-sin(tilt) * 0.5, 0.85, cos(tilt) * 0.5).normalized()
		leaves.card(c, rt, up, sz, sz, (Vector3.UP * 0.7 + (c - Vector3(0, 6.5, 0)).normalized() * 0.3).normalized(), Color.WHITE)
		if near:
			var rt2 := Vector3(-sin(tilt), 0, cos(tilt))
			leaves.card(c, rt2, up, sz * 0.9, sz * 0.9, Vector3.UP, Color.WHITE)
	# нижние ветки (толстые), чтобы крона «держалась» на чём-то
	if near:
		for i in 4:
			var a := rng.randf() * TAU
			var bp := PackedVector3Array([Vector3(0.15, 3.6 + i * 0.7, 0.1), Vector3(cos(a) * 0.8, 4.4 + i * 0.7, sin(a) * 0.8), Vector3(cos(a) * 1.6, 5.4 + i * 0.7, sin(a) * 1.6)])
			trunk.tube(bp, PackedFloat32Array([0.05, 0.035, 0.015]), 4, Color.WHITE, 0.25)
	var m := ArrayMesh.new()
	trunk.commit(mat_birch(), m)
	leaves.commit(mat_leaf(), m)
	return m

## Куст ~1.4 м
static func bush() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var b := MB.new()
	for i in 16:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.1, 0.75)
		var c := Vector3(cos(a) * r, 0.35 + rng.randf() * 0.9, sin(a) * r)
		var sz := rng.randf_range(0.8, 1.3)
		var tilt := rng.randf() * TAU
		b.card(c, Vector3(cos(tilt), 0, sin(tilt)), Vector3(0, 1, 0).rotated(Vector3(cos(tilt), 0, sin(tilt)), rng.randf_range(-0.5, 0.5)), sz, sz, Vector3.UP)
	var st := MB.new()
	for i in 5:
		var a := rng.randf() * TAU
		st.tube(PackedVector3Array([Vector3.ZERO, Vector3(cos(a) * 0.25, 0.6, sin(a) * 0.25), Vector3(cos(a) * 0.5, 1.1, sin(a) * 0.5)]), PackedFloat32Array([0.025, 0.018, 0.008]), 4, Color(0.3, 0.2, 0.12), 1.0)
	var m := ArrayMesh.new()
	b.commit(mat_leaf(), m)
	st.commit(mat_bark(), m)
	return m

## Пучок травы: три скрещённых карточки
static func tuft() -> ArrayMesh:
	var b := MB.new()
	for k in 3:
		var a := PI * float(k) / 3.0
		b.card(Vector3(0, 0.3, 0), Vector3(cos(a), 0, sin(a)), Vector3.UP, 0.75, 0.62, Vector3.UP)
	return b.commit(mat_tuft())
