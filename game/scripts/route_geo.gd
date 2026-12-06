extends "res://scripts/build_geo.gd"
## Геометрия придорожных мест маршрута «Станция»: блокпост, остов автобуса и УАЗ, лесосека, посёлок геологов,
## брод с понтонным настилом, радиорелейная вышка, заправка, следы «чего-то», лагерь у КамАЗа, двор станции.
## Достраивает build_geo.gd: те же материалы (дерево с волокнами, краска мазками, камень), цвет вершинный,
## снег и мокрость раздаёт погода. Огни — отдельные эмиссивные поверхности и мягкие гало (без OmniLight).
## Осях места: дорога идёт вдоль +X (z = 0 — её ось), содержимое лежит на стороне +Z; начало — на земле.
## Каждый builder сам складывает в blk (круги коллизии), loot (контейнеры), halos/pools (огни), labels (надписи).

const C_RUST := Color(0.46, 0.25, 0.16)
const C_RUST_D := Color(0.3, 0.17, 0.12)
const C_METAL := Color(0.38, 0.41, 0.43)
const C_METAL_D := Color(0.2, 0.22, 0.24)
const C_CONC := Color(0.56, 0.56, 0.53)
const C_CONC_D := Color(0.4, 0.4, 0.39)
const C_BURNT := Color(0.12, 0.1, 0.09)
const C_OLIVE := Color(0.3, 0.35, 0.25)
const C_ORANGE := Color(0.9, 0.45, 0.1)
const C_RED := Color(0.68, 0.13, 0.1)
const C_YEL := Color(0.9, 0.74, 0.2)
const C_BLUE := Color(0.2, 0.34, 0.5)
const C_WHITE := Color(0.88, 0.9, 0.92)
const C_GLASS := Color(0.05, 0.07, 0.09)
const C_WOOD := Color(0.5, 0.4, 0.28)
const C_WOOD_D := Color(0.3, 0.23, 0.16)
const C_PANEL := Color(0.52, 0.6, 0.55)   # выцветшая зелёная вагонка домиков геологов
const C_PANEL2 := Color(0.62, 0.55, 0.42)

var blk: Array = []      # [x, z, r] — круги коллизии в осях места
var loot: Array = []     # [{x, z, kind, label, tag}] — контейнеры, которые можно обыскать
var halos: Array = []    # [Vector3, "or"|"red"|"wh", размер] — гало огней
var pools: Array = []    # [Vector3, радиус, "or"|"wh"] — световые пятна на земле
var labels: Array = []   # [Vector3, текст, размер, угол, Color] — надписи на знаках
var _xf := Transform3D.IDENTITY   # текущая рамка (положение здания внутри места)
var _glow_mats := {}
var _pool_mats := {}
var _halo_mats := {}

func _init(p) -> void:
	super(p)
	mats["glow_or"] = _mat_glow(Color(1.0, 0.55, 0.12), 2.4)
	mats["glow_red"] = _mat_glow(Color(1.0, 0.1, 0.05), 3.0)
	mats["glow_ye"] = _mat_glow(Color(1.0, 0.78, 0.4), 1.8)
	mats["glow_wh"] = _mat_glow(Color(0.9, 0.95, 1.0), 2.2)
	mats["glow_rf"] = _mat_glow(Color(0.95, 0.72, 0.25), 1.3)   # светоотражатели: слабее, но заметны в свете фар и луны
	mats["glow_rr"] = _mat_glow(Color(0.9, 0.18, 0.12), 1.3)

func reset() -> void:
	blk = []
	loot = []
	halos = []
	pools = []
	labels = []
	_xf = Transform3D.IDENTITY
	_st = {}

# ---------- примитивы в текущей рамке ----------

func B(p: Vector3, s: Vector3, col: Color, key := "paint", yaw := 0.0, tilt := Vector3.ZERO) -> void:
	box(key, _xf * Transform3D(Basis.from_euler(Vector3(tilt.x, yaw, tilt.z)), p), s, col)

## Брусок, стоящий на земле: (x, z) — центр основания, y0 — низ.
func G(x: float, z: float, w: float, d: float, h: float, col: Color, key := "paint", yaw := 0.0, y0 := 0.0) -> void:
	B(Vector3(x, y0 + h * 0.5, z), Vector3(w, h, d), col, key, yaw)

func PL(a: Vector3, b: Vector3, w: float, t: float, col: Color, key := "paint", side := Vector3.UP) -> void:
	plank(key, _xf * a, _xf * b, _xf.basis * side, w, t, col)

## Цилиндр между точками (гладкий, с торцами).
func CY(a: Vector3, b: Vector3, r: float, col: Color, key := "paint", rad := 10) -> void:
	logp(_xf * a, _xf * b, r, r, col, key, true, rad, 0.0)

## Брёвна и жерди: неровные, с торцами.
func LG(a: Vector3, b: Vector3, r0: float, r1: float, col: Color, key := "wood") -> void:
	logp(_xf * a, _xf * b, r0, r1, col, key, true, 8, 0.07)

func blk_at(p: Vector3, r: float) -> void:
	var w := _xf * p
	blk.append([w.x, w.z, r])

## Цепочка кругов коллизии вдоль отрезка (стена, кузов).
func blk_line(a: Vector3, b: Vector3, r: float, skip: Array = []) -> void:
	var n := maxi(1, int(ceil(a.distance_to(b) / (r * 1.4))))
	for i in n + 1:
		var q := a.lerp(b, float(i) / n)
		var skipped := false
		for sk in skip:
			if Vector2(q.x - (sk as Vector3).x, q.z - (sk as Vector3).z).length() < (sk as Vector3).y:
				skipped = true
		if not skipped:
			blk_at(q, r)

func add_loot(p: Vector3, kind: String, label: String, tag := "") -> void:
	var w := _xf * p
	loot.append({"x": w.x, "z": w.z, "kind": kind, "label": label, "tag": tag})

func halo(p: Vector3, kind: String, size: float) -> void:
	var w := _xf * p
	halos.append([w, kind, size])

func pool(p: Vector3, r: float, kind: String) -> void:
	var w := _xf * p
	pools.append([w, r, kind])

func label(p: Vector3, text: String, size: float, yaw: float, col := Color(0.95, 0.95, 0.9)) -> void:
	var w := _xf * p
	labels.append([w, text, size, yaw + _xf.basis.get_euler().y, col])

## Мягкий сугроб: приплюснутая глыба с гладкими нормалями (c — центр основания).
func mound(c: Vector3, rx: float, ry: float, rz: float, col := Color(0.8, 0.84, 0.9), yaw := 0.0) -> void:
	var verts: Array = pv._ico[0]
	var faces: Array = pv._ico[1]
	var bs := Basis(Vector3.UP, yaw)
	var st := S("paint")
	var sc := Vector3(rx, ry, rz)
	for f: Array in faces:
		for k: int in [0, 2, 1]:
			var v: Vector3 = verts[f[k]]
			var q := v
			if q.y < -0.05:
				q.y = -0.05 + (q.y + 0.05) * 0.2      # низ уходит в землю
			var p := _xf * (c + bs * (q * sc + Vector3(0, ry * 0.15, 0)))
			var nn := (_xf.basis * (bs * Vector3(v.x / maxf(rx, 0.01), v.y / maxf(ry, 0.01) * 0.6, v.z / maxf(rz, 0.01)))).normalized()
			_v(st, p, nn, Vector2(p.x, p.z), Color(col, 0.0))

