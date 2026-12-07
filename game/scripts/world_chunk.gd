extends RefCounted
## Генераторы чанка 128 м для мира 10×10 км (gen_ver >= 4). Всё — детерминированные функции от (map_seed, cx, cz):
## результат не зависит от порядка подгрузки и от соседних чанков (см. docs/WORLD_10KM_DESIGN.md §7).
##
##   terrain_tile(main, cx, cz)          — высоты, нормали, цвета и зоны вершин 97×97 (шаг 4/3 м) без узлов
##   veg_chunk(main, cx, cz, rules, vc)  — расстановка растительности: плоский PackedFloat32Array (STRIDE на экземпляр)
##   build_terrain_nodes / build_veg_nodes — создание узлов (только главный поток); free_nodes — выгрузка
##
## Расстановка повторяет правила main._scatter_all (те же nature_rules.RULES, main._accept, ecology), но:
##  * rng клетки 64 м = хэш(seed, клетка) — не зависит от соседей и порядка;
##  * разрежение крон — только внутри чанка, ствол отступает от границы чанка на радиус своей кроны, поэтому
##    деревья двух соседних чанков не ближе суммы радиусов (спейсинг соблюдается без знания о соседе);
##  * id дерева = хэш(чанк, номер в чанке): стабилен при выгрузке/подгрузке.

const WorldFn := preload("res://scripts/world_fn.gd")
const CH := 128.0
const CELL := 64.0
const SEG := 96                       # сегментов на чанк (шаг 4/3 м, как у старой сетки SIZE/SEG)
const SUB := 32                       # сегментов в куске меша
const STRIDE := 9                     # x, y, z, масштаб X, масштаб Y, yaw, вариант, номер правила, id дерева (float)
const NO_SPACING := ["spruce_dead", "bare", "birch_dead", "snag", "snag_b", "fungus_snag"]

static func chunk_of(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CH), floori(z / CH))

static func chunk_hash(map_seed: int, cx: int, cz: int, salt: int) -> int:
	return WorldFn._mix(cx, cz, map_seed * 31 + salt)

## --- рельеф ---
## Возвращает {hs (97²), nrm (97²), col (97², Color(fd, mud, leaves)), zone (97², Vector2 гарь/болото), zone2 (97², Vector2 трясина/бурелом),
## hh (113², рамка 8 вершин для окружения/нормалей на стыке), m, x0, z0}.
static func terrain_tile(main: Node3D, cx: int, cz: int) -> Dictionary:
	var job := tile_begin(main, cx, cz)
	while not tile_step(job, 1 << 40):
		pass
	return job["tile"]

const HALO := 8                      # вершин рамки: окружение (±7 м) читается без вызовов height()

static func tile_begin(main: Node3D, cx: int, cz: int) -> Dictionary:
	var n := SEG + 1
	var m := n + 2 * HALO
	var hh := PackedFloat32Array(); hh.resize(m * m)
	var hs := PackedFloat32Array(); hs.resize(n * n)
	var nrm := PackedVector3Array(); nrm.resize(n * n)
	var col := PackedColorArray(); col.resize(n * n)
	var zu := PackedVector2Array(); zu.resize(n * n)
	var zu2 := PackedVector2Array(); zu2.resize(n * n)
	var tile := {"cx": cx, "cz": cz, "hs": hs, "nrm": nrm, "col": col, "zone": zu, "zone2": zu2, "hh": hh, "m": m,
		"x0": float(cx) * CH, "z0": float(cz) * CH}
	return {"main": main, "tile": tile, "phase": 0, "row": 0}

