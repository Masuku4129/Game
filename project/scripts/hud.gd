class_name Hud
extends Control
## Минимальный интерфейс: руль-стик (слева), педали газа и тормоза (справа), КПП вверх/вниз с указателем передачи и оборотов. Больше ничего.
signal shift_up
signal shift_down
var steer := 0.0
var gas := 0.0
var brake := 0.0
var gear_text := "N"
var rpm_k := 0.0                 # 0..1 по оборотам (700..2500)
var hint_text := ""
var hint_t := 0.0
var shown := true
signal cam_drag(rel: Vector2)
signal sound_toggle
var sound_label := ""
var _touch := {}                 # index -> зона
var _stick_c := Vector2.ZERO
var _stick_r := 120.0
var _knob := Vector2.ZERO
var _gas_t := 0.0
var _brk_t := 0.0
var key_steer := 0.0
var _zones := {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()

func show_hint(t: String, dur: float) -> void:
	hint_text = t
	hint_t = dur

func _layout() -> void:
	var s := size
	var u := minf(s.y / 864.0, s.x / 1500.0)
	_stick_r = 135.0 * u
	_stick_c = Vector2(80.0 * u + _stick_r + 40.0 * u, s.y - 60.0 * u - _stick_r)
	_zones = {
		"gas": Rect2(s.x - 250.0 * u, s.y - 380.0 * u, 190.0 * u, 320.0 * u),
		"brake": Rect2(s.x - 480.0 * u, s.y - 290.0 * u, 190.0 * u, 230.0 * u),
		"snd": Rect2(24.0 * u, 24.0 * u, 300.0 * u, 96.0 * u),
		"up": Rect2(s.x - 190.0 * u, s.y * 0.5 - 360.0 * u, 150.0 * u, 105.0 * u),
		"down": Rect2(s.x - 190.0 * u, s.y * 0.5 - 140.0 * u, 150.0 * u, 105.0 * u),
	}
	queue_redraw()

func _zone_at(p: Vector2) -> String:
	if p.distance_to(_stick_c) < _stick_r * 1.45:
		return "stick"
	for k in _zones:
		if (_zones[k] as Rect2).grow(18.0).has_point(p):
			return k
	return ""

func _input(e: InputEvent) -> void:
	if not shown:
		return
	if e is InputEventScreenTouch:
		var ev := e as InputEventScreenTouch
		if ev.pressed:
			var z := _zone_at(ev.position)
			if z != "":
				_touch[ev.index] = z
				if z == "stick":
					_move_stick(ev.position)
				elif z == "snd":
					sound_toggle.emit()
				elif z == "up":
					shift_up.emit()
				elif z == "down":
					shift_down.emit()
		else:
			_touch.erase(ev.index)
	elif e is InputEventScreenDrag:
		var ed := e as InputEventScreenDrag
		if _touch.get(ed.index, "") == "stick":
			_move_stick(ed.position)
		elif not _touch.has(ed.index):
			cam_drag.emit(ed.relative)
	elif e is InputEventKey:
		var k := e as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_E or k.keycode == KEY_SHIFT:
				shift_up.emit()
			elif k.keycode == KEY_Q or k.keycode == KEY_CTRL:
				shift_down.emit()

func _move_stick(p: Vector2) -> void:
	var d := p - _stick_c
	if d.length() > _stick_r:
		d = d.normalized() * _stick_r
	_knob = d
	steer = clampf(d.x / (_stick_r * 0.8), -1.0, 1.0)

func _process(dt: float) -> void:
	var holding_stick := _touch.values().has("stick")
	if not holding_stick:
		_knob = _knob.lerp(Vector2.ZERO, 1.0 - exp(-14.0 * dt))
		steer = clampf(_knob.x / (_stick_r * 0.8), -1.0, 1.0)
		key_steer = Input.get_axis("ui_left", "ui_right")
		if absf(key_steer) > 0.01:
			steer = key_steer
	var gas_in := _touch.values().has("gas") or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var brk_in := _touch.values().has("brake") or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_SPACE)
	_gas_t = move_toward(_gas_t, 1.0 if gas_in else 0.0, dt * (4.5 if gas_in else 7.0))
	_brk_t = move_toward(_brk_t, 1.0 if brk_in else 0.0, dt * (6.0 if brk_in else 9.0))
	gas = _gas_t
	brake = _brk_t
	hint_t = maxf(hint_t - dt, 0.0)
	queue_redraw()

func _rr(r: Rect2, col: Color, rad: float, border := Color(1, 1, 1, 0.5), bw := 3.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(rad))
	sb.border_color = border
	sb.set_border_width_all(int(bw))
	sb.anti_aliasing = true
	draw_style_box(sb, r)

