extends Node3D
## Изба изнутри: «Войти» — герой у порога внутри, своя камера сверху-спереди, кровля и верх
## передней стены спрятаны (разрез). Печь греет избу (без неё внутри холодно). Мебель ставится
## на сетку 25 см, её можно передвинуть и убрать; у каждой вещи своя польза.

const GEO = preload("res://scripts/build_geo.gd")
const IT = preload("res://scripts/items.gd")
const LightCalc = preload("res://scripts/light_calc.gd")
const GRID := 0.25

const FURN := {
	"bed": {"name": "Кровать", "cost": {"plank": 4, "spruce_twigs": 4}, "size": Vector2(1.0, 2.0), "desc": "Спать до утра. В натопленной избе сон лечит."},
	"table": {"name": "Стол", "cost": {"plank": 4}, "size": Vector2(0.8, 1.3), "desc": "За столом еда сытнее на треть."},
	"bench": {"name": "Лавка", "cost": {"plank": 2}, "size": Vector2(0.36, 1.5), "desc": "Сидя на лавке, силы прибывают вдвое быстрее."},
	"shelf": {"name": "Полка", "cost": {"plank": 2}, "size": Vector2(0.32, 1.0), "desc": "Хранилище избы +15 кг."},
	"chest": {"name": "Сундук", "cost": {"plank": 5}, "size": Vector2(0.94, 0.54), "desc": "Хранилище избы +40 кг."},
	"rack": {"name": "Сушило", "cost": {"branch": 4, "fiber": 2}, "size": Vector2(0.7, 1.5), "desc": "Вялит мясо и рыбу, сушит шкуры — без огня."},
	"cellar": {"name": "Люк в погреб", "cost": {"log": 2, "plank": 5}, "size": Vector2(1.0, 1.0), "desc": "Погреб под полом: хранилище избы +80 кг, еда в нём портится в 4 раза медленнее."},
	"workbench": {"name": "Верстак", "cost": {"log": 1, "plank": 4}, "size": Vector2(0.7, 1.6), "desc": "Тесать доски из брёвен, мастерить лопату."},
}
const FURN_ORDER := ["bed", "table", "bench", "shelf", "chest", "cellar", "rack", "workbench"]
## Рецепты верстака: [выход, сколько, {вход}].
const BENCH := [["plank", 3, {"log": 1}], ["shovel", 1, {"plank": 1, "handle": 1}], ["firewood", 4, {"log": 1}]]

var camp
var main: Node3D
var inside := false
var cur: Dictionary = {}
var org := Vector3.ZERO          # начало координат внутренней локации в мире
var root_i: Node3D                # узел внутренней локации
var _stove_i: Node3D
var _t := 0.0
var _w_blockers: Dictionary
var _w_solids: Dictionary
var _w_seats: Dictionary
var _hero_layers := {}
var _old_dist := 12.0
var _env_i: Environment
var _glass: Array = []
var _walls: Array = []
var _lamps_on := false   # лампы избы горят: печь или жирник/факел (иначе ночью темно)
var _loading: CanvasLayer
var _load_rect: ColorRect
var _load_lbl: Label
# расстановка мебели
var placing := false
var p_kind := ""
var p_pos := Vector2.ZERO
var p_rot := 0
var p_valid := false
var p_move: Dictionary = {}   # передвигаемая вещь (её запись), {} — новая
var _ghost: Node3D
var _ok := StandardMaterial3D.new()
var _bad := StandardMaterial3D.new()

## Свободная площадь для мебели (местные координаты, центр избы).
static func ihalf() -> Vector2:
	return Vector2(GEO.IN_X - 0.2, GEO.IN_Z - 0.2)

const LAYER_IN := 2   # слой отрисовки внутренней локации (бит 2)
const FLOOR_UP := 400.0

