extends Node3D
## Мир: плитки рельефа (стриминг), физические запросы высоты/грязи/колеи, динамическая колея, маршрут.
## Данные — assets/world/tiles.pack и route.json (tools/bake_world.py). Рельеф рисуется вершинным шейдером по текстуре высот.

const TILE := 32.0
const PACK := "res://assets/world/tiles.pack"
const ROUTE := "res://assets/world/route.json"
const SHADER = preload("res://shaders/terrain.gdshader")
const RUT_N := 1024
const RUT_CELL := 0.125            # м/пиксель → окно 128 м
const RUT_MAX := 0.5               # глубина при значении 255
const LOAD_R := 330.0
const DROP_R := 390.0

class Tile:
	var key: Vector2i
	var lod := 0
	var n := 0
	var heights := PackedFloat32Array()
	var mud := PackedByteArray()
	var node: MeshInstance3D
	var hmin := 1e9
	var hmax := -1e9

var route: Dictionary = {}
var tiles: Dictionary = {}
var _index: Dictionary = {}
var _pack := PackedByteArray()
var _base_mat: ShaderMaterial
var _grid: Dictionary = {}          # n → ArrayMesh
var _rut_img: Image
var _rd := PackedByteArray()          # главные данные колеи (R8), чтение без копий
var _rut_tex: ImageTexture
var _rut_dirty := false
var _rut_c := Vector2i(0, 0)
var _rut_inited := false
var focus := Vector3.ZERO
var _hw := PackedVector2Array()
var _tr := PackedVector2Array()
var _pending: Array = []
var tile_budget := 2
var water_nodes: Array = []

func _ready() -> void:
	_load_route()
	_load_index()
	_build_material()
	_build_rut()

func _load_route() -> void:
	var f := FileAccess.open(ROUTE, FileAccess.READ)
	route = JSON.parse_string(f.get_as_text())
	for p in route.highway:
		_hw.append(Vector2(p[0], p[1]))
	for p in route.track:
		_tr.append(Vector2(p[0], p[1]))

func _load_index() -> void:
	var f := FileAccess.open(PACK, FileAccess.READ)
	_pack = f.get_buffer(f.get_length())
	assert(_pack.slice(0, 4).get_string_from_ascii() == "KTL1")
	var cnt := _pack.decode_u32(4)
	var o := 12
	var rec := 4 + 4 + 1 + 2 + 4 + 4 + 4
	var base := 12 + cnt * rec
	for i in cnt:
		var ix := _pack.decode_s32(o)
		var iz := _pack.decode_s32(o + 4)
		var lod := _pack[o + 8]
		var n := _pack.decode_u16(o + 9)
		var off := _pack.decode_u32(o + 11)
		var zs := _pack.decode_u32(o + 15)
		var rs := _pack.decode_u32(o + 19)
		_index[Vector2i(ix, iz)] = [lod, n, base + off, zs, rs]
		o += rec

func _tex(n: String) -> Texture2D:
	return load("res://assets/textures/%s.png" % n)

func _build_material() -> void:
	_base_mat = ShaderMaterial.new()
	_base_mat.shader = SHADER
	for k in [["asph", "asphalt"], ["grav", "gravel"], ["mud", "mud"], ["lit", "litter"], ["gra", "grass"]]:
		_base_mat.set_shader_parameter("t_" + k[0], _tex(k[1] + "_a"))
		_base_mat.set_shader_parameter("t_" + k[0] + "_n", _tex(k[1] + "_n"))

func _build_rut() -> void:
	_rd.resize(RUT_N * RUT_N)
	_rd.fill(0)
	_rut_img = Image.create_from_data(RUT_N, RUT_N, false, Image.FORMAT_R8, _rd)
	_rut_tex = ImageTexture.create_from_image(_rut_img)
	_base_mat.set_shader_parameter("rutmap", _rut_tex)
	_base_mat.set_shader_parameter("rut_world", RUT_N * RUT_CELL)
	_base_mat.set_shader_parameter("rut_max", RUT_MAX)

