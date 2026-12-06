extends RefCounted
## Полевая дорога через лес: ~900 м, петляет по самым ровным местам (избегает воды, болот, косогоров).
## Деревья и кусты вдоль неё не растут (main._accept), снег на полотне утрамбован (footprints, канал износа),
## по краям — вешки. Дорога строится один раз из рельефа, поэтому одинакова при каждой загрузке мира.
const CLEAR := 7.0        # м от оси: лес не растёт
const HALF_W := 2.7       # полуширина полотна
const SHOULDER := 8.0     # откос насыпи/выемки, м
const CELL := 2.0
const R_GRID := 14.0
const LIM := 160.0        # дорога не выходит за ±LIM от центра карты
const LEGS := 9
const FORD_Y := -2.45     # дно брода: вода (WATER_Y=-2) глубиной ≈0,45 м

var dense := PackedVector2Array()   # ось дороги через каждый метр
var prof := PackedFloat32Array()    # высота полотна вдоль оси
var start_i := 0                    # индекс «точки старта» в dense
var grid_i := PackedInt32Array()    # ближайшая точка оси для центра ячейки (-1 — дальше R_GRID)
var gn := 0
var gh := 0.0
var on := false                     # включается после построения профиля: тогда main.height() учитывает дорогу
var fords := 0                      # сколько участков брода
var cell := 2.0                     # шаг сетки поиска, м (4 м для мира 3×3 км)
var plats: Array = []               # площадки: [x, z, радиус, высота, откос]
var cgrid := PackedFloat32Array()   # грубая сетка: расстояние до трассы (для сглаживания рельефа вокруг), 16 м
const CG := 16.0
var cgn := 0
var banks := 0                      # сколько участков насыпи через болото/низину

## Дорога ≈3 км «змейкой» из 9 длинных ветвей (вдоль оси z, поперёк русла реки), углы скруглены.
## Рельеф под полотном выравнивается (как грейдер): через реку — брод, через болото и низины — насыпь.
func generate(main: Node3D) -> void:
	var size: float = main.SIZE
	gh = size * 0.5
	gn = int(size / cell) + 1
	var ctl := PackedVector2Array()
	for k in LEGS:
		var x0 := -LIM + (2.0 * LIM / float(LEGS - 1)) * float(k)
		var zs := range(-int(LIM), int(LIM) + 1, 20)
		if k % 2 == 1:
			zs.reverse()
		for z in zs:
			var wob := 7.0 * sin(float(z) * 0.021 + float(k) * 1.9)
			ctl.append(Vector2(x0 + wob, float(z)))
	for _it in 3:
		var nxt := PackedVector2Array()
		nxt.append(ctl[0])
		for i in ctl.size() - 1:
			nxt.append(ctl[i] * 0.75 + ctl[i + 1] * 0.25)
			nxt.append(ctl[i] * 0.25 + ctl[i + 1] * 0.75)
		nxt.append(ctl[ctl.size() - 1])
		ctl = nxt
	dense.clear()
	for i in ctl.size() - 1:
		var a := ctl[i]
		var b := ctl[i + 1]
		var l := a.distance_to(b)
		var t := 0.0
		while t < l:
			dense.append(a.lerp(b, t / l))
			t += 1.0
	_profile(main)
	_pick_start(main)
	_fill_grid()
	on = true

## «Станция» (мир 3×3 км): дорога от южного края карты к полярной станции в 2 км от старта (по прямой) к центру.
## Опорные точки заданы вручную: серпантин по долине, брод через главную реку (z≈0), насыпь через низины.
const STATION_CTL := [
	[0, 1340], [0, 1270], [-35, 1195], [-85, 1110], [-120, 1015], [-100, 925], [-40, 850], [35, 780],
	[105, 705], [135, 610], [95, 520], [10, 455], [-75, 395], [-150, 315], [-170, 215], [-125, 120],
	[-45, 45], [40, -15], [95, -95], [70, -190], [0, -265], [-65, -345], [-65, -440], [-25, -520], [0, -590],
]
const STATION_POS := Vector2(0.0, -665.0)
const START_POS := Vector2(0.0, 1340.0)

