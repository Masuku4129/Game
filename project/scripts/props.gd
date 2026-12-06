class_name Props
extends Node3D
## Предметы окружения: отбойник и сигнальные столбики вдоль шоссе, ЛЭП, указатели, камни/брёвна/пни у грунтовки,
## контрольная точка (будка, шлагбаум, мешки с песком, бетонные блоки, флаг, прожектор, часовой).
var boom: Node3D                 # стрела шлагбаума (поднимается, когда машина рядом/финиш)
var boom_open := 0.0
var sentry: Soldier
var body: StaticBody3D
var cp_pos := Vector3.ZERO

static var _tex := {}

static func tex(n: String) -> Texture2D:
	if not _tex.has(n):
		_tex[n] = load("res://assets/textures/" + n)
	return _tex[n]

func _mat(c: Color, rough := 0.8, metal := 0.0, t := "", uv := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if t != "":
		m.albedo_texture = tex(t)
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(uv, uv, uv)
	return m

func _add(parent: Node, mesh: Mesh, mat: Material, xf := Transform3D.IDENTITY, shadow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _box_col(pos: Vector3, size: Vector3, yaw := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	body.add_child(cs)

func _mm(mesh: Mesh, trs: Array, mat: Material, vend := 260.0) -> void:
	if trs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = trs.size()
	for i in trs.size():
		mm.set_instance_transform(i, trs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = vend
	add_child(mi)

func build() -> void:
	body = StaticBody3D.new()
	body.name = "PropColliders"
	add_child(body)
	_highway()
	_junction()
	_roadside()
	_checkpoint()

# ------------------------------------------------------------------ шоссе
func _highway() -> void:
	# профиль W-образного отбойника, вытянутый по Z на 4 м
	var rail_m := MB.new()
	# профиль в плоскости (Z вдоль, X поперёк): экструзия по оси Z нашего построителя идёт вдоль Z контура → строим вручную через extrude вдоль локальной Z
	var prof := PackedVector2Array([Vector2(0, 0.42), Vector2(0.02, 0.50), Vector2(0.05, 0.55), Vector2(0.065, 0.62), Vector2(0.085, 0.70), Vector2(0.05, 0.74), Vector2(0.01, 0.76), Vector2(-0.01, 0.66), Vector2(-0.005, 0.55), Vector2(-0.015, 0.47)])
	rail_m.extrude(prof, -1.99, 1.99, Transform3D.IDENTITY, Color.WHITE, 3.0)
	var post := MB.new()
	post.box(Vector3(-0.07, 0.42, 0.0), Vector3(0.11, 0.84, 0.07))
	post.box(Vector3(-0.02, 0.62, 0.0), Vector3(0.04, 0.1, 0.12))
	var galv := _mat(Color(0.62, 0.64, 0.64), 0.45, 0.7)
	var rails: Array = []
	var posts: Array = []
	var z := Terrain.Z_MIN + 12.0
	while z < Terrain.Z_MAX - 12.0:
		for side in [-1.0, 1.0]:
			if side > 0.0 and z > -36.0 and z < 36.0:
				continue                              # у стоянки отбойника нет
			if absf(z - Terrain.JZ) < 36.0 and side > 0.0:
				continue
			var x: float = 9.9 * side
			var xf := Transform3D(Basis(Vector3.UP, 0.0 if side < 0.0 else PI), Vector3(x, 0.0, z))
			rails.append(xf)
			posts.append(xf)
		z += 4.0
	_mm(rail_m.commit(), rails, galv)
	_mm(post.commit(), posts, _mat(Color(0.5, 0.5, 0.5), 0.5, 0.6))
	# сигнальные столбики
	var dm := MB.new()
	dm.box(Vector3(0, 0.5, 0), Vector3(0.1, 1.0, 0.08))
	dm.box(Vector3(0, 0.78, 0.0), Vector3(0.102, 0.09, 0.082), Transform3D.IDENTITY, Color(0.05, 0.05, 0.05))
	dm.box(Vector3(0, 0.62, 0.042), Vector3(0.04, 0.05, 0.004), Transform3D.IDENTITY, Color(1.0, 0.25, 0.1))
	var dmat := _mat(Color(0.88, 0.9, 0.9), 0.6)
	dmat.vertex_color_use_as_albedo = true
	var dl: Array = []
	z = Terrain.Z_MIN + 30.0
	while z < Terrain.Z_MAX - 30.0:
		for side in [-1.0, 1.0]:
			dl.append(Transform3D(Basis(Vector3.UP, 0.0), Vector3(10.7 * side, Terrain.H(10.7 * side, z) + 0.0, z)))
		z += 50.0
	_mm(dm.commit(), dl, dmat)
	# ЛЭП вдоль восточной стороны
	var poles := MB.new()
	var wires := MB.new()
	var px := 27.0
	var pz := Terrain.Z_MIN + 20.0
	var prev: Array = []
	while pz < Terrain.Z_MAX - 15.0:
		var gy := Terrain.H(px, pz)
		poles.lathe(PackedVector2Array([Vector2(0.17, gy), Vector2(0.15, gy + 3.0), Vector2(0.125, gy + 7.0), Vector2(0.105, gy + 9.4)]), 8, Transform3D.IDENTITY, 1.0, 1.0, Color(0.22, 0.17, 0.12), 1.0, 0.2, true)
		poles.box(Vector3(px, gy + 8.7, pz), Vector3(0.12, 0.12, 2.4))
		poles.box(Vector3(px, gy + 8.1, pz), Vector3(0.1, 0.1, 1.6))
		var tops: Array = []
		for dz in [-1.1, 0.0, 1.1]:
			poles.lathe(PackedVector2Array([Vector2(0.02, 0.0), Vector2(0.035, 0.05), Vector2(0.05, 0.12), Vector2(0.03, 0.2)]), 8, Transform3D(Basis.IDENTITY, Vector3(px, gy + 8.78, pz + dz)), 1.0, 1.0, Color(0.55, 0.62, 0.58), 1.0, 1.0, true)
			tops.append(Vector3(px, gy + 8.98, pz + dz))
		if prev.size() == 3:
			for k in 3:
				var a: Vector3 = prev[k]
				var b: Vector3 = tops[k]
				var pts := PackedVector3Array()
				var rr := PackedFloat32Array()
				for s in 9:
					var t := float(s) / 8.0
					var p := a.lerp(b, t)
					p.y -= 1.3 * 4.0 * t * (1.0 - t)
					pts.append(p)
					rr.append(0.012)
				wires.tube(pts, rr, 4, Color(0.05, 0.05, 0.05))
		prev = tops
		pz += 48.0
	_add(self, poles.commit(), _mat(Color.WHITE, 0.9), Transform3D.IDENTITY).material_override.vertex_color_use_as_albedo = true
	_add(self, wires.commit(), _mat(Color(0.04, 0.04, 0.04), 0.6))

func _sign(pos: Vector3, yaw: float, text: String, w: float, h: float, col: Color) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), pos)
	var b := MB.new()
	b.lathe(PackedVector2Array([Vector2(0.045, 0.0), Vector2(0.045, 2.3 + h * 0.5)]), 6, Transform3D(Basis.IDENTITY, Vector3(-w * 0.35, 0, 0)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)
	b.lathe(PackedVector2Array([Vector2(0.045, 0.0), Vector2(0.045, 2.3 + h * 0.5)]), 6, Transform3D(Basis.IDENTITY, Vector3(w * 0.35, 0, 0)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)
	_add(self, b.commit(), _mat(Color(0.5, 0.52, 0.52), 0.5, 0.6), xf)
	var pm := MB.new()
	pm.box(Vector3(0, 2.3 + h * 0.5, -0.03), Vector3(w, h, 0.04))
	_add(self, pm.commit(), _mat(col, 0.55), xf, true)
	var bm := MB.new()
	bm.box(Vector3(0, 2.3 + h * 0.5, -0.02), Vector3(w + 0.06, h + 0.06, 0.03))
	_add(self, bm.commit(), _mat(Color(0.85, 0.85, 0.85), 0.6), xf)
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = 72
	lb.pixel_size = 0.0036
	lb.modulate = Color(1, 1, 1)
	lb.outline_size = 0
	lb.transform = xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 2.3 + h * 0.5, 0.0))
	lb.double_sided = false
	lb.no_depth_test = false
	add_child(lb)

func _junction() -> void:
	_sign(Vector3(11.4, Terrain.H(11.4, -470.0), -470.0), PI, "Контрольная точка\n1 км →", 2.6, 1.4, Color(0.05, 0.28, 0.55))
	_sign(Vector3(-11.4, Terrain.H(-11.4, 40.0), 40.0), PI, "М-9", 1.0, 0.6, Color(0.05, 0.28, 0.55))

# ------------------------------------------------------------------ камни, брёвна, пни
func _rock_mesh(seed_v: int, r: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var b := MB.new()
	var prof := PackedVector2Array()
	for i in 9:
		var a := PI * float(i) / 8.0
		prof.append(Vector2(sin(a) * r * 0.999 + 0.001, -cos(a) * r))
	b.lathe(prof, 12, Transform3D.IDENTITY, 1.0, 1.0, Color.WHITE, 2.0, 2.0)
	var ph := rng.randf() * 10.0
	for i in b.v.size():
		var p := b.v[i]
		var d := p.normalized()
		var k := 0.78 + 0.32 * (sin(d.x * 3.1 + ph) * sin(d.y * 2.7 + ph * 0.7) * 0.5 + 0.5) + rng.randf() * 0.06
		b.v[i] = Vector3(p.x * k * 1.15, p.y * k * 0.7, p.z * k)
	var m := ArrayMesh.new()
	b.commit(null, m)
	return m

func _roadside() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var rm := _mat(Color(0.72, 0.72, 0.7), 0.85, 0.0, "rock_a.png", 0.7)
	var rocks: Array = [[], [], []]
	var logs: Array = []
	var stumps: Array = []
	var x := 30.0
	while x < Terrain.TX1 - 10.0:
		x += rng.randf_range(4.0, 14.0)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var d := side * rng.randf_range(3.6, 9.0)
		var sl := Terrain.zc_slope(x)
		var z := Terrain.zc(x) + d * sqrt(1.0 + sl * sl)
		var y := Terrain.H(x, z)
		var k := rng.randf()
		var s := rng.randf_range(0.7, 1.7)
		if k < 0.5:
			var v := rng.randi() % 3
			rocks[v].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, y - 0.05 * s, z)))
			if absf(d) < 5.5:
				var cs := CollisionShape3D.new()
				var sp := SphereShape3D.new()
				sp.radius = 0.38 * s
				cs.shape = sp
				cs.position = Vector3(x, y + 0.2 * s, z)
				body.add_child(cs)
		elif k < 0.75:
			var ang := rng.randf() * TAU
			logs.append(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3.BACK, PI / 2.0 + rng.randf_range(-0.04, 0.04)), Vector3(x, y + 0.15, z)))
		else:
			stumps.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.3)), Vector3(x, y, z)))
	for v in 3:
		_mm(_rock_mesh(40 + v, 0.55 + 0.2 * v), rocks[v], rm, 200.0)
	var bark := Trees.mat_bark()
	var lm := MB.new()
	lm.lathe(PackedVector2Array([Vector2(0.16, -1.8), Vector2(0.17, -1.2), Vector2(0.16, 0.0), Vector2(0.15, 1.2), Vector2(0.14, 1.8)]), 9, Transform3D.IDENTITY, 1.0, 1.0, Color.WHITE, 1.0, 0.3, true)
	_mm(lm.commit(), logs, bark, 160.0)
	var sm := MB.new()
	sm.lathe(PackedVector2Array([Vector2(0.34, 0.0), Vector2(0.27, 0.12), Vector2(0.21, 0.4), Vector2(0.2, 0.55)]), 9, Transform3D.IDENTITY, 1.0, 1.0, Color.WHITE, 1.0, 0.3, true)
	_mm(sm.commit(), stumps, bark, 160.0)

