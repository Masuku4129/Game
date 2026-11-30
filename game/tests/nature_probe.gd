extends SceneTree
## Замер и снимки природы (xvfb + программный GL), не входит в обязательные проверки:
##   NAT_DIR=/tmp/nat/before NAT_MODE=census,shots,seasons,perf \
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/nature_probe.gd
## census — число экземпляров по видам и равномерность (индекс ближайшего соседа);
## shots  — снимки земли/леса/опушки/низины; seasons — 4 сезона (осень/зима/весна/лето);
## perf   — треугольники/draw calls/объекты на 4 видах и шаге героя; light — день/вечер/пасмурно.

var main: Node3D
var out_dir := "/tmp/nat/after"

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	# фиксированный seed: снимки и замеры «до/после» сравнимы
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string(OS.get_environment("NAT_SEED") if OS.get_environment("NAT_SEED") != "" else "1012970336")
	sf.close()
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(6)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	# средняя яркость кадра (без полос интерфейса по краям): проверка «чёрного» леса
	var lum := 0.0
	var cnt := 0
	for y in range(100, img.get_height() - 100, 8):
		for x in range(260, img.get_width() - 260, 8):
			lum += img.get_pixel(x, y).get_luminance()
			cnt += 1
	print("SHOT ", name, " lum=", snappedf(lum / maxf(cnt, 1), 0.001))

func _put_hero(p: Vector3, yaw: float, dist: float, pitch: float = 40.0) -> void:
	p.y = maxf(main.ground_at(p.x, p.z), main.height(p.x, p.z))
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch

func _run() -> void:
	var d := OS.get_environment("NAT_DIR")
	if d != "":
		out_dir = d
	DirAccess.make_dir_recursive_absolute(out_dir)
	var t0 := Time.get_ticks_msec()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 6000:
		await process_frame
		w += 1
	print("BOOT_MS ", Time.get_ticks_msec() - t0)
	await _frames(30)
	var modes := OS.get_environment("NAT_MODE").split(",", false)
	if modes.is_empty():
		modes = PackedStringArray(["census"])
	for m in modes:
		await call("_m_" + m)
	quit(0)

func _m_census() -> void:
	var total := 0
	var kinds: Array = main.veg_census.keys()
	kinds.sort()
	var line := ""
	for k: String in kinds:
		var n: int = (main.veg_census[k] as Array).size() / 3
		total += n
		line += "%s=%d " % [k, n]
	print("CENSUS_TOTAL ", total)
	print("CENSUS ", line)
	var inst := 0
	var tris := 0
	var mmis := 0
	for c in main.get_children():
		if c is MultiMeshInstance3D:
			mmis += 1
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			inst += mm.instance_count
			if mm.mesh != null:
				for s in mm.mesh.get_surface_count():
					var arr := mm.mesh.surface_get_arrays(s)
					var idx = arr[Mesh.ARRAY_INDEX]
					tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3 * mm.instance_count
	print("MMI nodes=", mmis, " instances=", inst, " tris_if_all_drawn=", tris)
	# равномерность деревьев: индекс Кларка-Эванса R = mean(nn)/ (0.5/sqrt(density)); 1 — случайно, >1.2 — решётка
	var pts: Array = []
	for k in ["spruce", "pine", "birch", "larch", "aspen", "fir", "cedar"]:
		var a: Array = main.veg_census.get(k, [])
		for i in range(0, a.size(), 3):
			pts.append(Vector2(a[i], a[i + 1]))
	var cell := {}
	for p: Vector2 in pts:
		var key := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
		if not cell.has(key):
			cell[key] = []
		cell[key].append(p)
	var sum_nn := 0.0
	var cnt := 0
	var tooclose := 0
	for p: Vector2 in pts:
		var key := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
		var best := 1e9
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var kk := Vector2i(key.x + dx, key.y + dz)
				if cell.has(kk):
					for q: Vector2 in cell[kk]:
						if q != p:
							best = minf(best, p.distance_to(q))
		if best < 1e8:
			sum_nn += best
			cnt += 1
			if best < 1.2:
				tooclose += 1
	var area: float = main.SIZE * main.SIZE
	var dens := float(pts.size()) / area
	print("TREES n=", pts.size(), " per_ha=", snappedf(dens * 10000.0, 0.1), " mean_nn=", snappedf(sum_nn / maxf(cnt, 1), 0.01), " CE_index=", snappedf((sum_nn / maxf(cnt, 1)) / (0.5 / sqrt(dens)), 0.01), " closer_than_1.2m=", tooclose)

func _render_stats(tag: String) -> void:
	await _frames(8)
	var rs := RenderingServer
	print("RENDER ", tag, " draws=", rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " prims=", rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " objs=", rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))

func _m_view() -> void:
	var p0: Vector3 = main.hero.position
	# фиксированное время: яркость сравнима между запусками (день 4 осень 12:00 / день 42 лето)
	var summer := OS.get_environment("NAT_SUMMER") == "1"
	if OS.get_environment("NAT_NOSHADOW") == "1":
		main.sun.shadow_enabled = false
	_set_weather(42 if summer else 4, 12.0, 0.0, 0.1, 20.0 if summer else 10.0)
	_put_hero(p0, 0.6, 9.0)
	if OS.get_environment("NAT_FLAT") != "":
		for pn in ["col_dark", "col_mid", "col_light"]:
			for k in ["spruce", "fir", "pine", "cedar", "larch"]:
				main.pv.mats[k].set_shader_parameter(pn, Color(0.5, 0.5, 0.5))
		for k in main.pv.season_mats:
			for m: ShaderMaterial in main.pv.season_mats[k]:
				if m.shader.resource_path.ends_with("foliage.gdshader"):
					for pn in ["col_dark", "col_mid", "col_light"]:
						m.set_shader_parameter(pn, Color(0.5, 0.5, 0.5))
	if OS.get_environment("NAT_AMB") != "":
		main.env.ambient_light_energy = float(OS.get_environment("NAT_AMB"))
	await _shot("ground_a")
	if OS.get_environment("NAT_AMB") != "":
		print("AMB ", main.env.ambient_light_energy, " ", main.env.ambient_light_color, " exp ", main.env.tonemap_exposure, " sun ", main.sun.light_energy, " ", main.sun.rotation_degrees)
	_put_hero(p0 + Vector3(60, 0, 30), 2.2, 11.0)
	await _shot("ground_b")
	_put_hero(p0 + Vector3(-50, 0, 40), 4.0, 11.0, 25.0)
	await _shot("ground_c")
	_put_hero(p0, 0.6, 38.0, 28.0)
	_settle(12.0)
	await _shot("overview_a")

