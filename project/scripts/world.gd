class_name World
extends Node3D
## Мир «Колеи»: рельеф кусками (фоновые потоки), шоссе (асфальт+обочина+кювет), грунтовка с колеёй и лужами, лесополоса (MultiMesh с двумя уровнями
## детализации), коллайдеры стволов у дороги. Высоты везде — Terrain.H, поэтому визуал и физика совпадают.
const CH := 64.0                 # размер куска рельефа
const VCH := 48.0                # размер куска растительности
const FOREST_X0 := 22.0
const FOREST_X1 := Terrain.TX1 + 22.0

var mat_ground: ShaderMaterial
var mat_road: StandardMaterial3D
var mat_water: StandardMaterial3D
var _jobs: Array = []
var _total := 0
var _done := 0
var ready_all := false
var ground_root: Node3D
var veg_root: Node3D
var col_body: StaticBody3D
var tri_count := 0
var meshes := {}                 # кэш общих сеток растительности
var _pending_colliders: Array = []

# ------------------------------------------------------------------ веса поверхности
## (грязь, грунт, трава, лесная подстилка) — нормируются в шейдере
static func ground_w(x: float, z: float) -> Color:
	var ax := absf(x)
	var mud := 0.0
	var dirt := 0.0
	var grass := 1.0
	var flo := 0.0
	# шоссе: щебёнка/грунт на обочине, трава за кюветом
	var shoulder := (1.0 - Terrain._ss(9.4, 11.5, ax)) * (Terrain._ss(5.0, 6.2, ax))
	dirt += shoulder * 0.9
	grass = 1.0 - shoulder * 0.9
	# грунтовка
	if x > Terrain.TX0 - 6.0 and x < Terrain.TX1 + 40.0:
		var d := absf(Terrain.lat(x, z))
		var xin := Terrain._ss(Terrain.TX0 - 4.0, Terrain.TX0 + 24.0, x)
		var mud_x := Terrain._ss(Terrain.TX0 + 14.0, Terrain.TX0 + 50.0, x)
		var core := (1.0 - Terrain._ss(2.3, 3.9, d)) * xin
		var edge := Terrain._ss(1.8, 3.4, d) * (1.0 - Terrain._ss(4.6, 8.0, d)) * xin
		mud = core * mud_x
		dirt = maxf(dirt, core * (1.0 - mud_x) + edge * 0.95)
		var belt_x := Terrain._ss(FOREST_X0, FOREST_X0 + 40.0, x) * (1.0 - Terrain._ss(Terrain.TX1 + 10.0, Terrain.TX1 + 30.0, x))
		flo = Terrain._ss(5.0, 11.0, d) * (1.0 - Terrain._ss(21.0, 27.0, d)) * belt_x
		grass = maxf(0.0, 1.0 - mud - dirt - flo)
	return Color(mud, dirt, grass, flo)

# ------------------------------------------------------------------ материалы
func _make_materials() -> void:
	mat_ground = ShaderMaterial.new()
	mat_ground.shader = load("res://shaders/ground.gdshader")
	for p in [["mud", "mud"], ["dirt", "dirt"], ["grass", "grass"], ["floor", "floor"]]:
		mat_ground.set_shader_parameter(p[0] + "_a", load("res://assets/textures/%s_a.png" % p[1]))
		mat_ground.set_shader_parameter(p[0] + "_n", load("res://assets/textures/%s_n.png" % p[1]))
	mat_road = StandardMaterial3D.new()
	mat_road.albedo_texture = load("res://assets/textures/road_a.png")
	mat_road.roughness = 0.42
	mat_road.normal_enabled = true
	mat_road.normal_texture = load("res://assets/textures/asphalt_n.png")
	mat_road.normal_scale = 0.8
	mat_road.uv1_scale = Vector3(1, 1, 1)
	mat_water = StandardMaterial3D.new()
	mat_water.albedo_color = Color(0.2, 0.17, 0.12, 0.74)
	mat_water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_water.roughness = 0.03
	mat_water.metallic = 0.0
	mat_water.metallic_specular = 0.9
	mat_water.cull_mode = BaseMaterial3D.CULL_DISABLED

