class_name KMS
extends RefCounted
## Загрузчик мешей KMS1 (tools/kms.py): части «bark», «foliage» и т.п. → {имя: ArrayMesh}.
static var _cache: Dictionary = {}

static func load_parts(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("KMS: нет файла " + path)
		return out
	var buf := f.get_buffer(f.get_length())
	f.close()
	if buf.slice(0, 4).get_string_from_ascii() != "KMS1":
		push_error("KMS: неверный формат " + path)
		return out
	var np := int(buf[4])
	var o := 5
	for _p in np:
		var nm := buf.slice(o, o + 16).get_string_from_ascii()
		var nv := int(buf.decode_u32(o + 16))
		var ni := int(buf.decode_u32(o + 20))
		o += 24
		if nv == 0 or ni == 0:
			out[nm] = null
			o += nv * (12 + 12 + 8 + 4) + ni * 4
			continue
		var pf := buf.slice(o, o + nv * 12).to_float32_array()
		o += nv * 12
		var nf := buf.slice(o, o + nv * 12).to_float32_array()
		o += nv * 12
		var uf := buf.slice(o, o + nv * 8).to_float32_array()
		o += nv * 8
		var cb := buf.slice(o, o + nv * 4)
		o += nv * 4
		var ii := buf.slice(o, o + ni * 4).to_int32_array()
		o += ni * 4
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var uvs := PackedVector2Array()
		var cs := PackedColorArray()
		vs.resize(nv)
		ns.resize(nv)
		uvs.resize(nv)
		cs.resize(nv)
		for i in nv:
			vs[i] = Vector3(pf[i * 3], pf[i * 3 + 1], pf[i * 3 + 2])
			ns[i] = Vector3(nf[i * 3], nf[i * 3 + 1], nf[i * 3 + 2])
			uvs[i] = Vector2(uf[i * 2], uf[i * 2 + 1])
			cs[i] = Color(cb[i * 4] / 255.0, cb[i * 4 + 1] / 255.0, cb[i * 4 + 2] / 255.0, cb[i * 4 + 3] / 255.0)
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vs
		a[Mesh.ARRAY_NORMAL] = ns
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_COLOR] = cs
		a[Mesh.ARRAY_INDEX] = ii
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out[nm] = m
	_cache[path] = out
	return out
