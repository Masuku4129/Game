extends Control
## Интерфейс лагеря в стиле короба: берестяная шапка, лист-пергамент с рваным краем, кнопки
## под палец. Кнопка «Стройка» (открывает полосу построек сразу, без лагеря), столбик действий у ближайшей
## постройки, полоса построек с ценой, кнопки поворота и постановки, листы: хранилище,
## готовка, стройка избы, печь, обстановка, верстак, стол, сушило.

const UI = preload("res://scripts/ui_palette.gd")
const IT = preload("res://scripts/items.gd")
const INK := UI.TEXT
const PAPER := UI.PANEL
const OK_C := UI.GOOD
const BAD_C := UI.DANGER

var camp
var main: Node3D
const BUILD_BTN_RECT := Rect2(-236, -560, 150, 150)   # «Стройка»: справа над «Рюкзаком» (hud.gd, ui_hud_test)
var camp_btn: RoundButton
var ctx_box := VBoxContainer.new()
var ctx_btns: Array = []
var ctx_acts: Array = []
var bar: Sheet
const BUILD_TABS := [
	["Убежища", ["campfire", "leanto", "tree_shelter", "snow_shelter", "cache"]],
	["Дом", ["chop_block", "drying_rack", "smokehouse", "clay_oven"]],
	["Хозяйство", ["fence", "well", "sled", "garden_bed", "snare", "deadfall"]],
]
var tab_btns: Array = []
var build_tab := 0
var furn_bar := false   # полоса мебели в избе остаётся открытой, пока не нажато «Готово»
var cards := GridContainer.new()
var cscroll := ScrollContainer.new()
var scroll_hint: ScrollHint
var tag := Label.new()                # короткая причина «нельзя» рядом с призраком
## Отступы выреза/скруглений в пикселях интерфейса (лево, верх, право, низ); x < 0 — брать у системы.
var safe_override := Vector4(-1, -1, -1, -1)
const MARGIN := 24.0                  # минимальное поле до края экрана
const CARD_W := 240.0
const CARD_H := 150.0
const BAR_HEAD := 44.0
var _k := 1.0
var _lsz := Vector2.ZERO
var _lsafe := Rect2()
var _last_pick := ""
var ctl_box := VBoxContainer.new()
var btn_rot_l: Button
var btn_rot_r: Button
var btn_place: Button
var btn_cancel: Button
var panel: Sheet
var rows_box := VBoxContainer.new()
var left_box := VBoxContainer.new()
var right_box := VBoxContainer.new()
var cols := HBoxContainer.new()
var scroll := ScrollContainer.new()
var close_btn: Button
var mode_btn: Button
var night := ColorRect.new()
var _fn: Callable
var _sig := ""
var _t := 0.0
var _store: Dictionary = {}
var _move_all := false

## Лист-пергамент: рваный край, пятна краски, берестяная шапка с заголовком.
class Sheet extends Control:
	const UI = preload("res://scripts/ui_palette.gd")
	var title := ""
	var info := ""
	var info_col := UI.TEXT_MUTED
	var head := 70.0
	var title_fs := 40
	var info_fs := 26
	var hint := ""
	func _draw() -> void:
		var sz := size
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var pts := PackedVector2Array()
		for i in 30:
			pts.append(Vector2(sz.x * i / 30.0, rng.randf_range(-4, 5)))
		for i in 12:
			pts.append(Vector2(sz.x + rng.randf_range(-5, 4), sz.y * i / 12.0))
		for i in 30:
			pts.append(Vector2(sz.x * (1.0 - i / 30.0), sz.y + rng.randf_range(-5, 4)))
		for i in 12:
			pts.append(Vector2(rng.randf_range(-4, 5), sz.y * (1.0 - i / 12.0)))
		var sh := PackedVector2Array()
		for p in pts:
			sh.append(p + Vector2(8, 10))
		draw_colored_polygon(sh, Color(0, 0, 0, 0.3))
		draw_colored_polygon(pts, UI.PANEL)
		for i in int(sz.x * sz.y / 9000.0):
			var d := rng.randf_range(-0.07, 0.07)
			draw_circle(Vector2(rng.randf_range(20, sz.x - 20), rng.randf_range(20, sz.y - 20)), rng.randf_range(18, 70), Color(0.45 + d * 0.2, 0.62 + d * 0.2, 0.38 + d * 0.2, 0.045))
		var ring := pts.duplicate()
		ring.append(pts[0])
		draw_polyline(ring, UI.BORDER, 3.0, true)
		if head > 0.0:
			draw_rect(Rect2(12, 12, sz.x - 24, head), UI.PANEL_SOFT)
			for i in int(sz.x / 22.0):
				var x := rng.randf_range(20, sz.x - 60)
				var y := rng.randf_range(18, head + 6)
				draw_line(Vector2(x, y), Vector2(x + rng.randf_range(14, 50), y + rng.randf_range(-1, 1)), Color(0.06, 0.09, 0.07, rng.randf_range(0.25, 0.55)), rng.randf_range(1.5, 3.5))
			draw_rect(Rect2(12, 12, sz.x - 24, head), UI.BORDER, false, 2.0)
			var f := ThemeDB.fallback_font
			draw_string(f, Vector2(32, 12 + head * 0.72), title, HORIZONTAL_ALIGNMENT_LEFT, sz.x * 0.55, title_fs, UI.TEXT)
			if hint != "":
				var hx := 32.0 + f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fs).x + 28.0
				draw_string(f, Vector2(hx, 12 + head * 0.68), hint, HORIZONTAL_ALIGNMENT_LEFT, sz.x * 0.3, maxi(int(info_fs * 0.8), 11), UI.TEXT_MUTED)
			if info != "":
				var iw := sz.x * 0.5 - 40
				var ifs := info_fs
				while ifs > 11 and f.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, ifs).x > iw:
					ifs -= 1
				draw_string(f, Vector2(sz.x * 0.5, 12 + head * 0.68), info, HORIZONTAL_ALIGNMENT_RIGHT, iw, ifs, info_col)

