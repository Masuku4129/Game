extends Control
## Экранный джойстик: касание в левой половине экрана, перетаскивание задаёт направление.
var value := Vector2.ZERO
var _id := -1
var _origin := Vector2.ZERO
var _pos := Vector2.ZERO
const R := 110.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed and _id == -1 and e.position.x < get_viewport_rect().size.x * 0.5:
			_id = e.index
			_origin = e.position
			_pos = e.position
		elif not e.pressed and e.index == _id:
			_id = -1
			value = Vector2.ZERO
		queue_redraw()
	elif e is InputEventScreenDrag and e.index == _id:
		_pos = e.position
		value = ((_pos - _origin) / R).limit_length(1.0)
		queue_redraw()

func _draw() -> void:
	if _id == -1:
		return
	draw_circle(_origin, R, Color(1, 1, 1, 0.08))
	draw_arc(_origin, R, 0, TAU, 48, Color(1, 1, 1, 0.3), 2.0)
	draw_circle(_origin + value * R, 38.0, Color(1, 1, 1, 0.3))
