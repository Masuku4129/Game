extends SceneTree
## Бюджеты графической нагрузки (ловит регресс отрисовки). Работает headless: считает не по счётчикам драйвера, а по сцене —
## какие MultiMesh камера реально рисует (в дальности и в пирамиде камеры), сколько в них треугольников, сколько из них
## действительно в кадре, сколько теневых кастеров, частиц и источников света.
##   godot --headless --script res://tests/gfx_budget_test.gd
## Если запущено с окном (xvfb-run -a godot --rendering-driver opengl3 ...) и GFX_LIVE=1, дополнительно проверяются живые
## счётчики RenderingServer (draw calls / primitives): их бюджеты откалиброваны на программном GL (compat), на телефоне цифры другие.
## Сцены: forest_day, forest_night, winter (снегопад), storm (ливень), cabin_out (изба снаружи, вечер, свет в окнах).
## Бюджеты = замер после оптимизации (docs: отчёт) + запас ~25 %. Если бюджет сознательно растёт — менять здесь и объяснять в коммите.

const BUDGET := {
	# mmi — куски MultiMesh деревьев в кадре (≈ draw calls деревьев), tris — их треугольники в основном проходе,
	# tree_eff — минимальная доля треугольников деревьев, реально попадающих в кадр (защита от крупных кусков MultiMesh),
	# shadow_tris — треугольники теневых кастеров в радиусе теней (0 ночью: у луны теней нет), part_tris — треугольники работающих частиц
	"forest_day": {"mmi": 200, "tris": 520000, "tree_eff": 0.6, "shadow_tris": 1050000, "part_tris": 2000},
	"forest_night": {"mmi": 200, "tris": 520000, "tree_eff": 0.6, "shadow_tris": 0, "part_tris": 2000},
	"winter": {"mmi": 140, "tris": 350000, "tree_eff": 0.6, "shadow_tris": 870000, "part_tris": 90000},
	"storm": {"mmi": 140, "tris": 350000, "tree_eff": 0.6, "shadow_tris": 870000, "part_tris": 10000},
	"cabin_out": {"mmi": 200, "tris": 460000, "tree_eff": 0.6, "shadow_tris": 1160000, "part_tris": 2000},
}
const WORLD_MMI_MAX := 23000        # всего MultiMesh в мире (замер 19,1 тыс.; до разбиения на куски — 7,9 тыс.; ~4 КБ памяти на каждый)
const OMNI_MAX := 8                 # одновременно включённых точечных источников в сцене
const LIVE := {"draws": 1350, "prims": 1750000}   # живые счётчики (GFX_LIVE=1), compat/llvmpipe; до оптимизации: 880..1100 / 2,5..3,6 млн

var main: Node3D
var fails := 0
var _tri_cache := {}