func _ready() -> void:
	for m: StandardMaterial3D in [_ok, _bad]:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ok.albedo_color = Color(0.45, 0.95, 0.45, 0.45)
	_bad.albedo_color = Color(1.0, 0.3, 0.25, 0.5)
	_loading = CanvasLayer.new()
	_loading.layer = 120
	add_child(_loading)
	_load_rect = ColorRect.new()
	_load_rect.color = Color(0.03, 0.025, 0.02, 1.0)
	_load_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_load_rect.visible = false
	_loading.add_child(_load_rect)
	_load_lbl = Label.new()
	_load_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_load_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_load_lbl.add_theme_font_size_override("font_size", 30)
	_load_lbl.add_theme_color_override("font_color", Color(0.85, 0.75, 0.58))
	_load_rect.add_child(_load_lbl)

func _xf(s: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(s["yaw"])), s["pos"])

## Положение точки мира в координатах внутренней локации.
func _lp(p: Vector3) -> Vector3:
	return p - org

## Экран загрузки: чёрный кадр с подписью, затем плавное появление новой локации.
func _show_loading(text: String) -> void:
	_load_lbl.text = text
	_load_rect.modulate.a = 1.0
	_load_rect.visible = true
	var tw := create_tween()
	tw.tween_interval(0.55)
	tw.tween_property(_load_rect, "modulate:a", 0.0, 0.45)
	tw.tween_callback(func(): _load_rect.visible = false)

func _set_layers(n: Node, layer_mask: int, store: bool) -> void:
	if n is VisualInstance3D:
		if store:
			_hero_layers[n] = (n as VisualInstance3D).layers
		(n as VisualInstance3D).layers = layer_mask
	for c in n.get_children():
		_set_layers(c, layer_mask, store)

func _restore_layers() -> void:
	for n in _hero_layers:
		if is_instance_valid(n):
			(n as VisualInstance3D).layers = int(_hero_layers[n])
	_hero_layers.clear()

func _make_env() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.02, 0.015, 0.012)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.82, 0.66, 0.5)
	e.ambient_light_energy = 0.05
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.3
	e.tonemap_white = 1.6
	e.glow_enabled = true
	e.glow_intensity = 0.5
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 1.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.05
	e.adjustment_contrast = 1.08
	return e

# ---------- вход и выход ----------

func enter(s: Dictionary) -> void:
	if inside:
		return
	cur = s
	inside = true
	org = Vector3((s["pos"] as Vector3).x, (s["pos"] as Vector3).y + FLOOR_UP, (s["pos"] as Vector3).z)
	# внутренняя локация: свой узел на слое 2, высоко над миром — снаружи её не видно
	root_i = camp.geo.interior()
	root_i.position = org
	add_child(root_i)
	_glass = root_i.get_meta("glass", [])
	_walls = []
	for c in root_i.get_children():
		if c.has_meta("nrm") and c.name != "lamp_glow" or c.name == "lamp_glow":
			if c.has_meta("nrm"):
				_walls.append(c)
	_stove_i = camp.geo.stove(Vector2(-GEO.IN_X + 0.16, GEO.IN_PZ + 0.16), 0.0)
	_stove_i.name = "stove"
	root_i.add_child(_stove_i)
	_set_layers(root_i, LAYER_IN, false)
	for c in root_i.get_children():
		if c is OmniLight3D:
			(c as OmniLight3D).light_cull_mask = LAYER_IN
	_stove_i.get_node("light").set("light_cull_mask", LAYER_IN)
	furnish(s)
	# столкновения и опоры внутренней локации заменяют мировые на время пребывания
	_w_blockers = main.blockers
	_w_solids = main.solids
	_w_seats = main.seats
	main.blockers = {}
	main.solids = {}
	main.seats = {}
	_register_interior()
	_migrate_furniture()
	var hero: Node3D = main.hero
	hero.position = org + Vector3(0, 0, GEO.IN_Z - 1.1)
	hero.body.rotation.y = PI
	hero.vel = Vector3.ZERO
	_set_layers(hero, LAYER_IN, true)
	# камера та же, что в мире: можно вращать и менять наклон; видит только внутреннюю локацию
	var rig = main.rig
	_old_dist = rig.distance
	rig.distance = 8.5
	rig.position = hero.position
	rig.rotation.y = 0.0
	rig.cam.cull_mask = LAYER_IN
	_env_i = _make_env()
	rig.cam.environment = _env_i
	for p in [main.weather.rain, main.weather.flakes]:
		if p != null:
			p.visible = false
	_show_loading("Изба")
	main._say("В избе" + ("" if bool(s.get("stove_lit", false)) else " холодно — затопите печь"))