# ------------------------------------------------------------------ сетки плиток
func _grid_mesh(n: int) -> ArrayMesh:
	if _grid.has(n):
		return _grid[n]
	var step := TILE / float(n - 1)
	var vs := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	vs.resize(n * n)
	uvs.resize(n * n)
	cols.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			vs[k] = Vector3(i * step, 0, j * step)
			uvs[k] = Vector2(float(i) / (n - 1), float(j) / (n - 1))
			cols[k] = Color(0, 0, 0, 1)
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			# вид сверху: порядок против часовой в «Y вверх, Z к зрителю» → нормали вверх
			idx.append_array([a, b, c, b, d, c])
	# юбка по периметру против щелей между плитками разного шага
	var ring: Array = []
	for i in n: ring.append(i)                              # z=0
	for j in range(1, n): ring.append(j * n + n - 1)        # x=max
	for i in range(n - 2, -1, -1): ring.append((n - 1) * n + i)   # z=max
	for j in range(n - 2, 0, -1): ring.append(j * n)        # x=0
	var base := vs.size()
	for r in ring.size():
		var k: int = ring[r]
		vs.append(vs[k])
		uvs.append(uvs[k])
		cols.append(Color(1, 0, 0, 1))
	for r in ring.size():
		var a: int = ring[r]
		var b: int = ring[(r + 1) % ring.size()]
		var sa := base + r
		var sb := base + (r + 1) % ring.size()
		idx.append_array([a, sa, b, b, sa, sb])
		idx.append_array([a, b, sa, b, sb, sa])     # двусторонняя
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	var tg := PackedFloat32Array()
	tg.resize(vs.size() * 4)
	for q in vs.size():
		tg[q * 4] = 1.0
		tg[q * 4 + 3] = 1.0
	arr[Mesh.ARRAY_TANGENT] = tg
	var nr := PackedVector3Array()
	nr.resize(vs.size())
	nr.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nr
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_grid[n] = m
	return m

func _load_tile(key: Vector2i) -> void:
	var e: Array = _index[key]
	var n: int = e[1]
	var blob := _pack.slice(e[2], e[2] + e[3])
	var raw := blob.decompress(e[4], FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != e[4]:
		push_error("tile %s: decompress %d != %d" % [key, raw.size(), e[4]])
		return
	var t := Tile.new()
	t.key = key
	t.lod = e[0]
	t.n = n
	var hb := raw.slice(0, n * n * 4)
	t.heights = hb.to_float32_array()
	var wb := raw.slice(n * n * 4, n * n * 8)
	t.mud = raw.slice(n * n * 8, n * n * 9)
	for h in t.heights:
		t.hmin = minf(t.hmin, h)
		t.hmax = maxf(t.hmax, h)
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, hb)
	var wimg := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, wb)
	var mi := MeshInstance3D.new()
	mi.mesh = _grid_mesh(n)
	var mat: ShaderMaterial = _base_mat.duplicate()
	mat.set_shader_parameter("heights", ImageTexture.create_from_image(himg))
	mat.set_shader_parameter("wts", ImageTexture.create_from_image(wimg))
	mat.set_shader_parameter("tile_org", Vector2(key.x * TILE, key.y * TILE))
	mat.set_shader_parameter("n", n)
	mat.set_shader_parameter("rut_on", 1.0 if t.lod <= 1 else 0.0)
	mi.material_override = mat
	mi.position = Vector3(key.x * TILE, 0, key.y * TILE)
	mi.custom_aabb = AABB(Vector3(0, t.hmin - 2.0, 0), Vector3(TILE, t.hmax - t.hmin + 4.0, TILE))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if t.lod == 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	t.node = mi
	tiles[key] = t

