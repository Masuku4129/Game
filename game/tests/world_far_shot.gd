extends SceneTree
## Снимки дальнего мира 10×10 км (gen_ver 4) без основного сценария: рельеф-чанки + растительность + вода, простое освещение.
##   SHOT_DIR=/tmp/far xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/world_far_shot.gd
## Точки: озеро, хребет, край мира, старт. Не входит в обязательный набор.
const MainS := preload("res://scripts/main.gd")
const WC := preload("res://scripts/world_chunk.gd")
const NR := preload("res://scripts/nature_rules.gd")
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find_lake() -> Vector3:
	# самое большое озеро на ручье: из списка world_fn
	var l: Vector3 = main.wf.creek_lakes[0]
	return Vector3(l.x, 0, l.y)

func _find_ridge() -> Vector3:
	var best := Vector3.ZERO
	var bh := -1.0
	var x := -3000.0
	while x < 3000.0:
		var z := 1500.0
		while z < 3500.0:
			var h: float = main.height(x, z)
			if h > bh:
				bh = h
				best = Vector3(x, h, z)
			z += 40.0
		x += 40.0
	return best

func _run() -> void:
	var out := OS.get_environment("SHOT_DIR") if OS.get_environment("SHOT_DIR") != "" else "/tmp/far"
	DirAccess.make_dir_recursive_absolute(out)
	main = MainS.new()
	main.map_seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 20261127
	main.gen_ver = 4
	main._setup_noise()
	main.eco = preload("res://scripts/ecology.gd").new()
	main.eco.setup(main)
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.72, 0.82)
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.72, 0.82)
	env.fog_density = 0.0035
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.8)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.far = 900.0
	cam.fov = 70.0
	world.add_child(cam)
	var rules: Array = NR.RULES
	var vc := {}
	var variants := {}
	var lods := {}
	for r in rules:
		var k: String = r[0]
		if not variants.has(k):
			variants[k] = main._variants(k)
			vc[k] = (variants[k] as Array).size()
			if k in main.TREE_KINDS:
				main.pv.lod = true
				lods[k] = main._variants(k)
				main.pv.lod = false
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.12, 0.28, 0.45, 0.85)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.roughness = 0.1
	var spots := {
		"lake": _find_lake(),
		"ridge": _find_ridge(),
		"edge": Vector3(4560, 0, 300),
		"start": Vector3(0, 0, 0),
	}
	for name in spots:
		var p: Vector3 = spots[name]
		for ch in world.get_children():
			if ch.name.begins_with("CH_"):
				ch.free()
		var c0 := WC.chunk_of(p.x, p.z)
		var holder := Node3D.new()
		holder.name = "CH_" + name
		world.add_child(holder)
		var n := 0
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				var cx := c0.x + dx
				var cz := c0.y + dz
				if absf(float(cx) * 128.0) > 5000.0 or absf(float(cz) * 128.0) > 5000.0:
					continue
				var tile: Dictionary = WC.terrain_tile(main, cx, cz)
				# цвета для простого материала: из высоты/густоты леса
				var hs: PackedFloat32Array = tile["hs"]
				var col: PackedColorArray = tile["col"]
				var cc := PackedColorArray()
				cc.resize(hs.size())
				for i in hs.size():
					var fd := col[i].r
					var c := Color(0.20 + (1.0 - fd) * 0.12, 0.34 + (1.0 - fd) * 0.1 - fd * 0.1, 0.16)
					if col[i].g > 0.5:
						c = Color(0.28, 0.22, 0.14)
					if hs[i] > 22.0:
						c = c.lerp(Color(0.55, 0.55, 0.55), clampf((hs[i] - 22.0) / 30.0, 0.0, 0.9))
					if hs[i] > 60.0:
						c = c.lerp(Color(0.95, 0.95, 0.97), 0.7)
					cc[i] = c
				tile["col"] = cc
				WC.build_terrain_nodes(holder, tile, mat)
				var vcd: Dictionary = WC.veg_chunk(main, cx, cz, rules, vc, tile)
				WC.build_veg_nodes(main, holder, vcd, rules, variants, lods)
				n += 1
		var wp := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(900, 900)
		pm.material = wmat
		wp.mesh = pm
		wp.position = Vector3(p.x, -2.0, p.z)
		holder.add_child(wp)
		# камера: на высоте человека/над землёй, смотрим вдоль направления (для озера — на воду)
		var ground: float = main.height(p.x, p.z)
		var look := Vector3(1, 0, 0)
		var camp := Vector3(p.x - 90.0, 0, p.z)
		if name == "lake":
			camp = Vector3(p.x - 190.0, 0, p.z + 10.0)
		elif name == "ridge":
			camp = Vector3(p.x - 150.0, 0, p.z + 40.0)
		elif name == "edge":
			camp = Vector3(p.x - 80.0, 0, p.z)
		var gy: float = main.height(camp.x, camp.z)
		cam.position = Vector3(camp.x, maxf(gy, -1.5) + 6.0, camp.z)
		cam.look_at(Vector3(p.x, maxf(ground, -2.0) + 3.0, p.z), Vector3.UP)
		await _frames(6)
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [out, name])
		print("SHOT ", name, " at ", p, " chunks=", n, " ground=", ground)
	print("FAR SHOTS done")
	quit(0)
