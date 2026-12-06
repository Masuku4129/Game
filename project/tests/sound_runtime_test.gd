extends SceneTree
## Звук в работе: КамАЗ (Truck) разгоняется, переключает передачи; проверяется ровность тона (нет «троения»), отсутствие перегазовки
## на переключениях, равномощное смешивание полос оборотов, плавность громкости (без щелчков).
##   godot --headless --fixed-fps 60 --script res://tests/sound_runtime_test.gd
var fails := 0
var t: Truck
var snd
var frame := 0
var phase := 0
var rpm_log: Array = []
var vol_log: Array = []
var idle_pitch: Array = []
var done := false
var truck_rpm: Array = []
var _pv := {}
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	var SND = load("res://scripts/kamaz_sound.gd")
	t = Truck.new()
	root.add_child(t)
	t.place(0.0, -100.0, 0.0)
	snd = SND.new()
	snd.setup(t)
	t.enabled = true
	_ok(snd.ready_ok, "звук собран")
func _eng_pitch() -> float:
	# питч самой громкой петли двигателя
	var best := 0.0
	var pitch := 0.0
	for n in snd._loops:
		if String(n).begins_with("eng_") and String(n).ends_with("_on"):
			var v: float = snd._vol.get(n, 0.0)
			if v > best:
				best = v
				pitch = (snd._loops[n] as AudioStreamPlayer).pitch_scale
	return pitch
func _eng_power() -> float:
	var s := 0.0
	for n in snd._loops:
		if String(n).begins_with("eng_") and String(n).ends_with("_on"):
			s += pow(float(snd._vol.get(n, 0.0)), 2.0)
	return s
func _process(_dt: float) -> bool:
	if done:
		return true
	frame += 1
	var tm := frame / 60.0
	snd.update(t, 1.0 / 60.0)
	var vsum := 0.0
	for n in snd._loops:
		vsum += float(snd._vol.get(n, 0.0))
	vol_log.append(vsum)
	if frame > 400:
		for n in snd._loops:
			var vv: float = snd._vol.get(n, 0.0)
			var pv: float = _pv.get(n, vv)
			if absf(vv - pv) > 0.03:
				print("скачок ", n, " ", pv, " -> ", vv, " t=", tm)
			_pv[n] = vv
	rpm_log.append(snd.rpm_s)
	truck_rpm.append(t.rpm)
	# 0–6 с: запуск и холостой; 6–7: ввод передачи; дальше разгон с автопереключением
	if tm > 4.0 and tm < 6.0:
		idle_pitch.append(_eng_pitch())
	if tm >= 6.0 and tm < 6.1 and t.gi < 2:
		t.shift_up()
	if tm >= 7.0:
		t.in_gas = 1.0
		if t.rpm > 2000.0 and t.gi < 7 and t._shift_t < 0.0:
			t.shift_up()
	if tm >= 40.0:
		_finish()
		done = true
	return false
func _finish() -> void:
	# 1. холостой: питч не «плавает»
	var mn := 9.0
	var mx := 0.0
	for p in idle_pitch:
		mn = minf(mn, p)
		mx = maxf(mx, p)
	_ok(idle_pitch.size() > 60 and (mx - mn) < 0.004, "холостой ровный (размах питча %.4f)" % (mx - mn))
	# 2. скорость изменения оборотов звука ограничена; нет скачков громкости
	var max_rate := 0.0
	var max_dv := 0.0
	for i in range(1, rpm_log.size()):
		if i > 300:
			max_rate = maxf(max_rate, absf(rpm_log[i] - rpm_log[i - 1]) * 60.0)
		if i > 600:
			max_dv = maxf(max_dv, absf(vol_log[i] - vol_log[i - 1]))
	_ok(max_rate < 2000.0, "обороты звука меняются плавно (макс. %.0f об/мин/с)" % max_rate)
	_ok(max_dv < 0.06, "громкость без щелчков (макс. шаг %.3f/кадр)" % max_dv)
	# 3. перегазовки на переключениях нет: за 1 с после переключения вверх обороты звука не выше, чем перед ним
	_ok(t.shift_log.size() >= 4, "было переключений: %d" % t.shift_log.size())
	var flare := 0.0
	for e in t.shift_log:
		if e[2] > e[1] and e[1] > 1:
			var i0 := int((e[0] - 0.14) * 60.0)
			var pre: float = maxf(truck_rpm[clampi(i0, 0, rpm_log.size() - 1)], rpm_log[clampi(i0, 0, rpm_log.size() - 1)])
			var post := 0.0
			for k in range(i0, mini(i0 + 36, rpm_log.size())):
				post = maxf(post, rpm_log[k])
			flare = maxf(flare, post - pre)
	_ok(flare < 30.0, "нет перегазовки при переключении вверх (+%.0f об/мин)" % flare)
	# 4. смешивание полос: сумма квадратов громкостей ≈ const при равномерном росте оборотов
	var st := {"driving": true, "fuel": 1.0, "rpm": 700.0, "speed": 8.0, "gear": 1, "reverse": false, "snow_k": 0.3, "stuck": false,
		"_in_gas": 1.0, "_in_brake": 0.0, "_slip": [0, 0, 0, 0, 0, 0], "_a_long": 0.0, "_a_lat": 0.0, "vy": 0.0, "pitch_v": 0.0, "roll_v": 0.0, "_door": [0.0, 0.0]}
	var SND2 = load("res://scripts/kamaz_sound.gd")
	var s2 = SND2.new()
	s2.setup(root)
	for _i in 160:
		s2.update(st, 1.0 / 60.0)
	var pw := []
	for r in [800.0, 950.0, 1100.0, 1250.0, 1400.0, 1600.0, 1800.0, 2000.0, 2200.0, 2400.0]:
		st.rpm = r
		for _i in 90:
			s2.update(st, 1.0 / 60.0)
		var sum := 0.0
		for n in s2._loops:
			if String(n).begins_with("eng_") and String(n).ends_with("_on"):
				sum += pow(float(s2._vol.get(n, 0.0)), 2.0)
		pw.append(sum)
	var lo: float = pw.min()
	var hi: float = pw.max()
	_ok(hi / maxf(lo, 1e-9) < 1.35, "равномощное смешивание полос (разброс %.2f)" % (hi / maxf(lo, 1e-9)))
	print("звук: холостой размах питча %.4f; макс. скорость оборотов %.0f; перегазовка %.0f; разброс мощности %.2f" % [mx - mn, max_rate, flare, hi / maxf(lo, 1e-9)])
	print("ИТОГО звук в работе: ", "OK" if fails == 0 else "ПРОВАЛОВ %d" % fails)
	quit(1 if fails > 0 else 0)
