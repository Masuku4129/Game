extends Control
## HUD: шкалы выживания на берестяной табличке, часы, строка сообщений; справа внизу —
## кнопки: «Действие» (main.act_btn), «Рюкзак», круглые кнопки инструмента по обстановке
## («Рубить», «Срезать», «Ударить»…), «Метнуть» и «Воткнуть» для копья, «Стрелять» для лука;
## внизу — пояс: нож, топор и лук за спиной (нажать — взять в руку, ещё раз — убрать на место),
## рядом — «рука» (что в руке; нажать — убрать). Слева у джойстика — «Присесть».
## Кнопки показывают только hero.tools.place_of(id): рука / пояс / спина / короб.
## Свои действия другие команды добавляют через hero.tools / world_tools (use_label/use).
## Показатели и состояния — кружки с заливкой (hud_rings.gd).

const UI = preload("res://scripts/ui_palette.gd")
const INV = preload("res://scripts/inventory.gd")
const RINGS = preload("res://scripts/hud_rings.gd")
const ICONS = preload("res://scripts/icons.gd")
const INK := UI.TEXT
const PAPER := UI.PANEL

var vals := [1.0, 0.85, 0.9, 0.8, 1.0]
var names := ["Здоровье", "Сытость", "Жажда", "Тепло", "Силы"]
var cols := [Color(0.7, 0.22, 0.18), Color(0.74, 0.6, 0.27), Color(0.33, 0.52, 0.72), Color(0.8, 0.45, 0.25), Color(0.45, 0.62, 0.36)]
var clock := ""
var info := ""
var bag_btn: BagButton
var main: Node3D
var use_btn: RoundBtn
var throw_btn: RoundBtn
var stick_btn: RoundBtn
var belt_btns := {}
var rings: Control      # кружки показателей и состояний (hud_rings.gd)
var safe_test := Vector4(-1, -1, -1, -1)    # тесты: вырез экрана (лево, верх, право, низ)
# --- combat: рука, присед ---
var hand_btn: RoundBtn
var crouch_btn: RoundBtn
var tow_btn: RoundBtn     # «Привязать тушу» / «Погрузить на сани» / «Отвязать»: рядом с кнопкой лыж
var ski_btn: RoundBtn     # «Надеть лыжи» / «Снять лыжи»: в правой колонке над «Стройкой» (-560..-410) и «Рюкзаком»; не пересекается с остальными
# --- /combat ---

## Кнопка короба: нарисованный берестяной короб с лямками и подписью.
class BagButton extends Button:
	const UI = preload("res://scripts/ui_palette.gd")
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
		# короб: корпус, крышка со скаткой, лямки
		var w := r * 0.82
		var h := r * 0.86
		var o := c + Vector2(0, -r * 0.08)
		var body := Rect2(o.x - w * 0.5, o.y - h * 0.35, w, h * 0.8)
		draw_rect(body, Color(0.82, 0.68, 0.45))
		for i in 4:
			var y := body.position.y + body.size.y * (0.2 + i * 0.2)
			draw_line(Vector2(body.position.x + 3, y), Vector2(body.end.x - 3, y), Color(0.6, 0.46, 0.28), 2.0)
		draw_rect(body, Color(0.35, 0.23, 0.13), false, 3.0)
		draw_rect(Rect2(o.x - w * 0.56, o.y - h * 0.5, w * 1.12, h * 0.17), Color(0.62, 0.47, 0.29))
		draw_rect(Rect2(o.x - w * 0.56, o.y - h * 0.5, w * 1.12, h * 0.17), Color(0.35, 0.23, 0.13), false, 2.5)
		var rr := Rect2(o.x - w * 0.6, o.y - h * 0.72, w * 1.2, h * 0.22)
		draw_rect(rr, Color(0.55, 0.2, 0.15))
		draw_circle(Vector2(rr.position.x, rr.get_center().y), rr.size.y * 0.5, Color(0.45, 0.16, 0.12))
		draw_circle(Vector2(rr.end.x, rr.get_center().y), rr.size.y * 0.5, Color(0.62, 0.25, 0.18))
		for sx in [-0.25, 0.25]:
			draw_line(Vector2(o.x + w * sx, body.position.y - 2), Vector2(o.x + w * sx, body.end.y + 2), Color(0.25, 0.15, 0.08), 4.0)
		var f := ThemeDB.fallback_font
		draw_string_outline(f, Vector2(c.x - 60, c.y + r * 0.8), "Рюкзак", HORIZONTAL_ALIGNMENT_CENTER, 120, 20, 5, Color(0.2, 0.12, 0.06))
		draw_string(f, Vector2(c.x - 60, c.y + r * 0.8), "Рюкзак", HORIZONTAL_ALIGNMENT_CENTER, 120, 20, Color(1, 0.95, 0.85))

