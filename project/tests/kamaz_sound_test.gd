extends SceneTree
## Звук КамАЗа (scripts/kamaz_sound.gd + assets/audio/kamaz.ksnd): ассет читается, петли бесшовны (целое число семплов, нет скачка на стыке),
## запуск → работа → остановка, смешивание диапазонов по оборотам, буксование/снег/ветер/тормоз/двери/удары, шина Kamaz → SFX, затраты CPU.
##   godot --headless --script res://tests/kamaz_sound_test.gd
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _st(o: Dictionary = {}) -> Dictionary:
	var d := {"driving": true, "fuel": 50.0, "rpm": 700.0, "speed": 0.0, "gear": 1, "reverse": false, "snow_k": 0.5, "stuck": false,
		"_in_gas": 0.0, "_in_brake": 0.0, "_slip": PackedFloat64Array([0, 0, 0, 0, 0, 0]), "_a_long": 0.0, "_a_lat": 0.0,
		"vy": 0.0, "pitch_v": 0.0, "roll_v": 0.0, "_door": [0.0, 0.0]}
	for k in o:
		d[k] = o[k]
	return d
func _run_s(snd, st: Dictionary, sec: float) -> void:
	var n := int(sec * 60.0)
	for i in n:
		snd.update(st, 1.0 / 60.0)
		await process_frame
func _vol(snd, n: String) -> float:
	return float(snd._vol.get(n, 0.0))
