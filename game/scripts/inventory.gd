extends Control
## Инвентарь — берестяной короб. Открывается кнопкой «Рюкзак» (или I / Tab): герой снимает
## короб, ставит перед собой и открывает; тогда появляется лист. Четыре вкладки: «Короб» (вещи с
## фильтром, сортировкой и прокруткой, рука и пояс), «Ремесло» (рецепты items.gd с фильтром и
## подсказкой, чего и где добыть), «Одежда» (слоты: голова, туловище, ноги, руки, обувь, спина, снег)
## и «Карта» (исследованные клетки, ориентиры).
## «Закрыть» — герой закрывает короб и закидывает его на плечи. Пока короб открыт, идти нельзя.
## Данные — main.inv (вид → количество); то, что в руке, на поясе, за спиной и надето, в вес короба не входит.
##
## Для других команд: add_item(id, n) / remove_item(id, n) / count(id) / can_add(id);
## capacity() — вместимость (15 кг + рюкзак на спине); available(id) — сколько можно потратить;
## station_ok(station) спрашивает main.station_near(station), если такой метод есть.

const CAPACITY := 15.0       # базовая вместимость короба; с рюкзаком — capacity()
const COLS := 5
const PCELL := 96.0
const PGAP := 8.0
const PROWS := 4
const GRID := Vector2(36, 156)
const LIST_B := 640.0        # нижняя граница прокручиваемых списков
const CHIP_Y := 108.0
const CHIP_H := 40.0
const TRACK_X := 610.0
const SHEET_W := 980.0
const SHEET_H := 782.0
const UI = preload("res://scripts/ui_palette.gd")
const IT = preload("res://scripts/items.gd")
const ITEMS = IT.DEF
const ICONS = preload("res://scripts/icons.gd")  # core: значки из моделей
# рецепты, которых нет в items.gd: расколоть два камня — получить кремнёвый скол
const EXTRA := {"flint": {"pebble": 2}, "meat_raw": {"carcass_small": 1}}
# сколько выходит и чем делается (разделать тушку — ножом)
const EXTRA_OUT := {"meat_raw": 2}
const EXTRA_TOOL := {"meat_raw": "knife"}
const ROW_H := 50.0
const SORTS := ["Тип", "А-Я", "Вес", "Число"]
const SLOTS := ["head", "body", "legs", "hands", "feet", "back", "snow"]
const SLOT_NAME := {"head": "Голова", "body": "Туловище", "legs": "Ноги", "hands": "Руки", "feet": "Обувь", "back": "Спина", "snow": "По снегу"}
const STATION_NAME := {"fire": "костёр или печь", "stove": "печь", "camp": "верстак, стол или колода", "rack": "вешало или сушило", "smoke": "коптильня"}

var main: Node3D
var sheet := Control.new()
var shown := 0.0        # 0..1 — видимость листа
var cam_k := 0.0        # 0..1 — камера наезжает на героя
var sel := ""
var tab := 0            # 0 — короб, 1 — ремесло, 2 — одежда, 3 — карта
var rsel := ""          # выбранный рецепт
var btn_use: Button
var btn_belt: Button
var btn_drop: Button
var btn_close: Button
var filter := "all"     # фильтр короба
var cfilter := "all"    # фильтр ремесла ("ready" — только то, что можно сделать сейчас)
var sort_mode := 0
var scr := [0.0, 0.0, 0.0]   # прокрутка (px): короб, ремесло, одежда
var map_off := Vector2.ZERO  # сдвиг карты, клеток
var _base_dist := 12.0
var _base_pitch := 45.0
var _base_yaw := 0.0
var _view_yaw := 0.0
var _active := false
var _drag := ""           # "", "list", "bar", "map"
var _drag_y := 0.0
var _drag_scr := 0.0
var _drag_pos := Vector2.ZERO
var _drag_moved := 0.0
var _bar_off := 0.0
var _down_pos := Vector2.ZERO
var _last_down_ms := -1000
var _last_down_pos := Vector2(-99, -99)
var _edge := PackedVector2Array()
var _blots: Array = []
var _chip_cache: Array = []

func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.anchor_left = 1.0
	sheet.anchor_right = 1.0
	sheet.anchor_bottom = 1.0
	sheet.offset_left = -1010.0
	sheet.offset_right = -30.0
	sheet.offset_top = 66.0
	sheet.offset_bottom = -16.0
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet.visible = false
	sheet.draw.connect(_draw_sheet)
	sheet.gui_input.connect(_sheet_input)
	add_child(sheet)
	btn_use = _button("Съесть", Rect2(36, 650, 214, 100))
	btn_use.pressed.connect(_use)
	btn_belt = _button("На пояс", Rect2(266, 650, 214, 100))
	btn_belt.pressed.connect(_belt)
	btn_drop = _button("Выбросить", Rect2(496, 650, 214, 100))
	btn_drop.pressed.connect(_drop)
	btn_close = _button("Закрыть", Rect2(730, 650, 214, 100))
	btn_close.pressed.connect(close)
	# неровный край листа и пятна краски — один раз
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var w := 980.0
	var h := 782.0
	var pts := []
	for i in 40:
		pts.append(Vector2(w * i / 40.0, rng.randf_range(-4, 5)))
	for i in 32:
		pts.append(Vector2(w + rng.randf_range(-5, 4), h * i / 32.0))
	for i in 40:
		pts.append(Vector2(w * (1.0 - i / 40.0), h + rng.randf_range(-5, 4)))
	for i in 32:
		pts.append(Vector2(rng.randf_range(-4, 5), h * (1.0 - i / 32.0)))
	_edge = PackedVector2Array(pts)
	for i in 70:
		_blots.append([Vector2(rng.randf_range(20, w - 20), rng.randf_range(20, h - 20)), rng.randf_range(18, 90), rng.randf_range(-0.07, 0.07)])
	if main != null and main.hud != null:
		main.hud.bag_btn.pressed.connect(toggle)

func _button(t: String, r: Rect2) -> Button:
	var b := Button.new()
	b.text = t
	b.position = r.position
	b.size = r.size
	b.focus_mode = Control.FOCUS_NONE
	style_button(b, 32)
	sheet.add_child(b)
	return b

## Кнопка в стиле листа: тёмное дерево, светлые буквы (общая с HUD).
static func style_button(b: Button, fs: int) -> void:
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", UI.TEXT)
	b.add_theme_color_override("font_pressed_color", UI.TEXT)
	b.add_theme_color_override("font_hover_color", UI.ACCENT_HI)
	b.add_theme_color_override("font_disabled_color", UI.TEXT_MUTED)
	var cols := {"normal": UI.PANEL_SOFT, "hover": UI.PANEL_HOVER, "pressed": UI.PANEL_PRESSED, "disabled": UI.PANEL}
	for k: String in cols:
		var sb := StyleBoxFlat.new()
		sb.bg_color = cols[k]
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(2)
		sb.border_color = UI.BORDER
		sb.shadow_color = Color(0, 0, 0, 0.24)
		sb.shadow_size = 3
		sb.shadow_offset = Vector2(1, 2)
		b.add_theme_stylebox_override(k, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

# ---------- открытие и закрытие ----------

func toggle() -> void:
	if _active:
		close()
	else:
		open()

func open() -> void:
	if _active or main == null:
		return
	if not main.hero.pack_open():
		main._say("Сейчас короб не снять")
		return
	_active = true
	_base_dist = main.rig.distance
	_base_pitch = main.rig.pitch
	_base_yaw = main.rig.rotation.y
	# вид спереди-справа на три четверти: виден и герой, и короб перед ним (слева от листа)
	_view_yaw = float(main.hero.body.rotation.y) - 0.9
	sel = ""
	_pick_default()

func close() -> void:
	if not _active:
		return
	main.hero.pack_close()

## Сбросить без анимации (удар зверя, гибель).
func abort() -> void:
	if main != null and main.hero.pack_stage != "":
		main.hero.pack_abort()

func is_open() -> bool:
	return _active

func _process(delta: float) -> void:
	if main == null:
		return
	if OS.get_environment("INV_SHOTS") != "":
		_test_shots(delta)
	var hero: Node3D = main.hero
	var stage: String = hero.pack_stage
	if _active and stage == "":
		_active = false
	var want_sheet := 1.0 if (_active and stage == "open") else 0.0
	shown = move_toward(shown, want_sheet, delta * 4.0)
	sheet.visible = shown > 0.01
	sheet.modulate.a = shown
	var rin := _right_inset()
	sheet.offset_left = -(SHEET_W + rin) + (1.0 - _ease(shown)) * 120.0
	sheet.offset_right = -rin + (1.0 - _ease(shown)) * 120.0
	sheet.offset_bottom = -maxf(16.0, _bottom_inset())
	# камера мягко наезжает и сдвигает героя влево от листа
	var want_cam := 1.0 if _active else 0.0
	var was := cam_k
	cam_k = move_toward(cam_k, want_cam, delta / 1.6)
	if cam_k > 0.0 or was > 0.0:
		var k := _ease(cam_k)
		main.rig.distance = lerpf(_base_dist, 4.6, k)
		main.rig.pitch = lerpf(_base_pitch, 30.0, k)
		main.rig.rotation.y = lerp_angle(_base_yaw, _view_yaw, k)
		main.rig.cam.h_offset = k * 0.42 * main.rig.distance * _ease(shown * 0.6 + (0.4 if stage != "" else 0.0))
	var busy := _active or stage != ""
	main.hud.bag_btn.visible = not busy and hero.state == "walk"
	main.joy.visible = not busy
	if sheet.visible:
		_update_buttons()
		sheet.queue_redraw()

func _update_buttons() -> void:
	var tools: Node = main.hero.tools
	if tab == 1:
		btn_use.text = "Сделать"
		var ok := rsel != "" and _ready_now(rsel)
		btn_use.disabled = rsel == ""
		btn_use.modulate = Color(1, 1, 1, 1.0 if ok else 0.55)
		btn_belt.visible = false
		btn_drop.visible = false
		UI.fit_button(btn_use, 32, 18, btn_use.size.x - 24.0)
		return
	if tab >= 2:
		btn_use.modulate = Color.WHITE
		btn_belt.visible = false
		btn_drop.visible = false
		btn_use.text = "Надеть"
		btn_use.disabled = true
		if tab == 2:
			var sl := String(ITEMS.get(sel, {}).get("wear", ""))
			btn_use.disabled = sl == ""
			btn_use.text = "Снять" if sl != "" and String(main.worn.get(sl, "")) == sel else "Надеть"
		else:
			btn_use.visible = true
			btn_use.text = "К себе"
			btn_use.disabled = false
		return
	btn_use.modulate = Color.WHITE
	btn_belt.visible = true
	btn_drop.visible = true
	btn_drop.disabled = sel == ""
	var d: Dictionary = ITEMS.get(sel, {})
	if d.has("wear"):
		var worn_here := String(main.worn.get(String(d["wear"]), "")) == sel
		btn_use.text = "Снять" if worn_here else "Надеть"
		btn_use.disabled = false
		btn_belt.text = "На пояс"
		btn_belt.disabled = true
	elif d.has("tool"):
		btn_use.text = "Убрать" if tools.held == sel else "В руку"
		btn_use.disabled = false
		btn_belt.text = "С пояса" if tools.belt.has(sel) else "На пояс"
		btn_belt.disabled = not d.get("belt", false)
		if d.get("back", false):  # --- combat: лук — за спину ---
			btn_belt.text = "Со спины" if tools.back == sel else "За спину"
			btn_belt.disabled = false
	else:
		var cure := d.has("cure") or sel == "bandage"
		btn_use.text = "Применить" if cure else "Съесть"
		btn_use.disabled = sel == "" or not (d.has("eat") or cure)
		btn_belt.text = "На пояс"
		btn_belt.disabled = true
	UI.fit_button(btn_use, 32, 18, btn_use.size.x - 24.0)
	UI.fit_button(btn_belt, 32, 18, btn_belt.size.x - 24.0)

func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)

