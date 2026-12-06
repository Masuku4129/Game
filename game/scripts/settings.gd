extends Control
## --- core: настройки (main.settings) — качество, предел кадров, громкость. ---
## Кнопка-шестерёнка справа вверху открывает лист-пергамент; игра на паузе, пока он открыт.
## Хранятся в user://settings.cfg. Пресеты (масштаб 3D, тени, дальность травы и мелкой растительности,
## число зверей с покадровой анимацией, плотность осадков):
##   Экономия — 60 % разрешения, 45 кадров, тени 1024 на 22 м, трава 1 клетка, мелочь на 70 %, звери 6, осадки 50 %;
##   Баланс   — 75 %, 60 кадров, тени 2048 на 32 м, трава 2 клетки (как раньше), звери 12, осадки 100 %;
##   Качество — 90 %, 60 кадров, тени 4096 на 40 м, звери 24.
## Предел кадров (30/45/60/90/120) — отдельно; на экране 120 Гц без предела телефон греется вдвое.
## Тепловой регулятор (scripts/thermal.gd): по накопленной нагрузке ступенчато и плавно снижает разрешение, тени, число зверей
## с анимацией, осадки и дальность травы (уровень 0–3 в листе настроек); возвращает при паузе/простое.
## Если средний кадр дольше 20 мс 10 секунд подряд — один раз предлагается «Экономия» (не навязывается).

var CFG_OVERRIDE := ""   # для тестов
const CFG := "user://settings.cfg"
const FPS_OPTIONS := [30, 45, 60, 90, 120]
const UI = preload("res://scripts/ui_palette.gd")
const SHEET = preload("res://scripts/camp_ui.gd").Sheet
const INV = preload("res://scripts/inventory.gd")
const PRESETS := [
	{"name": "Экономия", "scale": 0.7, "msaa": 0, "fps": 45, "shadow": 1024, "sh_dist": 22.0, "glow": false, "anim_n": 6, "grass_rad": 1, "veg_k": 0.7, "precip": 0.5, "info": "Меньше нагрев и расход батареи"},
	{"name": "Баланс", "scale": 0.85, "msaa": 0, "fps": 60, "shadow": 1536, "sh_dist": 28.0, "glow": true, "anim_n": 12, "grass_rad": 2, "veg_k": 1.0, "precip": 1.0, "info": "Плавно и в меру прохладно"},
	{"name": "Качество", "scale": 1.0, "msaa": 1, "fps": 60, "shadow": 3072, "sh_dist": 36.0, "glow": true, "anim_n": 16, "grass_rad": 2, "veg_k": 1.0, "precip": 1.0, "info": "Чётче картинка, телефон греется"},
]

var main: Node3D
var preset := 1
var fps := 60
var volume := 0.8
var sfx_volume := 1.0   # шина SFX (разовые звуки, шаги, звери)
var amb_volume := 1.0   # шина Ambient (фон мира)
var creative_mode := false
var creative_btn: Button
var menu_btn: Button
var gear: Button
var sheet: Control
var _q_btns: Array = []
var _f_btns: Array = []
var _vol: HSlider
var _vol_lbl: Label
var _sfx_sl: HSlider
var _amb_sl: HSlider
var _info: Label
var _was_paused := false
var adaptive_scale := 1.0
var _adaptive_low_t := 0.0
var _adaptive_high_t := 0.0
var _adaptive_frame_ms := 16.7
const THERMAL = preload("res://scripts/thermal.gd")
var thermal = THERMAL.new()
var thermal_on := true
var _thermal_lbl: Label
var _last_input_ms := 0
var _th_scale := 1.0     # применённые (квантованные) тепловые множители
var _th_shadow := 1.0
var _th_anim := 1.0
var _th_precip := 1.0
var _th_veg := 1.0
var _th_grass_drop := false
var _hint_acc := 0.0
var _hint_n := 0
var _hint_sum := 0.0
var hint_shown := false

