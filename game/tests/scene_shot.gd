extends SceneTree
## Снимки игры без телефона (xvfb + программный OpenGL):
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/scene_shot.gd
## SHOT_DIR — куда класть png (по умолчанию /tmp/shots), SHOT_SCENES — список через запятую:
## ground, cabin_out, cabin_in, swamp, rocks. Не входит в обязательный набор проверок CI.

var main: Node3D
var out_dir := "/tmp/shots"

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out_dir = d
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 30:
		await process_frame
	var names := OS.get_environment("SHOT_SCENES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(["ground", "cabin_out", "cabin_in", "swamp", "rocks"])
	for n in names:
		await call("_scene_" + n)
	quit(0)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(6)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("SHOT ", name, " ", img.get_size())

func _put_hero(p: Vector3, yaw: float = 0.0, dist: float = 9.0) -> void:
	p.y = main.ground_at(p.x, p.z)
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist

func _scene_ground() -> void:
	_put_hero(main.hero.position, 0.6, 9.0)
	await _shot("ground_a")
	_put_hero(main.hero.position + Vector3(25, 0, 10), 2.2, 11.0)
	await _shot("ground_b")

func _find_flat(near: Vector3) -> Vector3:
	for r in range(6, 60, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if main.ground_normal(p.x, p.z).y > 0.97 and main.height(p.x, p.z) > main.WATER_Y + 1.0 and not main.blocked(p.x, p.z, 4.5):
				return p
	return near

func _make_cabin() -> Dictionary:
	var p := _find_flat(main.hero.position)
	p.y = main.height(p.x, p.z)
	var s: Dictionary = main.camp.place("cabin", p, 0.0)
	s["stage"] = "done"
	s["prog"] = 1.0
	s["stove_lit"] = true
	main.camp._rebuild(s)
	main.camp._register(s)
	return s

func _scene_cabin_out() -> void:
	var s := _make_cabin()
	var p: Vector3 = s["pos"]
	_put_hero(p + Vector3(0, 0, 6.5), 0.0, 10.0)
	await _shot("cabin_out_front")
	_put_hero(p + Vector3(5, 0, 5), 0.8, 12.0)
	await _shot("cabin_out_side")
	_put_hero(p + Vector3(0, 0, 3.8), 0.0, 6.0)
	await _shot("cabin_out_near")

func _scene_cabin_exit() -> void:
	var s := _make_cabin()
	var cc = main.camp.cabin_ctl
	var GEO = load("res://scripts/build_geo.gd")
	var bad := 0
	for yaw: float in [0.0, 0.9, 2.2, -1.4]:
		s["yaw"] = yaw
		cc.enter(s)
		await _frames(50)
		var have_start := _has_exit(cc)
		# подойти вплотную к двери и проверить ещё раз
		main.hero.position = cc.org + Vector3(0.0, 0.05, GEO.IN_Z - 0.8)
		await _frames(5)
		var have_door := _has_exit(cc)
		# в середине комнаты кнопки быть не должно
		main.hero.position = cc.org + Vector3(0.0, 0.05, -1.0)
		await _frames(5)
		var have_mid := _has_exit(cc)
		main.hero.position = cc.org + Vector3(0.0, 0.05, GEO.IN_Z - 0.8)
		await _frames(5)
		for a: Array in cc.actions():
			if String(a[0]) == "Выйти":
				a[1].call()
		await _frames(40)
		var out_ok: bool = not cc.inside and main.hero.position.y < 100.0
		var ok := have_start and have_door and not have_mid and out_ok
		if not ok:
			bad += 1
		print("CABIN_EXIT yaw=", yaw, " start=", have_start, " door=", have_door, " mid=", have_mid, " left=", out_ok, " ", "OK" if ok else "FAIL")
	print("CABIN_EXIT_TOTAL bad=", bad)
	cc.enter(s)
	await _frames(60)
	main.rig.rotation.y = 0.5
	main.rig.pitch = 55.0
	await _frames(10)
	await _shot("cabin_windows_a")
	main.rig.rotation.y = 3.4
	await _frames(10)
	await _shot("cabin_windows_b")

func _has_exit(cc) -> bool:
	for a: Array in cc.actions():
		if String(a[0]) == "Выйти":
			return true
	return false

func _scene_cabin_in() -> void:
	var s: Dictionary = {}
	for c in main.camp.list:
		if String(c["type"]) == "cabin":
			s = c
	if s.is_empty():
		s = _make_cabin()
	var cc = main.camp.cabin_ctl
	s["furn"] = [{"kind": "bed", "x": -3.0, "z": -2.3, "rot": 0}, {"kind": "table", "x": 2.0, "z": 1.2, "rot": 0}, {"kind": "chest", "x": 3.6, "z": -2.6, "rot": 0}, {"kind": "bench", "x": 3.9, "z": 0.6, "rot": 0}]
	cc.enter(s)
	await _frames(70)
	await _shot("cabin_in_front")
	# камера вращается и наклоняется
	main.rig.rotation.y = 0.9
	main.rig.pitch = 32.0
	await _frames(10)
	await _shot("cabin_in_rot")
	main.rig.rotation.y = 3.14
	main.rig.pitch = 45.0
	await _frames(10)
	await _shot("cabin_in_back")
	# ходьба: на полном отклонении джойстика героя не должно разгонять в бег; сквозь перегородку не пройти
	main.joy.value = Vector2(0, -1)
	var sp := 0.0
	for i in 150:
		await _frames(1)
		sp = maxf(sp, Vector2(main.hero.vel.x, main.hero.vel.z).length())
	main.joy.value = Vector2.ZERO
	var lp: Vector3 = cc._lp(main.hero.position)
	print("CABIN_WALK maxspeed=", sp, " (walk=", main.hero.speed, ") hero_local=", lp, " y_rel=", main.hero.position.y - cc.org.y, " running=", main.hero.running)
	main.rig.rotation.y = 0.0
	main.rig.pitch = 40.0
	await _frames(10)
	await _shot("cabin_in_walk")
	# выход в мир
	cc.leave()
	await _frames(30)
	print("CABIN_LEFT hero_y=", main.hero.position.y, " ground=", main.height(main.hero.position.x, main.hero.position.z), " blockers_ok=", main.blockers.size() > 5)
	await _shot("cabin_after_leave")

func _scene_swamp() -> void:
	if OS.get_environment("SHOT_UNSHADED") != "":
		root.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	var best := Vector3.INF
	var bd := 0.0
	for gx in range(-220, 220, 6):
		for gz in range(-220, 220, 6):
			var dd: float = main.swamp_depth_at(gx, gz)
			if dd > bd and main.height(gx, gz) > main.WATER_Y + 0.2:
				bd = dd
				best = Vector3(gx, 0, gz)
	print("SWAMP best depth=", bd, " at ", best)
	if best == Vector3.INF:
		return
	_put_hero(best, 0.5, 8.0)
	await _shot("swamp_a")
	_put_hero(best + Vector3(30, 0, 0), 2.0, 12.0)
	await _shot("swamp_b")

func _scene_cabin_night() -> void:
	var s: Dictionary = {}
	for c in main.camp.list:
		if String(c["type"]) == "cabin":
			s = c
	if s.is_empty():
		s = _make_cabin()
	s["stove_lit"] = true
	main.t_hours = 22.0
	await _frames(90)
	var p: Vector3 = s["pos"]
	_put_hero(p + Vector3(0, 0, 6.5), 0.0, 10.0)
	await _frames(30)
	await _shot("cabinn_out")
	var cc = main.camp.cabin_ctl
	s["furn"] = [{"kind": "bed", "x": -3.0, "z": -2.3, "rot": 0}, {"kind": "table", "x": 2.0, "z": 1.2, "rot": 0}]
	cc.enter(s)
	await _frames(90)
	main.rig.rotation.y = 0.6
	await _frames(20)
	await _shot("cabinn_in")
	cc.leave()

func _scene_swamp_winter() -> void:
	main.day_count = int(main.weather.DAYS_PER_SEASON * 1.5) + 1
	main.weather.snow = 1.0
	main.weather.temp = -12.0
	main.weather.next_change = 1.0e9
	await _frames(120)
	var best := Vector3.INF
	var bd := 0.0
	for gx in range(-220, 220, 6):
		for gz in range(-220, 220, 6):
			var dd: float = main.swamp_depth_at(gx, gz)
			if dd > bd and main.height(gx, gz) > main.WATER_Y + 0.2:
				bd = dd
				best = Vector3(gx, 0, gz)
	if best == Vector3.INF:
		return
	_put_hero(best, 0.5, 8.0)
	await _frames(60)
	await _shot("swampw_a")
	_put_hero(best + Vector3(-12, 0, 8), 2.4, 12.0)
	await _frames(30)
	await _shot("swampw_b")

func _scene_rocks() -> void:
	var best := Vector3.INF
	var bs := 0
	for gx in range(-200, 200, 10):
		for gz in range(-200, 200, 10):
			var c := 0
			for dx in range(-8, 9, 4):
				for dz in range(-8, 9, 4):
					var n: Vector3 = main.ground_normal(gx + dx, gz + dz)
					if n.y < 0.8:
						c += 1
			if c > bs:
				bs = c
				best = Vector3(gx, 0, gz)
	print("ROCKS best=", bs, " at ", best)
	if best == Vector3.INF:
		return
	_put_hero(best, 1.0, 10.0)
	await _shot("rocks_a")

## Лазание: ищем крутой склон, ставим героя в состояние climb и снимаем подъём и спуск.
func _scene_climb() -> void:
	var best := Vector3.INF
	var bn := 1.0
	for gx in range(-200, 200, 4):
		for gz in range(-200, 200, 4):
			var n: Vector3 = main.ground_normal(gx, gz)
			if n.y < bn and n.y > 0.1 and not main.blocked(gx, gz, 0.3):
				bn = n.y
				best = Vector3(gx, 0, gz)
	print("CLIMB steepest ny=", bn, " at ", best)
	if best == Vector3.INF:
		return
	_put_hero(best, 0.5, 6.0)
	var n2: Vector3 = main.ground_normal(best.x, best.z)
	var up := -Vector3(n2.x, 0, n2.z).normalized()
	main.hero.state = "climb"
	main.stamina = 1.0
	var cam_yaw: float = main.hero.cam_yaw
	# вектор движения в осях героя: поворачиваем обратно на cam_yaw
	var mv := Vector3(up.x, 0, up.z).rotated(Vector3.UP, -cam_yaw)
	main.joy.value = Vector2(mv.x, mv.z)
	await _frames(14)
	await _shot("climb_up")
	print("CLIMB t_up=", main.hero.climb_t, " state=", main.hero.state)
	main.hero.state = "climb"
	main.joy.value = -Vector2(mv.x, mv.z)
	await _frames(14)
	await _shot("climb_down")
	print("CLIMB t_down=", main.hero.climb_t, " state=", main.hero.state)

## Перепись животных рядом со стартом.
## Витрина зверей: каждый вид отдельно, крупным планом, без симуляции.
func _scene_zoo() -> void:
	await _frames(30)
	var kinds: Array = ["hare", "squirrel", "fox", "roe", "deer", "boar", "wolf", "bear", "moose", "lynx", "wolverine", "muskdeer", "capercaillie", "beaver", "tiger"]
	var only := OS.get_environment("ZOO_KINDS")
	if only != "":
		kinds = only.split(",")
	# «студия»: ровный пол высоко над миром, чтобы деревья не закрывали зверей
	var base: Vector3 = main.hero.position + Vector3(0, 150, 0)
	var row := 0
	var group: Array = []
	main.hero.visible = false
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160, 160)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.42, 0.46, 0.34)
	floor_mi.material_override = fm
	floor_mi.position = base - Vector3(0, 0.02, 0)
	main.add_child(floor_mi)
	for k: String in kinds:
		var p := base + Vector3(row * 3.2, 0, 0)
		var a: Node3D = main.animals._spawn(k, p, 1.0, -1)
		main.animals.list.erase(a)
		if OS.get_environment("ZOO_YOUNG") == "1":
			# выводок: мельче и в окраске детёныша (мать не нужна)
			a.scale_k *= 0.5
			a.make_young(null, 0.0)
		if OS.get_environment("ZOO_WINTER") == "1":
			a._build(true)
		a.position.y = base.y
		a.heading = float(OS.get_environment("ZOO_HEAD")) if OS.get_environment("ZOO_HEAD") != "" else PI * 0.8
		a.rotation.y = a.heading
		a.visible = true
		group.append(a)
		row += 1
		if row == int(OS.get_environment("ZOO_ROW") if OS.get_environment("ZOO_ROW") != "" else "5") or k == kinds[-1]:
			var c := base + Vector3((row - 1) * 1.6, 0, 0)
			main.rig.target = null
			main.rig.position = c
			main.rig.rotation.y = 0.0
			main.rig.distance = float(OS.get_environment("ZOO_DIST")) if OS.get_environment("ZOO_DIST") != "" else 7.5
			main.rig.pitch = 22.0
			await _frames(40)
			await _shot("zoo_" + str(group[0].kind) + "_" + str(group[-1].kind))
			for g in group:
				g.queue_free()
			group.clear()
			base += Vector3(0, 0, 14)
			row = 0