## Порция работы не дольше budget_us; true — готово. Фаза 0 — высоты (одна строка ≈ 2,5 мс), фаза 1 — поля вершин.
static func tile_step(job: Dictionary, budget_us: int) -> bool:
	var main: Node3D = job["main"]
	var tile: Dictionary = job["tile"]
	var t0 := Time.get_ticks_usec()
	var n := SEG + 1
	var m: int = tile["m"]
	var step := CH / float(SEG)
	var x0: float = tile["x0"]
	var z0: float = tile["z0"]
	var hh: PackedFloat32Array = tile["hh"]
	if int(job["phase"]) == 0:
		var row: int = job["row"]
		while row < m:
			for ix in m:
				hh[row * m + ix] = main.height(x0 + float(ix - HALO) * step, z0 + float(row - HALO) * step)
			row += 1
			if Time.get_ticks_usec() - t0 >= budget_us:
				job["row"] = row
				return false
		job["phase"] = 1
		job["row"] = 0
	var hs: PackedFloat32Array = tile["hs"]
	var nrm: PackedVector3Array = tile["nrm"]
	var col: PackedColorArray = tile["col"]
	var zu: PackedVector2Array = tile["zone"]
	var zu2: PackedVector2Array = tile["zone2"]
	var wy: float = main.WATER_Y
	var vi0: int = job["row"]
	var nn := n * n
	for i in range(vi0, nn):
		var ix := i % n
		var row2 := i / n
		var j := (row2 + HALO) * m + ix + HALO
		var y := hh[j]
		hs[i] = y
		nrm[i] = Vector3(hh[j - 1] - hh[j + 1], 2.0 * step, hh[j - m] - hh[j + m]).normalized()
		var x := x0 + float(ix) * step
		var z := z0 + float(row2) * step
		var fd: float = main.forest_density(x, z)
		var mud := clampf((wy + 1.2 - y) / 1.5, 0.0, 1.0)
		var leaves := clampf(main.n_detail.get_noise_2d(x * 2.0, z * 2.0) * 0.8 + fd * 0.5, 0.0, 1.0)
		var road_a := 1.0
		if main.road != null and main.road.station_mode:
			var rdd: float = main.road.dist(x, z)
			if rdd < 12.0:
				var tkx: float = clampf(main.road.trail_k(x, z, rdd).x, 0.0, 1.0)
				road_a = 1.0 - tkx
				if main.road.hill_mode:
					# «Холм»: колея — жидкая грязь; ямы — тёмная вода
					mud = maxf(mud, tkx * 0.88)
					mud = maxf(mud, main.road.pit_k(x, z))
			if main.road.hill_mode:
				var pvk: float = main.road.paved_k(x, z)
				if pvk > 0.0:
					road_a = minf(road_a, 1.0 - pvk)
					mud = 0.0
		col[i] = Color(fd, mud, leaves, road_a)
		var zn: int = zone_h(main, x, z, y)
		zu[i] = Vector2(1.0 if zn == 1 else 0.0, 1.0 if zn == 2 else 0.0)
		zu2[i] = Vector2(clampf(swamp_depth(main, x, z, y) / 1.45, 0.0, 1.0) if zn == 2 else 0.0, 1.0 if zn == 4 else 0.0)
		if (i & 7) == 7 and Time.get_ticks_usec() - t0 >= budget_us:
			job["row"] = i + 1
			return false
	return true

## main.zone() с уже известной высотой y в точке (height() не пересчитывается): те же шумы и пороги.
## Плитка считается в рабочем потоке — всё, что она вызывает, обязано только читать неизменяемые данные мира.
static func zone_h(main: Node3D, x: float, z: float, y: float) -> int:
	var jx: float = x + main.n_detail.get_noise_2d(x * 0.7, z * 0.7) * 9.0
	var jz: float = z + main.n_detail.get_noise_2d(z * 0.7 + 50.0, x * 0.7) * 9.0
	var v: float = main.n_zone.get_noise_2d(jx, jz)
	if v < -0.86:
		return 1
	if v < -0.5 and y < main.WATER_Y + 4.5:
		return 2
	if v > 0.2 and v < 0.3:
		return 4
	return 0