## Камни как у pveg (используем stone() родителя в рамке _xf).
func rockp(p: Vector3, s: Vector3, yaw := 0.0) -> void:
	var w := _xf * p
	stone(w, s, yaw + _xf.basis.get_euler().y)

## Светящийся брусок (эмиссия): ключ glow_*.
func GL(key: String, p: Vector3, s: Vector3) -> void:
	box(key, _xf * Transform3D(Basis.IDENTITY, p), s, Color.WHITE)

# ---------- мелочи ----------

func barrel(x: float, z: float, col: Color, tilt := 0.0, fuel := false) -> void:
	var c := Vector3(x, 0, z)
	if absf(tilt) > 0.01:
		# опрокинутая бочка: цилиндр на боку
		CY(c + Vector3(-0.44, 0.31, 0), c + Vector3(0.44, 0.31, 0), 0.3, col)
		for rx in [-0.3, 0.0, 0.3]:
			CY(c + Vector3(rx - 0.025, 0.31, 0), c + Vector3(rx + 0.025, 0.31, 0), 0.315, col.darkened(0.25))
		return
	CY(c + Vector3(0, 0.0, 0), c + Vector3(0, 0.88, 0), 0.29, col)
	for yy in [0.12, 0.44, 0.76]:
		CY(c + Vector3(0, yy - 0.025, 0), c + Vector3(0, yy + 0.025, 0), 0.305, col.darkened(0.28))
	CY(c + Vector3(0, 0.87, 0), c + Vector3(0, 0.9, 0), 0.24, col.lightened(0.12))
	if fuel:
		CY(c + Vector3(0.1, 0.88, 0.08), c + Vector3(0.1, 0.94, 0.08), 0.045, C_METAL_D)
		add_loot(Vector3(x, 0, z), "fuel", "бочка с топливом", "fuel")
	blk_at(c, 0.38)

func crate(x: float, z: float, s: float, col := C_WOOD_D, yaw := 0.0, stack := false) -> void:
	G(x, z, 0.9 * s, 0.7 * s, 0.6 * s, col, "wood", yaw)
	for sx in [-0.4, 0.4]:
		G(x + sx * s * cos(yaw), z - sx * s * sin(yaw), 0.07 * s, 0.74 * s, 0.62 * s, col.darkened(0.25), "wood", yaw)
	G(x, z, 0.94 * s, 0.1 * s, 0.07 * s, col.lightened(0.15), "wood", yaw, 0.6 * s)
	if stack:
		G(x + 0.05, z - 0.05, 0.8 * s, 0.6 * s, 0.5 * s, col.lightened(0.05), "wood", yaw + 0.3, 0.6 * s)
	blk_at(Vector3(x, 0, z), 0.5 * s)

func jerrycan(x: float, z: float, col := C_OLIVE, yaw := 0.0) -> void:
	G(x, z, 0.34, 0.16, 0.46, col, "paint", yaw)
	G(x, z, 0.22, 0.12, 0.08, col.darkened(0.2), "paint", yaw, 0.46)
	G(x, z, 0.04, 0.17, 0.4, col.darkened(0.25), "paint", yaw, 0.03)

## Стопка покрышек (пассажирский «колодец» у блокпоста, жгут для костра).
func tire_stack(x: float, z: float, n: int, r := 0.45) -> void:
	for k in n:
		var y := k * 0.26
		CY(Vector3(x + 0.02 * k, y, z), Vector3(x + 0.02 * k, y + 0.25, z), r, C_BURNT, "paint", 12)
		CY(Vector3(x + 0.02 * k, y + 0.24, z), Vector3(x + 0.02 * k, y + 0.26, z), r * 0.5, C_METAL_D, "paint", 10)
	blk_at(Vector3(x, 0, z), r + 0.1)

func wheel(x: float, z: float, r: float, w: float, col := C_BURNT, burnt := true) -> void:
	# колесо вдоль оси Z: шина, диск и ступица
	CY(Vector3(x, r, z - w * 0.5), Vector3(x, r, z + w * 0.5), r, col)
	CY(Vector3(x, r, z - w * 0.52), Vector3(x, r, z + w * 0.52), r * 0.58, C_RUST_D if burnt else C_METAL)
	CY(Vector3(x, r, z - w * 0.56), Vector3(x, r, z + w * 0.56), r * 0.22, C_METAL_D)

func post_sign(x: float, z: float, h: float, pw: float, ph: float, plate: Color, yaw: float, text := "", tcol := Color(0.1, 0.1, 0.1)) -> void:
	CY(Vector3(x, 0, z), Vector3(x, h, z), 0.045, C_METAL)
	B(Vector3(x, h - ph * 0.5 - 0.1, z + 0.05), Vector3(pw, ph, 0.04), plate, "paint", yaw)
	B(Vector3(x, h - ph * 0.5 - 0.1, z + 0.03), Vector3(pw + 0.06, ph + 0.06, 0.03), C_METAL_D, "paint", yaw)
	if text != "":
		label(Vector3(x, h - ph * 0.5 - 0.1, z + 0.085), text, minf(ph * 0.55, 1.7 * pw / float(maxi(text.length(), 3))), yaw, tcol)

func lamp_post(x: float, z: float, h: float, kind := "or") -> void:
	CY(Vector3(x, 0, z), Vector3(x, h, z), 0.05, C_METAL_D)
	CY(Vector3(x, h, z), Vector3(x + 0.35, h + 0.1, z), 0.03, C_METAL_D)
	GL("glow_or" if kind == "or" else "glow_wh", Vector3(x + 0.38, h + 0.05, z), Vector3(0.16, 0.1, 0.16))
	halo(Vector3(x + 0.38, h + 0.05, z), kind, 2.6 if kind == "or" else 3.4)
	pool(Vector3(x + 0.38, 0.0, z), 4.5 if kind == "or" else 6.0, kind)

func lantern_on_ground(x: float, z: float) -> void:
	G(x, z, 0.22, 0.22, 0.3, C_METAL_D)
	GL("glow_or", Vector3(x, 0.17, z), Vector3(0.14, 0.16, 0.14))
	halo(Vector3(x, 0.2, z), "or", 1.8)

# ---------- техника ----------