## Круглая кнопка лагеря: костерок в шалашике и подпись.
class RoundButton extends Button:
	const UI = preload("res://scripts/ui_palette.gd")
	var label := ""
	func _ready() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 4.0
		var dn := is_pressed() and is_hovered()
		draw_circle(c + Vector2(3, 4), r, Color(0, 0, 0, 0.3))
		draw_circle(c, r, UI.PANEL_SOFT if not dn else UI.PANEL_HOVER)
		draw_arc(c, r - 3.0, 0.0, TAU, 48, UI.ACCENT, 4.0, true)
		# шалашик из жердей и огонёк
		var o := c + Vector2(0, -r * 0.12)
		var w := r * 0.55
		var top := o + Vector2(0, -r * 0.48)
		for k in 5:
			var x := -w + w * 2.0 * k / 4.0
			draw_line(top, o + Vector2(x, r * 0.22), Color(0.82, 0.68, 0.45), 4.0)
		draw_colored_polygon(PackedVector2Array([o + Vector2(-r * 0.14, r * 0.22), o + Vector2(0, -r * 0.18), o + Vector2(r * 0.14, r * 0.22)]), Color(1.0, 0.55, 0.15))
		draw_colored_polygon(PackedVector2Array([o + Vector2(-r * 0.07, r * 0.22), o + Vector2(0, -r * 0.02), o + Vector2(r * 0.07, r * 0.22)]), Color(1.0, 0.9, 0.5))
		var f := ThemeDB.fallback_font
		var fs := 19 if label.length() < 10 else 16
		draw_string(f, Vector2(c.x - 75, c.y + r * 0.72), label, HORIZONTAL_ALIGNMENT_CENTER, 150, fs, Color(1, 0.95, 0.85))

## Карточка постройки или мебели одинакового размера: название (до 2 строк), цена в 1-2 колонки
## (светлая — хватает, красно-оранжевая — нет), короткая заметка. Выбранная — яркая рамка и подсветка.
class Card extends Button:
	const UI = preload("res://scripts/ui_palette.gd")
	var title := ""
	var lines: Array = []   # [текст, хватает]
	var note := ""
	var picked := false
	var k := 1.0            # масштаб интерфейса
	var last_y := 0.0
	var overflow := false   # что-то не поместилось даже в минимальном шрифте (для теста)
	var pic: Texture2D     # значок постройки (res://icons/b_*.png), справа сверху рядом с названием
	func _ready() -> void:
		focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
	func _fit(f: Font, s: String, w: float, fs: int, mn: int) -> int:
		while fs > mn and f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			fs -= 1
		if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w + 0.5:
			overflow = true
		return fs
	func _draw() -> void:
		paint(true)
	## draw = false — только измерение (overflow) без рисования, для теста.
	## Значок уменьшается (вплоть до отсутствия), пока текст карточки не поместится целиком.
	func paint(draw: bool) -> void:
		for sc: float in [1.0, 0.75, 0.5, 0.0]:
			_paint(draw, sc)
			if not overflow or pic == null:
				return
		_paint(draw, 0.0)
	func _paint(draw: bool, isc: float) -> void:
		overflow = false
		var f := ThemeDB.fallback_font
		var r := Rect2(Vector2(4, 4), size - Vector2(8, 8))
		if draw:
			draw_rect(r, UI.PANEL_HOVER if picked else UI.PANEL_SOFT)
			draw_rect(Rect2(r.position + Vector2(4, 4), r.size - Vector2(8, 8)), UI.PANEL_PRESSED.darkened(0.35) if picked else UI.PANEL)
			draw_rect(r, UI.ACCENT_HI if picked else UI.BORDER, false, 5.0 if picked else 2.0)
		var px := 14.0 * k
		var w := size.x - px * 2.0
		var y := 12.0 * k
		var isz := 0.0
		if pic != null and isc > 0.0:
			isz = minf(size.y * 0.5, 110.0 * k) * isc
			if draw:
				draw_texture_rect(pic, Rect2(size.x - px * 0.6 - isz, 10.0 * k, isz, isz), false)
		# высота строки и базовая линия — от размера шрифта (метрики шрифта в разных средах расходятся)
		var tfs := maxi(int(22.0 * k), 10)
		var tl: Array = [title]
		var tw := w - (isz + 6.0 * k if isz > 0.0 else 0.0)
		if f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > tw:
			tfs = maxi(int(19.0 * k), 9)
			tl = _wrap(f, title, tw, tfs)
			if tl.size() > 2:
				overflow = true
		for t: String in tl:
			if draw:
				draw_string(f, Vector2(px, y + tfs * 1.05), t, HORIZONTAL_ALIGNMENT_LEFT, tw, tfs, UI.TEXT)
			y += tfs * 1.25
		y += 5.0 * k
		var ibot := 10.0 * k + isz
		# цена: до 3 строк — в столбик, больше — в 2 колонки мелким шрифтом
		var n := lines.size()
		if n > 0:
			var cols := 1 if (n <= 2 or (n == 3 and note == "")) else 2
			var rows := ceili(float(n) / cols)
			var gap := 8.0 * k
			if cols == 2 and isz > 0.0:
				y = maxf(y, ibot)
			var cw := (w - gap * (cols - 1)) / cols
			if cols == 1 and isz > 0.0 and y < ibot:
				cw -= isz + 6.0 * k
			var lfs := maxi(int((19.0 if cols == 1 else 16.0) * k), 9)
			var mn := maxi(int(12.0 * k), 8)
			for l: Array in lines:
				lfs = mini(lfs, _fit(f, String(l[0]), cw, lfs, mn))
			var lh := lfs * 1.28
			if draw:
				for i in n:
					var l: Array = lines[i]
					draw_string(f, Vector2(px + (i / rows) * (cw + gap), y + (i % rows) * lh + lfs * 1.05), String(l[0]), HORIZONTAL_ALIGNMENT_LEFT, cw, lfs, UI.GOOD if bool(l[1]) else UI.DANGER)
			y += rows * lh + 4.0 * k
		if note != "":
			var nfs := maxi(int(16.0 * k), 9)
			var nl := _wrap(f, note, w, nfs)
			if nl.size() > 3:
				overflow = true
			for t: String in nl:
				if draw:
					draw_string(f, Vector2(px, y + nfs * 1.05), t, HORIZONTAL_ALIGNMENT_LEFT, w, nfs, UI.TEXT_MUTED)
				y += nfs * 1.3
		last_y = y
		if y > size.y - 8.0 * k:
			overflow = true
	## Перенос по словам (жадно); слишком длинное слово остаётся одной строкой и даст overflow при рисовании.
	func _wrap(f: Font, s: String, w: float, fs: int) -> Array:
		var out: Array = []
		var cur := ""
		for word in s.split(" ", false):
			var t: String = word if cur == "" else cur + " " + word
			if cur != "" and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
				out.append(cur)
				cur = word
			else:
				cur = t
		out.append(cur)
		for t: String in out:
			if f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w + 0.5:
				overflow = true
		return out

