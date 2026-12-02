extends Control
## Кружки показателей вместо табличек: пять основных (Здоровье, Сытость, Жажда, Тепло, Силы) —
## диаметр MAIN_D, значок внутри и заливка снизу вверх, дуга по краю — доля; ниже ряд мелких
## кружков состояний (промок, мёрзнете, кровотечение, перелом, хромота, тяжёлая ноша, тонкий
## лёд, топь, на плоту, творческий режим; болезни — health.gd: простуда, обморожение, переохлаждение,
## перегрев, отравление, заражение раны, ожог, недосып) диаметром STATE_D: заливка по тяжести там, где она
## есть (value 0..1), иначе простое кольцо. Ниже 20% кружок пульсирует. Касание кружка —
## подпись с названием и значением на 2 секунды. Всё рисуется кодом (_draw), без картинок.
## Данные: set_values([5 чисел]), set_states([[текст, цвет, id, значение или -1]]).

const UI = preload("res://scripts/ui_palette.gd")
const MAIN_D := 56.0
const STATE_D := 44.0
const GAP := 8.0
const SGAP := 6.0
const MAIN_IDS := ["health", "hunger", "thirst", "warmth", "stamina"]
const NAMES := ["Здоровье", "Сытость", "Жажда", "Тепло", "Силы"]
const COLS := [Color(0.78, 0.25, 0.2), Color(0.86, 0.7, 0.3), Color(0.38, 0.6, 0.85), Color(0.9, 0.52, 0.25), Color(0.5, 0.72, 0.4)]
const CRIT := 0.2
const POP_TIME := 2.0

signal layout_changed

var vals: Array = [1.0, 1.0, 1.0, 1.0, 1.0]
var states: Array = []          # [text, color, id, value]
var max_w := 312.0              # ширина, в которую укладываются ряды
var _pop_i := -1                # какой кружок подписан (0..4 — основные, 5.. — состояния)
var _pop_t := 0.0

## Центры и радиусы всех кружков в координатах этого узла: [[Vector2 центр, радиус]].
func circles() -> Array:
	var out: Array = []
	var x := 0.0
	for i in 5:
		out.append([Vector2(x + MAIN_D * 0.5, MAIN_D * 0.5), MAIN_D * 0.5])
		x += MAIN_D + GAP
	var y := MAIN_D + GAP
	x = 0.0
	for i in states.size():
		if x + STATE_D > max_w + 0.1:
			x = 0.0
			y += STATE_D + SGAP
		out.append([Vector2(x + STATE_D * 0.5, y + STATE_D * 0.5), STATE_D * 0.5])
		x += STATE_D + SGAP
	return out

## Рамка всех кружков в координатах родителя (для тестов и раскладки подсказки).
func bounds() -> Rect2:
	return Rect2(position, size)

func set_values(v: Array) -> void:
	var ch := v.size() != vals.size()
	if not ch:
		for i in v.size():
			if absf(float(v[i]) - float(vals[i])) > 0.004:
				ch = true
				break
	if ch:
		vals = v.duplicate()
		queue_redraw()

func set_states(s: Array) -> void:
	var ch := s.size() != states.size()
	if not ch:
		for i in s.size():
			if s[i][2] != states[i][2] or absf(float(s[i][3]) - float(states[i][3])) > 0.01:
				ch = true
				break
	if not ch:
		return
	states = s.duplicate()
	_relayout()
	queue_redraw()

func _relayout() -> void:
	var cs := circles()
	var h := 0.0
	var w := 0.0
	for c: Array in cs:
		h = maxf(h, c[0].y + c[1])
		w = maxf(w, c[0].x + c[1])
	var ns := Vector2(w, h)
	if ns != size:
		custom_minimum_size = ns
		size = ns
		layout_changed.emit()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_relayout()

func _gui_input(e: InputEvent) -> void:
	var p := Vector2.ZERO
	if e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed:
		p = (e as InputEventScreenTouch).position
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
		p = (e as InputEventMouseButton).position
	else:
		return
	var cs := circles()
	for i in cs.size():
		if p.distance_to(cs[i][0]) <= float(cs[i][1]) + 4.0:
			_pop_i = i
			_pop_t = POP_TIME
			queue_redraw()
			accept_event()
			return

