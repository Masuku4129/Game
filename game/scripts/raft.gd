extends Node3D
## Плот и течение. Плот — связка брёвен и поперечин на лыке: спускается с берега (предмет «Плот»),
## по нему идёт герой, правит шестом (жердь для трясины) от дна; течение реки сносит плот, мель
## и берег не пускают, лёд сковывает. Плавучесть: плот сидит на воде, качается на ряби и ветру,
## глубже оседает под грузом. flow_at() — общее течение реки для героя, рыбы и плота.

const RP = preload("res://scripts/river_path.gd")
const MIN_DEPTH := 0.4        # осадка: на мелководье плот садится на дно
const POLE_DEPTH := 2.6       # глубже шест не достаёт — только гребок рукой
const MAX_SPEED := 2.2        # м/с относительно воды при гребле шестом
const HALF := Vector2(0.95, 1.25)   # полуразмеры: ширина x, длина z

var main: Node3D
var has := false
var pos := Vector3.ZERO       # x, z — положение, y — уровень воды под плотом
var yaw := 0.0
var vel := Vector2.ZERO
var boarded := false
var speed01 := 0.0
var disp := Node3D.new()
var _logs := Node3D.new()
var _pole := Node3D.new()
var _foam := MeshInstance3D.new()
var _foam_mat := ShaderMaterial.new()
var _t := 0.0
var _push_t := 0.0
var _bump_t := 0.0
var _hint_pole := false
var _spot := Vector3.INF      # найденное для спуска место (кэш action_label)
var _spot_t := 0.0

