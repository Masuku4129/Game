extends RefCounted
class_name Road
## Полевая дорога через лес: ~900 м, петляет по самым ровным местам (избегает воды, болот, косогоров).
## Деревья и кусты вдоль неё не растут (main._accept), снег на полотне утрамбован (footprints, канал износа),
## по краям — вешки. Дорога строится один раз из рельефа, поэтому одинакова при каждой загрузке мира.
const RS := preload("res://scripts/route_sites.gd")
var CLEAR := 7.0          # м от оси: лес не растёт (на карте «Станция» шире: просека вдоль трассы)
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
var station_mode := false           # карта «Станция»: колея, снежные валы по краям, места вдоль трассы
var sites: Array = []               # места вдоль трассы (route_sites.plan): [{id, name, kind, pos, yaw, r, ...}]
var spurs: Array = []               # тупиковые ветки: [PackedVector2Array]
var pads: Array = []                # утоптанные площадки у мест: [x, z, r]
var paths: Array = []               # тропы: [PackedVector2Array, полуширина]
# Записи спуров/площадок/троп для trail_k лежат в плоских упакованных массивах (а не в Dictionary из Array из Dictionary):
# trail_k зовут рабочие потоки генерации чанков, а вложенные Variant-контейнеры при чтении из нескольких потоков рушили движок (SIGSEGV).
# ячейка 32 м -> голова списка записей (−1 — пусто); запись: 8 чисел в _ex_val (тип, a…f), следующая — в _ex_next.
var _ex_head := PackedInt32Array()
var _ex_next := PackedInt32Array()
var _ex_val := PackedFloat32Array()
const EX := 32.0
const EX_N := 100                   # ячеек по стороне (±1600 м)
const EX_O := 50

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
	station_mode = true
	CLEAR = 11.0      # просека: деревья не стоят на дороге и ближе 11 м к оси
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
	# места вдоль трассы: площадки, тупик, броды (до рельефа, чтобы вписались в height())
	RS.plan(self, main)
	_station_paths()
	_index_extra()
	# начало и конец дороги — на высоте площадок
	start_i = 0
	_fill_grid()
	on = true


# ---------- карта «Холм» (gen_ver 6): шоссе общего пользования + лесная грунтовка 3,7 км на вершину ----------
const HILL_CTL := [
	[0, 1230], [0, 1180], [104, 1121], [134, 1066], [129, 1012], [84, 957], [8, 903], [-82, 848], [-162, 794], [-210, 739], [-208, 685], [-152, 630], [-50, 575], [77, 521], [202, 466], [296, 412], [338, 357], [316, 303], [235, 248], [113, 194], [-22, 139], [-139, 85], [-213, 30], [-227, -25], [-179, -79], [-81, -134], [44, -188], [167, -243], [262, -297], [310, -352], [305, -406], [253, -461], [174, -515], [89, -570], [21, -625], [-13, -679], [-9, -734], [27, -788], [82, -843], [106, -897], [109, -952], [112, -1006], [115, -1061], [117, -1115], [120, -1170]
]
const HILL_TOP := Vector2(120.0, -1170.0)        # поляна на вершине: центр
const HILL_START := Vector2(-380.0, 1230.0)      # старт героя у обочины шоссе
const ROAD_HALF := 4.0                           # полуширина асфальта, м
var hill_mode := false
var hill_pits: Array = []                        # [x, z, радиус] — ямы с жидкой грязью на колее
var hill_logs: Array = []                        # [x, z, угол, длина, радиус] — брёвна поперёк колеи
var hill_len := 0.0

## Ось шоссе (оно идёт с запада на восток вдоль южной части карты, слегка извиваясь).
static func zroad(x: float) -> float:
	return 1230.0 + 25.0 * sin(x / 300.0)

## 0..1: асфальт шоссе (1 — полотно, 0 — за кромкой).
static func paved_k(x: float, z: float) -> float:
	if absf(x) > 1440.0:
		return 0.0
	return 1.0 - smoothstep(ROAD_HALF - 0.5, ROAD_HALF + 0.5, absf(z - zroad(x)))

## Равнинная полоса вдоль шоссе: рельеф выровнен (используется в main.height()).
static func road_flat_k(x: float, z: float) -> float:
	return 1.0 - smoothstep(14.0, 70.0, absf(z - zroad(x)))