## Подсказка прокрутки поверх полосы карточек: затухание по краям со стрелками и ползунок.
class ScrollHint extends Control:
	const UI = preload("res://scripts/ui_palette.gd")
	var sc: ScrollContainer
	func _draw() -> void:
		if sc == null:
			return
		var content := sc.get_child(0) as Control
		var total := content.size.x
		var view := sc.size.x
		if total <= view + 1.0:
			return
		var pos := float(sc.scroll_horizontal)
		var mx := total - view
		var ch := size.y - 12.0
		var fw := 46.0
		var f := ThemeDB.fallback_font
		if pos < mx - 2.0:
			var a := Rect2(size.x - fw, 0, fw, ch)
			draw_polygon(PackedVector2Array([a.position, Vector2(a.end.x, a.position.y), a.end, Vector2(a.position.x, a.end.y)]), PackedColorArray([Color(UI.PANEL, 0.0), Color(UI.PANEL, 0.92), Color(UI.PANEL, 0.92), Color(UI.PANEL, 0.0)]))
			var c := Vector2(size.x - 16.0, ch * 0.5)
			draw_polyline(PackedVector2Array([c + Vector2(-6, -13), c + Vector2(5, 0), c + Vector2(-6, 13)]), UI.ACCENT_HI, 5.0, true)
		if pos > 2.0:
			var b := Rect2(0, 0, fw, ch)
			draw_polygon(PackedVector2Array([b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)]), PackedColorArray([Color(UI.PANEL, 0.92), Color(UI.PANEL, 0.0), Color(UI.PANEL, 0.0), Color(UI.PANEL, 0.92)]))
			var c2 := Vector2(16.0, ch * 0.5)
			draw_polyline(PackedVector2Array([c2 + Vector2(6, -13), c2 + Vector2(-5, 0), c2 + Vector2(6, 13)]), UI.ACCENT_HI, 5.0, true)
		# ползунок
		var ty := size.y - 5.0
		draw_line(Vector2(0, ty), Vector2(size.x, ty), Color(UI.BORDER, 0.5), 4.0)
		var tw := maxf(size.x * view / total, 40.0)
		var tx := (size.x - tw) * (pos / mx)
		draw_line(Vector2(tx, ty), Vector2(tx + tw, ty), UI.ACCENT_HI, 5.0)

## Кнопка поворота: дуга со стрелкой.
class RotButton extends Button:
	var dir := 1.0
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.28
		var a0 := -PI * 0.85
		var a1 := PI * 0.35
		draw_arc(c, r, a0, a1, 24, Color(0.98, 0.93, 0.8), 6.0, true)
		var ae := a1 if dir > 0.0 else a0
		var tip := c + Vector2(cos(ae), sin(ae)) * r
		var tg := Vector2(-sin(ae), cos(ae)) * dir
		var nn := Vector2(cos(ae), sin(ae))
		draw_colored_polygon(PackedVector2Array([tip + tg * 16.0, tip + nn * 12.0 - tg * 4.0, tip - nn * 12.0 - tg * 4.0]), Color(0.98, 0.93, 0.8))

func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# кнопка лагеря над «Рюкзаком»
	camp_btn = RoundButton.new()
	_anchor(camp_btn, 1, 1, BUILD_BTN_RECT)
	camp_btn.pressed.connect(_camp_pressed)
	add_child(camp_btn)
	# столбик действий над кнопками инструментов (Метнуть/Воткнуть/пояс), чтобы не перекрывать их
	_anchor(ctx_box, 1, 1, Rect2(-760, -860, 370, 370))
	ctx_box.alignment = BoxContainer.ALIGNMENT_END
	ctx_box.add_theme_constant_override("separation", 12)
	ctx_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ctx_box)
	for i in 5:
		var b := _button("", Vector2(370, 76), 28)
		b.visible = false
		b.pressed.connect(_ctx.bind(i))
		ctx_box.add_child(b)
		ctx_btns.append(b)
	# полоса построек внизу: заголовок и горизонтально прокручиваемый ряд одинаковых карточек
	bar = Sheet.new()
	bar.hint = "листайте"
	bar.visible = false
	add_child(bar)
	cscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	cscroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if "scroll_deadzone" in cscroll:
		cscroll.set("scroll_deadzone", 14)
	bar.add_child(cscroll)
	for ti in BUILD_TABS.size():
		var tb := _button(String(BUILD_TABS[ti][0]), Vector2(200, 46), 24)
		tb.pressed.connect(func(): _set_tab(ti))
		bar.add_child(tb)
		tab_btns.append(tb)
	cards.add_theme_constant_override("h_separation", 10)
	cards.add_theme_constant_override("v_separation", 10)
	cscroll.add_child(cards)
	scroll_hint = ScrollHint.new()
	scroll_hint.sc = cscroll
	scroll_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(scroll_hint)
	cscroll.get_h_scroll_bar().value_changed.connect(func(_v): scroll_hint.queue_redraw())
	# причина «нельзя» рядом с призраком
	tag.visible = false
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_font_size_override("font_size", 24)
	tag.add_theme_color_override("font_color", Color(1, 0.9, 0.85))
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.45, 0.14, 0.1, 0.9)
	tsb.set_corner_radius_all(10)
	tsb.set_content_margin_all(8)
	tag.add_theme_stylebox_override("normal", tsb)
	add_child(tag)
	# поворот, постановка, отмена — компактно у правого края (положение — в _layout)
	ctl_box.add_theme_constant_override("separation", 10)
	ctl_box.visible = false
	add_child(ctl_box)
	var rot_row := HBoxContainer.new()
	rot_row.add_theme_constant_override("separation", 10)
	ctl_box.add_child(rot_row)
	btn_rot_l = _rot_button(-1.0)
	btn_rot_r = _rot_button(1.0)
	rot_row.add_child(btn_rot_l)
	rot_row.add_child(btn_rot_r)
	btn_rot_l.pressed.connect(func(): _rotate(-1.0))
	btn_rot_r.pressed.connect(func(): _rotate(1.0))
	btn_place = _button("Поставить", Vector2(220, 84), 30)
	btn_place.pressed.connect(_place)
	ctl_box.add_child(btn_place)
	btn_cancel = _button("Готово", Vector2(220, 76), 28)
	btn_cancel.pressed.connect(_cancel)
	ctl_box.add_child(btn_cancel)
	# лист для хранилища, готовки и прочего
	panel = Sheet.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -560.0
	panel.offset_right = 560.0
	panel.offset_top = 60.0
	panel.offset_bottom = 820.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	add_child(panel)
	scroll.position = Vector2(30, 110)
	scroll.size = Vector2(1060, 520)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	rows_box.custom_minimum_size = Vector2(1040, 0)
	rows_box.add_theme_constant_override("separation", 10)
	scroll.add_child(rows_box)
	cols.position = Vector2(30, 110)
	cols.size = Vector2(1060, 520)
	cols.add_theme_constant_override("separation", 20)
	panel.add_child(cols)
	for bx: VBoxContainer in [left_box, right_box]:
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(520, 520)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		bx.custom_minimum_size = Vector2(500, 0)
		bx.add_theme_constant_override("separation", 8)
		sc.add_child(bx)
		cols.add_child(sc)
	close_btn = _button("Закрыть", Vector2(280, 96), 34)
	close_btn.position = Vector2(810, 648)
	close_btn.pressed.connect(close_panel)
	panel.add_child(close_btn)
	mode_btn = _button("По одному", Vector2(300, 96), 30)
	mode_btn.position = Vector2(30, 648)
	mode_btn.pressed.connect(func():
		_move_all = not _move_all
		mode_btn.text = "Всё сразу" if _move_all else "По одному")
	panel.add_child(mode_btn)
	# затемнение «ночь прошла»
	night.anchor_right = 1.0
	night.anchor_bottom = 1.0
	night.color = Color(0.02, 0.02, 0.05, 0.0)
	night.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(night)

