extends SceneTree
## Графический профиль под xvfb (программный GL: абсолютные мс не равны телефону, относительные и счётчики — да).
##   GFX_DIR=/tmp/gfx/run GFX_SCENES=forest_day,forest_night,cabin_out,cabin_in,raft,winter,storm,fire,animals GFX_ABL=1 \
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/gfx_probe.gd
## Для каждой сцены печатает: draws/prims/objs (RenderingServer.get_rendering_info) и медиану кадра, пишет png.
## GFX_ABL=1 — «абляции»: по очереди выключает слои (тени, земля, вода, группы MultiMesh по шейдеру, частицы, звери, небо, туман)
## и показывает, сколько каждый слой даёт мс/примитивов. GFX_ABL_SCENES — в каких сценах (по умолчанию forest_day).
## GFX_SHOTS=0 — без png. Результат — строки GFX/ABL (таблица «до/после» собирается из них).
## GFX_CENSUS=1 — перепись: какие MultiMesh реально рисуются, сколько треугольников из них в кадре, частицы, модель «а если куски по S м»
## GFX_AB=1 — A/B шейдеров в той же сцене: старые тексты из OLD_DIR (git show HEAD:game/shaders/...) против новых, с оценкой шума сцены
## NAT_SEED — seed мира (по умолчанию 1012970336, как у nature_probe). TAIGA_NO_CHUNKS=1 — вернуть прежние куски MultiMesh по клетке 64 м (замер «до»).

var main: Node3D
var out_dir := "/tmp/gfx/run"
var shots := true
var warm := 24
var meas := 40

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string(OS.get_environment("NAT_SEED") if OS.get_environment("NAT_SEED") != "" else "1012970336")
	sf.close()
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	Engine.max_fps = 0
	var d := OS.get_environment("GFX_DIR")
	if d != "":
		out_dir = d
	shots = OS.get_environment("GFX_SHOTS") != "0"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 8000:
		await process_frame
		w += 1
	await _frames(30)
	Engine.max_fps = 0
	var names := OS.get_environment("GFX_SCENES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(["forest_day", "forest_night", "cabin_out", "cabin_in", "raft", "winter", "storm", "fire", "animals"])
	var abl_scenes := OS.get_environment("GFX_ABL_SCENES").split(",", false)
	if abl_scenes.is_empty():
		abl_scenes = PackedStringArray(["forest_day"])
	for n in names:
		await call("_scene_" + n)
		await measure(n)
		if OS.get_environment("GFX_AB") == "1":
			await shader_ab(n)
		if OS.get_environment("GFX_CENSUS") == "1":
			await census(n)
			particle_census(n)
			sim_chunks(n)
		if OS.get_environment("GFX_ABL") == "1" and n in abl_scenes:
			await ablate(n)
	quit(0)

# ---------- замер ----------

func info() -> Array:
	var rs := RenderingServer
	return [rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)]

## Возвращает {ms, draws, prims, objs}: медиана кадра + средние счётчики.
func sample() -> Dictionary:
	await _frames(warm)
	var ts: Array = []
	var dr := 0.0
	var pr := 0.0
	var ob := 0.0
	var last := Time.get_ticks_usec()
	for i in meas:
		await process_frame
		var now := Time.get_ticks_usec()
		ts.append(float(now - last) / 1000.0)
		last = now
		var inf := info()
		dr += inf[0]
		pr += inf[1]
		ob += inf[2]
	ts.sort()
	return {"ms": ts[ts.size() / 2], "draws": int(dr / meas), "prims": int(pr / meas), "objs": int(ob / meas)}

func measure(tag: String) -> void:
	var r := await sample()
	print("GFX scene=%s ms=%.1f draws=%d prims=%d objs=%d" % [tag, r["ms"], r["draws"], r["prims"], r["objs"]])
	if shots:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [out_dir, tag])

# ---------- абляции ----------

func _shader_name(mi: GeometryInstance3D) -> String:
	var mesh: Mesh = null
	if mi is MultiMeshInstance3D and (mi as MultiMeshInstance3D).multimesh != null:
		mesh = (mi as MultiMeshInstance3D).multimesh.mesh
	elif mi is MeshInstance3D:
		mesh = (mi as MeshInstance3D).mesh
	if mesh == null:
		return "none"
	var best := ""
	for s in mesh.get_surface_count():
		var m: Material = mesh.surface_get_material(s)
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			best = (m as ShaderMaterial).shader.resource_path.get_file().get_basename()
			break
		elif m != null:
			best = "std"
	return best if best != "" else "std"

