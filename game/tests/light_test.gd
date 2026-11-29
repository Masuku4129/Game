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
	var night := LC.calc(_e(1.0), 0.1, 0.0, 1.0)
	var night_clear := LC.calc(_e(1.0), 0.1, 0.0, 0.0)
	var evening := LC.calc(_e(20.68), 0.2, 0.0, 1.0)
	var noon := LC.calc(_e(12.5), 0.05, 0.0, 1.0)
	var noon_clear := LC.calc(_e(13.0), 0.1, 0.0, 0.0)
	var cloudy := LC.calc(_e(14.0), 0.9, 0.0, 0.0)
	# ночь
	_ok(night["sun"] == 0.0, "ночью солнца нет")
	_ok(night["moon"] <= 0.45, "луна мягкая: %.2f <= 0.45" % night["moon"])
	_ok(night["ambient"] <= 2.2, "рассеянный свет ночью не выше дневного: %.2f" % night["ambient"])
	_ok(night["torch"] <= 2.2 and night["torch"] >= 1.2, "факел тёплый и заметный, но не прожектор: %.2f" % night["torch"])
	_ok(night_clear["torch"] >= 2.0, "без снега факел на полную: %.2f" % night_clear["torch"])
	_ok(night["glow_threshold"] >= 1.4, "bloom ночью только от огня (порог %.2f >= 1.4)" % night["glow_threshold"])
	_ok(night["night"] > 0.99 and noon["night"] < 0.01, "ночная переменная для воды: ночь %.2f, день %.2f" % [night["night"], noon["night"]])
	var sn := LC.snow_estimate(night)
	var snt := LC.snow_estimate(night, true)
	_ok(sn <= 0.58, "ночной снег (луна) синевато-серый, не выше 58%%: %.0f%%" % (sn * 100.0))
	_ok(snt <= 0.78, "ночной снег у факела не выше 78%%: %.0f%%" % (snt * 100.0))
	_ok(LC.snow_estimate(evening) <= 0.58, "вечерний снег не выше 58%%: %.0f%%" % (LC.snow_estimate(evening) * 100.0))
	_ok(night_clear["exposure"] >= 1.6, "без снега ночь читаемая (экспозиция %.2f >= 1.6)" % night_clear["exposure"])
	# день
	_ok(noon["sun"] >= 1.0 and noon_clear["sun"] >= 1.0, "днём солнце >= 1.0")
	_ok(noon["ambient"] >= 1.4 and noon_clear["ambient"] >= 1.8, "днём рассеянный свет достаточный")
	_ok(cloudy["ambient"] >= 1.8 and cloudy["sun"] >= 0.3, "в пасмурный день не темно")
	var sd := LC.snow_estimate(noon)
	_ok(sd >= 0.75 and sd <= 0.93, "дневной снег яркий, но не клиппится: %.0f%% в 75..93%%" % (sd * 100.0))
	_ok(sd - sn >= 0.3, "день заметно светлее ночи на снегу: разница %.0f%%" % ((sd - sn) * 100.0))
	# клиппинг по всей сетке: время x снег x облачность
	var worst := 0.0
	var worst_n := 0.0
	for h in range(0, 48):
		var hh := h * 0.5
		for sk in [0.35, 0.5, 1.0]:   # со снегом: без снега оценка снега смысла не имеет
			for cl in [0.0, 0.5, 1.0]:
				var o := LC.calc(_e(hh), cl, 0.0, sk)
				var v := LC.snow_estimate(o)
				worst = maxf(worst, v)
				if o["d"] < 0.05:
					worst_n = maxf(worst_n, v)
				# монотонность: больше снега -> экспозиция не больше
				var o2 := LC.calc(_e(hh), cl, 0.0, minf(sk + 0.5, 1.0))
				if o2["exposure"] > o["exposure"] + 1e-6:
					bad += 1
					print("FAIL экспозиция выросла со снегом, ч=", hh)
	_ok(worst <= 0.95, "снег нигде не выгорает (максимум %.0f%% <= 95%%)" % (worst * 100.0))
	_ok(worst_n <= 0.58, "снег нигде ночью не выше 58%% (максимум %.0f%%)" % (worst_n * 100.0))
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
	print("LIGHT_TEST bad=", bad)
	quit(1 if bad > 0 else 0)
