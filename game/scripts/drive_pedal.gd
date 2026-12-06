extends Control
## Сенсорная педаль/кнопка водителя: своя обработка касаний (как у джойстика), чтобы газ, тормоз и руль
## работали одновременно разными пальцами. Обычные Button в Godot получают только первое касание
## (эмуляция мыши), поэтому при зажатом джойстике они «молчали».
## kind: "gas" | "brake" | "exit". value 0..1 — степень нажатия (для педалей плавно догоняет цель).

signal activated          # только для kind == "exit": палец отпущен на кнопке

const UI = preload("res://scripts/ui_palette.gd")

var kind := "gas"
var caption := ""
var sub := ""
var value := 0.0
var pressed_now := false
var _touch := -1
var _target := 0.0
var _flash := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if e is InputEventScreenTouch:
		var st := e as InputEventScreenTouch
		if st.pressed and _touch == -1 and get_global_rect().has_point(st.position):
			_touch = st.index
			_press(st.position)
			get_viewport().set_input_as_handled()
		elif not st.pressed and st.index == _touch:
			_touch = -1
			_release(get_global_rect().has_point(st.position))
			get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and (e as InputEventScreenDrag).index == _touch:
		_press((e as InputEventScreenDrag).position)
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		# мышь — для запуска на компьютере (на телефоне эмулируется из касания, поэтому игнорируем, пока есть касание)
		var mb := e as InputEventMouseButton
		if DisplayServer.is_touchscreen_available():
			return
		if mb.pressed and _touch == -1 and get_global_rect().has_point(mb.position):
			_touch = -2
			_press(mb.position)
			get_viewport().set_input_as_handled()
		elif not mb.pressed and _touch == -2:
			_touch = -1
			_release(get_global_rect().has_point(mb.position))
			get_viewport().set_input_as_handled()
	elif e is InputEventMouseMotion and _touch == -2:
		_press((e as InputEventMouseMotion).position)

func _press(p: Vector2) -> void:
	pressed_now = true
	if kind == "exit":
		_target = 1.0
		return
	# педаль нажимается плавно: чем ниже палец (ближе к «носку»), тем сильнее
	var r := get_global_rect()
	var k := clampf((p.y - r.position.y) / maxf(r.size.y, 1.0), 0.0, 1.0)
	_target = clampf(0.35 + 0.65 * k, 0.35, 1.0)

func _release(inside: bool) -> void:
	pressed_now = false
	_target = 0.0
	if kind == "exit" and inside:
		_flash = 0.25
		activated.emit()

func release_all() -> void:
	_touch = -1
	pressed_now = false
	_target = 0.0
	value = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	var rate := 6.0 if _target > value else 9.0       # нажимается чуть медленнее, чем отпускается
	var nv := move_toward(value, _target, rate * delta)
	_flash = maxf(0.0, _flash - delta)
	if not is_equal_approx(nv, value) or _flash > 0.0 or visible:
		value = nv
		queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var down := value > 0.02 or _flash > 0.0
	var bg := UI.PANEL_PRESSED if down else UI.PANEL_SOFT
	bg.a = 0.82
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(26)
	sb.set_border_width_all(4)
	sb.border_color = UI.ACCENT_HI if down else UI.ACCENT
	sb.shadow_size = 8
	sb.shadow_color = Color(0, 0, 0, 0.35)
	draw_style_box(sb, r)
	var f := ThemeDB.fallback_font
	if kind != "exit":
		# рифлёная накладка педали: полосы, нажатая часть закрашена
		var inner := r.grow(-22.0)
		var fill := Rect2(inner.position.x, inner.end.y - inner.size.y * value, inner.size.x, inner.size.y * value)
		var col := UI.GOOD if kind == "gas" else UI.DANGER
		col.a = 0.55
		draw_rect(fill, col)
		var n := 7
		for i in n:
			var y := inner.position.y + inner.size.y * (float(i) + 0.5) / float(n)
			draw_line(Vector2(inner.position.x + 8, y), Vector2(inner.end.x - 8, y), Color(0, 0, 0, 0.30), 5.0)
	var fs := 40 if kind != "exit" else 34
	var tw := r.size.x - 16.0
	var cy := r.size.y * 0.5 + (fs * 0.35 if sub == "" else -6.0)
	draw_string_outline(f, Vector2(8, cy), caption, HORIZONTAL_ALIGNMENT_CENTER, tw, fs, 7, Color(0.1, 0.07, 0.04, 0.9))
	draw_string(f, Vector2(8, cy), caption, HORIZONTAL_ALIGNMENT_CENTER, tw, fs, UI.TEXT)
	if sub != "":
		draw_string_outline(f, Vector2(8, cy + 34.0), sub, HORIZONTAL_ALIGNMENT_CENTER, tw, 22, 5, Color(0.1, 0.07, 0.04, 0.9))
		draw_string(f, Vector2(8, cy + 34.0), sub, HORIZONTAL_ALIGNMENT_CENTER, tw, 22, UI.TEXT_MUTED)