## Остов сгоревшего автобуса: длина 9,5 вдоль +X, кузов лежит на просевших колёсах, крыша провалилась.
func burnt_bus(x: float, z: float, yaw: float) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(x, 0, z))
	var L := 9.6
	var W := 2.5
	# рама и днище
	G(0, 0, L, W - 0.2, 0.25, C_BURNT, "paint", 0.0, 0.5)
	# нижний пояс и стойки окон: остались рёбра каркаса, листы обгорели до ржавчины
	G(0, W * 0.5 - 0.06, L, 0.08, 0.85, C_RUST_D, "paint", 0.0, 0.75)
	G(0, -W * 0.5 + 0.06, L, 0.08, 0.85, C_RUST_D, "paint", 0.0, 0.75)
	for i in 11:
		var px := -L * 0.5 + 0.35 + i * (L - 0.7) / 10.0
		for sg in [-1.0, 1.0]:
			G(px, sg * (W * 0.5 - 0.06), 0.1, 0.1, 1.15, C_BURNT, "paint", 0.0, 1.55)
	# верхний обвод и просевшая крыша
	for sg in [-1.0, 1.0]:
		G(0, sg * (W * 0.5 - 0.06), L, 0.1, 0.1, C_BURNT, "paint", 0.0, 2.65)
	B(Vector3(-1.2, 2.5, 0), Vector3(L * 0.5, 0.07, W - 0.2), C_RUST_D, "paint", 0.0, Vector3(0, 0, 0.06))
	B(Vector3(2.8, 2.3, 0.2), Vector3(L * 0.28, 0.07, W - 0.4), C_RUST, "paint", 0.0, Vector3(0.1, 0, -0.18))
	# торцы: капот-морда и задняя стенка, лобовое — пустая рама
	G(L * 0.5 - 0.05, 0, 0.1, W - 0.2, 0.85, C_RUST_D, "paint", 0.0, 0.75)
	G(L * 0.5 - 0.05, 0, 0.1, W - 0.2, 0.1, C_BURNT, "paint", 0.0, 2.65)
	G(-L * 0.5 + 0.05, 0, 0.1, W - 0.2, 1.9, C_RUST_D, "paint", 0.0, 0.75)
	G(L * 0.5 + 0.4, 0, 0.9, W - 0.4, 0.55, C_RUST, "paint", 0.0, 0.5)
	# сиденья внутри: каркасы, видны сверху
	for i in 5:
		for sg in [-1.0, 1.0]:
			G(-3.2 + i * 1.5, sg * 0.62, 0.45, 0.8, 0.12, C_BURNT, "paint", 0.0, 0.7)
			G(-3.45 + i * 1.5, sg * 0.62, 0.08, 0.8, 0.5, C_BURNT, "paint", 0.0, 0.7)
	# колёса: передние ушли, задние просели
	for wx in [-2.9, -1.7, 3.0]:
		for sg in [-1.0, 1.0]:
			wheel(wx, sg * (W * 0.5 + 0.05), 0.55, 0.3)
	# следы пожара: сажа на снегу вокруг
	mound(Vector3(0, 0, W * 0.5 + 1.6), 3.5, 0.18, 1.0, Color(0.16, 0.15, 0.15), 0.0)
	mound(Vector3(-2.0, 0, -W * 0.5 - 1.8), 2.0, 0.15, 0.8, Color(0.2, 0.19, 0.18), 0.2)
	blk_line(Vector3(-L * 0.5, 0, 0), Vector3(L * 0.5 + 0.8, 0, 0), 1.3)
	add_loot(Vector3(-L * 0.5 + 0.2, 0, W * 0.5 + 0.9), "wreck", "багажный отсек автобуса", "bus")
	_xf = prev

## УАЗ-«буханка» в кювете: нос врезался в снег, дверь распахнута. Длина 4,4 вдоль +X.
func uaz(x: float, z: float, yaw: float, tilt := 0.0) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3(1, 0, 0), tilt), Vector3(x, 0, z))
	var body := C_OLIVE
	G(0, 0, 4.4, 1.9, 0.35, C_METAL_D, "paint", 0.0, 0.35)                 # порог и днище
	G(-0.2, 0, 3.4, 1.9, 1.05, body, "paint", 0.0, 0.7)                     # кузов
	G(1.9, 0, 1.0, 1.85, 0.6, body, "paint", 0.0, 0.7)                      # капот
	G(1.4, 0, 0.12, 1.75, 0.55, C_GLASS, "paint", 0.0, 1.3)                 # лобовое
	for sg in [-1.0, 1.0]:
		G(-0.1, sg * 0.97, 2.4, 0.04, 0.4, C_GLASS, "paint", 0.0, 1.5)    # стёкла
	G(-0.2, 0, 3.4, 1.9, 0.12, body.lightened(0.05), "paint", 0.0, 1.78)    # крыша
	mound(Vector3(-0.2, 1.8, 0), 1.6, 0.18, 0.8, Color(0.84, 0.87, 0.92), 0.0)
	G(2.4, 0, 0.3, 1.9, 0.22, C_METAL, "paint", 0.0, 0.5)                   # бампер
	G(-2.15, 0, 0.12, 1.4, 0.8, C_RUST, "paint", 0.0, 0.9)                  # задняя дверь приоткрыта
	B(Vector3(-2.5, 1.3, 0.7), Vector3(0.12, 1.2, 0.8), body.darkened(0.1), "paint", 0.9)
	for wx in [1.5, -1.4]:
		for sg in [-1.0, 1.0]:
			wheel(wx, sg * 0.95, 0.4, 0.28, Color(0.07, 0.07, 0.08), false)
	blk_line(Vector3(-2.0, 0, 0), Vector3(2.3, 0, 0), 1.0)
	add_loot(Vector3(-2.6, 0, 0.8), "wreck", "багажник УАЗа", "uaz")
	_xf = prev

## Опрокинутый ГАЗ-66 с будкой: лежит на боку на спрятанной под снегом дороге-тупике.
func wrecked_truck(x: float, z: float, yaw: float) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(x, 0, z))
	G(0, 0, 6.2, 2.0, 0.3, C_METAL_D, "paint", 0.0, 0.55)
	G(-0.8, 0, 3.8, 2.3, 2.1, C_OLIVE.darkened(0.15), "paint", 0.0, 0.85)   # кунг
	mound(Vector3(-0.8, 3.0, 0), 2.0, 0.2, 1.1, Color(0.84, 0.87, 0.92))
	G(2.1, 0, 1.6, 2.0, 1.5, C_OLIVE, "paint", 0.0, 0.85)                   # кабина
	G(2.95, 0, 0.1, 1.7, 0.7, C_GLASS, "paint", 0.0, 1.5)
	G(3.1, 0, 0.9, 1.9, 0.5, C_OLIVE, "paint", 0.0, 0.85)
	for wx in [-2.0, 2.2]:
		for sg in [-1.0, 1.0]:
			wheel(wx, sg * 1.05, 0.62, 0.38, Color(0.07, 0.07, 0.08), false)
	B(Vector3(-0.8, 1.5, 1.2), Vector3(1.0, 1.4, 0.06), C_OLIVE.darkened(0.3), "paint", 0.0, Vector3(0, 0.3, 0.5))   # сорванная дверь кунга
	blk_line(Vector3(-2.6, 0, 0), Vector3(3.4, 0, 0), 1.2)
	add_loot(Vector3(-0.8, 0, 1.9), "locker", "кунг ГАЗ-66", "kung")
	_xf = prev

