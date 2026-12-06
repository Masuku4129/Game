extends Node3D
## Кунг изнутри: «Войти в кунг» — герой в отдельной внутренней локации (как изба), камера сверху-спереди,
## стены и потолок, за которыми стоит камера, прячутся. Внутри: утеплённые стены с каркасом, двухъярусные нары,
## стол с лавкой, шкафчики, стойка с аппаратурой, дизельный отопитель с трубой, ящики, канистры, аптечка и т.д.
## Отопитель расходует бензин машины, в кунге тепло даже без него (утеплённый кузов), но с ним — жарко.
##
## Производительность: вся геометрия сливается SurfaceTool-ом в по одному мешу на (группа × материал) —
## группы: «всегда видно», 4 стены и потолок (прячутся по положению камеры). Материалы и меши-примитивы общие.
## Свет: 2 плафона + отопитель, без теней.

const LAYER_IN := 2
const FLOOR_UP := 800.0
const IX := 1.3          # полуширина салона (внутри 2.6 м)
const IZ := 2.6          # полудлина (внутри 5.2 м; снаружи кузов 7.7 м с кабиной, кунг ~5.5 м)
const H := 2.3           # высота потолка
const HEATER_POS := Vector2(-0.98, 1.85)   # отопитель (x, z) — внутри салона

var vehicle
var main: Node3D
var inside := false
var heater := true
var org := Vector3.ZERO
var root_i: Node3D
var _walls: Array = []
var _w_blockers: Dictionary
var _w_solids: Dictionary
var _w_seats: Dictionary
var _hero_layers := {}
var _old_dist := 8.0
var _env_i: Environment
var _fire: OmniLight3D
var _lamp_a: OmniLight3D
var _lamp_b: OmniLight3D
var _t := 0.0

var _mats: Dictionary = {}       # общие материалы (создаются один раз)
var _batch: Dictionary = {}      # группа -> {материал: SurfaceTool}
var _lamp_mat: StandardMaterial3D
var _stove_mat: StandardMaterial3D
var _led_g: StandardMaterial3D
var _led_a: StandardMaterial3D
var _led_r: StandardMaterial3D
var _scr_wave: StandardMaterial3D
var _scr_text: StandardMaterial3D

# ───────────────────────── материалы и текстуры ─────────────────────────

func _mk(c: Color, rough := 0.9, emit := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

func _m(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D
	match key:
		"floor": m = _mk(Color(0.40, 0.31, 0.22))
		"rubber": m = _mk(Color(0.13, 0.13, 0.14), 0.95)
		"rubber_hi": m = _mk(Color(0.19, 0.19, 0.2), 0.95)
		"wood": m = _mk(Color(0.46, 0.34, 0.22))
		"wood_dk": m = _mk(Color(0.30, 0.22, 0.15))
		"wood_lt": m = _mk(Color(0.58, 0.45, 0.30))
		"lining": m = _mk(Color(0.62, 0.58, 0.46))      # вагонка/фанера, светлая
		"lining_dk": m = _mk(Color(0.40, 0.31, 0.21))   # нижняя панель стен
		"ceil": m = _mk(Color(0.72, 0.69, 0.58))
		"insul": m = _mk(Color(0.52, 0.42, 0.24))       # торец утеплителя
		"steel": m = _mk(Color(0.52, 0.54, 0.54), 0.45, 0.0, 0.5)
		"metal_dk": m = _mk(Color(0.20, 0.22, 0.22), 0.6, 0.0, 0.3)
		"metal_gr": m = _mk(Color(0.33, 0.40, 0.34), 0.7, 0.0, 0.2)   # крашеный шкаф, зелёный
		"black": m = _mk(Color(0.07, 0.07, 0.08), 0.7)
		"mattress": m = _mk(Color(0.74, 0.69, 0.55))
		"pillow": m = _mk(Color(0.84, 0.80, 0.70))
		"blanket_g": m = _mk(Color(0.31, 0.40, 0.27))
		"blanket_r": m = _mk(Color(0.52, 0.23, 0.17))
		"blanket_o": m = _mk(Color(0.83, 0.63, 0.32))
		"cloth_g": m = _mk(Color(0.27, 0.34, 0.24))
		"cloth_b": m = _mk(Color(0.22, 0.27, 0.34))
		"cloth_o": m = _mk(Color(0.66, 0.46, 0.22))
		"fur": m = _mk(Color(0.55, 0.50, 0.42), 1.0)
		"red": m = _mk(Color(0.75, 0.18, 0.12), 0.5)
		"white": m = _mk(Color(0.88, 0.88, 0.82), 0.6)
		"canister_o": m = _mk(Color(0.62, 0.50, 0.20), 0.6, 0.0, 0.2)
		"canister_g": m = _mk(Color(0.30, 0.38, 0.24), 0.6, 0.0, 0.2)
		"crate": m = _mk(Color(0.50, 0.40, 0.27))
		"crate_g": m = _mk(Color(0.34, 0.38, 0.28))
		"paper": m = _mk(Color(0.93, 0.89, 0.74), 0.95)
		"brass": m = _mk(Color(0.78, 0.58, 0.25), 0.4, 0.0, 0.7)
		"ceramic": m = _mk(Color(0.86, 0.84, 0.76), 0.4)
		"stove": m = _mk(Color(0.24, 0.24, 0.26), 0.55, 0.0, 0.4)
		"pipe": m = _mk(Color(0.17, 0.17, 0.18), 0.6, 0.0, 0.4)
		"sky": m = _mk(Color(0.58, 0.68, 0.76), 0.3, 0.55)
		"gauge": m = _mk(Color(0.92, 0.9, 0.8), 0.5)
		"cable": m = _mk(Color(0.10, 0.10, 0.11), 0.8)
		"cable_r": m = _mk(Color(0.55, 0.14, 0.10), 0.8)
		"exit": m = _mk(Color(0.30, 0.85, 0.40), 0.5, 1.6)
		"pin": m = _mk(Color(0.85, 0.15, 0.12), 0.5)
		"lamp": m = _mk(Color(1.0, 0.88, 0.62), 0.5, 2.2)
		"stove_glow": m = _mk(Color(1.0, 0.45, 0.15), 0.5, 0.0)
		"led_g": m = _mk(Color(0.35, 0.95, 0.45), 0.5, 1.6)
		"led_a": m = _mk(Color(1.0, 0.7, 0.2), 0.5, 1.6)
		"led_r": m = _mk(Color(1.0, 0.25, 0.18), 0.5, 1.6)
		"scr_wave": m = _screen_mat(_wave_tex(), 1.2)
		"scr_text": m = _screen_mat(_text_tex(), 1.1)
		"map": m = _tex_mat(_map_tex(), 0.0)
		"frost": m = _frost_mat()
		_: m = _mk(Color(1, 0, 1))
	_mats[key] = m
	return m

func _tex_mat(img: Image, emit: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if emit > 0.0:
		m.emission_enabled = true
		m.emission_texture = m.albedo_texture
		m.emission_energy_multiplier = emit
	return m

func _screen_mat(img: Image, emit: float) -> StandardMaterial3D:
	var m := _tex_mat(img, emit)
	m.roughness = 0.3
	return m

## Морозные узоры: полупрозрачный иней от краёв стекла + ветвистые «папоротники» (чёткие, без размытия).
func _frost_mat() -> StandardMaterial3D:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.07
	for y in n:
		for x in n:
			var ed := minf(minf(float(x), float(n - 1 - x)), minf(float(y), float(n - 1 - y))) / (n * 0.5)
			var nz := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((0.62 - ed) * 1.9 + (nz - 0.5) * 0.9, 0.0, 0.8)
			# нижний край промерзает сильнее
			a = maxf(a, clampf((float(y) / n - 0.55) * 1.6, 0.0, 0.7) * (0.7 + nz * 0.5))
			img.set_pixel(x, y, Color(0.86, 0.93, 0.98, a))
	var seeds: Array = []
	for i in 9:
		seeds.append([Vector2(rng.randf_range(8, n - 8), n - 1.0), Vector2(rng.randf_range(-0.35, 0.35), -1.0)])
	for i in 5:
		seeds.append([Vector2(0.0, rng.randf_range(30, n - 6)), Vector2(1.0, rng.randf_range(-0.7, -0.1))])
		seeds.append([Vector2(n - 1.0, rng.randf_range(30, n - 6)), Vector2(-1.0, rng.randf_range(-0.7, -0.1))])
	for s in seeds:
		_frost_branch(img, rng, s[0], (s[1] as Vector2).normalized(), rng.randf_range(34, 62), 3)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.7, 0.82, 0.92)
	m.emission_energy_multiplier = 0.35
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _frost_branch(img: Image, rng: RandomNumberGenerator, p: Vector2, d: Vector2, len: float, depth: int) -> void:
	var n := img.get_width()
	var steps := int(len)
	for i in steps:
		p += d * 1.0
		var xi := int(p.x)
		var yi := int(p.y)
		if xi < 0 or yi < 0 or xi >= n or yi >= n:
			return
		img.set_pixel(xi, yi, Color(0.97, 0.99, 1.0, 0.95))
		if xi + 1 < n:
			img.set_pixel(xi + 1, yi, Color(0.95, 0.98, 1.0, 0.7))
		if depth > 0 and i % 6 == 5 and i < steps - 8:
			for sg in [-1.0, 1.0]:
				var nd := d.rotated(sg * rng.randf_range(0.7, 1.0)).normalized()
				_frost_branch(img, rng, p, nd, len * 0.34, depth - 1)
		d = d.rotated(rng.randf_range(-0.05, 0.05)).normalized()

## Экран осциллографа/метеоприбора: сетка и две синусоиды.
func _wave_tex() -> Image:
	var w := 96
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.03, 0.12, 0.08))
	for x in w:
		for y in h:
			if x % 12 == 0 or y % 16 == 0:
				img.set_pixel(x, y, Color(0.06, 0.24, 0.16))
	for x in w:
		var y1 := int(h * 0.5 + sin(x * 0.28) * h * 0.28)
		var y2 := int(h * 0.62 + sin(x * 0.11 + 1.0) * h * 0.14)
		for dy in 2:
			img.set_pixel(x, clampi(y1 + dy, 0, h - 1), Color(0.35, 1.0, 0.55))
		img.set_pixel(x, clampi(y2, 0, h - 1), Color(1.0, 0.75, 0.25))
	return img

