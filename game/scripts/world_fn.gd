extends RefCounted
## Крупный мир 10×10 км (gen_ver >= 4): чистые функции от (seed, x, z) без состояния.
## Всё, что здесь считается, не зависит от порядка подгрузки чанков и непрерывно на их стыках:
## чанки лишь выбирают точки, значения берутся отсюда. См. docs/WORLD_10KM_DESIGN.md.
##
## Стартовая область (|x|,|z| <= START_HALF + запас) остаётся прежней: все добавки умножены на far_k()=0.
## Озёра/пруды — по сетке с центром строго внутри ячейки (радиус+запас < полуширины ячейки), поэтому
## для точки достаточно одной ячейки: 1 хэш на запрос.

const HALF := 5000.0              # половина мира, м
const START_HALF := 256.0         # прежний мир 512 м
const FAR0 := 300.0               # с этого расстояния (по Чебышёву) добавки начинают расти
const FAR1 := 560.0               # полностью включены
const WATER_Y := -2.0
const LAKE_CELL := 1000.0
const POND_CELL := 200.0
const BOG_CELL := 64.0

const CREEKS := 8

var seed := 0
var half := HALF                  # половина мира: 5000 (gen_ver 4) или 1500 («Станция», gen_ver 5)
var EDGE0 := 4700.0               # начало скальной стены края мира
var EDGE1 := 4760.0
var EDGE_FOG0 := 4560.0           # туман/бурелом перед стеной
var n_ridge := FastNoiseLite.new()
var n_mount := FastNoiseLite.new()
var n_reg_wet := FastNoiseLite.new()
var n_reg_dry := FastNoiseLite.new()
var n_reg_alp := FastNoiseLite.new()
var n_shape := FastNoiseLite.new()
var creeks: Array = []            # [{x0, p1, p2, p3, w, north, lake: Vector3(x, z, r)}]
var creek_lakes: Array = []       # Vector3(x, z, r): озёра на ручьях (приток в большое озеро)

func setup(map_seed: int, world_half: float = HALF) -> void:
	seed = map_seed
	half = world_half
	if half < 2000.0:   # карта 3×3 км: стена тоньше, дорога подходит к самому краю
		EDGE0 = half - 110.0
		EDGE1 = half - 50.0
		EDGE_FOG0 = half - 230.0
	else:
		EDGE0 = half - 300.0
		EDGE1 = half - 240.0
		EDGE_FOG0 = half - 440.0
	var sc := half / HALF               # масштаб расстановки ручьёв под размер мира
	n_ridge.seed = map_seed + 3101; n_ridge.frequency = 0.00052; n_ridge.fractal_octaves = 3
	n_mount.seed = map_seed + 3203; n_mount.frequency = 0.00030; n_mount.fractal_octaves = 2
	n_reg_wet.seed = map_seed + 3307; n_reg_wet.frequency = 0.00026; n_reg_wet.fractal_octaves = 2
	n_reg_dry.seed = map_seed + 3411; n_reg_dry.frequency = 0.00029; n_reg_dry.fractal_octaves = 2
	n_reg_alp.seed = map_seed + 3517; n_reg_alp.frequency = 0.00033; n_reg_alp.fractal_octaves = 2
	n_shape.seed = map_seed + 3623; n_shape.frequency = 0.012; n_shape.fractal_octaves = 2
	creeks.clear()
	creek_lakes.clear()
	for i in CREEKS:
		var x0 := (-4200.0 + float(i) * 1200.0 + (_rf(i, 11, 5) - 0.5) * 500.0) * sc
		var c := {"x0": x0, "p1": _rf(i, 12, 5) * TAU, "p2": _rf(i, 13, 5) * TAU, "p3": _rf(i, 14, 5) * TAU,
			"w": 3.0 + _rf(i, 15, 5) * 6.0, "north": (i % 2) == 0}
		if absf(x0) < 400.0 * sc + 60.0:
			x0 += (700.0 * sc + 60.0) * (1.0 if x0 >= 0.0 else -1.0)   # не лезем в стартовую область
			c["x0"] = x0
		creeks.append(c)
		# озеро на ручье: на расстоянии 900..3600 м от реки
		if _rf(i, 16, 5) < 0.85:
			var zl := (900.0 + _rf(i, 17, 5) * 2700.0) * sc * (-1.0 if c["north"] else 1.0)
			var r := 70.0 + _rf(i, 18, 5) * 90.0
			creek_lakes.append(Vector3(creek_x(c, zl), zl, r))