# ---------- здания ----------

## Лёгкое здание: стены-вагонка, фундамент, оконные рамы, дверь с крыльцом, крыша (roof: 0 — стропила без кровли,
## 1 — целая, 2 — одна сторона провалилась). u — вдоль ширины, v — вдоль глубины, фасад смотрит в +Z здания.
func house(cx: float, cz: float, w: float, d: float, h: float, wall: Color, roof: int, yaw := 0.0, snow_door := false, cabinet := true) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	var hw := w * 0.5
	var hd := d * 0.5
	var dr := 1.0          # ширина дверного проёма
	# фундамент: бетонные столбики и обвязка
	G(0, 0, w + 0.2, d + 0.2, 0.35, C_CONC_D, "facet")
	# пол внутри
	G(0, 0, w - 0.1, d - 0.1, 0.06, C_WOOD_D, "wood", 0.0, 0.35)
	# стены: фасад с дверным проёмом, остальные целые
	var wall_h := h
	G(0, -hd + 0.1, w, 0.2, wall_h, wall, "wood", 0.0, 0.35)
	G(-hw + 0.1, 0, 0.2, d, wall_h, wall, "wood", 0.0, 0.35)
	G(hw - 0.1, 0, 0.2, d, wall_h, wall, "wood", 0.0, 0.35)
	var lw := hw - dr * 0.5
	G(-hw + lw * 0.5, hd - 0.1, lw, 0.2, wall_h, wall, "wood", 0.0, 0.35)
	G(hw - lw * 0.5, hd - 0.1, lw, 0.2, wall_h, wall, "wood", 0.0, 0.35)
	G(0, hd - 0.1, dr, 0.2, 0.45, wall, "wood", 0.0, 0.35 + wall_h - 0.45)
	# дверь распахнута внутрь
	B(Vector3(-dr * 0.5 + 0.1, 0.35 + 1.0, hd - 0.62), Vector3(0.06, 2.0, 0.85), wall.darkened(0.35), "wood", 0.0, Vector3(0, 1.3, 0))
	# наличники и окна: рамы и тёмные стёкла на фасаде и боках
	var wins: Array = [Vector3(-hw + lw * 0.5, 0, hd), Vector3(hw - lw * 0.5, 0, hd)]
	for wp in wins:
		var p: Vector3 = wp
		G(p.x, p.z + 0.02, 0.95, 0.06, 0.95, C_WHITE.darkened(0.3), "paint", 0.0, 1.0)
		G(p.x, p.z + 0.06, 0.78, 0.05, 0.78, C_GLASS, "paint", 0.0, 1.08)
		G(p.x, p.z + 0.09, 0.05, 0.05, 0.78, C_WHITE.darkened(0.3), "paint", 0.0, 1.08)
	for sx in [-1.0, 1.0]:
		for k in 2:
			var wz := -hd * 0.45 + k * hd * 0.9
			G(sx * (hw + 0.02), wz, 0.06, 0.95, 0.95, C_WHITE.darkened(0.3), "paint", 0.0, 1.0)
			G(sx * (hw + 0.06), wz, 0.05, 0.78, 0.78, C_GLASS, "paint", 0.0, 1.08)
	# цоколь тёмный, обвязка по низу и углам
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			G(sx * (hw - 0.04), sz * (hd - 0.04), 0.14, 0.14, wall_h + 0.1, wall.darkened(0.3), "wood", 0.0, 0.3)
	G(0, hd - 0.02, w + 0.1, 0.06, 0.18, wall.darkened(0.3), "wood", 0.0, 0.4)
	# крыльцо
	G(0, hd + 0.5, 1.5, 1.0, 0.18, C_WOOD, "wood", 0.0, 0.2)
	G(0, hd + 1.1, 1.3, 0.4, 0.1, C_WOOD, "wood", 0.0, 0.1)
	# крыша
	var rise := w * 0.28
	var ov := 0.5
	var ytop := 0.35 + wall_h
	var sheet := C_RUST.darkened(0.1)
	if roof >= 1:
		for sg in [-1.0, 1.0]:
			if roof == 2 and sg > 0.0:
				continue
			var a := Vector3(sg * (hw + ov), ytop - 0.1, 0)
			var b := Vector3(0, ytop + rise, 0)
			PL(a, b, d + ov * 2.0, 0.06, sheet, "paint", Vector3(0, 0, 1))
			PL(a + Vector3(0, 0.1, 0), b + Vector3(0, 0.1, 0), d + ov * 2.0 - 0.1, 0.1, Color(0.84, 0.87, 0.92, 0.0), "paint", Vector3(0, 0, 1))
		G(0, 0, 0.14, d + ov * 2.0, 0.1, C_RUST_D, "paint", 0.0, ytop + rise)
		# торцевые фронтоны
		for sz in [-1.0, 1.0]:
			B(Vector3(0, ytop + rise * 0.5, sz * (hd - 0.05)), Vector3(w * 0.9, rise, 0.1), wall.darkened(0.2), "wood")
	if roof == 0 or roof == 2:
		# стропила: торчат чёрными рёбрами
		for k in 6:
			var zz := -hd + 0.2 + k * (d - 0.4) / 5.0
			for sg in [-1.0, 1.0]:
				if roof == 2 and sg < 0.0:
					continue
				LG(Vector3(sg * (hw + 0.3), ytop - 0.2, zz), Vector3(0, ytop + rise, zz), 0.07, 0.06, C_BURNT, "wood")
		LG(Vector3(0, ytop + rise, -hd), Vector3(0, ytop + rise, hd), 0.07, 0.07, C_BURNT, "wood")
		# обломки на полу
		G(-hw * 0.4, -hd * 0.3, 1.5, 0.3, 0.12, C_BURNT, "wood", 0.5, 0.4)
		G(hw * 0.3, hd * 0.1, 1.2, 0.25, 0.1, C_WOOD_D, "wood", -0.3, 0.4)
	# труба
	G(hw * 0.4, -hd * 0.3, 0.55, 0.55, rise + 1.2 + wall_h, C_CONC_D, "facet", 0.0, 0.35)
	G(hw * 0.4, -hd * 0.3, 0.7, 0.7, 0.1, C_CONC, "facet", 0.0, 0.35 + rise + 1.2 + wall_h)
	# интерьер: нары вдоль глухой стены, шкаф у двери
	G(-hw + 0.7, -hd + 1.1, 0.9, 2.0, 0.45, C_WOOD_D, "wood", 0.0, 0.41)
	G(-hw + 0.7, -hd + 1.1, 0.8, 1.9, 0.12, Color(0.33, 0.36, 0.28), "paint", 0.0, 0.86)
	G(hw - 1.0, -hd + 0.6, 0.95, 0.5, 0.75, C_WOOD, "wood", 0.0, 0.41)
	if cabinet:
		G(-hw + 0.42, hd - 0.55, 0.62, 0.9, 1.9, Color(0.33, 0.4, 0.36), "paint", 0.0, 0.41)
		G(-hw + 0.73, hd - 0.55, 0.04, 0.8, 1.7, C_METAL_D, "paint", 0.0, 0.5)
		add_loot(Vector3(-hw + 0.8, 0, hd - 0.55), "locker", "шкаф", "house")
	# коллизия стен с проёмом двери
	blk_line(Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), 0.42)
	blk_line(Vector3(-hw, 0, -hd), Vector3(-hw, 0, hd), 0.42)
	blk_line(Vector3(hw, 0, -hd), Vector3(hw, 0, hd), 0.42)
	blk_line(Vector3(-hw, 0, hd), Vector3(-dr * 0.5 - 0.1, 0, hd), 0.42)
	blk_line(Vector3(dr * 0.5 + 0.1, 0, hd), Vector3(hw, 0, hd), 0.42)
	# снег у стены и на крыльце
	if snow_door:
		mound(Vector3(0, 0, hd + 1.7), 1.3, 0.5, 0.9, Color(0.82, 0.86, 0.92))
	mound(Vector3(-hw - 0.8, 0, -hd * 0.2), 0.9, 0.55, d * 0.4, Color(0.82, 0.86, 0.92))
	_xf = prev

