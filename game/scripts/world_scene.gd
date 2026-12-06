extends Node3D
## Потоковый мир «Станция» (gen_ver >= 5) в сцене: рельеф кусками 128 м вокруг героя, карты-окна («бублик» 384²,
## период 512 м) для шейдеров земли/воды/тумана, водная плоскость за героем, высота земли по загруженным плиткам.
## Ядро — world_chunk.gd (плитки, узлы) и world_stream.gd (очередь с бюджетом кадра, гистерезис).
## Старые миры (gen_ver <= 3) этот узел не создают и работают как прежде.

const WC = preload("res://scripts/world_chunk.gd")
const WS = preload("res://scripts/world_stream.gd")
const WG = preload("res://scripts/world_gen.gd")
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
var gen: RefCounted            # фоновая генерация чанков (потоки)
var field_sink: Object = null:   # footprints: поле снега/грязи чанка считается в потоке, записывается сюда
	set(v):
		field_sink = v
		if gen != null:
			gen.field_sink = v
var budget_scale := 1.0        # множитель бюджета кадра на подгрузку (замеры эмулируют слабый телефон значением < 1)
var vel := Vector2.ZERO        # сглаженная скорость героя/машины (x, z), м/с
var _prev_pos := Vector3.ZERO
var _have_prev := false
var _win_dirty := false
var _unl := {}                 # Vector2i -> состояние порционной выгрузки
var _cores := 2
var stage_max := {}        # самый долгий кусок работы каждого этапа, мкс (для замеров рывков)
var stage_sum := {}        # суммарное время каждого этапа, мкс (для замеров стоимости чанка)
var _upd := 0.0
var hole_frames := 0          # диагностика: кадров, когда ближайший недогруженный чанк был в зоне видимости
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
	stream.unloader_begin = _unload_begin
	stream.unloader_slice = _unload_slice
	_make_water()
	veg = preload("res://scripts/world_veg.gd").new()
	veg.setup(main, self)
	WC.terrain_index()                         # общий индексный буфер — в главном потоке, потоки только читают
	_cores = maxi(OS.get_processor_count(), 1)
	gen = WG.new()
	gen.main = main
	gen.veg = veg
	gen.field_sink = field_sink
	gen.max_inflight = clampi(_cores / 2, 1, 3)
	stream.pre_pump = gen.pump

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

# ---------- загрузка чанка: тяжёлое считают потоки (world_gen), в главном потоке — небольшие порции ----------
func _loader(k: Vector2i) -> Array:
	var box := {"job": null, "i": 0, "b": null}
	# 1) ждём рельеф из потока; плитка становится доступной сразу
	var st_wait_a := func(_left: int) -> Variant:
		if box["job"] == null:
			box["job"] = gen.request(k)
		var j: Dictionary = box["job"]
		if int(j["state"]) < 2:
			return WS.WAIT
		if not tiles.has(k):
			tiles[k] = j["tile"]
			nodes[k] = []
		return true
	# 2) узлы рельефа: по одному куску 32×32 (≈0,3 мс), пока есть бюджет
	var st_terrain := func(left: int) -> bool:
		var t0 := Time.get_ticks_usec()
		var j: Dictionary = box["job"]
		var arrs: Array = j["terrain"]
		var arr_nodes: Array = nodes[k]
		while int(box["i"]) < arrs.size():
			arr_nodes.append(WC.make_terrain_piece(self, arrs[int(box["i"])], mat))
			box["i"] = int(box["i"]) + 1
			if Time.get_ticks_usec() - t0 >= left and int(box["i"]) < arrs.size():
				return false
		j.erase("terrain")
		return true
	# 3) карты-окна и поле снега/грязи: готовые байты, запись — копирование блока
	var st_window := func(_left: int) -> bool:
		var j: Dictionary = box["job"]
		_write_window(k, j["win"])
		j.erase("win")
		if field_sink != null:
			if j.has("field"):
				field_sink.apply_field_chunk(k, j["field"])
			else:
				field_sink.fill_chunk(k, tiles[k])      # чанк считался до создания footprints (старт): полный путь
		j.erase("field")
		return true
	# 4) ждём расстановку из потока
	var st_wait_b := func(_left: int) -> Variant:
		var j: Dictionary = box["job"]
		if int(j["state"]) < 4:
			return WS.WAIT
		return true
	# 5) узлы MultiMesh и записи игры порциями
	var st_veg := func(left: int) -> bool:
		var j: Dictionary = box["job"]
		if box["b"] == null:
			box["b"] = veg.build_begin(k, j["pieces"])
		var done: bool = veg.build_step(box["b"], left)
		if done:
			gen.done(k)
			box["b"] = null
			box["job"] = null
		return done
	var all: Array = [st_wait_a, st_terrain, st_window, st_wait_b, st_veg]
	var names := ["ожидание_рельефа", "узлы_рельефа", "окна_карт", "ожидание_расстановки", "узлы_растительности"]
	var out: Array = []
	for i in all.size():
		var fn: Callable = all[i]
		var nm: String = names[i]
		out.append(func(left: int) -> Variant:
			var t0 := Time.get_ticks_usec()
			var r: Variant = fn.call(left)
			var dt := Time.get_ticks_usec() - t0
			stage_max[nm] = maxi(int(stage_max.get(nm, 0)), dt)
			stage_sum[nm] = int(stage_sum.get(nm, 0)) + dt
			return r)
	return out