## Отступы безопасной зоны (вырез камеры, жестовая полоса), канва 1920×864.
func _right_inset() -> float:
	var m := 30.0
	if main != null and main.camp != null and main.camp.ui != null:
		var sr: Rect2 = main.camp.ui.safe_rect()
		var sz: Vector2 = main.camp.ui.size
		if sz.x > 100.0:
			m = maxf(m, sz.x - sr.end.x + 10.0)
	return m

func _bottom_inset() -> float:
	if main != null and main.camp != null and main.camp.ui != null:
		var sr: Rect2 = main.camp.ui.safe_rect()
		var sz: Vector2 = main.camp.ui.size
		if sz.y > 100.0:
			return maxf(0.0, sz.y - sr.end.y)
	return 0.0

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var kc: int = e.keycode
		if kc == KEY_I or kc == KEY_TAB or kc == KEY_B:
			toggle()
			get_viewport().set_input_as_handled()
		elif kc == KEY_ESCAPE and _active:
			close()
			get_viewport().set_input_as_handled()

# ---------- данные ----------

func _group(id: String) -> String:
	return IT.group_of(id)

## Вещи короба по фильтру и сортировке.
func _kinds() -> Array:
	var out := []
	for k in main.inv.keys():
		if int(main.inv[k]) > 0 and (filter == "all" or _group(String(k)) == filter):
			out.append(String(k))
	var gi := func(id: String) -> int:
		return IT.GROUP_ORDER.find(_group(id))
	var tw := func(id: String) -> float:
		return float(ITEMS.get(id, {}).get("w", 0.3)) * int(main.inv.get(id, 0))
	out.sort_custom(func(a: String, b: String) -> bool:
		match sort_mode:
			1:
				return _name(a) < _name(b)
			2:
				var wa: float = tw.call(a)
				var wb: float = tw.call(b)
				return wa > wb if absf(wa - wb) > 0.001 else _name(a) < _name(b)
			3:
				var ca := int(main.inv.get(a, 0))
				var cb := int(main.inv.get(b, 0))
				return ca > cb if ca != cb else _name(a) < _name(b)
		# по типу: орудия первыми, затем по группам, затем по названию
		var ta := int(ITEMS.get(a, {}).has("tool"))
		var tb := int(ITEMS.get(b, {}).has("tool"))
		if ta != tb:
			return ta > tb
		var ga: int = gi.call(a)
		var gb: int = gi.call(b)
		if ga != gb:
			return ga < gb
		return _name(a) < _name(b))
	return out

func count(id: String) -> int:
	return int(main.inv.get(id, 0))

## Сколько можно потратить: всё, кроме надетого и лежащего в руке, на поясе и за спиной.
func available(id: String) -> int:
	var have := count(id)
	if main == null or main.hero == null:
		return have
	if main.hero.tools != null:
		have -= int(main.hero.tools.equipped_count(id))
	for slot: String in main.worn:
		if String(main.worn[slot]) == id:
			have -= 1
	return maxi(have, 0)

## Вместимость короба с учётом надетого рюкзака, кг.
func capacity() -> float:
	var c := CAPACITY
	if main != null:
		var id := String(main.worn.get("back", ""))
		if id != "":
			c += float(ITEMS.get(id, {}).get("cap", 0.0))
	return c

## Множитель погружения в снег от снегоступов и лыж (1 — без них).
func snow_k() -> float:
	var id := String(main.worn.get("snow", "")) if main != null else ""
	return float(ITEMS.get(id, {}).get("snow_k", 1.0)) if id != "" else 1.0

## Множитель скорости по снегу (лыжи ускоряют).
func snow_speed() -> float:
	var id := String(main.worn.get("snow", "")) if main != null else ""
	return float(ITEMS.get(id, {}).get("snow_speed", 1.0)) if id != "" else 1.0

func add_item(id: String, n: int = 1) -> bool:
	if n <= 0:
		return false
	if main == null:
		return false
	if not bool(main.get("creative_mode")) and not can_add(id, n):
		return false
	main.inv[id] = count(id) + n
	return int(main.inv[id]) >= n

func remove_item(id: String, n: int = 1) -> bool:
	if n <= 0:
		return true
	var worn_count := 0
	for slot: String in main.worn:
		if String(main.worn[slot]) == id:
			worn_count += 1
	if count(id) - worn_count < n:
		return false
	main.inv[id] = count(id) - n
	if int(main.inv[id]) <= 0:
		main.inv.erase(id)
	if main.hero.tools != null:
		main.hero.tools.sync()
	return true

## Вес в коробе: то, что в руке, на поясе, за спиной и надето, не считается.
func weight() -> float:
	var w := 0.0
	var tools: Node = main.hero.tools if main.hero != null else null
	for k in main.inv.keys():
		var n := int(main.inv[k])
		if tools != null:
			n -= tools.equipped_count(k)
		for slot: String in main.worn:
			if String(main.worn[slot]) == String(k):
				n -= 1
		w += float(ITEMS.get(k, {}).get("w", 0.3)) * maxi(n, 0)
	return w

func can_add(kind: String, amount: int = 1) -> bool:
	if amount <= 0:
		return true
	if main != null and bool(main.get("creative_mode")):
		return true
	return weight() + float(ITEMS.get(kind, {}).get("w", 0.3)) * float(amount) <= capacity() + 0.001

func _name(kind: String) -> String:
	if ITEMS.has(kind):
		return ITEMS[kind]["name"]
	return String(main.PICK_NAME.get(kind, kind)).capitalize()

func _pick_default() -> void:
	var ks := _kinds()
	if not ks.has(sel):
		sel = ks[0] if not ks.is_empty() else ""

# ---------- ремесло ----------

func recipe(id: String) -> Dictionary:
	if EXTRA.has(id):
		return EXTRA[id]
	return ITEMS.get(id, {}).get("craft", {})

func _station(id: String) -> String:
	return String(ITEMS.get(id, {}).get("station", "")) if not EXTRA.has(id) else ""

func station_ok(st: String) -> bool:
	if main != null and bool(main.get("creative_mode")):
		return true
	if st == "":
		return true
	if main != null and main.has_method("station_near"):
		return bool(main.call("station_near", st))
	return false

func _ready_now(id: String) -> bool:
	return missing(id).is_empty() and station_ok(_station(id)) and _tool_ok(id)

## Все рецепты (с учётом фильтра): сначала то, что можно сделать сейчас.
func recipes() -> Array:
	var out: Array = []
	for id: String in EXTRA:
		out.append(id)
	for id: String in ITEMS:
		if ITEMS[id].has("craft"):
			out.append(id)
	if cfilter != "all":
		out = out.filter(func(id: String) -> bool:
			if cfilter == "ready":
				return _ready_now(id)
			return _group(id) == cfilter)
	var readiness := func(id: String) -> Array:
		var miss: Dictionary = missing(id)
		var total := 0
		for amount: int in miss.values():
			total += amount
		return [1 if miss.is_empty() and station_ok(_station(id)) and _tool_ok(id) else 0, -total, _name(id)]
	out.sort_custom(func(a: String, b: String) -> bool:
		var ra: Array = readiness.call(a)
		var rb: Array = readiness.call(b)
		if int(ra[0]) != int(rb[0]):
			return int(ra[0]) > int(rb[0])
		if int(ra[1]) != int(rb[1]):
			return int(ra[1]) > int(rb[1])
		return String(ra[2]) < String(rb[2]))
	return out

## Чего не хватает: {id: сколько}.
func missing(id: String) -> Dictionary:
	if main != null and bool(main.get("creative_mode")):
		return {}
	var out := {}
	var rc := recipe(id)
	for k: String in rc:
		var have := available(k)
		if have < int(rc[k]):
			out[k] = int(rc[k]) - have
	return out

