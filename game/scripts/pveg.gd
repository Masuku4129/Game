extends RefCounted
## Живописная растительность: кроны — округлые «облака» с мягкими нормалями (как пятна краски),
## ель — ярусы зубчатых юбок, камни — гранёные глыбы, трава — кочки из широких мазков.
## Деревья в 300–900 треугольников вместо 3–11 тысяч.

var rng := RandomNumberGenerator.new()
var mats := {}
var fade_list: Array = []
var _ico: Array = []
var _ico0: Array = []
## Лёгкая дальняя версия: без мазков-карточек, грубые облака.
var lod := false

func _init() -> void:
	_ico = _icosphere()
	_ico0 = _ico_base
	var fol := load("res://shaders/paint/foliage.gdshader")
	var brk := load("res://shaders/paint/bark.gdshader")
	for f in [
		["spruce", Color(0.14, 0.25, 0.19), Color(0.26, 0.41, 0.29), Color(0.42, 0.56, 0.4), 0],
		["pine", Color(0.15, 0.25, 0.15), Color(0.28, 0.42, 0.24), Color(0.45, 0.56, 0.32), 0.04],
		["birch", Color(0.11, 0.21, 0.08), Color(0.26, 0.4, 0.15), Color(0.46, 0.58, 0.2), 1],
		["leaf", Color(0.07, 0.16, 0.06), Color(0.2, 0.34, 0.11), Color(0.42, 0.55, 0.2), 1],
		["bush", Color(0.1, 0.19, 0.08), Color(0.21, 0.34, 0.13), Color(0.33, 0.47, 0.14), 0.8],
		["larch", Color(0.12, 0.22, 0.09), Color(0.29, 0.43, 0.17), Color(0.48, 0.6, 0.26), 1],
		["fir", Color(0.13, 0.23, 0.18), Color(0.23, 0.38, 0.27), Color(0.38, 0.52, 0.37), 0],
		["cedar", Color(0.14, 0.24, 0.17), Color(0.26, 0.4, 0.26), Color(0.4, 0.54, 0.36), 0],
		["willow", Color(0.1, 0.17, 0.07), Color(0.28, 0.4, 0.16), Color(0.52, 0.62, 0.32), 0.9],
		["rowan", Color(0.1, 0.16, 0.05), Color(0.3, 0.4, 0.11), Color(0.55, 0.62, 0.2), 1],
		["juniper", Color(0.08, 0.15, 0.11), Color(0.2, 0.32, 0.22), Color(0.42, 0.52, 0.34), 0.0],
		["fern", Color(0.07, 0.16, 0.06), Color(0.19, 0.34, 0.1), Color(0.4, 0.52, 0.18), 1],
		["berry", Color(0.3, 0.03, 0.04), Color(0.6, 0.08, 0.08), Color(0.85, 0.25, 0.2), 0.0],
		["cap_red", Color(0.45, 0.06, 0.04), Color(0.72, 0.14, 0.08), Color(0.9, 0.35, 0.2), 0.0],
		["cap_brown", Color(0.25, 0.14, 0.07), Color(0.45, 0.28, 0.14), Color(0.62, 0.45, 0.26), 0.0],
		["anthill", Color(0.18, 0.12, 0.07), Color(0.34, 0.24, 0.14), Color(0.5, 0.38, 0.22), 0.0],
		["alder", Color(0.1, 0.18, 0.08), Color(0.22, 0.34, 0.12), Color(0.34, 0.46, 0.17), 0.25],
		["rose", Color(0.08, 0.15, 0.06), Color(0.2, 0.31, 0.11), Color(0.4, 0.48, 0.2), 0.9],
		["cherry", Color(0.07, 0.14, 0.05), Color(0.24, 0.36, 0.1), Color(0.5, 0.6, 0.2), 1],
		["bilberry", Color(0.06, 0.14, 0.08), Color(0.14, 0.27, 0.13), Color(0.3, 0.42, 0.2), 0.6],
		["moss", Color(0.14, 0.22, 0.07), Color(0.3, 0.42, 0.12), Color(0.5, 0.58, 0.22), 0.3],
		["fireweed", Color(0.38, 0.08, 0.24), Color(0.68, 0.22, 0.46), Color(0.88, 0.5, 0.7), 0.0],
		["horsetail", Color(0.1, 0.2, 0.08), Color(0.24, 0.4, 0.14), Color(0.46, 0.58, 0.24), 0.5],
		["lichen", Color(0.4, 0.42, 0.32), Color(0.62, 0.64, 0.5), Color(0.8, 0.8, 0.66), 0.0],
		["raspberry", Color(0.08, 0.16, 0.07), Color(0.2, 0.33, 0.12), Color(0.42, 0.52, 0.2), 0.9],
		["currant", Color(0.06, 0.14, 0.06), Color(0.17, 0.3, 0.1), Color(0.36, 0.48, 0.18), 0.9],
		["ledum", Color(0.08, 0.13, 0.07), Color(0.18, 0.26, 0.13), Color(0.36, 0.42, 0.24), 0.2],
		["ernik", Color(0.12, 0.17, 0.07), Color(0.3, 0.38, 0.14), Color(0.55, 0.58, 0.24), 1.0],
		["sphag", Color(0.3, 0.12, 0.08), Color(0.55, 0.3, 0.16), Color(0.7, 0.55, 0.3), 0.0],
		["yagel", Color(0.5, 0.52, 0.44), Color(0.72, 0.74, 0.64), Color(0.88, 0.88, 0.8), 0.0],
		["white", Color(0.6, 0.6, 0.56), Color(0.86, 0.86, 0.82), Color(0.98, 0.98, 0.95), 0.0],
		["blue", Color(0.16, 0.2, 0.45), Color(0.32, 0.38, 0.72), Color(0.55, 0.6, 0.9), 0.0],
		["orange", Color(0.5, 0.25, 0.04), Color(0.82, 0.5, 0.12), Color(0.95, 0.72, 0.3), 0.0],
		["bracket", Color(0.3, 0.22, 0.14), Color(0.55, 0.44, 0.3), Color(0.76, 0.68, 0.52), 0.0],
		["cones", Color(0.22, 0.13, 0.07), Color(0.4, 0.26, 0.15), Color(0.56, 0.4, 0.24), 0.0],
	]:
		var m := ShaderMaterial.new()
		m.shader = fol
		m.set_shader_parameter("col_dark", f[1])
		var c_mid: Color = f[2]
		var c_light: Color = f[3]
		# лиственные и кустарники: ярко-салатовый приглушаем к оливковому, как у живых листьев
		if f[0] in ["bush", "leaf", "alder", "rose", "cherry", "willow", "rowan", "raspberry", "currant", "birch", "ernik"]:
			c_mid = c_mid.lerp(Color(0.26, 0.34, 0.15), 0.08)
			c_light = c_light.lerp(Color(0.46, 0.52, 0.26), 0.1)
		m.set_shader_parameter("col_mid", c_mid)
		m.set_shader_parameter("col_light", c_light)
		m.set_shader_parameter("autumn_k", f[4])
		mats[f[0]] = m
	for b in [["cut", Color(0.78, 0.64, 0.44), Color(0.6, 0.46, 0.3), 0.0], ["stem", Color(0.9, 0.86, 0.76), Color(0.75, 0.7, 0.6), 0.0], ["log", Color(0.42, 0.34, 0.26), Color(0.24, 0.19, 0.15), 0.0], ["bark", Color(0.36, 0.27, 0.2), Color(0.2, 0.15, 0.11), 0.0], ["bark_pine", Color(0.52, 0.36, 0.24), Color(0.32, 0.22, 0.16), 0.0], ["bark_birch", Color(0.9, 0.88, 0.82), Color(0.72, 0.7, 0.66), 1.0], ["bark_dead", Color(0.48, 0.44, 0.38), Color(0.3, 0.27, 0.24), 0.0], ["bark_aspen", Color(0.66, 0.67, 0.6), Color(0.44, 0.45, 0.4), 0.0], ["burnt", Color(0.16, 0.14, 0.13), Color(0.07, 0.06, 0.06), 0.0], ["roots", Color(0.36, 0.27, 0.18), Color(0.2, 0.14, 0.09), 0.0]]:
		var m := ShaderMaterial.new()
		m.shader = brk
		m.set_shader_parameter("col", b[1])
		m.set_shader_parameter("col2", b[2])
		m.set_shader_parameter("birch", b[3])
		# брёвна, пни, срезы и грибы не растворяются перед камерой
		m.set_shader_parameter("no_fade", b[0] in ["cut", "stem", "log"])
		mats[b[0]] = m
	var rk := ShaderMaterial.new()
	rk.shader = load("res://shaders/paint/rock.gdshader")
	mats["rock"] = rk
	var rd := ShaderMaterial.new()
	rd.shader = load("res://shaders/paint/grasscard.gdshader")
	rd.set_shader_parameter("col_root", Color(0.22, 0.28, 0.12))
	rd.set_shader_parameter("col_tip", Color(0.62, 0.6, 0.32))
	mats["reed"] = rd
	var tf := ShaderMaterial.new()
	tf.shader = load("res://shaders/paint/grasscard.gdshader")
	tf.set_shader_parameter("strokes_tex", _grass_tex())
	mats["tuft"] = tf
	# осень: у каждой породы свой приглушённый цвет (жёлтое золото берёз, оранжево-красная осина,
	# бурый багрянец кустарников, ровная жёлтая лиственница; ольха остаётся тёмной)
	for a in [["birch", Color(0.74, 0.58, 0.16), 0.10], ["leaf", Color(0.72, 0.42, 0.12), 0.5], ["larch", Color(0.74, 0.58, 0.16), 0.0],
			["bush", Color(0.56, 0.3, 0.13), 0.7], ["rose", Color(0.58, 0.26, 0.12), 0.8], ["raspberry", Color(0.6, 0.38, 0.14), 0.45],
			["currant", Color(0.62, 0.34, 0.14), 0.55], ["rowan", Color(0.64, 0.28, 0.12), 0.85], ["cherry", Color(0.62, 0.26, 0.14), 0.7],
			["willow", Color(0.66, 0.6, 0.22), 0.1], ["fern", Color(0.52, 0.38, 0.14), 0.25], ["alder", Color(0.3, 0.32, 0.12), 0.0],
			["ernik", Color(0.58, 0.34, 0.14), 0.6], ["moss", Color(0.3, 0.4, 0.12), 0.0]]:
		mats[a[0]].set_shader_parameter("col_autumn", a[1])
		mats[a[0]].set_shader_parameter("autumn_red", a[2])
	# мазки листвы: те же цвета, что у сплошных крон
	var bt := _brush_tex()
	var lc := load("res://shaders/paint/leafcard.gdshader")
	for k in ["spruce", "pine", "birch", "leaf", "bush", "larch", "fern", "fir", "cedar", "willow", "rowan", "juniper", "alder", "rose", "cherry", "raspberry", "currant", "ernik", "bilberry", "ledum", "moss", "sphag", "yagel"]:
		var m := ShaderMaterial.new()
		m.shader = lc
		m.set_shader_parameter("brush", bt)
		for p in ["col_dark", "col_mid", "col_light", "autumn_k", "col_autumn", "autumn_red"]:
			m.set_shader_parameter(p, mats[k].get_shader_parameter(p))
		mats[k + "_card"] = m
	# черёмуха: белый цвет только поздней весной (blossom), летом зелёная, осенью багряная
	# Отдельный объёмный материал для GLB-камыша. Старый reed использует
	# grasscard.gdshader и предназначен только для UV-карточек травы; на трубчатых
	# листьях GLB он давал неверную альфу/рисунок и мог выглядеть как пропавшая листва.
	var reed_glb := ShaderMaterial.new()
	reed_glb.shader = fol
	reed_glb.set_shader_parameter("col_dark", Color(0.10, 0.22, 0.12))
	reed_glb.set_shader_parameter("col_mid", Color(0.28, 0.46, 0.22))
	reed_glb.set_shader_parameter("col_light", Color(0.56, 0.68, 0.34))
	reed_glb.set_shader_parameter("autumn_k", 0.25)
	mats["reed_glb"] = reed_glb
	# Черёмуха: белый цвет только поздней весной (blossom), летом зелёная, осенью багряная
	for k in ["cherry", "cherry_card"]:
		mats[k].set_shader_parameter("bloom_k", 0.3)
		mats[k].set_shader_parameter("col_bloom", Vector3(0.9, 0.86, 0.76))
		mats[k].set_shader_parameter("col_autumn", Color(0.62, 0.26, 0.14))
	# лиственница желтеет ровно, без багрянца
	for k in ["larch", "larch_card"]:
		mats[k].set_shader_parameter("autumn_red", 0.0)

	rd.set_shader_parameter("strokes_tex", _grass_tex())
	for k in mats.keys():
		if k != "tuft":
			fade_list.append(mats[k])