func _run() -> void:
	var SND = load("res://scripts/kamaz_sound.gd")
	var pack: Dictionary = SND.load_pack(SND.PACK)
	_ok(pack.size() >= 27, "ассет прочитан: %d звуков" % pack.size())
	for n in ["eng_700_on", "eng_700_off", "eng_2550_on", "eng_2550_off", "gear_in", "whine1", "whine2", "wind", "crunch", "body", "slip", "brake",
			"starter", "thump0", "thump3", "door_open", "door_slam", "shift", "air"]:
		_ok(pack.has(n), "есть звук " + n)
	# петли: целое число рабочих циклов — длина и частота зажигания; стык без скачка; без клиппинга
	for rpm in [700, 1000, 1400, 1950, 2550]:
		for m in ["on", "off"]:
			var w: AudioStreamWAV = pack["eng_%d_%s" % [rpm, m]]
			var n: int = w.data.size() / 2
			_ok(w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_end == n and w.mix_rate == 22050, "петля %d %s настроена" % [rpm, m])
			var pk := 0
			var jump := 0
			var st99 := PackedInt32Array()
			for i in range(1, n):
				var a: int = w.data.decode_s16(i * 2)
				pk = maxi(pk, absi(a))
				st99.append(absi(a - w.data.decode_s16((i - 1) * 2)))
			st99.sort()
			jump = absi(w.data.decode_s16(0) - w.data.decode_s16((n - 1) * 2))
			_ok(pk < 31800, "нет клиппинга %d %s (пик %d)" % [rpm, m, pk])
			_ok(jump <= maxi(3 * st99[int(st99.size() * 0.99)], 600), "стык петли %d %s: скачок %d" % [rpm, m, jump])
			# циклов в петле = обороты·T/120 — целое (T = n / 22050)
			var cyc: float = float(rpm) / 700.0 * 37.1 * (float(n) / 22050.0)   # периодов зажигания в петле (записи пользователя: 700 об/мин = 37,1 Гц)
			_ok(absf(cyc - roundf(cyc)) < 0.06, "целое число циклов %d: %.3f" % [rpm, cyc])
	# работа
	var host := Node.new()
	root.add_child(host)
	var snd = SND.new()
	snd.setup(host)
	_ok(snd.ready_ok, "звук собран")
	_ok(AudioServer.get_bus_index("Kamaz") >= 0, "шина Kamaz создана")
	var bi := AudioServer.get_bus_index("Kamaz")
	_ok(AudioServer.get_bus_send(bi) in [&"SFX", &"Master"], "Kamaz → SFX/Master")
	# 1) заглушена: тишина
	var st := _st({"driving": false})
	await _run_s(snd, st, 0.5)
	_ok(not snd.audible(), "заглушен — тишина")
	_ok(snd.eng_state == 0, "состояние 0")
	# 2) посадка → стартёр → схватывание → холостой
	st.driving = true
	await _run_s(snd, st, 0.3)
	_ok(snd.eng_state == 1, "запуск: стартёр (%d)" % snd.eng_state)
	_ok(snd.audible(), "стартёр слышен")
	await _run_s(snd, st, 4.5)
	_ok(snd.eng_state == 2, "двигатель работает (%d)" % snd.eng_state)
	_ok(_vol(snd, "eng_700_on") > 0.3, "холостой: петля 700 играет, громкость %.2f" % _vol(snd, "eng_700_on"))
	_ok(_vol(snd, "eng_1400_on") < 0.01 and _vol(snd, "eng_2550_on") < 0.01, "холостой: верхние диапазоны молчат")
	var p7: AudioStreamPlayer = snd._loops["eng_700_on"]
	_ok(absf(p7.pitch_scale - 1.0) < 0.03, "холостой: питч ≈1 (%.3f)" % p7.pitch_scale)
	_ok(not snd._loops["slip"].playing and not snd._loops["crunch"].playing and not snd._loops["brake"].playing, "на месте: нет хруста/пробуксовки/тормоза")
	# 3) газ и обороты: смешение диапазонов
	st.rpm = 1200.0
	st._in_gas = 1.0
	await _run_s(snd, st, 0.6)
	_ok(_vol(snd, "eng_1000_on") > 0.2 and _vol(snd, "eng_1400_on") > 0.2, "1200 об/мин: смешаны 1000 и 1400 (%.2f, %.2f)" % [_vol(snd, "eng_1000_on"), _vol(snd, "eng_1400_on")])
	var pb: float = (snd._loops["eng_1000_on"] as AudioStreamPlayer).pitch_scale
	_ok(pb > 1.1 and pb < 1.3, "питч 1000-петли при 1200 = %.3f" % pb)
	st.rpm = 2400.0
	await _run_s(snd, st, 0.8)
	_ok(_vol(snd, "eng_2550_on") > 0.5 and _vol(snd, "eng_700_on") < 0.01, "2400: верхний диапазон")
	var pmax := 0.0
	var pmin := 9.0
	for r in range(700, 2601, 50):
		st.rpm = float(r)
		for _k in 14:
			snd.update(st, 0.1)
		for bn in [700, 1000, 1400, 1950, 2550]:
			var pl: AudioStreamPlayer = snd._loops["eng_%d_on" % bn]
			if pl.playing and float(snd._vol["eng_%d_on" % bn]) > 0.3:
				pmax = maxf(pmax, pl.pitch_scale)
				pmin = minf(pmin, pl.pitch_scale)
	_ok(pmin > 0.72 and pmax < 1.35, "питч-шифт доминирующих петель %.2f…%.2f (нет «мультяшности»)" % [pmin, pmax])
	# 4) сброс газа на ходу → off-петли
	st = _st({"rpm": 1800.0, "speed": 4.0, "gear": 2, "_in_gas": 0.0})
	await _run_s(snd, st, 1.0)
	_ok(_vol(snd, "eng_1950_off") + _vol(snd, "eng_1400_off") > 0.1, "сброс газа: петли «off» (%.2f)" % (_vol(snd, "eng_1950_off") + _vol(snd, "eng_1400_off")))
	# 5) езда: хруст, вой 2-й, ветер, кузов
	_ok(snd._loops["crunch"].playing and _vol(snd, "crunch") > 0.1, "хруст снега при ходе (%.2f)" % _vol(snd, "crunch"))
	_ok(_vol(snd, "whine2") < 0.01 and _vol(snd, "whine1") < 0.01, "2-я: без тонального воя (убран как «скрип») (%.2f/%.2f)" % [_vol(snd, "whine2"), _vol(snd, "whine1")])
	_ok(_vol(snd, "wind") > 0.02, "ветер в окнах")
	st.gear = 1
	st.speed = 2.0
	await _run_s(snd, st, 1.0)
	_ok(_vol(snd, "whine1") > 0.01 and _vol(snd, "whine2") < 0.01, "1-я: гул шестерён (%.2f)" % _vol(snd, "whine1"))
	_ok(snd.stats.shifts >= 1, "лязг переключения передачи")
	# 6) буксование
	var sl := PackedFloat64Array([1.8, 1.8, 1.5, 1.5, 1.2, 1.2])
	st = _st({"rpm": 1700.0, "_in_gas": 1.0, "_slip": sl, "stuck": true, "speed": 0.2})
	await _run_s(snd, st, 1.0)
	_ok(_vol(snd, "slip") > 0.2, "буксование: шум/визг (%.2f)" % _vol(snd, "slip"))
	# 7) тормоз
	st = _st({"rpm": 800.0, "speed": 2.0, "_in_brake": 1.0})
	await _run_s(snd, st, 0.6)
	_ok(_vol(snd, "brake") > 0.02, "скрип тормозов (%.2f)" % _vol(snd, "brake"))
	st.speed = 0.0
	st._in_brake = 0.0
	var a0: int = snd.stats.air
	await _run_s(snd, st, 0.3)
	# 8) удар подвески
	st = _st({"speed": 3.0, "rpm": 1000.0})
	await _run_s(snd, st, 0.3)
	var t0: int = snd.stats.thumps
	st.vy = -3.0
	snd.update(st, 1.0 / 60.0)
	_ok(snd.stats.thumps == t0 + 1, "удар подвески озвучен")
	# 9) двери: открыли/закрыли
	var d0: int = snd.stats.doors
	st._door = [0.5, 0.0]
	snd.update(st, 1.0 / 60.0)
	st._door = [0.0, 0.0]
	snd.update(st, 1.0 / 60.0)
	_ok(snd.stats.doors == d0 + 2, "дверь: скрип и хлопок")
	# 10) вид: ФНЧ шины — в кабине приглушено, снаружи ярко
	await _run_s(snd, st, 1.5)
	var cab: float = snd.cab_cut
	_ok(cab < 5000.0, "в кабине срез ФНЧ %.0f Гц" % cab)
	# 11) остановка двигателя: выбег и тишина
	st.driving = false
	st._door = [0.0, 0.0]
	await _run_s(snd, st, 0.4)
	_ok(snd.eng_state == 3, "глохнет (%d)" % snd.eng_state)
	await _run_s(snd, st, 2.5)
	_ok(snd.eng_state == 0 and not snd.audible(), "заглох: тишина")
	_ok(snd.stats.air >= 1, "стояночный тормок: выпуск воздуха")
	_ok(snd.cab_cut > 8000.0, "снаружи звук яркий (%.0f Гц)" % snd.cab_cut)
	# 12) нет топлива → глохнет
	st = _st({"rpm": 900.0})
	await _run_s(snd, st, 3.0)
	_ok(snd.eng_state == 2, "снова работает")
	st.fuel = 0.0
	await _run_s(snd, st, 2.5)
	_ok(snd.eng_state == 0, "кончилось топливо — заглох")
	# 13) сторож: update перестали звать → петли замолкают
	st = _st({"rpm": 900.0})
	await _run_s(snd, st, 3.0)
	_ok(snd.audible(), "снова звучит")
	for i in 40:
		await process_frame
	_ok(not snd.audible(), "сторож: без update тишина")
	# 14) затраты CPU на кадр (update), мкс
	st = _st({"rpm": 1500.0, "speed": 4.0, "gear": 2, "_in_gas": 0.7})
	await _run_s(snd, st, 1.0)
	var t1 := Time.get_ticks_usec()
	for i in 600:
		st.rpm = 1200.0 + 600.0 * sin(i * 0.05)
		snd.update(st, 1.0 / 60.0)
	var us := float(Time.get_ticks_usec() - t1) / 600.0
	print("CPU: update() в среднем %.1f мкс/кадр" % us)
	_ok(us < 600.0, "update быстрее 0,6 мс (%.0f мкс)" % us)
	print("ИТОГ kamaz_sound_test: %s (провалов: %d)" % ["OK" if fails == 0 else "ПРОВАЛ", fails])
	quit(1 if fails > 0 else 0)
