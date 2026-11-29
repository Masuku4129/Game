extends Node3D
## Рыбалка удочкой: «Закинуть удочку» у воды → ожидание (быстрее, где рядом косяк хариуса из fish.gd)
## → поклёвка (поплавок тонет, «Подсечь» в течение ~1,6 с) → улов (рыба в короб) → жарка на костре.
## Отойти от воды или шевельнуть джойстиком — снасть сматывается. Зимой лёд: подо льдом удочкой не ловят.

const IDLE := 0
const CAST := 1
const WAIT := 2
const BITE := 3
const REEL := 4

var main: Node3D
var st := IDLE
var t := 0.0
var target := Vector3.ZERO      # поплавок на воде
var _rod := MeshInstance3D.new()
var _line := MeshInstance3D.new()
var _float := MeshInstance3D.new()
var _ring := MeshInstance3D.new()
var _ring_mat := StandardMaterial3D.new()
var _mat: ShaderMaterial
var _hint_done := false
var catches := 0

func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/paint/tool.gdshader")
	_rod.mesh = _cmesh(_cyl(0.012, 0.022, 2.4), Color(0.55, 0.42, 0.26))
	_line.mesh = _cmesh(_cyl(0.004, 0.004, 1.0), Color(0.9, 0.9, 0.85))
	var fm := SphereMesh.new()
	fm.radius = 0.05
	fm.height = 0.1
	fm.radial_segments = 8
	fm.rings = 4
	_float.mesh = _cmesh(fm, Color(0.85, 0.2, 0.15))
	var tm := TorusMesh.new()
	tm.inner_radius = 0.18
	tm.outer_radius = 0.22
	tm.rings = 18
	tm.ring_segments = 4
	_ring.mesh = tm
	_ring_mat.albedo_color = Color(0.85, 0.92, 0.95, 0.5)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring.material_override = _ring_mat
	_ring.scale = Vector3(1, 0.1, 1)
	for n: Node3D in [_rod, _line, _float, _ring]:
		n.top_level = true
		n.visible = false
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)

func _cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 6
	c.rings = 1
	return c

func _cmesh(m: PrimitiveMesh, c: Color) -> ArrayMesh:
	var arr := m.get_mesh_arrays()
	var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var cols := PackedColorArray()
	cols.resize(n)
	cols.fill(Color(c.r, c.g, c.b, 1.0))
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _mat)
	return am

func active() -> bool:
	return st != IDLE

# ---------- действия ----------

## Место заброса: вода глубже 0,3 м в 2,5–6,5 м впереди (или чуть в стороне), не лёд.
func find_cast() -> Vector3:
	var hero = main.hero
	if float(main.weather.ice) > 0.3:
		return Vector3.INF
	var yaw: float = hero.body.rotation.y
	for off: float in [0.0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05]:
		var f := Vector2(sin(yaw + off), cos(yaw + off))
		var d := 2.6
		while d <= 6.6:
			var x: float = hero.position.x + f.x * d
			var z: float = hero.position.z + f.y * d
			var dep: float = float(main.water_level(x, z)) - float(main.ground_at(x, z))
			if dep >= 0.3 and dep < 4.0:
				return Vector3(x, main.water_level(x, z), z)
			d += 0.5
	return Vector3.INF

func action_label() -> String:
	var hero = main.hero
	if hero.state != "walk":
		return ""
	match st:
		BITE:
			return "Подсечь"
		WAIT, CAST:
			return "Смотать удочку"
		REEL:
			return ""
	if int(main.inv.get("fishing_rod", 0)) <= 0 or hero.on_raft or hero.swimb > 0.3 or hero.depth > 0.5 or hero.airborne:
		return ""
	if hero.swamp_sink > 0.3 or main.hero.tools != null and main.hero.tools.busy():
		return ""
	if _cast_cache_t > 0.0:
		_cast_cache_t -= get_process_delta_time()
	else:
		_cast_cache_t = 0.3
		_cast_cache = find_cast()
	return "Закинуть удочку" if _cast_cache != Vector3.INF else ""

var _cast_cache := Vector3.INF
var _cast_cache_t := 0.0

func do_action() -> void:
	match st:
		IDLE:
			var c := find_cast()
			if c == Vector3.INF:
				return
			target = c
			st = CAST
			t = 0.7
			var hero = main.hero
			hero.body.rotation.y = atan2(c.x - hero.position.x, c.z - hero.position.z)
			hero.land_t = 0.5
			hero.land_k = 0.3
			if main.sfx != null:
				main.sfx.play_at("splash", c, -8.0, 1.4)
			main._say("Закинули удочку. Ждите поклёвку; сдвинетесь — снасть смотается.")
		CAST, WAIT:
			_stop("Удочку смотали")
		BITE:
			_hook()

