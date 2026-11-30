extends SceneTree
## Неровные кадры телефона + смена числа «полных» анимаций (тепловой регулятор) на лету.
## Через настоящий планировщик animals.gd (_tick_animals): стая из 18 зверей (в т.ч. бобры) на дистанциях 5..60 м,
## delta по шаблонам: чередование 8/25/16 мс, шум 6..30 мс со всплесками 50 мс, 30 кадр/с с шумом;
## anim_full_n прыгает 3/12/30/6 каждые 1,3 с, зверей несёт через границы зон (MID/NEAR).
## Метрика: скорость ВИДИМОЙ позиции (шаг/кадр) относительно настоящей скорости зверя (1.0 = плавно)
## и отклонение угловой скорости видимого поворота от скользящего среднего.
const AnimalScript = preload("res://scripts/animal.gd")
const AM = preload("res://scripts/animal_model.gd")
const AnimalsScript = preload("res://scripts/animals.gd")

class MockWorld extends Node3D:
	var hero = null
	func ground_at(x: float, z: float) -> float:
		return 0.6 * sin(x * 0.11) + 0.5 * cos(z * 0.09 + x * 0.05)

class Walker extends AnimalScript:
	var t_sim := 0.0
	var turn_t := 0.0
	var tgt_h := 0.0
	var v_true := 0.0
	func _tick_sim(d: float) -> void:
		t_sim += d
		turn_t -= d
		if turn_t <= 0.0:
			turn_t = 2.0
			tgt_h = heading + deg_to_rad(70.0) * (1.0 if int(t_sim / 2.0) % 2 == 0 else -1.0)
		heading = lerp_angle(heading, tgt_h, minf(1.0, d * 7.0))
		speed = move_toward(speed, float(sp["walk"]) * 1.6, 4.0 * d)
		v_true = speed
		position += Vector3(sin(heading), 0.0, cos(heading)) * speed * d
		position.y = main.ground_at(position.x, position.z)
		rotation.y = heading
		if not far and visible and get("ext_anim") != true:
			_animate(d)

func _initialize() -> void:
	call_deferred("run_test")

func _yaw(n: Node3D) -> float:
	var z := n.global_transform.basis.z
	return atan2(z.x, z.z)

func _delta(pat: String, i: int, rg: RandomNumberGenerator) -> float:
	match pat:
		"alt": return [0.008, 0.025, 0.016][i % 3]
		"noise":
			if rg.randf() < 0.04:
				return 0.05
			return rg.randf_range(0.006, 0.030)
		_: return 0.0333 * (1.0 + rg.randf_range(-0.25, 0.25))