func leave(teleport: bool = true) -> void:
	if not inside:
		return
	cancel_place()
	var s := cur
	inside = false
	var hero: Node3D = main.hero
	if hero.state == "sit":
		hero._stand_up()
	_restore_layers()
	main.blockers = _w_blockers
	main.solids = _w_solids
	main.seats = _w_seats
	if root_i != null:
		root_i.queue_free()
		root_i = null
	_stove_i = null
	var rig = main.rig
	rig.cam.cull_mask = 0xFFFFF
	rig.cam.environment = null
	rig.distance = _old_dist
	var p := _xf(s) * Vector3(0, 0, GEO.CD * 0.5 + 1.5)
	p.y = main.height(p.x, p.z)
	hero.position = p
	hero.body.rotation.y = float(s["yaw"])
	hero.vel = Vector3.ZERO
	rig.position = p
	for q in [main.weather.rain, main.weather.flakes]:
		if q != null:
			q.visible = true
	cur = {}
	_show_loading("")

func _process(delta: float) -> void:
	if not inside or root_i == null:
		return
	if cur.is_empty() or not camp.list.has(cur):
		leave()
		return
	_t += delta
	var rig = main.rig
	var cp: Vector3 = _lp(rig.cam.global_position)
	# «кукольный домик»: стена, за которой стоит камера, прячется, чтобы не закрывать комнату
	for w: Node3D in _walls:
		var nrm: Vector3 = w.get_meta("nrm")
		w.visible = cp.dot(nrm) < float(w.get_meta("dist")) + 0.2 and (_lamps_on or w.name != "lamp_glow")
	var lit := bool(cur.get("stove_lit", false))
	# внутри светло от окон днём (по погоде), от огня печи и ламп; ночью без огня темно
	var wx: Node = main.weather
	var li: Dictionary = LightCalc.interior(float(main.day_factor), float(wx.cloud) if wx != null else 0.0, float(wx.precip) if wx != null else 0.0, LightCalc.moon_illum(LightCalc.moon_phase(main.day_count, main.t_hours)), lit, bool(main.lamp_lit))
	var dayk := float(li["window"])
	var moonk := (1.0 - float(main.day_factor)) * LightCalc.moon_illum(LightCalc.moon_phase(main.day_count, main.t_hours))
	for gm: StandardMaterial3D in _glass:
		var gk := 0.03 + 0.4 * moonk * (1.0 - dayk) + dayk
		gm.emission_energy_multiplier = 1.7 * gk
		gm.albedo_color = Color(0.62, 0.72, 0.85) * (0.3 * gk)   # стекло не светится само: без дня и луны тёмное
	var amb_col := Color(0.62, 0.68, 0.82).lerp(Color(0.86, 0.68, 0.5), 1.0 if lit else 0.0).lerp(Color(0.78, 0.82, 0.9), dayk * 0.7)
	_env_i.ambient_light_color = _env_i.ambient_light_color.lerp(amb_col, 1.0 - exp(-2.0 * delta))
	_env_i.tonemap_exposure = lerpf(1.7, 1.2, dayk)
	_env_i.ambient_light_energy = lerpf(_env_i.ambient_light_energy, float(li["ambient"]), 1.0 - exp(-2.0 * delta))
	var rl := root_i.get_node_or_null("room_light") as OmniLight3D
	if rl != null:
		rl.light_color = Color(1.0, 0.76, 0.5) if (lit or bool(main.lamp_lit)) else Color(0.78, 0.84, 0.95)
		rl.light_energy = float(li["room"]) * (1.0 + 0.05 * sin(_t * 9.0) + 0.03 * sin(_t * 21.0))
		rl.visible = rl.light_energy > 0.01
	var lamps_on := float(li["lamps"]) > 0.5
	_lamps_on = lamps_on
	for c in root_i.get_children():
		if c.name == "lamp_light":
			(c as OmniLight3D).visible = lamps_on
			(c as OmniLight3D).light_energy = (0.6 if lit else 0.4) * (1.0 + 0.07 * sin(_t * 7.0 + c.position.x) + 0.04 * sin(_t * 19.0 + c.position.z))
	# огонь печи
	if _stove_i != null:
		_stove_i.get_node("mouth_fire").visible = lit
		var sl := _stove_i.get_node("light") as OmniLight3D
		sl.visible = lit
		sl.light_energy = (0.7 + 0.15 * sin(_t * 9.0) + 0.15 * sin(_t * 23.0 + 1.3)) if lit else 0.0