func _draw() -> void:
	if not shown:
		return
	var font := ThemeDB.fallback_font
	# руль-стик
	draw_circle(_stick_c, _stick_r, Color(0.08, 0.1, 0.11, 0.38))
	draw_arc(_stick_c, _stick_r, 0.0, TAU, 64, Color(1, 1, 1, 0.45), 4.0, true)
	draw_arc(_stick_c, _stick_r * 0.5, PI * 0.15, PI * 0.85, 16, Color(1, 1, 1, 0.15), 3.0, true)
	draw_circle(_stick_c + _knob, _stick_r * 0.42, Color(0.9, 0.93, 0.95, 0.55))
	draw_arc(_stick_c + _knob, _stick_r * 0.42, 0.0, TAU, 40, Color(1, 1, 1, 0.8), 3.0, true)
	var sz2: Rect2 = _zones["snd"]
	_rr(sz2, Color(0.1, 0.12, 0.14, 0.45), 22.0, Color(1, 1, 1, 0.4))
	draw_string(font, sz2.position + Vector2(0, sz2.size.y * 0.5 + 12), sound_label, HORIZONTAL_ALIGNMENT_CENTER, sz2.size.x, 34, Color(1, 1, 1, 0.92))
	# педали
	var gz: Rect2 = _zones["gas"]
	var bz: Rect2 = _zones["brake"]
	_rr(gz, Color(0.12, 0.22, 0.14, 0.42 + 0.3 * gas), 30.0, Color(0.75, 1.0, 0.75, 0.55))
	_rr(bz, Color(0.28, 0.1, 0.1, 0.42 + 0.3 * brake), 30.0, Color(1.0, 0.7, 0.7, 0.55))
	var fill_g := Rect2(gz.position.x + 10, gz.end.y - 10 - (gz.size.y - 20) * gas, gz.size.x - 20, (gz.size.y - 20) * gas)
	draw_rect(fill_g, Color(0.5, 1.0, 0.55, 0.3))
	draw_string(font, gz.position + Vector2(0, gz.size.y * 0.5 + 12), "ГАЗ", HORIZONTAL_ALIGNMENT_CENTER, gz.size.x, 40, Color(1, 1, 1, 0.9))
	draw_string(font, bz.position + Vector2(0, bz.size.y * 0.5 + 12), "ТОРМОЗ", HORIZONTAL_ALIGNMENT_CENTER, bz.size.x, 34, Color(1, 1, 1, 0.9))
	# КПП
	var uz: Rect2 = _zones["up"]
	var dz: Rect2 = _zones["down"]
	var pressed_up := _touch.values().has("up")
	var pressed_dn := _touch.values().has("down")
	_rr(uz, Color(0.12, 0.14, 0.2, 0.5 if pressed_up else 0.38), 22.0)
	_rr(dz, Color(0.12, 0.14, 0.2, 0.5 if pressed_dn else 0.38), 22.0)
	var c1 := uz.get_center()
	draw_colored_polygon(PackedVector2Array([c1 + Vector2(0, -26), c1 + Vector2(34, 18), c1 + Vector2(-34, 18)]), Color(1, 1, 1, 0.9))
	var c2 := dz.get_center()
	draw_colored_polygon(PackedVector2Array([c2 + Vector2(0, 26), c2 + Vector2(-34, -18), c2 + Vector2(34, -18)]), Color(1, 1, 1, 0.9))
	var mid := Vector2(uz.position.x, uz.end.y)
	var mid_h := dz.position.y - uz.end.y
	draw_string(font, mid + Vector2(0, mid_h * 0.5 + 34), gear_text, HORIZONTAL_ALIGNMENT_CENTER, uz.size.x, 96, Color(1, 1, 1, 0.95))
	# обороты: тонкая полоса слева от кнопок передач
	var bx := uz.position.x - 26.0
	var by0 := uz.position.y
	var bh := dz.end.y - uz.position.y
	draw_rect(Rect2(bx, by0, 12, bh), Color(0, 0, 0, 0.35))
	var col := Color(0.55, 0.9, 0.5, 0.9).lerp(Color(1.0, 0.35, 0.2, 0.95), smoothstep(0.7, 1.0, rpm_k))
	draw_rect(Rect2(bx, by0 + bh * (1.0 - rpm_k), 12, bh * rpm_k), col)
	if hint_t > 0.01 and hint_text != "":
		var sz := size
		draw_string(font, Vector2(0, sz.y * 0.3), hint_text, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 64, Color(1, 1, 1, clampf(hint_t, 0.0, 1.0)))
