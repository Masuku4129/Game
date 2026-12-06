extends Node3D
## Потоковый мир «Станция» (gen_ver >= 5) в сцене: рельеф кусками 128 м вокруг героя, карты-окна («бублик» 384²,
## период 512 м) для шейдеров земли/воды/тумана, водная плоскость за героем, высота земли по загруженным плиткам.
## Ядро — world_chunk.gd (плитки, узлы) и world_stream.gd (очередь с бюджетом кадра, гистерезис).
## Старые миры (gen_ver <= 3) этот узел не создают и работают как прежде.

const WC = preload("res://scripts/world_chunk.gd")
const WS = preload("res://scripts/world_stream.gd")
const TN := 384            # размер карт-окон, текселей
const PER := 96            # текселей на чанк по стороне (шаг 4/3 м)

var main: Node3D
var stream
var tiles := {}            # Vector2i -> плитка рельефа (пока чанк загружен)
var nodes := {}            # Vector2i -> узлы меша рельефа
var mat: ShaderMaterial
var hmap_img: Image
var zone_img: Image
var hmap_tex: ImageTexture
var zone_tex: ImageTexture
var water_mi: MeshInstance3D
var ready_hooks: Array = []      # Callable(key, tile): подписки (поле снега, постройки станции)
var on_chunk_unload: Callable    # Callable(key)
var veg: RefCounted
var stage_max := {}        # самый долгий кусок работы каждого этапа, мкс (для замеров рывков)
var _upd := 0.0
var _water_snap := Vector2(1e9, 1e9)

func setup(m: Node3D) -> void:
	main = m
	hmap_img = Image.create(TN, TN, false, Image.FORMAT_RF)
	zone_img = Image.create(TN, TN, false, Image.FORMAT_RGBA8)
	hmap_tex = ImageTexture.create_from_image(hmap_img)
	zone_tex = ImageTexture.create_from_image(zone_img)
	mat = ShaderMaterial.new()
	mat.shader = preload("res://shaders/paint/ground.gdshader")
	mat.set_shader_parameter("water_y", main.WATER_Y)
	mat.set_shader_parameter("zone_tex", zone_tex)
	mat.set_shader_parameter("hmap_tex", hmap_tex)
	mat.set_shader_parameter("tsize", 512.0)
	mat.set_shader_parameter("tseg", float(TN))
	mat.set_shader_parameter("torus", 1.0)
	mat.set_shader_parameter("burn_size", 512.0)
	main.terrain_mat = mat
	main.hmap_tex = hmap_tex
	stream = WS.new()
	main.chunk_stream = stream
	stream.half = main.world_half()
	stream.loader = _loader
	stream.on_ready = _on_ready
	stream.unloader = _unloader
	_make_water()
	veg = preload("res://scripts/world_veg.gd").new()
	veg.setup(main, self)

func _make_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(420.0, 420.0)
	plane.subdivide_width = 2
	plane.subdivide_depth = 2
	var wm := ShaderMaterial.new()
	wm.shader = preload("res://shaders/paint/water.gdshader")
	wm.set_shader_parameter("hmap", hmap_tex)
	wm.set_shader_parameter("hsize", 512.0)
	wm.set_shader_parameter("torus", 1.0)
	wm.set_shader_parameter("river_ph", float(posmod(main.map_seed, 1000003)) / 1000003.0 * TAU)
	plane.material = wm
	main.water_mat = wm
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position.y = main.WATER_Y + main.flood_h
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 4.0
	water_mi = mi
	main.water_plane = mi
	add_child(mi)

# ---------- загрузка чанка: этапы с бюджетом ----------
func _loader(k: Vector2i) -> Array:
	var job: Dictionary = WC.tile_begin(main, k.x, k.y)
	var st1 := func(left: int) -> bool:
		return WC.tile_step(job, left)
	var st2 := func(_left: int) -> bool:
		var tile: Dictionary = job["tile"]
		tiles[k] = tile
		nodes[k] = []
		return true
	var rows: Array = []
	for rz in WC.SEG / WC.SUB:
		rows.append(func(_left: int) -> bool:
			(nodes[k] as Array).append_array(WC.build_terrain_nodes(self, tiles[k], mat, rz))
			return true)
	var st3 := func(_left: int) -> bool:
		_write_window(k, tiles[k])
		return true
	var all: Array = [st1, st2] + rows + [st3] + veg.stages(k, job["tile"])
	var names := ["рельеф", "плитка"]
	for rz in rows.size():
		names.append("узлы_рельефа")
	names.append_array(["окна_карт", "расстановка", "узлы_растительности"])
	var out: Array = []
	for i in all.size():
		var fn: Callable = all[i]
		var nm: String = names[i]
		out.append(func(left: int) -> bool:
			var t0 := Time.get_ticks_usec()
			var r: bool = fn.call(left)
			var dt := Time.get_ticks_usec() - t0
			stage_max[nm] = maxi(int(stage_max.get(nm, 0)), dt)
			return r)
	return out