func load_around(p: Vector3, radius: float, max_tiles: int) -> int:
	var cnt := 0
	var r := int(ceil(radius / TILE))
	var cx := int(floor(p.x / TILE))
	var cz := int(floor(p.z / TILE))
	var cand: Array = []
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var k := Vector2i(cx + dx, cz + dz)
			if _index.has(k) and not tiles.has(k):
				var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
				var d := c.distance_to(Vector2(p.x, p.z))
				if d < radius:
					cand.append([d, k])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	for c in cand:
		if cnt >= max_tiles:
			break
		_load_tile(c[1])
		cnt += 1
	return cand.size() - cnt

func _process(_dt: float) -> void:
	if not _rut_inited:
		return
	load_around(focus, LOAD_R, tile_budget)
	_drop_far()
	_rut_scroll(focus)
	if _rut_dirty:
		_rut_img.set_data(RUT_N, RUT_N, false, Image.FORMAT_R8, _rd)
		_rut_tex.update(_rut_img)
		_rut_dirty = false

func _drop_far() -> void:
	for k in tiles.keys():
		var t: Tile = tiles[k]
		var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
		if c.distance_to(Vector2(focus.x, focus.z)) > DROP_R:
			t.node.queue_free()
			tiles.erase(k)

func start_at(p: Vector3) -> void:
	focus = p
	while load_around(p, 150.0, 64) > 0:
		pass
	load_around(p, LOAD_R, 400)
	_rut_c = Vector2i(int(floor(p.x / RUT_CELL)), int(floor(p.z / RUT_CELL)))
	_rut_inited = true

# ------------------------------------------------------------------ физические запросы
func _tile_at(x: float, z: float) -> Tile:
	return tiles.get(Vector2i(int(floor(x / TILE)), int(floor(z / TILE))))

func _base_h(x: float, z: float) -> float:
	var t := _tile_at(x, z)
	if t == null:
		# за пределами загруженных плиток — ближайшая высота
		var k := Vector2i(int(floor(x / TILE)), int(floor(z / TILE)))
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if tiles.has(k + d):
				return (tiles[k + d] as Tile).hmin
		return route.get("track_h", [55.0])[0]
	var step := TILE / float(t.n - 1)
	var u := (x - t.key.x * TILE) / step
	var v := (z - t.key.y * TILE) / step
	var i := clampi(int(floor(u)), 0, t.n - 2)
	var j := clampi(int(floor(v)), 0, t.n - 2)
	var fu := clampf(u - i, 0.0, 1.0)
	var fv := clampf(v - j, 0.0, 1.0)
	var o := j * t.n + i
	var h00 := t.heights[o]
	var h10 := t.heights[o + 1]
	var h01 := t.heights[o + t.n]
	var h11 := t.heights[o + t.n + 1]
	return lerpf(lerpf(h00, h10, fu), lerpf(h01, h11, fu), fv)

func ground_h(x: float, z: float) -> float:
	return _base_h(x, z) - rut_at(x, z)

func ground_n(x: float, z: float) -> Vector3:
	var e := 0.6
	var dx := ground_h(x + e, z) - ground_h(x - e, z)
	var dz := ground_h(x, z + e) - ground_h(x, z - e)
	return Vector3(-dx / (2 * e), 1.0, -dz / (2 * e)).normalized()

func mud_at(x: float, z: float) -> float:
	var t := _tile_at(x, z)
	if t == null:
		return 0.0
	var step := TILE / float(t.n - 1)
	var i := clampi(int(round((x - t.key.x * TILE) / step)), 0, t.n - 1)
	var j := clampi(int(round((z - t.key.y * TILE) / step)), 0, t.n - 1)
	return t.mud[j * t.n + i] / 255.0

# ------------------------------------------------------------------ колея
func _rpx(x: float) -> int:
	return posmod(int(floor(x / RUT_CELL)), RUT_N)