class GearBtn extends Button:
	var kind := "gear"   # gear | book
	func _ready() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 4.0
		draw_circle(c + Vector2(3, 4), r, Color(0, 0, 0, 0.3))
		draw_circle(c, r, UI.PANEL_SOFT if not is_pressed() else UI.PANEL_HOVER)
		draw_arc(c, r - 3.0, 0.0, TAU, 40, UI.ACCENT, 3.0, true)
		var lc := Color(0.95, 0.88, 0.7)
		if kind == "gear":
			for k in 8:
				var a := TAU * k / 8.0
				draw_line(c + Vector2(cos(a), sin(a)) * r * 0.3, c + Vector2(cos(a), sin(a)) * r * 0.62, lc, r * 0.2)
			draw_circle(c, r * 0.42, lc)
			draw_circle(c, r * 0.18, UI.PANEL)
		else:
			# раскрытая книга
			var w := r * 0.62
			var h := r * 0.42
			draw_colored_polygon(PackedVector2Array([c + Vector2(-w, -h * 0.8), c + Vector2(0, -h * 0.55), c + Vector2(0, h), c + Vector2(-w, h * 0.75)]), lc)
			draw_colored_polygon(PackedVector2Array([c + Vector2(w, -h * 0.8), c + Vector2(0, -h * 0.55), c + Vector2(0, h), c + Vector2(w, h * 0.75)]), lc.darkened(0.08))
			for k in 3:
				var y := -h * 0.35 + k * h * 0.38
				draw_line(c + Vector2(-w * 0.8, y), c + Vector2(-w * 0.15, y + h * 0.12), UI.TEXT_MUTED, 2.0)
				draw_line(c + Vector2(w * 0.15, y + h * 0.12), c + Vector2(w * 0.8, y), Color(0.4, 0.28, 0.16), 2.0)
			draw_line(c + Vector2(0, -h * 0.55), c + Vector2(0, h), Color(0.3, 0.2, 0.1), 2.5)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load()
	if main != null:
		main.creative_mode = creative_mode
	gear = GearBtn.new()
	_corner(gear, -126.0)
	gear.pressed.connect(toggle)
	add_child(gear)
	_build_sheet()
	apply()

## Кнопка справа вверху под часами (x — отступ от правого края).
func _corner(b: Control, x: float) -> void:
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.offset_left = x
	b.offset_right = x + 104.0
	b.offset_top = 96.0
	b.offset_bottom = 200.0

func _cfg_path() -> String:
	return CFG if CFG_OVERRIDE == "" else CFG_OVERRIDE

func _load() -> void:
	var c := ConfigFile.new()
	if c.load(_cfg_path()) == OK:
		preset = clampi(int(c.get_value("video", "preset", 1)), 0, 2)
		fps = int(c.get_value("video", "fps", 60))
		if not FPS_OPTIONS.has(fps):
			fps = 60
		volume = clampf(float(c.get_value("audio", "volume", 0.8)), 0.0, 1.0)
		sfx_volume = clampf(float(c.get_value("audio", "sfx", 1.0)), 0.0, 1.0)
		amb_volume = clampf(float(c.get_value("audio", "amb", 1.0)), 0.0, 1.0)
		creative_mode = bool(c.get_value("game", "creative_mode", false))
	else:
		fps = 60

func _store() -> void:
	var c := ConfigFile.new()
	c.set_value("video", "preset", preset)
	c.set_value("video", "fps", fps)
	c.set_value("audio", "volume", volume)
	c.set_value("audio", "sfx", sfx_volume)
	c.set_value("audio", "amb", amb_volume)
	c.set_value("game", "creative_mode", creative_mode)
	c.save(_cfg_path())

## Применить всё к движку.
func apply() -> void:
	var p: Dictionary = PRESETS[preset]
	if OS.get_environment("PERF") == "":
		Engine.max_fps = fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	var vp := get_viewport()
	# FSR в Godot 4.3 есть только в Forward+; у мобильного рендера — билинейное масштабирование
	var method := String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "mobile"))
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if method == "forward_plus" else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = maxf(0.5, float(p["scale"]) * adaptive_scale * _th_scale)
	# MSAA 2× дёшев на тайловых GPU телефона и убирает «лесенку» на ветках и краях, не размывая картинку
	vp.msaa_3d = Viewport.MSAA_2X if int(p.get("msaa", 0)) > 0 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if int(p.get("msaa", 0)) > 0 else Viewport.SCREEN_SPACE_AA_FXAA   # FXAA дешевле MSAA на полном экране
	RenderingServer.directional_shadow_atlas_set_size(int(p["shadow"]), true)
	if main != null:
		if main.sun != null:
			main.sun.directional_shadow_max_distance = float(p["sh_dist"]) * _th_shadow
		if main.env != null:
			main.env.glow_enabled = bool(p["glow"])
		if main.animals != null:
			main.animals.anim_full_n = maxi(3, int(round(float(p["anim_n"]) * _th_anim)))
		if main.weather != null:
			main.weather.precip_k = float(p["precip"]) * _th_precip
		main.apply_range_quality(float(p["veg_k"]) * _th_veg, maxi(1, int(p["grass_rad"]) - (1 if _th_grass_drop else 0)))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	if main != null and main.get("sfx") != null:
		main.sfx.apply_volumes()
	_refresh()