func _tool_ok(id: String) -> bool:
	if main != null and bool(main.get("creative_mode")):
		return true
	# --- core: need [id] из items.gd — нужно иметь (нож, горшок, кружка), не тратится ---
	for t: String in ITEMS.get(id, {}).get("need", []):
		if count(t) <= 0:
			return false
	# --- /core ---
	return not EXTRA_TOOL.has(id) or main.hero.has_tool(String(EXTRA_TOOL[id]))

## Что мешает сделать вещь, по-русски: станция, орудия, материалы с источниками. "" — можно.
func craft_block_reason(id: String) -> String:
	var parts := PackedStringArray()
	var st := _station(id)
	if st != "" and not station_ok(st):
		parts.append("нужно: " + String(STATION_NAME.get(st, st)))
	if not _tool_ok(id):
		var lack := PackedStringArray()
		for t: String in ITEMS.get(id, {}).get("need", []):
			if count(t) <= 0:
				lack.append(_name(t).to_lower())
		if EXTRA_TOOL.has(id) and not main.hero.has_tool(String(EXTRA_TOOL[id])):
			lack.append(_name(String(EXTRA_TOOL[id])).to_lower())
		parts.append("нужны орудия: " + ", ".join(lack))
	var miss := missing(id)
	if not miss.is_empty():
		parts.append("не хватает: " + "; ".join(IT.shortage_text(miss)))
	return ". ".join(parts)

func craft(id: String) -> bool:
	if not missing(id).is_empty() or not station_ok(_station(id)) or not _tool_ok(id):
		return false
	var rc := recipe(id)
	var output_count := int(EXTRA_OUT.get(id, ITEMS.get(id, {}).get("out", 1)))
	var creative := main != null and bool(main.get("creative_mode"))
	# Транзакция крафта: проверяем вместимость до списания, затем фиксируем
	# снимок инвентаря и откатываем его целиком при любом отказе выдачи.
	var before: Dictionary = main.inv.duplicate(true)
	if not creative:
		var consumed_weight := 0.0
		for k: String in rc:
			consumed_weight += float(ITEMS.get(k, {}).get("w", 0.3)) * float(rc[k])
		var output_weight := float(ITEMS.get(id, {}).get("w", 0.3)) * float(output_count)
		if weight() - consumed_weight + output_weight > capacity() + 0.001:
			main._say("В коробе нет места для готового предмета")
			return false
		for k: String in rc:
			if not remove_item(k, int(rc[k])):
				main.inv = before
				main.hero.tools.sync()
				return false
	if not add_item(id, output_count):
		main.inv = before
		main.hero.tools.sync()
		return false
	main._say("Сделано: " + _name(id).to_lower())
	if main.sfx != null:
		main.sfx.play_at("chop" if id == "flint" else "cut", main.hero.position + Vector3(0, 0.6, 0), -2.0, 1.3)
	if ITEMS.get(id, {}).get("hands", false):
		main.hero.tools.give_long(id)
	return true

# ---------- кнопки ----------

func _use() -> void:
	if tab == 1:
		if rsel == "":
			return
		if not _ready_now(rsel):
			var why := craft_block_reason(rsel)
			main._say(("Нельзя сделать: " + why) if why != "" else "Нельзя сделать")
			return
		craft(rsel)
		return
	if tab == 2:
		if sel != "":
			_wear_toggle(sel)
		return
	if tab == 3:
		map_off = Vector2.ZERO
		return
	if sel == "":
		return
	var d: Dictionary = ITEMS.get(sel, {})
	if d.has("wear"):
		_wear_toggle(sel)
		return
	if d.has("tool"):
		# --- combat: состояние рук и пояса — только через hero_tools ---
		var tools: Node = main.hero.tools
		if tools.held == sel:
			tools.to_pack(sel)
		else:
			tools.draw(sel)
		return
	if sel == "bandage":
		main.bandage()
		_pick_default()
		return
	if not d.has("eat") and not d.has("cure"):
		return
	if String(d.get("cure", "")) == "fracture" and not main.injuries.has("перелом ноги"):
		main._say("Перелома нет: шина пригодится позже")
		return
	# сначала списываем вещь: съеденное не остаётся в коробе и не пропадает без эффекта
	var id := sel
	if not remove_item(id, 1):
		main._say("Эту вещь сейчас нельзя использовать")
		return
	var e: Array = d.get("eat", [0.0, 0.0, 0.0])
	# --- core: миска и ложка (сытнее), горячее греет — main.core_eat() ---
	if main.has_method("core_eat"):
		e = main.core_eat(id, e)
	# --- /core ---
	main.hunger = clampf(float(main.hunger) + float(e[0]), 0.0, 1.0)
	main.thirst = clampf(float(main.thirst) + float(e[1]), 0.0, 1.0)
	if float(e[2]) < 0.0:
		main.health = maxf(0.05, float(main.health) + float(e[2]))
		main.flash.color.a = 0.25
		main._say("Мухомор! Отравление")
	else:
		if float(e[2]) > 0.0:
			main.health = minf(1.0, float(main.health) + float(e[2]))
		main._say(("Применил: " if d.has("cure") else "Съел: ") + _name(id).to_lower())
	if d.has("cure"):
		_cure(String(d["cure"]))
	main.hero.pack_eat()
	_pick_default()

## Лечебное действие вещи: wound — рана и кровь, fracture — перелом (шина).
func _cure(kind: String) -> void:
	match kind:
		"wound":
			main.bleed = 0.0
			for k in main.injuries.keys():
				if String(k).begins_with("рана"):
					main.injuries[k] = minf(float(main.injuries[k]), 8.0)
		"fracture":
			main.injuries["перелом ноги"] = minf(float(main.injuries["перелом ноги"]), 36.0)
			main._say("Шина наложена: нога заживает быстрее")

func _belt() -> void:
	var tools: Node = main.hero.tools
	# --- combat: лук — за спину и обратно в короб ---
	if sel != "" and ITEMS.get(sel, {}).get("back", false):
		if tools.back == sel:
			tools.to_pack(sel)
		else:
			tools.to_back(sel)
		return
	# --- /combat ---
	if sel == "" or not ITEMS.get(sel, {}).get("belt", false):
		return
	if tools.belt.has(sel):
		tools.to_pack(sel)
	else:
		tools.to_belt(sel)

func _drop() -> void:
	if sel == "":
		return
	var id := sel
	# сначала убираем вещь из короба; если не вышло (надета, в руке) — на землю ничего не кладём
	if not remove_item(id, 1):
		main._say("Сначала снимите эту вещь")
		return
	# охота (hunt.gd): шкура, мясо, тушка ложатся на землю моделью
	if main.get("hunt") != null:
		var yaw: float = main.hero.body.rotation.y
		main.hunt.drop_item(id, main.hero.position + Vector3(sin(yaw), 0, cos(yaw)) * 0.8)
	main._say("Выбросил: " + _name(id).to_lower())
	_pick_default()

# ---------- ввод: касания и мышь сведены к одним действиям ----------

## Окно прокручиваемого списка текущей вкладки: Rect2(x, y, ширина, высота).
func _view() -> Rect2:
	match tab:
		0:
			return Rect2(GRID.x, GRID.y, COLS * PCELL + (COLS - 1) * PGAP, PROWS * (PCELL + PGAP) - PGAP)
		1:
			return Rect2(GRID.x, GRID.y, 574, LIST_B - GRID.y)
	return Rect2(GRID.x, 124.0, 574, LIST_B - 124.0)

func _row_h() -> float:
	return PCELL + PGAP if tab == 0 else ROW_H

func _items_count() -> int:
	match tab:
		0:
			return int(ceil(float(_kinds().size()) / COLS))
		1:
			return recipes().size()
	return _wearables().size()

func _vis_rows() -> int:
	var v := _view()
	return int((v.size.y + (PGAP if tab == 0 else 0.0)) / _row_h())

func _max_scroll() -> float:
	return maxf(0.0, float(_items_count() - _vis_rows()) * _row_h())

## Прокрутка, привязанная к строкам.
func _scroll_now() -> float:
	if tab > 2:
		return 0.0
	var rh := _row_h()
	scr[tab] = clampf(float(scr[tab]), 0.0, _max_scroll())
	return roundf(float(scr[tab]) / rh) * rh

func _scroll_by(rows: float) -> void:
	if tab > 2:
		return
	scr[tab] = clampf(float(scr[tab]) + rows * _row_h(), 0.0, _max_scroll())
	sheet.queue_redraw()

