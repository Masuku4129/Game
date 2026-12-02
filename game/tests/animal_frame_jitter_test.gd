extends SceneTree
## Реальный игровой цикл зверей на разных частотах кадров (30/60/120, неравномерный delta ±30 %):
## через настоящий планировщик animals.gd (_tick_animals), на дистанциях 5/25/60 м, во всех режимах.
## Замеряется ВИДИМОЕ: позиция модели, курс, высота, поза костей (застой анимации).
## Критерии: шаг позиции за кадр <= 1.5x ожидаемого (v*delta), стоп-кадры (<0.4x) отсутствуют,
## курс <= 25 град/кадр, ступеньки высоты <= 4 см, поза костей меняется в каждом кадре.
const AnimalScript = preload("res://scripts/animal.gd")
const AM = preload("res://scripts/animal_model.gd")
const AnimalsScript = preload("res://scripts/animals.gd")

class MockWorld extends Node3D:
	var hero = null
	func ground_at(x: float, z: float) -> float:
		return 0.6 * sin(x * 0.11) + 0.5 * cos(z * 0.09 + x * 0.05)

class Walker extends AnimalScript:
	var mode := "walk"
	var t_sim := 0.0
	var turn_t := 0.0
	var tgt_h := 0.0
	var v_true := 0.0
	func _target_speed() -> float:
		var w: float = sp["walk"]
		var r: float = sp["run"]
		match mode:
			"walk": return w
			"trot": return w * 1.9
			"gallop": return r * 0.9
			_:
				var ph := fposmod(t_sim, 10.0) / 10.0   # walk -> run -> walk
				return lerpf(w, r * 0.9, 0.5 - 0.5 * cos(ph * TAU))
	func _tick_sim(d: float) -> void:
		t_sim += d
		turn_t -= d
		if turn_t <= 0.0:
			turn_t = 2.0
			tgt_h = heading + deg_to_rad(70.0) * (1.0 if int(t_sim / 2.0) % 2 == 0 else -1.0)
		heading = lerp_angle(heading, tgt_h, minf(1.0, d * 7.0))
		speed = move_toward(speed, _target_speed(), 4.0 * d)
		v_true = speed
		position += Vector3(sin(heading), 0.0, cos(heading)) * speed * d
		position.y = main.ground_at(position.x, position.z)
		rotation.y = heading
		if not far and visible and get("ext_anim") != true:
			_animate(d)

func _initialize() -> void:
	call_deferred("run_test")

func _sig(a: Node3D) -> float:
	var sk: Skeleton3D = null
	if a.parts.has("skel"):
		sk = a.parts["skel"]
	else:
		var f := a.find_children("*", "Skeleton3D", true, false)
		if not f.is_empty():
			sk = f[0]
	if sk == null:
		return 0.0
	var s := 0.0
	for i in sk.get_bone_count():
		s += sk.get_bone_global_pose(i).origin.dot(Vector3(1.0, 1.7, 2.3)) + sk.get_bone_pose(i).basis.get_euler().dot(Vector3(0.3, 0.5, 0.7))
	return s

func _yaw(n: Node3D) -> float:
	var z := n.global_transform.basis.z
	return atan2(z.x, z.z)