# ------------------------------------------------------------------ запуск
func start() -> void:
	_make_materials()
	ground_root = Node3D.new()
	ground_root.name = "Ground"
	add_child(ground_root)
	veg_root = Node3D.new()
	veg_root.name = "Vegetation"
	add_child(veg_root)
	col_body = StaticBody3D.new()
	col_body.name = "TreeColliders"
	add_child(col_body)
	meshes = {"spruce_n": Trees.spruce(true), "spruce_f": Trees.spruce(false), "birch_n": Trees.birch(true), "birch_f": Trees.birch(false), "bush": Trees.bush(), "tuft": Trees.tuft()}
	# куски рельефа
	var nx := int(ceil((Terrain.X_MAX - Terrain.X_MIN) / CH))
	var nz := int(ceil((Terrain.Z_MAX - Terrain.Z_MIN) / CH))
	for iz in nz:
		for ix in nx:
			var cx := Terrain.X_MIN + (ix + 0.5) * CH
			var cz := Terrain.Z_MIN + (iz + 0.5) * CH
			var dm := _dist_path(cx, cz)
			if dm > 300.0:
				continue
			var step := 2.0 if dm < 70.0 else (4.0 if dm < 150.0 else 8.0)
			_add_job("terrain", [Terrain.X_MIN + ix * CH, Terrain.Z_MIN + iz * CH, step])
	_add_job("highway", [])
	_add_job("asphalt", [])
	_add_job("track", [])
	# растительность
	var vx := int(ceil((Terrain.X_MAX - Terrain.X_MIN) / VCH))
	var vz := int(ceil((Terrain.Z_MAX - Terrain.Z_MIN) / VCH))
	for iz in vz:
		for ix in vx:
			var cx2 := Terrain.X_MIN + (ix + 0.5) * VCH
			var cz2 := Terrain.Z_MIN + (iz + 0.5) * VCH
			if _dist_path(cx2, cz2) > 150.0:
				continue
			_add_job("veg", [Terrain.X_MIN + ix * VCH, Terrain.Z_MIN + iz * VCH])
	_total = _jobs.size()
	for j in _jobs:
		j["id"] = WorkerThreadPool.add_task(Callable(self, "_run_job").bind(j), false, "koleya-" + String(j["kind"]))
	_build_puddles()

func _add_job(kind: String, args: Array) -> void:
	_jobs.append({"kind": kind, "args": args, "res": null, "id": -1})

## расстояние до ближайшей «дороги» (шоссе/грунтовка) — для выбора детализации
func _dist_path(x: float, z: float) -> float:
	var d := absf(x)
	if x > Terrain.TX0 - 40.0 and x < Terrain.TX1 + 60.0:
		d = minf(d, absf(Terrain.lat(x, z)))
	return d

func progress() -> float:
	return float(_done) / float(maxi(_total, 1))

## Вызывать каждый кадр из экрана загрузки/игры: собирает готовые куски в сцену (бюджет по времени)
func pump(budget_ms: float = 6.0) -> void:
	var t0 := Time.get_ticks_usec()
	var i := 0
	while i < _jobs.size():
		var j: Dictionary = _jobs[i]
		if WorkerThreadPool.is_task_completed(j["id"]):
			WorkerThreadPool.wait_for_task_completion(j["id"])
			_assemble(j)
			_jobs.remove_at(i)
			_done += 1
			if float(Time.get_ticks_usec() - t0) / 1000.0 > budget_ms:
				return
		else:
			i += 1
	if _jobs.is_empty() and not ready_all:
		ready_all = true

func finish_now() -> void:
	# синхронно собрать всё (тесты)
	while not ready_all:
		pump(50.0)
		OS.delay_msec(2)

# ------------------------------------------------------------------ задачи (в потоках)
func _run_job(j: Dictionary) -> void:
	match j["kind"]:
		"terrain":
			j["res"] = _gen_terrain(j["args"][0], j["args"][1], j["args"][2])
		"highway":
			j["res"] = _gen_highway()
		"asphalt":
			j["res"] = _gen_asphalt()
		"track":
			j["res"] = _gen_track()
		"veg":
			j["res"] = _gen_veg(j["args"][0], j["args"][1])