# ---------- лист ----------

func _build_sheet() -> void:
	sheet = SHEET.new()
	sheet.title = "Настройки"
	sheet.anchor_left = 0.5
	sheet.anchor_right = 0.5
	sheet.anchor_top = 0.5
	sheet.anchor_bottom = 0.5
	sheet.offset_left = -470.0
	sheet.offset_right = 470.0
	sheet.offset_top = -430.0
	sheet.offset_bottom = 430.0
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet.visible = false
	add_child(sheet)
	_label("Качество", Vector2(40, 110), 30)
	for i in 3:
		var b := _btn(String(PRESETS[i]["name"]), Rect2(40 + i * 290, 150, 275, 84), 26)
		b.pressed.connect(_set_preset.bind(i))
		_q_btns.append(b)
	_info = _label("", Vector2(40, 244), 22)
	_label("Предел кадров", Vector2(40, 300), 30)
	for i in FPS_OPTIONS.size():
		var b2 := _btn("%d" % FPS_OPTIONS[i], Rect2(40 + i * 172, 340, 160, 80), 26)
		b2.pressed.connect(_set_fps.bind(FPS_OPTIONS[i]))
		_f_btns.append(b2)
	_label("Громкость", Vector2(40, 450), 30)
	_vol = HSlider.new()
	_vol.min_value = 0
	_vol.max_value = 100
	_vol.step = 5
	_vol.position = Vector2(260, 450)
	_vol.size = Vector2(480, 50)
	_vol.focus_mode = Control.FOCUS_NONE
	var gr := StyleBoxFlat.new()
	gr.bg_color = Color(0.46, 0.31, 0.18)
	gr.content_margin_top = 8
	gr.content_margin_bottom = 8
	_vol.add_theme_stylebox_override("slider", gr)
	var ga := StyleBoxFlat.new()
	ga.bg_color = Color(0.72, 0.3, 0.12)
	_vol.add_theme_stylebox_override("grabber_area", ga)
	_vol.add_theme_stylebox_override("grabber_area_highlight", ga)
	_vol.value_changed.connect(_set_vol)
	sheet.add_child(_vol)
	_vol_lbl = _label("", Vector2(770, 450), 28)
	_label("Эффекты", Vector2(40, 506), 26)
	_sfx_sl = _slider(Vector2(260, 506), gr, ga)
	_sfx_sl.value_changed.connect(_set_sfx_vol)
	_label("Фон мира", Vector2(40, 560), 26)
	_amb_sl = _slider(Vector2(260, 560), gr, ga)
	_amb_sl.value_changed.connect(_set_amb_vol)
	var sv := _btn("Сохранить игру", Rect2(40, 650, 420, 84), 28)
	sv.pressed.connect(_save_now)
	var cl := _btn("Закрыть", Rect2(480, 650, 420, 84), 28)
	cl.pressed.connect(close)
	_thermal_lbl = _label(thermal_text(), Vector2(40, 616), 21)
	creative_btn = _btn(_creative_text(), Rect2(40, 750, 860, 68), 24)
	creative_btn.pressed.connect(_toggle_creative_mode)
	menu_btn = _btn("Выйти в главное меню (с сохранением)", Rect2(40, 830, 860, 68), 24)
	menu_btn.pressed.connect(_to_main_menu)
	sheet.offset_top = -470.0
	sheet.offset_bottom = 470.0