func run_one(kind: String, mode: String, fps: float, dist: float, seed_v: int, secs: float) -> Dictionary:
	var world := MockWorld.new()
	root.add_child(world)
	var mgr: Node3D = AnimalsScript.new()
	world.add_child(mgr)
	var a := Walker.new()
	world.add_child(a)
	a.kind = kind
	a.main = world
	a.mgr = mgr
	a.sp = AM.SPECIES[kind]
	a.scale_k = 1.0
	a.rng.seed = seed_v
	a._build(false)
	a.mode = mode
	a.position = Vector3(0, 0, 0)
	a.heading = 0.3
	a.tgt_h = 0.3
	a.speed = float(a.sp["walk"])
	a.far = dist > AnimalsScript.NEAR_R
	a.visible = true
	a.get_parent().remove_child(a)
	mgr.add_child(a)
	mgr.main = world
	mgr.list = [a]
	var rg := RandomNumberGenerator.new()
	rg.seed = seed_v * 7 + 1
	var base := 1.0 / fps
	var hp := a.position + Vector3(dist, 0, 0)
	var n := int(secs * fps)
	var last_v := Vector3.ZERO
	var last_yaw := 0.0
	var last_sig := 0.0
	var worst_step := 0.0
	var worst_stall := 99.0
	var worst_yaw := 0.0
	var worst_h := 0.0
	var stale := 0
	var moving_frames := 0
	var sig_ratio := 0.0
	var step_sum := 0.0
	var step_n := 0
	var prev_dsig := 0.0
	var jerk_max := 0.0
	var ap: AnimationPlayer = a.parts.get("ap")
	for i in n:
		var d := base * (1.0 + rg.randf_range(-0.3, 0.3))
		hp = a.position + Vector3(dist, 0, 0)
		mgr._tick_animals(d, hp)
		if ap != null and ap.active:
			ap.advance(d)
		var m: Node3D = a.parts["model"]
		var v := m.global_position
		var yw := _yaw(m)
		var sg := _sig(a)
		if not a.visible or a.far:
			last_v = v
			last_yaw = yw
			last_sig = sg
			continue
		if i > fps * 1.5:
			var st := Vector2(v.x - last_v.x, v.z - last_v.z).length()
			var sp_ref: float = maxf(a.v_true, 0.01)
			var ratio := st / (sp_ref * d)
			if OS.get_environment("DBG") != "" and ratio > 1.5:
				print("  DBG i=", i, " ratio=", snapped(ratio, 0.01), " iv=", a._sim_tick_interval, " delay=", snapped(a._pv_delay, 0.001), " pint=", snapped(a._pv_int, 0.001), " buf=", a._pv_t.map(func(x): return snapped(x - a._vclock, 0.001)), " d=", snapped(d, 0.001))
			if a.visible and not a.far:
				worst_step = maxf(worst_step, ratio)
				worst_stall = minf(worst_stall, ratio)
				step_sum += ratio
				step_n += 1
			var dyaw := absf(wrapf(yw - last_yaw, -PI, PI))
			worst_yaw = maxf(worst_yaw, dyaw)
			var gy := world.ground_at(v.x, v.z) - world.ground_at(last_v.x, last_v.z)
			worst_h = maxf(worst_h, absf((v.y - last_v.y) - gy))
			if a.visible and not a.far and a.v_true > 0.3:
				moving_frames += 1
				var ds := absf(sg - last_sig)
				if ds < 1.0e-6:
					stale += 1
				jerk_max = maxf(jerk_max, absf(ds - prev_dsig))
				prev_dsig = ds
		last_v = v
		last_yaw = yw
		last_sig = sg
	var res := {"step": worst_step, "stall": worst_stall, "yaw": rad_to_deg(worst_yaw), "h": worst_h * 100.0,
		"stale": 100.0 * float(stale) / maxf(moving_frames, 1), "mean": step_sum / maxf(step_n, 1)}
	world.queue_free()
	return res

func run_test() -> void:
	if OS.get_environment("ONE") != "":
		var q := OS.get_environment("ONE").split(",")
		for sd in range(int(q[4]), int(q[5])):
			var rr := run_one(q[0], q[1], float(q[2]), float(q[3]), sd, 7.0)
			if rr["step"] > 1.4 or rr["stall"] < 0.4:
				print("seed ", sd, " ", rr)
		quit(0)
		return
	var kinds := ["roe", "deer", "wolf", "fox", "hare", "boar", "tiger", "moose", "wolverine", "capercaillie"]
	var modes := ["walk", "trot", "gallop", "switch"]
	var quick := OS.get_environment("FULL") == ""
	if quick:
		kinds = ["roe", "wolf", "hare", "boar", "capercaillie"]
		modes = ["walk", "switch"]
	var bad := 0
	var tot := 0
	var worst := {"step": 0.0, "stall": 99.0, "yaw": 0.0, "h": 0.0, "stale": 0.0}
	var seed_v := 1
	for kind: String in kinds:
		for mode: String in modes:
			var line := ""
			for fps: float in [30.0, 60.0, 120.0]:
				for dist: float in [5.0, 25.0, 60.0]:
					seed_v += 1
					var r := run_one(kind, mode, fps, dist, seed_v, 7.0 if not quick else 5.0)
					tot += 1
					var ok: bool = r["step"] <= 1.5 and r["stall"] >= 0.4 and r["yaw"] <= 25.0 and r["h"] <= 4.0 and (r["stale"] <= 5.0 or dist > 40.0)
					if not ok:
						bad += 1
						line += " [%d/%dм: шаг %.2f стоп %.2f курс %.1f выс %.1fсм застой %.0f%%]" % [int(fps), int(dist), r["step"], r["stall"], r["yaw"], r["h"], r["stale"]]
					worst["step"] = maxf(worst["step"], r["step"])
					worst["stall"] = minf(worst["stall"], r["stall"])
					worst["yaw"] = maxf(worst["yaw"], r["yaw"])
					worst["h"] = maxf(worst["h"], r["h"])
					worst["stale"] = maxf(worst["stale"], r["stale"])
			print("JITTER ", kind, " ", mode, " ", "OK" if line == "" else "FAIL" + line)
	print("ANIMAL_FRAME_JITTER runs=", tot, " bad=", bad, " worst step=%.2f stall=%.2f yaw=%.1f h=%.1fсм stale=%.0f%%" % [worst["step"], worst["stall"], worst["yaw"], worst["h"], worst["stale"]])
	quit(1 if bad > 0 else 0)