## --- хэш ---
static func _mix(a: int, b: int, s: int) -> int:
	var x: int = (a * 73856093) ^ (b * 19349663) ^ (s * 83492791) ^ 0x2545F491
	x = (x ^ (x >> 15)) * 0x2c1b3c6d
	x = (x ^ (x >> 12)) * 0x297a2d39
	x = x ^ (x >> 15)
	return x & 0x7fffffff

func _rf(a: int, b: int, salt: int) -> float:
	return float(_mix(a, b, seed + salt * 7919) & 0xffffff) / 16777216.0

## --- общие ---
func cheb(x: float, z: float) -> float:
	return maxf(absf(x), absf(z))

## 0 в стартовой области, 1 вдали: плавный вход добавок.
func far_k(x: float, z: float) -> float:
	return smoothstep(FAR0, FAR1, cheb(x, z))

## Скальная стена края мира: 0 в глубине, до 1 на самом краю (используется и как высота, и как туман).
func wall_k(x: float, z: float) -> float:
	return smoothstep(EDGE0, EDGE1, cheb(x, z))

## Бурелом/туман перед стеной.
func edge_k(x: float, z: float) -> float:
	return smoothstep(EDGE_FOG0, EDGE0 + 60.0, cheb(x, z))

## --- озёра, пруды, ручьи ---
## Возвращает Vector2(k, mask): k — глубина чаши (1 в центре, 0 у берега), mask — 1 вблизи воды до 2,2 r (глушит хребты).
func lakes(x: float, z: float) -> Vector2:
	var fk := far_k(x, z)
	if fk <= 0.0:
		return Vector2.ZERO
	var k := 0.0
	var m := 0.0
	# большие озёра: 1000-метровая сетка, одна ячейка
	var cx := floori(x / LAKE_CELL)
	var cz := floori(z / LAKE_CELL)
	if _rf(cx, cz, 21) < 0.78:
		var lx := (float(cx) + 0.33 + _rf(cx, cz, 22) * 0.34) * LAKE_CELL
		var lz := (float(cz) + 0.33 + _rf(cx, cz, 23) * 0.34) * LAKE_CELL
		var r := 90.0 + _rf(cx, cz, 24) * 150.0
		var kk := _bowl(x, z, lx, lz, r, 0.5, 330.0)
		k = maxf(k, kk.x)
		m = maxf(m, kk.y)
	# пруды
	cx = floori(x / POND_CELL)
	cz = floori(z / POND_CELL)
	if _rf(cx, cz, 31) < 0.1:
		var px := (float(cx) + 0.35 + _rf(cx, cz, 32) * 0.30) * POND_CELL
		var pz := (float(cz) + 0.35 + _rf(cx, cz, 33) * 0.30) * POND_CELL
		var pr := 9.0 + _rf(cx, cz, 34) * 21.0
		var pk := _bowl(x, z, px, pz, pr, 0.45, 66.0)
		k = maxf(k, pk.x)
		m = maxf(m, pk.y)
	# болотные озерца: мелкие, часто (клетка 64 м), только где сыро — решает вызывающий через wet_reg
	cx = floori(x / BOG_CELL)
	cz = floori(z / BOG_CELL)
	if _rf(cx, cz, 41) < 0.22:
		var bx := (float(cx) + 0.3 + _rf(cx, cz, 42) * 0.4) * BOG_CELL
		var bz := (float(cz) + 0.3 + _rf(cx, cz, 43) * 0.4) * BOG_CELL
		var br := 4.0 + _rf(cx, cz, 44) * 8.0
		var bk := _bowl(x, z, bx, bz, br, 0.4, 0.0)
		var wt := smoothstep(0.35, 0.7, region_wet(x, z))
		k = maxf(k, bk.x * wt)
	# озёра на ручьях
	for l: Vector3 in creek_lakes:
		if absf(x - l.x) < l.z * 2.4 and absf(z - l.y) < l.z * 2.4:
			var ck := _bowl(x, z, l.x, l.y, l.z, 0.5, 1.0e9)
			k = maxf(k, ck.x)
			m = maxf(m, ck.y)
	return Vector2(k * fk, m * fk)

## mask_max — предел радиуса маски (чтобы маска не обрывалась на границе ячейки сетки): 0 — маски нет.
func _bowl(x: float, z: float, lx: float, lz: float, r: float, inner: float, mask_max: float) -> Vector2:
	var d := Vector2(x - lx, z - lz).length()
	if d > maxf(r * 2.4, mask_max):
		return Vector2.ZERO
	var rr := r * (1.0 + n_shape.get_noise_2d(x * 0.6 + lx, z * 0.6 + lz) * 0.35)
	var k := 1.0 - smoothstep(rr * inner, rr, d)
	var m := 0.0
	if mask_max > 0.0:
		var outer := minf(rr * 2.2, mask_max)
		m = 1.0 - smoothstep(rr * 0.9, maxf(outer, rr * 1.05), d)
	return Vector2(k, m)

