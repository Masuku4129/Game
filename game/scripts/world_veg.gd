extends RefCounted
## Растительность потокового мира: расстановка чанка (world_chunk.veg_*), узлы MultiMesh и записи для игры
## (tree_grid, blockers, solids, seats, pickables, res_spots, fallen_spots) — при загрузке чанка добавляются, при выгрузке снимаются.
## Те же правила, что у main._scatter_all (gen_ver >= 3); отличие — расстановка идёт кусками по бюджету кадра.

const WC = preload("res://scripts/world_chunk.gd")

var main: Node3D
var rules: Array = []
var variants := {}      # вид -> варианты (полные модели)
var lods := {}          # вид -> лёгкие варианты деревьев
var counts := {}
var nodes := {}         # Vector2i -> Array узлов
var parent: Node3D
var tris := {}          # вид -> PackedInt32Array треугольников по вариантам (для разбиения на куски в потоке)
var no_chunks := false  # переключатель замеров TAIGA_NO_CHUNKS (как в main._scatter_chunk_m)
const REG_BATCH := 160  # экземпляров за один шаг регистрации записей (кусок деревьев ~24 м — обычно один шаг)

func setup(m: Node3D, par: Node3D) -> void:
	main = m
	parent = par
	rules = preload("res://scripts/nature_rules.gd").RULES.duplicate()
	main.eco = preload("res://scripts/ecology.gd").new()
	main.eco.setup(main)
	for r in rules:
		var kind: String = r[0]
		if variants.has(kind):
			continue
		var v: Array = main._variants(kind)
		variants[kind] = v
		if kind in main.SEASONAL_KINDS:
			main.pv.seasonalize(kind, v)
		if kind in main.TREE_KINDS:
			main.pv.lod = true
			lods[kind] = main._variants(kind)
			main.pv.lod = false
		counts[kind] = v.size()
		var tv := PackedInt32Array()
		for vv in v:
			tv.append(main._mesh_tris(vv[0]))
		tris[kind] = tv
	no_chunks = OS.get_environment("TAIGA_NO_CHUNKS") != ""
	# кеш «места вида» читается из потоков расстановки — прогреваем в главном потоке, чтобы потоки его только читали
	if main.locations != null:
		for st in main.locations.sites:
			main.locations._sites_of(st["kind"])

## Состояние сборки узлов чанка из готовых кусков (world_chunk.veg_pieces, посчитаны в потоке).
func build_begin(k: Vector2i, pieces: Array) -> Dictionary:
	return {"k": k, "pieces": pieces, "pi": 0, "phase": 0, "reg": 0, "mm": null, "out": []}

## Один шаг: узел MultiMesh куска (буфер уже готов — без set_instance_transform на каждый экземпляр), затем порции регистрации.
## Возвращает true, когда готов весь чанк; false — бюджет исчерпан.
func build_step(b: Dictionary, budget_us: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var pieces: Array = b["pieces"]
	var out: Array = b["out"]
	nodes[b["k"]] = out
	while int(b["pi"]) < pieces.size():
		var pc: Dictionary = pieces[int(b["pi"])]
		var r: Array = rules[int(pc["ri"])]
		var kind: String = r[0]
		var vi: int = pc["vi"]
		var n: int = pc["n"]
		var is_tree: bool = lods.has(kind)
		var vars: Array = variants[kind]
		if int(b["phase"]) == 0:
			var mesh: Mesh = lods[kind][vi][0] if is_tree else vars[vi][0]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = n
			mm.buffer = pc["buf"]
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if float(pc["csz"]) > 0.0:
				mmi.extra_cull_margin = main.CARD_CULL_MARGIN if is_tree else 2.0
			mmi.visibility_range_end = float(r[3]) * (1.0 if is_tree else main.veg_range_k)
			if not is_tree:
				mmi.set_meta("vr0", float(r[3]))
			mmi.visibility_range_end_margin = 22.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if r[4] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mmi)
			out.append(mmi)
			b["mm"] = mm
			b["phase"] = 1
			b["reg"] = 0
			if Time.get_ticks_usec() - t0 >= budget_us:
				return false
		var mm2: MultiMesh = b["mm"]
		var i0: int = b["reg"]
		var whole: bool = kind == "fallen0" or kind == "fallen1" or kind == "mosslog"   # записи хранят индекс в MultiMesh — одним куском
		var i1 := n if whole else mini(i0 + REG_BATCH, n)
		_register(r, vars, vi, mm2, pc["xs"], pc["ids"], is_tree, i0, i1)
		b["reg"] = i1
		if i1 >= n:
			b["pi"] = int(b["pi"]) + 1
			b["phase"] = 0
			b["mm"] = null
			pc.erase("buf")
			pc.erase("xs")
		if Time.get_ticks_usec() - t0 >= budget_us and int(b["pi"]) < pieces.size():
			return false
	hide_felled(b["k"])
	return true

