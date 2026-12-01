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

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	anchor_right = 1.0
	anchor_bottom = 1.0
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.09, 0.07)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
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
	return "user://creative_save.json" if settings.creative_mode else SV.PATH

func _build() -> void:
	if _sheet != null:
		_sheet.queue_free()
	var sh := SHEET.new()
	_sheet = sh
	sh.title = "Тайга"
	sh.info = "творческий режим" if settings.creative_mode else "землепроходец"
	sh.anchor_left = 0.5
	sh.anchor_right = 0.5
	sh.anchor_top = 0.5
	sh.anchor_bottom = 0.5
	sh.offset_left = -360.0
	sh.offset_right = 360.0
	sh.offset_top = -400.0
	sh.offset_bottom = 400.0
	add_child(sh)
	var y := 120.0
	if FileAccess.file_exists(_slot_path()):
		var c := _btn(sh, "Продолжить", y)
		c.pressed.connect(func() -> void: _go(false))
		y += 130.0
		var l := Label.new()
		l.text = _save_info()
		l.position = Vector2(60, y - 30)
		l.add_theme_font_size_override("font_size", 22)
		l.add_theme_color_override("font_color", UI.TEXT_MUTED)
		sh.add_child(l)
		y += 30.0
	_new_btn = _btn(sh, "Новая игра", y)
	_new_btn.pressed.connect(_new)
	y += 130.0
	_btn(sh, "Справка", y).pressed.connect(guide.open)
	y += 130.0
	_btn(sh, "Настройки", y).pressed.connect(settings.open)

func _btn(sh: Control, t: String, y: float) -> Button:
	var b := Button.new()
	b.text = t
	b.position = Vector2(60, y)
	b.size = Vector2(600, 110)
	b.focus_mode = Control.FOCUS_NONE
	INV.style_button(b, 40)
	sh.add_child(b)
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
		_new_btn.text = "Точно? Сохранение этого режима сотрётся"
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