# ------------------------------------------------------------------ контрольная точка
func _checkpoint() -> void:
	var cx := Terrain.TX1
	var cz := Terrain.zc(cx)
	var yaw := atan2(-Terrain.zc_slope(cx), 1.0)          # вдоль оси дороги
	cp_pos = Vector3(cx, Terrain.H(cx, cz), cz)
	var root := Node3D.new()
	root.name = "Checkpoint"
	root.position = Vector3(cx, 0.0, cz)
	root.rotation.y = yaw
	add_child(root)
	# локальные оси: X — вдоль дороги, Z — поперёк (юг +)
	var gy := func(lx: float, lz: float) -> float:
		var p := root.transform * Vector3(lx, 0, lz)
		return Terrain.H(p.x, p.z)
	var wood := _mat(Color(0.52, 0.50, 0.42), 0.85, 0.0, "wood_a.png", 0.7)
	var metal := _mat(Color(0.8, 0.82, 0.7), 0.6, 0.35, "metal_a.png", 0.6)
	var concrete := _mat(Color(0.74, 0.74, 0.72), 0.9, 0.0, "rock_a.png", 0.5)
	# --- будка (слева от дороги, юг): стены, окно, дверь, двускатная крыша, труба, фонарь
	var bx := 3.5
	var bz := 6.6
	var by: float = gy.call(bx, bz)
	var b := MB.new()
	b.box(Vector3(bx, by + 0.35, bz), Vector3(3.2, 0.7, 2.6))                      # цоколь
	var wall := MB.new()
	wall.box(Vector3(bx, by + 1.45, bz), Vector3(3.0, 1.5, 2.4))
	_add(root, wall.commit(), wood, Transform3D.IDENTITY, true)
	_add(root, b.commit(), concrete)
	var roof := MB.new()
	roof.extrude(PackedVector2Array([Vector2(-1.75, 0.0), Vector2(1.75, 0.0), Vector2(0.0, 0.7)]), -1.5, 1.5, Transform3D(Basis(Vector3.UP, PI / 2.0) , Vector3(bx, by + 2.18, bz)), Color.WHITE, 2.0)
	_add(root, roof.commit(), metal, Transform3D.IDENTITY, true)
	var glass := MB.new()
	glass.box(Vector3(bx - 1.51, by + 1.55, bz), Vector3(0.03, 0.62, 1.0))
	_add(root, glass.commit(), _mat(Color(0.08, 0.1, 0.12), 0.1, 0.5))
	var frame := MB.new()
	frame.box(Vector3(bx - 1.52, by + 1.55, bz - 0.53), Vector3(0.05, 0.7, 0.05))
	frame.box(Vector3(bx - 1.52, by + 1.55, bz + 0.53), Vector3(0.05, 0.7, 0.05))
	frame.box(Vector3(bx - 1.52, by + 1.9, bz), Vector3(0.05, 0.05, 1.1))
	frame.box(Vector3(bx - 1.52, by + 1.2, bz), Vector3(0.05, 0.05, 1.1))
	frame.box(Vector3(bx - 1.52, by + 1.55, bz), Vector3(0.05, 0.04, 1.1))
	frame.box(Vector3(bx - 1.52, by + 1.55, bz), Vector3(0.05, 0.7, 0.04))
	frame.box(Vector3(bx, by + 1.2, bz + 1.22), Vector3(0.9, 1.9, 0.05))
	frame.box(Vector3(bx + 0.3, by + 1.2, bz + 1.25), Vector3(0.04, 0.12, 0.04))
	_add(root, frame.commit(), _mat(Color(0.26, 0.3, 0.2), 0.6))
	var chim := MB.new()
	chim.lathe(PackedVector2Array([Vector2(0.08, 0.0), Vector2(0.08, 0.9), Vector2(0.11, 0.92), Vector2(0.11, 0.98)]), 8, Transform3D(Basis.IDENTITY, Vector3(bx + 0.8, by + 2.3, bz - 0.4)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)
	_add(root, chim.commit(), _mat(Color(0.12, 0.1, 0.09), 0.5, 0.6))
	_box_col(root.transform * Vector3(bx, by + 1.2, bz), Vector3(3.2, 2.6, 2.6), yaw)
	# --- шлагбаум: стойка-основание с севера, стрела поперёк дороги на высоте 1.05, противовес
	var ux := 0.0
	var uz := -4.6
	var base := MB.new()
	base.box(Vector3(ux, gy.call(ux, uz) + 0.6, uz), Vector3(0.7, 1.2, 0.7))
	_add(root, base.commit(), _mat(Color(0.75, 0.15, 0.1), 0.6), Transform3D.IDENTITY, true)
	_box_col(root.transform * Vector3(ux, gy.call(ux, uz) + 0.6, uz), Vector3(0.8, 1.2, 0.8), yaw)
	boom = Node3D.new()
	boom.position = Vector3(ux, gy.call(ux, uz) + 1.1, uz)
	root.add_child(boom)
	var bm := MB.new()
	var bl := 8.4
	for i in 7:
		var col := Color(0.92, 0.92, 0.9) if i % 2 == 0 else Color(0.82, 0.12, 0.09)
		bm.box(Vector3(0, 0, (i + 0.5) * bl / 7.0 + 0.4), Vector3(0.1, 0.11, bl / 7.0), Transform3D.IDENTITY, col)
	bm.box(Vector3(0, 0, -0.45), Vector3(0.18, 0.18, 0.9), Transform3D.IDENTITY, Color(0.2, 0.2, 0.2))
	var bmat := _mat(Color.WHITE, 0.55)
	bmat.vertex_color_use_as_albedo = true
	_add(boom, bm.commit(), bmat, Transform3D.IDENTITY, true)
	# стрела вращается вокруг X (вдоль дороги): закрыта = по +Z; открыта = вверх
	# стойка с противоположной стороны — подпорка
	var post := MB.new()
	post.box(Vector3(0, gy.call(0, 5.0) + 0.55, 5.0), Vector3(0.3, 1.1, 0.3))
	_add(root, post.commit(), _mat(Color(0.75, 0.15, 0.1), 0.6))
	# --- мешки с песком: полукруг у будки и пулемётное гнездо
	var sb := MB.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var arc := [[-2.4, 2.4], [-2.4, 3.3], [-2.4, 4.2], [-2.1, 5.0], [-1.6, 5.6]]
	for layer in 3:
		for a in arc:
			var off := 0.0 if layer % 2 == 0 else 0.22
			var px: float = a[0] + off * 0.5
			var pz: float = a[1] + off
			var yy: float = gy.call(px, pz) + 0.12 + layer * 0.22
			var bag := MB.new()
			bag.lathe(PackedVector2Array([Vector2(0.001, -0.11), Vector2(0.12, -0.09), Vector2(0.2, -0.03), Vector2(0.19, 0.05), Vector2(0.1, 0.1), Vector2(0.001, 0.11)]), 8, Transform3D.IDENTITY, 1.1, 0.95)
			var th := rng.randf_range(-0.12, 0.12)
			sb.append(bag, Transform3D(Basis(Vector3.UP, 0.3 + th), Vector3(px, yy, pz)) * Transform3D(Basis.IDENTITY.scaled(Vector3(1.6, 1.0, 1.0))))
	_add(root, sb.commit(), _mat(Color(0.66, 0.6, 0.45), 0.95, 0.0, "dirt_a.png", 1.0), Transform3D.IDENTITY, true)
	_box_col(root.transform * Vector3(-2.2, gy.call(-2.2, 3.7) + 0.35, 3.7), Vector3(0.6, 0.8, 3.0), yaw)
	# --- бетонные блоки с двух сторон прохода (профиль «Джерси»)
	var jer := MB.new()
	var jp := PackedVector2Array([Vector2(-0.3, 0.0), Vector2(-0.3, 0.07), Vector2(-0.2, 0.35), Vector2(-0.12, 0.8), Vector2(0.12, 0.8), Vector2(0.2, 0.35), Vector2(0.3, 0.07), Vector2(0.3, 0.0)])
	for k in 4:
		var jz := -7.8 - 0.0
		var px2 := -6.0 + k * 2.4 if false else -3.0 + k * 0.0
		jer.extrude(jp, -1.2, 1.2, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-4.0 - k * 2.45, gy.call(-4.0 - k * 2.45, -6.2), -6.2)), Color.WHITE, 2.0)
		_box_col(root.transform * Vector3(-4.0 - k * 2.45, gy.call(-4.0 - k * 2.45, -6.2) + 0.4, -6.2), Vector3(2.4, 0.8, 0.6), yaw)
	_add(root, jer.commit(), concrete, Transform3D.IDENTITY, true)
	var jer2 := MB.new()
	for k in 3:
		jer2.extrude(jp, -1.2, 1.2, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(6.0 + k * 2.45, gy.call(6.0 + k * 2.45, 3.0), 3.0)), Color.WHITE, 2.0)
	# --- флагшток с флагом РФ
	var fx := 0.8
	var fz := 8.6
	var fy: float = gy.call(fx, fz)
	var fp := MB.new()
	fp.lathe(PackedVector2Array([Vector2(0.07, 0.0), Vector2(0.05, 1.5), Vector2(0.03, 6.5), Vector2(0.05, 6.55), Vector2(0.05, 6.65)]), 8, Transform3D(Basis.IDENTITY, Vector3(fx, fy, fz)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)
	_add(root, fp.commit(), _mat(Color(0.7, 0.72, 0.72), 0.4, 0.7))
	var flag := MB.new()
	var colors := [Color(0.95, 0.95, 0.95), Color(0.1, 0.25, 0.7), Color(0.8, 0.12, 0.12)]
	var seg := 10
	for s in 3:
		for i in seg:
			var t0 := float(i) / seg
			var t1 := float(i + 1) / seg
			var y0 := fy + 6.45 - s * 0.34
			var y1 := y0 - 0.34
			var w0 := sin(t0 * 5.0 + 0.4) * 0.09 * t0
			var w1 := sin(t1 * 5.0 + 0.4) * 0.09 * t1
			flag.face(Vector3(fx + 0.06, y1, fz + t0 * 1.55 + 0.0 + w0 * 0.0), Vector3(fx + 0.06 + w0, y0, fz + t0 * 1.55), Vector3(fx + 0.06 + w1, y0, fz + t1 * 1.55), Vector3(fx + 0.06 + w1, y1, fz + t1 * 1.55), colors[s])
			flag.face(Vector3(fx + 0.06 + w1, y1, fz + t1 * 1.55), Vector3(fx + 0.06 + w1, y0, fz + t1 * 1.55), Vector3(fx + 0.06 + w0, y0, fz + t0 * 1.55), Vector3(fx + 0.06, y1, fz + t0 * 1.55), colors[s])
	var fm := _mat(Color.WHITE, 0.9)
	fm.vertex_color_use_as_albedo = true
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add(root, flag.commit(), fm)
	# --- прожектор и табличка
	var lp := MB.new()
	lp.lathe(PackedVector2Array([Vector2(0.09, 0.0), Vector2(0.07, 4.5), Vector2(0.07, 5.2)]), 8, Transform3D(Basis.IDENTITY, Vector3(-1.0, gy.call(-1.0, -6.0), -6.0)), 1.0, 1.0, Color.WHITE, 1.0, 1.0, true)
	lp.box(Vector3(-1.0, gy.call(-1.0, -6.0) + 5.3, -6.0), Vector3(0.7, 0.35, 0.28), Transform3D.IDENTITY)
	_add(root, lp.commit(), _mat(Color(0.2, 0.22, 0.2), 0.6, 0.5))
	var sgn := Label3D.new()
	sgn.text = "КОНТРОЛЬНАЯ\nТОЧКА"
	sgn.font_size = 64
	sgn.pixel_size = 0.004
	sgn.modulate = Color(0.95, 0.95, 0.9)
	sgn.position = Vector3(bx, by + 2.05, bz - 1.53)
	sgn.rotation.y = PI
	root.add_child(sgn)
	var spo := MB.new()
	spo.box(Vector3(bx, by + 1.95, bz - 1.51), Vector3(1.4, 0.5, 0.03), Transform3D.IDENTITY)
	_add(root, spo.commit(), _mat(Color(0.12, 0.3, 0.14), 0.7))
	# --- часовой у будки
	sentry = Soldier.new()
	sentry.build()
	sentry.position = Vector3(1.8, gy.call(1.8, 4.6), 4.6)
	sentry.rotation.y = -2.2
	root.add_child(sentry)

func update(dt: float, truck_pos: Vector3, finished: bool) -> void:
	if boom == null:
		return
	var near := truck_pos.distance_to(cp_pos) < 45.0 or finished
	boom_open = move_toward(boom_open, 1.0 if near else 0.0, dt * 0.45)
	boom.rotation.x = -smoothstep(0.0, 1.0, boom_open) * 1.35
	if sentry:
		sentry.set_pose_stand(Time.get_ticks_msec() / 1000.0)