func _register(r: Array, vars: Array, vi: int, mm: MultiMesh, xs: Array, ids: PackedInt32Array, is_tree: bool, i0: int, i1: int) -> void:
	var kind: String = r[0]
	if is_tree:
		var key: String = kind + str(vi)
		main.near_mesh[key] = vars[vi][0]
		for i in range(i0, i1):
			var o: Vector3 = xs[i].origin
			var gk := Vector2i(floori(o.x / 16.0), floori(o.z / 16.0))
			if not main.tree_grid.has(gk):
				main.tree_grid[gk] = []
			main.tree_grid[gk].append([mm, i, xs[i], key, ids[i]])
	if kind in main.PICK:
		var pk: String = kind
		if pk == "mushroom" and vi < 2:
			pk = "amanita"
		for i in range(i0, i1):
			var po: Vector3 = xs[i].origin
			var pki := pk
			if pk == "pebble" and (main.cliff_k(po.x, po.z) > 0.15 or posmod(int(po.x * 7.3) + int(po.z * 3.1), 4) == 0):
				pki = "flint"
			main._add_pick(po, pki, mm, i)
	var br: float = main.BLOCK_R.get(kind, 0.0)
	var rule := String(r[5])
	for i in range(i0, i1):
		var t: Transform3D = xs[i]
		var x := t.origin.x
		var z := t.origin.z
		var s := t.basis.x.length()
		var by := t.origin.y
		if kind in ["rock", "mossrock", "slab", "outcrop", "split_rock"]:
			var rsc: Vector3 = vars[vi][2]
			var hr: float = (rsc.x + rsc.z) * 0.45 * s
			var ht: float = rsc.y * 0.9 * s
			if ht > 0.12:
				main._add_solid([0, Vector3(x, by, z), Vector3.ZERO, hr, ht])
			if ht > 0.85:
				main._add_blocker(x, z, maxf(hr * 0.96 + 0.12, 0.55))
		elif kind == "stump":
			main._add_solid([2, Vector3(x, by, z), Vector3.ZERO, 0.45 * s, 0.75 * s])
			main._add_blocker(x, z, br * s)
			main._add_seat(Vector3(x, by + 0.75 * s, z), fposmod(x * 12.9898 + z * 78.233, TAU))
		elif kind == "mosslog" or kind == "windfall":
			main._add_log_solid(t, vars[vi], kind)
		elif br > 0.0 and not (kind == "spruce" and (rule == "under" or rule == "e_young_conifer")):
			main._add_blocker(x, z, br * s)
	main._tools_records(mm, xs if (i0 == 0 and i1 == xs.size()) else xs.slice(i0, i1), kind, vars[vi])

## Срубленные деревья чанка (состояние хранится в chunk_stream по координатам) снова прячем при загрузке чанка и после загрузки сохранения.
func hide_felled(k: Vector2i) -> void:
	if main.chunk_stream == null or main.tools_world == null:
		return
	var ts: Dictionary = main.chunk_stream.read_state(Vector3(float(k.x) * WC.CH + 1.0, 0.0, float(k.y) * WC.CH + 1.0), "tree_state")
	if ts.is_empty():
		return
	for gx in range(k.x * 8, k.x * 8 + 8):
		for gz in range(k.y * 8, k.y * 8 + 8):
			var cell: Array = main.tree_grid.get(Vector2i(gx, gz), [])
			for rec: Array in cell.duplicate():
				var o: Vector3 = (rec[2] as Transform3D).origin
				if o.y < -400.0:
					continue
				if ts.has("%d:%d" % [roundi(o.x * 10.0), roundi(o.z * 10.0)]):
					main.tools_world._hide_tree(rec, false)