func _sheet_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		var st := e as InputEventScreenTouch
		if st.pressed:
			_ptr_down(st.position, true)
		else:
			_ptr_up()
	elif e is InputEventScreenDrag:
		_ptr_move((e as InputEventScreenDrag).position)
	elif e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_scroll_by(-1.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_scroll_by(1.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_ptr_down(mb.position, false)
			else:
				_ptr_up()
	elif e is InputEventMouseMotion and _drag != "":
		_ptr_move((e as InputEventMouseMotion).position)

func _ptr_down(pos: Vector2, from_touch: bool) -> void:
	# одно касание приходит и как касание, и как эмулированная мышь: второе игнорируем
	var now := Time.get_ticks_msec()
	if not from_touch and now - _last_down_ms < 150 and pos.distance_to(_last_down_pos) < 6.0:
		return
	if from_touch:
		_last_down_ms = now
		_last_down_pos = pos
	_down_pos = pos
	_drag = ""
	_drag_moved = 0.0
	if pos.y < 100.0 and pos.x > 210.0 and pos.x < 910.0:
		tab = clampi(int((pos.x - 210.0) / 175.0), 0, 3)
		if tab == 0:
			_pick_default()
		sheet.queue_redraw()
		return
	if tab <= 1 and pos.y >= CHIP_Y and pos.y < CHIP_Y + CHIP_H and pos.x >= 30.0 and pos.x <= 610.0:
		for c: Array in _chips():
			if (c[2] as Rect2).has_point(pos):
				_chip_pressed(String(c[0]))
				break
		sheet.queue_redraw()
		return
	if tab == 3:
		if Rect2(76.0, 142.0, 29.0 * 18.0, 25.0 * 18.0).has_point(pos):
			_drag = "map"
			_drag_pos = pos
		elif map_off != Vector2.ZERO and Rect2(644.0, 570.0, 280.0, 48.0).has_point(pos):
			map_off = Vector2.ZERO
		sheet.queue_redraw()
		return
	if tab == 2 and Rect2(660.0, 548.0, 250.0, 56.0).has_point(pos):
		if sel != "":
			_wear_toggle(sel)
		sheet.queue_redraw()
		return
	var v := _view()
	var ms := _max_scroll()
	if ms > 0.0 and pos.x >= TRACK_X - 6.0 and pos.x <= TRACK_X + 34.0 and pos.y >= v.position.y and pos.y <= v.end.y:
		_drag = "bar"
		var th := _thumb()
		_bar_off = pos.y - th.position.y if th.has_point(pos) else th.size.y * 0.5
		_bar_apply(pos.y)
		sheet.queue_redraw()
		return
	if pos.x >= v.position.x and pos.x <= v.end.x + 12.0 and pos.y >= v.position.y and pos.y <= v.end.y:
		_drag = "list"
		_drag_y = pos.y
		_drag_scr = float(scr[tab])

func _ptr_move(pos: Vector2) -> void:
	match _drag:
		"list":
			var dy := pos.y - _drag_y
			_drag_moved = maxf(_drag_moved, absf(dy))
			scr[tab] = clampf(_drag_scr - dy, 0.0, _max_scroll())
		"bar":
			_bar_apply(pos.y)
		"map":
			map_off -= (pos - _drag_pos) / 18.0
			map_off = Vector2(clampf(map_off.x, -400.0, 400.0), clampf(map_off.y, -400.0, 400.0))
			_drag_pos = pos
	sheet.queue_redraw()

func _ptr_up() -> void:
	if _drag == "list" and _drag_moved < 14.0:
		_tap(_down_pos)
	_drag = ""
	sheet.queue_redraw()

## Полоса прокрутки: рейка и ползунок.
func _track() -> Rect2:
	var v := _view()
	return Rect2(TRACK_X, v.position.y, 22.0, v.size.y)

func _thumb() -> Rect2:
	var t := _track()
	var ms := _max_scroll()
	var total := float(_items_count()) * _row_h()
	var h := maxf(42.0, t.size.y * minf(1.0, t.size.y / maxf(total, 1.0)))
	var y := t.position.y + (t.size.y - h) * (float(scr[tab]) / ms if ms > 0.0 else 0.0)
	return Rect2(t.position.x + 3.0, y, 16.0, h)

func _bar_apply(py: float) -> void:
	var t := _track()
	var th := _thumb()
	var top := clampf(py - _bar_off, t.position.y, t.end.y - th.size.y)
	scr[tab] = (top - t.position.y) / maxf(t.size.y - th.size.y, 1.0) * _max_scroll()

## Короткое касание списка: выбрать вещь, рецепт или одежду под пальцем.
func _tap(pos: Vector2) -> void:
	var v := _view()
	var off := _scroll_now()
	match tab:
		0:
			var p := pos - v.position + Vector2(0, off)
			var cx := int(p.x / (PCELL + PGAP))
			var cy := int(p.y / (PCELL + PGAP))
			if p.x >= 0 and p.y >= 0 and cx < COLS:
				var i := cy * COLS + cx
				var ks := _kinds()
				if i < ks.size():
					sel = ks[i]
		1:
			var rs := recipes()
			var i2 := int((pos.y - v.position.y + off) / ROW_H)
			if i2 >= 0 and i2 < rs.size():
				rsel = rs[i2]
		2:
			var ws := _wearables()
			var i3 := int((pos.y - v.position.y + off) / ROW_H)
			if i3 >= 0 and i3 < ws.size():
				sel = ws[i3]

## Подписи и области фильтров над списком: [[id, подпись, Rect2], ...].
func _chips() -> Array:
	var ids: Array = []
	if tab == 0:
		ids = IT.GROUP_ORDER.duplicate()
		ids.append("sort")
	else:
		ids = ["all", "ready", "food", "mat", "tool", "wear", "ware"]
	var out: Array = []
	var n := ids.size()
	var gap := 4.0
	var w := (574.0 - gap * (n - 1)) / n
	for i in n:
		var id: String = ids[i]
		var label := String(IT.GROUPS.get(id, ""))
		if id == "ready":
			label = "Можно"
		elif id == "sort":
			label = SORTS[sort_mode]
		out.append([id, label, Rect2(GRID.x + i * (w + gap), CHIP_Y, w, CHIP_H)])
	return out

func _chip_pressed(id: String) -> void:
	if tab == 0:
		if id == "sort":
			sort_mode = (sort_mode + 1) % SORTS.size()
		else:
			filter = id
		scr[0] = 0.0
		_pick_default()
	else:
		cfilter = id
		scr[1] = 0.0
		var rs := recipes()
		if not rs.has(rsel):
			rsel = rs[0] if not rs.is_empty() else ""

# ---------- рисование листа ----------

const INK := UI.TEXT
const PAPER := UI.PANEL
const OK_C := Color(0.25, 0.42, 0.15)
const BAD_C := Color(0.62, 0.16, 0.1)

func _draw_sheet() -> void:
	var ci := sheet
	var f := ThemeDB.fallback_font
	var sz := Vector2(SHEET_W, SHEET_H)
	# тень и лист с рваным краем, пятна краски
	var sh := PackedVector2Array()
	for p in _edge:
		sh.append(p + Vector2(8, 10))
	ci.draw_colored_polygon(sh, Color(0, 0, 0, 0.3))
	ci.draw_colored_polygon(_edge, UI.PANEL)
	for b: Array in _blots:
		var d: float = b[2]
		ci.draw_circle(b[0], b[1], Color(0.45 + d * 0.2, 0.62 + d * 0.2, 0.38 + d * 0.2, 0.045))
	var ring := _edge.duplicate()
	ring.append(_edge[0])
	ci.draw_polyline(ring, UI.BORDER, 3.0, true)
	# шапка — береста: светлая кора с тёмными чечевичками
	ci.draw_rect(Rect2(14, 14, sz.x - 28, 84), UI.PANEL_SOFT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for i in 46:
		var x := rng.randf_range(20, sz.x - 60)
		var y := rng.randf_range(20, 90)
		ci.draw_line(Vector2(x, y), Vector2(x + rng.randf_range(14, 50), y + rng.randf_range(-1, 1)), Color(0.06, 0.09, 0.07, rng.randf_range(0.25, 0.55)), rng.randf_range(1.5, 3.5))
	ci.draw_rect(Rect2(14, 14, sz.x - 28, 84), UI.BORDER, false, 2.0)
	# вкладки
	for t in 4:
		var r := Rect2(210 + t * 175, 22, 165, 68)
		var on := tab == t
		ci.draw_rect(r, UI.PANEL_HOVER if on else UI.PANEL_SOFT)
		ci.draw_rect(r, UI.BORDER, false, 2.0)
		var lbl: String = ["Короб", "Ремесло", "Одежда", "Карта"][t]
		ci.draw_string(f, Vector2(r.position.x, r.position.y + 48), lbl, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 36, INK if on else Color(INK, 0.6))
	var w := weight()
	ci.draw_string(f, Vector2(36, 70), "Тайга", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color(INK, 0.85))
	if tab == 0:
		_draw_pack(ci, f, w)
	elif tab == 1:
		_draw_craft(ci, f)
	elif tab == 2:
		_draw_clothes(ci, f)
	else:
		_draw_map(ci, f)

func _cell_bg(ci: CanvasItem, r: Rect2) -> void:
	ci.draw_rect(r, UI.PANEL_SOFT)
	ci.draw_rect(Rect2(r.position + Vector2(4, 4), r.size - Vector2(8, 8)), UI.PANEL)
	ci.draw_line(r.position, Vector2(r.end.x, r.position.y), UI.BORDER, 2.0)
	ci.draw_line(r.position, Vector2(r.position.x, r.end.y), UI.BORDER, 2.0)

## Строка текста, которая сама уменьшает шрифт, чтобы поместиться в ширину.
func _fit_text(ci: CanvasItem, f: Font, pos: Vector2, t: String, w: float, fs: int, min_fs: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var s := fs
	while s > min_fs and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x > w:
		s -= 1
	ci.draw_string(f, pos, t, align, w, s, col)

func _draw_chips(ci: CanvasItem, f: Font) -> void:
	for c: Array in _chips():
		var id: String = c[0]
		var r: Rect2 = c[2]
		var on: bool = (tab == 0 and id == filter) or (tab == 1 and id == cfilter)
		ci.draw_rect(r, UI.PANEL_HOVER if on else UI.PANEL_SOFT)
		ci.draw_rect(r, UI.ACCENT if on else UI.BORDER, false, 3.0 if on else 1.5)
		if id == "sort":
			ci.draw_string(f, r.position + Vector2(0, 15), "сорт.", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, Color(INK, 0.6))
			_fit_text(ci, f, r.position + Vector2(0, 34), String(c[1]), r.size.x - 4.0, 21, 13, UI.ACCENT_HI, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_fit_text(ci, f, r.position + Vector2(0, 28), String(c[1]), r.size.x - 6.0, 22, 12, INK if on else Color(INK, 0.75), HORIZONTAL_ALIGNMENT_CENTER)

## Рейка прокрутки списка текущей вкладки.
func _draw_scrollbar(ci: CanvasItem) -> void:
	var t := _track()
	ci.draw_rect(t, Color(0.22, 0.19, 0.14, 0.38))
	if _max_scroll() > 0.0:
		var th := _thumb()
		ci.draw_rect(th, UI.ACCENT)
		ci.draw_rect(Rect2(th.position.x + 4.0, th.position.y + 5.0, 8.0, maxf(8.0, th.size.y - 10.0)), Color(1.0, 0.88, 0.7, 0.55))

func _wearables() -> Array:
	var out: Array = []
	for id: String in _all_kinds():
		if ITEMS.get(id, {}).has("wear"):
			out.append(id)
	return out

## Все вещи короба без фильтра (для вкладки одежды).
func _all_kinds() -> Array:
	var out: Array = []
	for k in main.inv.keys():
		if int(main.inv[k]) > 0:
			out.append(String(k))
	out.sort_custom(func(a: String, b: String) -> bool:
		var sa := SLOTS.find(String(ITEMS.get(a, {}).get("wear", "")))
		var sb := SLOTS.find(String(ITEMS.get(b, {}).get("wear", "")))
		return sa < sb if sa != sb else _name(a) < _name(b))
	return out

func _wear_toggle(id: String) -> void:
	var slot := String(ITEMS.get(id, {}).get("wear", ""))
	if slot == "":
		return
	if String(main.worn.get(slot, "")) == id:
		# снимаемый рюкзак возвращается в вес: нельзя, если вещи не поместятся
		if slot == "back" and not bool(main.get("creative_mode")):
			var cap_after := CAPACITY
			if weight() + float(ITEMS.get(id, {}).get("w", 0.3)) > cap_after + 0.001:
				main._say("Сначала разгрузите короб: без рюкзака вещи не поместятся")
				return
		main.worn.erase(slot)
		if main.hero != null:
			main.hero.refresh_clothing()
		main._say("Снято: " + _name(id).to_lower())
		return
	main.worn[slot] = id
	if main.hero != null:
		main.hero.refresh_clothing()
	main._say("Надето: " + _name(id).to_lower())

func _effects(id: String) -> PackedStringArray:
	var d: Dictionary = ITEMS.get(id, {})
	var eff := PackedStringArray()
	if d.has("eat"):
		var e: Array = d["eat"]
		if float(e[0]) != 0.0:
			eff.append("сытость %+d%%" % int(round(float(e[0]) * 100.0)))
		if float(e[1]) != 0.0:
			eff.append("жажда %+d%%" % int(round(float(e[1]) * 100.0)))
		if float(e[2]) != 0.0:
			eff.append("здоровье %+d%%" % int(round(float(e[2]) * 100.0)))
	if d.has("warm") and not d.has("wear"):
		eff.append("согревает")
	if d.has("wear"):
		eff.append("слот: " + String(SLOT_NAME.get(String(d["wear"]), "")).to_lower())
		if float(d.get("warm", 0.0)) > 0.0:
			eff.append("тепло +%d%%" % int(round(float(d["warm"]) * 100.0)))
	if d.has("cap"):
		eff.append("ноша +%d кг" % int(d["cap"]))
	if d.has("snow_k"):
		eff.append("вязнешь в снегу на %d%% меньше" % int(round((1.0 - float(d["snow_k"])) * 100.0)))
	if d.has("snow_speed"):
		eff.append("по снегу быстрее")
	if d.has("cap_water"):
		eff.append("вмещает %d глотка воды" % int(d["cap_water"]))
	if String(d.get("cure", "")) == "wound":
		eff.append("лечит раны, останавливает кровь")
	elif String(d.get("cure", "")) == "fracture":
		eff.append("шина при переломе ноги")
	return eff

func _draw_clothes(ci: CanvasItem, f: Font) -> void:
	var wearable := _wearables()
	var v := _view()
	var off := _scroll_now()
	var rh := ROW_H
	for i in wearable.size():
		var id := String(wearable[i])
		var y := v.position.y + i * rh - off
		if y < v.position.y - 1.0 or y + rh > v.end.y + 1.0:
			continue
		var slot := String(ITEMS[id].get("wear", ""))
		var equipped := String(main.worn.get(slot, "")) == id
		var r := Rect2(v.position.x, y, 566, rh - 5)
		ci.draw_rect(r, UI.PANEL_HOVER if equipped else UI.PANEL_SOFT)
		ci.draw_rect(r, UI.ACCENT if id == sel else UI.BORDER, false, 3.0 if id == sel else 1.5)
		icon(ci, id, r.position + Vector2(26, 21), 17.0)
		_fit_text(ci, f, r.position + Vector2(56, 30), _name(id), 230.0, 24, 14, INK)
		ci.draw_string(f, r.position + Vector2(290, 30), String(SLOT_NAME.get(slot, "")), HORIZONTAL_ALIGNMENT_LEFT, 120, 18, Color(INK, 0.6))
		ci.draw_string(f, r.position + Vector2(400, 30), "Надето" if equipped else "В коробе", HORIZONTAL_ALIGNMENT_RIGHT, 156, 22, UI.GOOD if equipped else Color(INK, 0.65))
	if wearable.is_empty():
		ci.draw_multiline_string(f, v.position + Vector2(0, 60), "Одежды нет. Сшейте её во вкладке «Ремесло»: кожа, мех, лыко.", HORIZONTAL_ALIGNMENT_LEFT, 540, 26, 3, Color(INK, 0.7))
	_draw_scrollbar(ci)
	var dr := Rect2(640, 124, 304, 500)
	ci.draw_rect(dr, Color(0.8, 0.7, 0.5, 0.55))
	ci.draw_rect(dr, Color(0.45, 0.33, 0.2), false, 3.0)
	ci.draw_string(f, Vector2(656, 158), "Экипировка", HORIZONTAL_ALIGNMENT_LEFT, 270, 28, INK)
	var y2 := 196.0
	var total_warm := 0.0
	for slot: String in SLOTS:
		var id2 := String(main.worn.get(slot, ""))
		if id2 != "":
			total_warm += float(ITEMS.get(id2, {}).get("warm", 0.0))
			icon(ci, id2, Vector2(676, y2 - 6), 11.0)
		_fit_text(ci, f, Vector2(698, y2), "%s: %s" % [SLOT_NAME.get(slot, slot), _name(id2) if id2 != "" else "пусто"], 236.0, 21, 13, INK if id2 != "" else Color(INK, 0.55))
		y2 += 40.0
	ci.draw_string(f, Vector2(660, 500), "Тепло одежды: +%d%%" % int(round(total_warm * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, 265, 23, OK_C)
	ci.draw_string(f, Vector2(660, 526), "Вместимость: %d кг" % int(capacity()), HORIZONTAL_ALIGNMENT_LEFT, 265, 21, OK_C)
	var selected_slot := String(ITEMS.get(sel, {}).get("wear", ""))
	var is_worn := selected_slot != "" and String(main.worn.get(selected_slot, "")) == sel
	var br := Rect2(660, 548, 250, 56)
	ci.draw_rect(br, UI.PANEL_HOVER if selected_slot != "" else UI.PANEL_SOFT)
	ci.draw_rect(br, UI.BORDER, false, 2.0)
	_fit_text(ci, f, br.position + Vector2(0, 37), "Снять" if is_worn else ("Надеть: " + _name(sel) if selected_slot != "" else "Выберите одежду"), br.size.x - 12.0, 24, 14, INK if selected_slot != "" else Color(INK, 0.5), HORIZONTAL_ALIGNMENT_CENTER)

# ---------- карта ----------

## Карта: открыты только исследованные клетки 16×16 м; ориентиры (места) подписаны.
## Палец двигает карту, «К себе» возвращает к герою.
func _draw_map(ci: CanvasItem, f: Font) -> void:
	var cells: Dictionary = main.explored_map if main != null else {}
	var center_x := floori(main.hero.position.x / 16.0) + roundi(map_off.x)
	var center_z := floori(main.hero.position.z / 16.0) + roundi(map_off.y)
	var cell_size := 18.0
	var origin := Vector2(76.0, 142.0)
	var cols := 29
	var rows := 25
	var map_rect := Rect2(origin, Vector2(cols * cell_size, rows * cell_size))
	ci.draw_rect(map_rect, Color(0.07, 0.09, 0.07, 0.9))
	var marks: Dictionary = {}
	for rz in rows:
		for rx in cols:
			var gx := center_x + rx - cols / 2
			var gz := center_z + rz - rows / 2
			var key := "%d,%d" % [gx, gz]
			var r := Rect2(origin + Vector2(rx, rz) * cell_size, Vector2(cell_size, cell_size))
			if not cells.has(key):
				continue
			var data: Dictionary = cells[key]
			var col := Color(0.28, 0.43, 0.24)
			match int(data.get("zone", 0)):
				1: col = Color(0.28, 0.25, 0.2)
				2: col = Color(0.38, 0.43, 0.29)
				4: col = Color(0.43, 0.39, 0.31)
			if bool(data.get("water", false)) or bool(data.get("lake", false)) or bool(data.get("river", false)):
				col = Color(0.25, 0.46, 0.55) if bool(data.get("water", false)) or bool(data.get("lake", false)) else Color(0.34, 0.56, 0.62)
			ci.draw_rect(r, col)
			var site := String(data.get("site", ""))
			if site != "":
				marks[site] = r.get_center()
	# туман войны: контур неисследованного
	ci.draw_rect(map_rect, Color(0.28, 0.2, 0.13), false, 3.0)
	for nm: String in marks:
		var p: Vector2 = marks[nm]
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7), p + Vector2(6, 0), p + Vector2(0, 7), p + Vector2(-6, 0)]), Color(0.95, 0.8, 0.35))
		var tw := f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var tx := clampf(p.x - tw * 0.5, map_rect.position.x + 2.0, map_rect.end.x - tw - 2.0)
		ci.draw_string_outline(f, Vector2(tx, p.y - 10.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0.05, 0.07, 0.05))
		ci.draw_string(f, Vector2(tx, p.y - 10.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.98, 0.93, 0.75))
	# герой (если он в окне карты)
	var hc := Vector2(floorf(main.hero.position.x / 16.0), floorf(main.hero.position.z / 16.0))
	var hp := origin + (hc - Vector2(center_x - cols / 2, center_z - rows / 2)) * cell_size + Vector2(cell_size, cell_size) * 0.5
	if map_rect.has_point(hp):
		var yaw := float(main.hero.body.rotation.y)
		var dirv := Vector2(sin(yaw), cos(yaw))
		var side := Vector2(-dirv.y, dirv.x)
		ci.draw_colored_polygon(PackedVector2Array([hp + dirv * 9.0, hp - dirv * 6.0 + side * 6.0, hp - dirv * 3.0, hp - dirv * 6.0 - side * 6.0]), Color(0.82, 0.22, 0.12))
	# север
	ci.draw_string(f, map_rect.position + Vector2(map_rect.size.x * 0.5 - 8.0, 20.0), "С", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.95, 0.93, 0.8, 0.75))
	var info := Rect2(620, 142, 324, 482)
	ci.draw_rect(info, Color(0.8, 0.7, 0.5, 0.55))
	ci.draw_rect(info, Color(0.45, 0.33, 0.2), false, 3.0)
	ci.draw_string(f, Vector2(640, 178), "Исследованная местность", HORIZONTAL_ALIGNMENT_LEFT, 285, 24, INK)
	ci.draw_string(f, Vector2(640, 208), "Открыто участков: %d" % cells.size(), HORIZONTAL_ALIGNMENT_LEFT, 285, 20, INK)
	var legends := [[Color(0.28, 0.43, 0.24), "Лес"], [Color(0.38, 0.43, 0.29), "Болото"], [Color(0.25, 0.46, 0.55), "Озеро"], [Color(0.34, 0.56, 0.62), "Река"], [Color(0.28, 0.25, 0.2), "Гарь"], [Color(0.95, 0.8, 0.35), "Ориентир"]]
	for i in legends.size():
		var yy := 246.0 + i * 34.0
		ci.draw_rect(Rect2(644, yy - 17, 26, 20), legends[i][0])
		ci.draw_string(f, Vector2(682, yy), legends[i][1], HORIZONTAL_ALIGNMENT_LEFT, 230, 20, INK)
	var names := marks.keys()
	names.sort()
	var ny := 466.0
	ci.draw_string(f, Vector2(640, ny - 4), "Ориентиры в окне:", HORIZONTAL_ALIGNMENT_LEFT, 285, 19, Color(INK, 0.8))
	for i in mini(names.size(), 3):
		ci.draw_string(f, Vector2(650, ny + 22 + i * 24), String(names[i]), HORIZONTAL_ALIGNMENT_LEFT, 270, 19, INK)
	ci.draw_multiline_string(f, Vector2(644, 556), "Неизведанное не показано. Тяните карту пальцем.", HORIZONTAL_ALIGNMENT_LEFT, 280, 18, 2, Color(INK, 0.7))
	if map_off != Vector2.ZERO:
		var br := Rect2(644, 574, 280, 40)
		ci.draw_rect(br, UI.PANEL_HOVER)
		ci.draw_rect(br, UI.BORDER, false, 2.0)
		ci.draw_string(f, br.position + Vector2(0, 28), "К себе", HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 22, INK)

# ---------- вкладка «Короб» ----------

func _draw_pack(ci: CanvasItem, f: Font, w: float) -> void:
	var tools: Node = main.hero.tools
	_draw_chips(ci, f)
	var ks := _kinds()
	var v := _view()
	var off := _scroll_now()
	var rh := PCELL + PGAP
	for i in ks.size():
		var k: String = ks[i]
		var r := Rect2(v.position + Vector2((i % COLS) * rh, (i / COLS) * rh - off), Vector2(PCELL, PCELL))
		if r.position.y < v.position.y - 1.0 or r.end.y > v.end.y + 1.0:
			continue
		_cell_bg(ci, r)
		icon(ci, k, r.get_center() + Vector2(0, -8), 31.0)
		var n := "%d" % int(main.inv[k])
		ci.draw_string_outline(f, r.end - Vector2(54, 8), n, HORIZONTAL_ALIGNMENT_RIGHT, 48, 24, 6, PAPER)
		ci.draw_string(f, r.end - Vector2(54, 8), n, HORIZONTAL_ALIGNMENT_RIGHT, 48, 24, INK)
		# метка: в руке / на поясе / за спиной / надето
		var tag := ""
		if tools != null and tools.held == k:
			tag = "рука"
		elif tools != null and tools.belt.has(k):
			tag = "пояс"
		elif tools != null and tools.get("back") == k:
			tag = "спина"
		else:
			for slot: String in main.worn:
				if String(main.worn[slot]) == k:
					tag = "надето"
		if tag != "":
			ci.draw_rect(Rect2(r.position + Vector2(4, 4), Vector2(56, 22)), Color(0.46, 0.31, 0.18, 0.92))
			ci.draw_string(f, r.position + Vector2(4, 21), tag, HORIZONTAL_ALIGNMENT_CENTER, 56, 16, Color(0.98, 0.93, 0.8))
		if k == sel:
			ci.draw_rect(Rect2(r.position - Vector2(3, 3), r.size + Vector2(6, 6)), Color(0.72, 0.3, 0.12), false, 5.0)
	# пустые ячейки под списком — чтобы сетка читалась
	if ks.is_empty():
		var msg := "Пусто. Собирайте хворост, камни, ягоды и грибы." if filter == "all" else "В этой группе пока ничего нет."
		ci.draw_multiline_string(f, v.position + Vector2(0, PCELL * 1.4), msg, HORIZONTAL_ALIGNMENT_LEFT, 500, 26, 3, Color(INK, 0.7))
	_draw_scrollbar(ci)
	# ноша
	var cap := capacity()
	var fr := clampf(w / cap, 0.0, 1.0)
	var br := Rect2(GRID.x, 584, v.size.x, 40)
	ci.draw_rect(br, Color(0.6, 0.5, 0.34))
	var fc := Color(0.45, 0.6, 0.3).lerp(Color(0.8, 0.45, 0.15), smoothstep(0.5, 0.8, fr)).lerp(Color(0.75, 0.18, 0.12), smoothstep(0.85, 1.0, fr))
	ci.draw_rect(Rect2(br.position, Vector2(br.size.x * fr, br.size.y)), fc)
	ci.draw_rect(br, INK, false, 3.0)
	var nt := "Ноша: %.1f / %d кг" % [w, int(cap)]
	ci.draw_string_outline(f, br.position + Vector2(14, 30), nt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color(PAPER, 0.8))
	ci.draw_string(f, br.position + Vector2(14, 30), nt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, INK)
	# снаряжение: рука, пояс, спина
	var er := Rect2(640, 124, 304, 128)
	ci.draw_rect(er, Color(0.8, 0.7, 0.5, 0.55))
	ci.draw_rect(er, Color(0.45, 0.33, 0.2), false, 3.0)
	var back_id: String = String(tools.get("back")) if tools != null and tools.get("back") != null else ""
	var slots := [["Рука", tools.held if tools != null else ""], ["Пояс", tools.belt[0] if tools != null and tools.belt.size() > 0 else ""], ["Пояс", tools.belt[1] if tools != null and tools.belt.size() > 1 else ""], ["Спина", back_id]]
	for i in 4:
		var sr := Rect2(er.position + Vector2(10 + i * 72, 10), Vector2(64, 86))
		_cell_bg(ci, sr)
		var id: String = slots[i][1]
		if id != "" and id != "log":
			icon(ci, id, sr.get_center() + Vector2(0, -4), 22.0)
		ci.draw_string(f, Vector2(sr.position.x, er.end.y - 8), slots[i][0], HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 19, Color(INK, 0.8))
	# описание выбранного
	var dr := Rect2(640, 264, 304, 360)
	ci.draw_rect(dr, Color(0.8, 0.7, 0.5, 0.55))
	ci.draw_rect(dr, Color(0.45, 0.33, 0.2), false, 3.0)
	if sel != "" and main.inv.has(sel):
		ci.draw_circle(Vector2(dr.get_center().x, 326), 52, Color(0.74, 0.63, 0.44, 0.7))
		icon(ci, sel, Vector2(dr.get_center().x, 326), 42.0)
		_fit_text(ci, f, Vector2(dr.position.x + 8, 408), _name(sel), dr.size.x - 16, 32, 18, INK, HORIZONTAL_ALIGNMENT_CENTER)
		var iw := float(ITEMS.get(sel, {}).get("w", 0.3))
		ci.draw_string(f, Vector2(dr.position.x, 436), "%d шт. · %.2f кг" % [int(main.inv[sel]), iw * int(main.inv[sel])], HORIZONTAL_ALIGNMENT_CENTER, dr.size.x, 21, Color(INK, 0.75))
		var desc: String = ITEMS.get(sel, {}).get("desc", "")
		ci.draw_multiline_string(f, Vector2(dr.position.x + 14, 466), desc, HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 28, 20, 5, INK)
		var eff := _effects(sel)
		if not eff.is_empty():
			var bad: bool = ITEMS.get(sel, {}).has("eat") and float((ITEMS[sel]["eat"] as Array)[2]) < 0.0
			ci.draw_multiline_string(f, Vector2(dr.position.x + 14, 578), ", ".join(eff), HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 28, 19, 2, BAD_C if bad else OK_C)
	else:
		ci.draw_string(f, Vector2(dr.position.x, 440), "Выберите вещь", HORIZONTAL_ALIGNMENT_CENTER, dr.size.x, 28, Color(INK, 0.6))

# ---------- вкладка «Ремесло» ----------

func _draw_craft(ci: CanvasItem, f: Font) -> void:
	_draw_chips(ci, f)
	var rs := recipes()
	if rsel == "" or not rs.has(rsel):
		if cfilter == "all" or not rs.is_empty():
			rsel = rs[0] if not rs.is_empty() else ""
		else:
			rsel = ""
	var v := _view()
	var off := _scroll_now()
	for i in rs.size():
		var id: String = rs[i]
		var y := v.position.y + i * ROW_H - off
		if y < v.position.y - 1.0 or y + ROW_H > v.end.y + 1.0:
			continue
		var r := Rect2(v.position.x, y, 566, ROW_H - 6)
		var ok := _ready_now(id)
		ci.draw_rect(r, Color(0.8, 0.7, 0.5, 0.75 if ok else 0.35))
		if id == rsel:
			ci.draw_rect(Rect2(r.position - Vector2(2, 2), r.size + Vector2(4, 4)), Color(0.72, 0.3, 0.12), false, 4.0)
		icon(ci, id, r.position + Vector2(26, 22), 17.0)
		var nm := "Разделать тушку" if id == "meat_raw" else ("Расколоть камни" if id == "flint" else _name(id))
		_fit_text(ci, f, r.position + Vector2(52, 31), nm, 208.0, 24, 13, INK if ok else Color(INK, 0.55))
		# состав: значки с количеством, недостающее — красным
		var x := r.position.x + 266
		var rc := recipe(id)
		var miss := missing(id)
		for k: String in rc:
			if x > r.end.x - 52:
				break
			icon(ci, k, Vector2(x + 14, y + 22), 13.0)
			ci.draw_string(f, Vector2(x + 30, y + 32), "%d" % int(rc[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, 21, BAD_C if miss.has(k) else OK_C)
			x += 60
	_draw_scrollbar(ci)
	if rs.is_empty():
		ci.draw_string(f, v.position + Vector2(0, 44), "Нет рецептов в этой группе", HORIZONTAL_ALIGNMENT_LEFT, 540, 26, Color(INK, 0.6))
	var dr := Rect2(640, 124, 304, 500)
	ci.draw_rect(dr, Color(0.8, 0.7, 0.5, 0.55))
	ci.draw_rect(dr, Color(0.45, 0.33, 0.2), false, 3.0)
	if rsel == "":
		return
	ci.draw_circle(Vector2(dr.get_center().x, 180), 44, Color(0.74, 0.63, 0.44, 0.7))
	icon(ci, rsel, Vector2(dr.get_center().x, 180), 36.0)
	var title := "Разделать тушку" if rsel == "meat_raw" else ("Расколоть камни" if rsel == "flint" else _name(rsel))
	_fit_text(ci, f, Vector2(dr.position.x + 8, 252), title, dr.size.x - 16, 29, 16, INK, HORIZONTAL_ALIGNMENT_CENTER)
	var desc: String = ITEMS.get(rsel, {}).get("desc", "")
	if rsel == "flint":
		desc = "Ударить камень о камень: отлетает острый скол."
	elif rsel == "meat_raw":
		desc = "Разделать тушку ножом: две порции мяса."
	ci.draw_multiline_string(f, Vector2(dr.position.x + 14, 280), desc, HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 28, 19, 4, INK)
	var out_n := int(EXTRA_OUT.get(rsel, ITEMS.get(rsel, {}).get("out", 1)))
	var y2 := 378.0
	ci.draw_string(f, Vector2(dr.position.x + 14, y2), "Нужно%s:" % ("  (даст ×%d)" % out_n if out_n > 1 else ""), HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 28, 21, INK)
	var rc2 := recipe(rsel)
	var miss2 := missing(rsel)
	for k: String in rc2:
		y2 += 25
		var have := available(k)
		_fit_text(ci, f, Vector2(dr.position.x + 22, y2), "%s  %d / %d" % [_name(k), mini(have, int(rc2[k])), int(rc2[k])], dr.size.x - 36, 20, 13, BAD_C if miss2.has(k) else OK_C)
	var st := _station(rsel)
	var need_t: Array = ITEMS.get(rsel, {}).get("need", [])
	if not need_t.is_empty():
		y2 += 25
		var have_t := true
		var names := PackedStringArray()
		for t: String in need_t:
			names.append(_name(t).to_lower())
			if count(t) <= 0:
				have_t = false
		_fit_text(ci, f, Vector2(dr.position.x + 22, y2), "Орудия: " + ", ".join(names), dr.size.x - 36, 19, 12, OK_C if have_t else BAD_C)
	if EXTRA_TOOL.has(rsel):
		y2 += 25
		_fit_text(ci, f, Vector2(dr.position.x + 22, y2), "Орудие: нож", dr.size.x - 36, 19, 12, OK_C if main.hero.has_tool(String(EXTRA_TOOL[rsel])) else BAD_C)
	if st != "":
		y2 += 25
		_fit_text(ci, f, Vector2(dr.position.x + 22, y2), "Место: " + String(STATION_NAME.get(st, st)), dr.size.x - 36, 19, 12, OK_C if station_ok(st) else BAD_C)
	# где добыть недостающее
	if not miss2.is_empty():
		var lines := IT.shortage_text(miss2)
		var txt := "Не хватает: " + "; ".join(lines)
		var yy := y2 + 24.0
		ci.draw_multiline_string(f, Vector2(dr.position.x + 14, yy), txt, HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 28, 17, maxi(1, int((dr.end.y - yy - 8.0) / 19.0)), BAD_C)

## Значок вещи: простой рисунок кистью (круги, эллипсы, штрихи).
static func icon(ci: CanvasItem, kind: String, c: Vector2, r: float) -> void:
	# --- core: значок, отрисованный из игровой модели (res://icons, студия STUDIO=icons) ---
	var png: Texture2D = ICONS.tex(kind)
	if png != null:
		ci.draw_texture_rect(png, Rect2(c - Vector2(r, r) * 1.25, Vector2(r, r) * 2.5), false)
		return
	# --- /core ---
	# --- combat: лук, стрела, верёвка, присед (combat_icons.gd) ---
	if preload("res://scripts/combat_icons.gd").icon(ci, kind, c, r):
		return
	# --- /combat ---
	match kind:
		"berry":
			ci.draw_colored_polygon(_ell(c + Vector2(-r * 0.35, -r * 0.55), r * 0.38, r * 0.16, -0.6), Color(0.3, 0.45, 0.2))
			ci.draw_colored_polygon(_ell(c + Vector2(r * 0.3, -r * 0.6), r * 0.34, r * 0.14, 0.5), Color(0.26, 0.4, 0.18))
			var bs := [Vector2(-0.3, 0.05), Vector2(0.28, 0.0), Vector2(0.0, -0.25), Vector2(-0.05, 0.35), Vector2(0.4, 0.4), Vector2(-0.42, 0.45)]
			for b: Vector2 in bs:
				var p := c + b * r
				ci.draw_circle(p + Vector2(2, 3), r * 0.26, Color(0, 0, 0, 0.2))
				ci.draw_circle(p, r * 0.26, Color(0.72, 0.1, 0.12))
				ci.draw_circle(p + Vector2(-r * 0.08, -r * 0.08), r * 0.08, Color(1, 0.75, 0.7, 0.85))
		"mushroom", "amanita":
			var red := kind == "amanita"
			ci.draw_colored_polygon(_ell(c + Vector2(0, r * 0.8), r * 0.6, r * 0.12, 0.0), Color(0, 0, 0, 0.18))
			var stem := PackedVector2Array([c + Vector2(-r * 0.2, -r * 0.05), c + Vector2(r * 0.2, -r * 0.05), c + Vector2(r * 0.27, r * 0.78), c + Vector2(-r * 0.27, r * 0.78)])
			ci.draw_colored_polygon(stem, Color(0.95, 0.92, 0.84))
			ci.draw_polyline(PackedVector2Array([stem[0], stem[3], stem[2], stem[1]]), Color(0.55, 0.45, 0.32), 2.0)
			var cap := PackedVector2Array()
			for i in 21:
				var a := PI + PI * i / 20.0
				cap.append(c + Vector2(cos(a) * r * 0.85, sin(a) * r * 0.75 + r * 0.05))
			ci.draw_colored_polygon(cap, Color(0.78, 0.12, 0.08) if red else Color(0.48, 0.3, 0.16))
			var cl := cap.duplicate()
			cl.append(cap[0])
			ci.draw_polyline(cl, Color(0.3, 0.12, 0.05), 2.5)
			ci.draw_colored_polygon(_ell(c + Vector2(-r * 0.3, -r * 0.4), r * 0.22, r * 0.1, -0.5), Color(1, 1, 1, 0.25))
			if red:
				for d: Vector2 in [Vector2(-0.4, -0.25), Vector2(0.0, -0.5), Vector2(0.38, -0.3), Vector2(-0.1, -0.15), Vector2(0.55, -0.05)]:
					ci.draw_circle(c + d * r, r * 0.08, Color(0.98, 0.96, 0.9))
		"twig":
			var sticks := [[Vector2(-0.9, 0.45), Vector2(0.85, -0.35), 0.11], [Vector2(-0.85, 0.15), Vector2(0.9, -0.05), 0.1], [Vector2(-0.8, -0.2), Vector2(0.8, 0.35), 0.09], [Vector2(-0.7, 0.55), Vector2(0.7, 0.1), 0.08]]
			for s: Array in sticks:
				var a: Vector2 = c + (s[0] as Vector2) * r
				var b: Vector2 = c + (s[1] as Vector2) * r
				ci.draw_line(a + Vector2(2, 3), b + Vector2(2, 3), Color(0, 0, 0, 0.2), r * float(s[2]) * 2.0)
				ci.draw_line(a, b, Color(0.42, 0.28, 0.16), r * float(s[2]) * 2.0)
				ci.draw_line(a, a.lerp(b, 0.6), Color(0.6, 0.45, 0.28), r * float(s[2]) * 0.6)
				var m := a.lerp(b, 0.7)
				ci.draw_line(m, m + Vector2(r * 0.15, -r * 0.3), Color(0.42, 0.28, 0.16), r * 0.06)
			ci.draw_line(c + Vector2(-r * 0.1, -r * 0.45), c + Vector2(r * 0.05, r * 0.6), Color(0.62, 0.52, 0.32), r * 0.12)
		"pebble":
			for s: Array in [[Vector2(-0.3, 0.2), 0.55, 0.38, 0.2, Color(0.55, 0.55, 0.52)], [Vector2(0.38, 0.3), 0.4, 0.3, -0.3, Color(0.46, 0.46, 0.44)], [Vector2(0.1, -0.3), 0.42, 0.32, 0.4, Color(0.62, 0.6, 0.56)]]:
				var p: Vector2 = c + (s[0] as Vector2) * r
				ci.draw_colored_polygon(_ell(p + Vector2(3, 4), r * float(s[1]), r * float(s[2]), float(s[3])), Color(0, 0, 0, 0.2))
				ci.draw_colored_polygon(_ell(p, r * float(s[1]), r * float(s[2]), float(s[3])), s[4])
				ci.draw_colored_polygon(_ell(p + Vector2(-r * 0.12, -r * 0.1), r * float(s[1]) * 0.45, r * float(s[2]) * 0.35, float(s[3])), Color(1, 1, 1, 0.22))
		"knife":
			_stroke(ci, c + Vector2(-r * 0.85, r * 0.6), c + Vector2(-r * 0.15, r * 0.05), r * 0.2, Color(0.5, 0.36, 0.22))
			for k in 4:
				var q := c + Vector2(-r * 0.6, r * 0.4).lerp(Vector2(-r * 0.25, r * 0.12), k / 3.0)
				ci.draw_line(q + Vector2(-r * 0.12, -r * 0.14), q + Vector2(r * 0.12, r * 0.14), Color(0.7, 0.6, 0.4), r * 0.07)
			_flint_icon(ci, PackedVector2Array([c + Vector2(-r * 0.2, r * 0.0), c + Vector2(r * 0.35, -r * 0.55), c + Vector2(r * 0.85, -r * 0.85), c + Vector2(r * 0.45, -r * 0.3), c + Vector2(-r * 0.05, r * 0.15)]))
		"axe":
			_stroke(ci, c + Vector2(-r * 0.7, r * 0.9), c + Vector2(r * 0.25, -r * 0.8), r * 0.17, Color(0.5, 0.36, 0.22))
			_flint_icon(ci, PackedVector2Array([c + Vector2(r * 0.0, -r * 0.55), c + Vector2(r * 0.9, -r * 0.2), c + Vector2(r * 0.95, -r * 0.65), c + Vector2(r * 0.65, -r * 0.95), c + Vector2(r * 0.05, -r * 0.75)]))
			for k in 3:
				var q := c + Vector2(r * 0.05, -r * 0.45 - k * r * 0.14)
				ci.draw_line(q + Vector2(-r * 0.18, r * 0.05), q + Vector2(r * 0.18, -r * 0.05), Color(0.7, 0.6, 0.4), r * 0.07)
		"spear":
			_stroke(ci, c + Vector2(-r * 1.0, r * 1.0), c + Vector2(r * 0.55, -r * 0.55), r * 0.1, Color(0.55, 0.42, 0.26))
			_stroke(ci, c + Vector2(r * 0.3, -r * 0.3), c + Vector2(r * 0.55, -r * 0.55), r * 0.11, Color(0.18, 0.12, 0.08))
			_flint_icon(ci, PackedVector2Array([c + Vector2(r * 0.45, -r * 0.6), c + Vector2(r * 0.7, -r * 0.55), c + Vector2(r * 1.0, -r * 1.0), c + Vector2(r * 0.55, -r * 0.7)]))
		"shovel":
			_stroke(ci, c + Vector2(-r * 0.8, -r * 0.8), c + Vector2(r * 0.25, r * 0.25), r * 0.12, Color(0.55, 0.42, 0.26))
			var bl := PackedVector2Array([c + Vector2(r * 0.1, r * 0.35), c + Vector2(r * 0.35, r * 0.1), c + Vector2(r * 0.95, r * 0.6), c + Vector2(r * 0.6, r * 0.95)])
			ci.draw_colored_polygon(bl, Color(0.66, 0.52, 0.34))
			ci.draw_polyline(bl + PackedVector2Array([bl[0]]), INK, 2.5)
		"flint":
			_flint_icon(ci, PackedVector2Array([c + Vector2(-r * 0.7, r * 0.3), c + Vector2(-r * 0.2, -r * 0.6), c + Vector2(r * 0.6, -r * 0.45), c + Vector2(r * 0.75, r * 0.2), c + Vector2(r * 0.1, r * 0.6)]))
		"bark":
			var rl := PackedVector2Array([c + Vector2(-r * 0.8, -r * 0.4), c + Vector2(r * 0.8, -r * 0.6), c + Vector2(r * 0.85, r * 0.35), c + Vector2(-r * 0.75, r * 0.55)])
			ci.draw_colored_polygon(rl, Color(0.92, 0.89, 0.8))
			for k in 6:
				var q := c + Vector2(-r * 0.6 + k * r * 0.24, -r * 0.3 + (k % 3) * r * 0.25)
				ci.draw_line(q, q + Vector2(r * 0.22, 0), Color(0.15, 0.12, 0.1), r * 0.07)
			ci.draw_polyline(rl + PackedVector2Array([rl[0]]), INK, 2.0)
		"fiber":
			for k in 7:
				var o := (k - 3) * r * 0.1
				ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.8, o), c + Vector2(-r * 0.2, o + r * 0.15), c + Vector2(r * 0.3, o - r * 0.1), c + Vector2(r * 0.85, o + r * 0.08)]), Color(0.66, 0.56, 0.36).darkened(k * 0.04), r * 0.08)
			ci.draw_line(c + Vector2(-r * 0.05, -r * 0.45), c + Vector2(-r * 0.05, r * 0.45), Color(0.42, 0.3, 0.18), r * 0.12)
		"branch":
			_stroke(ci, c + Vector2(-r * 1.0, r * 0.55), c + Vector2(r * 1.0, -r * 0.55), r * 0.13, Color(0.45, 0.34, 0.22))
			ci.draw_line(c + Vector2(r * 0.1, -r * 0.05), c + Vector2(r * 0.25, -r * 0.45), Color(0.45, 0.34, 0.22), r * 0.08)
		"spruce_twigs":
			for k in 3:
				var o := c + Vector2((k - 1) * r * 0.35, (k % 2) * r * 0.15)
				ci.draw_line(o + Vector2(0, r * 0.8), o + Vector2(0, -r * 0.8), Color(0.35, 0.25, 0.15), r * 0.07)
				for j in 6:
					var q := o + Vector2(0, -r * 0.6 + j * r * 0.25)
					ci.draw_line(q, q + Vector2(-r * 0.3, r * 0.18), Color(0.2, 0.34, 0.18), r * 0.1)
					ci.draw_line(q, q + Vector2(r * 0.3, r * 0.18), Color(0.24, 0.38, 0.2), r * 0.1)
		"log", "firewood", "plank":
			var n := 1 if kind == "log" else 3
			for k in n:
				var o := c + Vector2(0, (k - (n - 1) * 0.5) * r * 0.55)
				var th := r * (0.4 if kind == "log" else 0.22)
				ci.draw_rect(Rect2(o + Vector2(-r * 0.8, -th), Vector2(r * 1.5, th * 2.0)), Color(0.45, 0.33, 0.22) if kind != "plank" else Color(0.72, 0.58, 0.38))
				ci.draw_rect(Rect2(o + Vector2(-r * 0.8, -th), Vector2(r * 1.5, th * 2.0)), INK, false, 2.0)
				if kind != "plank":
					ci.draw_circle(o + Vector2(r * 0.7, 0), th, Color(0.88, 0.74, 0.5))
					ci.draw_arc(o + Vector2(r * 0.7, 0), th * 0.55, 0, TAU, 12, Color(0.6, 0.44, 0.26), 1.5)
					ci.draw_arc(o + Vector2(r * 0.7, 0), th, 0, TAU, 14, INK, 2.0)
		_:
			ci.draw_circle(c, r * 0.6, Color(0.5, 0.42, 0.3))