## Экран метеомонитора: строки значений (пиксельные столбики), без шрифта.
func _text_tex() -> Image:
	var w := 96
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.04, 0.10, 0.16))
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for row in 7:
		var y := 6 + row * 8
		var x := 6
		while x < w - 10:
			var cw := rng.randi_range(2, 7)
			for xx in cw:
				for yy in 3:
					img.set_pixel(clampi(x + xx, 0, w - 1), y + yy, Color(0.45, 0.85, 1.0) if row % 3 else Color(1.0, 0.8, 0.35))
			x += cw + rng.randi_range(2, 4)
	return img

## Карта района на стене: бумага, горизонтали рельефа, речка, красный маршрут.
func _map_tex() -> Image:
	var w := 160
	var h := 112
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 52
	noise.frequency = 0.022
	noise.fractal_octaves = 3
	for y in h:
		for x in w:
			var v := noise.get_noise_2d(x, y)
			var band := absf(fmod(v * 9.0, 1.0))
			var c := Color(0.90, 0.85, 0.68)
			if band < 0.07 or band > 0.93:
				c = Color(0.55, 0.40, 0.24)
			elif v < -0.18:
				c = Color(0.80, 0.84, 0.66)
			img.set_pixel(x, y, c)
	for x in w:
		var ry := int(h * 0.58 + sin(x * 0.05) * 14.0 - x * 0.12)
		for dy in 2:
			img.set_pixel(x, clampi(ry + dy, 0, h - 1), Color(0.30, 0.52, 0.72))
	var px := 14
	var py := 90
	for i in 70:
		var nx := clampi(px + 2, 0, w - 1)
		var ny := clampi(py - int(sin(i * 0.2) * 1.6 + 1.0), 0, h - 1)
		img.set_pixel(nx, ny, Color(0.82, 0.12, 0.10))
		img.set_pixel(nx, clampi(ny + 1, 0, h - 1), Color(0.82, 0.12, 0.10))
		px = nx
		py = ny
	for x in w:
		img.set_pixel(x, 0, Color(0.30, 0.2, 0.12))
		img.set_pixel(x, h - 1, Color(0.30, 0.2, 0.12))
	for y in h:
		img.set_pixel(0, y, Color(0.30, 0.2, 0.12))
		img.set_pixel(w - 1, y, Color(0.30, 0.2, 0.12))
	return img

# ───────────────────────── сборка геометрии (слияние) ─────────────────────────

func _tf(pos: Vector3, rot_deg := Vector3.ZERO) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	return Transform3D(b, pos)

func _put(g: String, mesh: Mesh, xf: Transform3D, mk: String) -> void:
	_m(mk)
	var d: Dictionary = _batch[g]
	var st: SurfaceTool = d.get(mk)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		d[mk] = st
	st.append_from(mesh, 0, xf)