func _on_ready(k: Vector2i) -> void:
	if tiles.has(k):
		for h: Callable in ready_hooks:
			h.call(k, tiles[k])

func _unloader(k: Vector2i) -> void:
	veg.unload(k)
	if on_chunk_unload.is_valid():
		on_chunk_unload.call(k)
	if nodes.has(k):
		WC.free_nodes(nodes[k])
		nodes.erase(k)
	tiles.erase(k)

## Запись плитки в карты-окна (индекс по модулю TN): высоты и зоны для шейдеров.
func _write_window(k: Vector2i, tile: Dictionary) -> void:
	var hs: PackedFloat32Array = tile["hs"]
	var zu: PackedVector2Array = tile["zone"]
	var zu2: PackedVector2Array = tile["zone2"]
	var n := WC.SEG + 1
	var hb := PackedFloat32Array()
	hb.resize(PER * PER)
	var zb := PackedByteArray()
	zb.resize(PER * PER * 4)
	for jz in PER:
		for jx in PER:
			var si := jz * n + jx
			var di := jz * PER + jx
			hb[di] = hs[si]
			var a: Vector2 = zu[si]
			var b: Vector2 = zu2[si]
			zb[di * 4] = int(a.x * 255.0)
			zb[di * 4 + 1] = int(a.y * 255.0)
			zb[di * 4 + 2] = int(b.x * 255.0)
			zb[di * 4 + 3] = int(b.y * 255.0)
	var ox := posmod(k.x * PER, TN)
	var oz := posmod(k.y * PER, TN)
	hmap_img.blit_rect(Image.create_from_data(PER, PER, false, Image.FORMAT_RF, hb.to_byte_array()), Rect2i(0, 0, PER, PER), Vector2i(ox, oz))
	zone_img.blit_rect(Image.create_from_data(PER, PER, false, Image.FORMAT_RGBA8, zb), Rect2i(0, 0, PER, PER), Vector2i(ox, oz))
	hmap_tex.update(hmap_img)
	zone_tex.update(zone_img)

# ---------- запросы ----------
## Высота рельефа по загруженной плитке (дёшево), иначе — аналитическая height().
func height_at(x: float, z: float) -> float:
	var k := Vector2i(floori(x / WC.CH), floori(z / WC.CH))
	var t: Variant = tiles.get(k)
	if t != null:
		return WC.th(t, x, z)
	return main.height(x, z)

func reapply_state() -> void:
	for k in tiles:
		veg.hide_felled(k)

func loaded(x: float, z: float) -> bool:
	return tiles.has(Vector2i(floori(x / WC.CH), floori(z / WC.CH)))

## Загрузить всё вокруг точки сразу (экран загрузки): блокирующий цикл по кадрам.
func prime(pos: Vector3, label: Label = null) -> void:
	stream.update(pos)
	var total := maxi(stream.queue.size(), 1)
	var guard := 0
	while (not stream.queue.is_empty()) and guard < 4000:
		stream.pump(12000)
		guard += 1
		if label != null:
			label.text = "TAIGA\nФормирование рельефа… %d%%" % int(100.0 * float(total - stream.queue.size()) / float(total))
		await get_tree().process_frame
	_snap_water(pos)

func _snap_water(p: Vector3) -> void:
	var s := Vector2(roundf(p.x / 32.0) * 32.0, roundf(p.z / 32.0) * 32.0)
	if s != _water_snap:
		_water_snap = s
		water_mi.position.x = s.x
		water_mi.position.z = s.y

func tick(pos: Vector3, delta: float) -> void:
	_upd -= delta
	if _upd <= 0.0:
		_upd = 0.25
		stream.update(pos)
	stream.pump(WS.SLICE_USEC)
	_snap_water(pos)