func ok(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		fails += 1
		print("FAIL ", msg)

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string("1012970336")
	sf.close()
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _in_frustum(planes: Array, bb: AABB) -> bool:
	var c := bb.get_center()
	var e := bb.size * 0.5
	for p: Plane in planes:
		var r := e.x * absf(p.normal.x) + e.y * absf(p.normal.y) + e.z * absf(p.normal.z)
		if p.distance_to(c) > r:
			return false
	return true

func _wx(day: int, hours: float, snow: float, cloud: float, temp: float, precip: float, wind: float, fog: float) -> void:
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
	for i in 40:
		main._update_sky()
	wt.apply(main.veg.fade_list, main.pv.fade_list, main.terrain_mat, main.pv.mats["tuft"], main.water_mat)
	wt.update_visual(main.rig.position)
	wt._vis_t = 0.0
	wt.update_visual(main.rig.position)

func _put(p: Vector3, yaw: float, dist: float, pitch: float) -> void:
	p.y = maxf(main.ground_at(p.x, p.z), main.height(p.x, p.z))
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch
	main._update_near(true)

func _find_flat(near: Vector3) -> Vector3:
	for r in range(6, 60, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if main.ground_normal(p.x, p.z).y > 0.97 and main.height(p.x, p.z) > main.WATER_Y + 1.0 and not main.blocked(p.x, p.z, 4.5):
				return p
	return near

func _planes(cam: Camera3D) -> Array:
	var pl := cam.get_frustum()
	if pl.size() == 6:
		return pl
	# headless: у камеры может не быть мира — строим пирамиду сами (нормали наружу, как у Camera3D.get_frustum)
	var vs := root.get_visible_rect().size
	var proj := Projection.create_perspective(cam.fov, vs.x / vs.y, cam.near, cam.far)
	var out: Array = []
	for k in [Projection.PLANE_NEAR, Projection.PLANE_FAR, Projection.PLANE_LEFT, Projection.PLANE_TOP, Projection.PLANE_RIGHT, Projection.PLANE_BOTTOM]:
		out.append(cam.global_transform * proj.get_projection_plane(k))
	return out

func _mesh_tris(mesh: Mesh) -> int:
	if _tri_cache.has(mesh):
		return _tri_cache[mesh]
	var t := 0
	for si in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(si)
		var idx = a[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	_tri_cache[mesh] = t
	return t

## Метрики кадра для текущей камеры. Только данные сценария (tree_grid, узлы, частицы): в headless MultiMesh не хранит
## ни трансформы, ни AABB, поэтому габариты кусков считаем сами, как их считал бы движок.
func measure() -> Dictionary:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var planes := _planes(cam)
	var cp := cam.global_position
	var hp: Vector3 = main.hero.global_position
	var sh_r: float = main.sun.directional_shadow_max_distance + 30.0
	var margin: float = main.CARD_CULL_MARGIN
	# --- дальние куски деревьев (по записям tree_grid) ---
	var chunks := {}   # MultiMesh -> [AABB, число, треугольников на экземпляр, внутри кадра]
	for k in main.tree_grid:
		for rec: Array in main.tree_grid[k]:
			var mm: MultiMesh = rec[0]
			var t: Transform3D = rec[2]
			if t.origin.y < -100.0:
				continue
			var full: Mesh = main.near_mesh[rec[3]]
			var bb: AABB = t * full.get_aabb()
			if not chunks.has(mm):
				chunks[mm] = [bb, 0, _mesh_tris(mm.mesh), 0, []]
			else:
				chunks[mm][0] = (chunks[mm][0] as AABB).merge(bb)
			chunks[mm][1] += 1
			chunks[mm][4].append(t.origin)
	var drawn := 0
	var far_tris := 0
	var tree_tris := 0
	var tree_vis := 0
	var shadow_tris := 0
	var worst_chunk := 0.0
	var mmi_in_view := 0
	for mm in chunks:
		var c: Array = chunks[mm]
		var bb: AABB = (c[0] as AABB).grow(margin)
		var dist := bb.get_center().distance_to(cp) - bb.size.length() * 0.5
		var in_range := dist <= 80.0
		var in_view := in_range and _in_frustum(planes, bb)
		if bb.get_center().distance_to(hp) - bb.size.length() * 0.5 < sh_r:
			shadow_tris += int(c[1]) * int(c[2])
		if not in_view:
			continue
		mmi_in_view += 1
		drawn += int(c[1])
		far_tris += int(c[1]) * int(c[2])
		worst_chunk = maxf(worst_chunk, maxf(bb.size.x, bb.size.z) - 2.0 * margin)
		for o: Vector3 in c[4]:
			var inside := true
			for p: Plane in planes:
				if p.distance_to(o) > 6.0:
					inside = false
					break
			if inside:
				tree_vis += int(c[2])
	tree_tris = far_tris
	var sun_casts: bool = main.sun.visible and main.sun.shadow_enabled and main.sun.light_energy > 0.0
	# --- детальные деревья вокруг камеры: куски _near_slot, габарит — клетка NEAR_CHUNK_M ---
	var near_tris := 0
	var near_in_view := 0
	var cs: float = main.NEAR_CHUNK_M
	for nm: Vector3i in main._near_slot:
		var node: MultiMeshInstance3D = main._near_slot[nm]
		var cx := float(nm.y) * cs
		var cz := float(nm.z) * cs
		var bb := AABB(Vector3(cx, -5.0, cz), Vector3(cs, 40.0, cs)).grow(margin)
		var n: int = node.multimesh.instance_count
		var tr := _mesh_tris(node.multimesh.mesh)
		if bb.get_center().distance_to(hp) - bb.size.length() * 0.5 < sh_r:
			shadow_tris += n * tr
		if _in_frustum(planes, bb):
			near_in_view += 1
			near_tris += n * tr
			tree_tris += n * tr
			tree_vis += n * tr
	# --- MultiMesh-узлы мира ---
	var mmi_total := 0
	var empty := 0
	for ch in main.get_children():
		if ch is MultiMeshInstance3D:
			mmi_total += 1
			if (ch as MultiMeshInstance3D).multimesh.instance_count == 0 and (ch as MultiMeshInstance3D).visible:
				empty += 1
	# --- частицы и свет ---
	if not sun_casts:
		shadow_tris = 0
	var part_tris := 0
	var part_amount := 0
	for p: GPUParticles3D in main.find_children("*", "GPUParticles3D", true, false):
		if p.emitting and p.is_visible_in_tree() and p.draw_pass_1 != null:
			var d: int = int(p.amount * p.amount_ratio)
			part_amount += d
			part_tris += d * _mesh_tris(p.draw_pass_1)
	var omni := 0
	var shadow_lights := 0
	for l: Light3D in main.find_children("*", "Light3D", true, false):
		if l.is_visible_in_tree() and l.light_energy > 0.0:
			if l is OmniLight3D or l is SpotLight3D:
				omni += 1
			if l.shadow_enabled:
				shadow_lights += 1
	return {"mmi": mmi_in_view + near_in_view, "tris": tree_tris, "far_tris": far_tris, "near_tris": near_tris, "tree_eff": float(tree_vis) / maxf(tree_tris, 1.0),
		"shadow_tris": shadow_tris, "part_tris": part_tris, "part_n": part_amount, "omni": omni, "shadow_lights": shadow_lights, "mmi_total": mmi_total,
		"empty": empty, "chunk_m": worst_chunk}

func check(tag: String) -> void:
	await _frames(20)
	var m := measure()
	var b: Dictionary = BUDGET[tag]
	print("GFX_BUDGET ", tag, " ", m)
	ok(m["mmi"] <= b["mmi"], "%s: MultiMesh в кадре %d <= %d" % [tag, m["mmi"], b["mmi"]])
	ok(m["tris"] <= b["tris"], "%s: треугольники растительности в кадре %d <= %d" % [tag, m["tris"], b["tris"]])
	ok(m["tree_eff"] >= b["tree_eff"], "%s: доля деревьев в кадре среди нарисованных %.2f >= %.2f" % [tag, m["tree_eff"], b["tree_eff"]])
	ok(m["shadow_tris"] <= b["shadow_tris"], "%s: треугольники теневых кастеров %d <= %d" % [tag, m["shadow_tris"], b["shadow_tris"]])
	ok(m["part_tris"] <= b["part_tris"], "%s: треугольники частиц %d <= %d" % [tag, m["part_tris"], b["part_tris"]])
	ok(m["omni"] <= OMNI_MAX, "%s: точечных источников %d <= %d" % [tag, m["omni"], OMNI_MAX])
	ok(m["shadow_lights"] <= 1, "%s: источников с тенью %d <= 1 (только солнце)" % [tag, m["shadow_lights"]])
	ok(m["chunk_m"] <= 40.0, "%s: куски деревьев не крупнее 40 м (%.0f)" % [tag, m["chunk_m"]])
	ok(m["empty"] == 0, "%s: нет пустых видимых MultiMesh (%d)" % [tag, m["empty"]])
	if OS.get_environment("GFX_LIVE") == "1" and DisplayServer.get_name() != "headless":
		await _frames(6)
		var rs := RenderingServer
		var dr: int = rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var pr: int = rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		print("GFX_LIVE ", tag, " draws=", dr, " prims=", pr)
		ok(dr <= LIVE["draws"], "%s: draw calls %d <= %d (живой замер)" % [tag, dr, LIVE["draws"]])
		ok(pr <= LIVE["prims"], "%s: primitives %d <= %d (живой замер)" % [tag, pr, LIVE["prims"]])

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 9000:
		await process_frame
		w += 1
	ok(main.boot_done, "мир загружен")
	await _frames(30)
	var home: Vector3 = main.hero.position

	# --- статические проверки настройки рендера и шейдеров ---
	var env: Environment = main.env
	ok(not env.ssao_enabled and not env.ssr_enabled and not env.sdfgi_enabled and not env.volumetric_fog_enabled, "SSAO/SSR/SDFGI/объёмный туман выключены")
	ok(main.sun.shadow_enabled and main.sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL, "тень солнца: один каскад (ORTHOGONAL)")
	ok(not main.moon.shadow_enabled, "луна без теней")
	var sky: Sky = env.sky
	ok(sky != null and sky.process_mode == Sky.PROCESS_MODE_REALTIME, "небо: радианс пересчитывается только при смене параметров, не каждый кадр")
	var sky_src := ""
	for ln in FileAccess.get_file_as_string("res://shaders/sky.gdshader").split("\n"):
		sky_src += ln.split("//")[0] + "\n"   # без комментариев: в них слово встречается
	var time_re := RegEx.new()
	time_re.compile("\\bTIME\\b")
	ok(time_re.search(sky_src) == null, "sky.gdshader не использует TIME (иначе радианс неба пересчитывается каждый кадр)")
	var lc := FileAccess.get_file_as_string("res://shaders/paint/leafcard.gdshader")
	ok(lc.contains("if (b.a < 0.5 ||"), "leafcard: ранний discard по альфе до расчёта цвета")
	var gc := FileAccess.get_file_as_string("res://shaders/paint/grasscard.gdshader")
	ok(gc.contains("if (s.a < 0.5 ||"), "grasscard: ранний discard по альфе до расчёта цвета")
	var gr := FileAccess.get_file_as_string("res://shaders/paint/ground.gdshader")
	ok(gr.contains("if (kg > 0.0) {") and gr.contains("if (kb > 0.0) {"), "ground: болото и гарь считаются только там, где они есть")
	var wt := FileAccess.get_file_as_string("res://shaders/paint/water.gdshader")
	ok(wt.contains("dams_t[0].z + dams_t[1].z"), "water: меандр реки не считается без плотин")
	ok(main.weather.rain.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and main.weather.flakes.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "осадки не отбрасывают тень")
	for p: GPUParticles3D in main.find_children("*", "GPUParticles3D", true, false):
		ok(p.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "частицы %s не отбрасывают тень" % p.name)
	var mm_total := 0
	for ch in main.get_children():
		if ch is MultiMeshInstance3D:
			mm_total += 1
	print("GFX_BUDGET world_mmi=", mm_total)
	ok(mm_total <= WORLD_MMI_MAX, "MultiMesh в мире %d <= %d" % [mm_total, WORLD_MMI_MAX])
	# разбиение на куски ничего не теряет: пустых MultiMesh нет, все деревья на месте (раньше PackedArray в словаре терял группы)
	var recs := 0
	var mms := {}
	for k in main.tree_grid:
		for rec: Array in main.tree_grid[k]:
			recs += 1
			mms[rec[0]] = true
	var inst := 0
	for mmr: MultiMesh in mms:
		inst += mmr.instance_count
	print("GFX_BUDGET tree_records=", recs, " tree_multimesh=", mms.size(), " instances=", inst)
	ok(recs >= 5500 and inst == recs, "все деревья в кусках MultiMesh: записей %d, экземпляров %d" % [recs, inst])

	# --- сцены ---
	main._update_sky()
	_wx(4, 12.0, 0.0, 0.1, 10.0, 0.0, 0.2, 0.0)
	_put(home, 0.6, 9.0, 40.0)
	await check("forest_day")
	_wx(4, 23.5, 0.0, 0.1, 6.0, 0.0, 0.2, 0.0)
	_put(home, 0.6, 9.0, 40.0)
	await check("forest_night")
	_wx(18, 12.5, 1.0, 0.7, -12.0, 0.7, 0.6, 0.0)
	_put(home + Vector3(25, 0, 10), 2.2, 11.0, 40.0)
	await check("winter")
	_wx(39, 15.0, 0.0, 1.0, 18.0, 1.0, 2.0, 0.25)
	_put(home + Vector3(25, 0, 10), 2.2, 11.0, 40.0)
	await check("storm")
	# изба снаружи
	var p := _find_flat(home)
	p.y = main.height(p.x, p.z)
	var s: Dictionary = main.camp.place("cabin", p, 0.0)
	s["stage"] = "done"
	s["prog"] = 1.0
	s["stove_lit"] = true
	main.camp._rebuild(s)
	main.camp._register(s)
	_wx(4, 20.5, 0.0, 0.3, 4.0, 0.0, 0.2, 0.0)
	_put(p + Vector3(5, 0, 5), 0.8, 12.0, 40.0)
	await check("cabin_out")
	print("GFX_BUDGET_TEST ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