func _scene_census() -> void:
	await _frames(120)
	var p: Vector3 = main.hero.position
	var counts := {}
	var near := 0
	for a in main.animals.list:
		if not is_instance_valid(a):
			continue
		var d: float = Vector2(a.position.x - p.x, a.position.z - p.z).length()
		if d < 100.0:
			counts[a.kind] = int(counts.get(a.kind, 0)) + 1
			if d < 50.0:
				near += 1
	print("CENSUS total=", main.animals.list.size(), " within100=", counts, " within50=", near, " chunks=", main.animals.streamed_chunks.size())

## Снимки придуманных локаций (locations.gd).
func _scene_sites() -> void:
	for s in main.locations.sites:
		print("SITE ", s["id"], " ", s["kind"], " at ", s["pos"], " dist_from_start=", int(Vector2(s["pos"].x, s["pos"].z).length()))
	var done := {}
	for s in main.locations.sites:
		if done.has(s["kind"]):
			continue
		done[s["kind"]] = true
		var p: Vector3 = s["pos"] + Vector3(0, 0, 6)
		_put_hero(p, 0.3, 13.0)
		await _shot("site_" + String(s["kind"]))

## Нагрузка CPU: время process/physics за кадр, пока герой идёт через мир (без учёта GPU).
func _scene_perf() -> void:
	await _frames(60)
	var mx := 0.0
	var sum := 0.0
	var n := 0
	var spikes := 0
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0.0
	main.joy.value = Vector2(0, -1)
	for i in 300:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000.0
		last = now
		worst = maxf(worst, dt)
		sum += dt
		n += 1
		if dt > 50.0:
			spikes += 1
	var pt: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	print("PERF frames=", n, " avg_ms=", snappedf(sum / n, 0.1), " worst_ms=", snappedf(worst, 0.1), " spikes>50ms=", spikes, " process_ms_now=", snappedf(pt, 0.1), " animals=", main.animals.list.size(), " objects=", int(Performance.get_monitor(Performance.OBJECT_COUNT)), " nodes=", int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	main.joy.value = Vector2.ZERO

## Чистая стоимость скриптов зверей за кадр (без рендера): вызываем _process напрямую.
func _scene_animcost() -> void:
	await _frames(240)
	var a: Node = main.animals
	print("ANIMCOST chunks_streamed=", a.streamed_chunks.size())
	var tot := 0
	var worst := 0
	var t_grid := Time.get_ticks_usec()
	a._rebuild_grid()
	print("ANIMCOST rebuild_grid_us=", Time.get_ticks_usec() - t_grid)
	var cs: int = 12345
	var t_pop := Time.get_ticks_usec()
	a.populate_stream_chunk(Vector2i(100, 100), cs)
	print("ANIMCOST populate_chunk_us=", Time.get_ticks_usec() - t_pop)
	a.stream_enabled = false
	for i in 200:
		var t := Time.get_ticks_usec()
		a._process(0.033)
		var d := Time.get_ticks_usec() - t
		tot += d
		worst = maxi(worst, d)
	print("ANIMCOST animals=", a.list.size(), " avg_us=", tot / 200, " worst_us=", worst)

## Разбор стоимости тиков зверей по видам и дальности.
func _scene_tickprof() -> void:
	await _frames(240)
	var a: Node = main.animals
	var hp: Vector3 = main.hero.position
	var acc := {}
	for rep in 6:
		for an in a.list:
			var d: float = Vector2(an.position.x - hp.x, an.position.z - hp.z).length()
			var key: String = String(an.kind) + (":far" if d > 70.0 else ":near")
			var t := Time.get_ticks_usec()
			an.tick(maxf(an._sim_tick_interval, 0.1))
			var us := Time.get_ticks_usec() - t
			if not acc.has(key):
				acc[key] = [0, 0, 0]
			acc[key][0] += 1
			acc[key][1] += us
			acc[key][2] = maxi(acc[key][2], us)
	var keys := acc.keys()
	keys.sort_custom(func(x, y): return acc[x][1] > acc[y][1])
	for k in keys:
		print("TICKPROF ", k, " n=", acc[k][0], " avg_us=", acc[k][1] / acc[k][0], " max_us=", acc[k][2], " total_ms=", acc[k][1] / 1000)

## Стоимость think() у далёких и ближних зверей.
func _scene_thinkprof() -> void:
	await _frames(240)
	var a: Node = main.animals
	var hp: Vector3 = main.hero.position
	var tf := 0; var nf := 0; var tn := 0; var nn := 0; var mxf := 0
	for an in a.list:
		if an.dead:
			continue
		var d: float = Vector2(an.position.x - hp.x, an.position.z - hp.z).length()
		var t := Time.get_ticks_usec()
		an.think()
		var us := Time.get_ticks_usec() - t
		if d > 70.0:
			tf += us; nf += 1; mxf = maxi(mxf, us)
		else:
			tn += us; nn += 1
	print("THINK far n=", nf, " avg_us=", tf / maxi(nf, 1), " max_us=", mxf, " | near n=", nn, " avg_us=", tn / maxi(nn, 1))

## Хвойные вблизи: ищем ближайшую группу елей/пихт и снимаем с обычной камеры.
func _scene_trees() -> void:
	await _frames(5)
	print("ENV amb=", main.env.ambient_light_color, " e=", main.env.ambient_light_energy, " sun=", main.sun.light_energy, " sat=", main.env.adjustment_saturation, " con=", main.env.adjustment_contrast, " br=", main.env.adjustment_brightness, " exp=", main.env.tonemap_exposure, " d=", main.day_factor)
	var best := Vector3.INF
	var bc := 0
	for gx in range(-200, 200, 16):
		for gz in range(-200, 200, 16):
			var k := Vector2i(floori(gx / 16.0), floori(gz / 16.0))
			var c := 0
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var kk := Vector2i(k.x + dx, k.y + dz)
					if main.tree_grid.has(kk):
						for t in main.tree_grid[kk]:
							if String(t[3]).begins_with("spruce") or String(t[3]).begins_with("fir"):
								c += 1
			if c > bc:
				bc = c
				best = Vector3(gx, 0, gz)
	print("TREES best=", bc, " at ", best)
	_put_hero(best, 0.7, 11.0)
	await _shot("trees_a")
	_put_hero(best + Vector3(12, 0, 6), 2.4, 14.0)
	await _shot("trees_b")

## Зима: хижина изнутри и снаружи при глубоком снеге.
func _scene_cabin_winter() -> void:
	var s: Dictionary = {}
	for c in main.camp.list:
		if String(c["type"]) == "cabin":
			s = c
	if s.is_empty():
		s = _make_cabin()
	main.day_count = int(main.weather.DAYS_PER_SEASON * 1.5) + 1
	main.weather.snow = 1.0
	main.weather.temp = -12.0
	main.weather.next_change = 1.0e9
	main.weather.precip = 0.6
	main.weather.t_precip = 0.6
	await _frames(120)
	var cc = main.camp.cabin_ctl
	s["furn"] = [{"kind": "bed", "x": -3.0, "z": -2.3, "rot": 0}]
	cc.enter(s)
	await _frames(90)
	await _shot("cabin_winter_in")
	cc.leave()
	var p: Vector3 = s["pos"]
	_put_hero(p + Vector3(0, 0, 6.5), 0.0, 10.0)
	await _shot("cabin_winter_out")

# --- пожар и гроза (wildfire.gd, storm.gd): SHOT_SCENES=fire,fire_night,storm ---
func _fire_setup(hours: float) -> Vector3:
	var fire = main.weather.fire
	main.day_count = 39
	main.t_hours = hours
	main.weather.next_change = 9999.0
	var best := -1
	var bs := 0.0
	for cz in range(8, fire.N - 8):
		for cx in range(8, fire.N - 8):
			var i: int = cz * fire.N + cx
			var s := 0.0
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					s += fire._fuel(i + dz * fire.N + dx)
			if s > bs:
				bs = s
				best = i
	var c: Vector3 = fire.center_of(best)
	fire.force_ignite(c.x, c.z)
	for k in 400:   # 80 c огня
		main.weather.wet = 0.0
		main.weather.precip = 0.0
		fire.advance(0.2 / 75.0)
	return c

func _scene_fire() -> void:
	var c := _fire_setup(14.0)
	_put_hero(Vector3(c.x - 22.0, 0, c.z), -1.57, 12.0)
	main.rig.pitch = 22.0
	await _frames(40)
	await _shot("fire_day")

func _scene_fire_night() -> void:
	var c := _fire_setup(23.0)
	_put_hero(Vector3(c.x - 24.0, 0, c.z), -1.57, 12.0)
	main.rig.pitch = 22.0
	await _frames(40)
	var fx = main.weather.fire.fx
	print("FIREDBG act=", main.weather.fire.act_n, " idle=", fx._idle, " nf=", fx.n_flame, " ns=", fx.n_smoke, " pl=", fx.n_plume, " fl_vis=", fx.flames.visible, " emit=", fx.flames.emitting, " amt=", fx.flames.amount_ratio, " hero=", main.hero.position, " c=", c, " light=", fx.lights[0].visible, " smoke=", main.weather.smoke)
	await _shot("fire_night")
	_put_hero(Vector3(c.x - 110.0, 0, c.z), -1.57, 10.0)
	main.rig.pitch = 12.0
	await _frames(20)
	await _shot("fire_far_night")

func _scene_storm() -> void:
	var w = main.weather
	main.t_hours = 18.5
	w.cloud = 1.0
	w.wind = 2.0
	w.precip = 0.5
	_put_hero(main.hero.position, 0.6, 12.0)
	var st = w.storm
	st._lazy()
	var hp: Vector3 = main.hero.position
	var fwd := Vector3(sin(0.6 + PI), 0, cos(0.6 + PI))
	st.strike(hp + fwd * 60.0, 0)
	await _frames(3)
	await _shot("storm_bolt")

# ---------- позы героя: ходьба, бег, лыжи (ровно, спуск, ёлочка, плуг), присед ----------
func _hold_move(mv: Vector2, n: int) -> void:
	for i in n:
		main.weather.snow = 0.0
		main.feet.snow_m = 0.0
		main.joy.value = mv   # main.gd каждый кадр берёт move_vec из джойстика
		await process_frame

## Режим лыжной позы принудительно (без склона): присед, ёлочка, плуг.
func _ski_mode(m: String) -> void:
	var fx = main.hero.ski_fx
	fx._hold = 100.0
	fx.mode = m
	await _hold_move(Vector2.ZERO, 25)

func _scene_anim() -> void:
	var hero = main.hero
	var flat := _find_flat(hero.position)
	main.inv = {"skis": 1}
	main.skis_on = false
	# вид сбоку: герой идёт вправо от камеры
	_put_hero(flat, 0.0, 5.2)
	main.rig.pitch = 8.0
	hero.cam_yaw = main.rig.rotation.y
	await _hold_move(Vector2(0.45, 0.0), 40)
	await _shot("anim_walk")
	await _hold_move(Vector2(1.0, 0.0), 40)
	await _shot("anim_run")
	main.joy.value = Vector2.ZERO
	await _frames(20)
	main.skis_on = true
	hero.refresh_clothing()
	await _hold_move(Vector2.ZERO, 30)
	await _shot("anim_ski_stand")
	await _hold_move(Vector2(0.55, 0.0), 45)
	await _shot("anim_ski_flat_a")
	await _frames(9)
	await _shot("anim_ski_flat_b")
	main.joy.value = Vector2.ZERO
	hero.position = flat
	await _ski_mode("tuck")
	await _shot("anim_ski_tuck")
	await _ski_mode("herring")
	await _shot("anim_ski_herring")
	await _ski_mode("brake")
	await _shot("anim_ski_brake")
	await _ski_mode("glide")
	await _shot("anim_ski_glide")
	main.skis_on = false
	hero.refresh_clothing()
	hero.crouch = true
	await _hold_move(Vector2(0.4, 0.0), 40)
	await _shot("anim_crouch")
	hero.crouch = false
	main.joy.value = Vector2.ZERO

## Лыжные позы спереди: широкая постановка, ёлочка, плуг, присед.
func _scene_animfront() -> void:
	var hero = main.hero
	var flat := _find_flat(hero.position)
	main.inv = {"skis": 1}
	main.skis_on = true
	hero.refresh_clothing()
	_put_hero(flat, 0.0, 4.6)
	main.rig.pitch = 12.0
	hero.cam_yaw = 0.0
	hero.body.rotation.y = 0.0
	await _hold_move(Vector2.ZERO, 30)
	hero.body.rotation.y = 0.0
	await _shot("front_stand")
	await _ski_mode("herring")
	await _shot("front_herring")
	await _ski_mode("brake")
	await _shot("front_brake")
	await _ski_mode("tuck")
	await _shot("front_tuck")
	main.skis_on = false
	hero.refresh_clothing()
