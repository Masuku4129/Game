extends Node3D
## Эрниол, площадь у замка Домир. Всё собрано из примитивов в стиле стимпанка:
## белый монолитный замок, тёмные кирпичные дома с латунью и трубами, шестерни, пар, фонари.
## Система координат: замок на севере (−Z), площадь вокруг (0,0), камера смотрит с юга.

const PLAZA_X := 26.0
const PLAZA_Z0 := -21.6      # начало террасы замка
const PLAZA_Z1 := 26.0
const FOUNTAIN := Vector3(0, 0, 4)
const STEP_H := 0.22
const STEP_D := 0.9
const STEPS_Z0 := -16.2      # первая ступень
const STAIRS_HALF := 6.5

var circles: Array = []      # {p: Vector2, r: float}
var rects: Array = []        # {a: Vector2, b: Vector2}
var gears: Array = []        # {n: Node3D, w: float}
var steam_points: Array = []
var rng := RandomNumberGenerator.new()

var _stone_tex: NoiseTexture2D
var _brick_tex: NoiseTexture2D

# ---------- материалы ----------

func _noise_tex(freq: float, seed_v: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = freq
	n.seed = seed_v
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	var t := NoiseTexture2D.new()
	t.noise = n
	t.width = 256
	t.height = 256
	t.seamless = true
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.72, 0.72, 0.74), Color(1, 1, 1)])
	t.color_ramp = g
	return t