func ablate(tag: String) -> void:
	warm = 6
	meas = 12
	var base := await sample()
	print("ABL scene=%s layer=BASE ms=%.1f draws=%d prims=%d" % [tag, base["ms"], base["draws"], base["prims"]])
	# 1) тени
	main.sun.shadow_enabled = false
	await _abl_report(tag, "shadows", base)
	main.sun.shadow_enabled = true
	# 2) земля и вода
	var terr: Array = []
	for c in main.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and (c as MeshInstance3D).mesh.get_surface_count() > 0 and (c as MeshInstance3D).mesh.surface_get_material(0) == main.terrain_mat:
			terr.append(c)
	_set_vis(terr, false)
	await _abl_report(tag, "terrain(%d)" % terr.size(), base)
	_set_vis(terr, true)
	main.water_plane.visible = false
	await _abl_report(tag, "water", base)
	main.water_plane.visible = true
	# 3) группы MultiMesh/MeshInstance по шейдеру
	var groups := {}
	for c in main.find_children("*", "MultiMeshInstance3D", true, false):
		var g := _shader_name(c)
		if not groups.has(g):
			groups[g] = []
		groups[g].append(c)
	var keys: Array = groups.keys()
	keys.sort()
	for g: String in keys:
		var arr: Array = groups[g]
		var inst := 0
		for c: MultiMeshInstance3D in arr:
			inst += c.multimesh.instance_count
		_set_vis(arr, false)
		await _abl_report(tag, "mmi:%s(n=%d inst=%d)" % [g, arr.size(), inst], base)
		_set_vis(arr, true)
	# 4) частицы, звери, небо, туман
	var ps: Array = main.find_children("*", "GPUParticles3D", true, false)
	_set_vis(ps, false)
	await _abl_report(tag, "gpu_particles(%d)" % ps.size(), base)
	_set_vis(ps, true)
	if main.animals != null:
		main.animals.visible = false
		await _abl_report(tag, "animals", base)
		main.animals.visible = true
	var bg: int = main.env.background_mode
	main.env.background_mode = Environment.BG_COLOR
	await _abl_report(tag, "sky(bg_color)", base)
	main.env.background_mode = bg
	main.env.fog_enabled = false
	await _abl_report(tag, "fog", base)
	main.env.fog_enabled = true
	main.hero.visible = false
	await _abl_report(tag, "hero", base)
	main.hero.visible = true
	var vs := root.get_viewport()
	var sc := vs.scaling_3d_scale
	vs.scaling_3d_scale = 0.5
	await _abl_report(tag, "res_x0.5(scale %.2f->0.5)" % sc, base)
	vs.scaling_3d_scale = sc
	warm = 24
	meas = 40

func _set_vis(arr: Array, v: bool) -> void:
	for c in arr:
		if is_instance_valid(c):
			c.visible = v

func _abl_report(tag: String, layer: String, base: Dictionary) -> void:
	var r := await sample()
	print("ABL scene=%s layer=%s ms=%.1f (%+.1f) draws=%d (%+d) prims=%d (%+d)" % [tag, layer, r["ms"], r["ms"] - base["ms"], r["draws"], r["draws"] - base["draws"], r["prims"], r["prims"] - base["prims"]])

# ---------- сцены ----------

func _put_hero(p: Vector3, yaw: float, dist: float, pitch: float = 40.0) -> void:
	p.y = maxf(main.ground_at(p.x, p.z), main.height(p.x, p.z))
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch

var _p0 := Vector3.ZERO

func _wx(day: int, hours: float, snow: float, cloud: float, temp: float, precip: float = 0.0, wind: float = 0.2, fog: float = 0.0) -> void:
	var wt = main.weather
	main.day_count = day
	main.t_hours = hours
	wt.next_change = 1.0e9
	wt.snow = snow
	wt.cloud = cloud
	wt.t_cloud = cloud
	wt.precip = precip
	wt.t_precip = precip
	wt.fogv = fog
	wt.t_fog = fog
	wt.wind = wind
	wt.t_wind = wind
	wt.temp = temp
	wt.ice = 0.0
	wt.step(0.01)
	_settle(hours)

