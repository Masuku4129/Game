extends SceneTree
## Треугольники на экземпляр по видам растительности (детальная и LOD-версия).
func _initialize() -> void:
	var PV = load("res://scripts/pveg.gd")
	var pv = PV.new()
	var kinds := ["spruce","pine","birch","larch","aspen","fir","cedar","alder","bush","fern","reeds","fireweed","moss","mushroom","stump","fallen0","windfall"]
	for k in kinds:
		var parts := []
		for lod in [false, true]:
			pv.lod = lod
			var vs: Array = pv.model_variants(k)
			var t := 0
			var vtx := 0
			for v in vs:
				var m: ArrayMesh = v[0]
				for s in m.get_surface_count():
					var a := m.surface_get_arrays(s)
					var idx = a[Mesh.ARRAY_INDEX]
					t += (idx.size() if idx != null else a[Mesh.ARRAY_VERTEX].size()) / 3
			parts.append("%s=%d" % ["lod" if lod else "full", t / maxi(vs.size(), 1)])
		print("TRIS ", k, " ", parts)
	quit(0)