## Текстура мазка листвы: десяток листьев-эллипсов в круге, рваный край, g — оттенок.
func _brush_tex() -> Texture2D:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := RandomNumberGenerator.new()
	r.seed = 77
	for i in 18:
		var a := r.randf() * TAU
		var d := sqrt(r.randf()) * 0.3
		var cx := 0.5 + cos(a) * d
		var cy := 0.5 + sin(a) * d
		var ang := r.randf() * PI
		var la := r.randf_range(0.1, 0.17)
		var lb := la * r.randf_range(0.4, 0.6)
		var g := clampf(0.55 - (cy - 0.5) * 1.2 + r.randf_range(-0.2, 0.2), 0.0, 1.0)
		var ca := cos(ang)
		var sa := sin(ang)
		for y in range(maxi(0, int((cy - la) * n)), mini(n, int((cy + la) * n) + 1)):
			for x in range(maxi(0, int((cx - la) * n)), mini(n, int((cx + la) * n) + 1)):
				var dx := float(x) / n - cx
				var dy := float(y) / n - cy
				var u := (dx * ca + dy * sa) / la
				var v := (-dx * sa + dy * ca) / lb
				if u * u + v * v < 1.0:
					img.set_pixel(x, y, Color(0, g, 0, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Текстура пучка травы: вертикальные сужающиеся мазки от низа.
func _grass_tex() -> Texture2D:
	var w := 64
	var h := 96
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := RandomNumberGenerator.new()
	r.seed = 91
	for i in 16:
		var x0 := r.randf_range(0.12, 0.88)
		var bend := r.randf_range(-0.25, 0.25)
		var top := r.randf_range(0.05, 0.5)
		var wd := r.randf_range(0.03, 0.06)
		var g := r.randf()
		for y in h:
			var t := float(y) / h
			if t < top:
				continue
			var k := (1.0 - t) / (1.0 - top)
			var cx := x0 + bend * k * k
			var half := wd * (1.0 - k) + 0.004
			for x in range(maxi(0, int((cx - half) * w)), mini(w, int((cx + half) * w) + 1)):
				img.set_pixel(x, y, Color(0, g, 0, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Облако из мазков: сплошное ядро + карточки-мазки по поверхности (рваный край).
func leafblob(core: SurfaceTool, cards: SurfaceTool, c: Vector3, sc: Vector3, shade: float) -> void:
	if cards == null:
		blob(core, c, sc * 0.92, shade * 0.8)
		return
	blob(core, c, sc * 0.58, shade * 0.48)
	var verts: Array = _ico[0]
	var sz := (sc.x + sc.y + sc.z) / 3.0 * 0.78
	for p in verts:
		var q: Vector3 = p
		var pos := c + Vector3(q.x * sc.x, q.y * sc.y * (0.7 if q.y < 0 else 1.0), q.z * sc.z) * CR(0.85, 1.0)
		var nrm := (q + Vector3(0, 0.35, 0)).normalized()
		var rot := CR(0, TAU)
		var sh := clampf(shade + CR(-0.2, 0.2), 0.0, 1.0)
		var s2 := sz * CR(0.48, 0.86)
		for corner in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
			cards.set_color(Color(sh, 0, 0, 1))
			cards.set_normal(nrm)
			cards.set_uv(Vector2(corner[0], corner[1]))
			cards.set_uv2(Vector2(s2, rot))
			cards.add_vertex(pos)

var crng := RandomNumberGenerator.new()
func CR(a: float, b: float) -> float:
	return crng.randf_range(a, b)

func R(a: float, b: float) -> float:
	return rng.randf_range(a, b)

var _ico_base: Array = []
## Икосфера 1-го уровня: 42 вершины, 80 граней.
func _icosphere() -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in v.size():
		v[i] = v[i].normalized()
	var f: Array = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	_ico_base = [v.duplicate(), f]
	var mid := {}
	var out: Array = []
	for tri in f:
		var m: Array = []
		for e in [[tri[0], tri[1]], [tri[1], tri[2]], [tri[2], tri[0]]]:
			var key := Vector2i(mini(e[0], e[1]), maxi(e[0], e[1]))
			if not mid.has(key):
				v.append(((v[e[0]] + v[e[1]]) * 0.5).normalized())
				mid[key] = v.size() - 1
			m.append(mid[key])
		out.append([tri[0], m[0], m[2]])
		out.append([tri[1], m[1], m[0]])
		out.append([tri[2], m[2], m[1]])
		out.append([m[0], m[1], m[2]])
	return [v, out]

## Пятно кроны: 2–3 сросшихся облака дают неровный «живописный» край.
var cards: SurfaceTool = null

func clump(st: SurfaceTool, c: Vector3, sc: Vector3, shade: float) -> void:
	# Многослойная органичная крона: ядро, внутренние крупные листовые массы,
	# и асимметричный внешний контур без одинаковых сферических шаров.
	leafblob(st, cards, c, sc * Vector3(0.88, 0.78, 0.88), shade * 0.88)
	var lobes := rng.randi_range(5, 7)
	var phase := R(-0.45, 0.45)
	for i in lobes:
		var a := TAU * float(i) / float(lobes) + phase + R(-0.24, 0.24)
		var radial := R(0.38, 0.78)
		var o := Vector3(cos(a) * radial, R(-0.22, 0.32), sin(a) * radial) * sc
		var sat := Vector3(R(0.42, 0.72), R(0.34, 0.62), R(0.42, 0.72))
		leafblob(st, cards, c + o, sc * sat, clampf(shade + R(-0.22, 0.22), 0.0, 1.0))
		if i % 2 == 0:
			var inner := o * R(0.42, 0.68) + Vector3(0, R(-0.08, 0.12), 0)
			leafblob(st, cards, c + inner, sc * sat * R(0.48, 0.62), clampf(shade + R(-0.12, 0.16), 0.0, 1.0))
## Мелкая деталь (ягода, мутовка, соцветие): икосаэдр в 20 граней вместо 80.
func dot(st: SurfaceTool, c: Vector3, sc: Vector3, shade: float) -> void:
	var was := lod
	lod = true
	blob(st, c, sc, shade)
	lod = was

## Облако листвы: искажённая шумом сфера, нормали — от центра (мягкий объём), чуть вверх.
func blob(st: SurfaceTool, c: Vector3, sc: Vector3, shade: float, autumn_k: float = 1.0) -> void:
	var verts: Array = _ico0[0] if lod else _ico[0]
	var faces: Array = _ico0[1] if lod else _ico[1]
	var off := R(0, 100)
	var pts: Array = []
	for p in verts:
		var q: Vector3 = p
		# Большие мягкие неровности мультяшной формы; микрорябь убрана,
		# чтобы объекты не выглядели зернистыми или «пластилиновыми».
		var n := 1.0 + 0.19 * sin(q.x * 2.6 + off) * cos(q.z * 2.3 + off) + 0.11 * sin(q.y * 4.1 + off * 1.7) + 0.035 * sin(q.x * 9.0 + q.y * 6.0 + q.z * 5.0 + off)
		# Уплощённое основание и более широкая верхняя масса — стилизованный силуэт.
		if q.y < 0:
			q.y *= 0.62
		pts.append(c + q * sc * n)
	for tri in faces:
		for k in [0, 2, 1]:
			var i: int = tri[k]
			var p: Vector3 = verts[i]
			var nrm := (p + Vector3(0, 0.35, 0)).normalized()
			st.set_color(Color(shade, autumn_k, 0, 1))
			st.set_normal(nrm)
			st.add_vertex(pts[i])

## Ствол: труба по кривой с малым числом граней.
func trunk(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, r0: float, r1: float, seg: int, rad: int) -> void:
	var rows: Array = []
	for i in seg + 1:
		var t := float(i) / seg
		var p := p0.lerp(p1, t).lerp(p1.lerp(p2, t), t)
		var tg := (p1 - p0).lerp(p2 - p1, t).normalized()
		var ref := Vector3.RIGHT if absf(tg.y) > 0.9 else Vector3.UP
		var nn := tg.cross(ref).normalized()
		var bb := tg.cross(nn).normalized()
		var r := lerpf(r0, r1, t)
		var row: Array = []
		for j in rad + 1:
			var a := TAU * j / rad
			var d := nn * cos(a) + bb * sin(a)
			row.append([p + d * r, d, Vector2(float(j) / rad, t * p0.distance_to(p2) * 0.5)])
		rows.append(row)
	for i in seg:
		for j in rad:
			for v in [rows[i][j], rows[i + 1][j], rows[i][j + 1], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]]:
				st.set_normal(v[1])
				st.set_uv(v[2])
				st.add_vertex(v[0])

## Ярус ели: зубчатая юбка-конус с опущенными краями.
func skirt(st: SurfaceTool, y: float, r: float, h: float, teeth: int, shade: float) -> void:
	var top := Vector3(R(-0.05, 0.05), y + h, R(-0.05, 0.05))
	var n := teeth * 2
	var ring: Array = []
	var a0 := R(0, TAU)
	for i in n:
		var a := a0 + TAU * i / n
		var rr := r * (R(0.95, 1.08) if i % 2 == 0 else R(0.7, 0.82))
		var dy := -r * (0.38 if i % 2 == 0 else 0.22) + R(-0.06, 0.06)
		ring.append(Vector3(cos(a) * rr, y + dy, sin(a) * rr))
	var inner := Vector3(0, y + h * 0.25, 0)
	if cards != null:
		for i in range(0, n, 2):
			var tip: Vector3 = ring[i]
			var outv := Vector3(tip.x, 0, tip.z).normalized()
			for corner in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				cards.set_color(Color(clampf(shade + CR(-0.15, 0.15), 0.0, 1.0), 0, 0, 1))
				cards.set_normal((outv * 0.8 + Vector3(0, 0.6, 0)).normalized())
				cards.set_uv(Vector2(corner[0], corner[1]))
				cards.set_uv2(Vector2(r * 0.17 + 0.08, CR(0, TAU)))
				cards.add_vertex(tip - outv * r * 0.12)
	for i in n:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % n]
		for v in [top, b, a]:
			var d: Vector3 = v - Vector3(0, y, 0)
			var nrm := (Vector3(d.x, 0, d.z).normalized() * 0.9 + Vector3(0, 0.55, 0)).normalized() if v != top else Vector3.UP
			st.set_color(Color(shade * (0.75 if v == top else 1.0), 0, 0, 1))
			st.set_normal(nrm)
			st.add_vertex(v)
		# низ юбки — тёмный, закрывает просвет
		for v in [inner, a, b]:
			st.set_color(Color(0.1, 0, 0, 1))
			st.set_normal(Vector3.DOWN)
			st.add_vertex(v)

func _mesh(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for pr in parts:
		var st: SurfaceTool = pr[0]
		if st == null:
			continue
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats[pr[1]])
	return mesh

func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

## Ель: 7–10 ярусов, верхушка-пика.
func spruce(seed_v: int, kind: String = "spruce") -> Array:
	rng.seed = seed_v
	var fir := kind == "fir"
	var H := R(9.0, 14.0) if fir else R(7.0, 11.0)
	var bk := _st()
	var fl := _st()
	cards = null if lod else _st()
	trunk(bk, Vector3.ZERO, Vector3(0, H * 0.5, 0), Vector3(0, H * 0.9, 0), 0.24, 0.05, 2, 6)
	var tiers := rng.randi_range(8, 11)
	var R0 := H * (R(0.13, 0.16) if fir else R(0.2, 0.25))
	for i in tiers:
		var t := float(i) / tiers
		var y := lerpf(H * 0.14, H * 0.86, t)
		var r := R0 * (1.0 - t * 0.85) * R(0.9, 1.1)
		skirt(fl, y, r, r * 0.7 + 0.4, rng.randi_range(9, 13), lerpf(0.5, 1.0, t))
		# Подушки хвои поверх ярусов размывают ступенчатый конус в цельную
		# органичную крону; размеры и смещение меняются от яруса к ярусу.
		for crown_i in 3:
			var crown_a := TAU * float(crown_i) / 3.0 + t * 0.63 + R(-0.2, 0.2)
			var crown_p := Vector3(cos(crown_a) * r * 0.42, y + R(-0.04, 0.06), sin(crown_a) * r * 0.42)
			leafblob(fl, cards, crown_p, Vector3(r * R(0.42, 0.58), r * R(0.24, 0.36), r * R(0.42, 0.58)), R(0.55, 0.95))
		# Неровные живые ветви выходят за ярус, опускаются под весом хвои,
		# с вторичными веточками и отдельными объемными игольчатыми кистями.
		var branch_count := rng.randi_range(6, 9)
		for bi in branch_count:
			var a := TAU * float(bi) / branch_count + t * 0.7 + R(-0.18, 0.18)
			var reach := r * R(0.88, 1.22)
			var start := Vector3(0, y + R(-0.06, 0.12), 0)
			var mid := Vector3(cos(a) * reach * 0.42, -reach * 0.10, sin(a) * reach * 0.42)
			var tip := Vector3(cos(a) * reach, -reach * R(0.18, 0.32), sin(a) * reach)
			trunk(bk, start, start + mid, start + tip, R0 * 0.035, 0.025, 3, 5)
			for twig_i in 2:
				var tt := 0.42 + twig_i * 0.23
				var base := start.lerp(tip, tt)
				var side_a := a + (1.0 if twig_i % 2 == 0 else -1.0) * R(0.55, 1.1)
				var twig_tip := base + Vector3(cos(side_a), R(0.04, 0.18), sin(side_a)) * reach * R(0.16, 0.28)
				trunk(bk, base, base.lerp(twig_tip, 0.55), twig_tip, 0.035, 0.012, 2, 4)
				leafblob(fl, cards, twig_tip, Vector3(reach * 0.16, reach * 0.10, reach * 0.16), R(0.58, 1.0))
			leafblob(fl, cards, tip, Vector3(reach * 0.20, reach * 0.13, reach * 0.20), R(0.55, 0.9))
	skirt(fl, H * 0.9, 0.35, H * 0.12, 4, 1.0)
	var out := [_mesh([[bk, "bark"], [fl, kind], [cards, kind + "_card"]]), H]
	cards = null
	return out

## Сосна: высокий рыжий ствол, несколько плоских облаков наверху.
func pine(seed_v: int, kind: String = "pine") -> Array:
	rng.seed = seed_v
	var cedar := kind == "cedar"
	var H := R(9.0, 13.0) if cedar else R(11.0, 15.0)
	var bk := _st()
	var fl := _st()
	cards = null if lod else _st()
	var top := Vector3(R(-0.6, 0.6), H, R(-0.6, 0.6))
	trunk(bk, Vector3.ZERO, Vector3(R(-0.3, 0.3), H * 0.5, R(-0.3, 0.3)), top, 0.28, 0.08, 4, 6)
	var crown_clusters := rng.randi_range(7, 10) if cedar else rng.randi_range(4, 6)
	for i in crown_clusters:
		var a := R(0, TAU)
		var y := H * (R(0.28, 0.92) if cedar else R(0.66, 0.97))
		var d := R(0.6, 2.0) * ((1.25 - y / H) * 1.6 if cedar else 1.0)
		var c := Vector3(cos(a) * d, y, sin(a) * d) + top * Vector3(1, 0, 1) * (y / H)
		var stem_start := Vector3(top.x * y / H * 0.8, y - 0.8, top.z * y / H * 0.8)
		trunk(bk, stem_start, (stem_start + c) * 0.5, c, 0.07, 0.03, 2, 5)
		# Длинные наклонные ветви с несколькими мягкими игольчатыми подушками,
		# а не одинаковые сферические облака на голом стволе.
		var bcount := rng.randi_range(4, 7)
		for bj in bcount:
			var ba := a + TAU * float(bj) / bcount + R(-0.22, 0.22)
			var br := R(0.55, 1.1) * (1.0 - y / H * 0.45)
			var branch_tip := c + Vector3(cos(ba) * br, R(-0.12, 0.16), sin(ba) * br)
			trunk(bk, c, c.lerp(branch_tip, 0.55), branch_tip, 0.045, 0.018, 2, 4)
			leafblob(fl, cards, branch_tip, Vector3(R(0.42, 0.68), R(0.25, 0.48), R(0.42, 0.68)), R(0.4, 0.95))
		clump(fl, c + Vector3(0, 0.3, 0), Vector3(R(1.15, 1.65), R(0.55, 0.82), R(1.15, 1.65)), R(0.4, 1.0))
	return [_mesh([[bk, "bark" if cedar else "bark_pine"], [fl, kind], [cards, kind + "_card"]]), H]

## Берёза: белый ствол с наклоном, вертикальные лёгкие облака.
func birch(seed_v: int, kind: String = "birch") -> Array:
	rng.seed = seed_v
	var H := R(4.5, 6.5) if kind == "rowan" else R(8.0, 11.0)
	var bk := _st()
	var fl := _st()
	cards = null if lod else _st()
	var top := Vector3(R(-0.8, 0.8), H, R(-0.8, 0.8))
	trunk(bk, Vector3.ZERO, Vector3(R(-0.3, 0.3), H * 0.5, R(-0.3, 0.3)), top, 0.17, 0.05, 4, 6)
	var n := rng.randi_range(5, 8)
	for i in n:
		var t := float(i) / n
		var a := R(0, TAU)
		var y := lerpf(H * 0.45, H * 0.95, t)
		var d := R(0.5, 1.6) * (1.0 - t * 0.5)
		var axis := top * (y / H)
		var c := axis + Vector3(cos(a) * d, 0, sin(a) * d)
		if i % 2 == 0:
			trunk(bk, axis - Vector3(0, 0.5, 0), (axis + c) * 0.5, c, 0.05, 0.02, 1, 4)
		clump(fl, c, Vector3(R(0.8, 1.2), R(0.8, 1.3), R(0.8, 1.2)) * (1.0 - t * 0.3), R(0.3, 1.0))
	var lk := kind if kind in ["birch", "larch", "rowan"] else "leaf"
	var bkm: String = {"birch": "bark_birch", "larch": "bark_pine", "rowan": "bark_dead"}.get(kind, "bark_aspen")
	return [_mesh([[bk, bkm], [fl, lk], [cards, lk + "_card"]]), H]

func bush(seed_v: int, kind: String = "bush") -> Array:
	rng.seed = seed_v
	var fl := _st()
	var bk := _st()
	cards = null if lod else _st()
	# ива: высокий куст вытянутыми облаками; можжевельник: низкий плотный; обычный — круглый
	var k: Vector3 = {"willow": Vector3(1.9, 1.6, 1.4), "juniper": Vector3(1.1, 0.6, 1.2)}.get(kind, Vector3.ONE)
	var n := rng.randi_range(4, 6) if kind == "willow" else rng.randi_range(2, 4)
	for i in n:
		var a := R(0, TAU)
		var d: float = R(0.1, 0.6) * k.x
		var c := Vector3(cos(a) * d, R(0.35, 0.7) * k.y, sin(a) * d)
		var start := Vector3(cos(a) * 0.1, 0.08, sin(a) * 0.1)
		if kind == "willow" or kind == "bush":
			trunk(bk, start, start.lerp(c, 0.55), c, 0.05, 0.025, 2, 5)
		# Кусты имеют тонкие стебли, наружные листья и небольшие промежуточные
		# листовые узлы, чтобы не читаться как ряд одинаковых шаров.
		var bush_size := Vector3(R(0.45, 0.7), R(0.4, 0.6) * (1.3 if kind == "willow" else 1.0), R(0.45, 0.7)) * k.z
		for li in 3:
			var lt := 0.28 + li * 0.24
			var leaf_center := start.lerp(c, lt) + Vector3(cos(a + R(-0.6, 0.6)), R(-0.1, 0.2), sin(a + R(-0.6, 0.6))) * bush_size.x * 0.4
			leafblob(fl, cards, leaf_center, bush_size * R(0.42, 0.62), R(0.4, 1.0))
		leafblob(fl, cards, c, bush_size, R(0.3, 1.0))
	var parts := [[fl, kind], [cards, kind + "_card"]]
	if kind == "willow":
		parts.append([bk, "bark_dead"])
	return [_mesh(parts), 1.0]

## Камень: гранёная глыба (шейдер считает плоские нормали сам).
func rock(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var verts: Array = _ico[0]
	var faces: Array = _ico[1]
	var sc := Vector3(R(0.8, 1.3), R(0.45, 0.8), R(0.8, 1.3))
	var off := R(0, 50)
	var cuts := _cuts()
	var pts: Array = []
	for p in verts:
		var q: Vector3 = p
		# крупная неровность + слабая слоистость по высоте (как у настоящего валуна)
		var n := 1.0 + 0.16 * sin(q.x * 2.3 + off) * sin(q.z * 1.9 + off) + 0.04 * sin(q.y * 9.0 + off) + R(-0.03, 0.03)
		var w := _chisel(q * n, cuts)
		# срезы дают грани, затем слегка «сглаживаем» острые углы к сфере — не пластмассовый многогранник
		w = w.lerp(q * n * 0.82, 0.25) * sc
		if w.y < -0.1:
			w.y = -0.1 + (w.y + 0.1) * 0.3
		pts.append(w)
	for tri in faces:
		var shade := R(0.0, 1.0)
		for k in [0, 2, 1]:
			st.set_color(Color(shade, 0, 0, 1))
			st.set_normal(verts[tri[k]])
			st.add_vertex(pts[tri[k]])
	return [_mesh([[st, "rock"]]), sc.y, sc]

## Пучок травы: три перекрещенные карточки с мазками травинок.
func tuft(seed_v: int, tall: float = 1.0) -> Array:
	rng.seed = seed_v
	var st := _st()
	var h := R(0.3, 0.45) * tall
	var w := R(0.35, 0.5)
	for k in 5:
		var a := TAU * k / 5.0 + R(-0.25, 0.25)
		var o := Vector3(cos(a), 0, sin(a))
		var d := Vector3(-o.z, 0, o.x) * w * 0.5
		# карточка наклонена наружу — сверху пучок читается веером, а не крестом
		var lean := o * h * R(0.5, 0.8)
		var sh := R(0.0, 1.0)
		var pts := [[-d * 0.6, Vector2(0, 1)], [d * 0.6, Vector2(1, 1)], [d + Vector3(0, h * 0.8, 0) + lean, Vector2(1, 0)], [-d + Vector3(0, h * 0.8, 0) + lean, Vector2(0, 0)]]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(sh, 0, 0, 1))
			st.set_normal(Vector3.UP)
			st.set_uv(pts[idx][1])
			st.add_vertex(pts[idx][0])
	return [_mesh([[st, "tuft"]]), h]

## Круглая крышка (срез пня, торец бревна).
func disc(st: SurfaceTool, c: Vector3, nrm: Vector3, r: float, seg: int = 10) -> void:
	var t := nrm.cross(Vector3.UP if absf(nrm.y) < 0.9 else Vector3.RIGHT).normalized()
	var b := nrm.cross(t)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		for v in [[c, Vector2(0.5, 0.5)], [c + (t * cos(a0) + b * sin(a0)) * r, Vector2(0.5 + cos(a0) * 0.5, 0.5 + sin(a0) * 0.5)], [c + (t * cos(a1) + b * sin(a1)) * r, Vector2(0.5 + cos(a1) * 0.5, 0.5 + sin(a1) * 0.5)]]:
			st.set_normal(nrm)
			st.set_uv(v[1])
			st.add_vertex(v[0])

## Папоротник: 6–9 вай из мазков, раскинутых веером.
func fern(seed_v: int) -> Array:
	rng.seed = seed_v
	var core := _st()
	cards = null if lod else _st()
	blob(core, Vector3(0, 0.15, 0), Vector3(0.25, 0.15, 0.25), 0.2)
	for i in rng.randi_range(6, 9):
		var a := R(0, TAU)
		var d := Vector3(cos(a), 0, sin(a))
		var L := R(0.6, 1.0)
		for k in 4:
			var t := (k + 0.5) / 4.0
			var p := d * L * t + Vector3(0, 0.45 * sin(t * PI * 0.8) + 0.1, 0)
			for corner in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				cards.set_color(Color(R(0.3, 1.0), 0, 0, 1))
				cards.set_normal((d * 0.4 + Vector3.UP).normalized())
				cards.set_uv(Vector2(corner[0], corner[1]))
				cards.set_uv2(Vector2(0.22 * (1.1 - t * 0.5), R(0, TAU)))
				cards.add_vertex(p)
	return [_mesh([[core, "fern"], [cards, "fern_card"]]), 0.6]

## Камыш: высокие пучки штрихов.
func reeds(seed_v: int) -> Array:
	var r: Array = tuft(seed_v, 3.2)
	var mesh: ArrayMesh = r[0]
	mesh.surface_set_material(0, mats["reed"])
	return r

## Хворост: пара сухих веток на земле.
func twig(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	for i in rng.randi_range(2, 3):
		var a := R(0, TAU)
		var d := Vector3(cos(a), 0, sin(a))
		var L := R(0.6, 1.1)
		trunk(st, -d * L * 0.5 + Vector3(0, 0.03, 0), Vector3(R(-0.1, 0.1), 0.06, R(-0.1, 0.1)), d * L * 0.5 + Vector3(0, 0.03, 0), 0.025, 0.012, 2, 4)
	return [_mesh([[st, "bark_dead"]]), 0.1]

## Ягодный куст: облако листвы и россыпь ягод.
func berry_bush(seed_v: int) -> Array:
	rng.seed = seed_v
	var fl := _st()
	var bk := _st()
	cards = null if lod else _st()
	var bs := _st()
	# Multiple connected twig forks carry separate foliage masses; berries sit
	# inside and around the leaf canopy rather than floating in a sparse cloud.
	for branch_i in rng.randi_range(5, 7):
		var a := R(0, TAU)
		var d := R(0.18, 0.42)
		var base := Vector3(cos(a) * d * 0.25, 0.05, sin(a) * d * 0.25)
		var mid := base + Vector3(cos(a) * d * 0.55, R(0.18, 0.32), sin(a) * d * 0.55)
		var tip := base + Vector3(cos(a) * d, R(0.32, 0.58), sin(a) * d)
		trunk(bk, base, mid, tip, 0.018, 0.006, 2, 4)
		leafblob(fl, cards, mid, Vector3(R(0.18, 0.25), R(0.16, 0.22), R(0.18, 0.25)), R(0.45, 0.9))
		leafblob(fl, cards, tip, Vector3(R(0.18, 0.26), R(0.15, 0.22), R(0.18, 0.26)), R(0.4, 0.95))
	for i in 24:
		var a := R(0, TAU)
		var p := Vector3(cos(a) * R(0.16, 0.5), R(0.16, 0.6), sin(a) * R(0.16, 0.5))
		dot(bs, p, Vector3(R(0.035, 0.05), R(0.035, 0.05), R(0.035, 0.05)), R(0.5, 1.0))
	return [_mesh([[bk, "bark_dead"], [fl, "bush"], [cards, "bush_card"], [bs, "berry"]]), 0.7]

## Гриб: ножка и шляпка (красная — мухомор).
func mushroom(seed_v: int, red: bool) -> Array:
	rng.seed = seed_v
	var stem := _st()
	var cap := _st()
	var h := R(0.1, 0.18)
	trunk(stem, Vector3.ZERO, Vector3(0, h * 0.5, 0), Vector3(0, h, 0), 0.025, 0.02, 1, 6)
	blob(cap, Vector3(0, h, 0), Vector3(0.075, 0.04, 0.075), 0.8)
	return [_mesh([[stem, "stem"], [cap, "cap_red" if red else "cap_brown"]]), h]

## Пень: широкий низкий ствол с корнями и светлым срезом.
func stump(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var top := _st()
	trunk(st, Vector3.ZERO, Vector3(0, 0.35, 0), Vector3(0, 0.75, 0), 0.55, 0.45, 2, 9)
	for i in 4:
		var a := TAU * i / 4 + R(-0.4, 0.4)
		var d := Vector3(cos(a), 0, sin(a))
		trunk(st, d * 0.3 + Vector3(0, 0.3, 0), d * 0.75 + Vector3(0, 0.08, 0), d * R(1.1, 1.4) + Vector3(0, -0.1, 0), 0.15, 0.04, 2, 5)
	disc(top, Vector3(0, 0.75, 0), Vector3.UP, 0.45)
	return [_mesh([[st, "log"], [top, "cut"]]), 0.75]

## Бревно: лежит вдоль X, торцы со срезом.
func log_fallen(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var ends := _st()
	var L := 4.6
	trunk(st, Vector3(-L * 0.5, 0.3, 0), Vector3(0, 0.36, R(-0.15, 0.15)), Vector3(L * 0.5, 0.28, 0), 0.33, 0.27, 4, 9)
	for i in 2:
		var x := R(-L * 0.35, L * 0.35)
		trunk(st, Vector3(x, 0.45, 0), Vector3(x + R(-0.2, 0.2), 0.75, R(0.15, 0.3)), Vector3(x + R(-0.4, 0.4), 0.95, R(0.4, 0.7)), 0.05, 0.015, 2, 4)
	disc(ends, Vector3(-L * 0.5, 0.3, 0), Vector3.LEFT, 0.33)
	disc(ends, Vector3(L * 0.5, 0.28, 0), Vector3.RIGHT, 0.27)
	return [_mesh([[st, "log"], [ends, "cut"]]), 0.6]

## Муравейник: бурый холмик.
func anthill(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	blob(st, Vector3(0, 0.0, 0), Vector3(0.7, 0.65, 0.7), 0.6)
	return [_mesh([[st, "anthill"]]), 0.6]

## Сухая ель: голый ствол с короткими серыми сучьями.
func dead_tree(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var H := R(6.0, 10.0)
	trunk(st, Vector3.ZERO, Vector3(R(-0.3, 0.3), H * 0.5, R(-0.3, 0.3)), Vector3(R(-0.4, 0.4), H, R(-0.4, 0.4)), 0.22, 0.04, 3, 6)
	var y := 1.5
	while y < H - 0.5:
		var a := R(0, TAU)
		var d := Vector3(cos(a), R(-0.3, 0.1), sin(a)).normalized()
		var L := (1.0 - y / H) * 1.8 + 0.3
		trunk(st, Vector3(0, y, 0), Vector3(0, y, 0) + d * L * 0.5, Vector3(0, y, 0) + d * L + Vector3(0, -0.2, 0), 0.04, 0.01, 1, 4)
		y += R(0.5, 0.9)
	return [_mesh([[st, "bark_dead"]]), H]


# ---------- лесной хлам и новые растения ----------

## Поваленное дерево вдоль +X. mode 0 — вывернуто с корнем (корневая тарелка с землёй),
## mode 1 — переломлено: торчит обломок-пень с щепой, ствол лежит рядом.
## Возвращает [mesh, длина, радиус у комля].
func fallen(seed_v: int, mode: int) -> Array:
	rng.seed = seed_v
	var bk := _st()
	var dr := _st()
	var soil := _st()
	var L := R(9.0, 13.0)
	var r0 := R(0.26, 0.36)
	var x0 := 0.0
	if mode == 0:
		# корневая тарелка: стоящий на ребре диск земли и корни веером
		# корневой ком: толстая неровная лепёшка земли с комьями по краю, корни торчат во все стороны
		var rp := R(1.1, 1.5)
		var c0 := Vector3(-0.25, rp * 0.6, 0)
		blob(soil, c0, Vector3(0.45, rp * 0.85, rp * 0.9), R(0.3, 0.7))
		blob(soil, c0 + Vector3(-0.2, -rp * 0.15, R(-0.2, 0.2)), Vector3(0.35, rp * 0.6, rp * 0.7), R(0.2, 0.6))
		for i in 7:
			var a := TAU * i / 7.0 + R(-0.3, 0.3)
			var d := Vector3(0, cos(a), sin(a))
			blob(soil, c0 + d * rp * R(0.65, 0.85) + Vector3(R(-0.3, 0.1), 0, 0), Vector3(0.25, 0.25, 0.25) * R(0.7, 1.3), R(0.2, 0.8))
		for i in 18:
			var a := TAU * i / 18.0 + R(-0.15, 0.15)
			var d := Vector3(R(-0.5, 0.2), cos(a), sin(a)).normalized()
			var e := c0 + d * rp * R(1.1, 1.7)
			e.y = maxf(e.y, 0.0)
			trunk(dr, c0 + d * rp * 0.5, c0 + d * rp * 0.9 + Vector3(R(-0.3, 0.2), R(-0.2, 0.1), 0), e, R(0.05, 0.1), 0.01, 2, 4)
		# в земле под комлем — яма, у края свисают тонкие корешки
		for i in 6:
			var p := c0 + Vector3(-0.3, R(-rp * 0.6, rp * 0.4), R(-rp * 0.7, rp * 0.7))
			trunk(dr, p, p + Vector3(-0.1, -0.25, 0), p + Vector3(-0.15, -R(0.4, 0.7), R(-0.1, 0.1)), 0.025, 0.006, 2, 3)
		x0 = 0.2
	else:
		# обломок: пень 1–2 м со щепой по краю
		var sh := R(1.0, 2.0)
		trunk(bk, Vector3(-0.5, -0.2, 0), Vector3(-0.5, sh * 0.5, 0), Vector3(-0.5, sh, 0), r0 * 1.1, r0, 2, 8)
		for i in 7:
			var a := TAU * i / 7.0
			var d := Vector3(cos(a), 0, sin(a)) * r0 * 0.8
			trunk(dr, Vector3(-0.5, sh, 0) + d, Vector3(-0.5, sh + 0.2, 0) + d * 0.8, Vector3(-0.5, sh + R(0.25, 0.7), 0) + d * 0.4, 0.06, 0.005, 1, 3)
		x0 = 0.3
	# ствол: комель чуть приподнят, вершина лежит на земле
	var yb := r0 + (0.35 if mode == 0 else 0.2)
	trunk(bk, Vector3(x0, yb, 0), Vector3(x0 + L * 0.5, r0 * 0.9 + 0.08, R(-0.3, 0.3)), Vector3(x0 + L, 0.12, R(-0.5, 0.5)), r0, 0.07, 6, 8)
	if mode == 1:
		for i in 6:
			var a := TAU * i / 6.0
			var d := Vector3(0, cos(a), sin(a)) * r0 * 0.8
			trunk(dr, Vector3(x0, yb, 0) + d, Vector3(x0 - 0.2, yb, 0) + d * 0.8, Vector3(x0 - R(0.3, 0.6), yb, 0) + d * 0.3, 0.06, 0.005, 1, 3)
	# обломанные сухие сучья, часть упирается в землю
	var n := rng.randi_range(9, 14)
	for i in n:
		var t := R(0.3, 0.95)
		var p := Vector3(x0 + L * t, lerpf(yb, 0.12, t) + r0 * (1.0 - t) * 0.3, 0)
		var a := R(-PI * 0.9, PI * 0.9)
		var d := Vector3(R(0.1, 0.5), cos(a), sin(a)).normalized()
		var bl := R(0.4, 1.6) * (1.2 - t * 0.6)
		var e := p + d * bl
		e.y = maxf(e.y, -0.1)
		trunk(dr, p, (p + e) * 0.5 + Vector3(0, 0.05, 0), e, 0.045, 0.012, 1, 4)
	return [_mesh([[bk, "log"], [dr, "bark_dead" if mode == 1 else "roots"], [soil, "anthill"]]), L, r0, yb, x0]

## Сухостой-обломок: обгоревший или серый ствол 2–5 м с рваной вершиной.
func snag(seed_v: int, burnt: bool) -> Array:
	rng.seed = seed_v
	var st := _st()
	var H := R(2.0, 5.5)
	var r := R(0.18, 0.3)
	trunk(st, Vector3(0, -0.2, 0), Vector3(R(-0.1, 0.1), H * 0.5, R(-0.1, 0.1)), Vector3(R(-0.2, 0.2), H, R(-0.2, 0.2)), r, r * 0.7, 3, 7)
	for i in 6:
		var a := TAU * i / 6.0
		var d := Vector3(cos(a), 0, sin(a)) * r * 0.6
		trunk(st, Vector3(0, H, 0) + d, Vector3(0, H + 0.2, 0) + d, Vector3(0, H + R(0.2, 0.8), 0) + d * 0.3, 0.05, 0.005, 1, 3)
	for i in rng.randi_range(2, 5):
		var y := R(0.8, H - 0.3)
		var a := R(0, TAU)
		var d := Vector3(cos(a), R(-0.2, 0.2), sin(a))
		trunk(st, Vector3(0, y, 0), Vector3(0, y, 0) + d * 0.3, Vector3(0, y, 0) + d * R(0.4, 0.9), 0.04, 0.01, 1, 3)
	return [_mesh([[st, "burnt" if burnt else "bark_dead"]]), H]

## Бурелом: несколько тонких стволов крест-накрест.
func windfall(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	for i in rng.randi_range(3, 5):
		var a := R(0, PI)
		var d := Vector3(cos(a), 0, sin(a))
		var L := R(3.0, 6.0)
		var y0 := R(0.1, 0.9)
		var c := Vector3(R(-1, 1), 0, R(-1, 1))
		trunk(st, c - d * L * 0.5 + Vector3(0, y0, 0), c + Vector3(0, y0 * 0.6 + 0.1, 0), c + d * L * 0.5 + Vector3(0, 0.1, 0), R(0.1, 0.17), 0.05, 3, 6)
		for k in 3:
			var p := c + d * R(-L * 0.4, L * 0.4) + Vector3(0, y0 * 0.5, 0)
			var e := p + Vector3(R(-0.6, 0.6), R(0.2, 0.8), R(-0.6, 0.6))
			trunk(st, p, (p + e) * 0.5, e, 0.03, 0.01, 1, 3)
	return [_mesh([[st, "bark_dead"]]), 1.0]

## Низкий куст с вкраплениями: шиповник (красные плоды), ольха (тёмный, высокий).
func shrub(seed_v: int, kind: String) -> Array:
	rng.seed = seed_v
	var fl := _st()
	var bk := _st()
	var dots := _st()
	cards = null if lod else _st()
	var tall := 1.8 if kind == "alder" else 1.0
	# Shrubs now grow as overlapping, attached branch fans with lower side
	# foliage and irregular upper crowns instead of isolated round blobs.
	var count := rng.randi_range(5, 7) if kind == "alder" else rng.randi_range(4, 6)
	for i in count:
		var a := R(0, TAU)
		var d := R(0.18, 0.72)
		var base := Vector3(cos(a) * 0.10, 0.02, sin(a) * 0.10)
		var mid := Vector3(cos(a) * d * 0.52, R(0.32, 0.62) * tall, sin(a) * d * 0.52)
		var c := Vector3(cos(a) * d, R(0.55, 0.92) * tall, sin(a) * d)
		trunk(bk, base, mid, c, 0.045, 0.015, 2, 4)
		for j in 2:
			var t := 0.42 + j * 0.28
			var side_a := a + (1.0 if j == 0 else -1.0) * R(0.45, 0.9)
			var side := mid.lerp(c, t) + Vector3(cos(side_a), R(-0.06, 0.16), sin(side_a)) * R(0.16, 0.30)
			leafblob(fl, cards, side, Vector3(R(0.24, 0.38), R(0.20, 0.32) * tall, R(0.24, 0.38)), R(0.35, 1.0))
		leafblob(fl, cards, c, Vector3(R(0.32, 0.48), R(0.28, 0.38) * tall, R(0.32, 0.48)), R(0.3, 1.0))
	if kind == "rose":
		for i in 24:
			var a := R(0, TAU)
			dot(dots, Vector3(cos(a) * R(0.3, 0.7), R(0.3, 0.9), sin(a) * R(0.3, 0.7)), Vector3(0.04, 0.055, 0.04), R(0.5, 1.0))
	return [_mesh([[fl, kind], [cards, kind + "_card"], [bk, "bark_dead"], [dots, "berry"]]), tall]

## Черёмуха: небольшое дерево в белом цвету.
func cherry(seed_v: int) -> Array:
	rng.seed = seed_v
	var bk := _st()
	var fl := _st()
	var gr := _st()
	cards = null if lod else _st()
	var H := R(3.5, 5.5)
	for t in rng.randi_range(2, 3):
		var a := R(0, TAU)
		var top := Vector3(cos(a) * R(0.6, 1.2), H * R(0.85, 1.0), sin(a) * R(0.6, 1.2))
		trunk(bk, Vector3(cos(a) * 0.1, 0, sin(a) * 0.1), top * 0.5 + Vector3(R(-0.2, 0.2), 0, R(-0.2, 0.2)), top, 0.09, 0.03, 3, 5)
		for k in 3:
			var c := top * R(0.6, 1.0) + Vector3(R(-0.8, 0.8), R(-0.3, 0.4), R(-0.8, 0.8))
			blob(gr, c, Vector3(0.8, 0.6, 0.8), R(0.3, 0.9))
			leafblob(fl, cards, c + Vector3(0, 0.15, 0), Vector3(0.75, 0.55, 0.75), R(0.5, 1.0))
	return [_mesh([[bk, "bark_dead"], [gr, "alder"], [fl, "cherry"], [cards, "cherry_card"]]), H]

## Черничник-брусничник: низкая плотная куртинка с ягодами.
func bilberry(seed_v: int) -> Array:
	return leafy_patch(seed_v, "bilberry", "berry", 14, 0.28)

## Моховая кочка (на болоте — с пучком осоки сверху).
func hummock(seed_v: int) -> Array:
	rng.seed = seed_v
	var core := _st()
	var cd: SurfaceTool = null if lod else _st()
	var g := _st()
	# Болотная кочка как отдельный объем: широкий торфяной низ, две моховые
	# подушки и небольшой неровный верх. Не плоская зелёная шайба.
	var w := R(0.42, 0.66)
	moss_pad(core, cd, Vector3(0, 0.10, 0), Vector3(w, R(0.38, 0.56), w))
	for i in rng.randi_range(2, 3):
		var a := R(0.0, TAU)
		var d := R(0.18, 0.36)
		var p := Vector3(cos(a) * d, R(0.16, 0.25), sin(a) * d)
		moss_pad(core, cd, p, Vector3(R(0.22, 0.34), R(0.12, 0.20), R(0.22, 0.34)))
	# Небольшой пучок осоки и хвоща, направленные в разные стороны.
	for k in rng.randi_range(8, 12):
		var a := R(0, TAU)
		var o := Vector3(cos(a), 0, sin(a))
		var b := o * R(0.05, 0.16) + Vector3(0, 0.20, 0)
		var h := R(0.26, 0.48)
		trunk(g, b, b + o * R(0.08, 0.16) + Vector3(0, h * 0.55, 0), b + o * R(0.14, 0.30) + Vector3(0, h, 0), 0.014, 0.003, 2, 3)
	return [_mesh([[core, "moss"], [cd, "moss_card"], [g, "horsetail"]]), 0.5]

## Хвощ: пучок тонких зелёных стеблей с мутовками.
func horsetail(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var wh := _st()
	for i in rng.randi_range(9, 14):
		var a := R(0, TAU)
		var d := R(0, 0.35)
		var b := Vector3(cos(a) * d, 0, sin(a) * d)
		var h := R(0.4, 0.8)
		var lean := Vector3(R(-0.08, 0.08), 0, R(-0.08, 0.08))
		trunk(st, b, b + lean * 0.5 + Vector3(0, h * 0.5, 0), b + lean + Vector3(0, h, 0), 0.012, 0.005, 2, 3)
		for k in 2:
			var y := h * (0.35 + k * 0.25)
			dot(wh, b + lean * (y / h) + Vector3(0, y, 0), Vector3(0.06, 0.015, 0.06), R(0.4, 1.0))
	return [_mesh([[st, "horsetail"], [wh, "horsetail"]]), 0.8]

## Иван-чай: высокие стебли с розовыми свечами соцветий.
func fireweed(seed_v: int) -> Array:
	rng.seed = seed_v
	var stl := _st()
	var fl := _st()
	var lv := _st()
	for i in rng.randi_range(5, 9):
		var a := R(0, TAU)
		var d := R(0, 0.45)
		var b := Vector3(cos(a) * d, 0, sin(a) * d)
		var h := R(0.9, 1.5)
		trunk(stl, b, b + Vector3(R(-0.05, 0.05), h * 0.5, R(-0.05, 0.05)), b + Vector3(0, h, 0), 0.015, 0.008, 2, 3)
		dot(lv, b + Vector3(0, h * 0.4, 0), Vector3(0.12, 0.2, 0.12), R(0.3, 0.8))
		dot(fl, b + Vector3(0, h * 0.85, 0), Vector3(0.07, 0.22, 0.07), R(0.4, 1.0))
	return [_mesh([[stl, "horsetail"], [lv, "horsetail"], [fl, "fireweed"]]), 1.3]

## Кедровый стланик: стелющиеся по камням ветви с хвойными подушками.
func stlanik(seed_v: int) -> Array:
	rng.seed = seed_v
	var bk := _st()
	var fl := _st()
	cards = null if lod else _st()
	for i in rng.randi_range(4, 6):
		var a := R(0, TAU)
		var d := Vector3(cos(a), 0, sin(a))
		var L := R(1.5, 3.0)
		var e := d * L + Vector3(0, R(0.6, 1.2), 0)
		trunk(bk, Vector3(0, 0.1, 0), d * L * 0.5 + Vector3(0, 0.15, 0), e, 0.08, 0.03, 2, 5)
		leafblob(fl, cards, e, Vector3(R(0.7, 1.0), R(0.4, 0.6), R(0.7, 1.0)), R(0.3, 1.0))
		leafblob(fl, cards, d * L * 0.55 + Vector3(0, 0.5, 0), Vector3(0.6, 0.4, 0.6), R(0.3, 1.0))
	return [_mesh([[bk, "bark"], [fl, "cedar"], [cards, "cedar_card"]]), 1.2]


## Сколы камня: 7–10 случайных плоскостей срезают сферу — грани и рёбра вместо «пластилина».
func _cuts() -> Array:
	var out: Array = []
	for i in rng.randi_range(9, 13):
		var n := Vector3(R(-1, 1), R(-0.3, 1), R(-1, 1)).normalized()
		out.append([n, R(0.66, 0.9)])
	return out

func _chisel(p: Vector3, cuts: Array) -> Vector3:
	var w := p
	for c in cuts:
		var n: Vector3 = c[0]
		var d: float = c[1]
		var e := w.dot(n)
		if e > d:
			w -= n * (e - d)
	return w

## Низкая куртина кустарничков: прутики и листва мазками (не гладкие капли).
func leafy_patch(seed_v: int, kind: String, berry: String, n_dots: int, h: float) -> Array:
	rng.seed = seed_v
	var fl := _st()
	var bk := _st()
	var ds := _st()
	cards = null if lod else _st()
	for i in rng.randi_range(4, 7):
		var a := R(0, TAU)
		var d := R(0.0, 0.8)
		var c := Vector3(cos(a) * d, h * R(0.55, 0.8), sin(a) * d)
		trunk(bk, Vector3(c.x, 0, c.z), Vector3(c.x, h * 0.3, c.z), c, 0.012, 0.006, 1, 3)
		leafblob(fl, cards, c, Vector3(R(0.18, 0.3), h * 0.45, R(0.18, 0.3)), R(0.2, 1.0))
	for i in n_dots:
		var a := R(0, TAU)
		var d := R(0.0, 0.9)
		dot(ds, Vector3(cos(a) * d, h * R(0.6, 1.0), sin(a) * d), Vector3.ONE * 0.035, R(0.4, 1.0))
	var parts: Array = [[fl, kind], [cards, kind + "_card"], [bk, "bark_dead"]]
	if n_dots > 0:
		parts.append([ds, berry])
	return [_mesh(parts), h]

## Подушка мха на камне, колоде или пне: мазки, а не гладкий наплыв.
func moss_pad(core: SurfaceTool, cd: SurfaceTool, c: Vector3, sc: Vector3) -> void:
	var was := cards
	cards = cd
	leafblob(core, cards, c, Vector3(sc.x, sc.y * 0.5, sc.z), R(0.3, 1.0))
	cards = was

# ---------- ещё 25 элементов тайги ----------

## Мшистый валун: глыба с подушками мха и пятнами лишайника сверху.
func mossrock(seed_v: int) -> Array:
	var r: Array = rock(seed_v)
	var mesh: ArrayMesh = r[0]
	var sc: Vector3 = r[2]
	var core := _st()
	var cd: SurfaceTool = null if lod else _st()
	for i in rng.randi_range(2, 3):
		var a := R(0, TAU)
		var d := R(0.0, 0.4)
		moss_pad(core, cd, Vector3(cos(a) * d * sc.x, sc.y * 0.8, sin(a) * d * sc.z), Vector3(R(0.25, 0.4), 0.12, R(0.25, 0.4)))
	core.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mats["moss"])
	if cd != null:
		cd.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats["moss_card"])
	return r

## Расколотый валун: две половины с щелью.
func split_rock(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var verts: Array = _ico[0]
	var faces: Array = _ico[1]
	var sc := Vector3(R(1.0, 1.4), R(0.6, 0.9), R(0.9, 1.2))
	var off := R(0, 50)
	var cuts := _cuts()
	for half in [-1.0, 1.0]:
		var pts: Array = []
		for p in verts:
			var q: Vector3 = p
			var n := 1.0 + 0.2 * sin(q.x * 2.3 + off) * sin(q.z * 1.9 + off)
			var w := _chisel(q * n, cuts) * sc
			w.x = w.x * 0.5 + half * 0.5 * sc.x * 0.55
			if w.y < -0.1:
				w.y = -0.1 + (w.y + 0.1) * 0.3
			pts.append(w)
		for tri in faces:
			var shade := R(0.0, 1.0)
			for k in [0, 2, 1]:
				st.set_color(Color(shade, 0, 0, 1))
				st.set_normal(verts[tri[k]])
				st.add_vertex(pts[tri[k]])
	return [_mesh([[st, "rock"]]), sc.y, sc]

## Осыпь: куча мелких камней.
func scree(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var verts: Array = _ico0[0]
	var faces: Array = _ico0[1]
	for i in rng.randi_range(8, 14):
		var a := R(0, TAU)
		var d := sqrt(R(0, 1)) * 1.4
		var c := Vector3(cos(a) * d, 0, sin(a) * d)
		var s := R(0.15, 0.45) * (1.3 - d * 0.4)
		c.y = s * 0.3 + (1.4 - d) * 0.15
		var sh := R(0.0, 1.0)
		for tri in faces:
			for k in [0, 2, 1]:
				var v: Vector3 = verts[tri[k]]
				st.set_color(Color(sh, 0, 0, 1))
				st.set_normal(v)
				st.add_vertex(c + v * Vector3(s, s * 0.7, s * R(0.8, 1.2)))
	return [_mesh([[st, "rock"]]), 0.6, Vector3(1.4, 0.4, 1.4)]

## Скальный выход: широкая плоская плита коренной породы в траве, с мхом.
func outcrop(seed_v: int) -> Array:
	return rock(seed_v)

## Пень: старый трухлявый (с дуплом-провалом) или с опятами.
func stump2(seed_v: int, mush: bool) -> Array:
	rng.seed = seed_v
	var st := _st()
	var cut := _st()
	var fu := _st()
	var top := _st()
	var h := R(0.4, 0.8)
	trunk(st, Vector3(0, -0.1, 0), Vector3(0, h * 0.5, 0), Vector3(0, h, 0), R(0.35, 0.45), 0.3, 2, 9)
	for i in 4:
		var a := TAU * i / 4 + R(-0.4, 0.4)
		var d := Vector3(cos(a), 0, sin(a))
		trunk(st, d * 0.25 + Vector3(0, 0.25, 0), d * 0.6 + Vector3(0, 0.05, 0), d * R(0.9, 1.2) + Vector3(0, -0.12, 0), 0.13, 0.04, 2, 5)
	# неровный слом сверху: зубцы щепы
	disc(cut, Vector3(0, h - 0.04, 0), Vector3.UP, 0.29)
	for i in 6:
		var a := TAU * i / 6.0 + R(-0.2, 0.2)
		var p := Vector3(cos(a) * 0.24, h - 0.05, sin(a) * 0.24)
		trunk(st, p, p + Vector3(0, R(0.05, 0.15), 0), p + Vector3(0, R(0.1, 0.25), 0), 0.06, 0.005, 1, 3)
	if mush:
		for i in rng.randi_range(10, 16):
			var a := R(0, TAU)
			var y := R(0.05, h * 0.8)
			var p := Vector3(cos(a) * 0.36, y, sin(a) * 0.36)
			trunk(fu, p, p + Vector3(cos(a) * 0.03, 0.04, sin(a) * 0.03), p + Vector3(cos(a) * 0.05, 0.08, sin(a) * 0.05), 0.012, 0.01, 1, 3)
			disc(top, p + Vector3(cos(a) * 0.05, 0.09, sin(a) * 0.05), Vector3.UP, 0.045, 7)
			disc(top, p + Vector3(cos(a) * 0.05, 0.088, sin(a) * 0.05), Vector3.DOWN, 0.045, 7)
		return [_mesh([[st, "bark_dead"], [cut, "log"], [fu, "stem"], [top, "cap_brown"]]), h]
	return [_mesh([[st, "bark_dead"], [cut, "log"]]), h]

## Сухая берёза или сухостой с грибами-трутовиками.
func fungus_snag(seed_v: int, birch_bark: bool) -> Array:
	rng.seed = seed_v
	var st := _st()
	var fu := _st()
	var H := R(3.5, 7.0)
	var r := R(0.14, 0.24)
	trunk(st, Vector3(0, -0.2, 0), Vector3(R(-0.2, 0.2), H * 0.5, R(-0.2, 0.2)), Vector3(R(-0.3, 0.3), H, R(-0.3, 0.3)), r, r * 0.6, 3, 7)
	for i in rng.randi_range(3, 6):
		var y := R(0.6, H * 0.8)
		var a := R(0, TAU)
		var p := Vector3(cos(a) * r * 0.95, y, sin(a) * r * 0.95)
		dot(fu, p + Vector3(cos(a), 0, sin(a)) * 0.08, Vector3(0.16, 0.05, 0.16), R(0.3, 1.0))
	for i in rng.randi_range(1, 3):
		var y := R(H * 0.5, H)
		var a := R(0, TAU)
		var d := Vector3(cos(a), R(0.0, 0.4), sin(a))
		trunk(st, Vector3(0, y, 0), Vector3(0, y, 0) + d * 0.5, Vector3(0, y, 0) + d * R(0.8, 1.5), 0.05, 0.01, 1, 4)
	return [_mesh([[st, "bark_birch" if birch_bark else "bark_dead"], [fu, "bracket"]]), H]

## Мшистая колода: старое бревно, затянутое мхом.
func mosslog(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var ends := _st()
	var core := _st()
	var cd: SurfaceTool = null if lod else _st()
	var L := R(4.0, 7.0)
	var r := R(0.22, 0.34)
	trunk(st, Vector3(-L * 0.5, r * 0.8, 0), Vector3(0, r * 0.85, R(-0.2, 0.2)), Vector3(L * 0.5, r * 0.7, 0), r, r * 0.8, 4, 8)
	disc(ends, Vector3(-L * 0.5, r * 0.8, 0), Vector3.LEFT, r)
	disc(ends, Vector3(L * 0.5, r * 0.7, 0), Vector3.RIGHT, r * 0.8)
	for i in rng.randi_range(2, 4):
		var x := R(-L * 0.4, L * 0.4)
		moss_pad(core, cd, Vector3(x, r * 1.6, 0), Vector3(R(0.3, 0.5), 0.1, r * 0.8))
	return [_mesh([[st, "log"], [ends, "cut"], [core, "moss"], [cd, "moss_card"]]), L, r]

## Низкая куртина: багульник, морошка, ягель, сфагнум, черника, брусника (вид — материал и точки).
func low_patch(seed_v: int, mat: String, dots_mat: String, n_dots: int, h: float) -> Array:
	return leafy_patch(seed_v, mat, dots_mat, n_dots, maxf(h, 0.18))

## Пушица: пучки с белыми ватными головками.
func cotton(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var hd := _st()
	for i in rng.randi_range(10, 16):
		var a := R(0, TAU)
		var d := R(0, 0.5)
		var b := Vector3(cos(a) * d, 0, sin(a) * d)
		var h := R(0.3, 0.55)
		trunk(st, b, b + Vector3(R(-0.03, 0.03), h * 0.5, R(-0.03, 0.03)), b + Vector3(R(-0.05, 0.05), h, R(-0.05, 0.05)), 0.008, 0.004, 1, 3)
		dot(hd, b + Vector3(0, h + 0.03, 0), Vector3(0.045, 0.05, 0.045), R(0.6, 1.0))
	return [_mesh([[st, "horsetail"], [hd, "white"]]), 0.6]

## Луговые цветы: колокольчики или ромашки.
func flowers(seed_v: int, col: String) -> Array:
	rng.seed = seed_v
	var st := _st()
	var hd := _st()
	for i in rng.randi_range(8, 14):
		var a := R(0, TAU)
		var d := R(0, 0.6)
		var b := Vector3(cos(a) * d, 0, sin(a) * d)
		var h := R(0.25, 0.5)
		trunk(st, b, b + Vector3(0, h * 0.5, 0), b + Vector3(R(-0.04, 0.04), h, R(-0.04, 0.04)), 0.008, 0.005, 1, 3)
		dot(hd, b + Vector3(0, h, 0), Vector3(0.05, 0.03, 0.05), R(0.5, 1.0))
	return [_mesh([[st, "horsetail"], [hd, col]]), 0.5]

## Дудник у воды: высокие стебли с белыми зонтиками.
func angelica(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var lv := _st()
	var hd := _st()
	for i in rng.randi_range(3, 5):
		var a := R(0, TAU)
		var b := Vector3(cos(a) * R(0, 0.4), 0, sin(a) * R(0, 0.4))
		var h := R(1.2, 1.9)
		trunk(st, b, b + Vector3(R(-0.05, 0.05), h * 0.5, R(-0.05, 0.05)), b + Vector3(0, h, 0), 0.02, 0.012, 2, 4)
		dot(lv, b + Vector3(0, h * 0.3, 0), Vector3(0.35, 0.1, 0.35), R(0.3, 0.8))
		dot(hd, b + Vector3(0, h + 0.02, 0), Vector3(0.18, 0.04, 0.18), R(0.6, 1.0))
	return [_mesh([[st, "horsetail"], [lv, "fern"], [hd, "white"]]), 1.8]

## Куча хвороста: сложенные ветки (у старых стоянок, на гари).
func brushpile(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	for i in rng.randi_range(12, 18):
		var a := R(0, PI)
		var d := Vector3(cos(a), R(0.0, 0.25), sin(a))
		var L := R(1.0, 2.4)
		var c := Vector3(R(-0.4, 0.4), R(0.05, 0.6), R(-0.4, 0.4))
		trunk(st, c - d * L * 0.5, c + Vector3(0, 0.05, 0), c + d * L * 0.5, R(0.03, 0.06), 0.015, 1, 4)
	return [_mesh([[st, "bark_dead"]]), 0.8]

## Лисички: россыпь оранжевых грибов.
func chanterelles(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	var cp := _st()
	for i in rng.randi_range(5, 9):
		var a := R(0, TAU)
		var b := Vector3(cos(a) * R(0, 0.35), 0, sin(a) * R(0, 0.35))
		var h := R(0.04, 0.08)
		trunk(st, b, b + Vector3(0, h * 0.5, 0), b + Vector3(0, h, 0), 0.012, 0.018, 1, 4)
		dot(cp, b + Vector3(0, h, 0), Vector3(0.04, 0.015, 0.04), R(0.5, 1.0))
	return [_mesh([[st, "orange"], [cp, "orange"]]), 0.1]

## Шишки и опавшая хвоя под елью.
func cones(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	for i in rng.randi_range(8, 14):
		var a := R(0, TAU)
		var d := R(0, 1.2)
		var p := Vector3(cos(a) * d, 0.03, sin(a) * d)
		var ax := Vector3(cos(R(0, TAU)), 0, sin(R(0, TAU)))
		trunk(st, p - ax * 0.05, p, p + ax * 0.05, 0.025, 0.012, 1, 4)
	return [_mesh([[st, "cones"]]), 0.05]

## Кости лося: череп с рогом и рёбра (у волчьих мест).
func bones(seed_v: int) -> Array:
	rng.seed = seed_v
	var st := _st()
	trunk(st, Vector3(-0.3, 0.1, 0), Vector3(0, 0.15, 0), Vector3(0.25, 0.1, 0), 0.08, 0.05, 2, 5)
	trunk(st, Vector3(0.0, 0.18, 0), Vector3(0.1, 0.4, 0.2), Vector3(0.3, 0.5, 0.45), 0.04, 0.02, 2, 4)
	for i in 7:
		var x := -1.2 + i * 0.18
		trunk(st, Vector3(x, 0.03, -0.1), Vector3(x + 0.05, 0.28, 0.15), Vector3(x + 0.08, 0.05, 0.4), 0.02, 0.012, 2, 3)
	return [_mesh([[st, "stem"]]), 0.4]

# ---------- GLB-модели в живописном стиле (models/environment) ----------
const MODEL_DIR := "res://models/environment/"

## порода → [файл, вариантов, базовый масштаб, материал коры, материал кроны].
## Цвета, мазки, свет, снег, осень и растворение дают шейдеры игры (paint/*), а не текстуры GLB.
const MODEL_KINDS := {
	"spruce": ["taiga_spruce.glb", 6, 1.0, "bark", "spruce"],
	"fir": ["taiga_spruce.glb", 5, 1.3, "bark", "fir"],
	"pine": ["taiga_pine.glb", 5, 1.0, "bark_pine", "pine"],
	"cedar": ["taiga_cedar.glb", 5, 1.0, "bark", "cedar"],
	"larch": ["taiga_larch.glb", 5, 1.0, "bark", "larch"],
	"birch": ["taiga_birch.glb", 5, 1.1, "bark_birch", "birch"],
	"aspen": ["taiga_aspen.glb", 5, 1.0, "bark_aspen", "leaf"],
	"alder": ["taiga_alder.glb", 5, 0.55, "bark", "alder"],
	"bush": ["taiga_bush.glb", 5, 0.75, "bark", "bush"],
	"fern": ["taiga_fern.glb", 4, 0.85, "bark", "fern"],
	"reeds": ["taiga_reed.glb", 4, 0.8, "bark", "reed_glb"],
	"fireweed": ["taiga_flower.glb", 4, 0.9, "bark", "fireweed"],
	"moss": ["taiga_moss.glb", 4, 0.85, "bark", "moss"],
	"mushroom": ["taiga_mushroom.glb", 4, 0.9, "bark", "cap_red"],
	"flower": ["taiga_flower.glb", 4, 0.9, "bark", "fireweed"],
	"stump": ["taiga_stump.glb", 3, 1.0, "log", "moss"],
	"rock": ["taiga_rock.glb", 6, 1.0, "rock", "moss"],
	"pebble": ["taiga_rock.glb", 4, 0.42, "rock", "moss"],
	"slab": ["taiga_rock.glb", 4, 1.25, "rock", "moss"],
	"split_rock": ["taiga_rock.glb", 4, 1.15, "rock", "moss"],
	"outcrop": ["taiga_rock.glb", 4, 1.65, "rock", "moss"],
	"scree": ["taiga_rock.glb", 5, 0.72, "rock", "moss"],
	"fallen0": ["taiga_fallen_log.glb", 4, 1.0, "log", "moss"],
	"fallen1": ["taiga_fallen_log.glb", 4, 1.15, "log", "moss"],
	"windfall": ["taiga_fallen_log.glb", 5, 1.2, "log", "moss"],
}

## Сезонные копии материалов: у каждого сезонного вида (цветы, грибы, папоротники) свои материалы,
## чтобы uniform show_k прятал только его экземпляры, а не всю кору/листву с таким же материалом.
var season_mats := {}   # вид -> [ShaderMaterial]
var _season_clone := {}

func seasonalize(kind: String, vars: Array) -> void:
	if not season_mats.has(kind):
		season_mats[kind] = []
	for v in vars:
		var m: Mesh = v[0]
		for si in m.get_surface_count():
			var src: Material = m.surface_get_material(si)
			if src == null or not (src is ShaderMaterial):
				continue
			var key := kind + "#" + str(src.get_instance_id())
			if not _season_clone.has(key):
				var c := _clone_mat(src as ShaderMaterial)
				_season_clone[key] = c
				season_mats[kind].append(c)
				fade_list.append(c)
			(m as ArrayMesh).surface_set_material(si, _season_clone[key])

## Копия материала с параметрами. ShaderMaterial.duplicate() в Godot 4.3 сбрасывает параметры шейдера
## (у копии и у оригинала): сезонные виды (папоротник, цветы, кипрей, грибы) теряли свои цвета и
## рисовались цветами шейдера по умолчанию — оранжево-жёлтыми осенью. Параметры переносим вручную.
func _clone_mat(src: ShaderMaterial) -> ShaderMaterial:
	var c := ShaderMaterial.new()
	c.shader = src.shader
	for u: Dictionary in src.shader.get_shader_uniform_list():
		var un := String(u["name"])
		var v: Variant = src.get_shader_parameter(un)
		if v != null:
			c.set_shader_parameter(un, v)
	c.render_priority = src.render_priority
	c.next_pass = src.next_pass
	return c

## Варианты породы из GLB: [[ArrayMesh, высота], ...] или [] если породы нет в таблице.
func model_variants(kind: String) -> Array:
	if not MODEL_KINDS.has(kind):
		return []
	var spec: Array = MODEL_KINDS[kind]
	var out := []
	for i in int(spec[1]):
		var ratio := 1.0
		if lod:
			ratio = LOD_FAR_RATIO.get(kind, 0.3)
		elif REDUCE.has(kind):
			ratio = float(REDUCE[kind])
		var v := model(spec[0], 7000 + i * 31 + kind.hash() % 97, float(spec[2]), spec[3], spec[4], ratio)
		if v.is_empty():
			return []
		# Keep the legacy placement/collision metadata contract while geometry comes from GLB.
		var mesh := v[0] as ArrayMesh
		var bounds: AABB = mesh.get_aabb()
		if kind in ["rock", "pebble", "slab", "split_rock", "outcrop", "scree"]:
			v.append(bounds.size * 0.5)
		elif kind in ["fallen0", "fallen1"]:
			var radius := maxf(bounds.size.y, bounds.size.z) * 0.5
			v = [mesh, bounds.size.x, radius, maxf(0.0, -bounds.position.y), -bounds.position.x]
		out.append(v)
	return out

func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)

## Одна модель: свой масштаб, наклон и скрутка на вариант; материал по имени меша
## (bark / foliage / cut / rock). COLOR.r — оттенок «от тени к свету», COLOR.g — осенняя доля.
## Доля треугольников дальней LOD-версии деревьев (дальше NEAR_R) и упрощение мелкой растительности,
## у которой GLB слишком детальный для вида сверху (папоротник ~10 тыс. треугольников).
const LOD_FAR_RATIO := {"spruce": 0.22, "fir": 0.22, "pine": 0.3, "cedar": 0.28, "larch": 0.24, "birch": 0.22, "aspen": 0.22, "alder": 0.3, "bush": 0.3, "fern": 0.3}
const REDUCE := {"fern": 0.4, "bush": 0.55, "alder": 0.6, "moss": 0.6, "fireweed": 0.6, "flower": 0.6, "mushroom": 0.6, "reeds": 0.7}

## Упрощение поверхности (meshoptimizer через SurfaceTool.generate_lod): вершины сначала сращиваются
## по положению с усреднением нормалей, иначе плоские грани не имеют общих рёбер и не схлопываются.
func _simplify(arr: Array, ratio: float) -> Array:
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty() or ratio >= 0.99:
		return arr
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var remap := {}
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nc := PackedColorArray()
	var nu := PackedVector2Array()
	var map_i := PackedInt32Array()
	map_i.resize(verts.size())
	for i in verts.size():
		var p := verts[i]
		var key := Vector3i(roundi(p.x * 400.0), roundi(p.y * 400.0), roundi(p.z * 400.0))
		if remap.has(key):
			var j: int = remap[key]
			nn[j] += nrm[i]
			map_i[i] = j
		else:
			remap[key] = nv.size()
			map_i[i] = nv.size()
			nv.append(p)
			nn.append(nrm[i])
			nc.append(col[i])
			if not uv.is_empty():
				nu.append(uv[i])
	for i in nn.size():
		nn[i] = nn[i].normalized()
	var ni := PackedInt32Array()
	ni.resize(idx.size())
	for i in idx.size():
		ni[i] = map_i[idx[i]]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_COLOR] = nc
	if not uv.is_empty():
		out[Mesh.ARRAY_TEX_UV] = nu
	out[Mesh.ARRAY_INDEX] = ni
	var st := SurfaceTool.new()
	st.create_from_arrays(out)
	var li: PackedInt32Array = st.generate_lod(0.35, maxi(int(float(ni.size()) * ratio) / 3 * 3, 3))
	if li.size() >= 3 and li.size() < ni.size():
		out[Mesh.ARRAY_INDEX] = li
	return out

func model(file: String, seed_v: int, base_scale: float, bark_mat: String, foliage_mat: String, ratio: float = 1.0) -> Array:
	var packed := load(MODEL_DIR + file) as PackedScene
	if packed == null:
		push_warning("GLB model missing: " + file)
		return []
	var root := packed.instantiate()
	var src: Array = []
	_collect_meshes(root, src)
	rng.seed = seed_v
	var sx := base_scale * R(0.92, 1.1)
	var sy := base_scale * R(0.9, 1.14)
	var lean := Vector2(R(-0.05, 0.05), R(-0.05, 0.05))
	var twist := R(-0.35, 0.35)
	var out := ArrayMesh.new()
	var top := 0.0
	for mi in src:
		var xf: Transform3D = (mi as MeshInstance3D).transform
		var nm := String((mi as MeshInstance3D).name).to_lower()
		var msh: Mesh = (mi as MeshInstance3D).mesh
		for s in msh.get_surface_count():
			var arr := msh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var col := PackedColorArray()
			col.resize(verts.size())
			var s_top := 0.0
			for i in verts.size():
				var p: Vector3 = xf * verts[i]
				var ang := twist * clampf(p.y * 0.12, 0.0, 1.0)
				var q := Vector3(p.x * cos(ang) - p.z * sin(ang), p.y, p.x * sin(ang) + p.z * cos(ang))
				q.x += lean.x * q.y
				q.z += lean.y * q.y
				q = Vector3(q.x * sx, q.y * sy, q.z * sx)
				verts[i] = q
				s_top = maxf(s_top, q.y)
				# Нормаль должна пройти обратное транспонирование всей деформации:
				# исходный GLB transform → индивидуальная скрутка → наклон → масштаб.
				var deform := Basis(Vector3(sx, 0, 0), Vector3(lean.x * sy, sy, lean.y * sy), Vector3(0, 0, sx))
				var full_basis := deform * Basis(Vector3.UP, ang) * xf.basis
				nrm[i] = (full_basis.inverse().transposed() * nrm[i]).normalized()
			top = maxf(top, s_top)
			for i in verts.size():
				var shade := clampf(0.45 + 0.35 * nrm[i].y + 0.3 * (verts[i].y / maxf(s_top, 0.1)) + R(-0.06, 0.06), 0.25, 1.0)
				col[i] = Color(shade, 1.0, 1.0, 1.0)
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = nrm
			arr[Mesh.ARRAY_COLOR] = col
			arr[Mesh.ARRAY_TANGENT] = null
			if ratio < 0.99 and not nm.begins_with("rock"):
				arr = _simplify(arr, ratio)
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var key := bark_mat
			if nm.begins_with("foliage"):
				key = foliage_mat
			elif nm.begins_with("cut"):
				key = "cut"
			elif nm.begins_with("rock"):
				key = "rock"
			out.surface_set_material(out.get_surface_count() - 1, mats[key])
	root.free()
	return [out, top]

## Для галереи: готовый меш модели с теми же материалами.
func model_mesh(kind: String) -> Array:
	if not MODEL_KINDS.has(kind):
		return []
	var spec: Array = MODEL_KINDS[kind]
	return model(spec[0], 7000, float(spec[2]), spec[3], spec[4])
