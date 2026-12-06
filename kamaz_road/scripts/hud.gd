extends CanvasLayer
## Сенсорный интерфейс: руль (◀ ▶), газ, тормоз, реверс, спидометр, полоса пути до точки.
var steer := 0.0
var gas := 0.0
var brake := 0.0
var reverse_toggled := false
signal reverse_pressed
var _l: Button
var _r: Button
var _g: Button
var _b: Button
var _rev: Button
var _info: Label
var _msg: Label
var _bar: ProgressBar

func _mk(txt: String, pos: Vector2, sz: Vector2) -> Button:
	var b := Button.new()
	b.text = txt
	b.position = pos
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	b.add_theme_font_size_override("font_size", 56)
	b.modulate = Color(1, 1, 1, 0.55)
	add_child(b)
	return b

func _ready() -> void:
	var W := 1920.0
	var H := 864.0
	_l = _mk("◀", Vector2(40, H - 260), Vector2(230, 220))
	_r = _mk("▶", Vector2(290, H - 260), Vector2(230, 220))
	_b = _mk("СТОП", Vector2(W - 640, H - 220), Vector2(240, 180))
	_g = _mk("ГАЗ", Vector2(W - 380, H - 300), Vector2(330, 260))
	_rev = _mk("Вперёд", Vector2(W - 380, 30), Vector2(330, 90))
	_rev.add_theme_font_size_override("font_size", 40)
	_rev.pressed.connect(func(): reverse_pressed.emit())
	_info = Label.new()
	_info.position = Vector2(40, 24)
	_info.add_theme_font_size_override("font_size", 40)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 8)
	add_child(_info)
	_bar = ProgressBar.new()
	_bar.position = Vector2(W / 2 - 400, 24)
	_bar.size = Vector2(800, 22)
	_bar.show_percentage = false
	add_child(_bar)
	_msg = Label.new()
	_msg.position = Vector2(0, H / 2 - 120)
	_msg.size = Vector2(W, 200)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_size_override("font_size", 72)
	_msg.add_theme_color_override("font_outline_color", Color.BLACK)
	_msg.add_theme_constant_override("outline_size", 12)
	add_child(_msg)

func _process(_dt: float) -> void:
	var s := 0.0
	if _l.button_pressed or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		s -= 1.0
	if _r.button_pressed or Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		s += 1.0
	steer = move_toward(steer, s, 3.0 * _dt)
	gas = 1.0 if (_g.button_pressed or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W)) else 0.0
	brake = 1.0 if (_b.button_pressed or Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_SPACE)) else 0.0

func show_state(kmh: float, gear: int, rev: bool, done_m: float, total_m: float, to_target: float) -> void:
	_info.text = "%d км/ч   передача %s\nдо точки %d м" % [roundi(kmh), "R" if rev else str(gear), roundi(to_target)]
	_bar.max_value = total_m
	_bar.value = done_m
	_rev.text = "Назад" if rev else "Вперёд"

func message(t: String) -> void:
	_msg.text = t