## Столкновения внутренней локации: стены, перегородка, дверь, печь, пол-опора, мебель.
func _blk(lx: float, lz: float, r: float) -> void:
	var w := org + Vector3(lx, 0, lz)
	var k := Vector2i(floori(w.x / 8.0), floori(w.z / 8.0))
	if not main.blockers.has(k):
		main.blockers[k] = []
	main.blockers[k].append(Vector3(w.x, w.z, r))

func _register_interior() -> void:
	main.blockers.clear()
	main.solids.clear()
	main.seats.clear()
	var x := -GEO.IN_X
	while x <= GEO.IN_X + 0.01:
		_blk(x, -GEO.IN_Z, 0.22)
		if absf(x) > GEO.IN_DOOR + 0.1:
			_blk(x, GEO.IN_Z, 0.22)
		# перегородка: проём остаётся свободным
		if absf(x) > GEO.IN_PD + 0.15:
			_blk(x, GEO.IN_PZ, 0.2)
		x += 0.4
	_blk(0.0, GEO.IN_Z + 0.15, 0.55)   # дверь закрывается «Выйти», в пустоту не шагнуть
	_blk(-GEO.IN_PD, GEO.IN_PZ, 0.14)
	_blk(GEO.IN_PD, GEO.IN_PZ, 0.14)
	var z := -GEO.IN_Z
	while z <= GEO.IN_Z + 0.01:
		_blk(-GEO.IN_X, z, 0.22)
		_blk(GEO.IN_X, z, 0.22)
		z += 0.4
	# печь (опечек 1,35×1,65 у перегородки)
	for i in 3:
		for j in 4:
			_blk(-GEO.IN_X + 0.2 + i * 0.5, GEO.IN_PZ + 0.2 + j * 0.5, 0.3)
	# пол: плоские диски-опоры на высоте пола
	var fx := -4.5
	while fx <= 4.6:
		var fz := -3.5
		while fz <= 3.6:
			main._add_solid([2, org + Vector3(fx, 0, fz), Vector3.ZERO, 0.8, 0.0])
			fz += 1.0
		fx += 1.0
	register_furniture(cur)

## Мебель из прежних сохранений могла стоять по меркам тесной избы: переставить, если не влезает.
func _migrate_furniture() -> void:
	var changed := false
	for f: Dictionary in cur.get("furn", []):
		if not _fits(String(f["kind"]), float(f["x"]), float(f["z"]), int(f["rot"]), f):
			p_move = f
			var np := _first_free(String(f["kind"]))
			p_move = {}
			f["x"] = np.x
			f["z"] = np.y
			changed = true
	if changed:
		furnish(cur)
		_register_interior()

# ---------- мебель ----------

