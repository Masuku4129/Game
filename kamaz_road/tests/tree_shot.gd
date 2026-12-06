extends SceneTree
func _mat_f() -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("detail", load("res://assets/textures/litter_a.png")); return m
func _mat_b(tex: String) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/bark.gdshader")
	m.set_shader_parameter("bark_a", load("res://assets/textures/%s_a.png" % tex)); m.set_shader_parameter("bark_n", load("res://assets/textures/%s_n.png" % tex)); return m
func _initialize(): call_deferred("_run")
func _run():
	var atm := Node3D.new(); atm.set_script(load("res://scripts/atmosphere.gd")); root.add_child(atm)
	var floor_ := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(80, 80); floor_.mesh = pm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.25, 0.22, 0.12); floor_.material_override = fm; root.add_child(floor_)
	var names := [["pine_0", "bark"], ["pine_1", "bark"], ["spruce_0", "bark"], ["birch_1", "birch"], ["bush_0", "bark"], ["grass_0", "bark"], ["fern_0", "bark"], ["fireweed_0", "bark"]]
	var x := -12.0
	for nm in names:
		for lod in [0, 1, 2]:
			var parts := KMS.load_parts("res://assets/models/%s_%d.kms" % [nm[0], lod])
			var holder := Node3D.new(); holder.position = Vector3(x, 0, lod * 6.0 - 6.0); root.add_child(holder)
			if parts.get("bark") != null:
				var mi := MeshInstance3D.new(); mi.mesh = parts["bark"]; mi.material_override = _mat_b(nm[1]); holder.add_child(mi)
			if parts.get("foliage") != null:
				var mi2 := MeshInstance3D.new(); mi2.mesh = parts["foliage"]; mi2.material_override = _mat_f(); holder.add_child(mi2)
		x += 3.2 if nm[0].begins_with("pine") or nm[0].begins_with("spruce") or nm[0].begins_with("birch") else 1.6
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 45
	cam.position = Vector3(2, 6.5, 40); cam.look_at(Vector3(2, 5, 0))
	for i in 4: await process_frame
	root.get_viewport().get_texture().get_image().save_png("/tmp/work/trees_all.png")
	cam.position = Vector3(-12, 3.2, 3.0); cam.look_at(Vector3(-12, 6.0, -6))
	for i in 3: await process_frame
	root.get_viewport().get_texture().get_image().save_png("/tmp/work/trees_pine0.png")
	cam.position = Vector3(-9, 2.0, 4.0); cam.look_at(Vector3(-9, 2.0, -6))
	for i in 3: await process_frame
	root.get_viewport().get_texture().get_image().save_png("/tmp/work/trees_pine0_trunk.png")
	cam.position = Vector3(-2.0, 3.2, 3.0); cam.look_at(Vector3(-2, 5.5, -6))
	for i in 3: await process_frame
	root.get_viewport().get_texture().get_image().save_png("/tmp/work/trees_spruce.png")
	quit()