func _m_shots() -> void:
	var p0: Vector3 = main.hero.position
	_put_hero(p0, 0.6, 9.0)
	await _shot("ground_a")
	await _render_stats("ground_a")
	_put_hero(p0 + Vector3(25, 0, 10), 2.2, 11.0)
	await _shot("ground_b")
	# высокий обзор: стыки пород и плотность
	_put_hero(p0, 0.6, 38.0, 28.0)
	await _shot("overview_a")
	await _render_stats("overview_a")
	_put_hero(p0 + Vector3(-90, 0, 60), 1.3, 30.0, 30.0)
	await _shot("overview_b")
	await _render_stats("overview_b")
	_put_hero(p0 + Vector3(120, 0, -70), 4.0, 22.0, 35.0)
	await _shot("overview_c")
	await _render_stats("overview_c")
	# локации
	var done := {}
	for s in main.locations.sites:
		if done.has(s["kind"]):
			continue
		done[s["kind"]] = true
		_put_hero(s["pos"] + Vector3(0, 0, 6), 0.3, 13.0)
		await _shot("site_" + String(s["kind"]))

func _set_weather(day: int, hours: float, snow: float, cloud: float, temp: float) -> void:
	var wt = main.weather
	main.day_count = day
	main.t_hours = hours
	wt.next_change = 1.0e9
	wt.snow = snow
	wt.cloud = cloud
	wt.t_cloud = cloud
	wt.precip = 0.0
	wt.t_precip = 0.0
	wt.fogv = 0.0
	wt.t_fog = 0.0
	wt.wind = 0.2
	wt.t_wind = 0.2
	wt.temp = temp
	wt.ice = 0.0
	wt.step(0.01)
	_settle(hours)

func _settle(t: float) -> void:
	main.t_hours = t
	for i in 40:
		main._update_sky()
	main.weather.apply(main.veg.fade_list, main.pv.fade_list, main.terrain_mat, main.pv.mats["tuft"], main.water_mat)

func _m_seasons() -> void:
	# день 1..12 осень, 13..24 зима, 25..36 весна, 37..48 лето
	var cases := {
		"autumn": [4, 13.0, 0.0, 0.1, 8.0],
		"autumn_late": [10, 13.0, 0.0, 0.3, 3.0],
		"winter": [18, 12.5, 1.0, 0.1, -12.0],
		"spring": [31, 13.0, 0.0, 0.2, 9.0],
		"spring_late": [34, 13.0, 0.0, 0.2, 14.0],
		"summer": [42, 13.0, 0.0, 0.1, 22.0],
	}
	var only := OS.get_environment("NAT_SEASONS").split(",", false)
	var p0: Vector3 = main.hero.position
	for n in cases.keys():
		if not only.is_empty() and not (n in only):
			continue
		var c: Array = cases[n]
		_set_weather(c[0], c[1], c[2], c[3], c[4])
		_put_hero(p0, 0.6, 9.0)
		_settle(c[1])
		await _frames(10)
		_settle(c[1])
		await _shot("season_%s_a" % n)
		_put_hero(p0 + Vector3(25, 0, 10), 2.2, 24.0, 32.0)
		_settle(c[1])
		await _frames(6)
		await _shot("season_%s_b" % n)
		await _render_stats("season_" + n)

func _m_light() -> void:
	var cases := {
		"day": [4, 13.0, 0.0, 0.1, 8.0],
		"dusk": [4, 18.3, 0.0, 0.2, 5.0],
		"overcast": [4, 14.0, 0.0, 0.9, 5.0],
		"summer_day": [42, 13.0, 0.0, 0.1, 22.0],
	}
	var p0: Vector3 = main.hero.position
	for n in cases.keys():
		var c: Array = cases[n]
		_set_weather(c[0], c[1], c[2], c[3], c[4])
		_put_hero(p0 + Vector3(25, 0, 10), 2.2, 14.0, 34.0)
		_settle(c[1])
		await _frames(10)
		_settle(c[1])
		await _shot("light_%s" % n)

func _m_perf() -> void:
	# CPU-время кадра на ходу + число объектов/треугольников (GPU в программном GL не показательно)
	main.joy.value = Vector2(0, -1)
	await _frames(60)
	var sum := 0.0
	var n := 0
	var worst := 0.0
	var last := Time.get_ticks_usec()
	var tris := 0.0
	var draws := 0.0
	for i in 200:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000.0
		last = now
		sum += dt
		worst = maxf(worst, dt)
		n += 1
		tris += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	main.joy.value = Vector2.ZERO
	print("PERF avg_ms=", snappedf(sum / n, 0.1), " worst_ms=", snappedf(worst, 0.1), " avg_tris=", int(tris / n), " avg_draws=", int(draws / n), " objects=", int(Performance.get_monitor(Performance.OBJECT_COUNT)), " nodes=", int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