func _size(kind: String, rot: int) -> Vector2:
	var sz: Vector2 = FURN[kind]["size"]
	return Vector2(sz.y, sz.x) if rot % 2 == 1 else sz

## Все вещи в избе: узлы заново.
func furnish(s: Dictionary) -> void:
	var n: Node3D = root_i
	if n == null:
		return
	var old := n.get_node_or_null("furn")
	if old != null:
		old.free()
	var holder := Node3D.new()
	holder.name = "furn"
	n.add_child(holder)
	for f: Dictionary in s["furn"]:
		var fn: Node3D = camp.geo.furniture(String(f["kind"]))
		fn.position = Vector3(f["x"], 0.0, f["z"])
		fn.rotation.y = int(f["rot"]) * PI * 0.5
		holder.add_child(fn)
		f["node"] = fn
	_set_layers(holder, LAYER_IN, false)
	for c in holder.find_children("*", "OmniLight3D", true, false):
		(c as OmniLight3D).light_cull_mask = LAYER_IN

## Столкновения и сиденья мебели (вызывается из structures._register).
func register_furniture(s: Dictionary) -> void:
	for f: Dictionary in s["furn"]:
		var sz := _size(String(f["kind"]), int(f["rot"]))
		var long_x := sz.x > sz.y
		var r := minf(sz.x, sz.y) * 0.5
		var L := maxf(sz.x, sz.y)
		var n := maxi(1, int(ceil(L / (r * 2.0 + 0.01))))
		for i in n:
			var t := (float(i) + 0.5) / n - 0.5
			var lp := Vector3(f["x"], 0, f["z"]) + (Vector3(t * L, 0, 0) if long_x else Vector3(0, 0, t * L))
			_blk(lp.x, lp.z, r * 0.8)
		if String(f["kind"]) == "bench":
			var yaw := int(f["rot"]) * PI * 0.5 + PI * 0.5
			var sp := org + Vector3(f["x"], 0.47, f["z"])
			var k := Vector2i(floori(sp.x / 8.0), floori(sp.z / 8.0))
			if not main.seats.has(k):
				main.seats[k] = []
			main.seats[k].append([sp, yaw])

func extra_cap(s: Dictionary) -> float:
	var c := 0.0
	for f: Dictionary in s.get("furn", []):
		match String(f["kind"]):
			"shelf":
				c += 15.0
			"chest":
				c += 40.0
			"cellar":
				c += 80.0
	return c

## Есть ли в избе люк в погреб (хранилище в подвале: еда портится медленнее).
func has_cellar(s: Dictionary) -> bool:
	for f: Dictionary in s.get("furn", []):
		if String(f["kind"]) == "cellar":
			return true
	return false

func has_furn(s: Dictionary, kind: String) -> bool:
	for f: Dictionary in s.get("furn", []):
		if String(f["kind"]) == kind:
			return true
	return false

func _rect(kind: String, x: float, z: float, rot: int) -> Rect2:
	var sz := _size(kind, rot)
	return Rect2(x - sz.x * 0.5, z - sz.y * 0.5, sz.x, sz.y)

## Можно ли поставить вещь в точку (местные координаты пола).
func _fits(kind: String, x: float, z: float, rot: int, skip: Dictionary) -> bool:
	var ih := ihalf()
	var r := _rect(kind, x, z, rot)
	if r.position.x < -ih.x - 0.01 or r.end.x > ih.x + 0.01 or r.position.y < -ih.y - 0.01 or r.end.y > ih.y + 0.01:
		return false
	# печь у перегородки, проход у двери, перегородка и проём в ней
	var stove := Rect2(-GEO.IN_X, GEO.IN_PZ, 1.75, 2.0)
	var door := Rect2(-0.8, GEO.IN_Z - 1.2, 1.6, 1.3)
	var wall := Rect2(-GEO.IN_X, GEO.IN_PZ - 0.2, GEO.IN_X * 2.0, 0.4)
	var gate := Rect2(-1.0, GEO.IN_PZ - 1.0, 2.0, 2.0)
	if r.intersects(stove) or r.intersects(door) or r.intersects(wall) or r.intersects(gate):
		return false
	for f: Dictionary in cur.get("furn", []):
		if f == skip:
			continue
		if r.grow(-0.02).intersects(_rect(String(f["kind"]), f["x"], f["z"], int(f["rot"]))):
			return false
	return true