## Круглая кнопка с нарисованным значком вещи и подписью под ней.
class RoundBtn extends Button:
	const UI = preload("res://scripts/ui_palette.gd")
	var icon_id := ""
	var caption := ""
	var hot := false        # выделена (вещь в руке)
	var dim := false        # вещь в коробе (не на поясе и не за спиной)
	func _ready() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.x * 0.5)
		var r := size.x * 0.5 - 4.0
		var dn := is_pressed() and is_hovered()
		draw_circle(c + Vector2(3, 4), r, Color(0, 0, 0, 0.3))
		draw_circle(c, r, UI.PANEL_SOFT if not dn else UI.PANEL_HOVER)
		draw_circle(c, r - 7.0, UI.ACCENT_HI if hot else UI.PANEL_SOFT if dim else UI.PANEL)
		draw_arc(c, r - 3.0, 0.0, TAU, 48, UI.ACCENT if not hot else UI.ACCENT_HI, 4.0 if not hot else 6.0, true)
		if icon_id != "":
			INV.icon(self, icon_id, c, r * 0.55)
		if caption != "":
			var f := ThemeDB.fallback_font
			var fs := 22 if caption.length() < 12 else 19
			draw_string_outline(f, Vector2(c.x - 110, size.y - 4), caption, HORIZONTAL_ALIGNMENT_CENTER, 220, fs, 6, Color(0.18, 0.11, 0.06, 0.9))
			draw_string(f, Vector2(c.x - 110, size.y - 4), caption, HORIZONTAL_ALIGNMENT_CENTER, 220, fs, Color(1, 0.95, 0.85))

const ACT_L := -330.0   # «Действие» (текстовая кнопка): x [-330,-60], y [-230,-90] от правого нижнего угла
const ACT_T := -230.0
const ACT_W := 270.0
const ACT_H := 140.0
const USE_L := -500.0   # круглая кнопка орудия: x [-500,-350] — зазор 20 до «Действия»
const BELT_L := -978.0  # пояс: 4 кнопки, правый край -520 — левее круглой кнопки орудия

func _anchor_br(c: Control, l: float, t: float, w: float, h: float) -> void:
	c.anchor_left = 1.0
	c.anchor_right = 1.0
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = l
	c.offset_right = l + w
	c.offset_top = t
	c.offset_bottom = t + h

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS   # modal_open() следит и за паузой
	rings = RINGS.new()
	rings.position = Vector2(18, 16)
	rings.layout_changed.connect(queue_redraw)
	add_child(rings)
	bag_btn = BagButton.new()
	_anchor_br(bag_btn, -236.0, -400.0, 150.0, 150.0)
	add_child(bag_btn)

func _round(id: String, cap: String, l: float, t: float, sz: float) -> RoundBtn:
	var b := RoundBtn.new()
	b.icon_id = id
	b.caption = cap
	_anchor_br(b, l, t, sz, sz + 30.0)
	b.visible = false
	add_child(b)
	return b