var _crit_t := 0.0
func _process(dt: float) -> void:
	if _pop_t > 0.0:
		_pop_t -= dt
		if _pop_t <= 0.0:
			_pop_i = -1
		queue_redraw()
	else:
		# пульсация критических кружков — 10 Гц достаточно; перерисовка каждый кадр жгла CPU/GPU зря
		_crit_t -= dt
		if _crit_t <= 0.0:
			_crit_t = 0.1
			if _any_critical():
				queue_redraw()

func _any_critical() -> bool:
	for v in vals:
		if float(v) < CRIT:
			return true
	for s: Array in states:
		if float(s[3]) >= 0.0 and s[2] in ["bleed", "heavy"] and float(s[3]) > 0.8:
			return true
	return false

## Текст подсказки по кружку i.
func caption_of(i: int) -> String:
	if i < 5:
		return "%s: %d%%" % [NAMES[i], int(round(clampf(float(vals[i]), 0.0, 1.0) * 100.0))]
	var s: Array = states[i - 5]
	if float(s[3]) >= 0.0:
		return "%s: %d%%" % [s[0], int(round(clampf(float(s[3]), 0.0, 1.0) * 100.0))]
	return String(s[0])

func _draw() -> void:
	var cs := circles()
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009)
	for i in 5:
		var v := clampf(float(vals[i]), 0.0, 1.0)
		_ring(cs[i][0], cs[i][1], v, COLS[i], MAIN_IDS[i], v < CRIT, pulse, true)
	for j in states.size():
		var s: Array = states[j]
		var val := float(s[3])
		var crit: bool = val >= 0.0 and s[2] in ["bleed", "heavy"] and val > 0.8
		_ring(cs[5 + j][0], cs[5 + j][1], val, s[1], String(s[2]), crit, pulse, false)
	if _pop_i >= 0 and _pop_i < cs.size():
		var f := ThemeDB.fallback_font
		var t := caption_of(_pop_i)
		var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 24.0
		var c: Vector2 = cs[_pop_i][0]
		var r: float = cs[_pop_i][1]
		var rc := Rect2(c.x - tw * 0.5, c.y + r + 6.0, tw, 32.0)
		rc.position.x = maxf(0.0, rc.position.x)
		draw_rect(Rect2(rc.position + Vector2(2, 3), rc.size), Color(0, 0, 0, 0.3))
		draw_rect(rc, UI.PANEL)
		draw_rect(rc, UI.ACCENT, false, 2.0)
		draw_string(f, Vector2(rc.position.x + 12, rc.position.y + 23), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UI.TEXT)

## Один кружок. v < 0 — без заполнения (кольцо). crit — пульсация.
func _ring(c: Vector2, r: float, v: float, col: Color, id: String, crit: bool, pulse: float, main_ring: bool) -> void:
	var rr := r
	if crit:
		rr = r * (1.0 + 0.05 * pulse)
		draw_circle(c, rr + 3.0 + 3.0 * pulse, Color(UI.DANGER.r, UI.DANGER.g, UI.DANGER.b, 0.25 + 0.25 * pulse))
	draw_circle(c + Vector2(2, 3), rr, Color(0, 0, 0, 0.3))
	draw_circle(c, rr, UI.BAR_BG)
	var rim := 3.0 if main_ring else 2.5
	var inner := rr - rim - 1.0
	if v >= 0.0:
		_liquid(c, inner, clampf(v, 0.0, 1.0), Color(col.r, col.g, col.b, 0.8 if not crit else 0.6 + 0.3 * pulse))
		var rc := col.lerp(UI.DANGER, 0.3 + 0.5 * pulse) if crit else col
		draw_arc(c, rr - rim * 0.5, -PI * 0.5, TAU * 0.9999 - PI * 0.5, 40, Color(0.25, 0.3, 0.24, 0.9), rim, true)
		if v > 0.01:
			draw_arc(c, rr - rim * 0.5, -PI * 0.5, -PI * 0.5 + TAU * clampf(v, 0.0, 1.0), 40, rc, rim, true)
	else:
		draw_circle(c, inner, Color(col.r, col.g, col.b, 0.35))
		draw_arc(c, rr - rim * 0.5, 0.0, TAU, 40, col, rim, true)
	_glyph(c, inner * 0.62, id)