## Будка блокпоста: сторожевая будка со скошенной крышей и окнами в три стороны.
func guard_booth(cx: float, cz: float, yaw := 0.0) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	G(0, 0, 2.6, 2.6, 0.25, C_CONC_D, "facet")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			G(sx * 1.2, sz * 1.2, 0.14, 0.14, 2.4, C_OLIVE.darkened(0.2), "paint", 0.0, 0.25)
	G(0, -1.25, 2.5, 0.12, 2.4, C_OLIVE, "wood", 0.0, 0.25)
	G(-1.25, 0, 0.12, 2.5, 2.4, C_OLIVE, "wood", 0.0, 0.25)
	G(1.25, 0, 0.12, 2.5, 0.9, C_OLIVE, "wood", 0.0, 0.25)
	G(1.25, 0, 0.1, 2.5, 0.2, C_OLIVE, "wood", 0.0, 2.45)
	G(1.27, 0, 0.05, 2.3, 1.2, C_GLASS, "paint", 0.0, 1.15)
	G(0, 1.25, 2.5, 0.12, 0.9, C_OLIVE, "wood", 0.0, 0.25)
	G(0, 1.25, 2.5, 0.1, 0.2, C_OLIVE, "wood", 0.0, 2.45)
	G(0, 1.27, 2.3, 0.05, 1.2, C_GLASS, "paint", 0.0, 1.15)
	# скошенная крыша с козырьком над окном и снегом
	PL(Vector3(-1.6, 2.75, 0), Vector3(1.8, 2.45, 0), 3.1, 0.1, C_RUST_D, "paint", Vector3(0, 0, 1))
	PL(Vector3(-1.6, 2.85, 0), Vector3(1.8, 2.55, 0), 3.0, 0.1, Color(0.84, 0.87, 0.92, 0.0), "paint", Vector3(0, 0, 1))
	# внутри: стол, табурет
	G(-0.5, -0.7, 0.9, 0.6, 0.75, C_WOOD, "wood", 0.0, 0.25)
	G(0.2, 0.2, 0.4, 0.4, 0.45, C_WOOD_D, "wood", 0.0, 0.25)
	blk_line(Vector3(-1.3, 0, -1.3), Vector3(1.3, 0, -1.3), 0.4)
	blk_line(Vector3(-1.3, 0, -1.3), Vector3(-1.3, 0, 1.3), 0.4)
	blk_line(Vector3(1.3, 0, -1.3), Vector3(1.3, 0, 1.3), 0.4)
	blk_line(Vector3(-1.3, 0, 1.3), Vector3(1.3, 0, 1.3), 0.4)
	add_loot(Vector3(-0.5, 0, -0.1), "locker", "стол дежурного", "booth")
	_xf = prev

## Шлагбаум: стойка с противовесом, стрела в красно-белую полоску поднята.
func barrier(x: float, z: float, length: float, raise: float) -> void:
	G(x, z, 0.4, 0.4, 1.3, C_CONC, "facet")
	G(x, z, 0.3, 0.3, 0.14, C_RED, "paint", 0.0, 1.3)
	var dir := Vector3(0, sin(raise), -cos(raise))   # стрела лежит поперёк дороги (к z = 0) и поднята
	var base := Vector3(x, 1.3, z)
	var seg := 6
	for k in seg:
		var a := base + dir * (length * k / seg)
		var b := base + dir * (length * (k + 1) / seg)
		CY(a, b, 0.06, C_RED if k % 2 == 0 else C_WHITE)
	# противовес
	CY(base - dir * 0.9, base, 0.09, C_METAL_D)
	CY(base - dir * 1.0, base - dir * 0.7, 0.2, C_CONC_D)

func concrete_block(x: float, z: float, yaw := 0.0, stack := 1) -> void:
	for k in stack:
		G(x, z, 2.2, 0.8, 0.8, C_CONC.darkened(0.08 * k), "facet", yaw + k * 0.06, 0.8 * k)
		G(x, z, 0.15, 0.82, 0.12, C_ORANGE, "paint", yaw + k * 0.06, 0.8 * k + 0.55)
	blk_at(Vector3(x - 0.7 * cos(yaw), 0, z + 0.7 * sin(yaw)), 0.7)
	blk_at(Vector3(x + 0.7 * cos(yaw), 0, z - 0.7 * sin(yaw)), 0.7)

# ---------- лесосека ----------

## Штабель брёвен: n рядов, снизу вверх по пирамиде, между кольями.
func logpile(cx: float, cz: float, len: float, rows: int, yaw := 0.0) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	var r := 0.27
	for row in rows:
		var n := rows - row + 2
		for k in n:
			var zz := (k - (n - 1) * 0.5) * r * 2.0
			var y := r + row * r * 1.72
			var jl := rng.randf_range(-0.2, 0.2)
			LG(Vector3(-len * 0.5 + jl, y, zz), Vector3(len * 0.5 + jl * 0.5, y, zz), r * rng.randf_range(0.9, 1.05), r * rng.randf_range(0.85, 1.0), Color(0.5, 0.4, 0.3) * rng.randf_range(0.85, 1.05), "wood")
	# колья-стойки
	var wd := (rows + 1) * r
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			CY(Vector3(sx * (len * 0.5 + 0.25), 0, sz * wd), Vector3(sx * (len * 0.5 + 0.25), rows * r * 1.8 + 0.6, sz * wd), 0.06, C_WOOD_D)
	mound(Vector3(0, rows * r * 1.7 + 0.3, 0), len * 0.45, 0.12, wd * 0.8, Color(0.84, 0.87, 0.92))
	blk_line(Vector3(-len * 0.5, 0, 0), Vector3(len * 0.5, 0, 0), wd * 0.8)
	_xf = prev