static func _pack(vs: PackedVector3Array, ns: PackedVector3Array, cs: PackedColorArray, us: PackedVector2Array, ix: PackedInt32Array) -> Dictionary:
	return {"v": vs, "n": ns, "c": cs, "u": us, "i": ix}

func _gen_terrain(x0: float, z0: float, step: float) -> Dictionary:
	var n := int(round(CH / step)) + 1
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	var ix := PackedInt32Array()
	vs.resize(n * n)
	ns.resize(n * n)
	cs.resize(n * n)
	var hid := PackedByteArray()
	hid.resize(n * n)
	for j in n:
		for i in n:
			var x := x0 + i * step
			var z := z0 + j * step
			var y := Terrain.H(x, z)
			var k := j * n + i
			vs[k] = Vector3(x, y, z)
			cs[k] = ground_w(x, z)
			hid[k] = 1 if (absf(x) < 17.0 or (x > Terrain.TX0 - 4.0 and x < Terrain.TX1 + 8.0 and absf(Terrain.lat(x, z)) < 7.0)) else 0
	for j in n:
		for i in n:
			var k := j * n + i
			if i == 0 or j == 0 or i == n - 1 or j == n - 1:
				ns[k] = Terrain.normal(vs[k].x, vs[k].z)
			else:
				ns[k] = Vector3(vs[k - 1].y - vs[k + 1].y, 2.0 * step, vs[k - n].y - vs[k + n].y).normalized()
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			if hid[a] == 1 and hid[a + 1] == 1 and hid[a + n] == 1 and hid[a + n + 1] == 1:
				continue
			ix.append(a)
			ix.append(a + 1)
			ix.append(a + n)
			ix.append(a + 1)
			ix.append(a + n + 1)
			ix.append(a + n)
	# юбки по краям куска (прячут щели между разной детализацией)
	var base := vs.size()
	var edge_ids: Array = []
	for i in n:
		edge_ids.append([i, 0])
		edge_ids.append([i, n - 1])
	for j in range(1, n - 1):
		edge_ids.append([0, j])
		edge_ids.append([n - 1, j])
	for e in edge_ids:
		var k: int = int(e[1]) * n + int(e[0])
		vs.append(vs[k] - Vector3(0, 1.4, 0))
		ns.append(ns[k])
		cs.append(cs[k])
	# соединяем юбку: по четырём сторонам по порядку
	var sides := [[], [], [], []]
	for i in n:
		sides[0].append(i)                         # j=0
		sides[1].append((n - 1) * n + i)           # j=n-1
	for j in n:
		sides[2].append(j * n)                     # i=0
		sides[3].append(j * n + n - 1)             # i=n-1
	for s in 4:
		for q in n - 1:
			var a: int = sides[s][q]
			var b: int = sides[s][q + 1]
			var a2 := vs.size()
			vs.append(vs[a] - Vector3(0, 1.4, 0))
			ns.append(ns[a])
			cs.append(cs[a])
			var b2 := vs.size()
			vs.append(vs[b] - Vector3(0, 1.4, 0))
			ns.append(ns[b])
			cs.append(cs[b])
			ix.append(a)
			ix.append(b)
			ix.append(a2)
			ix.append(b)
			ix.append(b2)
			ix.append(a2)
			ix.append(a)
			ix.append(a2)
			ix.append(b)
			ix.append(b)
			ix.append(a2)
			ix.append(b2)
	var us := PackedVector2Array()
	us.resize(vs.size())
	return _pack(vs, ns, cs, us, ix)

