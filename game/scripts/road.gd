extends RefCounted
## Полевая дорога через лес: ~900 м, петляет по самым ровным местам (избегает воды, болот, косогоров).
## Деревья и кусты вдоль неё не растут (main._accept), снег на полотне утрамбован (footprints, канал износа),
## по краям — вешки. Дорога строится один раз из рельефа, поэтому одинакова при каждой загрузке мира.
const CLEAR := 7.0        # м от оси: лес не растёт
const HALF_W := 2.7       # полуширина полотна
const STEP := 10.0
const CELL := 1.0
const R_GRID := 12.0

var dense := PackedVector2Array()   # ось дороги через каждый метр
var start_i := 0                    # индекс «точки старта» в dense
var grid := PackedByteArray()
var gn := 0
var gh := 0.0

func generate(main: Node3D) -> void:
	var size: float = main.SIZE
	gh = size * 0.5
	gn = int(size / CELL) + 1
	var p0 := Vector2.ZERO
	var found := false
	for r in range(0, 160, 4):
		for k in 16:
			var a := TAU * float(k) / 16.0
			var q := Vector2(cos(a), sin(a)) * float(r)
			if main.height(q.x, q.y) > main.WATER_Y + 1.0 and main.normal_at(q.x, q.y).y > 0.95 and main.zone(q.x, q.y) == 0:
				p0 = q
				found = true
				break
		if found:
			break
	var fwd := _walk(main, p0, 0.35, 48)
	var back := _walk(main, p0, 0.35 + PI, 48)
	var ctl := PackedVector2Array()
	for i in range(back.size() - 1, -1, -1):
		ctl.append(back[i])
	ctl.append(p0)
	var si := ctl.size() - 1
	ctl.append_array(fwd)
	# сглаживание: два прохода Шайкина, затем плотная ось через метр
	for _it in 2:
		var nxt := PackedVector2Array()
		nxt.append(ctl[0])
		for i in ctl.size() - 1:
			nxt.append(ctl[i] * 0.75 + ctl[i + 1] * 0.25)
			nxt.append(ctl[i] * 0.25 + ctl[i + 1] * 0.75)
		nxt.append(ctl[ctl.size() - 1])
		ctl = nxt
		si = si * 2
	dense.clear()
	var acc := 0.0
	var best_d := 1e9
	for i in ctl.size() - 1:
		var a := ctl[i]
		var b := ctl[i + 1]
		var l := a.distance_to(b)
		var t := 0.0
		while t < l:
			var q := a.lerp(b, t / l)
			dense.append(q)
			if q.distance_to(p0) < best_d:
				best_d = q.distance_to(p0)
				start_i = dense.size() - 1
			t += 1.0
	_fill_grid()

func _walk(main: Node3D, p: Vector2, ang: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var lim: float = main.SIZE * 0.5 - 90.0
	for i in n:
		var best_c := 1e9
		var best_a := ang
		for da in [-0.45, -0.3, -0.15, -0.07, 0.0, 0.07, 0.15, 0.3, 0.45]:
			var a: float = ang + da
			var d := Vector2(cos(a), sin(a))
			var q: Vector2 = p + d * STEP
			var c := 0.0
			if absf(q.x) > lim or absf(q.y) > lim:
				c = 1e6
			else:
				c = absf(main.height(q.x, q.y) - main.height(p.x, p.y)) / STEP * 40.0
				var nr := Vector2(-d.y, d.x)
				c += absf(main.height(q.x + nr.x * 4.0, q.y + nr.y * 4.0) - main.height(q.x - nr.x * 4.0, q.y - nr.y * 4.0)) / 8.0 * 30.0
				if main.height(q.x, q.y) < main.WATER_Y + 1.0:
					c += 80.0
				if main.zone(q.x, q.y) != 0:
					c += 40.0
				c += absf(da - 0.1 * sin(float(i) * 0.3)) * 4.0
			if c < best_c:
				best_c = c
				best_a = a
		if best_c >= 80.0:
			break
		ang = best_a
		p += Vector2(cos(ang), sin(ang)) * STEP
		out.append(p)
	return out

func _fill_grid() -> void:
	grid.resize(gn * gn)
	grid.fill(255)
	var rc := int(R_GRID / CELL)
	for s in dense:
		var cx := int((s.x + gh) / CELL)
		var cz := int((s.y + gh) / CELL)
		for dz in range(-rc, rc + 1):
			for dx in range(-rc, rc + 1):
				var ix := cx + dx
				var iz := cz + dz
				if ix < 0 or iz < 0 or ix >= gn or iz >= gn:
					continue
				var d := Vector2(ix * CELL - gh - s.x, iz * CELL - gh - s.y).length()
				if d > R_GRID:
					continue
				var v := int(d * 10.0)
				var k := iz * gn + ix
				if v < grid[k]:
					grid[k] = v

## Расстояние до оси дороги, м (до 25,5; дальше — 25,5).
func dist(x: float, z: float) -> float:
	var ix := int((x + gh) / CELL)
	var iz := int((z + gh) / CELL)
	if ix < 0 or iz < 0 or ix >= gn or iz >= gn:
		return 25.5
	return float(grid[iz * gn + ix]) * 0.1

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