## Бытовка лесорубов на полозьях с печной трубой, окошком и пристроенным навесом.
func trailer_cabin(cx: float, cz: float, yaw := 0.0) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	for sz in [-1.0, 1.0]:
		LG(Vector3(-3.0, 0.2, sz * 1.1), Vector3(3.2, 0.25, sz * 1.1), 0.2, 0.18, C_WOOD_D, "wood")
	G(0, 0, 6.0, 2.6, 0.18, C_WOOD_D, "wood", 0.0, 0.3)
	G(0, 0, 5.9, 2.5, 2.1, Color(0.62, 0.48, 0.3), "wood", 0.0, 0.48)
	G(0, 1.27, 5.9, 0.06, 0.2, C_WOOD_D, "wood", 0.0, 0.48)
	# дверь и окна
	G(-1.9, 1.28, 0.9, 0.05, 1.85, C_WOOD_D, "wood", 0.0, 0.5)
	for wx in [0.2, 1.8]:
		G(wx, 1.27, 0.9, 0.06, 0.8, C_WOOD_D, "wood", 0.0, 1.2)
		G(wx, 1.31, 0.74, 0.05, 0.64, C_GLASS, "paint", 0.0, 1.28)
	# скатная крыша
	PL(Vector3(-3.2, 2.85, -1.45), Vector3(3.2, 2.85, -1.45), 0.5, 0.08, C_METAL_D, "paint", Vector3(0, 0, 1))
	G(0, 0, 6.4, 3.0, 0.14, C_RUST_D, "paint", 0.0, 2.58)
	mound(Vector3(0, 2.66, 0), 3.0, 0.2, 1.3, Color(0.84, 0.87, 0.92))
	# печная труба
	CY(Vector3(2.2, 2.6, -0.5), Vector3(2.2, 3.6, -0.5), 0.1, C_METAL_D)
	CY(Vector3(2.2, 3.6, -0.5), Vector3(2.2, 3.7, -0.5), 0.16, C_METAL_D)
	# навес-дровник сбоку
	for sz in [-1.0, 1.0]:
		CY(Vector3(3.6, 0, sz * 1.2), Vector3(3.6, 2.0, sz * 1.2), 0.07, C_WOOD_D)
	PL(Vector3(3.0, 2.1, 0), Vector3(4.6, 1.8, 0), 3.0, 0.07, C_RUST, "paint", Vector3(0, 0, 1))
	for k in 6:
		LG(Vector3(3.2, 0.12 + (k % 3) * 0.27, -1.0 + (k / 3) * 0.0 + (k % 3) * 0.1), Vector3(3.2, 0.12 + (k % 3) * 0.27, 1.0), 0.13, 0.13, C_WOOD, "wood")
	# ступени
	G(-1.9, 1.9, 1.0, 0.6, 0.2, C_WOOD, "wood", 0.0, 0.1)
	blk_line(Vector3(-3.0, 0, -1.3), Vector3(3.0, 0, -1.3), 0.5)
	blk_line(Vector3(-3.0, 0, -1.3), Vector3(-3.0, 0, 1.3), 0.5)
	blk_line(Vector3(3.0, 0, -1.3), Vector3(3.0, 0, 1.3), 0.5)
	blk_line(Vector3(-3.0, 0, 1.3), Vector3(-2.4, 0, 1.3), 0.5)
	blk_line(Vector3(-1.4, 0, 1.3), Vector3(3.0, 0, 1.3), 0.5)
	add_loot(Vector3(-1.9, 0, 2.5), "locker", "бытовка лесорубов", "cabin")
	_xf = prev

func sawhorse(x: float, z: float, yaw := 0.0) -> void:
	for sx in [-0.45, 0.45]:
		LG(Vector3(x + sx - 0.2, 0, z - 0.4), Vector3(x + sx, 0.85, z), 0.05, 0.05, C_WOOD_D, "wood")
		LG(Vector3(x + sx - 0.2, 0, z + 0.4), Vector3(x + sx, 0.85, z), 0.05, 0.05, C_WOOD_D, "wood")
	LG(Vector3(x - 0.7, 0.85, z), Vector3(x + 0.7, 0.85, z), 0.07, 0.07, C_WOOD, "wood")
	mound(Vector3(x + 0.5, 0, z + 0.6), 0.5, 0.06, 0.4, Color(0.62, 0.5, 0.34))   # опилки

func stump(x: float, z: float, r: float) -> void:
	CY(Vector3(x, 0, z), Vector3(x, 0.45, z), r, C_WOOD_D, "wood", 9)
	CY(Vector3(x, 0.44, z), Vector3(x, 0.47, z), r * 0.92, Color(0.72, 0.58, 0.38), "end", 9)
	blk_at(Vector3(x, 0, z), r + 0.1)

# ---------- вышка, цистерны, мачты ----------

## Решётчатая башня: четыре ноги сужаются кверху, пояса и раскосы, площадки, тарелки, красный огонь.
func lattice_tower(x: float, z: float, h: float, base_w: float, top_w: float, dishes := true) -> void:
	var levels := 7
	var col := Color(0.58, 0.6, 0.62)
	var legs := []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			legs.append([sx, sz])
	var wl := func(t: float) -> float:
		return lerpf(base_w, top_w, t) * 0.5
	for lg in legs:
		var a := Vector3(x + lg[0] * base_w * 0.5, 0, z + lg[1] * base_w * 0.5)
		var b := Vector3(x + lg[0] * top_w * 0.5, h, z + lg[1] * top_w * 0.5)
		LG(a, b, 0.09, 0.06, col, "paint")
		G(a.x, a.z, 0.5, 0.5, 0.4, C_CONC_D, "facet", 0.0, 0.0)
	for lv in levels + 1:
		var t0 := float(lv) / levels
		var y0 := h * t0
		var w0: float = wl.call(t0)
		# пояс
		for k in 4:
			var ang := k * PI * 0.5
			var p0 := Vector3(x + cos(ang) * w0 - sin(ang) * w0, y0, z + sin(ang) * w0 + cos(ang) * w0)
			var ang2 := (k + 1) * PI * 0.5
			var p1 := Vector3(x + cos(ang2) * w0 - sin(ang2) * w0, y0, z + sin(ang2) * w0 + cos(ang2) * w0)
			CY(p0, p1, 0.035, col, "paint", 5)
		if lv < levels:
			var t1 := float(lv + 1) / levels
			var w1: float = wl.call(t1)
			var y1 := h * t1
			for k in 4:
				var ang := k * PI * 0.5
				var ang2 := (k + 1) * PI * 0.5
				var a0 := Vector3(x + cos(ang) * w0 - sin(ang) * w0, y0, z + sin(ang) * w0 + cos(ang) * w0)
				var a1 := Vector3(x + cos(ang2) * w0 - sin(ang2) * w0, y0, z + sin(ang2) * w0 + cos(ang2) * w0)
				var b0 := Vector3(x + cos(ang) * w1 - sin(ang) * w1, y1, z + sin(ang) * w1 + cos(ang) * w1)
				var b1 := Vector3(x + cos(ang2) * w1 - sin(ang2) * w1, y1, z + sin(ang2) * w1 + cos(ang2) * w1)
				CY(a0, b1, 0.03, col, "paint", 5)
				CY(a1, b0, 0.03, col, "paint", 5)
	# площадки и лестница
	for t in [0.45, 0.8]:
		var ww: float = wl.call(t) * 1.4
		G(x, z, ww * 2.0, ww * 2.0, 0.07, C_METAL_D, "paint", 0.0, h * t)
	# тарелки: чаша-линза на кронштейнах
	if dishes:
		for dd in [[0.8, 0.0, 1.4], [0.62, PI * 0.5, 1.1], [0.88, PI, 1.0]]:
			var ang: float = dd[1]
			var dy: float = h * dd[0]
			var rr: float = dd[2]
			var cx := x + cos(ang) * (top_w * 0.5 + 0.5)
			var cz := z + sin(ang) * (top_w * 0.5 + 0.5)
			CY(Vector3(x, dy, z), Vector3(cx, dy, cz), 0.05, col, "paint", 5)
			lathe("paint", Vector3(cx, dy - 0.05, cz), [Vector2(0.0, 0.0), Vector2(rr * 0.5, 0.18), Vector2(rr, 0.55), Vector2(rr * 0.97, 0.58), Vector2(rr * 0.5, 0.25), Vector2(0.0, 0.08)], C_WHITE, 14)
	# огни: на вершине и посередине
	for ly in [h + 0.2, h * 0.5]:
		GL("glow_red", Vector3(x, ly, z), Vector3(0.28, 0.28, 0.28))
		halo(Vector3(x, ly, z), "red", 4.5)
	CY(Vector3(x, h, z), Vector3(x, h + 2.2, z), 0.03, col, "paint", 5)
	for lg in legs:
		blk_at(Vector3(x + lg[0] * base_w * 0.5, 0, z + lg[1] * base_w * 0.5), 0.35)