## Круговой сегмент: заполнение снизу вверх на долю f.
func _liquid(c: Vector2, r: float, f: float, col: Color) -> void:
	if f <= 0.01:
		return
	if f >= 0.99:
		draw_circle(c, r, col)
		return
	var d := 1.0 - 2.0 * f      # линия уровня: y = c.y + r*d
	var a0 := asin(clampf(d, -1.0, 1.0))
	var a1 := PI - a0
	var pts := PackedVector2Array()
	var n := 20
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / float(n))
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	if pts.size() >= 3:
		draw_colored_polygon(pts, col)

# ---------- значки внутри кружков ----------

const GL := Color(0.97, 0.95, 0.88)
const GL_DARK := Color(0.1, 0.08, 0.06, 0.9)

func _poly(c: Vector2, s: float, pts: Array, col: Color) -> void:
	var p := PackedVector2Array()
	for q: Vector2 in pts:
		p.append(c + q * s)
	if Geometry2D.triangulate_polygon(p).is_empty():
		return
	draw_colored_polygon(p, col)
	var closed := p.duplicate()
	closed.append(p[0])
	draw_polyline(closed, GL_DARK, 1.4, true)

func _drop(c: Vector2, s: float, col: Color) -> void:
	var pts: Array = [Vector2(0, -1.0)]
	for i in 13:
		var a := lerpf(-0.45, PI + 0.45, float(i) / 12.0)
		pts.append(Vector2(cos(a) * 0.62, 0.38 + sin(a) * 0.62))
	_poly(c, s, pts, col)

func _flame(c: Vector2, s: float, col: Color) -> void:
	_poly(c, s, [Vector2(0.05, -1.0), Vector2(0.55, -0.3), Vector2(0.7, 0.3), Vector2(0.4, 0.85), Vector2(-0.4, 0.85), Vector2(-0.7, 0.3), Vector2(-0.45, -0.15), Vector2(-0.2, 0.1), Vector2(-0.2, -0.45)], col)
	_poly(c, s * 0.5, [Vector2(0.0, -0.1), Vector2(0.45, 0.45), Vector2(0.25, 0.95), Vector2(-0.25, 0.95), Vector2(-0.45, 0.45)], Color(1.0, 0.85, 0.4))