func _ribbon(rows: Array, cross: Array, pos_fn: Callable, lift: float, flip := false) -> Dictionary:
	# rows — параметр вдоль, cross — смещения поперёк; pos_fn(s, t) -> Vector2 (x, z)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	var us := PackedVector2Array()
	var ix := PackedInt32Array()
	var m: int = cross.size()
	for s in rows:
		for t in cross:
			var p: Vector2 = pos_fn.call(s, t)
			vs.append(Vector3(p.x, Terrain.H(p.x, p.y) + lift, p.y))
			ns.append(Terrain.normal(p.x, p.y))
			cs.append(ground_w(p.x, p.y))
			us.append(Vector2(0, 0))
	for r in rows.size() - 1:
		for c in m - 1:
			var a := r * m + c
			if flip:
				ix.append(a)
				ix.append(a + m)
				ix.append(a + 1)
				ix.append(a + 1)
				ix.append(a + m)
				ix.append(a + m + 1)
			else:
				ix.append(a)
				ix.append(a + 1)
				ix.append(a + m)
				ix.append(a + 1)
				ix.append(a + m + 1)
				ix.append(a + m)
	return _pack(vs, ns, cs, us, ix)

func _gen_highway() -> Dictionary:
	var rows: Array = []
	var z := Terrain.Z_MIN
	while z <= Terrain.Z_MAX + 0.01:
		rows.append(z)
		z += 6.0
	var right := [5.8, 6.6, 8.0, 9.2, 9.9, 10.5, 11.1, 11.7, 12.3, 12.9, 13.6, 14.4, 15.4, 16.8, 18.4, 20.0]
	var cross: Array = []
	for i in range(right.size() - 1, -1, -1):
		cross.append(-right[i])
	for v in right:
		cross.append(v)
	# перекрыть середину: два отдельных ленты (слева и справа), центр закрыт асфальтом
	var l := _ribbon(rows, cross.slice(0, right.size()), func(s, t): return Vector2(t, s), 0.0)
	var r := _ribbon(rows, cross.slice(right.size()), func(s, t): return Vector2(t, s), 0.0)
	return {"parts": [l, r]}

func _gen_asphalt() -> Dictionary:
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	var us := PackedVector2Array()
	var ix := PackedInt32Array()
	var z := Terrain.Z_MIN
	var xs := [-6.0, -3.0, 0.0, 3.0, 6.0]
	var rows := 0
	while z <= Terrain.Z_MAX + 0.01:
		for x in xs:
			vs.append(Vector3(x, 0.025, z))
			ns.append(Vector3.UP)
			cs.append(Color.WHITE)
			us.append(Vector2((x + 6.0) / 12.0, z / 8.0))
		rows += 1
		z += 8.0
	for r in rows - 1:
		for c in xs.size() - 1:
			var a := r * xs.size() + c
			var b := a + xs.size()
			ix.append(a)
			ix.append(a + 1)
			ix.append(b)
			ix.append(a + 1)
			ix.append(b + 1)
			ix.append(b)
	return _pack(vs, ns, cs, us, ix)

func _gen_track() -> Dictionary:
	var rows: Array = []
	var x := Terrain.TX0 - 1.6
	while x <= Terrain.TX1 + 16.0:
		rows.append(x)
		x += 1.6
	var half := [0.0, 0.2, 0.4, 0.6, 0.8, 0.95, 1.1, 1.3, 1.5, 1.75, 2.0, 2.3, 2.6, 3.0, 3.5, 4.0, 4.6, 5.3, 6.1, 7.0, 8.2, 10.0]
	var cross: Array = []
	for i in range(half.size() - 1, 0, -1):
		cross.append(-half[i])
	for v in half:
		cross.append(v)
	return _ribbon(rows, cross, Callable(self, "_track_pos"), 0.02, true)

func _track_pos(s: float, t: float) -> Vector2:
	var sl := Terrain.zc_slope(s)
	return Vector2(s, Terrain.zc(s) + t * sqrt(1.0 + sl * sl))