func _bx(g: String, pos: Vector3, size: Vector3, mk: String, rot := Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	_put(g, bm, _tf(pos, rot), mk)

## Цилиндр (ось Y; поворотом rot_deg — по X/Z).
func _cy(g: String, pos: Vector3, r: float, h: float, mk: String, rot := Vector3.ZERO, seg := 12) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	_put(g, cm, _tf(pos, rot), mk)

func _cap(g: String, pos: Vector3, r: float, h: float, mk: String, rot := Vector3.ZERO) -> void:
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = maxf(h, r * 2.0)
	cm.radial_segments = 10
	cm.rings = 4
	_put(g, cm, _tf(pos, rot), mk)

## Приплюснутый эллипсоид (подушка, шапка, шарик).
func _sp(g: String, pos: Vector3, radii: Vector3, mk: String, rot := Vector3.ZERO) -> void:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 12
	sm.rings = 6
	var xf := _tf(pos, rot)
	xf.basis = xf.basis * Basis.from_scale(radii * 2.0)
	_put(g, sm, xf, mk)

func _quad(g: String, pos: Vector3, size: Vector2, mk: String, rot := Vector3.ZERO) -> void:
	var qm := QuadMesh.new()
	qm.size = size
	_put(g, qm, _tf(pos, rot), mk)

## Скруглённый брусок: бокс + капсулы по рёбрам (мягкие подушки/матрасы, ящики с закруглением).
func _rbox(g: String, pos: Vector3, size: Vector3, r: float, mk: String) -> void:
	_bx(g, pos, Vector3(size.x, size.y - r * 2.0, size.z), mk)
	_bx(g, pos, Vector3(size.x - r * 2.0, size.y, size.z), mk)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_cy(g, pos + Vector3(sx * (size.x * 0.5 - r), sy * (size.y * 0.5 - r), 0), r, size.z, mk, Vector3(90, 0, 0), 8)

func _grp(name: String, nrm := Vector3.ZERO, dist := 0.0) -> void:
	_batch[name] = {"__nrm": nrm, "__dist": dist}

func _flush(parent: Node3D) -> void:
	for gname in _batch:
		var d: Dictionary = _batch[gname]
		var gn := Node3D.new()
		gn.name = gname
		parent.add_child(gn)
		var nrm: Vector3 = d["__nrm"]
		if nrm != Vector3.ZERO:
			gn.set_meta("nrm", nrm)
			gn.set_meta("dist", float(d["__dist"]))
			_walls.append(gn)
		for mk in d:
			if mk is String and (mk as String).begins_with("__"):
				continue
			var st: SurfaceTool = d[mk]
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = _mats[mk]
			mi.name = mk
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gn.add_child(mi)
	_batch.clear()

# ───────────────────────── салон ─────────────────────────

## Геометрия салона (местные координаты, пол на y=0, дверь в +Z).
func _build_room() -> Node3D:
	var r := Node3D.new()
	_walls.clear()
	_batch.clear()
	# общая видимость: «room» всегда, остальные группы прячутся, когда камера за их плоскостью
	_grp("room")
	_grp("w_back", Vector3(0, 0, -1), IZ)
	_grp("w_door", Vector3(0, 0, 1), IZ)
	_grp("w_left", Vector3(-1, 0, 0), IX)
	_grp("w_right", Vector3(1, 0, 0), IX)
	_grp("ceil", Vector3(0, 1, 0), H)
	for k in ["lamp", "led_g", "led_a", "led_r", "stove_glow", "scr_wave", "scr_text", "map", "frost"]:
		_m(k)
	_lamp_mat = _m("lamp")
	_stove_mat = _m("stove_glow")
	_led_g = _m("led_g")
	_led_a = _m("led_a")
	_led_r = _m("led_r")
	_scr_wave = _m("scr_wave")
	_scr_text = _m("scr_text")

	_build_shell()
	_build_floor()
	_build_bunks()
	_build_table()
	_build_equipment()
	_build_storage()
	_build_heater()
	_build_ceiling()
	_flush(r)

	# свет: два тёплых плафона и отопитель (без теней, дёшево для мобильного рендера)
	_lamp_a = OmniLight3D.new()
	_lamp_a.name = "room_light"
	_lamp_a.position = Vector3(0, H - 0.25, -1.2)
	_lamp_a.light_color = Color(1.0, 0.82, 0.58)
	_lamp_a.omni_range = 5.0
	_lamp_a.light_energy = 0.9
	r.add_child(_lamp_a)
	_lamp_b = OmniLight3D.new()
	_lamp_b.name = "room_light_b"
	_lamp_b.position = Vector3(0, H - 0.25, 1.3)
	_lamp_b.light_color = Color(1.0, 0.84, 0.62)
	_lamp_b.omni_range = 5.0
	_lamp_b.light_energy = 0.8
	r.add_child(_lamp_b)
	_fire = OmniLight3D.new()
	_fire.position = Vector3(HEATER_POS.x + 0.35, 0.5, HEATER_POS.y)
	_fire.light_color = Color(1.0, 0.55, 0.25)
	_fire.omni_range = 3.2
	_fire.light_energy = 0.0
	r.add_child(_fire)
	return r

## Стены с каркасом и обшивкой, потолок, дверь, окна с инеем.
func _build_shell() -> void:
	var L := IZ * 2.0 + 0.2
	# боковые стены: утеплитель (торец), нижняя тёмная панель, верхняя вагонка, рёбра каркаса, пояса
	for sx in [-1.0, 1.0]:
		var g := "w_left" if sx < 0.0 else "w_right"
		_bx(g, Vector3(sx * (IX + 0.09), H * 0.5, 0), Vector3(0.18, H, L), "insul")
		_bx(g, Vector3(sx * (IX + 0.02), H * 0.5, 0), Vector3(0.04, H, L), "lining")
		_bx(g, Vector3(sx * (IX - 0.015), 0.5, 0), Vector3(0.03, 1.0, IZ * 2.0), "lining_dk")
		for i in 9:
			var z := -IZ + 0.05 + i * (IZ * 2.0 - 0.1) / 8.0
			_bx(g, Vector3(sx * (IX - 0.035), H * 0.5, z), Vector3(0.07, H, 0.07), "wood_dk")
		for y in [1.0, H - 0.1]:
			_bx(g, Vector3(sx * (IX - 0.03), y, 0), Vector3(0.06, 0.07, IZ * 2.0), "wood")
	# задняя стена
	_bx("w_back", Vector3(0, H * 0.5, -IZ - 0.09), Vector3(IX * 2 + 0.2, H, 0.18), "insul")
	_bx("w_back", Vector3(0, H * 0.5, -IZ - 0.02), Vector3(IX * 2 + 0.2, H, 0.04), "lining")
	_bx("w_back", Vector3(0, 0.5, -IZ + 0.015), Vector3(IX * 2, 1.0, 0.03), "lining_dk")
	for i in 6:
		_bx("w_back", Vector3(-IX + 0.05 + i * (IX * 2 - 0.1) / 5.0, H * 0.5, -IZ + 0.035), Vector3(0.07, H, 0.07), "wood_dk")
	for y in [1.0, H - 0.1]:
		_bx("w_back", Vector3(0, y, -IZ + 0.03), Vector3(IX * 2, 0.07, 0.06), "wood")
	# дверная стена (+Z): та же обшивка, дверь по центру
	_bx("w_door", Vector3(0, H * 0.5, IZ + 0.09), Vector3(IX * 2 + 0.2, H, 0.18), "insul")
	_bx("w_door", Vector3(0, H * 0.5, IZ + 0.02), Vector3(IX * 2 + 0.2, H, 0.04), "lining")
	_bx("w_door", Vector3(0, 0.5, IZ - 0.015), Vector3(IX * 2, 1.0, 0.03), "lining_dk")
	for sx in [-1.0, 1.0]:
		for i in 2:
			_bx("w_door", Vector3(sx * (IX - 0.05 - i * 0.28), H * 0.5, IZ - 0.035), Vector3(0.07, H, 0.07), "wood_dk")
	_bx("w_door", Vector3(0, H - 0.05, IZ - 0.03), Vector3(IX * 2, 0.1, 0.06), "wood")
	_build_door()
	# окна с инеем: слева три, справа одно
	for wz in [-0.4, 0.75]:
		_window("w_left", -1.0, wz, 1.5)
	_window("w_right", 1.0, 0.1, 1.5)
	_window("w_right", 1.0, 1.55, 1.55)
	# потолок: плиты, видны только если камера ниже потолка (иначе прячется)
	_bx("ceil", Vector3(0, H + 0.04, 0), Vector3(IX * 2 + 0.2, 0.08, L), "ceil")
	for i in 7:
		_bx("ceil", Vector3(0, H - 0.01, -IZ + 0.3 + i * (IZ * 2 - 0.6) / 6.0), Vector3(IX * 2, 0.025, 0.06), "wood")

func _window(g: String, sx: float, wz: float, wy: float) -> void:
	var w := 0.66
	var h := 0.5
	var fx := sx * (IX - 0.06)
	# рама и подоконник
	_bx(g, Vector3(fx, wy + h * 0.5 + 0.03, wz), Vector3(0.05, 0.06, w + 0.12), "wood_dk")
	_bx(g, Vector3(fx, wy - h * 0.5 - 0.03, wz), Vector3(0.05, 0.06, w + 0.12), "wood_dk")
	for dz in [-1.0, 1.0]:
		_bx(g, Vector3(fx, wy, wz + dz * (w * 0.5 + 0.03)), Vector3(0.05, h, 0.06), "wood_dk")
	_bx(g, Vector3(fx - sx * 0.05, wy - h * 0.5 - 0.07, wz), Vector3(0.16, 0.035, w + 0.16), "wood")
	_bx(g, Vector3(fx, wy, wz), Vector3(0.04, 0.03, w), "wood_dk")          # горизонтальный импост
	# стекло (небо) и иней: квад, нормаль в салон
	var ry := 90.0 if sx < 0.0 else -90.0
	_quad(g, Vector3(sx * (IX - 0.045), wy, wz), Vector2(w, h), "sky", Vector3(0, ry, 0))
	_quad(g, Vector3(sx * (IX - 0.05), wy, wz), Vector2(w, h), "frost", Vector3(0, ry, 0))

func _build_door() -> void:
	var g := "w_door"
	var z := IZ - 0.07
	_bx(g, Vector3(0, 1.0, z), Vector3(0.9, 2.0, 0.07), "metal_gr")           # полотно
	_bx(g, Vector3(0, 1.0, z - 0.02), Vector3(0.74, 1.84, 0.03), "metal_gr")    # филёнка
	for sx in [-1.0, 1.0]:
		_bx(g, Vector3(sx * 0.49, 1.05, z + 0.01), Vector3(0.08, 2.1, 0.09), "wood_dk")   # косяки
	_bx(g, Vector3(0, 2.07, z + 0.01), Vector3(1.06, 0.08, 0.09), "wood_dk")
	_bx(g, Vector3(0, 0.02, z + 0.01), Vector3(1.0, 0.04, 0.09), "metal_dk")          # порог
	_bx(g, Vector3(0, 0.55, z - 0.045), Vector3(0.7, 0.02, 0.01), "metal_dk")
	_bx(g, Vector3(0, 1.45, z - 0.045), Vector3(0.7, 0.02, 0.01), "metal_dk")
	# окошко в двери с инеем
	_quad(g, Vector3(0, 1.62, z - 0.04), Vector2(0.3, 0.22), "sky", Vector3(0, 180, 0))
	_quad(g, Vector3(0, 1.62, z - 0.045), Vector2(0.3, 0.22), "frost", Vector3(0, 180, 0))
	# ручка-рычаг и петли
	_cy(g, Vector3(0.28, 1.0, z - 0.07), 0.03, 0.05, "steel", Vector3(90, 0, 0), 10)
	_cap(g, Vector3(0.2, 1.0, z - 0.1), 0.018, 0.22, "steel", Vector3(0, 0, 90))
	for yy in [0.35, 1.0, 1.65]:
		_cy(g, Vector3(-0.46, yy, z - 0.04), 0.022, 0.14, "metal_dk", Vector3.ZERO, 8)
	# уплотнитель по периметру и табличка «ВЫХОД»
	_bx(g, Vector3(0, 1.0, z - 0.04), Vector3(0.82, 1.92, 0.012), "rubber")
	_bx(g, Vector3(0, 1.0, z - 0.046), Vector3(0.74, 1.84, 0.012), "metal_gr")
	_bx(g, Vector3(0, 2.2, z - 0.04), Vector3(0.34, 0.1, 0.03), "exit")

func _build_floor() -> void:
	var g := "room"
	_bx(g, Vector3(0, -0.08, 0), Vector3(IX * 2 + 0.2, 0.16, IZ * 2 + 0.2), "floor")   # настил
	# доски настила, видимые вокруг коврика
	for i in 11:
		_bx(g, Vector3(0, 0.004, -IZ + 0.25 + i * (IZ * 2 - 0.5) / 10.0), Vector3(IX * 2, 0.008, 0.012), "wood_dk")
	# резиновый коврик с рифлением по центру прохода
	_bx(g, Vector3(0, 0.012, 0.35), Vector3(0.78, 0.024, 4.0), "rubber")
	for i in 19:
		_bx(g, Vector3(0, 0.026, -1.5 + i * 0.2), Vector3(0.7, 0.012, 0.045), "rubber_hi")
	# плинтус по периметру
	for sx in [-1.0, 1.0]:
		_bx(g, Vector3(sx * (IX - 0.02), 0.05, 0), Vector3(0.04, 0.1, IZ * 2), "wood_dk")
	# люк в полу с ручкой-кольцом и петлями
	_bx(g, Vector3(-0.22, 0.02, -0.2), Vector3(0.6, 0.03, 0.6), "wood_dk")
	_bx(g, Vector3(-0.22, 0.04, -0.2), Vector3(0.54, 0.015, 0.54), "wood")
	_bx(g, Vector3(-0.22, 0.05, -0.2), Vector3(0.015, 0.012, 0.5), "wood_dk")
	_cy(g, Vector3(-0.22, 0.055, -0.04), 0.06, 0.012, "steel", Vector3.ZERO, 12)
	_cy(g, Vector3(-0.22, 0.064, -0.04), 0.03, 0.012, "metal_dk", Vector3.ZERO, 12)
	for dz in [-0.38, 0.0]:
		_bx(g, Vector3(-0.22, 0.045, -0.2 + dz - 0.0), Vector3(0.1, 0.012, 0.02), "metal_dk")

func _build_bunks() -> void:
	var g := "room"
	var bx := 0.84
	var bz := -1.5
	var bw := 0.9
	var bl := 2.1
	# стойки каркаса
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_bx(g, Vector3(bx + sx * (bw * 0.5 - 0.03), 0.9, bz + sz * (bl * 0.5 - 0.03)), Vector3(0.06, 1.8, 0.06), "wood_dk")
	for y in [0.40, 1.28]:
		# рама и доски лежака
		for sz in [-1.0, 1.0]:
			_bx(g, Vector3(bx, y, bz + sz * (bl * 0.5 - 0.03)), Vector3(bw, 0.1, 0.05), "wood")
		for sx in [-1.0, 1.0]:
			_bx(g, Vector3(bx + sx * (bw * 0.5 - 0.025), y, bz), Vector3(0.05, 0.1, bl), "wood")
		for i in 7:
			_bx(g, Vector3(bx, y + 0.045, bz - bl * 0.5 + 0.15 + i * (bl - 0.3) / 6.0), Vector3(bw - 0.08, 0.02, 0.2), "wood_lt")
		# матрас (скруглённый) и подушка у изголовья
		_rbox(g, Vector3(bx, y + 0.12, bz + 0.02), Vector3(bw - 0.1, 0.12, bl - 0.12), 0.05, "mattress")
		_sp(g, Vector3(bx, y + 0.22, bz - bl * 0.5 + 0.3), Vector3(0.3, 0.07, 0.19), "pillow")
	# одеяла: нижнее — развёрнутое, верхнее — скатанное валиком
	_rbox(g, Vector3(bx, 0.53, bz + 0.5), Vector3(bw - 0.14, 0.06, 1.1), 0.025, "blanket_g")
	_cap(g, Vector3(bx, 0.56, bz + 0.0), 0.035, bw - 0.2, "blanket_r", Vector3(0, 0, 90))
	_cap(g, Vector3(bx, 1.46, bz + 0.78), 0.075, bw - 0.2, "blanket_o", Vector3(0, 0, 90))
	_rbox(g, Vector3(bx - 0.02, 1.42, bz - 0.2), Vector3(bw - 0.2, 0.05, 0.9), 0.02, "blanket_r")
	# спальник рулоном в ногах нижней полки
	_cap(g, Vector3(bx - 0.18, 0.56, bz + 0.88), 0.09, 0.5, "cloth_g", Vector3(90, 0, 0))
	# бортик верхнего яруса и лесенка у прохода
	_bx(g, Vector3(bx - bw * 0.5 + 0.03, 1.55, bz - 0.2), Vector3(0.03, 0.2, 1.4), "wood")
	for sz in [0.0, 1.0]:
		_bx(g, Vector3(bx - bw * 0.5 - 0.02, 0.7, bz + bl * 0.5 + 0.02 - sz * 0.0), Vector3(0.04, 1.4, 0.04), "wood_dk")
	_bx(g, Vector3(bx - bw * 0.5 - 0.02, 0.7, bz + bl * 0.5 - 0.3), Vector3(0.04, 1.4, 0.04), "wood_dk")
	for i in 4:
		_cy(g, Vector3(bx - bw * 0.5 - 0.02, 0.38 + i * 0.3, bz + bl * 0.5 - 0.15), 0.02, 0.3, "wood_lt", Vector3(90, 0, 0), 8)
	# полочка и лампа-ночник над изголовьем верхней койки
	_bx(g, Vector3(bx + 0.1, 1.82, bz - bl * 0.5 + 0.2), Vector3(0.6, 0.03, 0.3), "wood")
	_cy(g, Vector3(bx + 0.2, 1.9, bz - bl * 0.5 + 0.2), 0.05, 0.12, "canister_o", Vector3.ZERO, 8)
	_sp(g, Vector3(bx - 0.05, 1.9, bz - bl * 0.5 + 0.2), Vector3(0.07, 0.07, 0.07), "pillow")

func _build_table() -> void:
	var g := "room"
	var tx := -0.86
	var tz := -0.3
	# столешница на кронштейне у стены и одной ножке
	_bx(g, Vector3(tx, 0.76, tz), Vector3(0.7, 0.05, 1.4), "wood_lt")
	_bx(g, Vector3(tx, 0.725, tz), Vector3(0.66, 0.03, 1.36), "wood_dk")
	for sz in [-1.0, 1.0]:
		_bx(g, Vector3(-IX + 0.05, 0.6, tz + sz * 0.5), Vector3(0.04, 0.3, 0.05), "metal_dk", Vector3(0, 0, 0))
	for sz in [-1.0, 1.0]:
		_cy(g, Vector3(tx + 0.3, 0.37, tz + sz * 0.62), 0.03, 0.72, "steel", Vector3.ZERO, 8)
		_cy(g, Vector3(tx + 0.3, 0.01, tz + sz * 0.62), 0.07, 0.02, "metal_dk", Vector3.ZERO, 10)
		_cy(g, Vector3(tx - 0.3, 0.37, tz + sz * 0.62), 0.03, 0.72, "steel", Vector3.ZERO, 8)
		_cy(g, Vector3(tx - 0.3, 0.01, tz + sz * 0.62), 0.07, 0.02, "metal_dk", Vector3.ZERO, 10)
	# лавка вдоль стола и тумба-сундук под ней
	_rbox(g, Vector3(-0.38, 0.44, tz), Vector3(0.34, 0.07, 1.4), 0.03, "cloth_o")
	for sz in [-1.0, 1.0]:
		_bx(g, Vector3(-0.38, 0.2, tz + sz * 0.62), Vector3(0.28, 0.4, 0.06), "wood_dk")
	_bx(g, Vector3(-0.38, 0.12, tz), Vector3(0.04, 0.04, 1.2), "wood_dk")
	# на столе: кружки, миска, консерва, керосиновая лампа, книжка, карандаши
	for i in 2:
		_cy(g, Vector3(tx - 0.12 + i * 0.1, 0.838, tz - 0.5 + i * 0.22), 0.04, 0.09, "ceramic", Vector3.ZERO, 10)
	_cy(g, Vector3(tx - 0.12, 0.8, tz + 0.2), 0.12, 0.05, "steel", Vector3.ZERO, 14)
	_cy(g, Vector3(tx - 0.12, 0.83, tz + 0.2), 0.1, 0.02, "canister_o", Vector3.ZERO, 14)
	_cy(g, Vector3(tx + 0.1, 0.82, tz + 0.5), 0.04, 0.06, "red", Vector3.ZERO, 10)
	_cy(g, Vector3(tx + 0.1, 0.9, tz - 0.35), 0.045, 0.18, "brass", Vector3.ZERO, 10)
	_cy(g, Vector3(tx + 0.1, 0.8, tz - 0.35), 0.07, 0.02, "metal_dk", Vector3.ZERO, 10)
	_rbox(g, Vector3(tx - 0.05, 0.795, tz + 0.55), Vector3(0.2, 0.035, 0.15), 0.01, "cloth_b")
	_bx(g, Vector3(tx - 0.05, 0.816, tz + 0.55), Vector3(0.18, 0.012, 0.13), "paper")
	_cap(g, Vector3(tx + 0.0, 0.8, tz - 0.05), 0.012, 0.14, "wood_lt", Vector3(0, 0, 90))
	# карта на стене над столом
	_quad("w_left", Vector3(-IX + 0.045, 1.55, -1.45), Vector2(0.78, 0.55), "map", Vector3(0, 90, 0))
	_bx("w_left", Vector3(-IX + 0.035, 1.55, -1.45), Vector3(0.02, 0.6, 0.84), "wood_dk")
	for p in [Vector3(-IX + 0.06, 1.6, -1.6), Vector3(-IX + 0.06, 1.47, -1.3)]:
		_sp("w_left", p, Vector3(0.015, 0.015, 0.015), "pin")
	# календарь
	_bx("w_left", Vector3(-IX + 0.04, 1.85, -0.9), Vector3(0.01, 0.2, 0.15), "paper")
	_bx("w_left", Vector3(-IX + 0.045, 1.95, -0.9), Vector3(0.01, 0.04, 0.15), "red")

func _device(g: String, p: Vector3, size: Vector3, mk: String, leds := 0) -> void:
	_bx(g, p, size, mk)
	for i in leds:
		_bx(g, Vector3(p.x - size.x * 0.5 + 0.06 + i * 0.05, p.y + size.y * 0.5 - 0.035, p.z + size.z * 0.5 + 0.004), Vector3(0.02, 0.02, 0.01), "led_g" if i % 3 != 1 else ("led_a" if i % 2 == 0 else "led_r"))

## Рабочее место метеоролога: тумба, рация, мониторы, приборы, полки, кабели.
func _build_equipment() -> void:
	var g := "w_back"
	var wz := -IZ + 0.02
	# рабочий стол-тумба вдоль задней стены
	_bx(g, Vector3(-0.22, 0.45, wz + 0.22), Vector3(1.04, 0.9, 0.42), "metal_gr")
	_bx(g, Vector3(-0.22, 0.915, wz + 0.22), Vector3(1.1, 0.04, 0.48), "wood_lt")
	for i in 2:
		_bx(g, Vector3(-0.47 + i * 0.5, 0.62, wz + 0.435), Vector3(0.44, 0.34, 0.01), "metal_dk")
		_cy(g, Vector3(-0.47 + i * 0.5, 0.62, wz + 0.45), 0.012, 0.1, "steel", Vector3(0, 0, 90), 8)
		_bx(g, Vector3(-0.47 + i * 0.5, 0.25, wz + 0.435), Vector3(0.44, 0.4, 0.01), "metal_dk")
		_cy(g, Vector3(-0.47 + i * 0.5, 0.3, wz + 0.45), 0.012, 0.1, "steel", Vector3(0, 0, 90), 8)
	# рация: корпус, шкала, ручки, телескопическая антенна, тангента на шнуре
	_bx(g, Vector3(-0.58, 1.01, wz + 0.25), Vector3(0.36, 0.13, 0.26), "metal_dk")
	_bx(g, Vector3(-0.58, 1.03, wz + 0.381), Vector3(0.22, 0.05, 0.01), "led_a")
	for i in 3:
		_cy(g, Vector3(-0.7 + i * 0.07, 1.01, wz + 0.385), 0.018, 0.02, "steel", Vector3(90, 0, 0), 8)
	_cy(g, Vector3(-0.46, 1.01, wz + 0.385), 0.025, 0.02, "steel", Vector3(90, 0, 0), 8)
	_cy(g, Vector3(-0.7, 1.45, wz + 0.1), 0.006, 0.8, "steel", Vector3(0, 0, 4), 6)
	_cap(g, Vector3(-0.3, 0.97, wz + 0.4), 0.025, 0.12, "black", Vector3(80, 0, 20))
	# монитор метеоданных и осциллограф
	_bx(g, Vector3(-0.1, 1.19, wz + 0.2), Vector3(0.4, 0.3, 0.12), "black")
	_quad(g, Vector3(-0.1, 1.19, wz + 0.262), Vector2(0.34, 0.24), "scr_text")
	_cy(g, Vector3(-0.1, 0.98, wz + 0.2), 0.02, 0.07, "metal_dk", Vector3.ZERO, 8)
	_bx(g, Vector3(-0.1, 0.945, wz + 0.2), Vector3(0.2, 0.02, 0.14), "metal_dk")
	_bx(g, Vector3(0.18, 1.07, wz + 0.2), Vector3(0.28, 0.25, 0.3), "metal_dk")
	_quad(g, Vector3(0.18, 1.1, wz + 0.352), Vector2(0.19, 0.14), "scr_wave")
	for i in 3:
		_cy(g, Vector3(0.1 + i * 0.07, 0.99, wz + 0.352), 0.015, 0.02, "steel", Vector3(90, 0, 0), 8)
	_device(g, Vector3(-0.58, 1.145, wz + 0.25), Vector3(0.3, 0.09, 0.2), "metal_gr", 5)
	# верхняя стойка: полка с приборами (круглые манометры, барометр, термометр, метеощиток-блок)
	_bx(g, Vector3(-0.22, 1.62, wz + 0.2), Vector3(1.1, 0.035, 0.34), "wood")
	for sx in [-1.0, 1.0]:
		_bx(g, Vector3(-0.22 + sx * 0.5, 1.55, wz + 0.1), Vector3(0.04, 0.16, 0.14), "wood_dk")
	for i in 3:
		var px := -0.55 + i * 0.22
		_cy(g, Vector3(px, 1.8, wz + 0.05), 0.09, 0.05, "brass", Vector3(90, 0, 0), 14)
		_cy(g, Vector3(px, 1.8, wz + 0.08), 0.072, 0.012, "gauge", Vector3(90, 0, 0), 14)
		_cap(g, Vector3(px + 0.02, 1.81, wz + 0.09), 0.006, 0.1, "black", Vector3(0, 0, 40 + i * 30))
	_device(g, Vector3(0.12, 1.77, wz + 0.1), Vector3(0.3, 0.2, 0.12), "metal_dk", 5)
	_cy(g, Vector3(0.12, 1.78, wz + 0.165), 0.055, 0.02, "gauge", Vector3(90, 0, 0), 12)
	_cap(g, Vector3(-0.22, 1.72, wz + 0.2), 0.04, 0.22, "red", Vector3(0, 0, 90))
	# журнал, коробка с лентами, пара книг
	_bx(g, Vector3(-0.35, 1.67, wz + 0.2), Vector3(0.22, 0.04, 0.16), "cloth_b")
	_bx(g, Vector3(-0.35, 1.705, wz + 0.2), Vector3(0.2, 0.03, 0.14), "paper")
	_bx(g, Vector3(-0.05, 1.68, wz + 0.22), Vector3(0.14, 0.06, 0.2), "cloth_g")
	# кабельные жгуты по стене к потолку и аварийная кнопка
	for i in 3:
		_cy(g, Vector3(-0.8 + i * 0.03, 1.5, wz + 0.04), 0.012, 1.0, "cable" if i != 1 else "cable_r", Vector3.ZERO, 6)
	_bx(g, Vector3(0.55, 1.3, wz + 0.03), Vector3(0.12, 0.16, 0.05), "metal_dk")
	_cy(g, Vector3(0.55, 1.3, wz + 0.07), 0.03, 0.03, "red", Vector3(90, 0, 0), 10)
	_bx(g, Vector3(0.52, 1.6, wz + 0.03), Vector3(0.05, 0.05, 0.02), "led_r")
	# шкаф-локер у левой стены (тёплая одежда, запас)
	var l := "w_left"
	var lx := -IX + 0.27
	_bx(l, Vector3(lx, 0.95, -2.2), Vector3(0.5, 1.9, 0.78), "metal_gr")
	for i in 2:
		_bx(l, Vector3(lx + 0.255, 1.05, -2.2 + (i - 0.5) * 0.37), Vector3(0.01, 1.7, 0.36), "metal_dk")
		_cy(l, Vector3(lx + 0.27, 1.0, -2.2 + (i - 0.5) * 0.37 + (0.12 if i == 0 else -0.12)), 0.012, 0.14, "steel", Vector3.ZERO, 8)
	for i in 3:
		_bx(l, Vector3(lx + 0.255, 1.7 + i * 0.0, -2.2), Vector3(0.012, 0.02, 0.5 - i * 0.0), "metal_dk")
	_bx(l, Vector3(lx, 1.93, -2.2), Vector3(0.52, 0.04, 0.8), "metal_dk")

## Ящики, канистры, вешалка с одеждой, аптечка, огнетушитель, бочонок.
func _build_storage() -> void:
	var g := "room"
	var r := "w_right"
	# ящики и канистры вдоль правой стены у двери
	_bx(g, Vector3(IX - 0.3, 0.2, 0.45), Vector3(0.52, 0.4, 0.7), "crate")
	for i in 3:
		_bx(g, Vector3(IX - 0.3, 0.12 + i * 0.12, 0.45 - 0.355), Vector3(0.52, 0.02, 0.012), "wood_dk")
	_bx(g, Vector3(IX - 0.3, 0.19, 0.45), Vector3(0.55, 0.03, 0.74), "wood_dk")
	_bx(g, Vector3(IX - 0.32, 0.55, 0.5), Vector3(0.42, 0.3, 0.5), "crate_g")
	_bx(g, Vector3(IX - 0.32, 0.72, 0.5), Vector3(0.44, 0.03, 0.52), "metal_dk")
	_cap(g, Vector3(IX - 0.33, 0.52, 0.5), 0.02, 0.3, "steel", Vector3(0, 0, 90))
	_rbox(g, Vector3(IX - 0.3, 0.85, 0.45), Vector3(0.3, 0.2, 0.34), 0.03, "cloth_o")  # узел с вещами
	# канистры (две оранжевые и зелёная) со складкой и горловиной
	for i in 3:
		var cz := 1.1 + i * 0.3
		var mk := "canister_o" if i != 1 else "canister_g"
		_rbox(g, Vector3(IX - 0.22, 0.27, cz), Vector3(0.22, 0.5, 0.26), 0.035, mk)
		_cy(g, Vector3(IX - 0.22, 0.55, cz + 0.05), 0.03, 0.06, "metal_dk", Vector3.ZERO, 8)
		_bx(g, Vector3(IX - 0.22, 0.52, cz - 0.07), Vector3(0.12, 0.04, 0.05), "metal_dk")
	# бочонок с водой и кружкой на цепочке у двери слева от крепления
	_cy(g, Vector3(0.9, 0.3, 2.15), 0.2, 0.6, "wood_dk", Vector3.ZERO, 14)
	for y in [0.15, 0.45]:
		_cy(g, Vector3(0.9, y, 2.15), 0.205, 0.03, "steel", Vector3.ZERO, 14)
	_cy(g, Vector3(0.9, 0.62, 2.15), 0.17, 0.02, "steel", Vector3.ZERO, 14)
	# вешалка с одеждой на правой стене (куртки: капсулы-тело и рукава, шапка, шарф)
	_bx(r, Vector3(IX - 0.06, 1.85, 1.35), Vector3(0.04, 0.05, 1.0), "wood_dk")
	for i in 4:
		_cy(r, Vector3(IX - 0.1, 1.82, 0.95 + i * 0.27), 0.012, 0.1, "steel", Vector3(0, 0, 90), 6)
	var coats := ["cloth_g", "cloth_o", "cloth_b", "fur"]
	for i in 4:
		var cz2 := 0.95 + i * 0.27
		var mk2: String = coats[i]
		_cap(r, Vector3(IX - 0.17, 1.38, cz2), 0.1, 0.8, mk2, Vector3.ZERO)
		_cap(r, Vector3(IX - 0.17, 1.42, cz2 - 0.1), 0.04, 0.55, mk2, Vector3(0, 0, 4))
		_cap(r, Vector3(IX - 0.17, 1.42, cz2 + 0.1), 0.04, 0.55, mk2, Vector3(0, 0, -4))
	_sp(r, Vector3(IX - 0.17, 1.84, 0.95 + 0.27), Vector3(0.1, 0.07, 0.1), "fur")      # ушанка
	_cap(r, Vector3(IX - 0.14, 1.65, 0.95 + 0.54), 0.03, 0.4, "blanket_r", Vector3(0, 0, 0))   # шарф
	# аптечка и огнетушитель у двери
	_bx(r, Vector3(IX - 0.06, 1.5, 2.1), Vector3(0.1, 0.24, 0.3), "white")
	_bx(r, Vector3(IX - 0.115, 1.5, 2.1), Vector3(0.01, 0.16, 0.05), "red")
	_bx(r, Vector3(IX - 0.115, 1.5, 2.1), Vector3(0.01, 0.05, 0.16), "red")
	_cy(r, Vector3(IX - 0.09, 1.36, 2.1), 0.013, 0.05, "steel", Vector3(0, 0, 90), 6)
	_cy(r, Vector3(IX - 0.11, 1.0, 2.2), 0.075, 0.45, "red", Vector3.ZERO, 14)
	_sp(r, Vector3(IX - 0.11, 1.225, 2.2), Vector3(0.075, 0.05, 0.075), "red")
	_cy(r, Vector3(IX - 0.11, 1.3, 2.2), 0.02, 0.06, "steel", Vector3.ZERO, 8)
	_cap(r, Vector3(IX - 0.17, 1.2, 2.2), 0.012, 0.3, "black", Vector3(30, 0, 0))
	_cy(r, Vector3(IX - 0.07, 1.12, 2.2), 0.09, 0.03, "metal_dk", Vector3.ZERO, 12)
	_cy(r, Vector3(IX - 0.07, 0.86, 2.2), 0.09, 0.03, "metal_dk", Vector3.ZERO, 12)
	_bx(r, Vector3(IX - 0.04, 1.0, 2.2), Vector3(0.03, 0.4, 0.04), "metal_dk")
	# запасной ящик с инструментом под нарами и лопата-ледоруб у стены
	_bx(g, Vector3(0.9, 0.12, -0.2), Vector3(0.5, 0.2, 0.34), "crate_g")
	_bx(g, Vector3(0.9, 0.235, -0.2), Vector3(0.52, 0.03, 0.36), "metal_dk")
	_cap(r, Vector3(IX - 0.1, 1.05, -0.18), 0.015, 1.4, "wood_lt", Vector3(0, 0, 0))
	_bx(r, Vector3(IX - 0.1, 0.38, -0.18), Vector3(0.05, 0.18, 0.04), "steel")

func _build_heater() -> void:
	var g := "room"
	var hx := HEATER_POS.x
	var hz := HEATER_POS.y
	# основание-подставка и корпус
	_bx(g, Vector3(hx, 0.06, hz), Vector3(0.5, 0.12, 0.44), "metal_dk")
	_bx(g, Vector3(hx, 0.44, hz), Vector3(0.38, 0.64, 0.34), "stove")
	_bx(g, Vector3(hx, 0.78, hz), Vector3(0.42, 0.04, 0.38), "metal_dk")
	for sz in [-1.0, 1.0]:
		_bx(g, Vector3(hx, 0.44, hz + sz * 0.172), Vector3(0.4, 0.04, 0.012), "metal_dk")
	# окошко с огнём: материал светится только при включённом отопителе
	_bx(g, Vector3(hx + 0.195, 0.5, hz), Vector3(0.012, 0.2, 0.18), "stove_glow")
	for i in 4:
		_bx(g, Vector3(hx + 0.2, 0.5, hz - 0.07 + i * 0.047), Vector3(0.012, 0.2, 0.012), "black")
	# решётка конвектора, ручка, лючок
	for i in 5:
		_bx(g, Vector3(hx + 0.195, 0.22 + i * 0.022, hz), Vector3(0.012, 0.01, 0.26), "black")
	_cy(g, Vector3(hx + 0.21, 0.66, hz + 0.1), 0.025, 0.03, "brass", Vector3(0, 0, 90), 10)
	_cy(g, Vector3(hx + 0.21, 0.66, hz - 0.1), 0.02, 0.03, "steel", Vector3(0, 0, 90), 10)
	# труба с хомутами до потолка и выход наружу через патрубок
	_cy(g, Vector3(hx, 1.55, hz), 0.045, 1.5, "pipe", Vector3.ZERO, 10)
	for y in [1.0, 1.5, 2.0]:
		_cy(g, Vector3(hx, y, hz), 0.058, 0.04, "steel", Vector3.ZERO, 10)
	_cy(g, Vector3(hx, H, hz), 0.1, 0.04, "steel", Vector3.ZERO, 12)
	_cy(g, Vector3(hx, H + 0.2, hz), 0.045, 0.4, "pipe", Vector3.ZERO, 10)
	_cy(g, Vector3(hx, H + 0.43, hz), 0.07, 0.06, "metal_dk", Vector3.ZERO, 10)
	# топливная магистраль к бачку на стене (синий-красный шланг, бачок с краном)
	_rbox(g, Vector3(-IX + 0.18, 0.5, hz + 0.43), Vector3(0.22, 0.38, 0.2), 0.03, "canister_o")
	_cy(g, Vector3(-IX + 0.18, 0.74, hz + 0.43), 0.025, 0.05, "metal_dk", Vector3.ZERO, 8)
	_cap(g, Vector3(hx - 0.1, 0.18, hz + 0.3), 0.012, 0.3, "cable_r", Vector3(90, 0, 60))
	# тёплая подстилка перед печкой и дрова для растопки
	_bx(g, Vector3(hx + 0.55, 0.026, hz), Vector3(0.5, 0.012, 0.6), "blanket_r")
	for i in 3:
		_cy(g, Vector3(hx - 0.05, 0.05 + (i >> 1) * 0.1, hz - 0.5), 0.04, 0.4, "wood", Vector3(90, 0, 0), 8)

func _build_ceiling() -> void:
	var g := "room"
	# боковые лонжероны потолочного каркаса видны всегда; поперечные рёбра — в группе потолка (прячутся вместе с ним,
	# чтобы не перечёркивать вид сверху)
	for i in 5:
		_bx("ceil", Vector3(0, H - 0.04, -IZ + 0.3 + i * (IZ * 2 - 0.6) / 4.0), Vector3(IX * 2, 0.08, 0.07), "wood_dk")
	_bx("ceil", Vector3(0, H - 0.03, 0), Vector3(0.06, 0.06, IZ * 2), "wood_dk")
	for sx in [-1.0, 1.0]:
		_bx(g, Vector3(sx * (IX - 0.04), H - 0.04, 0), Vector3(0.08, 0.08, IZ * 2), "wood_dk")
	# три плафона-трубки (светятся тёплым), крепления и жгут проводки
	for z in [-1.4, 0.0, 1.4]:
		_bx(g, Vector3(0, H - 0.1, z), Vector3(0.12, 0.04, 0.5), "metal_dk")
		_cap(g, Vector3(0, H - 0.15, z), 0.05, 0.46, "lamp", Vector3(90, 0, 0))
		for sz in [-1.0, 1.0]:
			_bx(g, Vector3(0, H - 0.105, z + sz * 0.23), Vector3(0.1, 0.08, 0.03), "black")
	_cy("ceil", Vector3(0.0, H - 0.075, 0), 0.012, IZ * 2 - 0.4, "cable", Vector3(90, 0, 0), 6)
	# вентиляционный дефлектор в потолке
	_cy(g, Vector3(0.7, H - 0.03, -0.8), 0.1, 0.05, "steel", Vector3.ZERO, 12)
	_cy(g, Vector3(0.7, H - 0.045, -0.8), 0.07, 0.02, "black", Vector3.ZERO, 12)

# ───────────────────────── регистрация столкновений ─────────────────────────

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

func _register() -> void:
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
		if absf(x) > 0.55:
			_blk(x, IZ, 0.2)
		x += 0.4
	_blk(0.0, IZ + 0.15, 0.5)
	var bz := -2.4
	while bz <= -0.55:                   # нары (x 0.4..1.3)
		_blk(0.85, bz, 0.45)
		bz += 0.45
	_blk(-0.85, -0.9, 0.38)              # стол
	_blk(-0.85, -0.3, 0.38)
	_blk(-0.85, 0.2, 0.38)
	_blk(-1.0, -2.2, 0.4)                # шкаф-локер
	_blk(-1.0, -1.85, 0.3)
	_blk(HEATER_POS.x, HEATER_POS.y, 0.32)   # отопитель
	_blk(-IX + 0.2, HEATER_POS.y + 0.43, 0.2) # бачок
	for sx in [-0.7, -0.25, 0.2]:        # тумба с аппаратурой
		_blk(sx, -IZ + 0.3, 0.3)
	_blk(IX - 0.3, 0.45, 0.4)            # ящики
	_blk(IX - 0.3, 1.1, 0.3)             # канистры
	_blk(IX - 0.3, 1.7, 0.3)
	_blk(0.9, 2.15, 0.25)                # бочонок
	var fx := -1.0
	while fx <= 1.01:
		var fz := -2.5
		while fz <= 2.6:
			main._add_solid([2, org + Vector3(fx, 0, fz), Vector3.ZERO, 0.8, 0.0])
			fz += 1.0
		fx += 1.0

# ───────────────────────── вход/выход ─────────────────────────

func enter() -> void:
	if inside or vehicle.driving:
		return
	inside = true
	org = Vector3(vehicle.position.x, vehicle.position.y + FLOOR_UP, vehicle.position.z)
	root_i = _build_room()
	root_i.position = org
	add_child(root_i)
	_set_layers(root_i, LAYER_IN, false)
	_w_blockers = main.blockers
	_w_solids = main.solids
	_w_seats = main.seats
	main.blockers = {}
	main.solids = {}
	main.seats = {}
	_register()
	var hero: Node3D = main.hero
	hero.position = org + Vector3(0, 0, IZ - 0.9)
	hero.body.rotation.y = PI
	hero.vel = Vector3.ZERO
	_set_layers(hero, LAYER_IN, true)
	var rig = main.rig
	_old_dist = rig.distance
	rig.distance = 7.0
	rig.position = hero.position
	rig.rotation.y = 0.0
	rig.cam.cull_mask = LAYER_IN
	_env_i = main.camp.cabin_ctl._make_env()
	_env_i.ambient_light_energy = 0.55
	_env_i.ambient_light_color = Color(0.7, 0.66, 0.6)
	rig.cam.environment = _env_i
	for p in [main.weather.rain, main.weather.flakes]:
		if p != null:
			p.visible = false
	main._say("В кунге: тепло и сухо. Нары, стол, отопитель.")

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
	_walls.clear()
	_fire = null
	var rig = main.rig
	rig.cam.cull_mask = 0xFFFFF
	rig.cam.environment = null
	rig.distance = _old_dist
	var p := outside_pos()
	hero.position = p
	hero.body.rotation.y = vehicle.yaw
	hero.vel = Vector3.ZERO
	rig.position = p
	for q in [main.weather.rain, main.weather.flakes]:
		if q != null:
			q.visible = true

## Точка снаружи у задней двери кунга.
func outside_pos() -> Vector3:
	var p: Vector3 = vehicle.position + Basis(Vector3.UP, vehicle.yaw) * Vector3(0, 0, 5.4)
	p.y = main.ground_at(p.x, p.z)
	return p

func warm_bonus() -> float:
	if not inside:
		return 0.0
	return 0.3 + (0.4 if heater and vehicle.fuel > 0.0 else 0.0)

func toggle_heater() -> void:
	heater = not heater
	main._say("Отопитель включён: расходует бензин" if heater else "Отопитель выключен")

func actions() -> Array:
	var out: Array = []
	var lp: Vector3 = main.hero.position - org
	if lp.z > IZ - 1.3 and absf(lp.x) < 0.9:
		out.append(["Выйти", leave])
	if Vector2(lp.x - HEATER_POS.x, lp.z - HEATER_POS.y).length() < 1.3:
		out.append(["Отопитель: " + ("выключить" if heater else "включить"), toggle_heater])
	if lp.x > 0.1 and lp.z < -0.3 and lp.z > -IZ:
		out.append(["Спать", func(): main.camp.sleep(0.75)])
	if lp.x < -0.1 and lp.z > -1.4 and lp.z < 0.8:
		out.append(["Поесть за столом", func(): main.camp.ui.open_table()])
	return out

func _process(delta: float) -> void:
	_t += delta
	if heater and inside and vehicle.fuel > 0.0:
		vehicle.fuel = maxf(0.0, vehicle.fuel - vehicle.FUEL_MAX * 0.00003 * delta)
		if vehicle.fuel <= 0.0:
			heater = false
	if not inside or root_i == null:
		return
	var on: bool = heater and vehicle.fuel > 0.0
	# мерцание огня отопителя и его окошка
	if _fire != null:
		_fire.light_energy = (0.75 + 0.2 * sin(_t * 9.0) + 0.1 * sin(_t * 23.0)) if on else 0.0
	if _stove_mat != null:
		_stove_mat.emission_enabled = on
		if on:
			_stove_mat.emission = Color(1.0, 0.45, 0.15)
			_stove_mat.emission_energy_multiplier = 1.6 + 0.6 * sin(_t * 9.0) + 0.3 * sin(_t * 23.0)
	# лёгкое мерцание плафонов (старая проводка) — чуть сильнее при работающем отопителе
	if _lamp_a != null:
		var fl := 1.0 - (0.05 + (0.05 if on else 0.0)) * maxf(0.0, sin(_t * 31.0) * sin(_t * 7.3))
		_lamp_a.light_energy = 0.9 * fl
		_lamp_b.light_energy = 0.8 * (1.0 - 0.03 * maxf(0.0, sin(_t * 17.0 + 1.0)))
		_lamp_mat.emission_energy_multiplier = 2.2 * fl
	# индикаторы аппаратуры: зелёные ровно мигают, янтарные реже, красный редкая вспышка
	_led_g.emission_energy_multiplier = 1.6 if int(_t * 2.0) % 3 != 0 else 0.25
	_led_a.emission_energy_multiplier = 1.8 if fmod(_t, 1.7) < 0.9 else 0.2
	_led_r.emission_energy_multiplier = 2.2 if fmod(_t, 3.1) < 0.18 else 0.15
	_scr_wave.emission_energy_multiplier = 1.0 + 0.2 * sin(_t * 3.0)
	var cp: Vector3 = main.rig.cam.global_position - org
	for w: Node3D in _walls:
		var nrm: Vector3 = w.get_meta("nrm")
		w.visible = cp.dot(nrm) < float(w.get_meta("dist")) + 0.2