## 0..1: яма с жидкой грязью (колея в этом месте утонула).
func pit_k(x: float, z: float) -> float:
	var k := 0.0
	for p in hill_pits:
		var dx: float = x - float(p[0])
		var dz: float = z - float(p[1])
		var r: float = float(p[2])
		var d2 := dx * dx + dz * dz
		if d2 < r * r:
			k = maxf(k, 1.0 - smoothstep(r * 0.55, r, sqrt(d2)))
	return k

func generate_hill(main: Node3D) -> void:
	station_mode = true
	hill_mode = true
	CLEAR = 9.5
	cell = 4.0
	gh = main.world_half()
	gn = int(gh * 2.0 / cell) + 1
	var ctl := PackedVector2Array()
	for p in HILL_CTL:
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
	hill_len = float(dense.size())
	_build_cgrid()
	var j0 := Vector2(0.0, zroad(0.0))
	plats = [[j0.x, j0.y, 30.0, 0.0, 34.0], [HILL_TOP.x, HILL_TOP.y, 52.0, 0.0, 70.0]]
	for pl in plats:
		pl[3] = main.height(pl[0], pl[1])
	_profile(main)
	_hill_features()
	_index_extra()
	start_i = 0
	_fill_grid()
	on = true

## Препятствия на подъёме: ямы с грязью и брёвна поперёк колеи, через равные промежутки.
func _hill_features() -> void:
	hill_pits.clear()
	hill_logs.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 6606
	var n := dense.size()
	var fr := [0.07, 0.13, 0.20, 0.27, 0.34, 0.41, 0.48, 0.55, 0.62, 0.69, 0.76, 0.83, 0.90]
	for k in fr.size():
		var i := int(float(fr[k]) * n)
		var c := dense[i]
		var d := (dense[mini(i + 3, n - 1)] - dense[maxi(i - 3, 0)]).normalized()
		if k % 3 == 0 or k % 3 == 2:
			hill_pits.append([c.x, c.y, 7.5 + rng.randf() * 3.0])
			hill_pits.append([c.x + d.x * 12.0, c.y + d.y * 12.0, 6.0 + rng.randf() * 2.5])
		if k % 3 == 1:
			var ang := atan2(d.x, d.y) + PI * 0.5 + rng.randf_range(-0.25, 0.25)   # поперёк оси
			hill_logs.append([c.x, c.y, ang, 7.0 + rng.randf() * 2.0, 0.32 + rng.randf() * 0.12])
			if k % 2 == 1:
				hill_logs.append([c.x + d.x * 3.2, c.y + d.y * 3.2, ang + 0.18, 6.5, 0.3])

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
		var dx := x - float(pl[0])
		var dz := z - float(pl[1])
		var rr := float(pl[2]) * 0.92
		if dx * dx + dz * dz < rr * rr:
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
		if main.river_dist(q.x, q.y) < 31.0 and (not hill_mode or h < main.WATER_Y + 4.0):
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
		var ex := x - float(pl[0])
		var ez := z - float(pl[1])
		var rmax := float(pl[2]) + float(pl[4])
		if ex * ex + ez * ez >= rmax * rmax:
			continue
		var dd := sqrt(ex * ex + ez * ez)
		var pw := 1.0 - smoothstep(float(pl[2]), rmax, dd)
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

# ---------- колея, валы и площадки (карта «Станция») ----------

## Тропы во дворе станции: от ворот к двери, к дизельной, метеобудке и мачте.
func _station_paths() -> void:
	var s := STATION_POS
	paths.append([PackedVector2Array([s + Vector2(-2.0, 24.0), s + Vector2(-2.0, 15.0), s + Vector2(-2.0, 5.6)]), 1.3])
	paths.append([PackedVector2Array([s + Vector2(-2.0, 5.6), s + Vector2(-7.0, 6.5), s + Vector2(-9.0, 4.6)]), 0.8])
	paths.append([PackedVector2Array([s + Vector2(-5.0, 5.4), s + Vector2(-9.5, 0.5)]), 0.8])
	paths.append([PackedVector2Array([s + Vector2(0.0, 5.6), s + Vector2(7.0, 6.0), s + Vector2(9.5, 2.0), s + Vector2(9.5, -3.0)]), 0.9])
	pads.append([s.x, s.y + 4.0, 24.0])
	pads.append([START_POS.x - 4.0, START_POS.y - 2.0, 24.0])