func _gen_veg(x0: float, z0: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(x0 * 73856093.0) ^ int(z0 * 19349663.0) ^ 7
	var sp: Array = []
	var bi: Array = []
	var bu: Array = []
	var tu: Array = []
	var cols: Array = []
	var step := 3.2
	var gx := int(VCH / step)
	for j in gx:
		for i in gx:
			var x := x0 + (i + rng.randf()) * step
			var z := z0 + (j + rng.randf()) * step
			if x < Terrain.X_MIN + 4.0 or x > Terrain.X_MAX - 4.0 or z < Terrain.Z_MIN + 6.0 or z > Terrain.Z_MAX - 6.0:
				continue
			var d := 999.0
			if x > Terrain.TX0 - 4.0 and x < Terrain.TX1 + 60.0:
				d = absf(Terrain.lat(x, z))
			var ax := absf(x)
			var belt_x := Terrain._ss(FOREST_X0, FOREST_X0 + 40.0, x) * (1.0 - Terrain._ss(Terrain.TX1 + 8.0, Terrain.TX1 + 28.0, x))
			var p := 0.0
			if d < 60.0:
				p = Terrain._ss(5.8, 9.5, d) * (1.0 - 0.75 * Terrain._ss(19.0, 27.0, d)) * belt_x
				if d > 27.0:
					p = 0.0
			var roll := rng.randf()
			var ty := y_of(x, z)
			if roll < p:
				var k := rng.randf()
				var s := rng.randf_range(0.75, 1.3)
				var tr := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.92, 1.12), s)), Vector3(x, ty, z))
				var tint := Color(rng.randf_range(0.8, 1.05), rng.randf_range(0.85, 1.05), rng.randf_range(0.8, 1.0))
				if k < 0.56:
					sp.append(tr)
					cols.append(tint)
				elif k < 0.86:
					bi.append(tr)
					cols.append(tint)
				else:
					bu.append(tr)
			elif ax > 14.0 and ax < 60.0 and rng.randf() < 0.012 and d > 12.0:
				bu.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), Vector3(x, ty, z)))
			elif d > 5.0 and d < 22.0 and x > Terrain.TX0 + 5.0 and rng.randf() < 0.1 * belt_x + 0.015:
				bu.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.6, 1.2)), Vector3(x, ty, z)))
	# трава: плотнее у дороги
	var tstep := 1.15
	var tx := int(VCH / tstep)
	for j in tx:
		for i in tx:
			var x := x0 + (i + rng.randf()) * tstep
			var z := z0 + (j + rng.randf()) * tstep
			if x < Terrain.X_MIN + 2.0 or x > Terrain.X_MAX - 2.0 or z < Terrain.Z_MIN + 4.0 or z > Terrain.Z_MAX - 4.0:
				continue
			var ax := absf(x)
			var dens := 0.0
			if ax > 9.0 and ax < 60.0:
				dens = (1.0 - Terrain._ss(30.0, 60.0, ax)) * 0.6 * Terrain._ss(9.0, 11.0, ax)
			if x > Terrain.TX0 + 3.0 and x < Terrain.TX1 + 20.0:
				var d := absf(Terrain.lat(x, z))
				if d > 3.2 and d < 45.0:
					dens = maxf(dens, 0.8 * Terrain._ss(3.2, 4.4, d) * (1.0 - Terrain._ss(25.0, 45.0, d)))
			if rng.randf() < dens:
				var s := rng.randf_range(0.7, 1.5)
				tu.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, y_of(x, z) - 0.03, z)))
	return {"sp": sp, "bi": bi, "bu": bu, "tu": tu, "cols": cols, "x0": x0, "z0": z0}

static func y_of(x: float, z: float) -> float:
	return Terrain.H(x, z)

# ------------------------------------------------------------------ сборка в сцену (главный поток)
func _mesh_from(d: Dictionary) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = d["v"]
	arr[Mesh.ARRAY_NORMAL] = d["n"]
	arr[Mesh.ARRAY_COLOR] = d["c"]
	arr[Mesh.ARRAY_TEX_UV] = d["u"]
	arr[Mesh.ARRAY_INDEX] = d["i"]
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	tri_count += int((d["i"] as PackedInt32Array).size() / 3)
	return m

