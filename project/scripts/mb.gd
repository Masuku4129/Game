class_name MB
extends RefCounted
## Построитель сеток: треугольники с нормалями/UV/цветом; готовые формы — коробка, тело вращения, выдавливание контура, труба по ломаной, карточки.
var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var col := PackedColorArray()
var idx := PackedInt32Array()
var use_color := false

func vert(p: Vector3, nn: Vector3, u := Vector2.ZERO, c := Color.WHITE) -> int:
	v.append(p)
	n.append(nn)
	uv.append(u)
	col.append(c)
	return v.size() - 1

## Godot: лицевая сторона — по часовой стрелке. Все построители ниже пишут «против часовой снаружи», здесь переворачиваем.
func tri(a: int, b: int, c: int) -> void:
	idx.append(a)
	idx.append(c)
	idx.append(b)

func quad(a: int, b: int, c: int, d: int) -> void:
	tri(a, b, c)
	tri(a, c, d)

## Плоская грань по 4 точкам (против часовой при взгляде снаружи)
func face(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, c := Color.WHITE, u_len := Vector2(1, 1)) -> void:
	var nn := (p1 - p0).cross(p3 - p0).normalized()
	var a := vert(p0, nn, Vector2(0, 0), c)
	var b := vert(p1, nn, Vector2(u_len.x, 0), c)
	var cc := vert(p2, nn, Vector2(u_len.x, u_len.y), c)
	var d := vert(p3, nn, Vector2(0, u_len.y), c)
	quad(a, b, cc, d)

## Коробка с центром c и размерами s (оси мира; повернуть — через xf)
func box(c: Vector3, s: Vector3, xf := Transform3D.IDENTITY, color := Color.WHITE, uvs := 1.0) -> void:
	var h := s * 0.5
	var P := func(x: float, y: float, z: float) -> Vector3: return xf * (c + Vector3(x * h.x, y * h.y, z * h.z))
	face(P.call(-1, -1, 1), P.call(1, -1, 1), P.call(1, 1, 1), P.call(-1, 1, 1), color, Vector2(s.x, s.y) * uvs)
	face(P.call(1, -1, -1), P.call(-1, -1, -1), P.call(-1, 1, -1), P.call(1, 1, -1), color, Vector2(s.x, s.y) * uvs)
	face(P.call(1, -1, 1), P.call(1, -1, -1), P.call(1, 1, -1), P.call(1, 1, 1), color, Vector2(s.z, s.y) * uvs)
	face(P.call(-1, -1, -1), P.call(-1, -1, 1), P.call(-1, 1, 1), P.call(-1, 1, -1), color, Vector2(s.z, s.y) * uvs)
	face(P.call(-1, 1, 1), P.call(1, 1, 1), P.call(1, 1, -1), P.call(-1, 1, -1), color, Vector2(s.x, s.z) * uvs)
	face(P.call(-1, -1, -1), P.call(1, -1, -1), P.call(1, -1, 1), P.call(-1, -1, 1), color, Vector2(s.x, s.z) * uvs)

## Тело вращения вокруг оси Y. prof: x=радиус, y=высота (снизу вверх). sx/sz — сплющивание сечения. Нормали сглажены.
func lathe(prof: PackedVector2Array, seg: int, xf := Transform3D.IDENTITY, sx := 1.0, sz := 1.0, color := Color.WHITE, u_rep := 1.0, v_rep := 1.0, caps := false) -> void:
	var rings: Array = []
	var acc := 0.0
	var m := prof.size()
	for j in m:
		if j > 0:
			acc += (prof[j] - prof[j - 1]).length()
		var tg: Vector2
		if j == 0:
			tg = prof[1] - prof[0]
		elif j == m - 1:
			tg = prof[j] - prof[j - 1]
		else:
			tg = prof[j + 1] - prof[j - 1]
		tg = tg.normalized()
		var nr := Vector2(tg.y, -tg.x)          # наружу для профиля «снизу вверх»
		var ring: Array = []
		for i in seg + 1:
			var a := TAU * float(i) / float(seg)
			var ca := cos(a)
			var sa := sin(a)
			var p := Vector3(prof[j].x * ca * sx, prof[j].y, prof[j].x * sa * sz)
			var nn := Vector3(nr.x * ca / maxf(sx, 0.001), nr.y, nr.x * sa / maxf(sz, 0.001)).normalized()
			ring.append(vert(xf * p, (xf.basis * nn).normalized(), Vector2(float(i) / float(seg) * u_rep, acc * v_rep), color))
		rings.append(ring)
	for j in m - 1:
		for i in seg:
			var a: int = rings[j][i]
			var b: int = rings[j][i + 1]
			var c: int = rings[j + 1][i + 1]
			var d: int = rings[j + 1][i]
			tri(a, d, c)
			tri(a, c, b)
	if caps:
		for top in [false, true]:
			var j := m - 1 if top else 0
			var cc := vert(xf * Vector3(0, prof[j].y, 0), xf.basis * Vector3(0, 1 if top else -1, 0), Vector2(0.5, 0.5), color)
			var ring2: Array = []
			for i in seg + 1:
				var a := TAU * float(i) / float(seg)
				ring2.append(vert(xf * Vector3(prof[j].x * cos(a) * sx, prof[j].y, prof[j].x * sin(a) * sz), (xf.basis * Vector3(0, 1 if top else -1, 0)).normalized(), Vector2(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a)), color))
			for i in seg:
				if top:
					tri(cc, ring2[i + 1], ring2[i])
				else:
					tri(cc, ring2[i], ring2[i + 1])