func begin_place(kind: String, move: Dictionary = {}) -> void:
	cancel_place()
	placing = true
	p_kind = kind
	p_move = move
	p_rot = int(move.get("rot", 0))
	if not move.is_empty():
		p_pos = Vector2(move["x"], move["z"])
		(move["node"] as Node3D).visible = false
	else:
		p_pos = _first_free(kind)
	_ghost = camp.geo.furniture(kind)
	GEO.ghostify(_ghost, _ok)
	root_i.add_child(_ghost)
	_set_layers(_ghost, LAYER_IN, false)
	main.rig.locked = true
	_update_ghost()

func _first_free(kind: String) -> Vector2:
	var ih := ihalf()
	var z := ih.y - 0.3
	while z > -ih.y:
		var x := ih.x - 0.3
		while x > -ih.x:
			for rot in 2:
				var sz := _size(kind, rot)
				var px := snappedf(clampf(x, -ih.x + sz.x * 0.5, ih.x - sz.x * 0.5), GRID * 0.5)
				var pz := snappedf(clampf(z, -ih.y + sz.y * 0.5, ih.y - sz.y * 0.5), GRID * 0.5)
				if _fits(kind, px, pz, rot, p_move):
					p_rot = rot
					return Vector2(px, pz)
			x -= GRID
		z -= GRID
	return Vector2.ZERO

func rotate_piece() -> void:
	p_rot = (p_rot + 1) % 4
	_update_ghost()

func _update_ghost() -> void:
	var ih := ihalf()
	var sz := _size(p_kind, p_rot)
	p_pos.x = clampf(snappedf(p_pos.x - sz.x * 0.5, GRID) + sz.x * 0.5, -ih.x + sz.x * 0.5, ih.x - sz.x * 0.5)
	p_pos.y = clampf(snappedf(p_pos.y - sz.y * 0.5, GRID) + sz.y * 0.5, -ih.y + sz.y * 0.5, ih.y - sz.y * 0.5)
	p_valid = _fits(p_kind, p_pos.x, p_pos.y, p_rot, p_move)
	if _ghost != null:
		_ghost.position = Vector3(p_pos.x, 0.01, p_pos.y)
		_ghost.rotation.y = p_rot * PI * 0.5
		GEO.ghostify(_ghost, _ok if p_valid else _bad)

func confirm_place() -> bool:
	if not placing:
		return false
	if not p_valid:
		main._say("Здесь не встанет")
		return false
	if p_move.is_empty():
		var cost: Dictionary = FURN[p_kind]["cost"]
		if not camp.can_pay(cost):
			main._say("Не хватает припасов")
			return false
		camp.pay(cost)
		cur["furn"].append({"kind": p_kind, "x": p_pos.x, "z": p_pos.y, "rot": p_rot})
		main._say("Поставлено: " + String(FURN[p_kind]["name"]).to_lower())
	else:
		p_move["x"] = p_pos.x
		p_move["z"] = p_pos.y
		p_move["rot"] = p_rot
	_finish_place()
	return true

func cancel_place() -> void:
	if not placing:
		return
	if not p_move.is_empty() and p_move.get("node") != null:
		(p_move["node"] as Node3D).visible = true
	placing = false
	main.rig.locked = false
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null

func _finish_place() -> void:
	placing = false
	main.rig.locked = false
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	furnish(cur)
	_register_interior()
	_unstick_hero()

