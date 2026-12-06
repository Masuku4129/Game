extends RefCounted
## Загрузка запечённого КамАЗа (assets/models/kamaz.kmz, см. tools/kamaz_bake.py): кузов, 6 колёс, 2 двери.
## Узлы: body, wheel_l0..2 / wheel_r0..2 (внутри — "spin": крутится вокруг оси X), door_l / door_r (петля — на переднем краю).
## Оси: X вправо, −Z вперёд, 1 ед. = 1 м, ноль — на земле под колёсами.
const PATH := "res://assets/models/kamaz.kmz"
const REC := 20

static var _lamp_mats: Array = []

static func _mat(rough: float, metal: float, two_sided := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _lamp(c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m

## Возвращает корень или null, если файла нет.
static func build() -> Node3D:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return null
	var buf := f.get_buffer(f.get_length())
	f.close()
	if buf.size() < 6 or buf.slice(0, 4).get_string_from_ascii() != "KMZ1":
		return null
	var root := Node3D.new()
	var n := int(buf[4])
	var o := 5
	var mat_body := _mat(0.88, 0.04)
	var mat_door := _mat(0.88, 0.04, true)
	var lamp_w := _lamp(Color(1, 0.92, 0.7), 0.0)     # фары: светятся при включении (vehicle.toggle_lights)
	var lamp_o := _lamp(Color(1, 0.55, 0.12), 0.35)   # габариты
	_lamp_mats = [lamp_w, lamp_o]
	for _i in n:
		var nm := buf.slice(o, o + 16).get_string_from_ascii()
		var pv := Vector3(buf.decode_float(o + 16), buf.decode_float(o + 20), buf.decode_float(o + 24))
		var nv := int(buf.decode_u32(o + 28))
		var ni := int(buf.decode_u32(o + 32))
		o += 36
		var vb := buf.slice(o, o + nv * REC)
		o += nv * REC
		var ib := buf.slice(o, o + ni * 2)
		o += ni * 2
		var fl := vb.to_float32_array()      # 5 слов на вершину: p.xyz, затем нормали/цвет как байты
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var cs := PackedColorArray()
		vs.resize(nv)
		ns.resize(nv)
		cs.resize(nv)
		var em := PackedFloat32Array()
		em.resize(nv)
		for i in nv:
			var b := i * REC
			vs[i] = Vector3(fl[i * 5], fl[i * 5 + 1], fl[i * 5 + 2])
			ns[i] = Vector3(_s8(vb[b + 12]), _s8(vb[b + 13]), _s8(vb[b + 14])).normalized()
			cs[i] = Color(vb[b + 16] / 255.0, vb[b + 17] / 255.0, vb[b + 18] / 255.0)
			em[i] = vb[b + 19] / 255.0
		var idx := PackedInt32Array()
		idx.resize(ni)
		for i in ni:
			idx[i] = ib[i * 2] | (ib[i * 2 + 1] << 8)
		# три поверхности: корпус, фары, габариты — по свечению первой вершины треугольника
		var groups: Array = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for t in range(0, ni, 3):
			var e := em[idx[t]]
			var g := 0
			if e > 0.9:
				g = 2
			elif e > 0.4:
				g = 1
			var arr: PackedInt32Array = groups[g]
			arr.append(idx[t])
			arr.append(idx[t + 1])
			arr.append(idx[t + 2])
			groups[g] = arr
		var mesh := ArrayMesh.new()
		var mats := [mat_door if nm.begins_with("door") else mat_body, lamp_w, lamp_o]
		for g in 3:
			if groups[g].is_empty():
				continue
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = vs
			a[Mesh.ARRAY_NORMAL] = ns
			a[Mesh.ARRAY_COLOR] = cs
			a[Mesh.ARRAY_INDEX] = groups[g]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats[g])
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.name = "mesh"
		var holder := Node3D.new()
		holder.name = nm
		holder.position = pv
		if nm.begins_with("wheel_"):
			mi.name = "spin"
		holder.add_child(mi)
		root.add_child(holder)
	return root

static func _s8(b: int) -> float:
	return float(b - 256 if b > 127 else b)

static func set_headlights(on: bool) -> void:
	if _lamp_mats.size() > 0:
		(_lamp_mats[0] as StandardMaterial3D).emission_energy_multiplier = 2.5 if on else 0.0
