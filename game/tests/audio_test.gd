extends SceneTree
## Звук (sfx.gd, sfx_synth.gd): шины, пул голосов и вытеснение, ленивый синтез без клиппинга, петли,
## приглушение в избе и под водой, поверхности шагов, пауза, громкости настроек, голоса зверей.
##   godot --headless --script res://tests/audio_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _peak(w: AudioStreamWAV) -> float:
	var m := 0
	for i in w.data.size() / 2:
		m = maxi(m, absi(w.data.decode_s16(i * 2)))
	return float(m) / 32768.0

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var sfx = main.sfx
	_check(sfx != null, "sfx создан")
	# шины
	for n in ["SFX", "Ambient", "Steps"]:
		_check(AudioServer.get_bus_index(n) >= 0, "шина " + n)
	var si := AudioServer.get_bus_index("SFX")
	_check(AudioServer.get_bus_send(si) == &"Master", "SFX → Master")
	_check(AudioServer.get_bus_send(AudioServer.get_bus_index("Steps")) == &"SFX", "Steps → SFX")
	_check(AudioServer.get_bus_effect(si, 0) is AudioEffectLowPassFilter, "SFX: фильтр приглушения")
	_check(AudioServer.get_bus_effect(0, 0) is AudioEffectLimiter, "Master: ограничитель")
	_check((sfx.loops["forest"] as AudioStreamPlayer).bus == &"Ambient", "фон идёт по шине Ambient")
	# пул: переполнение не растит число узлов, важное вытесняет мелкое
	var n_children: int = sfx.get_child_count()
	var hp: Vector3 = main.hero.position
	for i in 60:
		sfx.play_at("gnaw", hp + Vector3(i * 0.7, 0, 3.0), -6.0, 1.0)
	_check(sfx.get_child_count() == n_children, "узлов не прибавилось при переполнении")
	var busy := 0
	for p in sfx._one:
		if p.playing:
			busy += 1
	_check(busy <= sfx.N3D, "голосов 3D не больше пула (%d)" % busy)
	_check(int(sfx.stats["drop"]) > 0, "лишние отброшены")
	if not sfx.synth.has("thunder_near"):
		sfx.synth["thunder_near"] = sfx.synth["thud"].duplicate()
	sfx.play_at("thunder_near", hp + Vector3(0, 30, 40), 0.0, 1.0)
	var thunder := false
	for p in sfx._one:
		if p.playing and p.stream == sfx.synth["thunder_near"]:
			thunder = true
	_check(thunder, "гром (приоритет 4) вытесняет мелочь")
	sfx.play_at("thud", hp + Vector3(5, 0, 5), 0.0, 1.0)
	var thud := false
	for p in sfx._one:
		if p.playing and p.stream == sfx.synth["thud"]:
			thud = true
	_check(thud, "приоритетный удар (3) вытесняет мелкий звук (1)")
	_check(int(sfx.stats["steal"]) > 0, "вытеснение сработало")
	# дубль в тот же миг и место — один
	var cnt0 := 0
	for p in sfx._one:
		if p.playing and p.stream == sfx.synth["slap"]:
			cnt0 += 1
	sfx.play_at("slap", hp + Vector3(0, 0, 9), 0.0)
	sfx.play_at("slap", hp + Vector3(0, 0, 9), 0.0)
	var cnt1 := 0
	for p in sfx._one:
		if p.playing and p.stream == sfx.synth["slap"]:
			cnt1 += 1
	_check(cnt1 - cnt0 <= 1, "дубль в тот же миг подавлен")
	# слишком далёкое не играет
	var d0: int = sfx.stats["drop"]
	sfx.play_at("chop", hp + Vector3(900, 0, 0), 0.0)
	_check(int(sfx.stats["drop"]) == d0 + 1, "звук за 900 м отброшен")
	# синтез: не None, нет клиппинга, петли зациклены
	var names := ["crickets", "owl", "frog0", "frog1", "frog2", "fire", "roofrain", "gulp", "crunch", "pickup", "st_wood0", "st_ice0", "st_stone0", "st_leaf0",
		"st_water0", "an_hoof0", "an_paw0", "an_heavy0", "an_light", "v_wolf", "v_bear", "v_tiger", "v_boar", "v_bark", "v_call", "v_fox", "v_lynx", "v_chirp", "b_breath", "b_flap"]
	for n in names:
		var s: AudioStream = sfx.get_s(n)
		_check(s != null, "синтез " + n)
		if s is AudioStreamWAV:
			var wv := s as AudioStreamWAV
			_check(wv.data.size() > 200, n + ": есть данные")
			_check(_peak(wv) <= 0.99, n + ": без клиппинга")
			_check(wv.data.decode_s16(0) == 0 or n in ["fire", "crickets", "roofrain"], n + ": начало без щелчка")
			if n in ["fire", "crickets", "roofrain"]:
				_check(wv.loop_mode == AudioStreamWAV.LOOP_FORWARD and wv.loop_end > 1000, n + ": петля")
				var a0 := wv.data.decode_s16(0)
				var a1 := wv.data.decode_s16(wv.loop_end * 2 - 2)
				_check(absi(a0 - a1) < 9000, n + ": шов петли мягкий (%d)" % absi(a0 - a1))
	_check(sfx.get_s("nonexistent") == null, "неизвестное имя → null")
	# поверхности
	var cab = main.camp.cabin_ctl
	cab.inside = true
	_check(sfx.surface_at(hp) == "wood", "в избе — доски")
	cab.inside = false
	var surf: String = sfx.surface_at(hp)
	_check(surf in ["grass", "dirt", "snow", "mud", "leaf", "stone", "water", "ice", "wood"], "поверхность: " + surf)
	var wl: float = main.weather.snow
	main.weather.snow = 1.0
	_check(sfx.surface_at(hp) == "snow", "снег — скрип")
	main.weather.snow = wl
	# шаги не падают на каждой поверхности и не растят узлы
	var nch: int = sfx.get_child_count()
	for i in 30:
		sfx.step(false, 1.0)
		sfx.step(false, 1.6)
	_check(sfx.get_child_count() == nch, "шаги идут через пул (без новых узлов)")
	# приглушение: изба
	cab.inside = true
	for i in 40:
		await process_frame
	_check(sfx.muffle > 0.3, "изба: приглушение растёт (%.2f)" % sfx.muffle)
	var f := AudioServer.get_bus_effect(si, 0) as AudioEffectLowPassFilter
	_check(f.cutoff_hz < 8000.0 and AudioServer.is_bus_effect_enabled(si, 0), "изба: срез частот на SFX (%d Гц)" % int(f.cutoff_hz))
	var fa := AudioServer.get_bus_effect(AudioServer.get_bus_index("Ambient"), 0) as AudioEffectLowPassFilter
	_check(fa.cutoff_hz < 8000.0, "изба: срез частот на Ambient")
	cab.inside = false
	for i in 120:
		await process_frame
	_check(sfx.muffle < 0.1 and not AudioServer.is_bus_effect_enabled(si, 0), "снаружи: чисто, эффект выключен (%.2f)" % sfx.muffle)
	# пауза: фон и узлы звука не работают в паузе
	paused = true
	_check(not sfx.can_process(), "в паузе sfx не обрабатывается")
	var m0: float = sfx._an_t
	await process_frame
	await process_frame
	_check(sfx._an_t == m0, "в паузе таймеры звука стоят")
	paused = false
	# громкости из настроек
	main.settings.sfx_volume = 0.5
	main.settings.amb_volume = 0.25
	main.settings.apply()
	_check(absf(AudioServer.get_bus_volume_db(si) - linear_to_db(0.5)) < 0.1, "громкость эффектов применена")
	_check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambient")) - linear_to_db(0.25)) < 0.1, "громкость фона применена")
	main.settings.sfx_volume = 1.0
	main.settings.amb_volume = 1.0
	main.settings.apply()
	# звери: тик без ошибок на реальном списке
	sfx._animals_tick(hp, 0.2, 0.0)
	sfx._animals_tick(hp, 0.9, 1.0)
	_check(true, "тик зверей")
	# огонь: ближайший горящий (пусто, если костров нет)
	var fr: Array = sfx._nearest_fire(hp)
	_check(fr.is_empty() or fr[0] is Vector3, "поиск огня")
	# ветер: порывы с паузами, штиль ≈ тишина, нет периодической модуляции 6-15 с, поток стационарен
	_wind_checks(sfx)
	print("audio_test: ", "OK" if fails == 0 else "FAILS=%d" % fails, " stats=", sfx.stats)
	quit(1 if fails > 0 else 0)