## Снять записи чанка и узлы за один вызов (тесты, быстрая очистка).
func unload(k: Vector2i) -> void:
	var st := unload_begin(k)
	while not unload_step(st, 1 << 40):
		pass

## Выгрузка порциями: узлы по 16 штук, затем очистка словарей игры по столбцам ячеек — без разового рывка на сотни узлов.
const PURGES := [["tree_grid", 16.0, 0, 1], ["blockers", 8.0, 1, 0], ["solids", 8.0, 2, 1], ["seats", 8.0, 3, 0],
	["pickables", 8.0, 3, 0], ["res_spots", 8.0, 3, 0], ["fallen_spots", 16.0, 4, 1]]

func unload_begin(k: Vector2i) -> Dictionary:
	var arr: Array = nodes.get(k, [])
	nodes.erase(k)
	return {"k": k, "nodes": arr, "ni": 0, "pj": 0, "gx": -1000000}

func unload_step(st: Dictionary, budget_us: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var arr: Array = st["nodes"]
	while int(st["ni"]) < arr.size():
		var i0: int = st["ni"]
		var i1 := mini(i0 + 16, arr.size())
		for i in range(i0, i1):
			var nd: Node = arr[i]
			if is_instance_valid(nd):
				nd.get_parent().remove_child(nd)
				nd.free()
		st["ni"] = i1
		if Time.get_ticks_usec() - t0 >= budget_us:
			return false
	var k: Vector2i = st["k"]
	var x0 := float(k.x) * WC.CH
	var z0 := float(k.y) * WC.CH
	var x1 := x0 + WC.CH
	var z1 := z0 + WC.CH
	while int(st["pj"]) < PURGES.size():
		var pj: Array = PURGES[int(st["pj"])]
		var d: Dictionary = main.get(pj[0])
		var cs: float = pj[1]
		var mg: int = pj[3]
		var gx0 := floori(x0 / cs) - mg
		var gx1 := floori((x1 - 0.001) / cs) + 1 + mg
		var gx: int = int(st["gx"]) if int(st["gx"]) > -1000000 else gx0
		while gx < gx1:
			_purge_col(d, cs, x0, z0, x1, z1, int(pj[2]), mg, gx)
			gx += 1
			if Time.get_ticks_usec() - t0 >= budget_us:
				st["gx"] = gx
				if gx >= gx1:
					st["pj"] = int(st["pj"]) + 1
					st["gx"] = -1000000
				return int(st["pj"]) >= PURGES.size()
		st["pj"] = int(st["pj"]) + 1
		st["gx"] = -1000000
	return true

## Удаляет из ячеек словаря записи, чья опорная точка попала в прямоугольник чанка. Режим: 0 — rec[2].origin,
## 1 — Vector3(x, z, r), 2 — sd[1] (solids), 3 — rec[0] (Vector3), 4 — словарь {"a": Vector3}. margin — запас ячеек (solids торчат за край).
func _purge_col(d: Dictionary, cs: float, x0: float, z0: float, x1: float, z1: float, mode: int, margin: int, gx: int) -> void:
	for gz in range(floori(z0 / cs) - margin, floori((z1 - 0.001) / cs) + 1 + margin):
		var key := Vector2i(gx, gz)
		if not d.has(key):
			continue
		var arr: Array = d[key]
		var keep: Array = []
		for rec in arr:
			var px := 0.0
			var pz := 0.0
			match mode:
				0:
					var o: Vector3 = (rec[2] as Transform3D).origin
					px = o.x
					pz = o.z
				1:
					var v: Vector3 = rec
					px = v.x
					pz = v.y
				2:
					var a: Vector3 = rec[1]
					px = a.x
					pz = a.z
				3:
					var q: Vector3 = rec[0]
					px = q.x
					pz = q.z
				4:
					var a2: Vector3 = rec["a"]
					px = a2.x
					pz = a2.z
			if not (px >= x0 and px < x1 and pz >= z0 and pz < z1):
				keep.append(rec)
		if keep.is_empty():
			d.erase(key)
		else:
			d[key] = keep