## Вещь могли поставить прямо на героя: выставить его в ближайшую свободную точку комнаты.
func _unstick_hero() -> void:
	var hero: Node3D = main.hero
	if not main.blocked(hero.position.x, hero.position.z, 0.32):
		return
	var lp: Vector3 = _lp(hero.position)
	var ih := ihalf()
	var best := Vector3.INF
	var best_d := INF
	var gx := -ih.x + 0.3
	while gx <= ih.x - 0.3:
		var gz := -ih.y + 0.3
		while gz <= ih.y - 0.3:
			var w: Vector3 = org + Vector3(gx, lp.y, gz)
			if not main.blocked(w.x, w.z, 0.32):
				var d := Vector2(gx - lp.x, gz - lp.z).length()
				if d < best_d:
					best_d = d
					best = w
			gz += 0.2
		gx += 0.2
	if best != Vector3.INF:
		hero.position = best
		hero.vel = Vector3.ZERO

func remove_piece(f: Dictionary) -> void:
	cur["furn"].erase(f)
	var cost: Dictionary = FURN[String(f["kind"])]["cost"]
	for k: String in cost:
		camp.give(k, maxi(1, int(cost[k]) / 2))
	main._say("Разобрано, вернулась половина припасов")
	furnish(cur)
	_register_interior()

func _unhandled_input(e: InputEvent) -> void:
	if not placing or not inside:
		return
	var pos := Vector2.INF
	if e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed:
		pos = (e as InputEventScreenTouch).position
	elif e is InputEventScreenDrag:
		pos = (e as InputEventScreenDrag).position
	if pos == Vector2.INF:
		return
	# луч из камеры избы на плоскость пола
	var cam3: Camera3D = main.rig.cam
	var o := cam3.project_ray_origin(pos)
	var d := cam3.project_ray_normal(pos)
	var fy: float = org.y
	if absf(d.y) < 0.01:
		return
	var t := (fy - o.y) / d.y
	if t <= 0.0:
		return
	var lp := _lp(o + d * t)
	var ih := ihalf()
	if absf(lp.x) > ih.x + 0.8 or absf(lp.z) > ih.y + 0.8:
		return
	p_pos = Vector2(lp.x, lp.z)
	_update_ghost()
	get_viewport().set_input_as_handled()

# ---------- действия внутри ----------

func _near_piece(max_d: float) -> Dictionary:
	var lp: Vector3 = _lp(main.hero.position)
	var best: Dictionary = {}
	var bd := max_d
	for f: Dictionary in cur.get("furn", []):
		var r := _rect(String(f["kind"]), f["x"], f["z"], int(f["rot"]))
		var dx := maxf(0.0, maxf(r.position.x - lp.x, lp.x - r.end.x))
		var dz := maxf(0.0, maxf(r.position.y - lp.z, lp.z - r.end.y))
		var d := Vector2(dx, dz).length()
		if d < bd:
			bd = d
			best = f
	return best

func _near_stove() -> bool:
	var lp: Vector3 = _lp(main.hero.position)
	return lp.x < -GEO.IN_X + 3.4 and lp.z > GEO.IN_PZ and lp.z < GEO.IN_PZ + 3.4

func actions() -> Array:
	var out: Array = []
	if placing:
		return out
	var s := cur
	var lp: Vector3 = _lp(main.hero.position)
	if lp.z > GEO.IN_Z - 1.4 and absf(lp.x) < 0.9:
		out.append(["Выйти", leave])
	if _near_stove():
		out.append(["Печь", func(): camp.ui.open_stove(s)])
		if main.melt_ready():
			out.append(["Топить снег", main.melt_snow])
	var f := _near_piece(0.7)
	if not f.is_empty():
		match String(f["kind"]):
			"bed":
				out.append(["Спать", func(): camp.sleep(camp.sleep_quality(s) + 0.15)])
			"table":
				out.append(["Поесть за столом", func(): camp.ui.open_table()])
			"workbench":
				out.append(["Верстак", func(): camp.ui.open_bench()])
			"rack":
				out.append(["Сушило", func(): camp.ui.open_rack(s)])
	out.append(["Обстановка", func(): camp.ui.open_furn(s)])
	if out.size() < 5:
		out.append(["Хранилище", func(): camp.ui.open_store(s)])
	return out

