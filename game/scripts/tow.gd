extends Node
## Буксировка верёвкой: тушу крупного зверя и сани тащат волоком за героем.
## Сани — постройка «sled» (хранилище 80 кг); на них можно погрузить одну тушу.
## Состояние буксировки в сохранение не пишется: при сохранении всё снимается (settle()).

const ROPE_LEN := 2.3      # столько верёвки: ближе — слабина, дальше — тянет
const ROPE_MAX := 10.0     # дальше верёвка соскальзывает
const FOLLOW_SPEED := 6.5  # м/с, быстрее героя на бегу не бывает
const LOAD_R := 3.2        # на таком расстоянии от саней можно грузить и брать

var main: Node3D
var t_kind := ""           # "carcass" | "sled" | ""
var t_node: Node3D         # туша (животное) или узел саней
var t_s: Dictionary = {}   # структура саней
var loaded: Dictionary = {}   # id структуры саней -> туша (животное)
var _prev := Vector3.INF   # прошлая точка буксируемого: от неё до новой тянется борозда
var _rope := MeshInstance3D.new()
var _im := ImmediateMesh.new()

func setup(m: Node3D) -> void:
	main = m
	_rope.mesh = _im
	_rope.top_level = true
	_rope.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.42, 0.25)
	_rope.material_override = mat
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rope)

func is_towing() -> bool:
	return t_kind != ""

## Во сколько раз замедляет ходьбу то, что тащим (1.0 — ничего).
func speed_k() -> float:
	match t_kind:
		"carcass":
			var L: float = float(t_node.parts.get("L", 1.0)) if t_node != null else 1.0
			return clampf(0.9 - L * 0.12, 0.55, 0.85)
		"sled":
			var w := _sled_load(t_s)
			return clampf(0.92 - w / 80.0 * 0.3, 0.6, 0.92)
	return 1.0

func _sled_load(s: Dictionary) -> float:
	var w := float(main.camp.store_weight(s)) if main.camp != null else 0.0
	if loaded.has(_sid(s)):
		w += 40.0
	return w

## Постоянный номер саней на время игры (индекс в списке построек меняется при сносе).
var _next_tid := 1
func _sid(s: Dictionary) -> int:
	if not s.has("_tid"):
		s["_tid"] = _next_tid
		_next_tid += 1
	return int(s["_tid"])

func _sled_by_id(tid: int) -> Dictionary:
	for s: Dictionary in main.camp.list:
		if int(s.get("_tid", -1)) == tid:
			return s
	return {}

# ---------- кнопка «Тащить» (туши) ----------

## Подпись кнопки на экране: что можно сделать с тушей прямо сейчас ("" — нечего).
func label() -> String:
	if main == null or main.hero == null or main.hero.state != "walk":
		return ""
	if t_kind == "carcass":
		return "Погрузить на сани" if _sled_near(t_node.position) != null and _free_sled(_sled_near(t_node.position)) else "Отвязать тушу"
	if t_kind == "sled":
		return "Отвязать сани"
	if int(main.inv.get("rope", 0)) <= 0 and not bool(main.get("creative_mode")):
		return ""
	return "Привязать тушу" if _carcass_near() != null else ""

func press() -> void:
	match label():
		"Привязать тушу":
			var a := _carcass_near()
			if a != null:
				_attach("carcass", a, {})
				main._say("Туша привязана верёвкой — тащите волоком")
		"Отвязать тушу", "Отвязать сани":
			release("Отвязано")
		"Погрузить на сани":
			var s := _sled_near(t_node.position)
			if s != null:
				load_carcass(s, t_node)

## Ближайшая тащимая туша рядом с героем: мёртвый зверь крупнее мелкой дичи, не в разделке.
func _carcass_near() -> Node3D:
	if main.animals == null:
		return null
	var hp: Vector3 = main.hero.position
	var best: Node3D = null
	var bd := 3.0
	for a: Node3D in main.animals.list:
		if a == null or not is_instance_valid(a) or not a.dead or not a.visible or a.kind in main.hunt.SMALL:
			continue
		if absf(a.position.x - hp.x) > 5.0 or absf(a.position.z - hp.z) > 5.0:
			continue
		if main.hunt.job == a or _is_loaded(a):
			continue
		var d := Vector2(a.position.x - hp.x, a.position.z - hp.z).length() - float(a.parts.get("L", 1.0)) * 0.35
		if d < bd:
			bd = d
			best = a
	return best