## Подключить кнопки к миру (из main после создания героя и кнопки «Действие»).
func setup(m: Node3D) -> void:
	main = m
	# основная кнопка «Действие» в стиле листа
	if main.act_btn != null:
		INV.style_button(main.act_btn, 34)
		# раскладка справа внизу без перекрытий: «Действие» у края, левее — круглая кнопка орудия,
		# выше — «Метнуть»/«Воткнуть», пояс — левее всего (ui_hud_test: actions_layout)
		_anchor_br(main.act_btn, ACT_L, ACT_T, ACT_W, ACT_H)
		main.act_btn.clip_text = true   # длинная подпись не раздвигает кнопку
	use_btn = _round("", "", USE_L, -270.0, 150.0)
	use_btn.pressed.connect(func() -> void: main.hero.tools.use())
	throw_btn = _round("spear", "Метнуть", -400.0, -470.0, 120.0)
	# --- combat: «Метнуть» / «Стрелять» — прицел (combat.gd) ---
	throw_btn.pressed.connect(_aim_pressed)
	stick_btn = _round("spear", "Воткнуть", -560.0, -470.0, 120.0)
	stick_btn.pressed.connect(func() -> void: main.hero.tools.stick())
	var x := BELT_L
	# --- combat: «рука» и пояс: нож, топор, лук ---
	hand_btn = _round("", "Убрать", x, -150.0, 104.0)
	hand_btn.hot = true
	hand_btn.pressed.connect(func() -> void: main.hero.tools.holster())
	x += 118.0
	for id in ["knife", "axe", "bow"]:
		var b := _round(id, IT_name(id), x, -150.0, 104.0)
		b.pressed.connect(_belt_pressed.bind(id))
		belt_btns[id] = b
		x += 118.0
	crouch_btn = _round("crouch", "Присесть", 0.0, 0.0, 104.0)
	crouch_btn.anchor_left = 0.0
	crouch_btn.anchor_right = 0.0
	crouch_btn.offset_left = 420.0
	crouch_btn.offset_right = 524.0
	crouch_btn.offset_top = -150.0
	crouch_btn.offset_bottom = -16.0
	crouch_btn.pressed.connect(func() -> void: main.hero.toggle_crouch())
	tow_btn = _round("rope", "Привязать тушу", -380.0, -740.0, 120.0)
	tow_btn.pressed.connect(func() -> void:
		if main.get("tow") != null:
			main.tow.press())
	ski_btn = _round("skis", "Надеть лыжи", -236.0, -740.0, 120.0)
	ski_btn.pressed.connect(func() -> void:
		main.hero.toggle_skis()
		_ui_t = 0.0)
	# --- /combat ---

func IT_name(id: String) -> String:
	return String(INV.ITEMS.get(id, {}).get("name", id))

func _belt_pressed(id: String) -> void:
	main.hero.tools.toggle(id)
	_ui_t = 0.0

# --- combat: прицел копья или лука ---
func _aim_pressed() -> void:
	if main.get("combat") != null and main.combat != null:
		main.combat.begin_aim("bow" if main.hero.tools.held == "bow" else "spear")
	else:
		main.hero.tools.throw()
# --- /combat ---

## Подпись кнопки «Действие» («Собрать: камень…») не обрезается: шрифт меньше, затем перенос.
func _fit_act_force() -> void:
	_act_txt = "<force>"
	_fit_act()

var _act_txt := ""
var _act_w := 0.0
func _fit_act() -> void:
	var b: Button = main.act_btn
	if b == null or (b.text == _act_txt and is_equal_approx(b.size.x, _act_w)):
		return
	_act_txt = b.text
	_act_w = b.size.x
	b.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	# значок действия слева от подписи (плот, жердь, удочка, сбор…)
	b.icon = ICONS.tex(ICONS.action_id(b.text)) if ICONS.action_id(b.text) != "" else null
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 44)
	UI.fit_button(b, 34, 22, maxf(b.size.x - (96.0 if b.icon != null else 48.0), 40.0))

