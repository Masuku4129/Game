extends Node3D
## Стриминг леса и подлеска: ячейки 32 м × вид объекта → MultiMesh, три LOD через visibility range.
## Данные — assets/world/objects.pack, kinds.json (tools/bake_world.py --objects).

const PACK := "res://assets/world/objects.pack"
const KINDS := "res://assets/world/kinds.json"
const CELL := 32.0
const LOAD_R := 250.0
const DROP_R := 290.0

var focus := Vector3.ZERO
var budget := 3                      # ячеек (записей) за кадр
var _kinds: Array = []
var _index: Dictionary = {}          # Vector3i(cx,cz,kind) → [count, off, size]
var _by_cell: Dictionary = {}        # Vector2i → [kinds]
var _data := PackedByteArray()
var _base := 0
var _live: Dictionary = {}           # Vector3i → Node3D
var _mat_f: ShaderMaterial
var _mat_bark: ShaderMaterial
var _mat_birch: ShaderMaterial
var _cell_cd := 0.0
var loaded_instances := 0

func _ready() -> void:
	_kinds = JSON.parse_string(FileAccess.get_file_as_string(KINDS))
	var f := FileAccess.open(PACK, FileAccess.READ)
	_data = f.get_buffer(f.get_length())
	f.close()
	assert(_data.slice(0, 4).get_string_from_ascii() == "KOB1")
	var n := int(_data.decode_u32(4))
	var o := 8
	for i in n:
		var cx := _data.decode_s32(o)
		var cz := _data.decode_s32(o + 4)
		var kd := int(_data[o + 8])
		var cnt := int(_data.decode_u32(o + 9))
		var off := int(_data.decode_u32(o + 13))
		var sz := int(_data.decode_u32(o + 17))
		o += 21
		_index[Vector3i(cx, cz, kd)] = [cnt, off, sz]
		var ck := Vector2i(cx, cz)
		if not _by_cell.has(ck):
			_by_cell[ck] = []
		_by_cell[ck].append(kd)
	_base = o
	_mat_f = ShaderMaterial.new()
	_mat_f.shader = load("res://shaders/foliage.gdshader")
	_mat_f.set_shader_parameter("detail", load("res://assets/textures/litter_a.png"))
	_mat_bark = _bark_mat("bark")
	_mat_birch = _bark_mat("birch")

func _bark_mat(tex: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/bark.gdshader")
	m.set_shader_parameter("bark_a", load("res://assets/textures/%s_a.png" % tex))
	m.set_shader_parameter("bark_n", load("res://assets/textures/%s_n.png" % tex))
	return m

## Диапазоны видимости (м) по виду и LOD.
func _range(name: String, lod: int) -> Vector2:
	var small := name in ["grass", "fern", "fireweed", "stump", "log"]
	if small:
		return [Vector2(0, 28), Vector2(28, 75), Vector2(75, 75)][lod]
	if name == "bush":
		return [Vector2(0, 40), Vector2(40, 110), Vector2(110, 160)][lod]
	return [Vector2(0, 50 if name != "birch" else 110), Vector2(50 if name != "birch" else 110, 130 if name != "birch" else 200), Vector2(130 if name != "birch" else 200, 270)][lod]

func _build(cx: int, cz: int, kd: int) -> Node3D:
	var e: Array = _index[Vector3i(cx, cz, kd)]
	var raw := PackedByteArray(_data.slice(_base + e[1], _base + e[1] + e[2])).decompress(int(e[0]) * 20, FileAccess.COMPRESSION_DEFLATE)
	var fl := raw.to_float32_array()
	var cnt: int = e[0]
	var org := Vector3((cx + 0.5) * CELL, 0, (cz + 0.5) * CELL)
	var holder := Node3D.new()
	holder.position = org
	var kname: String = _kinds[kd]
	var parts := kname.split("_")
	var base := parts[0]
	var variant := parts[1]
	var tf: Array = []
	tf.resize(cnt)
	for i in cnt:
		var b := i * 5
		var basis := Basis(Vector3.UP, fl[b + 3]).scaled(Vector3.ONE * fl[b + 4])
		tf[i] = Transform3D(basis, Vector3(fl[b] - org.x, fl[b + 1], fl[b + 2] - org.z))
	var shadows: bool = base in ["pine", "spruce", "birch"]
	for lod in 3:
		var kms := KMS.load_parts("res://assets/models/%s_%s_%d.kms" % [base, variant, lod])
		var rg := _range(base, lod)
		if rg.x >= rg.y and lod > 0 and rg.x == rg.y:
			continue
		for part in ["bark", "foliage"]:
			var mesh: ArrayMesh = kms.get(part)
			if mesh == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = cnt
			for i in cnt:
				mm.set_instance_transform(i, tf[i])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = _mat_f if part == "foliage" else (_mat_birch if base == "birch" else _mat_bark)
			mi.visibility_range_begin = rg.x
			mi.visibility_range_end = rg.y
			mi.visibility_range_begin_margin = 3.0 if rg.x > 0 else 0.0
			mi.visibility_range_end_margin = 3.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (shadows and lod < 2) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.custom_aabb = AABB(Vector3(-CELL, -5, -CELL), Vector3(CELL * 2, 60, CELL * 2))
			holder.add_child(mi)
	loaded_instances += cnt
	return holder

func start_at(p: Vector3) -> void:
	focus = p
	while _stream(p, 150.0, 9999) > 0:
		pass
	_stream(p, LOAD_R, 9999)

func _stream(p: Vector3, radius: float, max_n: int) -> int:
	var r := int(ceil(radius / CELL))
	var cx0 := int(floor(p.x / CELL))
	var cz0 := int(floor(p.z / CELL))
	var cand: Array = []
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var ck := Vector2i(cx0 + dx, cz0 + dz)
			if not _by_cell.has(ck):
				continue
			var c := Vector2((ck.x + 0.5) * CELL, (ck.y + 0.5) * CELL)
			var d := c.distance_to(Vector2(p.x, p.z))
			if d > radius:
				continue
			for kd in _by_cell[ck]:
				if not _live.has(Vector3i(ck.x, ck.y, kd)):
					cand.append([d, ck, kd])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	var n := 0
	for c in cand:
		if n >= max_n:
			break
		var key := Vector3i(c[1].x, c[1].y, c[2])
		var node := _build(c[1].x, c[1].y, c[2])
		add_child(node)
		_live[key] = node
		n += 1
	return cand.size() - n

func _process(dt: float) -> void:
	_cell_cd -= dt
	if _cell_cd > 0.0:
		return
	_cell_cd = 0.12
	_stream(focus, LOAD_R, budget)
	for k in _live.keys():
		var c := Vector2((k.x + 0.5) * CELL, (k.y + 0.5) * CELL)
		if c.distance_to(Vector2(focus.x, focus.z)) > DROP_R:
			var nd: Node3D = _live[k]
			for ch in nd.get_children():
				loaded_instances -= 0
			nd.queue_free()
			_live.erase(k)
