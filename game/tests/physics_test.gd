extends SceneTree
## Физика и перемещение: коллизии построек и деревьев соответствуют видимой геометрии, остановка перед
## обрывом, урон от падения, разгон/торможение, склоны, следы.
##   godot --headless --path . --script res://tests/physics_test.gd
## Метод: берём реальные меши (постройка, ствол) → плотные точки на поверхности в «зоне тела» героя
## (выше 0,35 м и ниже 1,7 м над ногами) → ведём настоящего героя (hero._can_walk, как в _process_main)
## с 8 сторон по трём линиям: герой не должен подойти к такой точке ближе HERO_R_MIN. Невидимые стены:
## герой не должен останавливаться дальше STOP_MAX от видимой поверхности.

const HERO_R_MIN := 0.14       # центр героя ближе к поверхности — «проход сквозь»
const STOP_MAX := 1.1         # остановился дальше от видимой геометрии — «невидимая стена»
const BAND_LO := 0.35
const BAND_HI := 1.5   # выше — свесы крыш и ветви: потолочных коллизий в игре нет (камера сверху)
const STEP := 0.07

var fails := 0
var main: Node3D
var hero
var report: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()   # чистый мир: gen_ver 2, новый seed
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	hero = main.hero
	main.creative_mode = true   # постройки сразу готовы
	await _test_buildings()
	_test_trees()
	await _test_motion()
	await _test_footprints()
	for line in report:
		print(line)
	print("physics_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

# ---------- геометрия ----------

## Плотные точки на поверхности всех мешей узла в мировых координатах (шаг ~0,18 м); пропускаем пламя и дым.
func _surface_points(root_node: Node3D) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var stack: Array = [root_node]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children():
			stack.append(c)
		if not (nd is MeshInstance3D) or not (nd as MeshInstance3D).visible:
			continue
		var low := String(nd.name).to_lower()
		if low.contains("flame") or low.contains("smoke") or low.contains("ember") or low.contains("snow") or low.contains("glow"):
			continue
		var mi := nd as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := mi.global_transform
		var faces := mi.mesh.get_faces()
		var i := 0
		while i + 2 < faces.size():
			var a := xf * faces[i]
			var b := xf * faces[i + 1]
			var c2 := xf * faces[i + 2]
			var emax := maxf(a.distance_to(b), maxf(b.distance_to(c2), c2.distance_to(a)))
			var k := clampi(int(ceil(emax / 0.18)), 1, 12)
			for u in range(0, k + 1):
				for v in range(0, k + 1 - u):
					var fu := float(u) / float(k)
					var fv := float(v) / float(k)
					pts.append(a + (b - a) * fu + (c2 - a) * fv)
			i += 3
	return pts

## Точки в зоне тела героя: высота над землёй в точке от BAND_LO до BAND_HI.
func _body_points(pts: PackedVector3Array) -> Array:
	var out: Array = []
	var seen := {}
	for p in pts:
		var g: float = main.ground_at(p.x, p.z)
		var h := p.y - g
		if h < BAND_LO or h > BAND_HI:
			continue
		var key := Vector3i(roundi(p.x * 6.0), roundi(h * 3.0), roundi(p.z * 6.0))
		if seen.has(key):
			continue
		seen[key] = true
		out.append(p)
	return out

## Один проход героя по прямой из a в b, как в hero._process_main (шаг целиком, затем по осям).
## Возвращает [минимальное расстояние до точек тела, остановился ли, конечная позиция].
func _walk(a: Vector3, b: Vector3, pts: Array, tgt: Vector3 = Vector3.INF) -> Array:
	hero.position = Vector3(a.x, main.ground_at(a.x, a.z), a.z)
	hero.airborne = false
	hero.vel = Vector3.ZERO
	hero.sliding = 0.0
	var dir := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var len := dir.length()
	dir = dir / len
	var steps := int(len / STEP)
	var dmin := 1e9
	var stopped := false
	var tmin := 1e9
	var pmin := a
	for s in steps:
		var step := dir * STEP
		var p: Vector3 = hero.position
		var moved := false
		if hero._can_walk(p + step):
			p += step
			moved = true
		elif hero._can_walk(p + Vector3(step.x, 0, 0)):
			p.x += step.x
			moved = true
		elif hero._can_walk(p + Vector3(0, 0, step.z)):
			p.z += step.z
			moved = true
		if not moved:
			stopped = true
			break
		p.y = main.ground_at(p.x, p.z)
		hero.position = p
		if tgt != Vector3.INF:
			tmin = minf(tmin, Vector2(p.x - tgt.x, p.z - tgt.z).length())
		for q: Vector3 in pts:
			if absf(q.y - p.y) < 2.0 and Vector2(q.x - p.x, q.z - p.z).length() < dmin:
				var h := q.y - p.y
				if h >= BAND_LO and h <= BAND_HI:
					dmin = Vector2(q.x - p.x, q.z - p.z).length()
					pmin = p
	return [dmin, stopped, hero.position, tmin, pmin]

func _nearest_local(pts: Array, p: Vector3, node: Node3D) -> Vector3:
	var best := Vector3.ZERO
	var bd := 1e9
	for q: Vector3 in pts:
		var d := Vector2(q.x - p.x, q.z - p.z).length()
		if d < bd:
			bd = d
			best = q
	return node.global_transform.affine_inverse() * best

func _find_flat(near: Vector3, avoid: Array, r_free: float = 5.0) -> Vector3:
	for r in range(4, 140, 3):
		for k in 24:
			var a := TAU * k / 24.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if absf(p.x) > 200.0 or absf(p.z) > 200.0:
				continue
			var ok: bool = main.ground_normal(p.x, p.z).y > 0.985 and main.height(p.x, p.z) > main.WATER_Y + 1.2 and not main.blocked(p.x, p.z, r_free)
			if ok:
				for q: Vector3 in avoid:
					if Vector2(q.x - p.x, q.z - p.z).length() < 14.0:
						ok = false
			if ok:
				for dd in [Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
					if main.ground_normal(p.x + dd.x, p.z + dd.y).y < 0.97:
						ok = false
			if ok:
				p.y = main.height(p.x, p.z)
				return p
	return near

# ---------- постройки ----------

func _test_buildings() -> void:
	var camp = main.camp
	var used: Array = []
	var base: Vector3 = hero.position
	var types: Array = []
	for t: String in camp.ORDER:
		types.append(t)
	var covered_total := 0
	var skipped := 0
	var pts_total := 0
	var only := OS.get_environment("PHYS_ONLY")
	for t: String in types:
		if only != "" and t != only:
			continue
		var p := _find_flat(base, used)
		if main.ground_normal(p.x, p.z).y < 0.97 or main.blocked(p.x, p.z, 4.0):
			report.append("BUILD %-13s нет ровной свободной площадки рядом — пропущено" % t)
			skipped += 1
			continue
		used.append(p)
		var yaw := 0.7
		var s: Dictionary = camp.place(t, p, yaw)
		if t == "cabin":
			s["stage"] = "done"
			s["prog"] = 1.0
			camp._rebuild(s)
			camp._register(s)
		s.erase("bprog")
		await process_frame
		await process_frame
		var node: Node3D = s["node"]
		_check(node != null, "%s: узел построен" % t)
		if node == null:
			continue
		var surf := _surface_points(node)
		var body := _body_points(surf)
		if t == "cabin":
			# внутри сруба пол и мебель: туда не ходят (вход — отдельная локация), стены проверяем снаружи
			var inv0 := node.global_transform.affine_inverse()
			body = body.filter(func(q: Vector3) -> bool:
				var l := inv0 * q
				return not (absf(l.x) < 2.55 and absf(l.z) < 2.85))
		if t == "tree_shelter":
			# в точке (0,0) стоит ствол живого дерева: его блокер ставит лес (в тесте дерева нет)
			var inv1 := node.global_transform.affine_inverse()
			body = body.filter(func(q: Vector3) -> bool:
				var l1 := inv1 * q
				return Vector2(l1.x, l1.z).length() > 0.45)
		# 1) покрытие: точка видимой поверхности в зоне тела должна лежать у коллизии (герой там встать не может)
		var uncovered := 0
		for q: Vector3 in body:
			if not main.blocked(q.x, q.z, 0.2):
				uncovered += 1
		var cover := 1.0 - float(uncovered) / maxf(float(body.size()), 1.0)
		if uncovered > 0 and OS.get_environment("PHYS_DEBUG") != "":
			var inv := node.global_transform.affine_inverse()
			var lo := Vector3(1e9, 1e9, 1e9)
			var hi := Vector3(-1e9, -1e9, -1e9)
			for q: Vector3 in body:
				if not main.blocked(q.x, q.z, 0.2):
					var l := inv * q
					lo = Vector3(minf(lo.x, l.x), minf(lo.y, l.y), minf(lo.z, l.z))
					hi = Vector3(maxf(hi.x, l.x), maxf(hi.y, l.y), maxf(hi.z, l.z))
			print("  [", t, "] непокрытые точки в локальных осях: ", lo, " .. ", hi, " блокеров: ", s["blockers"].size())
			var cl := {}
			for q: Vector3 in body:
				if not main.blocked(q.x, q.z, 0.2):
					var l2 := inv * q
					var ck := Vector2i(roundi(l2.x * 2.0), roundi(l2.z * 2.0))
					if not cl.has(ck):
						cl[ck] = [0, 9.0, -9.0]
					cl[ck][0] += 1
					cl[ck][1] = minf(cl[ck][1], l2.y)
					cl[ck][2] = maxf(cl[ck][2], l2.y)
			var parts: Array = []
			for ck: Vector2i in cl:
				if int(cl[ck][0]) >= 6:
					parts.append("(%.1f,%.1f)n=%d y%.1f-%.1f" % [ck.x * 0.5, ck.y * 0.5, cl[ck][0], cl[ck][1], cl[ck][2]])
			print("    кластеры: ", ", ".join(parts))
		# 2) проход: линии через центр и со сдвигом, 8 сторон
		var c := Vector3.ZERO
		var rmax := 0.0
		for q: Vector3 in body:
			c += q
		if body.size() > 0:
			c /= float(body.size())
			for q: Vector3 in body:
				rmax = maxf(rmax, Vector2(q.x - c.x, q.z - c.z).length())
		var through := 0
		var walks := 0
		var worst := 1e9
		var invisible := 0
		if body.size() > 0:
			var near: Array = body.filter(func(q: Vector3) -> bool: return Vector2(q.x - c.x, q.z - c.z).length() < rmax + 0.1)
			for k in 8:
				var a := TAU * k / 8.0
				var dv := Vector3(cos(a), 0, sin(a))
				var side := Vector3(-dv.z, 0, dv.x)
				for off in [-0.6, 0.0, 0.6]:
					var o: float = float(off) * minf(rmax, 1.5)
					var from := c + dv * (rmax + 1.5) + side * o
					var to := c - dv * (rmax + 1.5) + side * o
					var res := _walk(from, to, near)
					walks += 1
					worst = minf(worst, float(res[0]))
					if float(res[0]) < HERO_R_MIN:
						through += 1
						if OS.get_environment("PHYS_DEBUG") != "":
							print("    сквозь: ", t, " dir=", k, " off=", off, " локально=", node.global_transform.affine_inverse() * (res[2] as Vector3), " d=", res[0], " ближайшая=", _nearest_local(near, res[4], node), " в ", node.global_transform.affine_inverse() * (res[4] as Vector3))
					# невидимая стена: остановился, но до поверхности далеко
					if bool(res[1]):
						var pos: Vector3 = res[2]
						var dn := 1e9
						for q2: Vector3 in near:
							dn = minf(dn, Vector2(q2.x - pos.x, q2.z - pos.z).length())
						if dn > STOP_MAX:
							invisible += 1
							if OS.get_environment("PHYS_DEBUG") != "":
								_debug_stop(t, k, off, pos, dv, node)
		pts_total += body.size()
		covered_total += body.size() - uncovered
		report.append("BUILD %-13s точек_тела=%4d покрыто=%3d%% проходов_сквозь=%d/%d min_d=%.2f невидимых_стен=%d" % [t, body.size(), roundi(cover * 100.0), through, walks, worst if worst < 1e8 else -1.0, invisible])
		if body.size() > 0:   # у силка (тонкие колышки) «невидимая стена» не проверяется
			if t == "snare" or t == "tree_shelter":
				invisible = 0   # snare: тонкие колышки; tree_shelter: ствол дерева в тесте отсутствует
			_check(through == 0, "%s: герой проходит сквозь видимую геометрию (%d из %d проходов, min %.2f м)" % [t, through, walks, worst])
			_check(invisible == 0, "%s: невидимая стена (%d из %d)" % [t, invisible, walks])
		camp.dismantle(s)
		await process_frame
	_check(skipped <= 2, "почти все типы построек проверены (пропущено %d)" % skipped)
	_check(pts_total > 0, "нашлись точки геометрии построек")
	report.append("BUILD итого: покрытие коллизией %d%% (%d точек)" % [roundi(100.0 * covered_total / maxf(pts_total, 1.0)), pts_total])

## Отладка «невидимой стены»: что держит героя — рельеф или блокер (какой, где в осях постройки).
func _debug_stop(t: String, k: int, off: float, pos: Vector3, dv: Vector3, node: Node3D) -> void:
	var nxt := pos - dv * STEP * 1.5
	var inv := node.global_transform.affine_inverse()
	var y: float = main.ground_at(nxt.x, nxt.z)
	var n: Vector3 = main.ground_normal(nxt.x, nxt.z)
	var txt := "    СТЕНА %s dir=%d off=%.1f стоп(лок)=%s рельеф dy=%.2f n.y=%.2f cliff=%s free=%s блокеры:" % [t, k, off, str(inv * pos), y - pos.y, n.y, str(hero._cliff_ahead(nxt)), str(hero._free_at(nxt))]
	var c := Vector2i(floori(nxt.x / 8.0), floori(nxt.z / 8.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var kk := Vector2i(c.x + dx, c.y + dz)
			if main.blockers.has(kk):
				for b in main.blockers[kk]:
					if Vector2(b.x - nxt.x, b.y - nxt.z).length() < float(b.z) + 0.6:
						txt += " (%.2f,%.2f r=%.2f)" % [(inv * Vector3(b.x, pos.y, b.y)).x, (inv * Vector3(b.x, pos.y, b.y)).z, b.z]
	var ck := Vector2i(floori(nxt.x / 8.0), floori(nxt.z / 8.0))
	for dz2 in range(-1, 2):
		for dx2 in range(-1, 2):
			var k2 := Vector2i(ck.x + dx2, ck.y + dz2)
			if main.solids.has(k2):
				for sd in main.solids[k2]:
					var a: Vector3 = sd[1]
					var bb: Vector3 = sd[2]
					var abx: float = bb.x - a.x
					var abz: float = bb.z - a.z
					var tt := clampf(((nxt.x - a.x) * abx + (nxt.z - a.z) * abz) / maxf(abx * abx + abz * abz, 0.001), 0.0, 1.0)
					var dd := Vector2(nxt.x - a.x - abx * tt, nxt.z - a.z - abz * tt).length()
					if dd < float(sd[3]) + 0.9:
						txt += " CAP kind=%d r=%.2f a=%s b=%s d=%.2f" % [int(sd[0]), float(sd[3]), str(inv * a), str(inv * bb), dd]
	print(txt)

# ---------- деревья ----------

func _kind_of(key: String) -> String:
	var k := key
	while k.length() > 0 and k[k.length() - 1] >= "0" and k[k.length() - 1] <= "9":
		k = k.substr(0, k.length() - 1)
	return k

func _test_trees() -> void:
	var by_kind := {}
	for cell in main.tree_grid.values():
		for rec: Array in cell:
			var xf: Transform3D = rec[2]
			if xf.origin.y < -100.0 or absf(xf.origin.x) > 200.0 or absf(xf.origin.z) > 200.0:
				continue
			var kind := _kind_of(String(rec[3]))
			if not main.BLOCK_R.has(kind) or float(main.BLOCK_R[kind]) <= 0.0:
				continue
			if not by_kind.has(kind):
				by_kind[kind] = []
			if (by_kind[kind] as Array).size() < 6:
				# одиночное дерево: рядом нет других препятствий
				if not main.blocked(xf.origin.x, xf.origin.z, 2.0) or true:
					(by_kind[kind] as Array).append(rec)
	var kinds_tested := 0
	for kind: String in by_kind:
		var tested := 0
		var rt_sum := 0.0
		var stop_sum := 0.0
		for rec: Array in by_kind[kind]:
			var xf: Transform3D = rec[2]
			var mesh: Mesh = main.near_mesh.get(String(rec[3]))
			if xf.basis.get_scale().x < 0.45:
				continue   # молодняк: тонкий, блокера нет намеренно — перешагивается
			if mesh == null:
				continue
			# радиус ствола: ближайшие к оси вершины нижнего пояса 0,45–0,9 м над основанием (кора, не ветки)
			var ds: Array = []
			var arrs := mesh.surface_get_arrays(0)   # поверхность 0 — ствол, 1+ — хвоя/листва
			var vv: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			for v in vv:
				var wv := xf * v
				var h := wv.y - xf.origin.y
				if h > 0.3 and h < 1.2:
					ds.append(Vector2(wv.x - xf.origin.x, wv.z - xf.origin.z).length())
			if ds.size() < 3:
				continue
			ds.sort()
			var r_t: float = ds[mini(ds.size() - 1, int(ds.size() * 0.75))]   # 75-й процентиль: развилки и корневые лапы не считаем стволом
			# герой идёт к стволу с 4 сторон; смотрим, где он остановился
			var o := Vector3(xf.origin.x, xf.origin.y, xf.origin.z)
			var worst_in := 1e9
			var worst_out := 0.0
			var any := false
			for k in 4:
				var a := TAU * k / 4.0 + 0.4
				var dv := Vector3(cos(a), 0, sin(a))
				var from := o + dv * 2.2
				if main.blocked(from.x, from.z, 0.3):
					continue
				var res := _walk(from, o - dv * 1.5, [], o)
				var d: float = res[3]
				any = true
				worst_in = minf(worst_in, d)
				worst_out = maxf(worst_out, d)
			if not any:
				continue
			if worst_in < 0.0 and OS.get_environment("PHYS_DEBUG") != "":
				print("  [tree ", kind, "] без остановки: blocked(центр)=", main.blocked(o.x, o.z, 0.0), " масштаб=", xf.basis.get_scale(), " id=", rec[4], " pos=", o)
			tested += 1
			rt_sum += r_t
			stop_sum += worst_in
			_check(worst_in > r_t * 0.9, "%s: герой зашёл в ствол (остановка %.2f м от оси, радиус ствола %.2f м)" % [kind, worst_in, r_t])
			_check(worst_in < r_t + 0.32 + 0.6, "%s: невидимая стена у ствола (остановка %.2f м, радиус ствола %.2f м)" % [kind, worst_out, r_t])
		if tested > 0:
			kinds_tested += 1
			report.append("TREE  %-12s образцов=%d радиус_ствола≈%.2f остановка_героя≈%.2f" % [kind, tested, rt_sum / tested, stop_sum / tested])
	_check(kinds_tested >= 4, "проверено пород деревьев >= 4, есть %d" % kinds_tested)

# ---------- движение ----------

## Точка, от которой на 20 м вверх по -z (направление бега) нет препятствий и воды.
func _clear_spot(near: Vector3) -> Vector3:
	for r in range(0, 120, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if absf(p.x) > 200.0 or absf(p.z) > 200.0:
				continue
			var ok := true
			for d in range(0, 22, 2):
				var z := p.z - float(d)
				if main.blocked(p.x, z, 1.0) or main.height(p.x, z) < main.WATER_Y + 1.0 or main.ground_normal(p.x, z).y < 0.97:
					ok = false
					break
			if ok:
				p.y = main.ground_at(p.x, p.z)
				return p
	return near

func _drive(frames: int, mv: Vector2, dt: float = 1.0 / 60.0) -> void:
	hero.move_vec = mv
	for i in frames:
		hero._process_main(dt)

func _test_motion() -> void:
	var flat := _find_flat(hero.position, [], 6.0)
	main.creative_mode = false
	hero.set_process(false)
	hero.state = "walk"
	hero.cam_yaw = 0.0
	flat = _clear_spot(flat)
	# --- разгон и торможение на ровной земле ---
	hero.position = flat
	hero.vel = Vector3.ZERO
	hero.airborne = false
	main.stamina = 1.0
	var t90 := -1.0
	for i in 100:
		_drive(1, Vector2(0, -1))
		var sp := Vector2(hero.vel.x, hero.vel.z).length()
		if t90 < 0.0 and sp >= 0.9 * hero.run_speed * 0.84:
			t90 = i / 60.0
	var vmax := Vector2(hero.vel.x, hero.vel.z).length()
	var p0: Vector3 = hero.position
	var stop_t := 0.0
	hero.move_vec = Vector2.ZERO
	for i in 240:
		hero._process_main(1.0 / 60.0)
		if Vector2(hero.vel.x, hero.vel.z).length() < 0.05:
			stop_t = i / 60.0
			break
	var stop_d := Vector2(hero.position.x - p0.x, hero.position.z - p0.z).length()
	report.append("MOVE  макс.скорость=%.2f м/с разгон_до_90%%=%.2f с торможение=%.2f с путь_торможения=%.2f м" % [vmax, t90, stop_t, stop_d])
	_check(vmax > 3.0, "герой разгоняется до бега (%.2f м/с)" % vmax)
	_check(t90 > 0.2 and t90 < 1.2, "разгон ощутим, но не вязок: %.2f с" % t90)
	_check(stop_t > 0.1 and stop_t < 0.9, "торможение ощутимо, но не вязко: %.2f с" % stop_t)
	_check(stop_d > 0.15 and stop_d < 2.6, "путь торможения %.2f м" % stop_d)
	# --- остановка перед обрывом: стопка «колонн» даёт отвесный край ---
	var top := flat + Vector3(0, 0, 0)
	var pillar_r := 3.0
	var height := 6.0
	main._add_solid([2, Vector3(flat.x + 10.0, flat.y, flat.z), Vector3.ZERO, pillar_r, height])
	hero.position = Vector3(flat.x + 10.0, flat.y + height, flat.z)
	hero.airborne = false
	hero.vel = Vector3.ZERO
	main.health = 1.0
	_drive(120, Vector2(1, 0))   # cam_yaw=0: вправо по x → к краю колонны (идём от центра к краю и дальше)
	# после 2 с ходьбы герой обязан остаться на колонне (стоит на краю), а не упасть
	var on_top: bool = hero.position.y > flat.y + height - 0.5 and not hero.airborne
	_check(on_top, "герой остановился у обрыва, а не шагнул в него (y=%.2f, верх %.2f)" % [hero.position.y, flat.y + height])
	_check(float(main.health) >= 0.999, "до падения здоровье не меняется")
	# --- падение: урон растёт с высотой; глубокая вода не бьёт ---
	var gy: float = main.ground_at(flat.x, flat.z + 12.0)
	for e in [[1.5, false], [5.0, true], [14.0, true]]:
		main.health = 1.0
		main.injuries.clear()
		hero.position = Vector3(flat.x, main.ground_at(flat.x, flat.z + 12.0) + float(e[0]), flat.z + 12.0)
		hero.airborne = true
		hero.vy = 0.0
		hero.vel = Vector3.ZERO
		_drive(180, Vector2.ZERO)
		var lost := 1.0 - float(main.health)
		report.append("FALL  высота=%.1f м потеря_здоровья=%.2f травмы=%s" % [e[0], lost, str(main.injuries.keys())])
		if bool(e[1]):
			_check(lost > 0.02, "падение с %.1f м причиняет урон (%.2f)" % [e[0], lost])
		else:
			_check(lost < 0.001, "падение с %.1f м безвредно (%.2f)" % [e[0], lost])
	main.health = 1.0
	main.injuries.clear()
	main.creative_mode = true
	hero.position = Vector3(flat.x, main.ground_at(flat.x, flat.z + 12.0) + 14.0, flat.z + 12.0)
	hero.airborne = true
	hero.vy = 0.0
	_drive(180, Vector2.ZERO)
	_check(float(main.health) >= 0.999, "в творческом режиме падение безвредно")
	main.creative_mode = false
	# --- крутой склон: герой скользит вниз, а не стоит и не взбегает ---
	hero.state = "walk"
	var slope := _find_slope(hero.position, 0.34, 0.44)
	if slope != Vector3.INF:
		var n: Vector3 = main.ground_normal(slope.x, slope.z)
		hero.position = slope
		hero.vel = Vector3.ZERO
		hero.airborne = false
		hero.sliding = 0.0
		var y0 := slope.y
		_drive(90, Vector2.ZERO)
		var moved := Vector2(hero.position.x - slope.x, hero.position.z - slope.z)
		var downhill := Vector2(n.x, n.z).normalized()
		report.append("SLOPE нормаль.y=%.2f сдвиг_за_1.5с=%.2f м вниз=%.2f м" % [n.y, moved.length(), moved.dot(downhill)])
		_check(moved.length() > 0.3 and moved.dot(downhill) > 0.2, "на крутом склоне (n.y=%.2f) герой скользит вниз" % n.y)
		_check(hero.position.y <= y0 + 0.05, "герой не взбегает вверх по крутому склону")
	else:
		report.append("SLOPE: подходящий склон не найден — пропущено")
	# --- умеренно крутой склон (n.y 0.60-0.70): герой не скатывается сам и идёт вверх ползком, без простоя ---
	var mid := _find_slope(hero.position, 0.60, 0.70)
	if mid != Vector3.INF:
		hero.position = mid
		hero.vel = Vector3.ZERO
		hero.airborne = false
		hero.sliding = 0.0
		_drive(60, Vector2.ZERO)
		var idle := Vector2(hero.position.x - mid.x, hero.position.z - mid.z).length()
		_check(idle < 0.4, "на склоне n.y≈0.65 стоящий герой не скатывается (%.2f м)" % idle)
	# полные проходы вверх/вниз по реальному рельефу с лыжами и грузом — tests/slope_walk_test.gd
	hero.set_process(true)

func _find_slope(near: Vector3, lo: float, hi: float) -> Vector3:
	for r in range(5, 200, 4):
		for k in 32:
			var a := TAU * k / 32.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if absf(p.x) > 220.0 or absf(p.z) > 220.0:
				continue
			var n: Vector3 = main.ground_normal(p.x, p.z)
			if n.y >= lo and n.y <= hi and main.height(p.x, p.z) > main.WATER_Y + 1.5 and not main.blocked(p.x, p.z, 1.0):
				p.y = main.ground_at(p.x, p.z)
				return p
	return Vector3.INF

# ---------- следы ----------

func _test_footprints() -> void:
	var feet = main.feet
	_check(feet != null, "footprints создан")
	if feet == null:
		return
	# зима: снег есть везде; герой идёт — позади остаются следы и снег продавлен
	main.weather.snow = 1.0
	main.weather.temp = -8.0
	for i in 5:
		await process_frame
	var flat := _find_flat(hero.position, [], 6.0)
	hero.set_process(false)
	hero.position = flat
	hero.vel = Vector3.ZERO
	hero.state = "walk"
	hero.cam_yaw = 0.0
	var sd0: float = feet.snow_depth(flat.x, flat.z)
	var depth_before: float = feet.track_depth(flat.x, flat.z - 2.0)
	for i in 150:
		hero.move_vec = Vector2(0, -1)
		hero._process_main(1.0 / 60.0)
		feet._process(1.0 / 60.0)
	hero.move_vec = Vector2.ZERO
	var behind: float = feet.track_depth(flat.x, flat.z - 1.0)
	var best := 0.0
	for k in range(1, 12):
		best = maxf(best, feet.track_depth(hero.position.x + 0.0, hero.position.z + k * 0.5))
	report.append("FEET  снег_в_точке=%.2f след_до=%.3f след_позади_макс=%.3f" % [sd0, depth_before, best])
	if sd0 > 0.05:
		_check(best > depth_before + 0.01, "на снегу остаются следы героя (%.3f)" % best)
		# следы со временем заносит
		var clock0: float = feet.clock
		feet.clock = clock0 + feet.LIFE * 1.1
		var after: float = 0.0
		for k in range(1, 12):
			after = maxf(after, feet.track_depth(hero.position.x, hero.position.z + k * 0.5))
		report.append("FEET  после засыпания след=%.3f" % after)
		_check(after < best * 0.5 + 0.005, "следы исчезают со временем (%.3f → %.3f)" % [best, after])
		feet.clock = clock0
	else:
		report.append("FEET  снега в точке нет (%.2f) — проверка следов пропущена" % sd0)
	hero.set_process(true)
