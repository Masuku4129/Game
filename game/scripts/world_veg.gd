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

## Этапы загрузки чанка (для world_stream): расстановка кусками, затем узлы и записи.
func stages(k: Vector2i, tile: Dictionary) -> Array:
	var box := {"job": null, "b": null}
	var st1 := func(left: int) -> bool:
		if box["job"] == null:
			box["job"] = WC.veg_begin(main, k.x, k.y, rules, counts, tile)   # плитка к этому моменту уже посчитана
		return WC.veg_step(box["job"], left)
	var st2 := func(left: int) -> bool:
		if box["b"] == null:
			box["b"] = _build_begin(k, (box["job"] as Dictionary)["out"])
		return _build_step(box["b"], left)
	return [st1, st2]

## Узлы по группам «правило|вариант»: за один вызов — сколько влезет в бюджет (рывок при загрузке чанка недопустим).
func _build_begin(k: Vector2i, vc: Dictionary) -> Dictionary:
	var data: PackedFloat32Array = vc["data"]
	var cnt := int(vc["n"])
	var groups := {}
	for i in cnt:
		var o := i * WC.STRIDE
		var key := "%d|%d" % [int(data[o + 7]), int(data[o + 6])]
		if not groups.has(key):
			groups[key] = {"ri": int(data[o + 7]), "vi": int(data[o + 6]), "rows": []}
		(groups[key]["rows"] as Array).append(i)
	return {"k": k, "data": data, "groups": groups.values(), "gi": 0, "out": []}

func _build_step(b: Dictionary, budget_us: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var data: PackedFloat32Array = b["data"]
	var groups: Array = b["groups"]
	var out: Array = b["out"]
	while int(b["gi"]) < groups.size():
		var g: Dictionary = groups[int(b["gi"])]
		b["gi"] = int(b["gi"]) + 1
		var r: Array = rules[int(g["ri"])]
		var kind: String = r[0]
		var vi: int = g["vi"]
		var rows: Array = g["rows"]
		var is_tree: bool = lods.has(kind)
		var vars: Array = variants[kind]
		var xs_all: Array = []
		for ri2 in rows:
			var o: int = int(ri2) * WC.STRIDE
			var bs := Basis(Vector3.UP, data[o + 5]).scaled(Vector3(data[o + 3], data[o + 4], data[o + 3]))
			xs_all.append(Transform3D(bs, Vector3(data[o], data[o + 1], data[o + 2])))
		var mesh: Mesh = lods[kind][vi][0] if is_tree else vars[vi][0]
		var csz: float = main._scatter_chunk_m(is_tree, vars[vi][0], xs_all.size())
		for ch: Array in main._chunk_indices(xs_all, csz):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = ch.size()
			var xs: Array = []
			for i in ch.size():
				var xf: Transform3D = xs_all[ch[i]]
				mm.set_instance_transform(i, xf)
				xs.append(xf)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if csz > 0.0:
				mmi.extra_cull_margin = main.CARD_CULL_MARGIN if is_tree else 2.0
			mmi.visibility_range_end = float(r[3]) * (1.0 if is_tree else main.veg_range_k)
			if not is_tree:
				mmi.set_meta("vr0", float(r[3]))
			mmi.visibility_range_end_margin = 22.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if r[4] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mmi)
			out.append(mmi)
			var ids: Array = []
			for i in ch.size():
				ids.append(int(data[int(rows[ch[i]]) * WC.STRIDE + 8]))
			_register(r, vars, vi, mm, xs, ids, is_tree)
		if Time.get_ticks_usec() - t0 >= budget_us:
			nodes[b["k"]] = out
			return false
	nodes[b["k"]] = out
	hide_felled(b["k"])
	return true

func _register(r: Array, vars: Array, vi: int, mm: MultiMesh, xs: Array, ids: Array, is_tree: bool) -> void:
	var kind: String = r[0]
	if is_tree:
		var key: String = kind + str(vi)
		main.near_mesh[key] = vars[vi][0]
		for i in xs.size():
			var o: Vector3 = xs[i].origin
			var gk := Vector2i(floori(o.x / 16.0), floori(o.z / 16.0))
			if not main.tree_grid.has(gk):
				main.tree_grid[gk] = []
			main.tree_grid[gk].append([mm, i, xs[i], key, ids[i]])
	if kind in main.PICK:
		var pk: String = kind
		if pk == "mushroom" and vi < 2:
			pk = "amanita"
		for i in xs.size():
			var po: Vector3 = xs[i].origin
			var pki := pk
			if pk == "pebble" and (main.cliff_k(po.x, po.z) > 0.15 or posmod(int(po.x * 7.3) + int(po.z * 3.1), 4) == 0):
				pki = "flint"
			main._add_pick(po, pki, mm, i)
	var br: float = main.BLOCK_R.get(kind, 0.0)
	var rule := String(r[5])
	for i in xs.size():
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
	main._tools_records(mm, xs, kind, vars[vi])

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

## Снять записи чанка и узлы.
func unload(k: Vector2i) -> void:
	if nodes.has(k):
		WC.free_nodes(nodes[k])
		nodes.erase(k)
	var x0 := float(k.x) * WC.CH
	var z0 := float(k.y) * WC.CH
	var x1 := x0 + WC.CH
	var z1 := z0 + WC.CH
	_purge(main.tree_grid, 16.0, x0, z0, x1, z1, 0, 1)
	_purge(main.blockers, 8.0, x0, z0, x1, z1, 1, 0)
	_purge(main.solids, 8.0, x0, z0, x1, z1, 2, 1)
	_purge(main.seats, 8.0, x0, z0, x1, z1, 3, 0)
	_purge(main.pickables, 8.0, x0, z0, x1, z1, 3, 0)
	_purge(main.res_spots, 8.0, x0, z0, x1, z1, 3, 0)
	_purge(main.fallen_spots, 16.0, x0, z0, x1, z1, 4, 1)

## Удаляет из ячеек словаря записи, чья опорная точка попала в прямоугольник чанка. Режим: 0 — rec[2].origin,
## 1 — Vector3(x, z, r), 2 — sd[1] (solids), 3 — rec[0] (Vector3), 4 — словарь {"a": Vector3}. margin — запас ячеек (solids торчат за край).
func _purge(d: Dictionary, cs: float, x0: float, z0: float, x1: float, z1: float, mode: int, margin: int) -> void:
	for gx in range(floori(x0 / cs) - margin, floori((x1 - 0.001) / cs) + 1 + margin):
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