func generate_station(main: Node3D) -> void:
	cell = 4.0
	gh = main.world_half()
	gn = int(gh * 2.0 / cell) + 1
	var ctl := PackedVector2Array()
	for p in STATION_CTL:
		ctl.append(Vector2(float(p[0]), float(p[1])))
	for _it in 3:
		var nxt := PackedVector2Array()
		nxt.append(ctl[0])
		for i in ctl.size() - 1:
			nxt.append(ctl[i] * 0.75 + ctl[i + 1] * 0.25)
			nxt.append(ctl[i] * 0.25 + ctl[i + 1] * 0.75)
		nxt.append(ctl[ctl.size() - 1])
		ctl = nxt
	dense.clear()
	for i in ctl.size() - 1:
		var a := ctl[i]
		var b := ctl[i + 1]
		var l := a.distance_to(b)
		var t := 0.0
		while t < l:
			dense.append(a.lerp(b, t / l))
			t += 1.0
	_build_cgrid()
	# площадки: старт и станция — ровные места (высота — по рельефу с приглушёнными хребтами в центре)
	plats = [[START_POS.x, START_POS.y, 40.0, 0.0, 40.0], [STATION_POS.x, STATION_POS.y, 62.0, 0.0, 45.0]]
	for pl in plats:
		pl[3] = main.height(pl[0], pl[1])
	_profile(main)
	# начало и конец дороги — на высоте площадок
	start_i = 0
	_fill_grid()
	on = true

## Расстояние до трассы в грубой сетке (до 160 м): вокруг дороги рельеф смягчается.
func _build_cgrid() -> void:
	cgn = int(gh * 2.0 / CG) + 1
	cgrid.resize(cgn * cgn)
	cgrid.fill(160.0)
	var rr := 10
	for i in range(0, dense.size(), 4):
		var s := dense[i]
		var cx := int((s.x + gh) / CG)
		var cz := int((s.y + gh) / CG)
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				var ix := cx + dx
				var iz := cz + dz
				if ix < 0 or iz < 0 or ix >= cgn or iz >= cgn:
					continue
				var d := (Vector2(ix * CG - gh, iz * CG - gh) - s).length()
				var k := iz * cgn + ix
				if d < cgrid[k]:
					cgrid[k] = d

## Точка на площадке (старт, станция): растительность не растёт.
func in_plat(x: float, z: float) -> bool:
	for pl in plats:
		if Vector2(x - float(pl[0]), z - float(pl[1])).length() < float(pl[2]) * 0.92:
			return true
	return false