static func _stroke(ci: CanvasItem, a: Vector2, b: Vector2, w: float, col: Color) -> void:
	ci.draw_line(a + Vector2(2, 3), b + Vector2(2, 3), Color(0, 0, 0, 0.2), w * 2.0)
	ci.draw_line(a, b, col, w * 2.0)
	ci.draw_line(a, a.lerp(b, 0.7), col.lightened(0.18), w * 0.6)

## Кремень: гранёный многоугольник со сколами.
static func _flint_icon(ci: CanvasItem, pts: PackedVector2Array) -> void:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		ci.draw_colored_polygon(PackedVector2Array([c, a, b]), Color(0.36, 0.33, 0.31).lerp(Color(0.6, 0.56, 0.48), float(i % 3) / 3.0))
	ci.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.15, 0.13, 0.12), 2.0)

static func _ell(c: Vector2, rx: float, ry: float, rot: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 18:
		var a := TAU * i / 18.0
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return out

# ---------- проверка: INV_SHOTS=папка — открыть, снять кадры, закрыть ----------
var _tt := 0.0
var _tn := 0
func _test_shots(delta: float) -> void:
	_tt += delta
	var dir := OS.get_environment("INV_SHOTS")
	var plan := [[4.0, "open"], [4.7, "s"], [5.4, "s"], [6.1, "s"], [6.8, "s"], [6.9, "craft"], [7.6, "s"], [7.7, "pack"], [8.6, "s"], [8.7, "sel"], [9.4, "s"], [9.5, "eat"], [10.1, "s"], [10.6, "close"], [11.3, "s"], [12.0, "s"], [12.6, "s"], [13.4, "s"], [15.0, "s"], [15.2, "quit"]]
	if _tn >= plan.size() or _tt < float(plan[_tn][0]):
		return
	var a: String = plan[_tn][1]
	_tn += 1
	match a:
		"open":
			main.inv.merge({"twig": 6, "pebble": 3, "berry": 4, "mushroom": 2, "amanita": 1, "flint": 3, "fiber": 3, "branch": 1, "bark": 2})
			open()
		"sel":
			sel = "berry"
		"craft":
			tab = 1
		"pack":
			tab = 0
		"eat":
			_use()
		"close":
			close()
		"quit":
			get_tree().quit()
		_:
			get_viewport().get_texture().get_image().save_png(dir + "/inv_%02d.png" % _tn)
			print("inv shot ", _tn, " stage ", main.hero.pack_stage)