func _on_ready(k: Vector2i) -> void:
	if tiles.has(k):
		for h: Callable in ready_hooks:
			h.call(k, tiles[k])

## Мгновенная часть выгрузки: остановить фоновую задачу, снять плитку; узлы и записи освобождаются порциями (_unload_slice).
func _unload_begin(k: Vector2i) -> void:
	gen.cancel(k)
	_unl[k] = {"veg": veg.unload_begin(k), "nodes": nodes.get(k, []), "n": false}
	nodes.erase(k)
	tiles.erase(k)
	if on_chunk_unload.is_valid():
		on_chunk_unload.call(k)

func _unload_slice(k: Vector2i, left: int) -> bool:
	if not _unl.has(k):
		return true
	var u: Dictionary = _unl[k]
	if not bool(u["n"]):
		WC.free_nodes(u["nodes"])
		u["n"] = true
	if veg.unload_step(u["veg"], left):
		_unl.erase(k)
		return true
	return false

## Полная выгрузка за один вызов (тесты и совместимость): _unload_begin + все порции.
func _unloader(k: Vector2i) -> void:
	_unload_begin(k)
	while not _unload_slice(k, 1 << 40):
		pass

## Запись плитки в карты-окна (индекс по модулю TN): блоки высот/зон, посчитанные в потоке; текстуры обновляются раз за кадр.
func _write_window(k: Vector2i, win: Array) -> void:
	var ox := posmod(k.x * PER, TN)
	var oz := posmod(k.y * PER, TN)
	hmap_img.blit_rect(Image.create_from_data(PER, PER, false, Image.FORMAT_RF, win[0]), Rect2i(0, 0, PER, PER), Vector2i(ox, oz))
	zone_img.blit_rect(Image.create_from_data(PER, PER, false, Image.FORMAT_RGBA8, win[1]), Rect2i(0, 0, PER, PER), Vector2i(ox, oz))
	_win_dirty = true

func _flush_windows() -> void:
	if _win_dirty:
		_win_dirty = false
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

## Загрузить всё вокруг точки сразу (экран загрузки): блокирующий цикл по кадрам; потоки заняты полностью.
func prime(pos: Vector3, label: Label = null) -> void:
	stream.update(pos)
	var total := maxi(stream.queue.size(), 1)
	var guard := 0
	var keep: int = gen.max_inflight
	gen.max_inflight = maxi(_cores - 1, 2)
	while (not stream.queue.is_empty()) and guard < 20000:
		stream.pump(8000)
		_flush_windows()
		guard += 1
		if label != null:
			label.text = "TAIGA\nФормирование рельефа… %d%%" % int(100.0 * float(total - stream.queue.size()) / float(total))
		await get_tree().process_frame
	gen.max_inflight = keep
	_snap_water(pos)

func _snap_water(p: Vector3) -> void:
	var s := Vector2(roundf(p.x / 32.0) * 32.0, roundf(p.z / 32.0) * 32.0)
	if s != _water_snap:
		_water_snap = s
		water_mi.position.x = s.x
		water_mi.position.z = s.y

## Бюджет кадра на подгрузку (мкс): базовый 2,5 мс; если ближайший недогруженный чанк уже в зоне видимости — больше
## (дыра в мире хуже небольшой просадки кадра), а на медленном кадре — меньше, чтобы подгрузка не добивала частоту кадров.
func _budget(pos: Vector3, delta: float) -> int:
	var b := float(WS.SLICE_USEC) * budget_scale
	var urgent := false
	if not stream.queue.is_empty():
		urgent = WS.dist_to(stream.queue[0], pos.x, pos.z) < WS.VIEW_R
	if urgent:
		b *= 2.2
	if delta > 0.045:
		b *= 0.55
	elif delta > 0.03:
		b *= 0.8
	# потоков в работе больше, когда подгрузка отстаёт
	gen.max_inflight = clampi(_cores / 2 + (1 if urgent else 0), 1, clampi(_cores - 1, 1, 4))
	return int(b)

func tick(pos: Vector3, delta: float) -> void:
	# пока идёт запуск (локации, станция, места вдоль дороги дописывают общие списки), рабочие потоки не стартуют:
	# они читают main.locations.sites и др. — одновременная запись из главного потока роняла движок (SIGSEGV)
	if main != null and not main.boot_done:
		return
	# скорость по смещению (телепорт — сброс): задаёт вытянутую вперёд зону загрузки
	if _have_prev and delta > 0.0001:
		var v := Vector2(pos.x - _prev_pos.x, pos.z - _prev_pos.z) / delta
		if v.length() > 90.0:
			vel = Vector2.ZERO
			_upd = 0.0
		else:
			vel = vel.lerp(v, clampf(delta / 0.35, 0.0, 1.0))
	_prev_pos = pos
	_have_prev = true
	_upd -= delta
	if _upd <= 0.0:
		_upd = 0.12 if vel.length() > WS.MIN_SPEED else 0.25
		stream.update(pos, vel)
	if not stream.queue.is_empty() and WS.dist_to(stream.queue[0], pos.x, pos.z) < WS.VIEW_R:
		hole_frames += 1
	stream.pump(_budget(pos, delta))
	_flush_windows()
	_snap_water(pos)