## Глубина трясины для поля земли (шейдер): копия main.swamp_depth_at для точки заведомо болотной зоны, y — высота рельефа.
## Отличие — не читаются изменяемые игрой словари (solids, лагерь): их читать из потока нельзя, а цвет земли не должен зависеть
## от того, какие камни/постройки уже расставлены. Для игровой механики по-прежнему main.swamp_depth_at.
static func swamp_depth(main: Node3D, x: float, z: float, h0: float) -> float:
	if main.road != null and main.road.on and main.road.dist(x, z) < main.road.HALF_W + 3.0:
		return 0.0
	var bank := smoothstep(26.0, 38.0, main.river_dist(x, z))
	if bank <= 0.0:
		return 0.0
	if main.lake_k(x, z) > 0.0:
		return 0.0
	if main.beavers != null:
		for c: Dictionary in main.beavers.colonies:
			var cp: Vector3 = c["c"]
			if Vector2(x - cp.x, z - cp.z).length() < 38.0:
				return 0.0
	var mire := smoothstep(0.12, 0.4, main.wet_k(x, z, h0))
	if mire <= 0.0:
		return 0.0
	var wet := smoothstep(-0.25, 0.42, main.n_wet.get_noise_2d(x * 0.72 + 137.0, z * 0.72 - 91.0))
	var pockets := smoothstep(-0.18, 0.5, main.n_detail.get_noise_2d(x * 0.42 - 53.0, z * 0.42 + 211.0))
	var low := clampf((main.WATER_Y + 3.8 - h0) / 3.2, 0.0, 1.0)
	var depth := (0.18 + wet * 0.72 + pockets * 0.38) * low * bank * mire
	var wth = main.weather
	if wth != null:
		depth *= 1.0 + clampf(wth.wet, 0.0, 1.0) * 0.18
		if wth.temp < -2.0:
			depth *= 1.0 - (1.0 - smoothstep(-12.0, -2.0, wth.temp)) * clampf(wth.snow, 0.0, 1.0) * 0.32
	return clampf(depth, 0.0, 1.45)