## Безопасная зона: размер минус вырез/скругления (не меньше MARGIN со всех сторон).
func safe_rect() -> Rect2:
	var ins := Vector4.ZERO
	if safe_override.x >= 0.0:
		ins = safe_override
	elif is_inside_tree() and OS.has_feature("mobile") and DisplayServer.get_name() != "headless":   # на ПК «безопасная зона» — весь монитор, а не окно
		var sa := DisplayServer.get_display_safe_area()
		var ws := DisplayServer.window_get_size()
		var sc: float = get_viewport().get_final_transform().x.x
		if sa.size.x > 0 and ws.x > 0 and sc > 0.01:
			ins = Vector4(sa.position.x, sa.position.y, ws.x - sa.end.x, ws.y - sa.end.y) / sc
			ins = Vector4(minf(ins.x, size.x * 0.15), minf(ins.y, size.y * 0.15), minf(ins.z, size.x * 0.15), minf(ins.w, size.y * 0.15))   # вырез не бывает больше
	var l := maxf(MARGIN, ins.x)
	var t := maxf(MARGIN, ins.y)
	var r := maxf(MARGIN, ins.z)
	var b := maxf(MARGIN, ins.w)
	return Rect2(l, t, maxf(size.x - l - r, 100.0), maxf(size.y - t - b, 100.0))

## Раскладка полосы построек и кнопок по размеру экрана и безопасной зоне.
func layout() -> void:
	var sr := safe_rect()
	_lsz = size
	_lsafe = sr
	_k = clampf(size.y / 864.0, 0.55, 1.0)
	var k := _k
	var cw := CARD_W * clampf(k * 1.35, 0.8, 1.0)
	var chh := CARD_H * k
	var head := BAR_HEAD * k
	# полоса: слева обходит джойстик, справа — кнопки «Готово» и «Рюкзак»
	var left := sr.position.x + minf(396.0, size.x * 0.2) * (1.0 if size.x >= 1500.0 else 0.4)
	var right := sr.end.x - minf(246.0, size.x * 0.128)
	var inner_w := maxf(right - left, 200.0) - 28.0
	# вкладки вместо прокрутки: в каждой одна строка карточек, все видны сразу
	var tabs_on: bool = not camp.cabin_ctl.inside
	var tab_h := (46.0 + 8.0) * k if tabs_on else 0.0
	var n := maxi(cards.get_child_count(), 1)
	var gap := 8.0 * k
	# не уже 80% обычной ширины: на совсем узких экранах ряд прокручивается
	cw = maxf(minf(cw, (inner_w - float(n - 1) * gap) / float(n)), cw * 0.8)
	cards.columns = n
	cards.add_theme_constant_override("h_separation", int(gap))
	var grid_h := chh
	var bh := (12.0 + 10.0 + 10.0 + 14.0) * k + head + tab_h + grid_h
	bar.position = Vector2(left, sr.end.y - bh)
	bar.size = Vector2(maxf(right - left, 200.0), bh)
	bar.head = head
	bar.title_fs = maxi(int(32.0 * k), 14)
	bar.info_fs = maxi(int(23.0 * k), 11)
	bar.hint = ""
	var tw := minf(230.0 * k, (inner_w - 2.0 * gap) / float(maxi(tab_btns.size(), 1)))
	for ti in tab_btns.size():
		var tb := tab_btns[ti] as Button
		tb.visible = tabs_on
		tb.position = Vector2(14.0 + float(ti) * (tw + gap), 12.0 * k + head + 6.0 * k)
		tb.custom_minimum_size = Vector2(tw, 46.0 * k)
		tb.size = tb.custom_minimum_size
		tb.disabled = ti == build_tab
		tb.add_theme_font_size_override("font_size", maxi(int(24.0 * k), 12))
	var cp := Vector2(14.0, 12.0 * k + head + 10.0 * k + tab_h)
	cscroll.position = cp
	cscroll.size = Vector2(bar.size.x - 28.0, grid_h + 10.0 * k)
	scroll_hint.position = cp
	scroll_hint.size = cscroll.size
	for c in cards.get_children():
		var cd := c as Card
		if cd == null:
			continue
		cd.k = k
		var wmul: float = float(cd.get_meta("wmul", 1.0))
		cd.custom_minimum_size = Vector2(cw * wmul, chh)
		cd.size = cd.custom_minimum_size
		cd.queue_redraw()
	# поворот / поставить / отмена: компактный столбик справа, левее кнопок «Готово» и «Рюкзак»
	var bw := 210.0 * k
	ctl_box.position = Vector2(sr.end.x - minf(260.0, size.x * 0.135) - bw, sr.position.y + 90.0 * k)
	ctl_box.size = Vector2(bw, 0)
	btn_rot_l.custom_minimum_size = Vector2((bw - 10.0) * 0.5, 84.0 * k)
	btn_rot_r.custom_minimum_size = btn_rot_l.custom_minimum_size
	btn_place.custom_minimum_size = Vector2(bw, 84.0 * k)
	btn_cancel.custom_minimum_size = Vector2(bw, 76.0 * k)
	for b: Button in [btn_place, btn_cancel]:
		b.add_theme_font_size_override("font_size", maxi(int(30.0 * k), 14))
	ctl_box.reset_size()
	scroll_hint.queue_redraw()

func _anchor(c: Control, ax: int, ay: int, r: Rect2) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.position.x + r.size.x
	c.offset_bottom = r.position.y + r.size.y