func _slider(p: Vector2, gr: StyleBox, ga: StyleBox) -> HSlider:
	var h := HSlider.new()
	h.min_value = 0
	h.max_value = 100
	h.step = 5
	h.position = p
	h.size = Vector2(480, 44)
	h.focus_mode = Control.FOCUS_NONE
	h.add_theme_stylebox_override("slider", gr)
	h.add_theme_stylebox_override("grabber_area", ga)
	h.add_theme_stylebox_override("grabber_area_highlight", ga)
	sheet.add_child(h)
	return h

func _label(t: String, p: Vector2, fs: int) -> Label:
	var l := Label.new()
	l.text = t
	l.position = p
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", UI.TEXT)
	sheet.add_child(l)
	return l

func _btn(t: String, r: Rect2, fs: int) -> Button:
	var b := Button.new()
	b.text = t
	b.position = r.position
	b.size = r.size
	b.focus_mode = Control.FOCUS_NONE
	INV.style_button(b, fs)
	sheet.add_child(b)
	return b

func _refresh() -> void:
	if sheet == null:
		return
	if creative_btn != null:
		creative_btn.text = _creative_text()
	if menu_btn != null:
		menu_btn.visible = main != null
	for i in _q_btns.size():
		(_q_btns[i] as Button).modulate = Color(1, 1, 1) if i == preset else Color(1, 1, 1, 0.55)
	for i in _f_btns.size():
		(_f_btns[i] as Button).modulate = Color(1, 1, 1) if FPS_OPTIONS[i] == fps else Color(1, 1, 1, 0.55)
	_info.text = "%s · 3D %d%% разрешения · тени %d" % [PRESETS[preset]["info"], int(float(PRESETS[preset]["scale"]) * 100.0), int(PRESETS[preset]["shadow"])]
	if _thermal_lbl != null:
		_thermal_lbl.text = thermal_text()
	_vol.set_value_no_signal(round(volume * 100.0))
	_vol_lbl.text = "%d%%" % int(round(volume * 100.0))
	if _sfx_sl != null:
		_sfx_sl.set_value_no_signal(round(sfx_volume * 100.0))
		_amb_sl.set_value_no_signal(round(amb_volume * 100.0))

func _set_preset(i: int) -> void:
	preset = i
	fps = int(PRESETS[i]["fps"])
	_store()
	apply()

func _set_fps(v: int) -> void:
	fps = v
	_store()
	apply()

func _set_vol(v: float) -> void:
	volume = v / 100.0
	_store()
	apply()

func _set_sfx_vol(v: float) -> void:
	sfx_volume = v / 100.0
	_store()
	apply()

func _set_amb_vol(v: float) -> void:
	amb_volume = v / 100.0
	_store()
	apply()

func _creative_text() -> String:
	return "Творческий режим: %s" % ("включён" if creative_mode else "выключен")

func _toggle_creative_mode() -> void:
	creative_mode = not creative_mode
	if main != null:
		main.creative_mode = creative_mode
	_store()
	if creative_btn != null:
		creative_btn.text = _creative_text()
	if main != null:
		main._say("Творческий режим включён" if creative_mode else "Обычный режим включён")

func _to_main_menu() -> void:
	if main == null or get_tree() == null:
		return
	if main.saver != null:
		main.saver.enabled = true
		main.saver.save_game()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/boot.tscn")

func _save_now() -> void:
	if main != null and main.saver != null:
		main.saver.enabled = true
		var ok: bool = main.saver.save_game()
		main._say("Игра сохранена" if ok else "Сейчас не сохранить")

func is_open() -> bool:
	return sheet.visible

func toggle() -> void:
	if sheet.visible:
		close()
	else:
		open()

func open() -> void:
	_refresh()
	sheet.visible = true
	_was_paused = get_tree().paused
	get_tree().paused = true

func close() -> void:
	sheet.visible = false
	get_tree().paused = _was_paused

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	_thermal_tick(delta)
	_adaptive_tick(delta)
	_hint_tick(delta)
	var inv_open: bool = main.inventory != null and (main.inventory.is_open() or main.hero.pack_stage != "")
	gear.visible = not inv_open and main.hero.state != "dead" and not main.driving_now()