func _assemble(j: Dictionary) -> void:
	var r = j["res"]
	if r == null:
		return
	match j["kind"]:
		"terrain":
			var mi := MeshInstance3D.new()
			mi.mesh = _mesh_from(r)
			mi.material_override = mat_ground
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 360.0
			ground_root.add_child(mi)
		"highway":
			for part in r["parts"]:
				var mi := MeshInstance3D.new()
				mi.mesh = _mesh_from(part)
				mi.material_override = mat_ground
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				ground_root.add_child(mi)
		"asphalt":
			var mi2 := MeshInstance3D.new()
			mi2.mesh = _mesh_from(r)
			mi2.material_override = mat_road
			mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ground_root.add_child(mi2)
		"track":
			var mi3 := MeshInstance3D.new()
			mi3.mesh = _mesh_from(r)
			mi3.material_override = mat_ground
			mi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ground_root.add_child(mi3)
		"veg":
			_assemble_veg(r)

func _multimesh(mesh: Mesh, trs: Array, cols: Array, vb: float, ve: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = cols.size() == trs.size() and cols.size() > 0
	mm.mesh = mesh
	mm.instance_count = trs.size()
	for i in trs.size():
		mm.set_instance_transform(i, trs[i])
		if mm.use_colors:
			mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_begin = vb
	mi.visibility_range_end = ve
	mi.visibility_range_begin_margin = 6.0 if vb > 0.0 else 0.0
	mi.visibility_range_end_margin = 6.0
	return mi

func _assemble_veg(r: Dictionary) -> void:
	var sp: Array = r["sp"]
	var bi: Array = r["bi"]
	var cols: Array = r["cols"]
	var sc: Array = cols.slice(0, sp.size())
	var bc: Array = cols.slice(sp.size(), sp.size() + bi.size())
	if sp.size() > 0:
		veg_root.add_child(_multimesh(meshes["spruce_n"], sp, sc, 0.0, 105.0))
		veg_root.add_child(_multimesh(meshes["spruce_f"], sp, sc, 105.0, 340.0))
	if bi.size() > 0:
		veg_root.add_child(_multimesh(meshes["birch_n"], bi, bc, 0.0, 105.0))
		veg_root.add_child(_multimesh(meshes["birch_f"], bi, bc, 105.0, 340.0))
	if (r["bu"] as Array).size() > 0:
		veg_root.add_child(_multimesh(meshes["bush"], r["bu"], [], 0.0, 130.0))
	if (r["tu"] as Array).size() > 0:
		veg_root.add_child(_multimesh(meshes["tuft"], r["tu"], [], 0.0, 55.0))
	# стволы у дороги — коллайдеры
	for arr in [sp, bi]:
		for tr in arr:
			var pos: Vector3 = tr.origin
			if pos.x > Terrain.TX0 and pos.x < Terrain.TX1 + 30.0 and absf(Terrain.lat(pos.x, pos.z)) < 9.5:
				var cs := CollisionShape3D.new()
				var sh := CylinderShape3D.new()
				sh.radius = 0.3 * tr.basis.get_scale().x
				sh.height = 3.0
				cs.shape = sh
				cs.position = pos + Vector3(0, 1.4, 0)
				col_body.add_child(cs)

# ------------------------------------------------------------------ лужи
func _build_puddles() -> void:
	for p in Terrain.PUDDLES:
		var px: float = p[0]
		var cz := Terrain.zc(px) + float(p[1])
		var level := Terrain.H(px, cz) + float(p[3]) * 0.55
		var b := MB.new()
		var cell := 0.32
		var rx: float = p[2] * 1.15
		var rz := 2.6
		var nx := int(rx * 2.0 / cell)
		var nz := int(rz * 2.0 / cell)
		for j in nz:
			for i in nx:
				var x := px - rx + (i + 0.5) * cell
				var z := cz - rz + (j + 0.5) * cell
				var hmin := minf(minf(Terrain.H(x, z), Terrain.H(x + cell * 0.5, z + cell * 0.5)), Terrain.H(x - cell * 0.5, z - cell * 0.5))
				if hmin < level - 0.012:
					b.face(Vector3(x - cell / 2, level, z + cell / 2), Vector3(x + cell / 2, level, z + cell / 2), Vector3(x + cell / 2, level, z - cell / 2), Vector3(x - cell / 2, level, z - cell / 2))
		if b.v.size() > 0:
			var mi := MeshInstance3D.new()
			mi.mesh = b.commit(mat_water)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 220.0
			add_child(mi)