func run_one(pat: String, anim_sched: bool, seed_v: int, secs: float, kinds: Array) -> Dictionary:
	var world := MockWorld.new()
	root.add_child(world)
	var mgr: Node3D = AnimalsScript.new()
	world.add_child(mgr)
	mgr.main = world
	var rg := RandomNumberGenerator.new()
	rg.seed = seed_v
	var arr: Array = []
	var hp := Vector3.ZERO
	for k in 18:
		var a := Walker.new()
		world.add_child(a)
		a.kind = kinds[k % kinds.size()]
		a.main = world
		a.mgr = mgr
		a.sp = AM.SPECIES[a.kind]
		a.scale_k = 1.0
		a.rng.seed = seed_v * 31 + k
		a._build(false)
		var ang := rg.randf() * TAU
		var dist := rg.randf_range(5.0, 62.0)
		a.position = Vector3(cos(ang) * dist, 0, sin(ang) * dist)
		a.heading = ang + PI + rg.randf_range(-0.8, 0.8)   # в среднем к игроку: пересекают зоны
		a.tgt_h = a.heading
		a.speed = float(a.sp["walk"])
		a.far = dist > AnimalsScript.NEAR_R
		a.visible = true
		a._t_seen = -1.0
		a.get_parent().remove_child(a)
		mgr.add_child(a)
		arr.append(a)
	mgr.list = arr
	var n_sched := [3, 12, 30, 6]
	var t := 0.0
	var i := 0
	var lastp := {}
	var lasty := {}
	var yrate := {}
	var seen_t := {}
	var worst_step := 0.0
	var worst_stall := 99.0
	var sq_sum := 0.0
	var sq_n := 0
	var worst_yaw_dev := 0.0
	var worst_pop := 0.0
	while t < secs:
		var d := _delta(pat, i, rg)
		t += d
		i += 1
		if anim_sched:
			mgr.anim_full_n = n_sched[int(t / 1.3) % 4]
		if OS.get_environment("DBG") != "" and i % 50 == 0:
			print("t=", t)
		mgr._tick_animals(d, hp)
		for a in arr:
			var ap: AnimationPlayer = a.parts.get("ap")
			if ap != null and ap.active:
				ap.advance(d)
			var id: int = a.get_instance_id()
			var m: Node3D = a.parts["model"] if a.parts.has("model") else a.parts["body"]
			var v := m.global_position
			var yw := _yaw(m)
			if not a.visible or a.far or (a.parts.has("model") and a._pv_dur <= 0.0):
				lastp.erase(id)
				continue
			if not lastp.has(id):
				seen_t[id] = t   # (пере)появился: первые 0,4 с после появления у границы видимости не меряем
			if lastp.has(id) and t > 2.0 and t - float(seen_t[id]) > 0.4:
				var st := Vector2(v.x - lastp[id].x, v.z - lastp[id].z).length()
				var ratio := st / (maxf(a.v_true, 0.01) * d)
				if OS.get_environment("DBG") != "" and a.v_true > 0.3 and (ratio < 0.2 or ratio > 1.5):
					print(" T=", a._pv_t, " vclk=", a._vclock, " dly=", a._pv_delay, " tick_iv=", a._sim_tick_interval, " accs=", a._acc)
					print("t=%.3f d=%.3f ratio=%.2f kind=%s dist=%.1f iv=%.3f delay=%.3f dur=%.2f n=%d" % [t, d, ratio, a.kind, a.position.length(), a._sim_tick_interval, a._pv_delay, a._pv_dur, a._pv_t.size()])
				if a.v_true > 0.3:
					worst_step = maxf(worst_step, ratio)
					worst_stall = minf(worst_stall, ratio)
					sq_sum += (ratio - 1.0) * (ratio - 1.0)
					sq_n += 1
				# курс: шаг за кадр не больше настоящей максимальной угловой скорости зверя (7/с * 70° = 490°/с)
				var dy := absf(rad_to_deg(wrapf(yw - lasty[id], -PI, PI)))
				worst_yaw_dev = maxf(worst_yaw_dev, maxf(0.0, dy - 3.0) / d)
				if OS.get_environment("DBG") != "" and (dy - 3.0) / d > 560.0:
					print("YAW t=%.3f d=%.3f dy=%.1f kind=%s dist=%.1f" % [t, d, dy, a.kind, a.position.length()])
			else:
				yrate.erase(id)
			lastp[id] = v
			lasty[id] = yw
	var res := {"step": worst_step, "stall": worst_stall, "rms": sqrt(sq_sum / maxf(sq_n, 1)), "yawdev": worst_yaw_dev}
	world.queue_free()
	return res

func run_test() -> void:
	var bad := 0
	var tot := 0
	var worst := {"step": 0.0, "stall": 99.0, "rms": 0.0, "yawdev": 0.0}
	var sets := {"звери": ["roe", "wolf", "fox", "boar", "hare"], "бобры": ["beaver"]}
	var seed_v := 100
	for setn: String in sets:
		for pat: String in ["alt", "noise", "30fps"]:
			for sched in [false, true]:
				var line := ""
				for s in 2:
					seed_v += 1
					var r := run_one(pat, sched, seed_v, 6.0, sets[setn])
					tot += 1
					var ok: bool = r["step"] <= 1.6 and r["stall"] >= 0.35 and r["rms"] <= 0.25 and r["yawdev"] <= 560.0
					if not ok:
						bad += 1
						line += " [шаг %.2f стоп %.2f rms %.2f курс-откл %.0f°/с]" % [r["step"], r["stall"], r["rms"], r["yawdev"]]
					for k in worst:
						worst[k] = minf(worst[k], r[k]) if k == "stall" else maxf(worst[k], r[k])
				print("UNEVEN ", setn, " ", pat, " смена_anim_n=", sched, " ", "OK" if line == "" else "FAIL" + line)
	print("ANIMAL_UNEVEN runs=", tot, " bad=", bad, " worst step=%.2f stall=%.2f rms=%.2f yawdev=%.0f" % [worst["step"], worst["stall"], worst["rms"], worst["yawdev"]])
	quit(1 if bad > 0 else 0)
