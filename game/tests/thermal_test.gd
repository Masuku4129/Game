extends SceneTree
## Тепловой регулятор (scripts/thermal.gd + settings.gd): симуляция времени без рендера.
## Проверяет: уровни по пресетам за разумное время, плавность (нет скачков множителей),
## возврат при паузе/простое, применение к настройкам (разрешение, тени, звери, осадки, трава).
const TH = preload("res://scripts/thermal.gd")
const SettingsScript = preload("res://scripts/settings.gd")
const AnimalsScript = preload("res://scripts/animals.gd")

class MockWeather extends Node:
	var precip_k := 1.0

class MockMain extends Node3D:
	var animals = null
	var weather = MockWeather.new()
	var sun := DirectionalLight3D.new()
	var env := Environment.new()
	var hero = null
	var inventory = null
	var creative_mode := false
	var saver = null
	var range_k := 0.0
	var grass := 0
	func apply_range_quality(k: float, g: int) -> void:
		range_k = k
		grass = g

var ok := true

func check(c: bool, msg: String) -> void:
	if not c:
		ok = false
		print("FAIL ", msg)

## Игра preset/fps minutes минут при давлении pressure; возвращает время (мин) до уровней 1..3 (-1 — не достигнут).
func sim(preset: int, fps: int, minutes: float, pressure: float) -> Array:
	var t := TH.new()
	var reach := [-1.0, -1.0, -1.0]
	var prev_scale := 1.0
	var max_step := 0.0
	var s := 0.0
	while s < minutes * 60.0:
		t.tick(1.0 / 30.0, preset, fps, false, pressure, 0.0)
		s += 1.0 / 30.0
		for l in 3:
			if reach[l] < 0.0 and t.level > l:
				reach[l] = s / 60.0
		max_step = maxf(max_step, absf(t.k_scale() - prev_scale))
		prev_scale = t.k_scale()
	return [reach, max_step, t]

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var eco: Array = sim(0, 45, 120.0, 0.0)
	var bal: Array = sim(1, 60, 120.0, 0.0)
	var qua: Array = sim(2, 60, 120.0, 0.0)
	var qhot: Array = sim(2, 60, 120.0, 1.0)
	print("THERMAL минуты до уровней 1/2/3: Экономия45 ", eco[0], " Баланс60 ", bal[0], " Качество60 ", qua[0], " Качество60+давление ", qhot[0])
	check(eco[2].level == 0, "Экономия не должна нагревать выше 0, level=%d" % eco[2].level)
	check(bal[2].level >= 1 and bal[2].level <= 2, "Баланс за 2 ч: 1..2, level=%d" % bal[2].level)
	check(qua[0][0] > 6.0 and qua[0][0] < 15.0, "Качество: уровень 1 за 6..15 мин, %.1f" % qua[0][0])
	check(qua[2].level == 3, "Качество за 2 ч: уровень 3")
	check(qhot[0][0] < qua[0][0], "давление ускоряет нагрев")
	check(float(qua[1]) < 0.002, "плавность: скачок k_scale за кадр %.5f" % qua[1])
	# 90/120 Гц греют быстрее
	var q120: Array = sim(2, 120, 60.0, 0.0)
	check(q120[0][0] < qua[0][0], "120 fps греет быстрее 60")
	# возврат: пауза 8 мин с уровня 3 -> ниже; затем простой
	var t: RefCounted = qua[2]
	var h0: float = t.heat
	for i in 8 * 60 * 30:
		t.tick(1.0 / 30.0, 2, 60, true, 0.0, 0.0)
	check(t.heat < h0 * 0.2 and t.level <= 1, "пауза 8 мин: heat %.1f -> %.1f, level %d" % [h0, t.heat, t.level])
	var t2: RefCounted = sim(2, 60, 40.0, 0.0)[2]
	var lv: int = t2.level
	for i in 4 * 60 * 30:
		t2.tick(1.0 / 30.0, 2, 60, false, 0.0, 60.0)   # простой без ввода
	check(t2.heat < 60.0, "простой охлаждает: heat %.1f" % t2.heat)
	check(lv >= 2, "через 40 мин Качество >= 2, level %d" % lv)
	# гистерезис: heat у порога не дребезжит
	var t3 := TH.new()
	t3.heat = 29.9
	var flips := 0
	var last := t3.level
	for i in 3000:
		t3.heat = 30.0 + sin(float(i) * 0.3) * 1.5
		t3.tick(0.0, 1, 60, true, 0.0, 0.0)
		if t3.level != last:
			flips += 1
			last = t3.level
	check(flips <= 1, "гистерезис: переключений %d" % flips)
	# интеграция с настройками
	var mm := MockMain.new()
	mm.animals = AnimalsScript.new()
	root.add_child(mm)
	mm.add_child(mm.animals)
	mm.add_child(mm.weather)
	var st: Node = SettingsScript.new()
	st.CFG_OVERRIDE = "user://settings_thermal_test.cfg"
	st.main = mm
	root.add_child(st)
	await process_frame
	st.call("_set_preset", 2)
	var base_scale: float = root.scaling_3d_scale
	var base_sh: float = mm.sun.directional_shadow_max_distance
	var base_anim: int = mm.animals.anim_full_n
	check(st.thermal.level == 0 and st.thermal_text().contains("0 из 3"), "старт: уровень 0")
	st.thermal.heat = 90.0
	st.thermal.level = 3
	st.thermal.blend = 3.0
	st.call("thermal_apply")
	check(root.scaling_3d_scale < base_scale * 0.8, "уровень 3: разрешение %.3f -> %.3f" % [base_scale, root.scaling_3d_scale])
	check(mm.sun.directional_shadow_max_distance < base_sh * 0.6, "уровень 3: тени")
	check(mm.animals.anim_full_n < base_anim and mm.animals.anim_full_n >= 3, "уровень 3: anim_n %d" % mm.animals.anim_full_n)
	check(mm.weather.precip_k < 0.6 and mm.grass == 1 and mm.range_k < 0.9, "уровень 3: трава %d, мелочь %.2f" % [mm.grass, mm.range_k])
	check(st.thermal_text().contains("3 из 3"), "строка уровня 3")
	print("THERMAL level3: scale ", base_scale, "->", root.scaling_3d_scale, " shadow ", base_sh, "->", mm.sun.directional_shadow_max_distance, " anim ", base_anim, "->", mm.animals.anim_full_n)
	# возврат
	st.thermal.heat = 0.0
	st.thermal.level = 0
	st.thermal.blend = 0.0
	st.call("thermal_apply")
	check(is_equal_approx(root.scaling_3d_scale, base_scale) and mm.animals.anim_full_n == base_anim and mm.grass == 2, "возврат к полному качеству")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings_thermal_test.cfg"))
	print("THERMAL_TEST ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
