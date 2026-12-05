extends SceneTree
## Анимация героя: лыжная походка (hero_ski.gd) и выбор походки/переходы (hero_anim.gd).
## Часть 1 — чистая логика без рендера: режимы лыж и гистерезис, плавные веса, параметры поз (широкая
## постановка, «ёлочка», присед, плуг), наклон по уклону, частота шага «скользящая, не бег»; шаг↔бег без
## мигания и без скольжения стоп; время переходов между клипами.
## Часть 2 — на живом герое: модификатор и палки есть, поза на скелете (ноги шире, присед ниже, носки наружу
## в «ёлочке»), вход и выход из лыж без скачка стоп, состояния сидя/лазание/плот лыжную анимацию отключают.
##   godot --headless --path . --script res://tests/ski_anim_test.gd
const HSKI = preload("res://scripts/hero_ski.gd")
const HA = preload("res://scripts/hero_anim.gd")
var fails := 0
var checks := 0
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _c(ok: bool, m: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _run() -> void:
	_t_pick()
	_t_hysteresis()
	_t_weights()
	_t_params()
	_t_stride()
	_t_gait()
	_t_blend()
	await _t_live()
	print("ski_anim_test: проверок ", checks, ", провалов ", fails)
	quit(1 if fails > 0 else 0)

func _t_pick() -> void:
	_c(HSKI.pick(0.0, 0.0, 0.0, "stand") == "stand", "стоит")
	_c(HSKI.pick(1.5, 0.0, 0.8, "stand") == "kick", "ровное с нажатием: скользящий шаг")
	_c(HSKI.pick(5.0, 0.0, 1.0, "kick") == "kick", "на скорости по ровному — всё ещё шаг, не бег")
	_c(HSKI.pick(1.0, 0.35, 0.8, "kick") == "herring", "в горку: ёлочка")
	_c(HSKI.pick(3.5, -0.35, 0.9, "kick") == "tuck", "быстро под уклон: присед")
	_c(HSKI.pick(1.0, -0.35, 0.9, "kick") == "kick", "под уклон, но медленно: шаг")
	_c(HSKI.pick(4.0, 0.0, 0.0, "kick") == "brake", "отпустил на скорости: плуг")
	_c(HSKI.pick(1.6, -0.3, 0.0, "tuck") == "brake", "отпустил на спуске: плуг")
	_c(HSKI.pick(1.5, 0.0, 0.0, "kick") == "glide", "отпустил на ходу: накат")
	_c(HSKI.pick(0.1, 0.0, 0.0, "glide") == "stand", "остановился: стоит")
	_c(HSKI.pick(0.05, 0.5, 0.9, "stand") == "herring", "в крутую горку с места: ёлочка")
	for m: String in HSKI.MODES:
		_c(HSKI.P.has(m), "параметры режима " + m)

func _t_hysteresis() -> void:
	# уклон дрожит у порога: режим не мигает
	var mode := "kick"
	var sw := 0
	var hold := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 600:
		var inc := 0.22 + rng.randf_range(-0.04, 0.04)
		hold = maxf(0.0, hold - 1.0 / 60.0)
		var want := HSKI.pick(1.4, inc, 0.8, mode)
		if want != mode and hold <= 0.0:
			mode = want
			hold = HSKI.HOLD
			sw += 1
	_c(sw <= 4, "у порога «ёлочки» режим не мигает (%d смен за 10 с)" % sw)
	# вход строже выхода
	_c(HSKI.pick(1.0, 0.15, 0.8, "kick") == "kick" and HSKI.pick(1.0, 0.15, 0.8, "herring") == "herring", "ёлочка: вход 0,22, выход 0,12")
	_c(HSKI.pick(2.0, -0.15, 0.8, "kick") == "kick" and HSKI.pick(2.0, -0.15, 0.8, "tuck") == "tuck", "присед: вход строже выхода")
	# разгон, спуск, отпустил, остановка
	var seq: Array = [[0.0, 0.0, 0.0], [1.0, 0.0, 0.8], [2.8, 0.0, 1.0], [3.0, -0.4, 1.0], [4.2, -0.4, 1.0], [4.0, -0.4, 0.0], [2.0, 0.0, 0.0], [0.3, 0.0, 0.0]]
	var out := []
	var m2 := "stand"
	for s: Array in seq:
		m2 = HSKI.pick(s[0], s[1], s[2], m2)
		out.append(m2)
	_c(out == ["stand", "kick", "kick", "tuck", "tuck", "brake", "glide", "stand"], "цепочка режимов: " + str(out))

func _t_weights() -> void:
	var w := HSKI.new_weights()
	var sum0 := 0.0
	for m: String in HSKI.MODES:
		sum0 += float(w[m])
	_c(absf(sum0 - 1.0) < 1e-6, "веса: сумма 1")
	var prev := w.duplicate()
	var max_step := 0.0
	for i in 120:
		HSKI.step_weights(w, "tuck", 1.0 / 60.0)
		var s := 0.0
		for m: String in HSKI.MODES:
			s += float(w[m])
			max_step = maxf(max_step, absf(float(w[m]) - float(prev[m])))
		_c(absf(s - 1.0) < 1e-5, "веса: сумма 1 на шаге")
		prev = w.duplicate()
	_c(float(w["tuck"]) > 0.99 and float(w["stand"]) < 0.01, "веса сошлись к режиму")
	_c(max_step < 0.12, "веса меняются плавно: шаг %.3f за кадр" % max_step)
	# на 2 кадрах (дёрганый кадр 0.5 с) не перескакивают в 1
	var w2 := HSKI.new_weights()
	HSKI.step_weights(w2, "brake", 0.5)
	_c(float(w2["brake"]) <= 1.0 and float(w2["brake"]) > 0.5, "долгий кадр не ломает веса")
	# смешанные параметры между режимами — между крайними
	var wm := HSKI.new_weights()
	for m: String in HSKI.MODES:
		wm[m] = 0.0
	wm["kick"] = 0.5
	wm["tuck"] = 0.5
	var d := HSKI.mix(wm, "drop")
	_c(absf(d - (HSKI.P["kick"]["drop"] + HSKI.P["tuck"]["drop"]) * 0.5) < 1e-6, "смесь параметров — среднее")

func _t_params() -> void:
	var P: Dictionary = HSKI.P
	_c(float(P["herring"]["stance"]) > float(P["kick"]["stance"]) + 0.1, "в ёлочке ноги шире, чем в шаге")
	_c(float(P["brake"]["stance"]) > float(P["stand"]["stance"]) + 0.08, "в плуге ноги шире, чем стоя")
	_c(float(P["stand"]["stance"]) >= 0.17, "широкая постановка стоя")
	_c(float(P["herring"]["yaw"]) > 0.3, "ёлочка: носки наружу")
	_c(float(P["brake"]["yaw"]) < -0.1, "плуг: носки внутрь")
	_c(float(P["tuck"]["drop"]) > float(P["kick"]["drop"]) * 2.0, "присед на спуске глубже, чем в шаге")
	_c(float(P["tuck"]["lean"]) > 0.6 and float(P["kick"]["lean"]) < 0.35, "корпус: спуск круто вперёд, шаг умеренно")
	_c(float(P["kick"]["amp"]) > 0.2 and float(P["glide"]["amp"]) < 0.06, "шаг скользит, накат почти не двигает ногами")
	# доски в ёлочке не пересекаются: расстояние между хвостами ≥ ширины доски
	var st := float(P["herring"]["stance"])
	var yaw := float(P["herring"]["yaw"])
	_c(2.0 * st - 2.0 * 0.53 * sin(yaw) > 0.085, "ёлочка: хвосты досок не перекрываются")
	# в плуге носы не перекрещиваются
	var st2 := float(P["brake"]["stance"])
	var yw2 := absf(float(P["brake"]["yaw"]))
	_c(2.0 * st2 - 2.0 * 0.97 * sin(yw2) > 0.0, "плуг: носы досок не перекрещиваются")
	for m: String in HSKI.MODES:
		var p: Dictionary = P[m]
		_c(float(p["drop"]) <= 0.32 and float(p["lean"]) <= 0.85 and float(p["stance"]) <= 0.35, "режим %s в пределах досягаемости ИК" % m)
		_c((p["pd"] as Vector3).y < 0.0, "палка смотрит вниз: " + m)
	# уклон и наклон
	_c(HSKI.pitch_for(0.5) < 0.0 and HSKI.pitch_for(-0.5) > 0.0, "наклон модели: в горку нос вверх, под горку вниз")
	_c(absf(HSKI.pitch_for(5.0)) <= 0.55 and HSKI.pitch_for(0.0) == 0.0, "наклон ограничен")
	var n := Vector3(0.3, 0.95, 0.0).normalized()    # склон падает в +X
	_c(HSKI.incline_of(n, PI * 0.5) < -0.2, "курс на +X (вниз): уклон отрицательный")
	_c(HSKI.incline_of(n, -PI * 0.5) > 0.2, "курс на −X (вверх): уклон положительный")
	_c(HSKI.incline_of(Vector3.UP, 1.0) == 0.0, "ровно: нулевой уклон")

func _t_stride() -> void:
	var last := 0.0
	for i in 12:
		var f := HSKI.stride_freq(float(i) * 0.6)
		_c(f >= last - 1e-6, "частота шага не убывает")
		last = f
	_c(HSKI.stride_freq(7.0) <= 1.3 + 1e-6 and HSKI.stride_freq(0.0) >= 0.5, "частота в пределах: скольжение, не бег (бегу ~2,5 циклов/с)")
	_c(HSKI.stride_amp(0.0) >= 0.13 and HSKI.stride_amp(9.0) <= 0.31, "размах шага ограничен")
	# за цикл тело проходит: при 1,8 м/с шаг ≈ 2,8 м, при 3 м/с ≈ 3,8: длиннее скольжения, чем у ходьбы
	var cyc: float = 3.0 / HSKI.stride_freq(3.0)
	_c(cyc > 2.2, "один цикл скольжения длиннее обычных шагов (%.1f м)" % cyc)

func _t_gait() -> void:
	# гистерезис шаг/бег: дрожащая скорость у порога
	var g := "walk"
	var sw := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 600:
		var v := 2.15 + rng.randf_range(-0.14, 0.14)
		var ng := HA.gait(g, v)
		if ng != g:
			sw += 1
		g = ng
	_c(sw <= 2, "шаг↔бег не мигает у порога (%d смен)" % sw)
	_c(HA.gait("idle", 0.1) == "idle" and HA.gait("idle", 0.3) == "walk" and HA.gait("walk", 0.15) == "walk" and HA.gait("walk", 0.1) == "idle", "стоп↔шаг с гистерезисом")
	_c(HA.gait("walk", 2.4) == "jog" and HA.gait("jog", 2.1) == "jog" and HA.gait("jog", 1.9) == "walk", "шаг↔бег: вход 2,3 / выход 2,0")
	_c(HA.gait("jog", 5.2) == "sprint" and HA.gait("sprint", 4.7) == "sprint" and HA.gait("sprint", 4.3) == "jog", "бег↔спринт: вход 5,0 / выход 4,5")
	# стопы не скользят: скорость земли клипа ≈ скорости тела
	var worst := 0.0
	var vw := 0.3
	while vw <= 6.5:
		var gg := "idle"
		# выбираем «установившуюся» походку: идём вверх по скорости
		var v0 := 0.0
		while v0 <= vw:
			gg = HA.gait(gg, v0)
			v0 += 0.05
		var gs := HA.ground_speed(gg, vw)
		var rel := absf(gs - vw) / vw
		if gg != "idle":
			worst = maxf(worst, rel)
		vw += 0.1
	_c(worst < 0.12, "скольжение стоп по земле ≤ 12 %% на всех скоростях (худшее %.0f %%)" % (worst * 100.0))
	# и на спуске: бег с 2,0 вниз — то же
	var worst2 := 0.0
	var v2 := 6.5
	var g2 := "jog"
	while v2 >= 0.3:
		g2 = HA.gait(g2, v2)
		if g2 != "idle":
			worst2 = maxf(worst2, absf(HA.ground_speed(g2, v2) - v2) / v2)
		v2 -= 0.05
	_c(worst2 < 0.25, "торможение с бега: скольжение стоп ≤ 25 %% (худшее %.0f %%)" % (worst2 * 100.0))
	# масштаб времени — в разумных пределах (нет «ступора» и «пулемёта»)
	_c(HA.scale_for("walk", 0.25) >= 0.22 and HA.scale_for("walk", 9.0) <= 2.5 and HA.scale_for("jog", 9.0) <= 1.7 and HA.scale_for("sprint", 12.0) <= 1.3, "масштаб клипов ограничен")
	# на предельной скорости героя (6,5 м/с) ноги не быстрее, чем у спринта
	_c(HA.scale_for("sprint", 6.5) < 1.1, "6,5 м/с: спринт в своём темпе (%.2f×)" % HA.scale_for("sprint", 6.5))

func _t_blend() -> void:
	_c(HA.blend_time("", "Idle") == 0.0 and HA.blend_time("Walk", "Walk") == 0.0, "нечего смешивать — 0")
	for a in ["Idle", "Walk", "Jog_Fwd", "Crouch_Idle", "Crouch_Fwd", "Sitting_Idle", "ClimbUp_1m", "Jump", "Swim_Fwd", "Swim_Idle"]:
		for b in ["Idle", "Walk", "Jog_Fwd", "Crouch_Idle", "Crouch_Fwd", "Sitting_Idle", "ClimbUp_1m", "Jump", "Swim_Fwd", "Death01"]:
			if a != b:
				var t := HA.blend_time(a, b)
				_c(t >= 0.12 and t <= 0.5, "переход %s→%s: %.2f с" % [a, b, t])
	_c(HA.blend_time("Walk", "Jog_Fwd") >= 0.25, "шаг→бег мягко")
	_c(HA.blend_time("Idle", "Sitting_Idle") >= 0.4 and HA.blend_time("Sitting_Idle", "Idle") >= 0.4, "сесть/встать плавно")
	_c(HA.keeps_phase("Jog_Fwd", "Sprint") and HA.blend_time("Jog_Fwd", "Sprint") >= 0.25, "бег↔спринт мягко и с переносом фазы")
	_c(HA.keeps_phase("Walk", "Jog_Fwd") and HA.keeps_phase("Jog_Fwd", "Walk") and not HA.keeps_phase("Idle", "Walk") and not HA.keeps_phase("Walk", "Walk"), "фаза шага переносится только между походками")

# ---------- живой герой ----------

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _snow() -> void:
	main.weather.snow = 1.0
	main.feet.snow_m = 0.85

func _gp(bone: String) -> Vector3:
	## Позиция кости после модификаторов: скелет откатывает позу после них, поэтому лыжная поза берётся из снимка.
	var fx = main.hero.ski_fx
	if fx.on_w > 0.01 and fx.snap.has(bone):
		return fx.snap[bone]
	var sk: Skeleton3D = main.hero.m_sk
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin

func _t_live() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(20)
	var hero = main.hero
	var fx = hero.ski_fx
	fx.capture = true
	_c(fx != null and fx.active == false and fx.on_w == 0.0, "ski_fx есть, пока лыж нет — не активен")
	var sk: Skeleton3D = hero.m_sk
	var has_mod := false
	var poles := 0
	for c in sk.get_children():
		if c is SkeletonModifier3D and c.get_script() == HSKI.SkiMod:
			has_mod = true
		if String(c.name).begins_with("SkiPole"):
			poles += 1
	_c(has_mod, "модификатор лыжной позы на скелете")
	_c(poles == 2, "две палки")
	_c(float(fx.foot_yaw("foot_l")) == 0.0, "без лыж доски не поворачиваются")
	# --- пешком: поза в покое для сравнения ---
	main.inv = {"skis": 1}
	main.skis_on = false
	hero.move_vec = Vector2.ZERO
	await _frames(40)
	var fx_l0 := _gp("foot_l")
	var fx_r0 := _gp("foot_r")
	var pel0 := _gp("pelvis")
	for p: Node3D in fx._poles:
		_c(not p.visible, "палки спрятаны без лыж")
	# --- вход в лыжи: нет скачка стоп ---
	_snow()
	hero.land_t = 0.0
	hero.toggle_skis()
	_c(main.skis_on, "лыжи надеты")
	var max_jump := 0.0
	var prev_l := _gp("foot_l")
	var prev_h := _gp("hand_r")
	var max_hand := 0.0
	for i in 40:
		_snow()
		await process_frame
		var cl := _gp("foot_l")
		var ch := _gp("hand_r")
		max_jump = maxf(max_jump, cl.distance_to(prev_l))
		max_hand = maxf(max_hand, ch.distance_to(prev_h))
		prev_l = cl
		prev_h = ch
	_c(max_jump < 0.12, "надевание лыж: стопа не прыгает (%.3f м/кадр)" % max_jump)
	_c(max_hand < 0.2, "надевание лыж: рука не прыгает (%.3f м/кадр)" % max_hand)
	_c(fx.active and fx.on_w > 0.99, "лыжная анимация включена, вес 1")
	for p: Node3D in fx._poles:
		_c(p.visible, "палки в руках")
	# --- стоя на лыжах: ноги шире, таз ниже ---
	fx._hold = 100.0
	fx.mode = "stand"
	await _frames(40)
	var sep := _gp("foot_l").x - _gp("foot_r").x
	var pel_s := _gp("pelvis")
	_c(sep >= 0.34, "на лыжах стоя ноги широко (%.2f м)" % sep)
	_c(pel_s.y < pel0.y + 0.001, "таз не выше, чем пешком (%.2f ≤ %.2f)" % [pel_s.y, pel0.y])
	var f_y := _gp("foot_l").y
	_c(f_y > 0.05 and f_y < 0.2, "стопа на снегу, не в воздухе и не в земле (%.3f)" % f_y)
	var hl := _gp("hand_l")
	var hr := _gp("hand_r")
	_c(hl.is_finite() and hr.is_finite() and hl.y > 0.7 and hl.y < 1.5 and hr.y > 0.7 and hr.y < 1.5, "руки перед телом (%.2f, %.2f)" % [hl.y, hr.y])
	_c(hl.z > 0.0 and hr.z > 0.0, "руки с палками впереди корпуса")
	# палка: острие у земли
	var pn: Node3D = fx._poles[0]
	var tip: Vector3 = pn.transform * Vector3(0, -fx.POLE_LEN + 0.1, 0)
	_c(tip.y < 0.7 and tip.y > -0.3, "острие палки у снега (y=%.2f)" % tip.y)
	# --- присед ---
	fx.mode = "tuck"
	await _frames(40)
	var pel_t := _gp("pelvis")
	_c(pel_t.y < pel_s.y - 0.12, "присед на спуске: таз ниже (%.2f → %.2f)" % [pel_s.y, pel_t.y])
	var head_t := _gp("Head")
	var head_s_z := head_t.z
	_c(head_t.y < 1.5, "и голова ниже (%.2f)" % head_t.y)
	_c(head_s_z > -0.1, "корпус наклонён вперёд")
	# --- ёлочка ---
	fx.mode = "herring"
	await _frames(40)
	_c(float(fx.foot_yaw("foot_l")) > 0.3 and float(fx.foot_yaw("foot_r")) < -0.3, "ёлочка: носки наружу (%.2f / %.2f)" % [fx.foot_yaw("foot_l"), fx.foot_yaw("foot_r")])
	_c(_gp("foot_l").x - _gp("foot_r").x > 0.5, "ёлочка: ноги широко (%.2f)" % (_gp("foot_l").x - _gp("foot_r").x))
	# --- плуг ---
	fx.mode = "brake"
	await _frames(40)
	_c(float(fx.foot_yaw("foot_l")) < -0.1 and float(fx.foot_yaw("foot_r")) > 0.1, "плуг: носки внутрь")
	# --- скольжение: стопы ходят вперёд-назад, ИК достаёт ---
	fx.mode = "kick"
	var zmin := 9.0
	var zmax := -9.0
	var reach_bad := 0
	for i in 90:
		fx._hold = 100.0
		fx.phase += 0.1
		await process_frame
		var fl := _gp("foot_l")
		zmin = minf(zmin, fl.z)
		zmax = maxf(zmax, fl.z)
		if not fl.is_finite() or fl.y > 0.3:
			reach_bad += 1
	_c(zmax - zmin > 0.12, "скользящий шаг: стопа ходит вперёд-назад (%.2f м)" % (zmax - zmin))
	_c(zmax - zmin < 0.8, "и не растягивается как бег (%.2f м)" % (zmax - zmin))
	_c(reach_bad == 0, "стопы достают до цели в шаге")
	# --- движение по снегу: режим выбирается сам, пыль и звук без ошибок ---
	fx._hold = 0.0
	# идём в первую свободную сторону (старт мог упереться в дерево)
	for dir_v: Vector2 in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		var p0: Vector3 = hero.position
		main.joy.value = dir_v
		for i in 60:
			_snow()
			await process_frame
		if hero.position.distance_to(p0) > 3.0:
			break
	for i in 20:
		_snow()
		await process_frame
	_c(fx.active and fx.mode in ["kick", "tuck", "herring", "glide"], "в пути выбран ходовой режим: %s (скорость %.2f, уклон %.2f, вход %.2f, состояние %s)" % [fx.mode, fx.spd, fx.incline, hero.move_vec.length(), hero.state])
	_c(fx.pitch == fx.pitch and absf(fx.pitch) <= 0.56, "наклон модели конечен и ограничен")
	main.joy.value = Vector2.ZERO
	# --- сидя/лазание/плот: лыжная анимация отключается, вес спадает (без прогона кадров в «пустом» состоянии) ---
	for st in ["sit", "climb"]:
		hero.state = st
		for i in 30:
			fx.update(0.02, 0.0)
		_c(not fx.active and fx.on_w < 0.01, "состояние %s: лыжная анимация выключена" % st)
		hero.state = "walk"
	hero.on_raft = true
	fx.update(0.02, 0.0)
	_c(not fx.active, "на плоту лыжная анимация выключена")
	hero.on_raft = false
	hero.crouch = true
	fx.update(0.02, 0.0)
	_c(not fx.active, "присед на лыжах — штатный клип")
	hero.crouch = false
	await _frames(30)
	_c(fx.active, "после приседа лыжи снова ведут")
	# --- снять лыжи: палки спрятаны, доски без поворота, поза вернулась ---
	main.skis_on = false
	hero.refresh_clothing()
	await _frames(40)
	_c(not fx.active and fx.on_w == 0.0, "лыжи сняты: анимация выключена")
	for p: Node3D in fx._poles:
		_c(not p.visible, "палки убраны")
	_c(float(fx.foot_yaw("foot_l")) == 0.0, "доски без поворота")
	await _frames(20)
	var back := _gp("foot_l")
	_c(absf(back.x - fx_l0.x) < 0.12, "ноги вернулись в обычную позу (%.2f vs %.2f)" % [back.x, fx_l0.x])
	# частицы выключены
	_c(not fx._fx.emitting, "снежная пыль выключена")
	print("ski_anim_test live done")