## Куски меша 32×32 сегмента (3×3 на чанк). Материал общий (передаёт вызывающий).
static func build_terrain_nodes(parent: Node3D, tile: Dictionary, mat: Material, only_sz: int = -1) -> Array:
	var n := SEG + 1
	var step := CH / float(SEG)
	var x0 := float(int(tile["cx"])) * CH
	var z0 := float(int(tile["cz"])) * CH
	var hs: PackedFloat32Array = tile["hs"]
	var nrm: PackedVector3Array = tile["nrm"]
	var col: PackedColorArray = tile["col"]
	var out: Array = []
	var idx := PackedInt32Array()
	var mm := SUB + 1
	for iz in SUB:
		for ix in SUB:
			var a := iz * mm + ix
			idx.append_array([a, a + 1, a + mm, a + 1, a + mm + 1, a + mm])
	for sz in SEG / SUB:
		if only_sz >= 0 and sz != only_sz:
			continue
		for sx in SEG / SUB:
			var v := PackedVector3Array(); v.resize(mm * mm)
			var nn := PackedVector3Array(); nn.resize(mm * mm)
			var cc := PackedColorArray(); cc.resize(mm * mm)
			for jz in mm:
				for jx in mm:
					var gi := (sz * SUB + jz) * n + sx * SUB + jx
					var o := jz * mm + jx
					v[o] = Vector3(x0 + float(sx * SUB + jx) * step, hs[gi], z0 + float(sz * SUB + jz) * step)
					nn[o] = nrm[gi]
					cc[o] = col[gi]
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = nn
			arr[Mesh.ARRAY_COLOR] = cc
			arr[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 2.0
			parent.add_child(mi)
			out.append(mi)
	return out

## --- чистые вычисления для рабочих потоков (WorkerThreadPool): ничего не создают в сцене и не трогают общие словари ---
## Индексы куска 32×32 сегмента общие для всех кусков; строятся один раз в главном потоке (setup), потоки только читают.
static var _terrain_idx := PackedInt32Array()

static func terrain_index() -> PackedInt32Array:
	if _terrain_idx.is_empty():
		var mm := SUB + 1
		var idx := PackedInt32Array()
		idx.resize(SUB * SUB * 6)
		var q := 0
		for iz in SUB:
			for ix in SUB:
				var a := iz * mm + ix
				idx[q] = a
				idx[q + 1] = a + 1
				idx[q + 2] = a + mm
				idx[q + 3] = a + 1
				idx[q + 4] = a + mm + 1
				idx[q + 5] = a + mm
				q += 6
		_terrain_idx = idx
	return _terrain_idx

## Массивы 9 кусков меша рельефа чанка: [[вершины, нормали, цвета], ...] в порядке sz*3+sx. Узлы из них — make_terrain_piece.
static func terrain_arrays(tile: Dictionary) -> Array:
	var n := SEG + 1
	var step := CH / float(SEG)
	var x0 := float(int(tile["cx"])) * CH
	var z0 := float(int(tile["cz"])) * CH
	var hs: PackedFloat32Array = tile["hs"]
	var nrm: PackedVector3Array = tile["nrm"]
	var col: PackedColorArray = tile["col"]
	var mm := SUB + 1
	var out: Array = []
	for sz in SEG / SUB:
		for sx in SEG / SUB:
			var v := PackedVector3Array(); v.resize(mm * mm)
			var nn := PackedVector3Array(); nn.resize(mm * mm)
			var cc := PackedColorArray(); cc.resize(mm * mm)
			for jz in mm:
				var gz := (sz * SUB + jz) * n + sx * SUB
				var zw := z0 + float(sz * SUB + jz) * step
				for jx in mm:
					var gi := gz + jx
					var o := jz * mm + jx
					v[o] = Vector3(x0 + float(sx * SUB + jx) * step, hs[gi], zw)
					nn[o] = nrm[gi]
					cc[o] = col[gi]
			out.append([v, nn, cc])
	return out

## Узел одного куска рельефа из terrain_arrays (главный поток, ≈0,2–0,4 мс).
static func make_terrain_piece(parent: Node3D, piece: Array, mat: Material) -> MeshInstance3D:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = piece[0]
	arr[Mesh.ARRAY_NORMAL] = piece[1]
	arr[Mesh.ARRAY_COLOR] = piece[2]
	arr[Mesh.ARRAY_INDEX] = terrain_index()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.0
	parent.add_child(mi)
	return mi

## Карты-окна чанка (PER×PER): [высоты RF как байты, зоны RGBA8]. Копия прежнего world_scene._write_window, но без записи в картинки.
static func window_blocks(tile: Dictionary) -> Array:
	var per := SEG
	var hs: PackedFloat32Array = tile["hs"]
	var zu: PackedVector2Array = tile["zone"]
	var zu2: PackedVector2Array = tile["zone2"]
	var n := SEG + 1
	var hb := PackedFloat32Array()
	hb.resize(per * per)
	var zb := PackedByteArray()
	zb.resize(per * per * 4)
	for jz in per:
		for jx in per:
			var si := jz * n + jx
			var di := jz * per + jx
			hb[di] = hs[si]
			var a: Vector2 = zu[si]
			var b: Vector2 = zu2[si]
			zb[di * 4] = int(a.x * 255.0)
			zb[di * 4 + 1] = int(a.y * 255.0)
			zb[di * 4 + 2] = int(b.x * 255.0)
			zb[di * 4 + 3] = int(b.y * 255.0)
	return [hb.to_byte_array(), zb]

## Группы расстановки для узлов MultiMesh: что раньше делали world_veg._build_begin/_build_step в главном потоке.
## Возвращает Array кусков {ri, vi, n, buf (PackedFloat32Array, 12 float на экземпляр: готовый буфер MultiMesh), xs (Array Transform3D),
## ids (PackedInt32Array)}. Разбиение на куски — как у main._scatter_chunk_m/_chunk_indices (деревья 24 м, тяжёлая мелочь 16 м).
## tris: вид -> PackedInt32Array треугольников по вариантам; lod_kinds: вид -> true (деревья с лёгкими LOD-вариантами).
static func veg_pieces(vc: Dictionary, rules: Array, tris: Dictionary, lod_kinds: Dictionary, no_chunks: bool, tree_chunk_m: float, tris_min: int) -> Array:
	var data: PackedFloat32Array = vc["data"]
	var cnt := int(vc["n"])
	var groups := {}
	for i in cnt:
		var o := i * STRIDE
		var key := (int(data[o + 7]) << 16) | int(data[o + 6])
		if not groups.has(key):
			groups[key] = {"ri": int(data[o + 7]), "vi": int(data[o + 6]), "rows": []}
		(groups[key]["rows"] as Array).append(i)
	var out: Array = []
	for g: Dictionary in groups.values():
		var r: Array = rules[int(g["ri"])]
		var kind: String = r[0]
		var vi: int = g["vi"]
		var rows: Array = g["rows"]
		var is_tree: bool = lod_kinds.has(kind)
		var nrow := rows.size()
		var csz := 0.0
		if not no_chunks:
			if is_tree:
				csz = tree_chunk_m
			else:
				var tv: PackedInt32Array = tris.get(kind, PackedInt32Array())
				var tn := int(tv[vi]) if vi < tv.size() else 0
				csz = 16.0 if nrow * tn >= tris_min else 0.0
		# разбиение по клеткам csz (порядок внутри куска сохраняется — как main._chunk_indices)
		var cells: Array
		if csz <= 0.0 or nrow <= 1:
			var all: Array = []
			for q in nrow:
				all.append(q)
			cells = [all]
		else:
			var gd := {}
			for q in nrow:
				var o := int(rows[q]) * STRIDE
				var gk := Vector2i(floori(data[o] / csz), floori(data[o + 2] / csz))
				if not gd.has(gk):
					gd[gk] = []
				(gd[gk] as Array).append(q)
			cells = gd.values()
		for ch: Array in cells:
			var m := ch.size()
			var buf := PackedFloat32Array()
			buf.resize(m * 12)
			var xs: Array = []
			xs.resize(m)
			var ids := PackedInt32Array()
			ids.resize(m)
			for q in m:
				var o := int(rows[ch[q]]) * STRIDE
				var b := Basis(Vector3.UP, data[o + 5]).scaled(Vector3(data[o + 3], data[o + 4], data[o + 3]))
				var org := Vector3(data[o], data[o + 1], data[o + 2])
				xs[q] = Transform3D(b, org)
				ids[q] = int(data[o + 8])
				var w := q * 12
				# раскладка RenderingServer.multimesh_set_buffer: строки базиса (x.x y.x z.x), затем начало по каждой оси
				buf[w] = b.x.x
				buf[w + 1] = b.y.x
				buf[w + 2] = b.z.x
				buf[w + 3] = org.x
				buf[w + 4] = b.x.y
				buf[w + 5] = b.y.y
				buf[w + 6] = b.z.y
				buf[w + 7] = org.y
				buf[w + 8] = b.x.z
				buf[w + 9] = b.y.z
				buf[w + 10] = b.z.z
				buf[w + 11] = org.z
			out.append({"ri": g["ri"], "vi": vi, "n": m, "csz": csz, "buf": buf, "xs": xs, "ids": ids})
	return out

## --- выборки из окна рельефа (хп: рамка в 1 вершину; для окружения ±8 м читаем и за краем с зажимом) ---
static func th(tile: Dictionary, x: float, z: float) -> float:
	var step := CH / float(SEG)
	var m: int = tile["m"]
	var hh: PackedFloat32Array = tile["hh"]
	var fx := clampf((x - float(tile["x0"])) / step + float(HALO), 0.0, float(m) - 1.001)
	var fz := clampf((z - float(tile["z0"])) / step + float(HALO), 0.0, float(m) - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i := iz * m + ix
	return lerpf(lerpf(hh[i], hh[i + 1], tx), lerpf(hh[i + m], hh[i + m + 1], tx), tz)

static func tnrm(tile: Dictionary, x: float, z: float) -> Vector3:
	var step := CH / float(SEG)
	var m: int = tile["m"]
	var hh: PackedFloat32Array = tile["hh"]
	var ix := clampi(roundi((x - float(tile["x0"])) / step) + HALO, 1, m - 2)
	var iz := clampi(roundi((z - float(tile["z0"])) / step) + HALO, 1, m - 2)
	var j := iz * m + ix
	return Vector3(hh[j - 1] - hh[j + 1], 2.0 * step, hh[j - m] - hh[j + m]).normalized()

static func _vi(tile: Dictionary, x: float, z: float) -> int:
	var step := CH / float(SEG)
	var ix := clampi(roundi((x - float(tile["x0"])) / step), 0, SEG)
	var iz := clampi(roundi((z - float(tile["z0"])) / step), 0, SEG)
	return iz * (SEG + 1) + ix

static func tfd(tile: Dictionary, x: float, z: float) -> float:
	return (tile["col"] as PackedColorArray)[_vi(tile, x, z)].r

static func tzone(tile: Dictionary, x: float, z: float) -> int:
	var i := _vi(tile, x, z)
	var a: Vector2 = (tile["zone"] as PackedVector2Array)[i]
	if a.x > 0.5:
		return 1
	if a.y > 0.5:
		return 2
	if (tile["zone2"] as PackedVector2Array)[i].y > 0.5:
		return 4
	return 0

## Копия main._accept для gen_ver >= 4: высота/уклон/густота/зона берутся из окна рельефа (y — высота, посчитанная вызывающим).
## Логика правил та же; при правке main._accept править и здесь.
static func accept(main: Node3D, eco: RefCounted, kind: String, x: float, z: float, rng: RandomNumberGenerator, tile: Dictionary, y: float) -> bool:
	var WATER_Y: float = main.WATER_Y
	if main.road != null and main.road.on and (main.road.dist(x, z) < main.road.CLEAR or main.road.in_plat(x, z)):
		return false   # дорога и площадки (старт, станция) свободны от растительности
	if kind == "boulder":
		return (1.0 - tnrm(tile, x, z).y) > 0.3 and y > WATER_Y + 0.5 and rng.randf() < 0.35
	if kind == "reed":
		return y > WATER_Y - 0.5 and y < WATER_Y + 0.35 and rng.randf() < 0.9
	if kind == "pebble":
		return y > WATER_Y - 0.6 and y < WATER_Y + 1.2 or rng.randf() < 0.15
	if y < WATER_Y + 0.3:
		return kind == "rock" and y > WATER_Y - 0.8 and rng.randf() < 0.3
	if kind.begins_with("g_"):
		var g_ok: bool = main.locations != null and main.locations.accept(kind, x, z, rng)
		if g_ok and y < WATER_Y + 0.35 and kind in ["g_cedar", "g_birch", "g_clearcut", "g_stone_juniper"]:
			return false
		return g_ok
	if kind.begins_with("e_"):
		return eco != null and eco.accept(kind, x, z, rng)
	var slope := 1.0 - tnrm(tile, x, z).y
	var fd := tfd(tile, x, z)
	var bio: float = main.biome(x, z)
	var zn := tzone(tile, x, z)
	match kind:
		"burnt_z":
			return zn == 1 and slope < 0.35 and rng.randf() < 0.85
		"windfall_z":
			return zn == 4 and slope < 0.3 and rng.randf() < 0.8
		"bog_z":
			return zn == 2 and slope < 0.2 and rng.randf() < 0.9
		"rocky_z":
			return slope > 0.16 and y > WATER_Y + 0.8 and rng.randf() < clampf((slope - 0.12) * 1.8, 0.08, 0.42)
		"meadow":
			return zn == 0 and slope < 0.2 and rng.randf() < (1.0 - fd) * 0.8
		"bank":
			return slope < 0.3 and y < WATER_Y + 0.9 and main.river_dist(x, z) < 22.0 and rng.randf() < 0.8
	return true

## Какие правила стоит пробовать в клетке 64 м: правила привязаны к зоне/воде/склону/локации — если в клетке им
## негде сработать, попытки (десятки тысяч) не тратим. Результат зависит только от рельефа клетки.
static func cell_flags(main: Node3D, tile: Dictionary, x0: float, z0: float) -> Dictionary:
	var z1 := 0
	var z2 := 0
	var z4 := 0
	var low := false
	var steep := false
	var step := CH / float(SEG)
	var xx := x0
	while xx <= x0 + CELL:
		var zz := z0
		while zz <= z0 + CELL:
			var zn := tzone(tile, xx, zz)
			if zn == 1: z1 += 1
			elif zn == 2: z2 += 1
			elif zn == 4: z4 += 1
			if th(tile, xx, zz) < float(main.WATER_Y) + 1.8:
				low = true
			if 1.0 - tnrm(tile, xx, zz).y > 0.16:
				steep = true
			zz += 4.0
		xx += 4.0
	var loc := false
	if main.locations != null:
		for s in main.locations.sites:
			var sp: Vector3 = s["pos"]
			if Vector2(sp.x - (x0 + CELL * 0.5), sp.z - (z0 + CELL * 0.5)).length() < float(s["r"]) + CELL * 0.8:
				loc = true
				break
	return {"burnt_z": z1 > 0, "bog_z": z2 > 0, "windfall_z": z4 > 0, "bank": low, "reed": low, "e_bank_tree": low, "rocky_z": steep, "g": loc}

## --- растительность ---
## var_counts: вид -> число вариантов меша (реальные берёт main._variants(kind).size()).
## Возвращает {"data": PackedFloat32Array, "n": int, "trees": int}.
static func veg_chunk(main: Node3D, cx: int, cz: int, rules: Array, var_counts: Dictionary, tile: Dictionary = {}) -> Dictionary:
	if tile.is_empty():
		tile = terrain_tile(main, cx, cz)
	var job := veg_begin(main, cx, cz, rules, var_counts, tile)
	while not veg_step(job, 1 << 40):
		pass
	return job["out"]

## Возобновляемая расстановка: каждый job владеет своим экземпляром ecology (fork), поэтому несколько чанков
## могут грузиться вперемежку, не портя разрежение и кеши друг друга.
static func veg_begin(main: Node3D, cx: int, cz: int, rules: Array, var_counts: Dictionary, tile: Dictionary) -> Dictionary:
	var eco = main.eco.fork()
	eco.set_tile(tile)
	return {"main": main, "eco": eco, "cx": cx, "cz": cz, "rules": rules, "vc": var_counts, "tile": tile, "q": 0, "ri": -1,
		"data": PackedFloat32Array(), "n": 0, "trees": 0, "rng": null, "fl": {}, "serial": 0, "out": {}, "lite": bool(main.get("veg_lite"))}

static func veg_step(job: Dictionary, budget_us: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var main: Node3D = job["main"]
	var eco = job["eco"]
	var tile: Dictionary = job["tile"]
	var rules: Array = job["rules"]
	var var_counts: Dictionary = job["vc"]
	var map_seed: int = main.map_seed
	var cx: int = job["cx"]
	var cz: int = job["cz"]
	var bx0 := float(cx) * CH
	var bz0 := float(cz) * CH
	var bx1 := bx0 + CH
	var bz1 := bz0 + CH
	var data: PackedFloat32Array = job["data"]
	while int(job["q"]) < 4:
		var q: int = job["q"]
		var ccx := cx * 2 + (q & 1)
		var ccz := cz * 2 + (q >> 1)
		var x0 := float(ccx) * CELL
		var z0 := float(ccz) * CELL
		if int(job["ri"]) < 0:
			var rng0 := RandomNumberGenerator.new()
			rng0.seed = chunk_hash(map_seed, ccx, ccz, 0x5bd1e995)
			job["rng"] = rng0
			job["fl"] = cell_flags(main, tile, x0, z0)
			job["serial"] = 0
			job["ri"] = 0
			job["k"] = 0
			if Time.get_ticks_usec() - t0 >= budget_us:
				return false
		var rng: RandomNumberGenerator = job["rng"]
		var fl: Dictionary = job["fl"]
		var ri: int = job["ri"]
		while ri < rules.size():
			var r: Array = rules[ri]
			var kind: String = r[0]
			var vcnt: int = int(var_counts.get(kind, 0))
			var rule := String(r[5])
			var skip: bool = vcnt <= 0 or (fl.has(rule) and not fl[rule]) or (rule.begins_with("g_") and not fl["g"])
			if not skip:
				var attempts := int(r[1]) * 4
				if kind in main.FOREST_DENSITY_SPECIES:
					attempts = int(round(float(attempts) * main.FOREST_DENSITY_V3))
				var v3_tree: bool = kind in main.TREE_KINDS and rule.begins_with("e_")
				var is_tree: bool = kind in main.TREE_KINDS
				if bool(job.get("lite", false)) and not is_tree:
					attempts = maxi(1, attempts / 10)   # КамАЗ едет: кусты, трава, мусор — в 10 раз реже (деревья остаются)
				var spaced: bool = is_tree or kind in NO_SPACING
				var sc: Vector2 = r[2]
				var k0: int = job["k"]
				for k in range(k0, attempts):
					if (k & 31) == 31 and Time.get_ticks_usec() - t0 >= budget_us:
						job["k"] = k
						job["data"] = data
						return false
					var x := x0 + rng.randf() * CELL
					var z := z0 + rng.randf() * CELL
					var y := th(tile, x, z)
					if not accept(main, eco, rule, x, z, rng, tile, y):
						continue
					var vi := rng.randi() % vcnt
					var s := rng.randf_range(sc.x, sc.y)
					if v3_tree and rule != "e_young_conifer":
						s = eco.tree_scale(kind, eco.env_at(x, z), rng)
					if spaced:
						var cr: float = eco.crown_r(kind, s)
						# ствол не ближе радиуса кроны к границе чанка (спейсинг соседних чанков выполняется сам)
						if x - bx0 < cr or bx1 - x < cr or z - bz0 < cr or bz1 - z < cr:
							continue
						if not eco.spacing_ok(x, z, cr):
							continue
						eco.spacing_add(x, z, cr)
					var yaw := rng.randf() * TAU
					var sy := s * rng.randf_range(0.9, 1.1)
					var id := -1.0
					if is_tree:
						job["trees"] = int(job["trees"]) + 1
						id = float(chunk_hash(map_seed, ccx, ccz, 0x7e3 + int(job["serial"])) & 0xffffff)
						job["serial"] = int(job["serial"]) + 1
					data.append_array([x, y - 0.05, z, s, sy, yaw, float(vi), float(ri), id])
					job["n"] = int(job["n"]) + 1
			ri += 1
			job["ri"] = ri
			job["k"] = 0
			if Time.get_ticks_usec() - t0 >= budget_us:
				job["data"] = data
				return false
		job["q"] = q + 1
		job["ri"] = -1
	job["data"] = data
	job["out"] = {"data": data, "n": job["n"], "trees": job["trees"]}
	return true

## Узлы MultiMesh чанка: куски по _scatter_chunk_m (как в _scatter_all). variants: вид -> Array вариантов [mesh, ...];
## lods: вид -> Array лёгких вариантов деревьев. Возвращает Array узлов (для free_nodes).
static func build_veg_nodes(main: Node3D, parent: Node3D, vc: Dictionary, rules: Array, variants: Dictionary, lods: Dictionary) -> Array:
	var data: PackedFloat32Array = vc["data"]
	var groups := {}                           # "вид|вариант" -> {ri, kind, vi, xs: Array[Transform3D]}
	var cnt := int(vc["n"])
	for i in cnt:
		var o := i * STRIDE
		var ri := int(data[o + 7])
		var vi := int(data[o + 6])
		var r: Array = rules[ri]
		var key := "%s|%d|%d" % [r[0], vi, ri]
		if not groups.has(key):
			groups[key] = {"ri": ri, "kind": String(r[0]), "vi": vi, "xs": []}
		var b := Basis(Vector3.UP, data[o + 5]).scaled(Vector3(data[o + 3], data[o + 4], data[o + 3]))
		(groups[key]["xs"] as Array).append(Transform3D(b, Vector3(data[o], data[o + 1], data[o + 2])))
	var out: Array = []
	for key in groups:
		var g: Dictionary = groups[key]
		var r: Array = rules[int(g["ri"])]
		var kind: String = g["kind"]
		var vi: int = g["vi"]
		var xs_all: Array = g["xs"]
		var is_tree: bool = lods.has(kind)
		var mesh: Mesh = (lods[kind][vi][0] if is_tree else variants[kind][vi][0])
		var csz: float = main._scatter_chunk_m(is_tree, variants[kind][vi][0], xs_all.size())
		for ch: Array in main._chunk_indices(xs_all, csz):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = ch.size()
			for i in ch.size():
				mm.set_instance_transform(i, xs_all[ch[i]])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if csz > 0.0:
				mmi.extra_cull_margin = main.CARD_CULL_MARGIN if is_tree else 2.0
			mmi.visibility_range_end = float(r[3]) * (1.0 if is_tree else main.veg_range_k)
			mmi.visibility_range_end_margin = 14.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if r[4] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mmi)
			out.append(mmi)
	return out

static func free_nodes(nodes: Array) -> void:
	for nd in nodes:
		if is_instance_valid(nd):
			(nd as Node).get_parent().remove_child(nd)
			(nd as Node).free()
	nodes.clear()