## Выдавливание плоского контура (X,Y) на толщину по Z от z0 до z1; боковины плоские, торцы триангулированы
func extrude(poly: PackedVector2Array, z0: float, z1: float, xf := Transform3D.IDENTITY, color := Color.WHITE, uvs := 8.0) -> void:
	var tr := Geometry2D.triangulate_polygon(poly)
	if tr.is_empty():
		return
	var area := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
	var ccw := area > 0.0
	for side in [0, 1]:
		var z := z1 if side == 0 else z0
		var nn := xf.basis * Vector3(0, 0, 1 if side == 0 else -1)
		var base := v.size()
		for p in poly:
			vert(xf * Vector3(p.x, p.y, z), nn.normalized(), Vector2(p.x, p.y) * uvs, color)
		for k in range(0, tr.size(), 3):
			var a: int = base + tr[k]
			var b: int = base + tr[k + 1]
			var c: int = base + tr[k + 2]
			if (side == 0) == ccw:
				tri(a, b, c)
			else:
				tri(a, c, b)
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var p0 := Vector3(a.x, a.y, z0)
		var p1 := Vector3(b.x, b.y, z0)
		var p2 := Vector3(b.x, b.y, z1)
		var p3 := Vector3(a.x, a.y, z1)
		if ccw:
			face(xf * p0, xf * p1, xf * p2, xf * p3, color, Vector2(a.distance_to(b), absf(z1 - z0)) * uvs * 0.5)
		else:
			face(xf * p1, xf * p0, xf * p3, xf * p2, color, Vector2(a.distance_to(b), absf(z1 - z0)) * uvs * 0.5)

## Труба по ломаной с переменным радиусом (radii — в каждой точке)
func tube(pts: PackedVector3Array, radii: PackedFloat32Array, seg: int, color := Color.WHITE, v_rep := 1.0) -> void:
	var prev_right := Vector3.RIGHT
	var rows: Array = []
	var acc := 0.0
	for j in pts.size():
		var tg: Vector3
		if j == 0:
			tg = pts[1] - pts[0]
		elif j == pts.size() - 1:
			tg = pts[j] - pts[j - 1]
		else:
			tg = pts[j + 1] - pts[j - 1]
		tg = tg.normalized()
		var rt := tg.cross(Vector3.UP)
		if rt.length() < 0.01:
			rt = prev_right
		rt = rt.normalized()
		prev_right = rt
		var up := rt.cross(tg).normalized()
		if j > 0:
			acc += pts[j].distance_to(pts[j - 1])
		var row: Array = []
		for i in seg + 1:
			var a := TAU * float(i) / float(seg)
			var dir := rt * cos(a) + up * sin(a)
			row.append(vert(pts[j] + dir * radii[j], dir, Vector2(float(i) / float(seg), acc * v_rep), color))
		rows.append(row)
	for j in pts.size() - 1:
		for i in seg:
			var a: int = rows[j][i]
			var b: int = rows[j][i + 1]
			var c: int = rows[j + 1][i + 1]
			var d: int = rows[j + 1][i]
			tri(a, c, d)
			tri(a, b, c)

## Двусторонняя карточка: центр, оси (ширина по right, длина по up), размеры, UV (0..1), нормаль — «вверх по карточке» (для мягкого света)
func card(c: Vector3, right: Vector3, up: Vector3, w: float, h: float, nrm := Vector3.UP, color := Color.WHITE) -> void:
	var r := right.normalized() * w * 0.5
	var u := up.normalized() * h * 0.5
	var a := vert(c - r - u, nrm, Vector2(0, 1), color)
	var b := vert(c + r - u, nrm, Vector2(1, 1), color)
	var cc := vert(c + r + u, nrm, Vector2(1, 0), color)
	var d := vert(c - r + u, nrm, Vector2(0, 0), color)
	quad(a, b, cc, d)

func append(o: MB, xf := Transform3D.IDENTITY) -> void:
	var base := v.size()
	for i in o.v.size():
		v.append(xf * o.v[i])
		n.append((xf.basis * o.n[i]).normalized())
		uv.append(o.uv[i])
		col.append(o.col[i])
	for i in o.idx:
		idx.append(base + i)

func arrays() -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_COLOR] = col
	a[Mesh.ARRAY_INDEX] = idx
	return a

func commit(mat: Material = null, into: ArrayMesh = null) -> ArrayMesh:
	var m := into if into != null else ArrayMesh.new()
	if v.size() > 0:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
		if mat != null:
			m.surface_set_material(m.get_surface_count() - 1, mat)
	return m