func rut_at(x: float, z: float) -> float:
	var d := _rd
	var fx := x / RUT_CELL - 0.5
	var fz := z / RUT_CELL - 0.5
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var ax := fx - ix
	var az := fz - iz
	var x0 := posmod(ix, RUT_N)
	var x1 := posmod(ix + 1, RUT_N)
	var z0 := posmod(iz, RUT_N)
	var z1 := posmod(iz + 1, RUT_N)
	var a := lerpf(d[z0 * RUT_N + x0], d[z0 * RUT_N + x1], ax)
	var b := lerpf(d[z1 * RUT_N + x0], d[z1 * RUT_N + x1], ax)
	return lerpf(a, b, az) / 255.0 * RUT_MAX

## Продавить колею глубиной depth (м) радиусом r (м) в точке: профиль — косинус, глубина только растёт.
func stamp_rut(x: float, z: float, r: float, depth: float, _dt: float) -> void:
	var rp := int(ceil(r / RUT_CELL))
	var cx := int(floor(x / RUT_CELL))
	var cz := int(floor(z / RUT_CELL))
	var vmax := clampf(depth / RUT_MAX, 0.0, 1.0) * 255.0
	for dz in range(-rp, rp + 1):
		for dx in range(-rp, rp + 1):
			var px := (cx + dx + 0.5) * RUT_CELL - x
			var pz := (cz + dz + 0.5) * RUT_CELL - z
			var q := sqrt(px * px + pz * pz) / r
			if q >= 1.0:
				continue
			var f := 0.5 + 0.5 * cos(q * PI)
			var xi := posmod(cx + dx, RUT_N)
			var zi := posmod(cz + dz, RUT_N)
			var old: int = _rd[zi * RUT_N + xi]
			var nv := int(vmax * f)
			if nv > old:
				_rd[zi * RUT_N + xi] = nv
				_rut_dirty = true

func _rut_scroll(p: Vector3) -> void:
	var c := Vector2i(int(floor(p.x / RUT_CELL)), int(floor(p.z / RUT_CELL)))
	var d := c - _rut_c
	if d == Vector2i.ZERO:
		return
	var half := RUT_N / 2
	# столбцы/строки, которые вышли за окно и теперь «въезжают» с другой стороны, обнуляем
	if absi(d.x) >= RUT_N or absi(d.y) >= RUT_N:
		_rd.fill(0)
	else:
		var sx := signi(d.x)
		for k in absi(d.x):
			var col := posmod(_rut_c.x + (k + 1) * sx + (half if sx > 0 else -half), RUT_N)
			for zz in RUT_N:
				_rd[zz * RUT_N + col] = 0
		var sz := signi(d.y)
		for k in absi(d.y):
			var row := posmod(_rut_c.y + (k + 1) * sz + (half if sz > 0 else -half), RUT_N)
			for xx in RUT_N:
				_rd[row * RUT_N + xx] = 0
	_rut_c = c
	_rut_dirty = true

# ------------------------------------------------------------------ маршрут
## Пройденный путь по маршруту (м) и расстояние до осевой, по шоссе до съезда, дальше по колее.
func route_progress(p: Vector3) -> Vector2:
	var q := Vector2(p.x, p.z)
	var best_h := 1e9
	var bh := 0
	for i in _hw.size():
		var d := q.distance_squared_to(_hw[i])
		if d < best_h:
			best_h = d
			bh = i
	var best_t := 1e9
	var bt := 0
	for i in _tr.size():
		var d := q.distance_squared_to(_tr[i])
		if d < best_t:
			best_t = d
			bt = i
	var js: float = route.junction_s
	if best_t < best_h and bt > 0:
		return Vector2(js + bt * 2.0, sqrt(best_t))
	return Vector2(minf(bh * 2.0, js), sqrt(best_h))

func total_length() -> float:
	return float(route.junction_s) + float(route.track_len)

func target_pos() -> Vector3:
	var t: Array = route.target
	return Vector3(t[0], route.target_h, t[1])

func target_dir() -> Vector2:
	var t: Array = route.target_t
	return Vector2(t[0], t[1])