func _stop(msg: String) -> void:
	st = IDLE
	for n: Node3D in [_rod, _line, _float, _ring]:
		n.visible = false
	if msg != "":
		main._say(msg)

## Расстояние до ближайшего косяка (м) — чем ближе рыба, тем быстрее клюёт.
func _school_dist(p: Vector3) -> float:
	var fs: Variant = main.animals.get("fish") if main.animals != null else null
	if fs == null:
		return 99.0
	var best := 99.0
	for si in fs.schools.size():
		if not fs._active(si):
			continue
		var s: Dictionary = fs.schools[si]
		var c := Vector2(float(s["x"]), fs._zc(float(s["x"])) + float(s["l"]))
		best = minf(best, c.distance_to(Vector2(p.x, p.z)))
	return best

func _start_wait() -> void:
	st = WAIT
	var d := _school_dist(target)
	t = randf_range(4.0, 10.0) if d < 9.0 else randf_range(14.0, 26.0)

func _hook() -> void:
	var fs: Variant = main.animals.get("fish") if main.animals != null else null
	var ok: bool = fs != null and bool(fs.catch_at(target, 0.5))
	if ok:
		var added: bool = main.inventory != null and bool(main.inventory.add_item("fish_raw", 1))
		if added:
			catches += 1
			main.hero.tools.sync()
			main._say("Поймали рыбу! Пожарьте её на костре.")
		else:
			main._say("Рыба есть, но в коробе нет места")
		_stop("")
		st = REEL
		t = 0.8
		for n: Node3D in [_line, _float, _ring]:
			n.visible = false
	else:
		main._say("Сорвалась! Забрасывайте снова.")
		_start_wait()

# ---------- ход ----------

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	var hero = main.hero
	if st == IDLE:
		return
	if hero.state != "walk" or hero.move_vec.length() > 0.45 or hero.swimb > 0.3 or hero.depth > 0.6:
		_stop("Удочка смотана" if st != REEL else "")
		return
	t -= delta
	var hp: Vector3 = hero.position
	var fwd := Vector3(sin(hero.body.rotation.y), 0.0, cos(hero.body.rotation.y))
	var base := hp + Vector3(0, 1.0, 0) + fwd * 0.25
	var tip := hp + Vector3(0, 1.9, 0) + (target - hp).normalized() * 1.5 if st != REEL else hp + Vector3(0, 2.1, 0) - fwd * 0.5
	if st == REEL:
		_rod.visible = true
		_place_between(_rod, base, base + (tip - base).normalized() * 2.2)
		if t <= 0.0:
			st = IDLE
			_rod.visible = false
		return
	match st:
		CAST:
			if t <= 0.0:
				_start_wait()
		WAIT:
			if t <= 0.0:
				st = BITE
				t = 1.6
				main._say("Клюёт! Подсекайте!")
				if main.sfx != null:
					main.sfx.play_at("splash", target, -12.0, 1.7)
		BITE:
			if t <= 0.0:
				main._say("Упустили поклёвку")
				_start_wait()
	var dip := 0.0
	if st == BITE:
		dip = 0.07 + 0.05 * sin(Time.get_ticks_msec() * 0.03)
	elif st == WAIT:
		dip = sin(Time.get_ticks_msec() * 0.002) * 0.01
	var fp := Vector3(target.x, main.water_level(target.x, target.z) + 0.03 - dip, target.z)
	var tip2 := hp + Vector3(0, 2.0, 0) + (fp - hp).normalized() * 1.4
	if st == CAST:
		var k := 1.0 - clampf(t / 0.7, 0.0, 1.0)
		fp = tip2.lerp(fp, k) + Vector3(0, sin(k * PI) * 1.2, 0)
	_rod.visible = true
	_line.visible = true
	_float.visible = true
	_place_between(_rod, base, tip2)
	_place_between(_line, tip2, fp)
	_float.global_position = fp
	_ring.visible = st != CAST
	var kk := fmod(Time.get_ticks_msec() * 0.0007 * (3.0 if st == BITE else 1.0), 1.0)
	_ring.global_position = Vector3(fp.x, main.water_level(fp.x, fp.z) + 0.02, fp.z)
	_ring.scale = Vector3(1.0 + kk * 1.6, 0.1, 1.0 + kk * 1.6)
	_ring_mat.albedo_color.a = 0.5 * (1.0 - kk)

## Цилиндр (ось Y, высота 1 либо своя) между двумя точками.
func _place_between(n: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.001:
		return
	var y := d / len
	var x := y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	var base_h: float = (n.mesh as ArrayMesh).get_aabb().size.y
	n.global_transform = Transform3D(Basis(x, y, z).scaled(Vector3(1.0, len / maxf(base_h, 0.001), 1.0)), (a + b) * 0.5)