# ---------- сушило ----------

## Что можно вялить: [выход, вход].
func rack_recipes() -> Array:
	var out: Array = [["fur", "hide"]]
	for id: String in IT.DEF:
		var d: Dictionary = IT.DEF[id]
		if String(d.get("station", "")) == "rack" and d.has("craft"):
			out.append([id, (d["craft"] as Dictionary).keys()[0]])
	return out

const RACK_MAX := 4   # штук на одном вешале (одного вида)

func rack_put(s: Dictionary, out_id: String, in_id: String) -> void:
	var rk: Dictionary = s.get("rack", {})
	if camp.avail(in_id) <= 0:
		return
	if not rk.is_empty():
		var n0 := int(rk.get("n", 1))
		if String(rk["in"]) != in_id or bool(rk["done"]) or n0 >= RACK_MAX:
			main._say("Сушило занято" if n0 < RACK_MAX or String(rk["in"]) != in_id else "На сушиле нет места")
			return
		camp.spend(in_id, 1)
		# новая штука «сырая»: общая готовность усредняется
		rk["t"] = float(rk["t"]) * float(n0) / float(n0 + 1)
		rk["n"] = n0 + 1
		main._say("На сушиле: %s ×%d" % [IT.name_of(in_id).to_lower(), n0 + 1])
		return
	camp.spend(in_id, 1)
	s["rack"] = {"in": in_id, "out": out_id, "t": 0.0, "need": 4.0, "done": false, "n": 1}
	main._say("На сушиле: " + IT.name_of(in_id).to_lower())

func rack_step(s: Dictionary, dh: float) -> void:
	var rk: Dictionary = s.get("rack", {})
	if rk.is_empty() or bool(rk["done"]):
		return
	# в натопленной избе сохнет вдвое быстрее
	rk["t"] = float(rk["t"]) + dh * (2.0 if bool(s.get("stove_lit", false)) else 1.0)
	if float(rk["t"]) >= float(rk["need"]):
		rk["done"] = true
		main._say("Высохло: " + IT.name_of(String(rk["out"])).to_lower())

func rack_take(s: Dictionary) -> void:
	var rk: Dictionary = s.get("rack", {})
	if rk.is_empty():
		return
	var id := String(rk["out"]) if bool(rk["done"]) else String(rk["in"])
	var n := int(rk.get("n", 1))
	var got := 0
	for i in n:
		if not camp.can_carry(id):
			break
		camp.give(id, 1)
		got += 1
	if got == 0:
		main._say("Короб полон")
		return
	if got >= n:
		s["rack"] = {}
	else:
		rk["n"] = n - got
		main._say("Снято %d, остальное не влезло" % got)

# ---------- верстак и стол ----------

func bench_make(r: Array) -> void:
	var cost: Dictionary = r[2]
	if not camp.can_pay(cost):
		main._say("Не хватает припасов")
		return
	camp.pay(cost)
	camp.give(String(r[0]), int(r[1]))
	main._say("Сделано: %s ×%d" % [IT.name_of(String(r[0])).to_lower(), int(r[1])])

## Поесть за столом: сытость на треть больше.
func eat_at_table(id: String) -> void:
	var d: Dictionary = IT.DEF.get(id, {})
	if not d.has("eat") or camp.count(id) <= 0:
		return
	var e: Array = d["eat"]
	main.hunger = clampf(float(main.hunger) + float(e[0]) * (1.33 if float(e[0]) > 0.0 else 1.0), 0.0, 1.0)
	main.thirst = clampf(float(main.thirst) + float(e[1]), 0.0, 1.0)
	main.health = clampf(float(main.health) + float(e[2]), 0.05, 1.0)
	camp.take(id, 1)
	main._say("Поел за столом: " + IT.name_of(id).to_lower())