## Горизонтальная цистерна на сварных опорах.
func tank(cx: float, cz: float, len: float, r: float, col: Color, yaw := 0.0) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	for sx in [-0.3, 0.3]:
		G(sx * len, 0, 0.35, r * 1.8, 0.35, C_CONC_D, "facet")
		G(sx * len, 0, 0.18, r * 1.5, r * 0.8, C_METAL_D, "paint", 0.0, 0.3)
	CY(Vector3(-len * 0.5, r + 0.5, 0), Vector3(len * 0.5, r + 0.5, 0), r, col)
	for sx in [-0.5, -0.17, 0.17, 0.5]:
		CY(Vector3(sx * len - 0.03, r + 0.5, 0), Vector3(sx * len + 0.03, r + 0.5, 0), r + 0.02, col.darkened(0.3), "paint", 14)
	# горловина, лестница, надпись
	CY(Vector3(0, r * 2.0 + 0.4, 0), Vector3(0, r * 2.0 + 0.7, 0), 0.22, C_METAL_D)
	for k in 5:
		B(Vector3(len * 0.5 + 0.2, 0.5 + k * 0.42, 0.0), Vector3(0.05, 0.05, 0.6), C_METAL_D)
	mound(Vector3(0, r * 2.0 + 0.35, 0), len * 0.4, 0.14, 0.55, Color(0.84, 0.87, 0.92))
	blk_line(Vector3(-len * 0.5, 0, 0), Vector3(len * 0.5, 0, 0), r + 0.2)
	_xf = prev

func fuel_pump(x: float, z: float, yaw := 0.0) -> void:
	G(x, z, 0.5, 0.4, 1.6, C_RED, "paint", yaw)
	G(x, z, 0.52, 0.42, 0.15, C_METAL_D, "paint", yaw, 1.6)
	G(x, z + 0.21, 0.35, 0.03, 0.4, C_GLASS, "paint", yaw, 1.05)
	G(x, z, 0.7, 0.55, 0.12, C_CONC, "facet", yaw)
	CY(Vector3(x + 0.3, 1.2, z), Vector3(x + 0.5, 0.7, z + 0.2), 0.03, C_BURNT)
	blk_at(Vector3(x, 0, z), 0.5)

## Навес на четырёх опорах (АЗС, стоянка): плоская кровля со снегом и ободом.
func canopy(cx: float, cz: float, w: float, d: float, h: float, col: Color) -> void:
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			G(cx + sx * (w * 0.5 - 0.3), cz + sz * (d * 0.5 - 0.3), 0.3, 0.3, h, col.darkened(0.2), "paint")
			blk_at(Vector3(cx + sx * (w * 0.5 - 0.3), 0, cz + sz * (d * 0.5 - 0.3)), 0.3)
	G(cx, cz, w, d, 0.35, col, "paint", 0.0, h)
	G(cx, cz, w + 0.1, d + 0.1, 0.1, C_RED, "paint", 0.0, h + 0.3)
	mound(Vector3(cx, h + 0.4, cz), w * 0.45, 0.2, d * 0.4, Color(0.84, 0.87, 0.92))

# ---------- следы «чего-то» ----------

## Сломанный ствол: надлом на высоте, верхушка свалена, торчат щепы.
func snapped_tree(x: float, z: float, h: float, fall_yaw: float, thick := 0.2) -> void:
	var cut := h * 0.4
	LG(Vector3(x, 0, z), Vector3(x, cut, z), thick * 1.1, thick, Color(0.38, 0.3, 0.22), "bark")
	# щепа на надломе
	for k in 5:
		var a := TAU * k / 5.0
		LG(Vector3(x, cut - 0.2, z), Vector3(x + cos(a) * thick * 0.7, cut + 0.4 + (k % 2) * 0.3, z + sin(a) * thick * 0.7), 0.04, 0.012, Color(0.72, 0.58, 0.38), "wood")
	# верхушка лежит на земле рядом
	var d := Vector3(cos(fall_yaw), 0, sin(fall_yaw))
	LG(Vector3(x, cut, z) + d * 0.3 + Vector3(0, 0.1, 0), Vector3(x, 0.25, z) + d * (h * 0.6), thick, thick * 0.4, Color(0.38, 0.3, 0.22), "bark")
	for k in 6:
		var t := 0.2 + 0.12 * k
		var base := Vector3(x, 0.4, z) + d * (h * 0.6 * t)
		LG(base, base + Vector3(-d.z, 0.4, d.x) * (0.5 if k % 2 == 0 else -0.5), 0.03, 0.01, Color(0.16, 0.26, 0.2), "bark")
	blk_at(Vector3(x, 0, z), thick + 0.15)