func _ex_cell(cx: int, cz: int) -> int:
	var ix := cx + EX_O
	var iz := cz + EX_O
	if ix < 0 or iz < 0 or ix >= EX_N or iz >= EX_N:
		return -1
	return iz * EX_N + ix

## rec — 7 чисел [тип, a, b, c, d, e, f]; кладётся во все ячейки прямоугольника (x0,z0)–(x1,z1).
func _ex_add(rec: Array, x0: float, z0: float, x1: float, z1: float) -> void:
	var id := _ex_next.size()
	for v in rec:
		_ex_val.append(float(v))
	_ex_val.append(0.0)
	_ex_next.append(-1)
	for cx in range(floori(x0 / EX), floori(x1 / EX) + 1):
		for cz in range(floori(z0 / EX), floori(z1 / EX) + 1):
			var c := _ex_cell(cx, cz)
			if c < 0:
				continue
			# одна запись может попасть в много ячеек: у каждой ячейки свой список «узлов» (запись + ссылка)
			var node := _ex_val.size() / 8
			_ex_val.append_array(PackedFloat32Array([-1.0, float(id), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
			_ex_next.append(_ex_head[c])
			_ex_head[c] = node

func _index_extra() -> void:
	_ex_head = PackedInt32Array()
	_ex_head.resize(EX_N * EX_N)
	_ex_head.fill(-1)
	_ex_next = PackedInt32Array()
	_ex_val = PackedFloat32Array()
	for p in pads:
		var r := float(p[2]) + 1.0
		_ex_add([0, float(p[0]), float(p[1]), float(p[2]), 0, 0, 0], float(p[0]) - r, float(p[1]) - r, float(p[0]) + r, float(p[1]) + r)
	for sp in spurs:
		_index_poly(sp, 2.2, 0.75)
	for pa in paths:
		_index_poly(pa[0], float(pa[1]), 0.62)

func _index_poly(pts: PackedVector2Array, hw: float, k: float) -> void:
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var m := hw * 3.2 + 1.0
		_ex_add([1, a.x, a.y, b.x, b.y, hw, k], minf(a.x, b.x) - m, minf(a.y, b.y) - m, maxf(a.x, b.x) + m, maxf(a.y, b.y) + m)

func _lane(d: float, hw: float, k: float) -> Vector2:
	var core := 1.0 - smoothstep(hw * 0.95, hw * 1.25, d)
	var hump := 1.0 - smoothstep(0.3, 1.15, d)          # валик между колеями держит снег чуть дольше
	var w := k * core * (1.0 - 0.4 * hump)
	var verge := (1.0 - smoothstep(hw * 1.25, hw * 1.9, d)) * 0.34 * k
	w = maxf(w, verge)
	var bm := smoothstep(hw * 1.3, hw * 1.9, d) * (1.0 - smoothstep(hw * 2.3, hw * 3.4, d)) * 0.26 * k
	return Vector2(w, bm)

func trail_k(x: float, z: float, rd: float) -> Vector2:
	var out := Vector2.ZERO
	if rd < HALF_W * 3.5:
		out = _lane(rd, HALF_W, 0.9)
	var c := _ex_cell(floori(x / EX), floori(z / EX))
	if c < 0 or _ex_head.size() <= c:
		return out
	var node := _ex_head[c]
	while node >= 0:
		var id := int(_ex_val[node * 8 + 1])
		var o := id * 8
		if int(_ex_val[o]) == 0:
			var d := Vector2(x - _ex_val[o + 1], z - _ex_val[o + 2]).length()
			var rr := _ex_val[o + 3]
			if d < rr:
				out.x = maxf(out.x, 0.6 * (1.0 - smoothstep(rr * 0.65, rr, d)))
		else:
			var a := Vector2(_ex_val[o + 1], _ex_val[o + 2])
			var b := Vector2(_ex_val[o + 3], _ex_val[o + 4])
			var p := Vector2(x, z)
			var ab := b - a
			var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			var ds := p.distance_to(a + ab * tt)
			var hw := _ex_val[o + 5]
			if ds < hw * 3.4:
				var l := _lane(ds, hw, _ex_val[o + 6])
				out.x = maxf(out.x, l.x)
				out.y = maxf(out.y, l.y)
		node = _ex_next[node]
	return out

## Вешки по обеим сторонам через каждые 24 м.
func add_props(main: Node3D) -> void:
	if station_mode:
		return      # карта «Станция»: вешки, ЛЭП и знаки ставит route_sites.gd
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