func creek_x(c: Dictionary, z: float) -> float:
	return float(c["x0"]) + 90.0 * sin(z / 260.0 + float(c["p1"])) + 28.0 * sin(z / 83.0 + float(c["p2"])) + 9.0 * sin(z / 29.0 + float(c["p3"]))

func creek_dx(c: Dictionary, z: float) -> float:
	return 90.0 / 260.0 * cos(z / 260.0 + float(c["p1"])) + 28.0 / 83.0 * cos(z / 83.0 + float(c["p2"])) + 9.0 / 29.0 * cos(z / 29.0 + float(c["p3"]))

## Ручьи-притоки: Vector2(k, mask). Текут к главной реке: северные при z < zc(x), южные при z > zc(x).
## river_zc — ось главной реки в этой x (передаёт вызывающий: RP.zc), чтобы здесь не зависеть от river_path.
func creeks_k(x: float, z: float, river_zc: float) -> Vector2:
	var fk := far_k(x, z)
	if fk <= 0.0:
		return Vector2.ZERO
	var k := 0.0
	var m := 0.0
	for c: Dictionary in creeks:
		if absf(x - float(c["x0"])) > 260.0:
			continue
		var side := -1.0 if c["north"] else 1.0
		var gate := smoothstep(-6.0, 14.0, (z - river_zc) * side)   # 0 у реки и за ней, 1 на своей стороне
		if gate <= 0.0:
			continue
		var dxc := creek_dx(c, z)
		var d := absf(x - creek_x(c, z)) / sqrt(1.0 + dxc * dxc)
		var w: float = c["w"]
		# ручей чуть расширяется вниз по течению (к реке)
		var tz := clampf(absf(z - river_zc) / (4000.0 * (half / HALF)), 0.0, 1.0)
		w *= lerpf(1.35, 0.8, tz)
		k = maxf(k, (1.0 - smoothstep(w * 0.45, w * 1.5, d)) * gate)
		m = maxf(m, (1.0 - smoothstep(w * 1.5, w * 6.0, d)) * gate)
	return Vector2(k * fk, m * fk)

## --- региональные модификаторы (период 3–4 км) ---
func region_wet(x: float, z: float) -> float:
	return smoothstep(0.05, 0.5, n_reg_wet.get_noise_2d(x, z)) * far_k(x, z)

func region_dry(x: float, z: float) -> float:
	return smoothstep(0.1, 0.5, n_reg_dry.get_noise_2d(x, z)) * far_k(x, z)

## Горная местность (0..1): плавно растёт вдали.
func mountain_k(x: float, z: float) -> float:
	return smoothstep(-0.05, 0.4, n_mount.get_noise_2d(x, z)) * far_k(x, z)

## --- рельеф ---
## Добавка к высоте. water_mask — max(mask озёр/ручьёв, русло реки) 0..1: рядом с водой хребты глушатся (долины).
func relief(x: float, z: float, water_mask: float, damp: float = 0.0) -> float:
	var fk := far_k(x, z)
	var h := 0.0
	if fk > 0.0:
		var r := 1.0 - absf(n_ridge.get_noise_2d(x, z))
		r = r * r * r
		var mk := mountain_k(x, z)
		var hill := (n_reg_alp.get_noise_2d(x, z) * 0.5 + 0.5) * 4.0 * fk   # пологие холмы/плато вне хребтов
		h = (46.0 * mk * r + hill) * (1.0 - water_mask) * (1.0 - 0.85 * damp)
	var wk := wall_k(x, z)
	if wk > 0.0:
		h += 78.0 * wk
	return h

## Высота над уровнем леса: выше — криволесье/редколесье (0 у подножия, 1 на гребне).
func alpine_k(relief_h: float) -> float:
	return smoothstep(18.0, 44.0, relief_h)

## Поправка к плотности леса (добавляется к d): сухой бор светлее, сырая низина реже, выше линии леса — голо.
func forest_adjust(x: float, z: float, relief_h: float) -> float:
	var a := region_dry(x, z) * -0.12 + region_wet(x, z) * -0.05
	return a - alpine_k(relief_h) * 0.9 - wall_k(x, z) * 0.0