## Огибающая ветра за 900 с игрового времени (шаг 0.1 с) при заданной силе ветра.
func _wind_env(sfx: Node, wind: float, seed_v: int) -> PackedFloat32Array:
	sfx._wrng.seed = seed_v
	sfx._wg_phase = 0
	sfx._wg_t = 3.0
	sfx._wg_cur = 0.0
	var out := PackedFloat32Array()
	for i in 9000:
		sfx._wind_step(0.1, wind)
		out.append(sfx.wind_level(wind, sfx._wg_cur, 1.0))
	return out

func _wind_checks(sfx: Node) -> void:
	var calm := _wind_env(sfx, 0.05, 1)
	var mx := 0.0
	for x in calm:
		mx = maxf(mx, x)
	_check(mx < 0.005, "ветер: в штиль почти тишина (%.4f)" % mx)
	var gust := _wind_env(sfx, 0.9, 2)
	var gmax := 0.0
	var quiet := 0
	for x in gust:
		gmax = maxf(gmax, x)
	for x in gust:
		if x < gmax * 0.3:
			quiet += 1
	_check(gmax > 0.08, "ветер 0.9: есть порывы (макс %.3f)" % gmax)
	var qf := float(quiet) / gust.size()
	_check(qf > 0.15 and qf < 0.9, "ветер 0.9: между порывами тишина (доля %.2f)" % qf)
	# нет периодичности: автокорреляция огибающей на лагах 6-15 с
	var mean := 0.0
	for x in gust:
		mean += x
	mean /= gust.size()
	var var0 := 0.0
	for x in gust:
		var0 += (x - mean) * (x - mean)
	var worst := 0.0
	for lag in range(60, 151, 3):
		var c := 0.0
		for i in range(0, gust.size() - lag):
			c += (gust[i] - mean) * (gust[i + lag] - mean)
		worst = maxf(worst, c / var0)
	_check(worst < 0.6, "ветер: нет периодической модуляции 6-15 с (автокорр. %.2f)" % worst)
	# укрытие: лес и изба тише, гребень громче; сильнее ветер - громче
	var open_l: float = sfx.wind_level(0.9, 1.0, sfx._wind_expo(0.0, 0.0))
	_check(sfx.wind_level(0.9, 1.0, sfx._wind_expo(1.0, 0.0)) < open_l * 0.5, "ветер: в лесу тише")
	_check(sfx.wind_level(0.9, 1.0, sfx._wind_expo(0.0, 1.0)) < open_l * 0.4, "ветер: в избе тише")
	_check(sfx.wind_level(1.8, 1.0, 1.0) > sfx.wind_level(0.5, 1.0, 1.0), "ветер: сильнее ветер громче")
	# сам поток: скользящий RMS (0.4 с) почти постоянен (нет «прилива»)
	var wv: AudioStreamWAV = sfx.loops["wind"].stream
	var rate := wv.mix_rate
	var win := int(rate * 0.4)
	var rms: Array = []
	var cnt := wv.data.size() / 2
	var i0 := 0
	while i0 + win <= cnt:
		var sq := 0.0
		for j in range(i0, i0 + win, 4):
			var q := float(wv.data.decode_s16(j * 2)) / 32768.0
			sq += q * q
		rms.append(sqrt(sq / (win / 4.0)))
		i0 += win
	var rmax := 0.0
	var rmin := 9.0
	for q: float in rms:
		rmax = maxf(rmax, q)
		rmin = minf(rmin, q)
	_check(rmin > 0.02 and rmax / rmin < 1.5, "ветер: поток стационарен (RMS %.3f..%.3f)" % [rmin, rmax])