const FOAM_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix;
uniform float amt = 0.3;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(vec2(p.x * 0.95, p.y * 0.8));
	float ring = smoothstep(0.62, 0.8, d) * (1.0 - smoothstep(0.9, 1.0, d));
	float w = 0.55 + 0.45 * sin(TIME * 1.8 + d * 16.0 + atan(p.y, p.x) * 3.0);
	ALBEDO = vec3(0.86, 0.94, 0.96);
	ALPHA = ring * w * amt;
}
"""

func _ready() -> void:
	add_child(disp)
	_build()
	disp.visible = false

# ---------- течение ----------

## Скорость течения (м/с) в точке: в стрежне реки быстрее, у берега и в озере тише,
## в бобровом пруду и подо льдом стоит; весной и после дождей река набирает силу.
func flow_at(x: float, z: float) -> Vector2:
	if main == null:
		return Vector2.ZERO
	var w = main.weather
	if w != null and float(w.ice) >= 0.85:
		return Vector2.ZERO
	var rd: float = main.river_dist(x, z)
	if rd > 26.0 or main.lake_k(x, z) > 0.35:
		return Vector2.ZERO
	var base := 0.55 * (1.0 - 0.8 * smoothstep(3.0, 20.0, rd))
	if w != null:
		base *= 1.0 + float(w.wet) * 0.35 + float(w.flood) * 0.5
	if main.beavers != null and float(main.beavers.level_off(x, z)) > 0.1:
		base *= 0.35
	var d: float = RP.dzc(x, main.map_seed)
	return Vector2(1.0, d).normalized() * base

func depth_at(x: float, z: float) -> float:
	return float(main.water_level(x, z)) - float(main.ground_at(x, z))

# ---------- проходимость ----------

func _corners(p: Vector2, yw: float) -> Array:
	var f := Vector2(sin(yw), cos(yw))
	var r := Vector2(f.y, -f.x)
	return [p, p + f * HALF.y + r * HALF.x, p + f * HALF.y - r * HALF.x, p - f * HALF.y + r * HALF.x, p - f * HALF.y - r * HALF.x]

func ok_at(p: Vector2, yw: float) -> bool:
	for c: Vector2 in _corners(p, yw):
		if depth_at(c.x, c.y) < MIN_DEPTH or main.blocked(c.x, c.y, 0.25):
			return false
	return true

func frozen() -> bool:
	return main.weather != null and float(main.weather.ice) >= 0.85

# ---------- действия героя ----------

## Место спуска перед героем (вода глубже осадки), Vector3.INF — нет.
func find_spot() -> Vector3:
	var hero = main.hero
	var f := Vector2(sin(hero.body.rotation.y), cos(hero.body.rotation.y))
	var hp := Vector2(hero.position.x, hero.position.z)
	var d := 2.2
	while d <= 5.5:
		var c := hp + f * d
		if ok_at(c, hero.body.rotation.y):
			return Vector3(c.x, main.water_level(c.x, c.y), c.y)
		d += 0.4
	return Vector3.INF

func _near_hero() -> bool:
	if not has:
		return false
	var hp: Vector3 = main.hero.position
	return Vector2(hp.x - pos.x, hp.z - pos.z).length() < 2.6

func action_label() -> String:
	var hero = main.hero
	if hero.state != "walk" and not hero.on_raft:
		return ""
	if hero.on_raft:
		return "Сойти с плота"
	if has and _near_hero():
		return "Взойти на плот"
	if int(main.inv.get("raft", 0)) > 0 and hero.swimb < 0.3 and hero.depth < 0.4 and not hero.airborne:
		_spot_t -= get_process_delta_time()
		if _spot_t <= 0.0:
			_spot_t = 0.3
			_spot = find_spot()
		if _spot != Vector3.INF:
			return "Спустить плот"
	return ""

func do_action() -> void:
	var lbl := action_label()
	if lbl == "Сойти с плота":
		dismount()
	elif lbl == "Взойти на плот":
		board()
	elif lbl == "Спустить плот":
		launch()

func launch() -> void:
	var sp := find_spot()
	if sp == Vector3.INF:
		main._say("Здесь плот не спустить: нужна вода глубже колена")
		return
	if not main.creative_mode:
		if main.inventory != null:
			main.inventory.remove_item("raft", 1)
		else:
			main.inv["raft"] = int(main.inv.get("raft", 1)) - 1
		if main.hero.tools != null:
			main.hero.tools.sync()
	if has and boarded:
		return
	has = true
	pos = sp
	yaw = main.hero.body.rotation.y
	vel = Vector2.ZERO
	disp.visible = true
	main._say("Плот на воде. Подойдите и нажмите «Взойти на плот»; править — шестом (жердь).")
	main.msg_t = 6.0
	if main.sfx != null:
		main.sfx.play_at("splash", sp, 0.0, 0.8)

func board() -> void:
	var hero = main.hero
	hero.on_raft = true
	hero.crouch = false
	hero.vel = Vector3.ZERO
	boarded = true
	hero.position = Vector3(pos.x, pos.y + 0.2, pos.z)
	hero.swimb = 0.0
	hero.depth = 0.0
	hero.body.rotation.y = yaw
	var has_pole := int(main.inv.get("bog_pole", 0)) > 0
	if has_pole:
		main._say("На плоту. Ведите джойстиком — шест упирается в дно (на глубине больше 2,5 м не достаёт).")
	else:
		main._say("На плоту без шеста: гребёте руками еле-еле. Нужна жердь (2 жерди + лыко).")
	main.msg_t = 6.0

## Сойти: на ближайший берег (до 4,5 м), иначе — в воду рядом.
func dismount() -> void:
	var hero = main.hero
	var best := Vector3.INF
	var bd := 1e9
	var f := Vector2(sin(hero.body.rotation.y), cos(hero.body.rotation.y))
	for k in 24:
		var a := TAU * k / 24.0
		for r: float in [2.0, 2.8, 3.6, 4.5]:
			var q := Vector2(pos.x, pos.z) + Vector2(cos(a), sin(a)) * r
			var gh: float = main.ground_at(q.x, q.y)
			if gh > main.water_level(q.x, q.y) + 0.12 and not main.blocked(q.x, q.y, 0.3):
				var score := r - Vector2(cos(a), sin(a)).dot(f) * 0.8
				if score < bd:
					bd = score
					best = Vector3(q.x, gh, q.y)
				break
	var out := Vector3(pos.x, pos.y, pos.z)
	if best != Vector3.INF:
		out = best
	elif frozen():
		var q2 := Vector2(pos.x, pos.z) + f * 2.0
		out = Vector3(q2.x, main.water_level(q2.x, q2.y), q2.y)
	else:
		var q3 := Vector2(pos.x, pos.z) + f * 1.7
		out = Vector3(q3.x, main.water_level(q3.x, q3.y) - 1.0, q3.y)
		main._say("Вы соскользнули в воду")
	hero.on_raft = false
	boarded = false
	hero.position = out
	hero.vel = Vector3.ZERO
	hero.land_t = 0.3
	if best != Vector3.INF:
		main._say("Вы сошли на берег")

# ---------- ход ----------

func hero_tick(delta: float) -> void:
	var hero = main.hero
	var w = main.weather
	var mv: Vector2 = hero.move_vec
	var mag := minf(mv.length(), 1.0)
	var fl := flow_at(pos.x, pos.z)
	var dep := depth_at(pos.x, pos.z)
	var ice_k: float = float(w.ice) if w != null else 0.0
	var load: float = main.survival.load_k if main.survival != null else 0.0
	var pole_ok := int(main.inv.get("bog_pole", 0)) > 0 and dep <= POLE_DEPTH
	var thrust := 0.0
	var d := Vector2.ZERO
	if mag > 0.12 and not frozen():
		var dd := Vector3(mv.x, 0.0, mv.y).normalized().rotated(Vector3.UP, hero.cam_yaw)
		d = Vector2(dd.x, dd.z)
		var tired: bool = float(main.stamina) < 0.05
		thrust = (2.1 if pole_ok else 0.45) * mag * (1.0 - load * 0.3) * (0.35 if tired else 1.0) * (1.0 - ice_k * 0.8)
		var cost := (0.014 if pole_ok else 0.02) * mag
		main.stamina = maxf(0.0, float(main.stamina) - cost * delta)
		if not pole_ok and not _hint_pole and int(main.inv.get("bog_pole", 0)) <= 0:
			_hint_pole = true
			main._say("Без шеста плот почти не движется. Жердь: 2 жерди + лыко.")
	var vrel := vel - fl
	vrel += d * thrust * delta
	vrel *= exp(-1.0 * delta)
	if vrel.length() > MAX_SPEED:
		vrel = vrel.normalized() * MAX_SPEED
	if frozen():
		vrel = Vector2.ZERO
		fl = Vector2.ZERO
	vel = vrel + fl
	# ветер сносит плот понемногу
	if w != null:
		vel += Vector2(cos(w.wind_angle), sin(w.wind_angle)) * float(w.wind) * 0.05
	var step := vel * delta
	var p2 := Vector2(pos.x, pos.z)
	var moved := false
	if step.length() > 0.00001:
		if ok_at(p2 + step, yaw):
			p2 += step
			moved = true
		elif ok_at(p2 + Vector2(step.x, 0.0), yaw):
			p2.x += step.x
			vel.y *= 0.2
			moved = true
		elif ok_at(p2 + Vector2(0.0, step.y), yaw):
			p2.y += step.y
			vel.x *= 0.2
			moved = true
		else:
			# мель или берег: плот упирается, отталкивается назад
			if vel.length() > 0.5 and _bump_t <= 0.0:
				_bump_t = 0.8
				if main.sfx != null:
					main.sfx.play_at("thud", Vector3(pos.x, pos.y, pos.z), -6.0, 0.7)
				main._say("Плот упёрся в мель или берег. Оттолкнитесь в другую сторону.")
			vel = -vel * 0.15
	_bump_t = maxf(0.0, _bump_t - delta)
	pos.x = p2.x
	pos.z = p2.y
	pos.y = main.water_level(pos.x, pos.z)
	speed01 = clampf(vel.length() / MAX_SPEED, 0.0, 1.0)
	# курс — по направлению движения / тяги
	var want := yaw
	if d.length() > 0.1:
		want = atan2(d.x, d.y)
	elif vel.length() > 0.3:
		want = atan2(vel.x, vel.y)
	yaw = lerp_angle(yaw, want, minf(1.0, 1.2 * delta))
	# толчок шестом: удар и плеск в такт гребкам
	if thrust > 0.0:
		_push_t -= delta
		if _push_t <= 0.0:
			_push_t = 1.15 if pole_ok else 1.6
			if main.sfx != null:
				main.sfx.play_at("pole" if pole_ok else "splash", Vector3(pos.x, pos.y, pos.z), -7.0, randf_range(0.9, 1.1))
	# герой стоит на настиле
	var deck := _deck_y()
	hero.position = Vector3(pos.x, deck, pos.z)
	hero.vel = Vector3(vel.x, 0.0, vel.y)
	hero.moving = false
	hero.running = false
	hero.run_mag = 0.0
	hero.swimb = 0.0
	hero.depth = 0.0
	hero.airborne = false
	hero.vy = 0.0
	hero.sliding = 0.0
	hero.swamp_sink = 0.0
	hero.mud_sink = 0.0
	hero.sink = 0.0
	var fy: float = hero.body.rotation.y
	var face := yaw if d.length() > 0.1 or vel.length() > 0.3 else fy
	hero.body.rotation.y = lerp_angle(fy, face, minf(1.0, 4.0 * delta))
	hero.soaked = maxf(float(hero.soaked), 0.0)

func _deck_y() -> float:
	var load: float = main.survival.load_k if main.survival != null else 0.0
	return pos.y + 0.17 - load * 0.06 + _bob()

func _bob() -> float:
	var w = main.weather
	var amp := 0.012 + (float(w.wind) * 0.012 if w != null else 0.0) + speed01 * 0.01
	return sin(_t * 1.7) * amp

# ---------- вид ----------

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	_t += delta
	if not has:
		return
	var hp: Vector3 = main.hero.position
	var far := Vector2(hp.x - pos.x, hp.z - pos.z).length() > 160.0
	disp.visible = not far
	if far:
		return
	if not boarded:
		# брошенный плот дрейфует по течению, пока не упрётся
		var fl := flow_at(pos.x, pos.z)
		if frozen():
			fl = Vector2.ZERO
		vel = vel.lerp(fl, minf(1.0, delta * 0.8))
		var p2 := Vector2(pos.x, pos.z) + vel * delta
		if ok_at(p2, yaw):
			pos.x = p2.x
			pos.z = p2.y
		else:
			vel = Vector2.ZERO
		pos.y = main.water_level(pos.x, pos.z)
		speed01 = clampf(vel.length() / MAX_SPEED, 0.0, 1.0)
	var w = main.weather
	var rough := 0.012 + (float(w.wind) * 0.01 if w != null else 0.0)
	disp.position = Vector3(pos.x, pos.y + 0.02 + _bob() * 0.6 - (main.survival.load_k * 0.05 if boarded and main.survival != null else 0.0), pos.z)
	disp.rotation = Vector3(sin(_t * 1.3 + 1.0) * rough * 2.0, yaw, sin(_t * 1.1) * rough * 2.2)
	# шест: упирается в дно по ходу гребка
	var push := 0.0
	if boarded and main.hero.move_vec.length() > 0.12 and not frozen():
		push = 0.5 + 0.5 * sin(_t * 5.4)
	_pole.visible = boarded
	_pole.rotation.x = lerpf(_pole.rotation.x, -0.35 - push * 0.55, minf(1.0, 8.0 * delta))
	_foam_mat.set_shader_parameter("amt", 0.28 + speed01 * 0.4)
	_foam.global_position = Vector3(pos.x, pos.y + 0.04, pos.z)
	_foam.global_rotation = Vector3(0.0, yaw, 0.0)
	_foam.visible = not frozen()

var _wood_mat: ShaderMaterial

## Меш с цветом в вершинах: материал мира (paint/tool.gdshader) красит по вершинам, как инструменты.
func _cmesh(m: PrimitiveMesh, c: Color) -> ArrayMesh:
	var arr := m.get_mesh_arrays()
	var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var cols := PackedColorArray()
	cols.resize(n)
	cols.fill(Color(c.r, c.g, c.b, 1.0))
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _wood_mat)
	return am

func _build() -> void:
	_wood_mat = ShaderMaterial.new()
	_wood_mat.shader = load("res://shaders/paint/tool.gdshader")
	disp.add_child(_logs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var bark_cols := [Color(0.42, 0.3, 0.2), Color(0.47, 0.34, 0.22), Color(0.38, 0.28, 0.19), Color(0.5, 0.37, 0.25)]
	var end_col := Color(0.82, 0.66, 0.42)
	for i in 7:
		var x := -0.78 + i * 0.26
		var len_z := 2.5 + rng.randf_range(-0.12, 0.12)
		var rad := 0.125 + rng.randf_range(-0.015, 0.02)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = rad * 0.92
		cm.bottom_radius = rad
		cm.height = len_z
		cm.radial_segments = 10
		cm.rings = 2
		mi.mesh = _cmesh(cm, bark_cols[i % 4])
		mi.rotation = Vector3(PI * 0.5, 0.0, rng.randf_range(-0.03, 0.03))
		mi.position = Vector3(x, 0.02 + rng.randf_range(-0.01, 0.015), rng.randf_range(-0.05, 0.05))
		_logs.add_child(mi)
		# торцы: светлая древесина
		for sd: float in [-1.0, 1.0]:
			var cap := MeshInstance3D.new()
			var dm := CylinderMesh.new()
			dm.top_radius = rad * 0.9
			dm.bottom_radius = rad * 0.9
			dm.height = 0.02
			dm.radial_segments = 10
			cap.mesh = _cmesh(dm, end_col)
			cap.rotation = Vector3(PI * 0.5, 0.0, 0.0)
			cap.position = mi.position + Vector3(0.0, 0.0, sd * (len_z * 0.5 + 0.005))
			_logs.add_child(cap)
	# поперечины и обвязка лыком
	var plank_c := Color(0.72, 0.58, 0.38)
	var rope_c := Color(0.62, 0.52, 0.34)
	for zz: float in [-0.75, 0.75]:
		var bm := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(2.0, 0.07, 0.16)
		bm.mesh = _cmesh(bx, plank_c)
		bm.position = Vector3(0.0, 0.165, zz)
		_logs.add_child(bm)
		for i in 7:
			var rm := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.1
			tm.outer_radius = 0.135
			tm.rings = 8
			tm.ring_segments = 5
			rm.mesh = _cmesh(tm, rope_c)
			rm.rotation = Vector3(0.0, 0.0, 0.0)
			rm.scale = Vector3(1.0, 0.5, 1.0)
			rm.position = Vector3(-0.78 + i * 0.26, 0.2, zz)
			rm.rotation.x = PI * 0.5
			_logs.add_child(rm)
	# настил: две доски для ног
	for xx: float in [-0.45, 0.45]:
		var pm := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.7, 0.04, 1.7)
		pm.mesh = _cmesh(pb, plank_c)
		pm.position = Vector3(xx, 0.225, 0.0)
		_logs.add_child(pm)
	# шест: на шарнире у борта
	disp.add_child(_pole)
	_pole.position = Vector3(0.9, 0.3, -0.2)
	var pc := MeshInstance3D.new()
	var pcm := CylinderMesh.new()
	pcm.top_radius = 0.025
	pcm.bottom_radius = 0.035
	pcm.height = 3.2
	pc.mesh = _cmesh(pcm, Color(0.6, 0.47, 0.3))
	pc.position = Vector3(0.0, 0.2, 0.0)
	_pole.add_child(pc)
	_pole.rotation.x = -0.35
	# пена по краю: у воды, не качается с плотом
	var sh := Shader.new()
	sh.code = FOAM_SHADER
	_foam_mat.shader = sh
	var pl := PlaneMesh.new()
	pl.size = Vector2(3.6, 4.2)
	_foam.mesh = pl
	_foam.material_override = _foam_mat
	_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_foam)
	_foam.top_level = true

# ---------- сохранение ----------

func to_save() -> Dictionary:
	return {"has": has, "x": pos.x, "y": pos.y, "z": pos.z, "yaw": yaw, "boarded": boarded}

func from_save(d: Dictionary) -> void:
	has = bool(d.get("has", false))
	pos = Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
	yaw = float(d.get("yaw", 0.0))
	vel = Vector2.ZERO
	boarded = bool(d.get("boarded", false)) and has
	disp.visible = has
	if main != null and main.hero != null:
		main.hero.on_raft = boarded
		if boarded:
			main.hero.position = Vector3(pos.x, pos.y + 0.2, pos.z)
