class_name KamazModel
extends RefCounted
## Загрузка запечённого КамАЗа (assets/models/kamaz.kmz, см. tools/kamaz_bake.py): кузов, 6 колёс, 2 двери.
## Узлы: body, wheel_l0..2 / wheel_r0..2 (внутри — "spin": крутится вокруг оси X), door_l / door_r (петля — на переднем краю).
## Оси: X вправо, −Z вперёд, 1 ед. = 1 м, ноль — на земле под колёсами.
const PATH := "res://assets/models/kamaz.kmz"
const REC := 24

static var _lamp_mats: Array = []

## Материал кузова: текстура модели, двустороннее (сетка AI местами вывернута — иначе крыша «пропадает»).
static func _mat(tex: Texture2D, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m

static func _lamp(tex: Texture2D, c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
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
	if buf.size() < 10 or buf.slice(0, 4).get_string_from_ascii() != "KMZ2":
		return null
	var root := Node3D.new()
	var n := int(buf[4])
	var jl := int(buf.decode_u32(5))
	var img := Image.new()
	var tex: Texture2D = null
	if img.load_jpg_from_buffer(buf.slice(9, 9 + jl)) == OK:
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	var o := 9 + jl
	var mat_body := _mat(tex, 0.9, 0.04)
	var mat_door := mat_body
	var lamp_w := _lamp(tex, Color(1, 0.92, 0.7), 0.0)     # фары: светятся при включении (vehicle.toggle_lights)
	var lamp_o := _lamp(tex, Color(1, 0.55, 0.12), 0.35)   # габариты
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
		var fl := vb.to_float32_array()      # 6 слов на вершину: p.xyz, затем нормали/цвет/UV как байты
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var uvs := PackedVector2Array()
		vs.resize(nv)
		ns.resize(nv)
		uvs.resize(nv)
		var em := PackedFloat32Array()
		em.resize(nv)
		for i in nv:
			var b := i * REC
			vs[i] = Vector3(fl[i * 6], fl[i * 6 + 1], fl[i * 6 + 2])
			ns[i] = Vector3(_s8(vb[b + 12]), _s8(vb[b + 13]), _s8(vb[b + 14])).normalized()
			uvs[i] = Vector2((vb[b + 20] | (vb[b + 21] << 8)) / 65535.0, (vb[b + 22] | (vb[b + 23] << 8)) / 65535.0)
			em[i] = vb[b + 19] / 255.0
		var idx := PackedInt32Array()
		idx.resize(ni)
		for i in ni:
			idx[i] = ib[i * 2] | (ib[i * 2 + 1] << 8)
		# куски крыла, попавшие в сетку колеса (радиус больше шины), отделяем: иначе они вращаются и «отрываются» от корпуса
		var fend := PackedInt32Array()
		if nm.begins_with("wheel_"):
			var keep := PackedInt32Array()
			for t in range(0, ni, 3):
				var rmax := 0.0
				for k in 3:
					var vv: Vector3 = vs[idx[t + k]]
					rmax = maxf(rmax, Vector2(vv.y, vv.z).length())
				var dst: PackedInt32Array = fend if rmax > 0.645 else keep
				dst.append(idx[t])
				dst.append(idx[t + 1])
				dst.append(idx[t + 2])
				if rmax > 0.645:
					fend = dst
				else:
					keep = dst
			idx = keep
			ni = idx.size()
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
			a[Mesh.ARRAY_TEX_UV] = uvs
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
			# колесо двустороннее и с тёмной «заливкой» диска: при повороте не видно пустоты внутри
			var bb: AABB = mesh.get_aabb()
			for si in mesh.get_surface_count():
				var m2 := (mesh.surface_get_material(si) as StandardMaterial3D).duplicate() as StandardMaterial3D
				m2.cull_mode = BaseMaterial3D.CULL_DISABLED
				mesh.surface_set_material(si, m2)
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.5
			cyl.bottom_radius = 0.5
			cyl.height = bb.size.x * 0.9
			cyl.radial_segments = 14
			cyl.rings = 1
			var cm := StandardMaterial3D.new()
			cm.albedo_color = Color(0.07, 0.07, 0.075)
			cm.roughness = 1.0
			cyl.material = cm
			var fill := MeshInstance3D.new()
			fill.mesh = cyl
			fill.name = "fill"
			fill.rotation = Vector3(0, 0, PI / 2)
			fill.position = Vector3(bb.position.x + bb.size.x * 0.5, 0, 0)
			mi.add_child(fill)
		holder.add_child(mi)
		root.add_child(holder)
		if not fend.is_empty():
			var fm := ArrayMesh.new()
			var fa := []
			fa.resize(Mesh.ARRAY_MAX)
			fa[Mesh.ARRAY_VERTEX] = vs
			fa[Mesh.ARRAY_NORMAL] = ns
			fa[Mesh.ARRAY_TEX_UV] = uvs
			fa[Mesh.ARRAY_INDEX] = fend
			fm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fa)
			fm.surface_set_material(0, mat_body)
			var fh := Node3D.new()
			fh.name = "fender_" + nm
			fh.position = pv
			var fmi := MeshInstance3D.new()
			fmi.mesh = fm
			fh.add_child(fmi)
			root.add_child(fh)
	return root

static func _s8(b: int) -> float:
	return float(b - 256 if b > 127 else b)

static func set_headlights(on: bool) -> void:
	if _lamp_mats.size() > 0:
		(_lamp_mats[0] as StandardMaterial3D).emission_energy_multiplier = 2.5 if on else 0.0