## Кнопка в стиле короба (как в inventory.gd).
func _button(t: String, sz: Vector2, fs: int) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = sz
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", UI.TEXT)
	b.add_theme_color_override("font_pressed_color", UI.TEXT)
	b.add_theme_color_override("font_hover_color", UI.ACCENT_HI)
	b.add_theme_color_override("font_disabled_color", UI.TEXT_MUTED)
	var cs := {"normal": UI.PANEL_SOFT, "hover": UI.PANEL_HOVER, "pressed": UI.PANEL_PRESSED, "disabled": UI.PANEL}
	for k: String in cs:
		var sb := StyleBoxFlat.new()
		sb.bg_color = cs[k]
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(2)
		sb.border_color = UI.BORDER
		sb.shadow_color = Color(0, 0, 0, 0.25)
		sb.shadow_size = 3
		sb.shadow_offset = Vector2(1, 2)
		b.add_theme_stylebox_override(k, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

## Строка списка на листе: светлая плашка, чернила.
func _row(t: String, enabled: bool, fs: int = 28) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 76)
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not enabled
	b.clip_text = true
	b.add_theme_font_size_override("font_size", fs)
	for k: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, UI.TEXT)
	b.add_theme_color_override("font_disabled_color", UI.TEXT_MUTED)
	var cs := {"normal": UI.PANEL_SOFT, "hover": UI.PANEL_HOVER, "pressed": UI.PANEL_PRESSED, "disabled": UI.PANEL}
	for k: String in cs:
		var sb := StyleBoxFlat.new()
		sb.bg_color = cs[k]
		sb.set_corner_radius_all(10)
		sb.set_border_width_all(2)
		sb.border_color = UI.BORDER
		sb.content_margin_left = 22
		b.add_theme_stylebox_override(k, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _rot_button(d: float) -> RotButton:
	var b := RotButton.new()
	var src := _button("", Vector2(105, 84), 30)
	for k: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(k, src.get_theme_stylebox(k))
	src.free()
	b.custom_minimum_size = Vector2(105, 84)
	b.focus_mode = Control.FOCUS_NONE
	b.dir = d
	return b

# ---------- кнопка лагеря и режим стройки ----------

func _camp_pressed() -> void:
	var b = camp.build
	if b.active:
		_end_build()
		return
	# лагеря больше нет: стройка открывается сразу, ставить можно где угодно (проверки места — в build_mode)
	b.start()
	_fill_build_cards()

func _end_build() -> void:
	camp.build.stop()

## Постройки текущей вкладки; неизвестные типы попадают в последнюю вкладку.
func _tab_items() -> Array:
	var out: Array = []
	for k: String in camp.ORDER:
		var ti := BUILD_TABS.size() - 1
		for i in BUILD_TABS.size():
			if k in (BUILD_TABS[i][1] as Array):
				ti = i
		if ti == build_tab:
			out.append(k)
	return out

func _set_tab(i: int) -> void:
	if i == build_tab:
		return
	build_tab = i
	_fill_build_cards()

func _fill_build_cards() -> void:
	for c in cards.get_children():
		c.queue_free()
	for k: String in _tab_items():
		var d: Dictionary = camp.DEFS[k]
		var cd := Card.new()
		cd.title = d["name"]
		cd.pic = preload("res://scripts/icons.gd").tex("b_" + k)
		cd.pressed.connect(func(): camp.build.select(k))
		cd.set_meta("kind", k)
		cards.add_child(cd)
	cscroll.scroll_horizontal = 0
	_last_pick = ""
	layout()
	_update_cards()

func _update_cards() -> void:
	for cd in cards.get_children():
		var card := cd as Card
		if card == null or not card.has_meta("kind"):
			continue
		var k: String = card.get_meta("kind")
		var lines: Array = []
		if camp.cabin_ctl.inside:
			var fd: Dictionary = camp.cabin_ctl.FURN[k]
			for id: String in fd["cost"]:
				lines.append(["%s %d/%d" % [IT.name_of(id), camp.avail(id), int(fd["cost"][id])], camp.avail(id) >= int(fd["cost"][id])])
			card.picked = camp.cabin_ctl.placing and camp.cabin_ctl.p_kind == k
		else:
			var d: Dictionary = camp.DEFS[k]
			var cost: Dictionary = d["cost"] if k != "cabin" else d["need"]
			for id: String in cost:
				var have: int = camp.avail(id)
				lines.append(["%s %d/%d" % [IT.name_of(id), have, int(cost[id])], have >= int(cost[id]) or k == "cabin"])
			if k == "snow_shelter":
				lines.append(["лопата", camp.has_shovel()])
			card.note = "вносят на стройку" if k == "cabin" else ("работа %s ч" % str(d["work"]).replace(".", ",") if d.has("work") else "")
			card.picked = camp.build.kind == k
		card.lines = lines
		card.queue_redraw()
	_show_picked()

## Выбранную карточку подвести в видимую часть ряда (один раз при смене выбора).
func _show_picked() -> void:
	var pk := ""
	for cd in cards.get_children():
		if cd is Card and (cd as Card).picked and cd.has_meta("kind"):
			pk = String(cd.get_meta("kind"))
	if pk == _last_pick:
		return
	_last_pick = pk
	if pk != "":
		_scroll_to_deferred.call_deferred(pk)

func _scroll_to_deferred(pk: String) -> void:
	for cd in cards.get_children():
		if cd.has_meta("kind") and String(cd.get_meta("kind")) == pk:
			var c := cd as Control
			var want := c.position.x - (cscroll.size.x - c.size.x) * 0.5
			cscroll.scroll_horizontal = int(maxf(want, 0.0))

func _rotate(d: float) -> void:
	if camp.cabin_ctl.placing:
		camp.cabin_ctl.rotate_piece()
	else:
		camp.build.rotate_by(d * PI / 8.0)

func _place() -> void:
	if camp.cabin_ctl.placing:
		camp.cabin_ctl.confirm_place()
	else:
		camp.build.confirm()
	_update_cards()

func _cancel() -> void:
	if camp.cabin_ctl.placing:
		camp.cabin_ctl.cancel_place()
	elif furn_bar:
		furn_bar = false
	elif camp.build.kind != "":
		camp.build.select("")
	else:
		_end_build()

# ---------- кадр ----------

func _process(delta: float) -> void:
	if camp == null or main == null:
		return
	night.color.a = maxf(0.0, night.color.a - delta * 0.5)
	var hero: Node3D = main.hero
	var inv_open: bool = main.inventory != null and (main.inventory.is_open() or hero.pack_stage != "")
	var b = camp.build
	var cc = camp.cabin_ctl
	if size != _lsz or not safe_rect().is_equal_approx(_lsafe):
		layout()
	var placing: bool = (b.active and b.kind != "") or cc.placing
	# кнопка лагеря
	camp_btn.visible = not inv_open and not panel.visible and not cc.inside and hero.state == "walk" and not main.driving_now()
	camp_btn.label = "Готово" if b.active else "Стройка"
	camp_btn.queue_redraw()
	# полоса построек / мебели
	if not cc.inside:
		furn_bar = false
	bar.visible = (b.active or (cc.inside and (cc.placing or furn_bar))) and not panel.visible
	ctl_box.visible = bar.visible
	btn_place.visible = placing
	btn_rot_l.visible = placing
	btn_rot_r.visible = placing
	btn_cancel.text = "Отмена" if placing else "Готово"
	if bar.visible:
		if cc.inside:
			bar.title = "Обстановка"
			bar.info = ("Выберите, что поставить" if not cc.placing else ("" if cc.p_valid else "Здесь не встанет"))
		else:
			bar.title = "Стройка"
			bar.info = b.reason if b.kind != "" and not b.valid else ("Тяните призрак пальцем" if b.kind != "" else "Выберите постройку")
		bar.info_col = BAD_C if (b.kind != "" and not b.valid) or (cc.placing and not cc.p_valid) else INK
		btn_place.disabled = not ((cc.placing and cc.p_valid) or (not cc.placing and b.valid))
		bar.queue_redraw()
	_update_tag(placing)
	_t -= delta
	if _t <= 0.0:
		_t = 0.25
		if bar.visible:
			_update_cards()
		# действия у построек
		ctx_acts = [] if (inv_open or panel.visible or placing or b.active) else camp.actions()
		for i in ctx_btns.size():
			var btn: Button = ctx_btns[i]
			btn.visible = i < ctx_acts.size()
			if btn.visible:
				set_ctx_text(i, String(ctx_acts[i][0]))
		if panel.visible and _fn.is_valid():
			_refresh_panel()
	if panel.visible:
		main.joy.visible = false   # иначе видимостью джойстика управляет inventory.gd

## Подпись кнопки действия без обрезки: шрифт мельче, потом перенос по словам.
func set_ctx_text(i: int, t: String) -> void:
	var btn: Button = ctx_btns[i]
	if btn.text != t:
		btn.text = t
	UI.fit_button(btn, 28, 19, btn.size.x - 40.0)

## Короткая красная подпись у призрака: почему сюда нельзя ставить.
func _update_tag(placing: bool) -> void:
	var b = camp.build
	var cc = camp.cabin_ctl
	var txt := ""
	if placing and not cc.placing and b.ghost != null and not b.valid:
		txt = String(b.reason)
	tag.visible = txt != ""
	if txt == "":
		return
	tag.text = txt
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(b.gpos):
		tag.visible = false
		return
	var sp := cam.unproject_position(b.gpos + Vector3(0, 2.0, 0))
	var sz := tag.get_combined_minimum_size()
	var sr := safe_rect()
	tag.size = sz
	var ymax := sr.end.y - sz.y
	if bar.visible:
		ymax = minf(ymax, bar.position.y - sz.y - 8.0)   # не заезжать на полосу карточек
	tag.position = Vector2(clampf(sp.x - sz.x * 0.5, sr.position.x, sr.end.x - sz.x), clampf(sp.y - sz.y, sr.position.y, ymax))

func _ctx(i: int) -> void:
	if i < ctx_acts.size():
		var c: Callable = ctx_acts[i][1]
		c.call()
		_t = 0.0

func fade_night() -> void:
	night.color.a = 1.0

# ---------- листы ----------

## Открыть лист со строками. fn() -> {title, info, rows: [[текст, можно, Callable]]}.
func _open(fn: Callable, two_cols: bool = false) -> void:
	_fn = fn
	_sig = ""
	panel.visible = true
	scroll.visible = not two_cols
	cols.visible = two_cols
	mode_btn.visible = two_cols
	_refresh_panel()

func close_panel() -> void:
	panel.visible = false
	_fn = Callable()
	_store = {}

func _refresh_panel() -> void:
	var d: Dictionary = _fn.call()
	panel.title = d.get("title", "")
	panel.info = d.get("info", "")
	panel.queue_redraw()
	if d.has("left"):
		var sig := str(d["left"]) + str(d["right"])
		if sig == _sig:
			return
		_sig = sig
		for bx: VBoxContainer in [left_box, right_box]:
			for c in bx.get_children():
				c.queue_free()
		_fill(left_box, d["left"])
		_fill(right_box, d["right"])
		return
	var rows: Array = _sort_rows(d.get("rows", []))
	var sig2 := ""
	for r: Array in rows:
		sig2 += String(r[0]) + (str(r[1]) if r.size() > 1 else "") + ";"
	if sig2 == _sig:
		return
	_sig = sig2
	for c in rows_box.get_children():
		c.queue_free()
	_fill(rows_box, rows)

## Доступное вверх, недоступное вниз: внутри каждого блока строк (блоки разделяют подписи без кнопки);
## порядок внутри групп сохраняется.
func _sort_rows(rows: Array) -> Array:
	var out: Array = []
	var on: Array = []
	var off: Array = []
	for r: Array in rows:
		if r.size() < 3:
			out.append_array(on)
			out.append_array(off)
			on = []
			off = []
			out.append(r)
		elif bool(r[1]):
			on.append(r)
		else:
			off.append(r)
	out.append_array(on)
	out.append_array(off)
	return out

func _fill(box: VBoxContainer, rows: Array) -> void:
	for r: Array in rows:
		if r.size() < 3:
			var l := Label.new()
			l.text = String(r[0])
			l.add_theme_font_size_override("font_size", 26)
			l.add_theme_color_override("font_color", Color(INK, 0.8))
			box.add_child(l)
			continue
		var b := _row(String(r[0]), bool(r[1]))
		var cb: Callable = r[2]
		b.pressed.connect(func():
			cb.call()
			_sig = ""
			_refresh_panel())
		box.add_child(b)

## Хранилище постройки: слева короб, справа хранилище; тап переносит.
func open_store(s: Dictionary) -> void:
	_store = s
	var fn := func() -> Dictionary:
		var l: Array = [["Короб: %.1f / %d кг" % [main.inventory.weight() if main.inventory != null else 0.0, int(main.inventory.capacity()) if main.inventory != null else 15]]]
		for id: String in _sorted(main.inv):
			l.append(["%s  ×%d   →" % [IT.name_of(id), int(main.inv[id])], true, func(): camp.to_store(s, id, 999 if _move_all else 1)])
		var r: Array = [["Хранилище: %.1f / %d кг" % [camp.store_weight(s), int(camp.store_cap(s))]]]
		for id2: String in _sorted(s["store"]):
			var fr: String = main.preserve.store_text(s, id2) if main.preserve != null else ""
			if fr != "":
				fr += ", " + _left_text(main.preserve.store_hours_left(s, id2, camp.store_factor(s)))
			r.append(["←   %s  ×%d%s" % [IT.name_of(id2), int(s["store"][id2]), ("  (" + fr + ")") if fr != "" else ""], true, func(): camp.from_store(s, id2, 999 if _move_all else 1)])
		var dur: String = camp.dur_text(s) if s["type"] != "cabin" else ("Погреб: еда портится в 4 раза медленнее" if camp.cabin_ctl.has_cellar(s) else "")
		return {"title": "Хранилище · " + String(camp.DEFS[s["type"]]["name"]), "info": dur, "left": l, "right": r}
	_open(fn, true)

## «ещё ~N ч» до порчи самой старой штуки; на морозе, когда еда почти не портится, — так и пишем.
func _left_text(h: float) -> String:
	if h < 0.0 or h >= 480.0:
		return "почти не портится"
	if h >= 48.0:
		return "ещё ~%d сут." % int(round(h / 24.0))
	return "ещё ~%d ч" % int(ceil(h))

func _sorted(d: Dictionary) -> Array:
	var ks: Array = []
	for k: String in d:
		if int(d[k]) > 0:
			ks.append(k)
	ks.sort()
	return ks

## Готовка на костре (и на печи — из листа печи).
func open_cook(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		var ck: Dictionary = s["cook"]
		if not ck.is_empty():
			var k: float = camp.cook_k(s)
			rows.append(["На огне: %s ×%d — %d%%" % [IT.name_of(String(ck["in"])), int(ck.get("n", 1)), int(k * 100.0)]])
			rows.append([("Снять: " + IT.name_of(String(ck["out"]))) if bool(ck["done"]) else "Снять недожаренное", true, func(): camp.take_cooked(s)])
		for r: Array in camp.fire_recipes("smoke" if s["type"] == "smokehouse" else "fire"):
			var n: int = camp.avail(String(r[1]))
			var room: int = camp.cook_room(s, String(r[1]))
			rows.append(["%s → %s   (есть %d)" % [IT.name_of(String(r[1])), IT.name_of(String(r[0])), n], n > 0 and room > 0, func(): camp.start_cook_n(s, r[0], r[1], 1)])
			var kk := mini(n, room)
			if kk > 1:
				rows.append(["   сразу %d шт.: %s" % [kk, IT.name_of(String(r[1]))], true, func(): camp.start_cook_n(s, r[0], r[1], 99)])
		rows.append(["Подбросить 1 (дрова %d, хворост %d)" % [camp.avail("firewood"), camp.avail("twig")], true, func(): camp.add_fuel_n(s, 1)])
		rows.append(["Заложить, сколько влезет", true, func(): camp.add_fuel_n(s, 99)])
		var fuel_key := "fuel" if s["type"] in camp.FIRE_TYPES else "stove_fuel"
		var ttl: String = {"campfire": "Готовка", "clay_oven": "Печь-очаг", "smokehouse": "Коптильня"}.get(String(s["type"]), "Печь")
		return {"title": ttl, "info": "огонь ещё на %.1f ч" % float(s[fuel_key]), "rows": rows})

func open_stove(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		var lit: bool = s["stove_lit"]
		var stock := "дрова %d, хворост %d" % [camp.avail("firewood"), camp.avail("twig")]
		if lit:
			rows.append(["Подбросить 1 (%s)" % stock, true, func(): camp.add_fuel_n(s, 1)])
			rows.append(["Подбросить 3", true, func(): camp.add_fuel_n(s, 3)])
			rows.append(["Заложить, сколько влезет", true, func(): camp.add_fuel_n(s, 99)])
			rows.append(["Закрыть заслонку (погасить)", true, func(): camp.put_out(s)])
		else:
			rows.append(["Затопить печь", true, func(): camp.light(s)])
			rows.append(["Положить 3 (%s)" % stock, true, func(): camp.add_fuel_n(s, 3)])
			rows.append(["Заложить, сколько влезет", true, func(): camp.add_fuel_n(s, 99)])
		var ck: Dictionary = s["cook"]
		if not ck.is_empty():
			rows.append([("Достать: " + IT.name_of(String(ck["out"]))) if bool(ck["done"]) else "В печи: %s — %d%%" % [IT.name_of(String(ck["in"])), int(camp.cook_k(s) * 100.0)], bool(ck["done"]), func(): camp.take_cooked(s)])
		for r: Array in camp.fire_recipes():
			var n: int = camp.avail(String(r[1]))
			var room: int = camp.cook_room(s, String(r[1]))
			rows.append(["В печь: %s → %s   (есть %d)" % [IT.name_of(String(r[1])), IT.name_of(String(r[0])), n], n > 0 and room > 0 and lit, func(): camp.start_cook_n(s, r[0], r[1], 1)])
			var kk := mini(n, room)
			if kk > 1:
				rows.append(["   сразу %d шт.: %s" % [kk, IT.name_of(String(r[1]))], lit, func(): camp.start_cook_n(s, r[0], r[1], 99)])
		var shed_n := int(s.get("shed", 0))
		var shed_txt := (", в дровнике %d бр. ещё на %d ч" % [shed_n, int(shed_n * camp.LOG_FUEL / camp.STOVE_RATE)]) if shed_n > 0 else ""
		return {"title": "Печь", "info": (("топится, дров на %.1f ч" % (float(s["stove_fuel"]) / camp.STOVE_RATE)) if lit else "холодная") + shed_txt, "rows": rows})

## Стройка избы: внести припасы, начать стройку.
func open_site(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		var need: Dictionary = camp.need_of(s)
		var have: Dictionary = s["have"]
		for id: String in need:
			var want: int = int(need[id]) - int(have.get(id, 0))
			var line := "%s: на стройке %d из %d   (в коробе %d)" % [IT.name_of(id), int(have.get(id, 0)), int(need[id]), camp.count(id)]
			if id == "log":
				rows.append([line, false, func() -> void: pass])   # брёвна — по-прежнему на плече, связкой или «Внести всё»; строка обязана иметь 3 поля
			else:
				rows.append([line, want > 0 and camp.count(id) > 0, func(): camp.deposit_res(s, id)])
		rows.append(["Внести всё, что есть", true, func(): camp.deposit(s)])
		var ready: bool = camp.site_ready(s)
		rows.append(["Строить" if ready else "Строить — не хватает припасов", ready, func():
			camp.start_building(s)
			close_panel()])
		var tot := 0
		var got := 0
		for id2: String in need:
			tot += int(need[id2])
			got += mini(int(have.get(id2, 0)), int(need[id2]))
		return {"title": "Стройка избы" if String(s["type"]) == "cabin" else "Стройка: " + String(camp.DEFS[String(s["type"])]["name"]).to_lower(), "info": "припасы %d%%" % int(100.0 * got / maxf(tot, 1.0)), "rows": rows})

## Обстановка: новая мебель (полоса карточек) и уже стоящая.
func open_furn(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		var cc = camp.cabin_ctl
		for k: String in cc.FURN_ORDER:
			var fd: Dictionary = cc.FURN[k]
			var cost := PackedStringArray()
			for id: String in fd["cost"]:
				cost.append("%s %d/%d" % [IT.name_of(id).to_lower(), camp.avail(id), int(fd["cost"][id])])
			rows.append(["Поставить: %s (%s) — %s" % [fd["name"], ", ".join(cost), fd["desc"]], camp.can_pay(fd["cost"]), func():
				close_panel()
				_start_furn(k)])
		for f: Dictionary in s["furn"]:
			var nm: String = cc.FURN[String(f["kind"])]["name"]
			rows.append(["Передвинуть: " + nm, true, func():
				close_panel()
				_start_furn(String(f["kind"]), f)])
			rows.append(["Убрать: %s (вернётся половина)" % nm, true, func(): cc.remove_piece(f)])
		return {"title": "Обстановка избы", "info": "хранилище %d кг" % int(camp.store_cap(s)), "rows": rows})

## Полоса мебели: все карточки сразу, после «Поставить» остаётся открытой для следующей вещи.
func _fill_furn_cards() -> void:
	for c in cards.get_children():
		c.queue_free()
		cards.remove_child(c)
	for k: String in camp.cabin_ctl.FURN_ORDER:
		var cd := Card.new()
		cd.title = camp.cabin_ctl.FURN[k]["name"]
		cd.pic = preload("res://scripts/icons.gd").tex("f_" + k)
		cd.pressed.connect(func(): _start_furn(k))
		cd.set_meta("kind", k)
		cards.add_child(cd)
	cscroll.scroll_horizontal = 0
	layout()
	_update_cards()

func _furn_cards_shown() -> bool:
	if cards.get_child_count() != camp.cabin_ctl.FURN_ORDER.size():
		return false
	return String((cards.get_child(0) as Control).get_meta("kind", "")) == String(camp.cabin_ctl.FURN_ORDER[0])

func _start_furn(k: String, move: Dictionary = {}) -> void:
	camp.cabin_ctl.begin_place(k, move)
	if move.is_empty():
		furn_bar = true
		if not _furn_cards_shown():
			_fill_furn_cards()
		else:
			_update_cards()
		return
	furn_bar = false
	for c in cards.get_children():
		c.queue_free()
		cards.remove_child(c)
	var cd := Card.new()
	cd.title = camp.cabin_ctl.FURN[k]["name"]
	cd.picked = true
	cd.set_meta("kind", k)
	cards.add_child(cd)
	var hint := Card.new()
	hint.title = "Тап по полу — переставить"
	hint.note = "стрелки — повернуть, «Поставить» — готово"
	hint.set_meta("wmul", 1.7)
	cards.add_child(hint)
	cscroll.scroll_horizontal = 0
	layout()

func open_bench() -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		for r: Array in camp.cabin_ctl.BENCH:
			var cost := PackedStringArray()
			var cd: Dictionary = r[2]
			for id: String in cd:
				cost.append("%s %d/%d" % [IT.name_of(id).to_lower(), camp.avail(id), int(cd[id])])
			rows.append(["%s ×%d  ←  %s" % [IT.name_of(String(r[0])), int(r[1]), ", ".join(cost)], camp.can_pay(cd), func(): camp.cabin_ctl.bench_make(r)])
		return {"title": "Верстак", "info": "станция «camp»", "rows": rows})