func _adaptive_tick(delta: float) -> void:
	# Адаптация только по фактическому frame time: это не датчик температуры и
	# не заменяет длительный тепловой тест на физическом Samsung.
	if OS.get_environment("PERF") != "" or get_tree().paused:
		return
	var target_ms := 1000.0 / float(maxi(fps, 30))
	var frame_ms := delta * 1000.0
	# Faster response to sustained frame pressure; resolution is the only
	# adaptive graphics variable, never content/population/object counts.
	_adaptive_frame_ms = lerpf(_adaptive_frame_ms, frame_ms, minf(1.0, delta * 4.0))
	if _adaptive_frame_ms > target_ms * 1.08:
		_adaptive_low_t += delta
		_adaptive_high_t = 0.0
	elif _adaptive_frame_ms < target_ms * 0.94:
		_adaptive_high_t += delta
		_adaptive_low_t = 0.0
	else:
		_adaptive_low_t = maxf(0.0, _adaptive_low_t - delta * 0.35)
		_adaptive_high_t = maxf(0.0, _adaptive_high_t - delta * 0.35)
	var changed := false
	if _adaptive_low_t >= 1.5 and adaptive_scale > 0.78:
		adaptive_scale = maxf(0.78, adaptive_scale - 0.03)
		_adaptive_low_t = 0.0
		changed = true
	elif _adaptive_high_t >= 5.0 and adaptive_scale < 1.0:
		adaptive_scale = minf(1.0, adaptive_scale + 0.015)
		_adaptive_high_t = 0.0
		changed = true
	if changed:
		get_viewport().scaling_3d_scale = maxf(0.5, float(PRESETS[preset]["scale"]) * adaptive_scale * _th_scale)

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventKey or e is InputEventMouseButton:
		_last_input_ms = Time.get_ticks_msec()

func thermal_text() -> String:
	return "Тепловой уровень: %d из 3%s" % [thermal.level, " · нагрузка снижена" if thermal.level > 0 else " · полное качество"]

## Тепловой регулятор (scripts/thermal.gd). Работает и на паузе (остывание), применяет
## множители только при заметном изменении (квант), чтобы не пересоздавать буферы каждый кадр.
func _thermal_tick(delta: float) -> void:
	if not thermal_on or OS.get_environment("PERF") != "":
		return
	var rest: bool = get_tree().paused or (main.inventory != null and main.inventory.is_open())
	var target_ms := 1000.0 / float(maxi(fps, 30))
	var pressure := clampf((_adaptive_frame_ms / target_ms - 0.8) / 0.4, 0.0, 1.0)
	var age := float(Time.get_ticks_msec() - _last_input_ms) / 1000.0
	var lvl_before: int = thermal.level
	thermal.tick(delta, preset, fps, rest, pressure, age)
	if thermal_apply() or lvl_before != thermal.level:
		_refresh()

## Применить квантованные множители; true, если что-то изменилось.
func thermal_apply() -> bool:
	var ns := snappedf(thermal.k_scale(), 0.02)
	var nsh := snappedf(thermal.k_shadow(), 0.05)
	var na := snappedf(thermal.k_anim(), 0.05)
	var np := snappedf(thermal.k_precip(), 0.05)
	var nv := snappedf(thermal.k_veg(), 0.025)
	var gd: bool = thermal.grass_drop(_th_grass_drop)
	if is_equal_approx(ns, _th_scale) and is_equal_approx(nsh, _th_shadow) and is_equal_approx(na, _th_anim) \
			and is_equal_approx(np, _th_precip) and is_equal_approx(nv, _th_veg) and gd == _th_grass_drop:
		return false
	_th_scale = ns
	_th_shadow = nsh
	_th_anim = na
	_th_precip = np
	_th_veg = nv
	_th_grass_drop = gd
	apply()
	return true

## Подсказка «Экономия»: средний кадр > 20 мс за 10 с (только при пределе от 45 кадров, не на паузе, один раз).
func _hint_tick(delta: float) -> void:
	if hint_shown or preset == 0 or fps < 45 or get_tree().paused or OS.get_environment("PERF") != "":
		return
	_hint_acc += delta
	_hint_n += 1
	_hint_sum += delta
	if _hint_acc < 10.0:
		return
	var avg_ms := _hint_sum / float(maxi(_hint_n, 1)) * 1000.0
	_hint_acc = 0.0
	_hint_n = 0
	_hint_sum = 0.0
	if avg_ms > 20.0:
		hint_shown = true
		main._say("Тяжело идёт? В настройках есть режим «Экономия»: меньше нагрев")
