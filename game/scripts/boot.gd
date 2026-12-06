extends Control
## Стартовая сцена: меню до загрузки мира. Мир (main.tscn) создаётся только после выбора:
## «Продолжить» / «Новая игра». «Справка» и «Настройки» — те же панели, что в игре (guide.gd, settings.gd).

const UI = preload("res://scripts/ui_palette.gd")
const SHEET = preload("res://scripts/camp_ui.gd").Sheet
const INV = preload("res://scripts/inventory.gd")
const SV = preload("res://scripts/save.gd")
const MAIN_SCENE := "res://scenes/main.tscn"

var settings
var guide
var _sheet: Control
var _confirm := false
var _new_btn: Button
var _creative_seen := false
var _loading := false
var _bg: TextureRect

## Арт «по обложке», но обрезка почти вся снизу: надпись «Тайга» вверху всегда целая.
func _fit_bg() -> void:
	var vs := get_viewport_rect().size
	var tex: Vector2 = _bg.texture.get_size()
	var sc := maxf(vs.x / tex.x, vs.y / tex.y)
	var sz := tex * sc
	_bg.size = sz
	_bg.position = Vector2((vs.x - sz.x) * 0.5, -(sz.y - vs.y) * 0.1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	anchor_right = 1.0
	anchor_bottom = 1.0
	_bg = TextureRect.new()
	_bg.texture = load("res://assets/menu_bg.jpg")
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	get_viewport().size_changed.connect(_fit_bg)
	_fit_bg()
	settings = preload("res://scripts/settings.gd").new()
	add_child(settings)
	settings.gear.visible = false
	guide = preload("res://scripts/guide.gd").new()
	add_child(guide)
	guide.book.visible = false
	_creative_seen = settings.creative_mode
	_build()

func _process(_d: float) -> void:
	if _loading:
		return
	# Режим (обычный/творческий) выбирает слот сохранения: после настроек меню строится заново.
	var open: bool = settings.sheet.visible or guide.is_open()
	_sheet.visible = not open
	if not open and settings.creative_mode != _creative_seen:
		_creative_seen = settings.creative_mode
		_confirm = false
		_build()

func _slot_path() -> String:
	return SV.spath(settings.creative_mode)

func _build() -> void:
	if _sheet != null:
		_sheet.queue_free()
	# Кнопки под надписью «Тайга» на арте (она справа вверху): колонка в правой нижней части кадра.
	var box := VBoxContainer.new()
	_sheet = box
	box.anchor_left = 0.58
	box.anchor_right = 0.915
	box.anchor_top = 0.42
	box.anchor_bottom = 0.96
	box.add_theme_constant_override("separation", 10)
	box.clip_contents = true
	add_child(box)
	# выбор слота сохранения
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	for i in range(1, SV.SLOTS + 1):
		var sb := _btn(row, "Слот %d%s" % [i, " ●" if FileAccess.file_exists(SV.spath(settings.creative_mode, i)) else ""])
		sb.custom_minimum_size = Vector2(0, 62)
		sb.size_flags_vertical = Control.SIZE_FILL
		sb.add_theme_font_size_override("font_size", 28)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if SV.cur_slot() == i:
			sb.add_theme_color_override("font_color", Color(1, 0.9, 0.5, 1))
		sb.pressed.connect(func() -> void:
			SV.set_slot(i)
			_confirm = false
			_build())
	if FileAccess.file_exists(_slot_path()):
		_btn(box, "Продолжить").pressed.connect(func() -> void: _go(false))
		var l := Label.new()
		l.text = _save_info() + (" · творческий режим" if settings.creative_mode else "")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 22)
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 6)
		box.add_child(l)
	_new_btn = _btn(box, "Новая игра")
	_new_btn.pressed.connect(_new)
	_btn(box, "Справка").pressed.connect(guide.open)
	_btn(box, "Настройки").pressed.connect(settings.open)

## Полупрозрачная кнопка поверх арта: тёмная подложка и тонкая светлая рамка.
func _btn(parent: Control, t: String) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 78)
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 36)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.8, 1))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	b.add_theme_constant_override("outline_size", 6)
	for st: String in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		var a := 0.38 if st == "normal" else (0.5 if st == "hover" else 0.62)
		sb.bg_color = Color(0.05, 0.07, 0.05, a)
		sb.set_border_width_all(2)
		sb.border_color = Color(1, 1, 1, 0.45)
		sb.set_corner_radius_all(16)
		b.add_theme_stylebox_override(st, sb)
	parent.add_child(b)
	return b

func _save_info() -> String:
	var f := FileAccess.open(_slot_path(), FileAccess.READ)
	if f == null:
		return ""
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or not (d as Dictionary).has("main"):
		return ""
	var m: Dictionary = d["main"]
	var t := Time.get_datetime_string_from_unix_time(int(d.get("time", 0)), true)
	return "День %d, %02d:00 · сохранено %s" % [int(m.get("day", 1)), int(m.get("t_hours", 0)), t.substr(0, 16)]

func _new() -> void:
	if FileAccess.file_exists(_slot_path()) and not _confirm:
		_confirm = true
		_new_btn.text = "Точно? Слот сотрётся"
		return
	SV.delete_slot(settings.creative_mode)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var f := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	if f != null:
		f.store_string(str(rng.randi_range(1, 2147483646)))
		f.close()
	_go(true)

## Флаг читает main._core_setup: новая игра — без меню; продолжение — сразу загрузить сохранение.
func _go(is_new: bool) -> void:
	var f := FileAccess.open("user://pending_new_game.flag" if is_new else "user://pending_continue.flag", FileAccess.WRITE)
	if f != null:
		f.store_string("1")
		f.close()
	_loading = true
	_sheet.visible = false
	var l := Label.new()
	l.text = "Загрузка мира…"
	l.add_theme_font_size_override("font_size", 44)
	l.add_theme_color_override("font_color", UI.TEXT)
	l.anchor_left = 0.5
	l.anchor_right = 0.5
	l.anchor_top = 0.5
	l.anchor_bottom = 0.5
	l.offset_left = -300.0
	l.offset_right = 300.0
	l.offset_top = -40.0
	l.offset_bottom = 40.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(MAIN_SCENE)