func _glyph(c: Vector2, s: float, id: String) -> void:
	match id:
		"health":
			var pts: Array = []
			for i in 24:
				var t := TAU * float(i) / 24.0
				pts.append(Vector2(16.0 * pow(sin(t), 3.0), -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))) / 17.0)
			_poly(c, s, pts, GL)
		"hunger":
			# окорок: мясо и кость
			draw_line(c + Vector2(0.1, 0.1) * s, c + Vector2(0.85, 0.85) * s, GL, s * 0.2, true)
			draw_circle(c + Vector2(0.9, 0.7) * s, s * 0.17, GL)
			draw_circle(c + Vector2(0.7, 0.92) * s, s * 0.17, GL)
			var m := PackedVector2Array()
			for i in 17:
				var a := TAU * float(i) / 16.0
				m.append(c + Vector2(-0.25 + cos(a) * 0.7, -0.25 + sin(a) * 0.58) * s)
			draw_colored_polygon(m, Color(0.62, 0.3, 0.2))
			draw_polyline(m, GL_DARK, 1.4, true)
		"thirst", "wet":
			_drop(c, s, GL if id == "thirst" else Color(0.7, 0.85, 1.0))
		"warmth", "warm":
			_flame(c, s, Color(1.0, 0.65, 0.25))
		"stamina":
			_poly(c, s, [Vector2(0.2, -1.0), Vector2(-0.55, 0.12), Vector2(-0.05, 0.12), Vector2(-0.3, 1.0), Vector2(0.6, -0.2), Vector2(0.08, -0.2)], Color(1.0, 0.92, 0.45))
		"cold":
			for k in 3:
				var a := PI * float(k) / 3.0 + PI * 0.5
				var d := Vector2(cos(a), sin(a)) * s
				draw_line(c - d, c + d, GL, 2.4, true)
			draw_circle(c, s * 0.2, GL)
		"bleed":
			_drop(c, s, Color(0.9, 0.2, 0.18))
		"fracture":
			# кость с изломом
			draw_polyline(PackedVector2Array([c + Vector2(-0.8, 0.6) * s, c + Vector2(-0.1, 0.1) * s, c + Vector2(-0.2, -0.1) * s, c + Vector2(0.8, -0.6) * s]), GL, s * 0.3, true)
			draw_line(c + Vector2(-0.35, -0.55) * s, c + Vector2(0.4, 0.5) * s, Color(0.9, 0.25, 0.2), 2.6, true)
			for q: Vector2 in [Vector2(-0.8, 0.6), Vector2(0.8, -0.6)]:
				draw_circle(c + q * s, s * 0.22, GL)
		"limp":
			# нога-сапог
			_poly(c, s, [Vector2(-0.35, -1.0), Vector2(0.15, -1.0), Vector2(0.15, 0.3), Vector2(0.85, 0.55), Vector2(0.85, 0.95), Vector2(-0.35, 0.95)], GL)
			draw_line(c + Vector2(-0.8, -0.2) * s, c + Vector2(-0.2, 0.3) * s, Color(0.9, 0.5, 0.3), 2.4, true)
		"heavy":
			_poly(c, s, [Vector2(-0.5, -0.3), Vector2(0.5, -0.3), Vector2(0.95, 0.9), Vector2(-0.95, 0.9)], GL)
			draw_arc(c + Vector2(0, -0.5) * s, s * 0.32, 0.0, TAU, 16, GL, 2.6, true)
		"swamp":
			for k in 3:
				var y := (-0.55 + 0.5 * float(k)) * s
				var pl := PackedVector2Array()
				for i in 9:
					var x := (-0.9 + 1.8 * float(i) / 8.0) * s
					pl.append(c + Vector2(x, y + sin(float(i) * 1.6 + float(k)) * s * 0.14))
				draw_polyline(pl, GL, 2.4, true)
		"raft":
			for k in 3:
				draw_line(c + Vector2(-0.85, -0.5 + 0.45 * float(k)) * s, c + Vector2(0.85, -0.5 + 0.45 * float(k)) * s, GL, s * 0.3, true)
			draw_line(c + Vector2(0.0, -1.0) * s, c + Vector2(0.0, 0.9) * s, Color(0.55, 0.38, 0.22), 2.2, true)
		"thin_ice":
			_poly(c, s, [Vector2(0, -1.0), Vector2(0.9, 0), Vector2(0, 1.0), Vector2(-0.9, 0)], Color(0.82, 0.93, 1.0))
			draw_polyline(PackedVector2Array([c + Vector2(-0.2, -0.7) * s, c + Vector2(0.15, -0.2) * s, c + Vector2(-0.15, 0.1) * s, c + Vector2(0.2, 0.7) * s]), Color(0.2, 0.35, 0.5), 2.0, true)
		"sick":
			# градусник: колба и столбик
			draw_line(c + Vector2(0, -0.85) * s, c + Vector2(0, 0.35) * s, GL, s * 0.34, true)
			draw_circle(c + Vector2(0, 0.55) * s, s * 0.42, GL)
			draw_line(c + Vector2(0, -0.35) * s, c + Vector2(0, 0.55) * s, Color(0.85, 0.2, 0.18), s * 0.16, true)
			draw_circle(c + Vector2(0, 0.55) * s, s * 0.24, Color(0.85, 0.2, 0.18))
		"frost":
			# снежинка с тёмным кончиком-пальцем
			for k in 3:
				var a2 := PI * float(k) / 3.0 + PI * 0.5
				var d2 := Vector2(cos(a2), sin(a2)) * s
				draw_line(c - d2, c + d2, Color(0.75, 0.9, 1.0), 2.4, true)
			draw_circle(c, s * 0.28, Color(0.55, 0.75, 0.95))
			draw_circle(c + Vector2(0, -1.0) * s, s * 0.2, Color(0.35, 0.3, 0.45))
		"hypo":
			# градусник с низким уровнем и стрелка вниз
			draw_line(c + Vector2(-0.35, -0.85) * s, c + Vector2(-0.35, 0.3) * s, GL, s * 0.3, true)
			draw_circle(c + Vector2(-0.35, 0.5) * s, s * 0.38, GL)
			draw_circle(c + Vector2(-0.35, 0.5) * s, s * 0.22, Color(0.3, 0.5, 0.95))
			_poly(c + Vector2(0.45, 0.0) * s, s * 0.5, [Vector2(-0.4, -0.5), Vector2(0.4, -0.5), Vector2(0.0, 0.7)], Color(0.45, 0.65, 1.0))
		"heat":
			draw_circle(c, s * 0.42, Color(1.0, 0.85, 0.3))
			for k in 8:
				var a3 := TAU * float(k) / 8.0
				draw_line(c + Vector2(cos(a3), sin(a3)) * s * 0.62, c + Vector2(cos(a3), sin(a3)) * s * 0.95, Color(1.0, 0.7, 0.2), 2.4, true)
		"poison":
			# колба с пузырями
			_poly(c, s, [Vector2(-0.22, -0.95), Vector2(0.22, -0.95), Vector2(0.22, -0.3), Vector2(0.8, 0.75), Vector2(-0.8, 0.75), Vector2(-0.22, -0.3)], GL)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-0.5, 0.2) * s, c + Vector2(0.5, 0.2) * s, c + Vector2(0.8, 0.75) * s, c + Vector2(-0.8, 0.75) * s]), Color(0.45, 0.7, 0.2))
			draw_circle(c + Vector2(0.0, -0.1) * s, s * 0.12, Color(0.55, 0.8, 0.3))
		"infect":
			# воспалённая точка: красный круг с лучами-припухлостью
			draw_circle(c, s * 0.62, Color(0.85, 0.4, 0.3))
			draw_circle(c, s * 0.34, Color(0.95, 0.8, 0.5))
			for k in 6:
				var a4 := TAU * float(k) / 6.0
				draw_line(c + Vector2(cos(a4), sin(a4)) * s * 0.7, c + Vector2(cos(a4), sin(a4)) * s * 0.98, Color(0.85, 0.3, 0.25), 2.2, true)
		"burn":
			_flame(c, s, Color(0.95, 0.3, 0.15))
		"drowsy":
			# «Z z»
			for q: Array in [[Vector2(-0.1, -0.35), 0.7], [Vector2(0.45, 0.3), 0.45]]:
				var o3: Vector2 = c + (q[0] as Vector2) * s
				var z := s * float(q[1])
				draw_polyline(PackedVector2Array([o3 + Vector2(-0.5, -0.5) * z, o3 + Vector2(0.5, -0.5) * z, o3 + Vector2(-0.5, 0.5) * z, o3 + Vector2(0.5, 0.5) * z]), Color(0.85, 0.82, 1.0), 2.6, true)
		"shelter":
			_poly(c, s, [Vector2(0, -1.0), Vector2(1.0, -0.1), Vector2(0.7, -0.1), Vector2(0.7, 0.9), Vector2(-0.7, 0.9), Vector2(-0.7, -0.1), Vector2(-1.0, -0.1)], GL)
		"creative":
			_poly(c, s, [Vector2(0, -1.0), Vector2(0.28, -0.28), Vector2(1.0, 0), Vector2(0.28, 0.28), Vector2(0, 1.0), Vector2(-0.28, 0.28), Vector2(-1.0, 0), Vector2(-0.28, -0.28)], Color(0.85, 0.75, 1.0))
		_:
			draw_circle(c, s * 0.4, GL)