func _settle(t: float) -> void:
	main.t_hours = t
	for i in 40:
		main._update_sky()
	main.weather.apply(main.veg.fade_list, main.pv.fade_list, main.terrain_mat, main.pv.mats["tuft"], main.water_mat)

func _home() -> Vector3:
	if _p0 == Vector3.ZERO:
		_p0 = main.hero.position
	return _p0

func _scene_forest_day() -> void:
	_wx(4, 12.0, 0.0, 0.1, 10.0)
	_put_hero(_home(), 0.6, 9.0)

func _scene_forest_night() -> void:
	_wx(4, 23.5, 0.0, 0.1, 6.0)
	_put_hero(_home(), 0.6, 9.0)

func _scene_winter() -> void:
	_wx(18, 12.5, 1.0, 0.7, -12.0, 0.7, 0.6)
	_put_hero(_home() + Vector3(25, 0, 10), 2.2, 11.0)
	await _frames(20)

func _find_flat(near: Vector3) -> Vector3:
	for r in range(6, 60, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if main.ground_normal(p.x, p.z).y > 0.97 and main.height(p.x, p.z) > main.WATER_Y + 1.0 and not main.blocked(p.x, p.z, 4.5):
				return p
	return near

var _cabin := {}

func _make_cabin() -> Dictionary:
	if not _cabin.is_empty():
		return _cabin
	var p := _find_flat(_home())
	p.y = main.height(p.x, p.z)
	var s: Dictionary = main.camp.place("cabin", p, 0.0)
	s["stage"] = "done"
	s["prog"] = 1.0
	s["stove_lit"] = true
	main.camp._rebuild(s)
	main.camp._register(s)
	_cabin = s
	return s

func _scene_cabin_out() -> void:
	var s := _make_cabin()
	_wx(4, 20.5, 0.0, 0.3, 4.0)
	var p: Vector3 = s["pos"]
	_put_hero(p + Vector3(5, 0, 5), 0.8, 12.0)

func _scene_cabin_in() -> void:
	var s := _make_cabin()
	s["furn"] = [{"kind": "bed", "x": -3.0, "z": -2.3, "rot": 0}, {"kind": "table", "x": 2.0, "z": 1.2, "rot": 0}, {"kind": "chest", "x": 3.6, "z": -2.6, "rot": 0}, {"kind": "bench", "x": 3.9, "z": 0.6, "rot": 0}]
	main.camp.cabin_ctl.enter(s)
	await _frames(70)
	main.rig.rotation.y = 0.9
	main.rig.pitch = 40.0

func _scene_raft() -> void:
	if main.camp.cabin_ctl.inside:
		main.camp.cabin_ctl.leave()
		await _frames(30)
	_wx(4, 12.0, 0.0, 0.2, 12.0)
	main.weather.ice = 0.0
	var RP = load("res://scripts/river_path.gd")
	var sd: int = main.map_seed
	var found := {}
	for x in range(-200, 201, 10):
		if not found.is_empty():
			break
		var zc: float = RP.zc(float(x), sd)
		for side: float in [-1.0, 1.0]:
			var z := zc
			var st := 0
			while st < 80:
				z += side * 0.5
				st += 1
				if main.ground_at(float(x), z) > main.water_level(float(x), z) + 0.25:
					break
			if st >= 80 or st < 6:
				continue
			var dep: float = main.water_level(float(x), z - side * 4.0) - main.ground_at(float(x), z - side * 4.0)
			if dep > 0.55 and not main.blocked(float(x), z, 1.0):
				found = {"shore": Vector3(float(x), main.ground_at(float(x), z), z), "dir": Vector2(0.0, -side)}
				break
	if found.is_empty():
		print("GFX raft: берег не найден")
		return
	var dir: Vector2 = found["dir"]
	main.inv["raft"] = 1
	main.inv["bog_pole"] = 1
	main.hero.position = found["shore"]
	main.hero.body.rotation.y = atan2(dir.x, dir.y)
	await _frames(4)
	main.raft.launch()
	main.raft.vel = Vector2.ZERO
	main.raft.board()
	_put_hero(main.hero.position, atan2(dir.x, dir.y) + 0.6, 6.0)
	await _frames(12)

func _scene_storm() -> void:
	var w = main.weather
	_wx(39, 15.0, 0.0, 1.0, 18.0, 1.0, 2.0, 0.25)
	w.gust_timer = 999.0
	_put_hero(_home() + Vector3(25, 0, 10), 2.2, 11.0)
	await _frames(20)

func _scene_fire() -> void:
	_wx(40, 18.0, 0.0, 0.1, 22.0, 0.0, 0.5)
	var fire = main.weather.fire
	var h: Vector3 = _home()
	# густой лес вокруг героя: поджигаем ближайшую клетку с горючим
	var best := -1
	var bs := 0.0
	for i in fire.NN:
		var c: Vector3 = fire.center_of(i)
		if Vector2(c.x - h.x, c.z - h.z).length() > 70.0:
			continue
		var s: float = fire._fuel(i)
		if s > bs:
			bs = s
			best = i
	if best >= 0:
		var c2: Vector3 = fire.center_of(best)
		fire.force_ignite(c2.x, c2.z)
		_put_hero(c2 + Vector3(12, 0, 0), 1.5, 14.0)
	for i in 6:
		fire.advance(0.05)
	await _frames(60)

func _scene_animals() -> void:
	_wx(4, 12.0, 0.0, 0.1, 10.0)
	var h: Vector3 = _home()
	_put_hero(h, 0.6, 12.0)
	var kinds := ["roe", "wolf", "hare", "boar", "moose", "fox", "deer"]
	var rg := RandomNumberGenerator.new()
	rg.seed = 7
	var n0: int = main.animals.list.size()
	for i in 40:
		var a := rg.randf() * TAU
		var r := 6.0 + rg.randf() * 26.0
		var p := h + Vector3(cos(a) * r, 0, sin(a) * r)
		main.animals._spawn(kinds[i % kinds.size()], p, 1.0, -1)
	print("GFX animals total=", main.animals.list.size(), " (было ", n0, ")")
	await _frames(40)

# ---------- перепись видимой геометрии (какие MultiMesh реально рисуются и сколько из них попадает в кадр) ----------

func _tris_of(mesh: Mesh) -> int:
	var t := 0
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t

func _aabb_in_frustum(planes: Array, bb: AABB) -> bool:
	for p: Plane in planes:
		var c := bb.get_center()
		var e := bb.size * 0.5
		var r := e.x * absf(p.normal.x) + e.y * absf(p.normal.y) + e.z * absf(p.normal.z)
		if p.distance_to(c) > r:
			return false
	return true

func census(tag: String) -> void:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var planes := cam.get_frustum()
	var cp := cam.global_position
	var by := {}   # shader -> [mmis_drawn, inst_drawn, tris_drawn, inst_in_frustum, tris_in_frustum]
	var tri_cache := {}
	var buckets := {}
	var buckets_tris := {}
	var top_meshes := {}
	for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
		if not mi.is_visible_in_tree() or mi.multimesh == null or mi.multimesh.mesh == null:
			continue
		var mm := mi.multimesh
		var bb: AABB = mi.global_transform * mm.get_aabb()
		var rng_end := mi.visibility_range_end
		if rng_end > 0.0:
			var dmin := bb.grow(0.0).get_center().distance_to(cp) - bb.size.length() * 0.5
			if dmin > rng_end:
				continue
		if not _aabb_in_frustum(planes, bb):
			continue
		var mesh := mm.mesh
		if not tri_cache.has(mesh):
			tri_cache[mesh] = _tris_of(mesh)
		var tr: int = tri_cache[mesh]
		var g := _shader_name(mi)
		if not by.has(g):
			by[g] = [0, 0, 0, 0, 0]
		var e: Array = by[g]
		var n := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		e[0] += 1
		e[1] += n
		e[2] += n * tr
		# точный подсчёт попавших в кадр экземпляров (только для групп до 400 тыс. операций)
		var inf := 0
		for i in n:
			var o := mi.global_transform * mm.get_instance_transform(i).origin
			var ok := true
			for p: Plane in planes:
				if p.distance_to(o) > 2.5 * (1.0 if mesh.get_aabb().size.y < 4.0 else 3.0):
					ok = false
					break
			if ok:
				inf += 1
				if g == "bark":
					var db := int(o.distance_to(cp) / 20.0) * 20
					if not buckets.has(db):
						buckets[db] = [0, 0]
					buckets[db][0] += 1
					buckets[db][1] += tr
		e[3] += inf
		e[4] += inf * tr
		var topk := "%s tris=%d cast=%d rng=%d n_per_mmi~" % [g, tr, mi.cast_shadow, int(mi.visibility_range_end)]
		if not top_meshes.has(topk):
			top_meshes[topk] = [0, 0, 0, 0]
		top_meshes[topk][0] += 1
		top_meshes[topk][1] += n * tr
		top_meshes[topk][2] += inf * tr
		top_meshes[topk][3] += n
		var bk2 := "tris<300" if tr < 300 else ("300-800" if tr < 800 else ("800-1500" if tr < 1500 else ("1500-3000" if tr < 3000 else ">3000")))
		bk2 += (" near" if main.near_mmi.values().has(mi) else " far") + " cast=" + str(mi.cast_shadow) + " rng=" + str(int(mi.visibility_range_end))
		if not buckets_tris.has(bk2):
			buckets_tris[bk2] = [0, 0, 0, 0]
		buckets_tris[bk2][0] += 1
		buckets_tris[bk2][1] += n * tr
		buckets_tris[bk2][2] += inf * tr
		buckets_tris[bk2][3] += n
	var line := ""
	var keys: Array = by.keys()
	keys.sort()
	var tot_d := 0
	var tot_f := 0
	for g: String in keys:
		var e: Array = by[g]
		tot_d += e[2]
		tot_f += e[4]
		line += "\n  CENSUS %s mmi=%d inst_drawn=%d tris_drawn=%d | in_frustum inst=%d tris=%d" % [g, e[0], e[1], e[2], e[3], e[4]]
	print("CENSUS scene=", tag, " tris_drawn_total=", tot_d, " in_frustum_total=", tot_f, line)
	var bk: Array = buckets.keys()
	bk.sort()
	var bl := ""
	for k in bk:
		bl += " [%d-%dm: %d trees, %d tris]" % [k, k + 20, buckets[k][0], buckets[k][1]]
	print("CENSUS trees-by-distance", bl)
	var tm: Array = top_meshes.keys()
	tm.sort_custom(func(x, y): return top_meshes[x][1] > top_meshes[y][1])
	for k in tm.slice(0, 14):
		var v: Array = top_meshes[k]
		print("CENSUS top %s mmi=%d inst=%d tris_drawn=%d tris_in_frustum=%d" % [k, v[0], v[3], v[1], v[2]])
	var bt: Array = buckets_tris.keys()
	bt.sort()
	for k in bt:
		var v: Array = buckets_tris[k]
		print("CENSUS bucket %s: mmi=%d inst=%d tris_drawn=%d tris_in_frustum=%d" % [k, v[0], v[3], v[1], v[2]])

func particle_census(tag: String) -> void:
	var total_tris := 0
	var line := ""
	for p: GPUParticles3D in main.find_children("*", "GPUParticles3D", true, false):
		var tr := 0
		if p.draw_pass_1 != null:
			tr = _tris_of(p.draw_pass_1)
		var drawn := int(p.amount * p.amount_ratio) if (p.emitting or true) else 0
		var on := p.emitting and p.is_visible_in_tree()
		if on:
			total_tris += drawn * tr
		line += "\n  PART %s amount=%d ratio=%.2f tris_each=%d emitting=%s lifetime=%.1f -> %d tris" % [p.get_parent().name + "/" + p.name, p.amount, p.amount_ratio, tr, str(p.emitting), p.lifetime, drawn * tr if on else 0]
	print("PARTICLES scene=", tag, " tris_emitting=", total_tris, line)

## Модель: что было бы нарисовано, если бы MultiMesh деревьев резались на клетки S метров.
## near — детальные деревья (main.near_mmi), far — лёгкие/прочие деревья из клеток 64 м. Считает попадание AABB в пирамиду камеры.
func sim_chunks(tag: String) -> void:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var planes := cam.get_frustum()
	var cp := cam.global_position
	var near_set := {}
	for k in main.near_mmi:
		near_set[main.near_mmi[k]] = true
	var tri_cache := {}
	for part in ["near", "far"]:
		var items: Array = []   # [mesh, origin, half_extent, tris]
		var actual_draw := 0
		var actual_tris := 0
		for mi: MultiMeshInstance3D in main.find_children("*", "MultiMeshInstance3D", true, false):
			if not mi.is_visible_in_tree() or mi.multimesh == null or mi.multimesh.mesh == null:
				continue
			var is_near := near_set.has(mi)
			if (part == "near") != is_near:
				continue
			var mesh := mi.multimesh.mesh
			if _shader_name(mi) != "bark":
				continue
			if not tri_cache.has(mesh):
				tri_cache[mesh] = _tris_of(mesh)
			var tr: int = tri_cache[mesh]
			var mm := mi.multimesh
			var bb: AABB = mi.global_transform * mm.get_aabb()
			var inr := true
			if mi.visibility_range_end > 0.0:
				inr = bb.get_center().distance_to(cp) - bb.size.length() * 0.5 <= mi.visibility_range_end
			if inr and _aabb_in_frustum(planes, bb):
				actual_draw += 1
				actual_tris += mm.instance_count * tr
			var ma := mesh.get_aabb()
			for i in mm.instance_count:
				var t := mm.get_instance_transform(i)
				var wb: AABB = mi.global_transform * (t * ma)
				items.append([mesh, wb, tr])
		var line := "SIM part=%s actual: draws=%d tris=%d |" % [part, actual_draw, actual_tris]
		for S in [64.0, 32.0, 24.0, 16.0, 12.0, 8.0]:
			var chunks := {}
			for it in items:
				var wb: AABB = it[1]
				var key := "%d|%d|%d" % [it[0].get_instance_id(), floori(wb.get_center().x / S), floori(wb.get_center().z / S)]
				if not chunks.has(key):
					chunks[key] = [wb, 0, it[2]]
				else:
					chunks[key][0] = (chunks[key][0] as AABB).merge(wb)
				chunks[key][1] += 1
			var dr := 0
			var tt := 0
			for key in chunks:
				var c: Array = chunks[key]
				var bb2: AABB = c[0]
				if bb2.get_center().distance_to(cp) - bb2.size.length() * 0.5 > 82.0:
					continue
				if _aabb_in_frustum(planes, bb2):
					dr += 1
					tt += c[1] * c[2]
			line += " S=%d: draws=%d tris=%d |" % [int(S), dr, tt]
		print(line)

# ---------- A/B шейдеров в одном кадре сцены: старые тексты из OLD_DIR против новых ----------
# Три снимка подряд: новые, старые, новые. |A1-A2| — шум сцены (вода, ветер, дизеринг), |A1-B| — вклад смены шейдеров.
const AB_SHADERS := ["paint/ground", "paint/leafcard", "paint/grasscard", "paint/foliage", "paint/water", "paint/mist", "sky", "wildfire_plume"]

func _grab() -> Image:
	await _frames(10)
	return root.get_viewport().get_texture().get_image()

func _imgdiff(a: Image, b: Image) -> String:
	var s := 0.0
	var n := 0
	var c16 := 0
	var c48 := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var pa := a.get_pixel(x, y)
			var pb := b.get_pixel(x, y)
			var d := maxf(absf(pa.r - pb.r), maxf(absf(pa.g - pb.g), absf(pa.b - pb.b))) * 255.0
			s += (absf(pa.r - pb.r) + absf(pa.g - pb.g) + absf(pa.b - pb.b)) / 3.0 * 255.0
			if d > 16.0:
				c16 += 1
			if d > 48.0:
				c48 += 1
			n += 1
	return "mean=%.2f px>16=%.2f%% px>48=%.2f%%" % [s / n, 100.0 * c16 / n, 100.0 * c48 / n]

func shader_ab(tag: String) -> void:
	var old_dir := OS.get_environment("OLD_DIR") if OS.get_environment("OLD_DIR") != "" else "/tmp/gfx/old"
	var res := {}
	for s in AB_SHADERS:
		var sh: Shader = load("res://shaders/%s.gdshader" % s)
		res[s] = [sh, sh.code, FileAccess.get_file_as_string("%s/%s.gdshader" % [old_dir, s])]
	var a1 := await _grab()
	for s in res:
		(res[s][0] as Shader).code = res[s][2]
	var b := await _grab()
	for s in res:
		(res[s][0] as Shader).code = res[s][1]
	var a2 := await _grab()
	print("AB scene=%s noise(new vs new): %s | old vs new: %s" % [tag, _imgdiff(a1, a2), _imgdiff(a1, b)])
	if shots:
		b.save_png("%s/%s_oldshaders.png" % [out_dir, tag])