func M(c: Color, rough: float = 0.8, metal: float = 0.0, emis: Color = Color.BLACK, emis_e: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emis_e > 0.0:
		m.emission_enabled = true
		m.emission = emis
		m.emission_energy_multiplier = emis_e
	return m

func stone_mat(c: Color, tex: NoiseTexture2D, scale: float) -> StandardMaterial3D:
	var m := M(c, 0.85)
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	return m

# ---------- примитивы ----------

func box(parent: Node, pos: Vector3, size: Vector3, m: Material, block: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	if block:
		var w: Vector3 = (parent as Node3D).to_global(pos) if parent is Node3D else pos
		rects.append({"a": Vector2(w.x - size.x * 0.5, w.z - size.z * 0.5), "b": Vector2(w.x + size.x * 0.5, w.z + size.z * 0.5)})
	return mi

func cyl(parent: Node, pos: Vector3, r: float, h: float, m: Material, r_top: float = -1.0, seg: int = 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if r_top < 0.0 else r_top
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi

func ball(parent: Node, pos: Vector3, r: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi

func pipe(parent: Node, a: Vector3, b: Vector3, r: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = a.distance_to(b)
	cm.radial_segments = 10
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.position = (a + b) * 0.5
	var d := (b - a).normalized()
	var up := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	var ax := up.cross(d).normalized()
	mi.basis = Basis(ax, up.angle_to(d))
	parent.add_child(mi)

# ---------- коллизии ----------

func add_circle(p: Vector3, r: float) -> void:
	circles.append({"p": Vector2(p.x, p.z), "r": r})

func height_at(x: float, z: float) -> float:
	if absf(x) < STAIRS_HALF + 0.2 and z < STEPS_Z0:
		var i := int(floor((STEPS_Z0 - z) / STEP_D))
		return STEP_H * float(clampi(i + 1, 0, 6))
	return 0.0

func push_out(p: Vector3, rad: float) -> Vector3:
	p.x = clampf(p.x, -PLAZA_X + rad, PLAZA_X - rad)
	p.z = clampf(p.z, -25.6 + rad, PLAZA_Z1 - rad)
	var q := Vector2(p.x, p.z)
	for c in circles:
		var cp: Vector2 = c["p"]
		var rr: float = float(c["r"]) + rad
		var d := q - cp
		var l := d.length()
		if l < rr:
			q = cp + (d / maxf(l, 0.001)) * rr
	for r in rects:
		var a: Vector2 = r["a"]
		var b: Vector2 = r["b"]
		if q.x > a.x - rad and q.x < b.x + rad and q.y > a.y - rad and q.y < b.y + rad:
			var dl := q.x - (a.x - rad)
			var dr := (b.x + rad) - q.x
			var dt := q.y - (a.y - rad)
			var db := (b.y + rad) - q.y
			var m := minf(minf(dl, dr), minf(dt, db))
			if m == dl: q.x = a.x - rad
			elif m == dr: q.x = b.x + rad
			elif m == dt: q.y = a.y - rad
			else: q.y = b.y + rad
	return Vector3(q.x, p.y, q.y)

# ---------- сборка ----------

func _ready() -> void:
	rng.seed = 2611
	_stone_tex = _noise_tex(0.035, 5)
	_brick_tex = _noise_tex(0.08, 9)
	_ground()
	_castle()
	_fountain()
	_statue(Vector3(-9.5, 0, -13.5), 0.35, true)
	_statue(Vector3(9.5, 0, -13.5), -0.35, false)
	_buildings()
	_lamps()
	_steam()

func _ground() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(180, 180)
	mi.mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://scripts/cobble.gdshader")
	sm.set_shader_parameter("plaza_rect", Vector4(-PLAZA_X, -26.0, PLAZA_X, PLAZA_Z1))
	sm.set_shader_parameter("center", Vector2(FOUNTAIN.x, FOUNTAIN.z))
	mi.material_override = sm
	add_child(mi)

func _castle() -> void:
	var root := Node3D.new()
	root.name = "Domir"
	add_child(root)
	var white := stone_mat(Color(0.80, 0.82, 0.88), _stone_tex, 0.08)
	var white2 := stone_mat(Color(0.70, 0.73, 0.80), _stone_tex, 0.08)
	var dark := M(Color(0.02, 0.02, 0.03), 0.9)
	var brass := M(Color(0.62, 0.45, 0.2), 0.35, 0.9)
	var glow := M(Color(1.0, 0.7, 0.3), 0.5, 0.0, Color(1.0, 0.6, 0.2), 2.2)
	var blue := M(Color(0.3, 0.55, 1.0), 0.3, 0.0, Color(0.3, 0.55, 1.0), 3.0)
	# основной монолит
	box(root, Vector3(0, 7.5, -32), Vector3(36, 15, 12), white, true)
	box(root, Vector3(0, 15.4, -32), Vector3(36.6, 0.8, 12.6), white2)          # карниз
	# центральная башня-кип
	box(root, Vector3(0, 14.0, -34), Vector3(15, 28, 8), white, true)
	box(root, Vector3(0, 28.4, -34), Vector3(15.6, 0.8, 8.6), white2)
	box(root, Vector3(0, 31.0, -34), Vector3(9, 5, 5), white)
	cyl(root, Vector3(0, 38.0, -34), 0.0, 9.0, white2, 2.4, 4).rotation.y = PI / 4.0   # шпиль (пирамида)
	# боковые башни
	for sx: float in [-1.0, 1.0]:
		var tx: float = 16.5 * sx
		cyl(root, Vector3(tx, 13.0, -27), 4.4, 26.0, white, -1.0, 28)
		cyl(root, Vector3(tx, 26.5, -27), 5.0, 1.0, white2, -1.0, 28)
		cyl(root, Vector3(tx, 31.5, -27), 4.6, 9.0, white2, 0.0, 28)
		add_circle(Vector3(tx, 0, -27), 4.4)
		for k in 4:
			box(root, Vector3(tx + (0.0), 8.0 + k * 4.5, -27 + 4.33), Vector3(0.7, 2.6, 0.2), glow)
	# терраса и лестница
	box(root, Vector3(0, STEP_H * 3.0 * 2.0 * 0.5, -23.9), Vector3(16, STEP_H * 6.0, 4.6), white2)
	for i in 6:
		var y := STEP_H * float(i + 1)
		box(root, Vector3(0, y * 0.5, STEPS_Z0 - STEP_D * (float(i) + 0.5)), Vector3(STAIRS_HALF * 2.0, y, STEP_D), white)
	rects.append({"a": Vector2(-8.0, -26.0), "b": Vector2(-STAIRS_HALF, -16.0)})   # борта лестницы
	rects.append({"a": Vector2(STAIRS_HALF, -26.0), "b": Vector2(8.0, -16.0)})
	for sx: float in [-1.0, 1.0]:
		box(root, Vector3((STAIRS_HALF + 0.6) * sx, 0.9, -19.0), Vector3(1.2, 1.8, 6.0), white2)   # цоколи перил
	# главные ворота: тёмная арка, латунная окантовка, светящиеся щели
	box(root, Vector3(0, 3.2 + STEP_H * 6.0, -25.9), Vector3(5.2, 6.4, 0.3), dark)
	var arch := cyl(root, Vector3(0, 6.4 + STEP_H * 6.0, -25.9), 2.6, 0.3, dark, -1.0, 24)
	arch.rotation_degrees.x = 90
	box(root, Vector3(-2.8, 3.2 + STEP_H * 6.0, -25.8), Vector3(0.4, 6.4, 0.4), brass)
	box(root, Vector3(2.8, 3.2 + STEP_H * 6.0, -25.8), Vector3(0.4, 6.4, 0.4), brass)
	# высокие окна на фасаде
	for wx in [-12.0, -8.0, 8.0, 12.0]:
		for wy in [6.0, 11.0]:
			box(root, Vector3(wx, wy, -25.92), Vector3(1.1, 3.0, 0.2), glow)
			box(root, Vector3(wx, wy + 1.7, -25.9), Vector3(1.5, 0.3, 0.3), white2)
	for wy in [18.0, 22.0, 26.0]:
		box(root, Vector3(0, wy, -29.95), Vector3(1.4, 2.6, 0.2), glow)
	# магическое кольцо над башней: вращается, чуть светится
	var ring := Node3D.new()
	ring.position = Vector3(0, 43.0, -34)
	root.add_child(ring)
	var tm := TorusMesh.new()
	tm.inner_radius = 3.2
	tm.outer_radius = 3.5
	tm.rings = 48
	tm.ring_segments = 8
	var rm := MeshInstance3D.new()
	rm.mesh = tm
	rm.material_override = blue
	ring.add_child(rm)
	ring.rotation_degrees = Vector3(70, 0, 0)
	gears.append({"n": ring, "w": 0.4, "axis": Vector3(0, 1, 0)})
	# латунная шестерня над воротами
	_gear(root, Vector3(0, 11.0 + STEP_H * 6.0, -25.8), 2.2, 16, brass, 0.2)
	# свет у ворот
	var ol := OmniLight3D.new()
	ol.position = Vector3(0, 4.0, -23.0)
	ol.light_color = Color(1.0, 0.7, 0.4)
	ol.light_energy = 1.6
	ol.omni_range = 12.0
	add_child(ol)

func _gear(parent: Node, pos: Vector3, r: float, teeth: int, m: Material, w: float) -> Node3D:
	var g := Node3D.new()
	g.position = pos
	parent.add_child(g)
	var body := cyl(g, Vector3.ZERO, r, 0.35, m, -1.0, 24)
	body.rotation_degrees.x = 90
	var hub := cyl(g, Vector3.ZERO, r * 0.28, 0.5, m, -1.0, 12)
	hub.rotation_degrees.x = 90
	for i in teeth:
		var a := TAU * float(i) / float(teeth)
		var t := box(g, Vector3(cos(a) * (r + 0.12), sin(a) * (r + 0.12), 0), Vector3(r * 0.22, r * 0.26, 0.35), m)
		t.rotation.z = a
	# спицы
	for i in 4:
		var s := box(g, Vector3.ZERO, Vector3(r * 1.7, r * 0.12, 0.3), m)
		s.rotation.z = PI * 0.25 * float(i)
	gears.append({"n": g, "w": w, "axis": Vector3(0, 0, 1)})
	return g

func _fountain() -> void:
	var root := Node3D.new()
	root.name = "Fountain"
	root.position = FOUNTAIN
	add_child(root)
	var st := stone_mat(Color(0.72, 0.75, 0.82), _stone_tex, 0.1)
	var brass := M(Color(0.62, 0.45, 0.2), 0.35, 0.9)
	var water := M(Color(0.04, 0.1, 0.16), 0.05, 0.2, Color(0.05, 0.25, 0.4), 0.5)
	# чаша: кольцевой бортик + тёмная вода
	cyl(root, Vector3(0, 0.45, 0), 4.6, 0.9, st, 4.3, 40)
	cyl(root, Vector3(0, 0.62, 0), 3.95, 0.9, water, -1.0, 40)     # вода чуть ниже края
	cyl(root, Vector3(0, 0.15, 0), 4.9, 0.3, st, -1.0, 40)         # основание
	# колонна и вторая чаша
	cyl(root, Vector3(0, 1.8, 0), 0.55, 2.2, st, 0.45, 16)
	cyl(root, Vector3(0, 3.0, 0), 2.1, 0.45, st, 1.5, 32)
	cyl(root, Vector3(0, 3.15, 0), 1.75, 0.35, water, -1.0, 32)
	cyl(root, Vector3(0, 4.0, 0), 0.3, 1.5, brass, 0.2, 12)
	ball(root, Vector3(0, 4.9, 0), 0.42, M(Color(0.3, 0.6, 1.0), 0.2, 0.0, Color(0.3, 0.6, 1.0), 2.6))
	# латунные трубы-кольца вокруг
	for i in 8:
		var a := TAU * float(i) / 8.0
		cyl(root, Vector3(cos(a) * 4.45, 1.0, sin(a) * 4.45), 0.18, 0.5, brass)
	_gear(root, Vector3(0, 1.0, 4.95), 0.7, 10, brass, -0.5)
	add_circle(FOUNTAIN, 4.9)
	# струи
	var gp := GPUParticles3D.new()
	gp.position = Vector3(0, 4.7, 0)
	gp.amount = 90
	gp.lifetime = 1.6
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 38.0
	pm.initial_velocity_min = 2.6
	pm.initial_velocity_max = 3.6
	pm.gravity = Vector3(0, -7.5, 0)
	gp.process_material = pm
	var qm := SphereMesh.new()
	qm.radius = 0.05
	qm.height = 0.1
	qm.radial_segments = 6
	qm.rings = 3
	qm.material = M(Color(0.5, 0.75, 1.0), 0.2, 0.0, Color(0.4, 0.7, 1.0), 1.4)
	gp.draw_pass_1 = qm
	root.add_child(gp)
	var bl := OmniLight3D.new()
	bl.position = Vector3(0, 3.5, 0)
	bl.light_color = Color(0.35, 0.6, 1.0)
	bl.light_energy = 1.4
	bl.omni_range = 10.0
	root.add_child(bl)

func _statue(pos: Vector3, yaw: float, knight: bool) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	var st := stone_mat(Color(0.74, 0.77, 0.84), _stone_tex, 0.12)
	var brass := M(Color(0.62, 0.45, 0.2), 0.35, 0.9)
	box(root, Vector3(0, 0.3, 0), Vector3(3.0, 0.6, 3.0), st)
	box(root, Vector3(0, 1.5, 0), Vector3(2.2, 1.8, 2.2), st)
	box(root, Vector3(0, 2.5, 0), Vector3(2.6, 0.3, 2.6), st)
	# фигура в длинном плаще
	cyl(root, Vector3(0, 4.0, 0), 0.95, 3.0, st, 0.5, 14)                # плащ-колокол
	cyl(root, Vector3(0, 5.8, 0), 0.5, 0.9, st, 0.38, 12)                # торс
	ball(root, Vector3(0, 6.55, 0), 0.34, st)                            # голова
	box(root, Vector3(-0.55, 5.9, 0.0), Vector3(0.28, 0.28, 0.28), st)   # плечи
	box(root, Vector3(0.55, 5.9, 0.0), Vector3(0.28, 0.28, 0.28), st)
	if knight:
		# поднятый меч
		var arm := box(root, Vector3(0.75, 6.3, 0.15), Vector3(0.22, 1.0, 0.22), st)
		arm.rotation_degrees.z = -12
		box(root, Vector3(0.95, 8.0, 0.15), Vector3(0.14, 3.4, 0.05), M(Color(0.85, 0.88, 0.95), 0.25, 0.8))
		box(root, Vector3(0.95, 6.4, 0.15), Vector3(0.7, 0.12, 0.12), brass)
	else:
		# посох с кристаллом
		pipe(root, Vector3(0.8, 4.0, 0.3), Vector3(0.8, 8.0, 0.3), 0.07, brass)
		ball(root, Vector3(0.8, 8.3, 0.3), 0.28, M(Color(0.3, 0.6, 1.0), 0.2, 0.0, Color(0.3, 0.6, 1.0), 3.0))
		var arm2 := box(root, Vector3(0.7, 6.1, 0.25), Vector3(0.2, 0.9, 0.2), st)
		arm2.rotation_degrees.z = -18
	add_circle(pos, 1.9)

func _buildings() -> void:
	var brick := stone_mat(Color(0.26, 0.17, 0.14), _brick_tex, 0.18)
	var brick2 := stone_mat(Color(0.20, 0.15, 0.15), _brick_tex, 0.18)
	var roof := M(Color(0.09, 0.09, 0.11), 0.7, 0.4)
	var brass := M(Color(0.62, 0.45, 0.2), 0.35, 0.9)
	var copper := M(Color(0.55, 0.3, 0.18), 0.4, 0.85)
	var glow := M(Color(1.0, 0.66, 0.28), 0.5, 0.0, Color(1.0, 0.55, 0.18), 2.4)
	# ряды домов слева, справа и по южной стороне
	for side: float in [-1.0, 1.0]:
		var z := -19.0
		while z < 24.0:
			var depth := 9.0 + rng.randf() * 3.0
			var h := 9.0 + rng.randf() * 6.0
			var w := 6.5 + rng.randf() * 2.5
			var x: float = side * (PLAZA_X + depth * 0.5 + 0.2)
			var root := Node3D.new()
			root.position = Vector3(x, 0, z + w * 0.5)
			add_child(root)
			var bm := brick if rng.randf() < 0.5 else brick2
			box(root, Vector3(0, h * 0.5, 0), Vector3(depth, h, w), bm)
			box(root, Vector3(0, h + 0.3, 0), Vector3(depth + 0.6, 0.6, w + 0.6), roof)
			if rng.randf() < 0.6:
				box(root, Vector3(0, h + 1.4, 0), Vector3(depth * 0.6, 1.6, w * 0.7), roof)
			var fx: float = -side * (depth * 0.5 + 0.05)   # сторона, обращённая к площади
			# окна, трубы, шестерня на фасаде
			for fl in int(h / 3.6):
				for k in 2:
					box(root, Vector3(fx, 2.2 + fl * 3.6, (float(k) - 0.5) * w * 0.45), Vector3(0.15, 1.6, 1.1), glow if rng.randf() < 0.65 else M(Color(0.03, 0.04, 0.06), 0.3, 0.5))
			pipe(root, Vector3(fx - side * 0.0 + (-side) * 0.2, 0.0, w * 0.5 - 0.5), Vector3(fx + (-side) * 0.2, h + 1.0, w * 0.5 - 0.5), 0.2, copper)
			if rng.randf() < 0.65:
				var gr := Node3D.new()
				gr.position = Vector3(fx + (-side) * 0.1, h * 0.55, -w * 0.15)
				gr.rotation.y = PI * 0.5 if side < 0.0 else -PI * 0.5
				root.add_child(gr)
				_gear(gr, Vector3.ZERO, 1.2 + rng.randf() * 0.8, 12, brass, (0.3 if rng.randf() < 0.5 else -0.3))
			# труба-дымоход с паром
			var cx := rng.randf_range(-depth * 0.3, depth * 0.3)
			cyl(root, Vector3(cx, h + 3.0, -w * 0.25), 0.55, 4.0, copper, 0.45, 12)
			steam_points.append(root.to_global(Vector3(cx, h + 5.2, -w * 0.25)))
			z += w + 0.6
	# южная сторона: сплошной ряд, чуть выше
	var sx := -PLAZA_X
	while sx < PLAZA_X:
		var w2 := 7.0 + rng.randf() * 3.0
		var h2 := 3.0 + rng.randf() * 1.6
		var rt := Node3D.new()
		rt.position = Vector3(sx + w2 * 0.5, 0, PLAZA_Z1 + 5.5)
		add_child(rt)
		box(rt, Vector3(0, h2 * 0.5, 0), Vector3(w2, h2, 11), brick if rng.randf() < 0.5 else brick2)
		box(rt, Vector3(0, h2 + 0.3, 0), Vector3(w2 + 0.6, 0.6, 11.6), roof)
		for k in 3:
			box(rt, Vector3(-w2 * 0.3 + k * w2 * 0.3, 3.0, -5.55), Vector3(1.0, 1.6, 0.15), glow)
		sx += w2 + 0.3
	# ограды-блокеры по краям (внутренние границы площади покрывает clamp в push_out)

func _lamps() -> void:
	var iron := M(Color(0.05, 0.05, 0.06), 0.5, 0.7)
	var brass := M(Color(0.62, 0.45, 0.2), 0.35, 0.9)
	var glass := M(Color(1.0, 0.7, 0.35), 0.3, 0.0, Color(1.0, 0.6, 0.25), 3.5)
	for p in [Vector3(-12, 0, -7), Vector3(12, 0, -7), Vector3(-13, 0, 14), Vector3(13, 0, 14), Vector3(-22, 0, 3), Vector3(22, 0, 3)]:
		var root := Node3D.new()
		root.position = p
		add_child(root)
		cyl(root, Vector3(0, 0.4, 0), 0.32, 0.8, iron, 0.22, 10)
		cyl(root, Vector3(0, 2.4, 0), 0.1, 4.0, iron, 0.08, 8)
		cyl(root, Vector3(0, 4.55, 0), 0.34, 0.2, brass)
		ball(root, Vector3(0, 4.9, 0), 0.32, glass)
		cyl(root, Vector3(0, 5.35, 0), 0.0, 0.5, brass, 0.38, 10).rotation.x = PI
		var ol := OmniLight3D.new()
		ol.position = Vector3(0, 4.7, 0)
		ol.light_color = Color(1.0, 0.64, 0.3)
		ol.light_energy = 1.5
		ol.omni_range = 11.0
		root.add_child(ol)
		add_circle(p, 0.35)

func _steam() -> void:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)])
	tex.gradient = g
	tex.width = 64
	tex.height = 64
	var qm := QuadMesh.new()
	qm.size = Vector2(1.6, 1.6)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.55, 0.57, 0.64, 0.5)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = false
	qm.material = mat
	for sp in steam_points:
		var gp := GPUParticles3D.new()
		gp.position = sp
		gp.amount = 14
		gp.lifetime = 5.0
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.2, 1, 0)
		pm.spread = 12.0
		pm.initial_velocity_min = 0.9
		pm.initial_velocity_max = 1.4
		pm.gravity = Vector3(0.15, 0.05, 0)
		pm.scale_min = 0.8
		pm.scale_max = 1.8
		var sc := Curve.new()
		sc.add_point(Vector2(0, 0.3))
		sc.add_point(Vector2(1, 2.0))
		var ct := CurveTexture.new()
		ct.curve = sc
		pm.scale_curve = ct
		gp.process_material = pm
		gp.draw_pass_1 = qm
		add_child(gp)

func _process(delta: float) -> void:
	for g in gears:
		var n: Node3D = g["n"]
		var ax: Vector3 = g["axis"]
		n.rotate_object_local(ax, float(g["w"]) * delta)