func open_table() -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		for id: String in _sorted(main.inv):
			if IT.DEF.get(id, {}).has("eat") and id != "amanita":
				rows.append(["Съесть: %s  ×%d" % [IT.name_of(id), int(main.inv[id])], true, func(): camp.cabin_ctl.eat_at_table(id)])
		if rows.is_empty():
			rows.append(["Нечего есть: принесите еду в коробе"])
		return {"title": "За столом", "info": "сытость +33%", "rows": rows})

func open_rack(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		var rows: Array = []
		var rk: Dictionary = s.get("rack", {})
		if not rk.is_empty():
			var k := clampf(float(rk["t"]) / float(rk["need"]), 0.0, 1.0)
			var rn := int(rk.get("n", 1))
			rows.append([("Снять: %s ×%d" % [IT.name_of(String(rk["out"])), rn]) if bool(rk["done"]) else "Сохнет: %s ×%d — %d%%" % [IT.name_of(String(rk["in"])), rn, int(k * 100.0)], true, func(): camp.cabin_ctl.rack_take(s)])
		for r: Array in camp.cabin_ctl.rack_recipes():
			var n: int = camp.avail(String(r[1]))
			var can_put: bool = n > 0 and (rk.is_empty() or (String(rk["in"]) == String(r[1]) and not bool(rk["done"]) and int(rk.get("n", 1)) < camp.cabin_ctl.RACK_MAX))
			rows.append(["%s → %s   (есть %d)" % [IT.name_of(String(r[1])), IT.name_of(String(r[0])), n], can_put, func(): camp.cabin_ctl.rack_put(s, r[0], r[1])])
		return {"title": "Сушило", "info": "до 4 штук одного вида, 4 ч; у топленой печи быстрее; в дождь вдвое дольше. Вяленое не портится", "rows": rows})

## Грядка: что растёт, посев, полив, урожай (garden.gd).
func open_garden(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		return {"title": "Грядка", "info": main.garden.info_text(s), "rows": main.garden.panel_rows(s)})

## Панель ловушки: приманка и маскировка (traps.gd).
func open_trap(s: Dictionary) -> void:
	_open(func() -> Dictionary:
		return {"title": String(camp.DEFS[String(s["type"])]["name"]), "info": camp.traps.info_text(s), "rows": camp.traps.panel_rows(s)})
