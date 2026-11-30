extends SceneTree
## Проверка расчёта света без рендера:
##   godot --headless --script res://tests/light_test.gd
## Ночью энергии и снег не выше порогов, днём свет не ниже порогов, снег нигде не клиппится.
const LC := preload("res://scripts/light_calc.gd")

var bad := 0

func _ok(cond: bool, msg: String) -> void:
	if not cond:
		bad += 1
		print("FAIL ", msg)
	else:
		print("ok   ", msg)

func _e(hours: float) -> float:
	return sin((hours / 24.0) * TAU - PI * 0.5)

func _initialize() -> void:
	var night := LC.calc(_e(1.0), 0.1, 0.0, 1.0, false, 1.0)
	var night_clear := LC.calc(_e(1.0), 0.1, 0.0, 0.0, true, 1.0)
	var night_new := LC.calc(_e(1.0), 0.0, 0.0, 1.0, false, 0.0)
	var night_new_bare := LC.calc(_e(1.0), 0.0, 0.0, 0.0, false, 0.0)
	var evening := LC.calc(_e(20.68), 0.2, 0.0, 1.0)
	var noon := LC.calc(_e(12.5), 0.05, 0.0, 1.0)
	var noon_clear := LC.calc(_e(13.0), 0.05, 0.0, 0.0)
	var cloudy := LC.calc(_e(13.0), 0.9, 0.0, 0.0)
	var rain := LC.calc(_e(13.0), 1.0, 0.0, 0.0, false, 1.0, 0.9)
	var fog := LC.calc(_e(13.0), 0.5, 0.9, 0.0)
	var sunset := LC.calc(_e(17.5), 0.15, 0.0, 0.0)
	# --- луна: фаза по дню ---
	_ok(LC.moon_illum(LC.moon_phase(1, 12.0)) < 0.05, "день 1 — новолуние: %.2f" % LC.moon_illum(LC.moon_phase(1, 12.0)))
	_ok(LC.moon_illum(LC.moon_phase(7, 0.0)) > 0.95, "день 7 — полнолуние: %.2f" % LC.moon_illum(LC.moon_phase(7, 0.0)))
	_ok(LC.moon_illum(LC.moon_phase(13, 0.0)) < 0.05, "цикл 12 суток: день 13 снова новолуние")
	var full_bare := LC.calc(_e(1.0), 0.0, 0.0, 0.0, false, 1.0)
	_ok(night_new["moon"] == 0.0 and full_bare["moon"] > 1.5, "лунный свет: новолуние 0, полнолуние %.2f" % full_bare["moon"])
	_ok(LC.calc(_e(1.0), 0.95, 0.0, 0.0, false, 1.0)["moon"] < full_bare["moon"] * 0.3, "облака гасят луну")
	# --- ночь: темно без источника ---
	_ok(night["sun"] == 0.0, "ночью солнца нет")
	_ok(night["ambient"] <= 1.0, "рассеянный свет ночью в разы ниже дневного: %.2f <= 1.0" % night["ambient"])
	_ok(night["ambient"] <= noon_clear["ambient"] * 0.55, "ночной рассеянный свет вдвое слабее дневного")
	_ok(night_new["ambient"] <= night["ambient"], "безлунная ночь не светлее лунной")
	var sn := LC.snow_estimate(night)
	var snt := LC.snow_estimate(LC.calc(_e(1.0), 0.1, 0.0, 1.0, true, 1.0), true)
	var snn := LC.snow_estimate(night_new)
	_ok(sn <= 0.58, "ночной снег (луна) синевато-серый, не выше 58%%: %.0f%%" % (sn * 100.0))
	_ok(snn <= 0.4, "ночь без луны и огня тёмная: снег не выше 40%%: %.0f%%" % (snn * 100.0))
	_ok(snn < sn, "новолуние темнее полнолуния на снегу")
	_ok(snt <= 0.78, "ночной снег у факела не выше 78%%: %.0f%%" % (snt * 100.0))
	_ok(LC.snow_estimate(evening) <= 0.58, "вечерний снег не выше 58%%: %.0f%%" % (LC.snow_estimate(evening) * 100.0))
	_ok(night["glow_threshold"] >= 1.4, "bloom ночью только от огня (порог %.2f >= 1.4)" % night["glow_threshold"])
	_ok(night["night"] > 0.99 and noon["night"] < 0.01, "ночная переменная для воды: ночь %.2f, день %.2f" % [night["night"], noon["night"]])
	_ok(night_new_bare["exposure"] >= 1.7, "ночной глаз адаптирован: экспозиция %.2f >= 1.7" % night_new_bare["exposure"])
	# --- герой не светится: свет только от горящего факела / жирника ---
	_ok(night["torch"] == 0.0 and night_new["torch"] == 0.0, "без факела и жирника свет у героя 0 (ночью тоже)")
	_ok(LC.torch_energy(1.0, false) == 0.0, "torch_energy: не горит — 0")
	_ok(night_clear["torch"] >= 2.5 and night_clear["torch"] <= 4.0, "горящий факел ночью тёплый, но не прожектор: %.2f" % night_clear["torch"])
	_ok(LC.calc(_e(13.0), 0.1, 0.0, 0.0, true)["torch"] < 0.01, "днём факел почти не добавляет света")
	_ok(night["sky_light"] == 0.0 and noon_clear["sky_light"] > 0.9, "боковая подсветка шкур (rim): ночью 0, днём есть")
	for f in ["skin", "fur", "tool"]:
		var src := FileAccess.get_file_as_string("res://shaders/paint/%s.gdshader" % f)
		_ok(src.contains("global uniform float sky_light") and src.contains("* sky_light;"), "%s.gdshader: rim зависит от sky_light (нет самосвечения ночью)" % f)
		_ok(not src.contains("EMISSION = c * rim * 0.15;") and not src.contains("rim * 0.12;"), "%s.gdshader: нет безусловной эмиссии" % f)
	var proj := FileAccess.get_file_as_string("res://project.godot")
	_ok(proj.contains("sky_light="), "project.godot: global sky_light")
	# --- окна избы горят только при огне ---
	_ok(not LC.window_lit(false, 1.0), "ночью без огня окна тёмные")
	_ok(LC.window_lit(true, 1.0), "печь горит, ночь — окна светятся")
	_ok(not LC.window_lit(true, 0.0), "днём окна не светятся огнём")
	_ok(not LC.window_lit(true, 1.0, true), "изнутри избы наружное свечение окон выключено")
	# --- внутри избы ---
	var in_dark := LC.interior(0.0, 0.1, 0.0, 0.0, false, false)
	var in_dark_moon := LC.interior(0.0, 0.1, 0.0, 1.0, false, false)
	var in_fire := LC.interior(0.0, 0.1, 0.0, 0.0, true, false)
	var in_day := LC.interior(1.0, 0.0, 0.0, 0.0, false, false)
	var in_rain := LC.interior(1.0, 1.0, 0.9, 0.0, false, false)
	_ok(in_dark["ambient"] <= 0.06 and in_dark["room"] == 0.0 and in_dark["lamps"] == 0.0, "в избе ночью без огня темно: ambient %.2f, свет комнаты %.2f, лампы %.0f" % [in_dark["ambient"], in_dark["room"], in_dark["lamps"]])
	_ok(in_dark_moon["ambient"] <= 0.1, "лунный свет из окон избы слабый: %.2f" % in_dark_moon["ambient"])
	_ok(in_fire["ambient"] > in_dark["ambient"] * 3.0 and in_fire["room"] >= 0.5 and in_fire["lamps"] == 1.0, "печь освещает избу, лампы горят")
	_ok(in_day["ambient"] >= 0.6 and in_rain["ambient"] < in_day["ambient"], "днём в избе светло от окон, в дождь темнее")
	# --- день: свет определяет погода ---
	_ok(noon["sun"] >= 1.0 and noon_clear["sun"] >= 1.2, "ясно: жёсткое солнце >= 1.2: %.2f" % noon_clear["sun"])
	_ok(cloudy["sun"] <= noon_clear["sun"] * 0.3, "облачно: прямой свет не больше 30%% ясного (%.2f)" % cloudy["sun"])
	_ok(cloudy["ambient"] >= 1.5 and noon_clear["ambient"] >= 1.6, "днём рассеянный свет достаточный")
	var lum := func(o: Dictionary) -> float: return (o["sun"] * 0.7 + o["ambient"] * 0.3) * o["exposure"]
	var l_clear: float = lum.call(noon_clear)
	var l_cloud: float = lum.call(cloudy)
	var l_rain: float = lum.call(rain)
	var l_fog: float = lum.call(fog)
	_ok(l_clear > l_cloud * 1.15 and l_cloud > l_rain * 1.05, "яркость: ясно %.2f > облачно %.2f > дождь %.2f" % [l_clear, l_cloud, l_rain])
	_ok(l_fog < l_clear * 0.85, "туман темнее ясного: %.2f < %.2f" % [l_fog, l_clear])
	_ok(cloudy["exposure"] < noon_clear["exposure"] and rain["exposure"] < cloudy["exposure"] + 1e-6, "облачно: экспозиция ниже ясной")
	_ok(sunset["sun"] > 0.3 and sunset["sun"] < noon_clear["sun"], "закат: косое тёплое солнце слабее полуденного: %.2f" % sunset["sun"])
	var sd := LC.snow_estimate(noon)
	_ok(sd >= 0.75 and sd <= 0.93, "дневной снег яркий, но не клиппится: %.0f%% в 75..93%%" % (sd * 100.0))
	_ok(sd - sn >= 0.3, "день заметно светлее ночи на снегу: разница %.0f%%" % ((sd - sn) * 100.0))
	# клиппинг и границы экспозиции по всей сетке: время x снег x облачность x луна
	var worst := 0.0
	var worst_n := 0.0
	var emin := 99.0
	var emax := 0.0
	for h in range(0, 48):
		var hh := h * 0.5
		for sk in [0.35, 0.5, 1.0]:   # со снегом: без снега оценка снега смысла не имеет
			for cl in [0.0, 0.5, 1.0]:
				for mk in [0.0, 1.0]:
					var o := LC.calc(_e(hh), cl, 0.0, sk, false, mk)
					var v := LC.snow_estimate(o)
					worst = maxf(worst, v)
					emin = minf(emin, o["exposure"])
					emax = maxf(emax, o["exposure"])
					if o["d"] < 0.05:
						worst_n = maxf(worst_n, v)
					# монотонность: больше снега -> экспозиция не больше
					var o2 := LC.calc(_e(hh), cl, 0.0, minf(sk + 0.5, 1.0), false, mk)
					if o2["exposure"] > o["exposure"] + 1e-6:
						bad += 1
						print("FAIL экспозиция выросла со снегом, ч=", hh)
	_ok(worst <= 0.95, "снег нигде не выгорает (максимум %.0f%% <= 95%%)" % (worst * 100.0))
	_ok(worst_n <= 0.58, "снег нигде ночью не выше 58%% (максимум %.0f%%)" % (worst_n * 100.0))
	_ok(emin >= 0.2 and emax <= 1.9, "цель экспозиции ограничена: %.2f..%.2f <= 1.9" % [emin, emax])
	# --- факел и жирник легко доступны ---
	var IT = load("res://scripts/items.gd")
	var tc: Dictionary = IT.DEF["torch"]["craft"]
	_ok(not IT.DEF["torch"].has("station") and tc.size() <= 3 and int(tc.get("branch", 0)) <= 1, "факел делается без станции из жерди, смолы и лыка: %s" % str(tc))
	_ok(IT.DEF["oil_lamp"]["craft"].size() <= 2, "жирник — глина и лыко у огня")
	# шейдеры загружаются и содержат ночную переменную и затухание факела
	var wsh: Shader = load("res://shaders/paint/water.gdshader")
	var has_night := false
	for u in wsh.get_shader_uniform_list():
		if String(u["name"]) == "night":
			has_night = true
	_ok(has_night, "water.gdshader: uniform night")
	var gsh: Shader = load("res://shaders/paint/ground.gdshader")
	var has_soft := false
	for u in gsh.get_shader_uniform_list():
		if String(u["name"]) == "ramp_soft":
			has_soft = true
	_ok(has_soft, "ground.gdshader: uniform ramp_soft (плавный свет на снегу)")
	var ssh: Shader = load("res://shaders/sky.gdshader")
	var has_star := false
	for u in ssh.get_shader_uniform_list():
		if String(u["name"]) == "star_k":
			has_star = true
	_ok(has_star, "sky.gdshader: звёзды и луна (uniform star_k)")
	print("LIGHT_TEST bad=", bad)
	quit(1 if bad > 0 else 0)
