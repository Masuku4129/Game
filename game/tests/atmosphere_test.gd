extends SceneTree
## Туман, роса, иней (weather.atmo_targets): ясная тихая холодная ночь -> есть; ветер, дождь, облака, полдень -> нет;
## плавность за кадр, детерминизм, справочник, global uniform.
##   godot --headless --path . --script res://tests/atmosphere_test.gd
const W = preload("res://scripts/weather.gd")
var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
	else:
		print("ok:   ", msg)

## h, temp, wet, cloud, wind, precip, snow, ice, fogv, base
func _t(h: float, temp: float, wet: float, cloud: float, wind: float, precip: float = 0.0, snow: float = 0.0, ice: float = 0.0, fogv: float = 0.0, base: float = 5.0) -> Vector3:
	return W.atmo_targets(h, temp, wet, cloud, wind, precip, snow, ice, fogv, base)

func _run() -> void:
	# осень, ясная тихая ночь к рассвету, +3 °C, земля сырая: туман и роса есть, инея нет
	var a := _t(6.0, 3.0, 0.5, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0)
	_c(a.x > 0.35, "рассвет, ясно, тихо, +3: туман есть (%.2f)" % a.x)
	_c(a.y > 0.5, "рассвет, ясно, тихо, +3: роса есть (%.2f)" % a.y)
	_c(a.z == 0.0, "выше нуля иней не выпадает")
	# заморозок: иней, роса нет
	var f := _t(6.0, -6.0, 0.3, 0.05, 0.2)
	_c(f.z > 0.6, "заморозок ясно тихо: иней есть (%.2f)" % f.z)
	_c(f.y == 0.0, "в заморозок роса не выпадает")
	# ветер разгоняет всё
	var w := _t(6.0, 3.0, 0.5, 0.05, 1.6, 0.0, 0.0, 0.0, 0.0, 6.0)
	_c(w.x < 0.1 and w.y < 0.05, "сильный ветер: тумана и росы нет (%.2f, %.2f)" % [w.x, w.y])
	_c(_t(6.0, -6.0, 0.3, 0.05, 2.0).z < 0.2, "сильный ветер: инея почти нет")
	# дождь
	var r := _t(6.0, 6.0, 0.9, 0.9, 0.5, 0.8)
	_c(r.y == 0.0, "дождь: росы нет")
	_c(r.x < 0.35, "дождь: радиационного тумана нет (%.2f)" % r.x)
	_c(_t(6.0, -6.0, 0.3, 0.9, 0.5, 0.8).z == 0.0, "снегопад: инея нет")
	# облачная ночь: слабее
	var cl := _t(6.0, 3.0, 0.5, 0.95, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0)
	_c(cl.y < a.y * 0.4, "облачно: росы заметно меньше (%.2f < %.2f)" % [cl.y, a.y])
	_c(_t(6.0, -6.0, 0.3, 0.95, 0.2).z < f.z * 0.5, "облачно: инея меньше")
	# полдень
	var n := _t(13.0, 12.0, 0.5, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0)
	_c(n.x < 0.15 and n.y == 0.0 and n.z == 0.0, "полдень: ни тумана, ни росы, ни инея (%s)" % str(n))
	_c(_t(13.0, -5.0, 0.3, 0.05, 0.2).z < 0.2, "полдень в слабый мороз: иней растаял")
	_c(_t(13.0, -20.0, 0.2, 0.05, 0.2).z > 0.25, "полдень в лютый мороз: иней держится")
	# туман рассеивается к 10-11 ч
	_c(_t(9.0, 8.0, 0.5, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0).x < a.x, "к 9 ч туман слабее, чем на рассвете")
	_c(_t(11.0, 8.0, 0.5, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0).x < 0.1, "к 11 ч туман рассеялся")
	_c(_t(6.0, 3.0, 0.5, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0).x > _t(6.0, 3.0, 0.0, 0.05, 0.2, 0.0, 0.0, 0.0, 0.0, 6.0).x, "после дождя (сырая земля) туман гуще")
	# туманная погода всегда даёт туман, но не при шторме
	_c(_t(14.0, 8.0, 0.2, 0.6, 0.15, 0.0, 0.0, 0.0, 0.9).x > 0.6, "туманная погода: туман и днём")
	_c(_t(14.0, 14.0, 0.2, 1.0, 2.0, 1.0, 0.0, 0.0, 0.25).x < 0.3, "гроза: тумана мало")
	# летний тёплый день и ночь
	_c(_t(13.0, 24.0, 0.0, 0.0, 0.3, 0.0, 0.0, 0.0, 0.0, 20.0) == Vector3.ZERO, "жаркий полдень: ничего")
	# диапазон и детерминизм
	var ok := true
	var same := true
	for hh in range(0, 48):
		for tt in [-25.0, -8.0, -1.0, 2.0, 10.0, 25.0]:
			var h := float(hh) * 0.5
			var v := _t(h, tt, 0.5, 0.2, 0.4)
			if v.x < 0.0 or v.x > 1.0 or v.y < 0.0 or v.y > 1.0 or v.z < 0.0 or v.z > 1.0:
				ok = false
			if v != _t(h, tt, 0.5, 0.2, 0.4):
				same = false
	_c(ok, "значения в диапазоне 0..1")
	_c(same, "детерминизм: одни и те же входы дают те же значения")
	# плавность по времени: шаг 1 минута игрового времени не меняет цели скачком
	var jump := 0.0
	for tt in [-10.0, 3.0, 12.0]:
		var prev := _t(0.0, tt, 0.4, 0.1, 0.3)
		for m in range(1, 24 * 60):
			var cur := _t(float(m) / 60.0, tt, 0.4, 0.1, 0.3)
			jump = maxf(jump, maxf(absf(cur.x - prev.x), maxf(absf(cur.y - prev.y), absf(cur.z - prev.z))))
			prev = cur
	_c(jump < 0.02, "цели меняются плавно по часам (макс. шаг за игровую минуту %.4f)" % jump)
	_c(_t(23.999, -6.0, 0.3, 0.05, 0.2) .distance_to(_t(0.0, -6.0, 0.3, 0.05, 0.2)) < 0.02, "стык полуночи без скачка")

	# живая погода: сглаживание за кадр, global uniform, справочник, роса и одежда
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	var wt := 0
	while not scene.boot_done and wt < 4000:
		await process_frame
		wt += 1
	for i in 20:
		await process_frame
	var wx = scene.weather
	wx.next_change = 1.0e9
	scene.day_count = 6
	scene.t_hours = 6.0
	wx.cloud = 0.05; wx.t_cloud = 0.05; wx.precip = 0.0; wx.t_precip = 0.0
	wx.fogv = 0.0; wx.t_fog = 0.0; wx.wind = 0.2; wx.t_wind = 0.2; wx.wet = 0.5; wx.snow = 0.0; wx.ice = 0.0
	wx.dew_k = 0.0
	wx.frost_k = 0.0
	wx.mist = 0.0
	var maxd := 0.0
	var prev_dew := 0.0
	var prev_mist := 0.0
	for i in 400:
		wx.temp = 3.0
		wx.step(1.0 / 75.0 / 30.0)
		maxd = maxf(maxd, maxf(absf(wx.dew_k - prev_dew), absf(wx.mist - prev_mist)))
		prev_dew = wx.dew_k
		prev_mist = wx.mist
	_c(wx.dew_k > 0.0 and wx.mist > 0.0, "step: роса и туман растут от нуля (%.3f, %.3f)" % [wx.dew_k, wx.mist])
	_c(maxd < 0.005, "step: изменение за кадр мало (%.5f)" % maxd)
	_c(is_equal_approx(wx.fog_k, wx.mist), "fog_k совпадает с mist")
	# global uniform
	scene.push_atmo_globals()
	var gd: float = scene._g_dew   # отправленное в global uniform значение (в headless получить его из RenderingServer нельзя)
	_c(is_equal_approx(gd, wx.dew_k) or absf(gd - wx.dew_k) <= 0.004, "dew_k ушёл в global uniform")
	_c(ProjectSettings.has_setting("shader_globals/dew_k") and ProjectSettings.has_setting("shader_globals/frost_k"), "global uniform объявлены в project.godot")
	# сохранение
	var sv: Dictionary = wx.to_save()
	_c(sv.has("dew_k") and sv.has("frost_k") and sv.has("mist"), "сохранение содержит mist/dew_k/frost_k")
	# роса промачивает чуть-чуть
	var sur = scene.survival
	wx.dew_k = 1.0
	scene.hero.soaked = 0.0
	scene.hero.moving = true
	scene.hero.depth = 0.0
	scene.hero.position.y = 5.0
	var top := 0.0
	for i in 3000:
		sur.tick(0.1)
		top = maxf(top, float(scene.hero.soaked))
	_c(top > 0.03 and top <= 0.15, "роса: одежда чуть мокнет, но не больше 0,15 (%.3f)" % top)
	wx.dew_k = 0.0
	scene.hero.moving = false
	# справочник
	var GD = load("res://scripts/guide_data.gd")
	_c(GD.HOWTO.has("h_air") and GD.HOWTO["h_air"][0] == "Туман, роса и иней", "справочник: «Туман, роса и иней»")
	_c(load("res://scripts/guide.gd").ICON_ALIAS.has("h_air"), "справочник: значок страницы")
	print("ATMOSPHERE_TEST ", "OK" if fails == 0 else "FAIL %d" % fails)
	quit(1 if fails > 0 else 0)