## 0..1: насколько близко к трассе (1 на дороге, 0 дальше ~150 м): множитель сглаживания хребтов.
func corridor_k(x: float, z: float) -> float:
	if cgrid.is_empty():
		return 0.0
	var fx := clampf((x + gh) / CG, 0.0, cgn - 1.001)
	var fz := clampf((z + gh) / CG, 0.0, cgn - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * cgn + ix
	var d := lerpf(lerpf(cgrid[i], cgrid[i + 1], tx), lerpf(cgrid[i + cgn], cgrid[i + cgn + 1], tx), tz)
	return 1.0 - smoothstep(35.0, 150.0, d)

func _profile(main: Node3D) -> void:
	var n := dense.size()
	prof.resize(n)
	var tgt := PackedFloat32Array()
	tgt.resize(n)
	var kind := PackedByteArray()
	kind.resize(n)
	for i in n:
		var q := dense[i]
		var h: float = main.height(q.x, q.y)
		var t := h
		if main.river_dist(q.x, q.y) < 31.0:
			t = FORD_Y
			kind[i] = 1
		elif h < main.WATER_Y + 1.0:
			t = main.WATER_Y + 1.1       # насыпь над болотом/низиной/озером
			kind[i] = 2
		tgt[i] = t
	# сглаживание профиля скользящим средним (≈ грейдер: убирает бугры и уступы)
	var cur := tgt
	for _p in 7:
		var nx := PackedFloat32Array()
		nx.resize(n)
		for i in n:
			var s := 0.0
			var c := 0
			for j in range(maxi(0, i - 9), mini(n, i + 10)):
				s += cur[j]
				c += 1
			nx[i] = s / float(c)
		cur = nx
	# предел уклона 0,2: у отвесных скал дорога идёт длинной насыпью/выемкой, а не стеной
	for _k in 3:
		for i in range(1, n):
			cur[i] = clampf(cur[i], cur[i - 1] - 0.2, cur[i - 1] + 0.2)
		for i in range(n - 2, -1, -1):
			cur[i] = clampf(cur[i], cur[i + 1] - 0.2, cur[i + 1] + 0.2)
	prof = cur
	var prev := 0
	for i in n:
		if kind[i] != prev:
			if kind[i] == 1:
				fords += 1
			elif kind[i] == 2:
				banks += 1
		prev = kind[i]

## Старт — ближайшее к центру сухое ровное место на оси (камп не окажется на насыпи в болоте).
func _pick_start(main: Node3D) -> void:
	var best := 1e18
	for i in range(30, dense.size() - 30, 3):
		var q := dense[i]
		var c := q.length() * 0.6
		if prof[i] < main.WATER_Y + 2.0:
			c += 400.0
		c += absf(prof[i + 12] - prof[i - 12]) * 60.0
		if main.zone(q.x, q.y) != 0:
			c += 120.0
		if c < best:
			best = c
			start_i = i

func _fill_grid() -> void:
	grid_i.resize(gn * gn)
	grid_i.fill(-1)
	var bestd := PackedFloat32Array()
	bestd.resize(gn * gn)
	bestd.fill(1e9)
	var rc := int(R_GRID / cell) + 1
	for i in range(0, dense.size(), 2):
		var s := dense[i]
		var cx := int((s.x + gh) / cell)
		var cz := int((s.y + gh) / cell)
		for dz in range(-rc, rc + 1):
			for dx in range(-rc, rc + 1):
				var ix := cx + dx
				var iz := cz + dz
				if ix < 0 or iz < 0 or ix >= gn or iz >= gn:
					continue
				var d := (Vector2(ix * cell - gh, iz * cell - gh) - s).length_squared()
				var k := iz * gn + ix
				if d < bestd[k]:
					bestd[k] = d
					grid_i[k] = i

## Ближайшая точка оси: [расстояние, индекс] (индекс −1, если дальше R_GRID).
func _near(x: float, z: float) -> Vector2:
	var ix := int((x + gh) / cell)
	var iz := int((z + gh) / cell)
	if ix < 0 or iz < 0 or ix >= gn or iz >= gn:
		return Vector2(99.0, -1.0)
	var c := grid_i[iz * gn + ix]
	if c < 0:
		return Vector2(99.0, -1.0)
	var p := Vector2(x, z)
	var bd := 1e9
	var bi := c
	for j in range(maxi(0, c - 4), mini(dense.size(), c + 5)):
		var d := p.distance_squared_to(dense[j])
		if d < bd:
			bd = d
			bi = j
	return Vector2(sqrt(bd), float(bi))

## Расстояние до оси дороги, м (до 25,5; дальше — 25,5).
func dist(x: float, z: float) -> float:
	return minf(_near(x, z).x, 25.5)

## Высота рельефа с учётом полотна: полотно — по профилю, откосы плавно сходят на естественный рельеф.
func mod_h(x: float, z: float, h: float) -> float:
	for pl in plats:
		var dd := Vector2(x - float(pl[0]), z - float(pl[1])).length()
		var pw := 1.0 - smoothstep(float(pl[2]), float(pl[2]) + float(pl[4]), dd)
		if pw > 0.0:
			h = lerpf(h, float(pl[3]), pw)
	var nr := _near(x, z)
	if nr.y < 0.0:
		return h
	var w := 1.0 - smoothstep(HALF_W + 0.8, HALF_W + SHOULDER, nr.x)
	if w <= 0.0:
		return h
	return lerpf(h, prof[int(nr.y)], w)

## Положение и направление оси на расстоянии s метров от точки старта (s<0 — назад).
func at(s: int) -> Dictionary:
	var i := clampi(start_i + s, 3, dense.size() - 4)
	var d := (dense[i + 3] - dense[i - 3]).normalized()
	return {"pos": dense[i], "dir": d, "yaw": atan2(-d.x, -d.y)}

## Утоптанное полотно: канал износа поля footprints (A: 255 — нетронутый снег).
func apply_wear(fdata: PackedByteArray, fn: int, fstep: float, half: float) -> void:
	for iz in fn:
		for ix in fn:
			var d := dist(ix * fstep - half, iz * fstep - half)
			if d > HALF_W * 1.45:
				continue
			var w := 0.85 * (1.0 - smoothstep(HALF_W * 0.7, HALF_W * 1.45, d))
			var k := (iz * fn + ix) * 4 + 3
			var cur := 1.0 - float(fdata[k]) / 255.0
			if w > cur:
				fdata[k] = int(round((1.0 - w) * 255.0))

## Вешки по обеим сторонам через каждые 24 м.
func add_props(main: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 1.7, 0.1)
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.9, 0.42, 0.1)
	mt.roughness = 0.8
	bm.material = mt
	mm.mesh = bm
	var xs: Array = []
	var i := 6
	while i < dense.size() - 6:
		var d := (dense[i + 3] - dense[i - 3]).normalized()
		var nr := Vector2(-d.y, d.x)
		for sg in [-1.0, 1.0]:
			var q: Vector2 = dense[i] + nr * (HALF_W + 1.0) * sg
			var y: float = main.height(q.x, q.y)
			if y > main.WATER_Y + 0.3:
				xs.append(Transform3D(Basis.IDENTITY, Vector3(q.x, y + 0.8, q.y)))
		i += 24
	mm.instance_count = xs.size()
	for k in xs.size():
		mm.set_instance_transform(k, xs[k])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.name = "road_posts"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(mi)