## Кружки состояний скрыты только на полноэкранных окнах (настройки/пауза, справочник) и в режиме стройки.
## В рюкзаке и внутри избы они остаются на экране. Проверяется каждый кадр, в том числе на паузе.
func modal_open() -> bool:
	if main == null:
		return false
	var camp = main.get("camp")
	if camp != null and camp.build != null and camp.build.active:
		return true
	var st = main.get("settings")
	if st != null and st.is_open():
		return true
	var gd = main.get("guide")
	if gd != null and gd.is_open():
		return true
	return get_tree().paused

var _ui_t := 0.0
func _process(delta: float) -> void:
	if main == null or main.hero == null or main.hero.tools == null:
		return
	if rings != null:
		var hide_rings := modal_open()
		if rings.visible == hide_rings:
			rings.visible = not hide_rings
			queue_redraw()
	if get_tree().paused:
		return
	_fit_act()
	_ui_t -= delta
	if _ui_t > 0.0:
		return
	_ui_t = 0.15
	var hero: Node3D = main.hero
	var t: Node = hero.tools
	var free: bool = hero.state == "walk" and not main.inventory.is_open() and hero.pack_stage == "" and not main.driving_now()
	var ul: String = t.use_label() if free else ""
	use_btn.visible = ul != ""
	if ul != "":
		use_btn.caption = ul
		var aid: String = ICONS.action_id(ul)
		use_btn.icon_id = aid if aid != "" and t.held == "" else (t.held if t.held != "" else "fiber")
		use_btn.queue_redraw()
	# --- combat: «Метнуть» для копья, «Стрелять» для лука ---
	var bow: bool = t.held == "bow"
	throw_btn.visible = free and (t.can_shoot() if bow else t.can_throw())
	if throw_btn.visible and throw_btn.icon_id != t.held:
		throw_btn.icon_id = t.held
		throw_btn.caption = "Стрелять" if bow else "Метнуть"
		throw_btn.queue_redraw()
	stick_btn.visible = free and t.can_stick()
	if stick_btn.visible and stick_btn.icon_id != t.held:
		stick_btn.icon_id = t.held
		stick_btn.queue_redraw()
	# --- combat: кнопки — по месту вещи (рука / пояс / спина / короб) ---
	for id: String in belt_btns:
		var b: RoundBtn = belt_btns[id]
		var pl: String = t.place_of(id)
		b.visible = free and pl != ""
		var h: bool = pl == "hand"
		var dm: bool = pl == "pack"
		if b.hot != h or b.dim != dm:
			b.hot = h
			b.dim = dm
			b.caption = ("Убрать" if h else IT_name(id))
			b.queue_redraw()
	var hid: String = t.held
	hand_btn.visible = free and hid != "" and hid != "log" and not t.is_long(hid) and not belt_btns.has(hid)
	if hand_btn.visible and hand_btn.icon_id != hid:
		hand_btn.icon_id = hid
		hand_btn.queue_redraw()
	crouch_btn.visible = free and (hero.crouch or t.can_crouch())
	var cc := "Встать" if hero.crouch else "Присесть"
	if crouch_btn.caption != cc or crouch_btn.hot != hero.crouch:
		crouch_btn.caption = cc
		crouch_btn.hot = hero.crouch
		crouch_btn.queue_redraw()
	# --- /combat ---
	var tl: String = main.tow.label() if main.get("tow") != null else ""
	tow_btn.visible = free and tl != ""
	if tow_btn.visible and tow_btn.caption != tl:
		tow_btn.caption = tl
		tow_btn.queue_redraw()
	var on_sk: bool = hero.on_skis()
	ski_btn.visible = free and (on_sk or hero.has_skis())
	var sl := "Снять лыжи" if on_sk else "Надеть лыжи"
	if ski_btn.caption != sl or ski_btn.hot != on_sk:
		ski_btn.caption = sl
		ski_btn.hot = on_sk
		ski_btn.queue_redraw()

