extends SceneTree
## Замер коробки: точечная масса 11,5 т, газ в пол с места. Печатает каждое переключение и худший скачок оборотов за кадр.
const DT = preload("res://scripts/drivetrain.gd")
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run_case(name: String, crr: float, thr_prof: Callable, secs: float, slope := 0.0) -> Dictionary:
	var d := DT.new(); d.reset(2)
	var v := 0.0; var M := 11500.0
	var worst := 0.0; var worst_pct := 0.0; var shifts := []
	var prev_rpm := d.rpm; var prev_gear := d.gear; var t := 0.0
	var shift_log := []
	var hunts := 0; var last_dir := 0; var last_shift_t := -9.0
	var rpm_before_shift := 0.0
	var dt := 1.0 / 60.0
	for i in int(secs / dt):
		t += dt
		var thr: float = thr_prof.call(t)
		var f_res := crr * M * 9.81 + 3.3 * v * v + M * 9.81 * slope
		var f := d.step(dt, v, thr, f_res, 0.0, false)
		var fb := d.engine_brake(v, thr, false)
		v = maxf(0.0, v + (f - fb - f_res) / M * dt)
		var dr := absf(d.rpm - prev_rpm)
		if d.phase == 0 and prev_rpm > 0:
			worst_pct = maxf(worst_pct, dr / prev_rpm)
		worst = maxf(worst, dr)
		if d.phase == 1 and rpm_before_shift == 0.0:
			rpm_before_shift = d.rpm
		if d.gear != prev_gear:
			var dir := 1 if d.gear > prev_gear else -1
			if dir != last_dir and t - last_shift_t < 4.0 and last_dir != 0 and thr > 0.3:
				hunts += 1
			last_dir = dir; last_shift_t = t
			shifts.append("t=%.1f %d→%d v=%.0f км/ч, обороты до %d" % [t, prev_gear, d.gear, v * 3.6, rpm_before_shift])
			shift_log.append(d.rpm)
			rpm_before_shift = 0.0
		if d.phase == 0:
			rpm_before_shift = 0.0
		prev_rpm = d.rpm; prev_gear = d.gear
	print("— %s: v=%.1f км/ч, передача %d, обороты %d, переключений %d, «метаний» %d, макс. скачок за кадр %d об/мин (%.1f%%)" % [name, v * 3.6, d.gear, d.rpm, shifts.size(), hunts, worst, worst_pct * 100.0])
	for k in mini(shifts.size(), 12): print("    ", shifts[k])
	return {"v": v, "hunts": hunts, "worst": worst, "shifts": shifts.size(), "gear": d.gear}
func _run() -> void:
	var full := func(_t): return 1.0
	var r1 := _run_case("асфальт, газ в пол", 0.015, full, 60.0)
	_ok(r1.v > 17.0, "на асфальте разгон выше 60 км/ч за 60 с")
	_ok(r1.hunts == 0, "нет метания вверх-вниз (асфальт)")
	_ok(r1.worst < 120.0, "скачок оборотов за кадр < 120 об/мин (было ~1170 за кадр у старой коробки)")
	var r2 := _run_case("грязь (crr 0.14), газ в пол", 0.14, full, 80.0)
	_ok(r2.v > 3.0, "в грязи едет")
	_ok(r2.hunts == 0, "нет метания вверх-вниз (грязь)")
	var r3 := _run_case("подъём 10% в грязи", 0.12, full, 80.0, 0.10)
	_ok(r3.v > 1.5, "подъём 10% в грязи берёт")
	var partial := func(t): return 0.45 if t < 30.0 else 0.0
	var r4 := _run_case("крейсерский газ 45%, затем сброс", 0.015, partial, 70.0)
	_ok(r4.hunts == 0, "нет метания при частичном газе")
	print("ИТОГ: ", "ВСЁ ОК" if fails == 0 else "ПРОВАЛОВ: %d" % fails)
	quit(1 if fails > 0 else 0)
