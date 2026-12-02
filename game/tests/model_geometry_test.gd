extends SceneTree
## Mesh regression gate: checks every surface for valid vertices, indices and finite bounds.
const PVegetation = preload("res://scripts/pveg.gd")
const Vegetation = preload("res://scripts/veg.gd")
const AnimalModel = preload("res://scripts/animal_model.gd")

func _initialize() -> void:
	call_deferred("_run")

func _check_mesh(mesh: Mesh, label: String) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		push_error("%s has no surfaces" % label)
		return false
	var ok := true
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.size() <= Mesh.ARRAY_VERTEX or arrays[Mesh.ARRAY_VERTEX].is_empty():
			push_error("%s surface %d has no vertices" % [label, surface])
			ok = false
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bounds := AABB()
		for i in verts.size():
			var p := verts[i]
			if not is_finite(p.x) or not is_finite(p.y) or not is_finite(p.z):
				push_error("%s surface %d vertex %d is non-finite" % [label, surface, i])
				ok = false
				break
			if i == 0:
				bounds = AABB(p, Vector3.ZERO)
			else:
				bounds = bounds.expand(p)
		if bounds.size.length() < 0.001:
			push_error("%s surface %d has degenerate bounds" % [label, surface])
			ok = false
		# Меш без индексов (неиндексированная геометрия) отдаёт null вместо пустого массива.
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if not indices.is_empty():
			for idx in indices:
				if idx < 0 or idx >= verts.size():
					push_error("%s surface %d index out of range: %d" % [label, surface, idx])
					ok = false
					break
		print("MODEL_SURFACE ", label, " surface=", surface, " vertices=", verts.size(), " indices=", indices.size(), " bounds=", bounds.size.length())
	return ok

func _run() -> void:
	var p := PVegetation.new()
	var v := Vegetation.new()
	var ok := true
	var samples := [
		["pveg_spruce", p.spruce(701, "spruce")], ["pveg_pine", p.pine(702, "pine")],
		["pveg_birch", p.birch(703, "birch")], ["pveg_bush", p.bush(704, "bush")],
		["pveg_shrub", p.shrub(705, "alder")], ["pveg_berry", p.berry_bush(706)],
		["pveg_fern", p.fern(707)], ["pveg_hummock", p.hummock(708)],
		["pveg_horsetail", p.horsetail(709)], ["pveg_stlanik", p.stlanik(710)],
		["pveg_rock", p.rock(711)], ["pveg_mushroom", p.mushroom(712, true)],
		["veg_fern", v.fern(713)], ["veg_reeds", v.reeds(714)],
		["veg_grass_patch", v.grass_patch(715)], ["veg_berry_bush", v.berry_bush(716)],
		["veg_rock", v.rock(717, 1)], ["veg_mushroom", v.mushroom(718, false)],
		["pveg_twig", p.twig(719)], ["pveg_stump", p.stump(720)], ["pveg_fallen_log", p.log_fallen(721)],
		["pveg_anthill", p.anthill(722)], ["pveg_dead_tree", p.dead_tree(723)], ["pveg_fallen", p.fallen(724, 0)],
		["pveg_snag", p.snag(725, false)], ["pveg_cherry", p.cherry(726)], ["pveg_bilberry", p.bilberry(727)],
		["pveg_mossrock", p.mossrock(728)], ["pveg_split_rock", p.split_rock(729)], ["pveg_scree", p.scree(730)],
		["pveg_outcrop", p.outcrop(731)], ["pveg_stump2", p.stump2(732, false)],
		["pveg_fungus_snag", p.fungus_snag(733, false)], ["pveg_mosslog", p.mosslog(734)],
		["pveg_cotton", p.cotton(735)], ["pveg_angelica", p.angelica(736)], ["pveg_brushpile", p.brushpile(737)],
		["pveg_chanterelles", p.chanterelles(738)], ["pveg_cones", p.cones(739)], ["pveg_bones", p.bones(740)],
		["glb_spruce", p.model_mesh("spruce")], ["glb_fir", p.model_mesh("fir")], ["glb_pine", p.model_mesh("pine")],
		["glb_cedar", p.model_mesh("cedar")], ["glb_larch", p.model_mesh("larch")], ["glb_birch", p.model_mesh("birch")],
		["glb_aspen", p.model_mesh("aspen")], ["glb_alder", p.model_mesh("alder")], ["glb_bush", p.model_mesh("bush")],
		["glb_stump", p.model_mesh("stump")]
	]
	for entry in samples:
		var model: Array = entry[1]
		ok = _check_mesh(model[0], entry[0]) and ok
	# Repeat procedural samples across additional seeds to catch fragile geometry.
	for seed_v in [91, 307, 919]:
		ok = _check_mesh(p.rock(seed_v)[0], "pveg_rock_seed_%d" % seed_v) and ok
		ok = _check_mesh(p.berry_bush(seed_v)[0], "pveg_berry_seed_%d" % seed_v) and ok
		ok = _check_mesh(v.rock(seed_v, 1)[0], "veg_rock_seed_%d" % seed_v) and ok
	# Instantiate every supported wildlife model and inspect its mesh surfaces.
	for kind in ["hare", "squirrel", "boar", "bear", "tiger", "lynx", "moose", "wolverine", "muskdeer", "capercaillie"]:
		var holder := Node3D.new()
		root.add_child(holder)
		var data := AnimalModel.build_taiga(holder, kind, 1.0, false, false)
		ok = data.has("rig") and data["rig"] and _check_mesh(data["mi"].mesh, "animal_%s" % kind) and ok
		holder.queue_free()
	print("MODEL_GEOMETRY_TEST overall=", ok)
	quit(0 if ok else 1)