## Следы когтистой лапы: отпечаток с пятью бороздами, лежит на снегу (плашка на 5 см над землёй).
func claw_print(x: float, z: float, yaw: float, s := 1.0) -> void:
	var c := Vector3(x, 0.04, z)
	var bs := Basis(Vector3.UP, yaw)
	var dark := Color(0.14, 0.13, 0.15, 0.0)
	# подушка
	B(c + bs * Vector3(0, 0.0, 0), Vector3(0.5 * s, 0.03, 0.55 * s), dark, "paint", yaw)
	# пять когтей-борозд
	for k in 5:
		var off := (k - 2.0) * 0.12 * s
		B(c + bs * Vector3(0.45 * s, 0.0, off), Vector3(0.42 * s, 0.03, 0.035 * s), dark, "paint", yaw + off * 0.5)
	# вывороченный снег по краям
	mound(c + bs * Vector3(-0.2 * s, 0, 0.3 * s), 0.3 * s, 0.07, 0.2 * s, Color(0.9, 0.93, 0.97), yaw)
	mound(c + bs * Vector3(-0.2 * s, 0, -0.3 * s), 0.3 * s, 0.07, 0.2 * s, Color(0.9, 0.93, 0.97), yaw)

## Ствол, на котором содраны три борозды выше человеческого роста.
func clawed_tree(x: float, z: float, h: float, facing: float) -> void:
	LG(Vector3(x, 0, z), Vector3(x + 0.1, h, z), 0.28, 0.2, Color(0.35, 0.28, 0.2), "bark")
	var d := Vector3(cos(facing), 0, sin(facing))
	var side := Vector3(-d.z, 0, d.x)
	for k in 4:
		var off := (k - 1.5) * 0.09
		var y0 := 1.3 + k * 0.06
		LG(Vector3(x, y0, z) + d * 0.27 + side * off, Vector3(x, y0 + 1.1, z) + d * 0.25 + side * off, 0.018, 0.012, Color(0.8, 0.66, 0.44), "wood")
	blk_at(Vector3(x, 0, z), 0.35)

## Рюкзак: растерзан, рядом клочья ткани.
func torn_pack(x: float, z: float, yaw := 0.0) -> void:
	G(x, z, 0.5, 0.3, 0.55, Color(0.22, 0.3, 0.2), "paint", yaw)
	G(x, z + 0.0, 0.42, 0.34, 0.16, Color(0.17, 0.23, 0.15), "paint", yaw + 0.3, 0.5)
	for k in 5:
		var a := TAU * k / 5.0
		B(Vector3(x + cos(a) * 0.7, 0.03, z + sin(a) * 0.6), Vector3(0.35, 0.02, 0.2), Color(0.5, 0.2, 0.15) if k % 2 == 0 else Color(0.22, 0.3, 0.2), "paint", a)
	blk_at(Vector3(x, 0, z), 0.3)

# ---------- лагерь, понтон ----------

func tent(cx: float, cz: float, yaw: float, col := Color(0.82, 0.5, 0.18)) -> void:
	var prev := _xf
	_xf = prev * Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz))
	var w := 2.4
	var d := 3.0
	var h := 1.5
	for sg in [-1.0, 1.0]:
		PL(Vector3(sg * w * 0.5, 0.05, 0), Vector3(0, h, 0), d, 0.05, col, "paint", Vector3(0, 0, 1))
	for sz in [-1.0, 1.0]:
		B(Vector3(0, h * 0.4, sz * d * 0.5), Vector3(w * 0.7, h * 0.8, 0.03), col.darkened(0.2), "paint")
	# вход со стороны +Z: тёмная щель
	B(Vector3(0, h * 0.35, d * 0.5 + 0.02), Vector3(0.7, h * 0.65, 0.03), C_BURNT, "paint")
	# растяжки и колышки
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			LG(Vector3(sx * (w * 0.5 + 1.0), 0.0, sz * (d * 0.5 + 0.2)), Vector3(sx * w * 0.3, h * 0.9, sz * d * 0.45), 0.012, 0.012, Color(0.8, 0.8, 0.7), "wood")
	mound(Vector3(0, h - 0.1, 0), 0.9, 0.15, d * 0.4, Color(0.84, 0.87, 0.92))
	blk_line(Vector3(0, 0, -d * 0.5), Vector3(0, 0, d * 0.5), 1.0)
	_xf = prev

func fire_pit(x: float, z: float, ember := true) -> void:
	for k in 9:
		var a := TAU * k / 9.0
		rockp(Vector3(x + cos(a) * 0.85, 0, z + sin(a) * 0.85), Vector3(0.28, 0.2, 0.26), a)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		LG(Vector3(x + cos(a) * 0.5, 0.12, z + sin(a) * 0.5), Vector3(x + cos(a + 3.1) * 0.1, 0.3, z + sin(a + 3.1) * 0.1), 0.07, 0.06, C_BURNT, "wood")
	if ember:
		GL("glow_or", Vector3(x, 0.12, z), Vector3(0.5, 0.08, 0.5))
		halo(Vector3(x, 0.4, z), "or", 3.2)
		pool(Vector3(x, 0.0, z), 4.5, "or")

func log_seat(x: float, z: float, yaw: float) -> void:
	LG(Vector3(x - cos(yaw) * 1.0, 0.25, z + sin(yaw) * 1.0), Vector3(x + cos(yaw) * 1.0, 0.25, z - sin(yaw) * 1.0), 0.24, 0.22, Color(0.5, 0.42, 0.32), "wood")

## Пешеходный понтон на бочках: настил из досок, поручни, швартовые, по точкам оси брода (в осях места).
func pontoon(pts: Array, y: float) -> void:
	var n := pts.size()
	for i in n - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d := (b - a)
		d.y = 0.0
		var L := d.length()
		if L < 0.2:
			continue
		var dn := d / L
		var sd := Vector3(-dn.z, 0, dn.x)
		var m := (a + b) * 0.5
		# настил секциями
		PL(Vector3(a.x, y, a.z), Vector3(b.x, y, b.z), 2.2, 0.08, C_WOOD, "wood", sd)
		PL(Vector3(a.x, y - 0.1, a.z) + sd * 0.8, Vector3(b.x, y - 0.1, b.z) + sd * 0.8, 0.12, 0.12, C_WOOD_D, "wood", sd)
		PL(Vector3(a.x, y - 0.1, a.z) - sd * 0.8, Vector3(b.x, y - 0.1, b.z) - sd * 0.8, 0.12, 0.12, C_WOOD_D, "wood", sd)
		if i % 2 == 0:
			var bc := Color(0.2, 0.34, 0.5) if (i / 2) % 2 == 0 else Color(0.5, 0.2, 0.15)
			CY(Vector3(m.x, y - 0.5, m.z) + sd * 0.6, Vector3(m.x, y - 0.05, m.z) + sd * 0.6, 0.29, bc)
			CY(Vector3(m.x, y - 0.5, m.z) - sd * 0.6, Vector3(m.x, y - 0.05, m.z) - sd * 0.6, 0.29, bc)
			# стойки поручня
			for sg in [-1.0, 1.0]:
				CY(Vector3(m.x, y, m.z) + sd * 1.05 * sg, Vector3(m.x, y + 0.95, m.z) + sd * 1.05 * sg, 0.04, C_WOOD_D)
		for sg in [-1.0, 1.0]:
			PL(Vector3(a.x, y + 0.9, a.z) + sd * 1.05 * sg, Vector3(b.x, y + 0.9, b.z) + sd * 1.05 * sg, 0.08, 0.05, C_WOOD, "wood", sd)