func _is_loaded(a: Node3D) -> bool:
	for k in loaded:
		if loaded[k] == a:
			return true
	return false

func _sled_near(p: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var bd := LOAD_R
	for s: Dictionary in main.camp.list:
		if String(s["type"]) != "sled":
			continue
		var d := Vector2(s["pos"].x - p.x, s["pos"].z - p.z).length()
		if d < bd:
			bd = d
			best = s
	return best

func _free_sled(s: Dictionary) -> bool:
	return not s.is_empty() and not loaded.has(_sid(s))

# ---------- действия саней (меню постройки) ----------

func sled_actions(s: Dictionary) -> Array:
	var out: Array = []
	if t_kind == "sled" and t_s == s:
		out.append(["Отвязать сани", func(): release("Сани отвязаны")])
	elif t_kind == "":
		out.append(["Взять сани на верёвку", func():
			_attach("sled", s["node"], s)
			main._say("Сани на верёвке — тащите волоком")])
	var a: Node3D = loaded.get(_sid(s))
	if a != null:
		out.append(["Снять тушу с саней", func(): unload(s)])
	return out

func load_carcass(s: Dictionary, a: Node3D) -> void:
	if loaded.has(_sid(s)):
		main._say("На санях уже туша")
		return
	release("")
	loaded[_sid(s)] = a
	_place_on_sled(s, a)
	main._say("Туша на санях")

func unload(s: Dictionary) -> void:
	var a: Node3D = loaded.get(_sid(s))
	if a == null:
		return
	loaded.erase(_sid(s))
	var yaw: float = float(s["yaw"])
	var side := Vector3(cos(yaw), 0.0, -sin(yaw)) * 1.5
	a.position = Vector3(s["pos"].x + side.x, 0.0, s["pos"].z + side.z)
	a.position.y = main.stand_y(a.position.x, a.position.z) + float(a.parts.get("H", 0.5)) * 0.22
	main._say("Туша снята с саней")

## Снять всё перед сохранением: верёвки отвязаны, туши с саней — на землю.
func settle() -> void:
	release("")
	for s: Dictionary in main.camp.list:
		if String(s["type"]) == "sled":
			unload(s)

## Постройку снесли или она пропала: отвязать, тушу снять.
func forget(s: Dictionary) -> void:
	if t_kind == "sled" and t_s == s:
		release("")
	if String(s.get("type", "")) == "sled":
		unload(s)

# ---------- привязка и ход ----------

func _attach(kind: String, node: Node3D, s: Dictionary) -> void:
	release("")
	t_kind = kind
	t_node = node
	t_s = s
	_prev = Vector3.INF
	_rope.visible = true

func release(msg: String) -> void:
	if t_kind == "":
		return
	t_kind = ""
	t_node = null
	t_s = {}
	_rope.visible = false
	_prev = Vector3.INF
	_im.clear_surfaces()
	if msg != "":
		main._say(msg)

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	# туши на санях едут вместе с санями
	for k in loaded.keys():
		var a: Node3D = loaded[k]
		var s: Dictionary = _sled_by_id(int(k))
		if a == null or not is_instance_valid(a) or s.is_empty() or String(s["type"]) != "sled" or not a.dead:
			loaded.erase(k)
			continue
		_place_on_sled(s, a)
	if t_kind == "":
		return
	if t_node == null or not is_instance_valid(t_node) or main.hero.state == "dead":
		release("")
		return
	var hp: Vector3 = main.hero.position
	var tp: Vector3 = t_node.position
	var d := Vector2(tp.x - hp.x, tp.z - hp.z)
	var dist := d.length()
	if dist > ROPE_MAX:
		release("Верёвка соскользнула")
		return
	if dist > ROPE_LEN:
		var dir := d / maxf(dist, 0.001)
		var step := minf(dist - ROPE_LEN, FOLLOW_SPEED * delta + 0.05)
		var nx := tp.x - dir.x * step
		var nz := tp.z - dir.y * step
		# упёрлись в дерево или камень — скользим вдоль препятствия
		if not main.blocked(nx, nz, 0.5):
			tp.x = nx
			tp.z = nz
		elif not main.blocked(nx, tp.z, 0.5):
			tp.x = nx
		elif not main.blocked(tp.x, nz, 0.5):
			tp.z = nz
		var yaw := atan2(-dir.x, -dir.y)   # носом к герою
		_move_target(tp, yaw, delta)
	else:
		_move_target(tp, _cur_yaw(), delta)
	_groove()
	_draw_rope()

## Борозда за тем, что тащат: два полоза у саней (глубже с грузом) или широкая полоса от туши.
func _groove() -> void:
	var np: Vector3 = t_node.position
	if _prev != Vector3.INF and Vector2(np.x - _prev.x, np.z - _prev.z).length() > 0.03 and main.get("feet") != null:
		if t_kind == "sled":
			var yaw := float(t_s["yaw"])
			var side := Vector2(cos(yaw), -sin(yaw))
			var boost := 1.0 + clampf(_sled_load(t_s) / 80.0, 0.0, 1.0) * 0.8
			for sgn: float in [-1.0, 1.0]:
				var o := side * 0.4 * sgn
				main.feet.drag_groove(_prev.x + o.x, _prev.z + o.y, np.x + o.x, np.z + o.y, 0.05, boost)
		elif t_kind == "carcass":
			var L := float(t_node.parts.get("L", 1.0))
			main.feet.drag_groove(_prev.x, _prev.z, np.x, np.z, clampf(0.1 + L * 0.08, 0.14, 0.3), 1.0)
	_prev = np

func _cur_yaw() -> float:
	if t_kind == "sled":
		return float(t_s["yaw"])
	return float(t_node.heading) if t_node != null else 0.0

func _move_target(tp: Vector3, yaw: float, delta: float) -> void:
	if t_kind == "carcass":
		var a: Node3D = t_node
		tp.y = main.stand_y(tp.x, tp.z) + float(a.parts.get("H", 0.5)) * 0.22
		a.position = tp
		a.heading = lerp_angle(float(a.heading), yaw, minf(1.0, 8.0 * delta))
		a.rotation = Vector3(0.0, float(a.heading), a.rotation.z)
	elif t_kind == "sled":
		tp.y = main.stand_y(tp.x, tp.z)
		t_s["pos"] = tp
		t_s["yaw"] = lerp_angle(float(t_s["yaw"]), yaw + PI, minf(1.0, 8.0 * delta))
		t_node.position = tp
		t_node.rotation.y = float(t_s["yaw"])

func _place_on_sled(s: Dictionary, a: Node3D) -> void:
	var yaw: float = float(s["yaw"])
	var p: Vector3 = s["pos"]
	a.position = Vector3(p.x, p.y + 0.34 + float(a.parts.get("H", 0.5)) * 0.2, p.z)
	a.heading = yaw
	a.rotation = Vector3(0.0, yaw + PI * 0.5, a.rotation.z)

func _draw_rope() -> void:
	_im.clear_surfaces()
	var hp: Vector3 = main.hero.position + Vector3(0, 0.9, 0)
	var tp: Vector3 = t_node.position + Vector3(0, 0.35, 0)
	if t_kind == "sled":
		tp = t_node.position + Vector3(0, 0.34, 0) + Vector3(sin(float(t_s["yaw"])), 0, cos(float(t_s["yaw"]))) * 1.45
	_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 9:
		var u := float(i) / 8.0
		var p := hp.lerp(tp, u)
		p.y -= sin(u * PI) * 0.18
		_im.surface_add_vertex(p)
	_im.surface_end()