## Значки состояний (промок, мёрзнете, кровотечение…): [[текст, цвет, id, значение 0..1 или -1]].
## Рисуются мелкими кружками под основными (hud_rings.gd); id и значение необязательны.
var chips: Array = []
const CHIP_IDS := {"Творческий": "creative", "На плоту": "raft", "Промок": "wet", "Мёрзн": "cold", "Тепло": "warm", "В тепле": "warm",
		"В укрытии": "shelter", "Жажда": "thirst", "Голод": "hunger", "Кровотеч": "bleed", "Перелом": "fracture", "Хромот": "limp",
		"Тяжёл": "heavy", "Вязнете": "swamp", "Тонкий": "thin_ice"}
func set_chips(c: Array) -> void:
	chips = c
	var st: Array = []
	for ch: Array in c:
		var id := String(ch[2]) if ch.size() > 2 else ""
		if id == "":
			for k: String in CHIP_IDS:
				if String(ch[0]).begins_with(k):
					id = CHIP_IDS[k]
		# жажда и голод — уже основные кружки (мигают при критическом уровне)
		if id in ["thirst", "hunger"]:
			continue
		st.append([ch[0], ch[1], id, float(ch[3]) if ch.size() > 3 else -1.0])
	rings.set_states(st)
	queue_redraw()

## Вырез экрана: от безопасной зоны интерфейса (camp_ui.safe_rect) или заданный тестом.
func insets() -> Vector4:
	if safe_test.x >= 0.0:
		return safe_test
	if main != null and main.get("camp") != null and main.camp != null and main.camp.ui != null:
		var sr: Rect2 = main.camp.ui.safe_rect()
		return Vector4(sr.position.x, sr.position.y, size.x - sr.end.x, size.y - sr.end.y)
	return Vector4.ZERO

func place_rings() -> void:
	var ins := insets()
	var p := Vector2(maxf(18.0, ins.x), maxf(16.0, ins.y))
	if rings.position != p:
		rings.position = p
		queue_redraw()

func set_state(v: Array, text: String, inf: String) -> void:
	vals = v
	place_rings()
	rings.set_values(v)
	if text != clock or inf != info:
		queue_redraw()
	clock = text
	info = inf

## Берестяная табличка: светлая подложка, неровная тёмная рамка.
func _plate(r: Rect2) -> void:
	draw_rect(Rect2(r.position + Vector2(4, 5), r.size), Color(0, 0, 0, 0.25))
	draw_rect(r, UI.PANEL_SOFT)
	draw_rect(Rect2(r.position + Vector2(5, 5), r.size - Vector2(10, 10)), UI.PANEL)
	draw_rect(r, UI.BORDER, false, 2.0)

func _draw() -> void:
	var f := ThemeDB.fallback_font
	var ins := insets()
	var pr := Rect2(rings.position, rings.size)
	var info_h := 40.0
	if info != "":
		# длинная подсказка переносится на вторую строку, а не обрезается
		var tsz := f.get_multiline_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, 860, 22)
		var w := minf(tsz.x + 36.0, 900.0)
		info_h = maxf(40.0, tsz.y + 16.0)
		var ir := Rect2(pr.position.x, pr.end.y + 8, w, info_h)
		_plate(ir)
		draw_multiline_string(f, Vector2(ir.position.x + 18, ir.position.y + 28), info, HORIZONTAL_ALIGNMENT_LEFT, 860, 22, -1, INK)
	if clock != "":
		var cw := f.get_string_size(clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 40.0
		var cr := Rect2(size.x - cw - maxf(20.0, ins.z), maxf(16.0, ins.y), cw, 44)
		_plate(cr)
		draw_string(f, Vector2(cr.position.x + 20, cr.position.y + 31), clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
