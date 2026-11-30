extends Node3D
## Рыбалка удочкой: «Закинуть удочку» у воды → ожидание (быстрее, где рядом косяк хариуса из fish.gd)
## → поклёвка (поплавок тонет, «Подсечь» в течение ~1,6 с) → улов (рыба в короб) → жарка на костре.
## Отойти от воды или шевельнуть джойстиком — снасть сматывается.
## Зимой, когда лёд встал (weather.ice ≥ 0,85), — подлёдный лов: топором или пешнёй (ice_pick) рубят прорубь
## на глубоком месте, затем «Удить в проруби». Толщина льда видна в подписи (см); тоньше 12 см рубить нельзя,
## пока лёд моложе 20 см, вокруг проруби он трещит (риск провала, hero.break_ice). Прорубь затягивается коркой
## за ~10 ч мороза (расчищается топором/пешнёй за пару секунд), рыбы в лунке на 6 уловов, пополняется за 2 ч на штуку.
## Проруби сохраняются (раздел «fishing»), с оттепелью исчезают. Тест: tests/icefishing_test.gd.

const IDLE := 0
const CAST := 1
const WAIT := 2
const BITE := 3
const REEL := 4
const CUT := 5                   # рубка проруби (или расчистка корки)

const SAFE_CM := 12.0            # меньше — прорубь не рубят
const HOLE_MAX := 6
const HOLE_R := 0.36
const FREEZE_H := 10.0           # часов мороза до полной корки (при −8 °C)
const FISH_MAX := 6.0
const NEAR_HOLE := 2.5           # ближе — «Удить в проруби», а не «Прорубить»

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
var holes: Array = []            # {pos, t0 (абс. ч), skin 0..1, fish, node}
var ice_mode := false            # удим в проруби (target — прорубь)
var _cut_kind := "new"           # "new" или "clear"
var _cut_t := 0.0
var _cut_at := Vector3.ZERO
var _hole_mi := {}               # общий материал воды проруби
var _last_abs := -1.0
var _crack_t := 0.0
var _warned_crack := false
var _chop_t := 0.0
var _cut_total := 1.0
var _cut_el := 0.0
var _cut_hits := 0
var _cut_fx: Node3D
var _cut_crack: MeshInstance3D
var _cut_disc: MeshInstance3D
var _cut_chips: CPUParticles3D
var _cut_h := {}                  # расчищаемая лунка (kind == "clear")
var _cut_skin0 := 0.0
var _ice_cache := ""
var _ice_cache_t := 0.0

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
		CUT:
			return "Прервать"
		REEL:
			return ""
	if _ice_cache_t > 0.0:
		_ice_cache_t -= get_process_delta_time()
	else:
		_ice_cache_t = 0.25
		_ice_cache = ice_label()
	if _ice_cache != "":
		return _ice_cache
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
		CUT:
			_stop("Рубка прервана")
		IDLE when _ice_cache != "":
			ice_action()
		IDLE:
			var c := find_cast()
			if c == Vector3.INF:
				return
			if main.hero.tools != null and not main.hero.tools.free_for_rod():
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
	if st == CUT:
		_end_cut_fx(false)
	st = IDLE
	ice_mode = false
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
	var d := _school_dist(target)
	if ice_mode:
		var h := hole_near(target, 0.6)
		if h.is_empty() or float(h["skin"]) >= 0.5:
			_stop("Прорубь затянуло льдом")
			return
		if float(h["fish"]) < 1.0:
			_stop("В этой проруби рыба кончилась: подождите пару часов или прорубите другую подальше")
			return
		st = WAIT
		t = randf_range(12.0, 24.0) if d < 9.0 else randf_range(25.0, 45.0)
		return
	st = WAIT
	t = randf_range(4.0, 10.0) if d < 9.0 else randf_range(14.0, 26.0)

func _hook() -> void:
	var fs: Variant = main.animals.get("fish") if main.animals != null else null
	var ok: bool
	if ice_mode:
		var hh := hole_near(target, 0.6)
		ok = not hh.is_empty() and float(hh["fish"]) >= 1.0 and randf() < (0.42 + (0.22 if _school_dist(target) < 9.0 else 0.0))
		if ok:
			hh["fish"] = float(hh["fish"]) - 1.0
	else:
		ok = fs != null and bool(fs.catch_at(target, 0.5))
	if ok:
		var added: bool = main.inventory != null and bool(main.inventory.add_item("fish_raw", 1))
		if added:
			catches += 1
			main.hero.tools.sync()
			main._say("Поймали рыбу! Пожарьте, провялите или закоптите: сырая быстро тухнет.")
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
	_tick_holes(delta)
	if st == IDLE:
		return
	if hero.state != "walk" or hero.move_vec.length() > 0.45 or hero.swimb > 0.3 or hero.depth > 0.6:
		_stop(("Удочка смотана" if st != CUT else "Рубка прервана") if st != REEL else "")
		return
	var tl: Node = hero.tools
	if st == CUT:
		# достали другое оружие/инструмент или действие сбито — рубка прервана
		if tl != null and tl.act != "icecut" and tl.ice_vis == "" and _cut_el > 0.3:
			_stop("Рубка прервана")
			return
		_cut_step(delta)
		return
	if tl != null and st != REEL and tl.held != "":
		_stop("Удочка смотана")
		return
	t -= delta
	var hp: Vector3 = hero.position
	var rp := rod_pose()
	var grip: Vector3 = rp["grip"]
	var rdir: Vector3 = rp["dir"]
	var base := grip - rdir * 0.45
	var tip := grip + rdir * 1.95
	if st == REEL:
		_rod.visible = true
		_place_between(_rod, base, tip)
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
	var tip2 := tip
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


## Удилище в правой руке: {grip, dir} в мире ({} — удочка не в руках). Читает hero_tools._modify (рука тянется к хвату).
func rod_pose() -> Dictionary:
	if st == IDLE or st == CUT or main == null or main.hero == null:
		return {}
	var hero = main.hero
	var hp: Vector3 = hero.position
	var yaw: float = hero.body.rotation.y
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := fwd.cross(Vector3.UP)
	var h := Vector3(target.x - hp.x, 0.0, target.z - hp.z)
	h = h.normalized() if h.length() > 0.05 and st != REEL else fwd
	var lift := 0.55
	if st == BITE:
		lift = 0.8 + 0.1 * sin(Time.get_ticks_msec() * 0.03)
	elif st == REEL:
		lift = 1.2
	var dir := (h * 0.8 + Vector3.UP * lift).normalized()
	var grip := hp + Vector3(0, 1.02, 0) + fwd * 0.42 + right * 0.14
	if st == BITE:
		grip.y += 0.05
	return {"grip": grip, "dir": dir}

# ---------- подлёдный лов ----------

func _abs_h() -> float:
	return float(main.t_hours) + float(main.day_count) * 24.0

## Толщина льда, см, в точке (0 — льда нет): от weather.ice, с местной неровностью ±3 см.
func thickness_cm(ice: float, x: float, z: float) -> float:
	if ice < 0.85:
		return 0.0
	var base: float
	if ice < 0.93:
		base = lerpf(5.0, 14.0, (ice - 0.85) / 0.08)
	else:
		base = lerpf(14.0, 35.0, clampf((ice - 0.93) / 0.07, 0.0, 1.0))
	return maxf(2.0, base + sin(x * 0.21 + 1.3) * sin(z * 0.17 + 0.7) * 3.0)

func thickness_at(x: float, z: float) -> float:
	return thickness_cm(float(main.weather.ice), x, z)

func _has_cutter() -> bool:
	return int(main.inv.get("axe", 0)) > 0 or int(main.inv.get("ice_pick", 0)) > 0

## Открытая или затянутая прорубь ближе r к точке p ({} — нет).
func hole_near(p: Vector3, r: float) -> Dictionary:
	var best := {}
	var bd := r
	for h: Dictionary in holes:
		var d := Vector2((h["pos"] as Vector3).x - p.x, (h["pos"] as Vector3).z - p.z).length()
		if d <= bd:
			bd = d
			best = h
	return best

## Открытая (корка < 0,5) прорубь ближе r к точке p ({} — нет). Ближайшая из открытых.
func open_hole_near(p: Vector3, r: float) -> Dictionary:
	var best := {}
	var bd := r
	for h: Dictionary in holes:
		if float(h["skin"]) >= 0.5:
			continue
		var d := Vector2((h["pos"] as Vector3).x - p.x, (h["pos"] as Vector3).z - p.z).length()
		if d <= bd:
			bd = d
			best = h
	return best

## Что делать на льду здесь: "fish" (рядом открытая лунка), "clear" (рядом замёрзшая), "cut" (рубить новую), "" — ничего.
## Главное правило: рядом (≤ NEAR_HOLE) открытая прорубь — удим в ней, новую не предлагаем; топор для этого не нужен.
func ice_mode_here() -> String:
	var hero = main.hero
	if not open_hole_near(hero.position, NEAR_HOLE).is_empty():
		return "fish"
	if not hole_near(hero.position, NEAR_HOLE).is_empty():
		return "clear"
	return "cut"

## Подпись кнопки на льду ("" — нечего делать).
func ice_label() -> String:
	var hero = main.hero
	if main.weather == null or float(main.weather.ice) < 0.85:
		return ""
	if hero.state != "walk" or not bool(hero.on_ice) or hero.on_raft or hero.swimb > 0.3 or hero.airborne:
		return ""
	if hero.tools != null and hero.tools.busy():
		return ""
	match ice_mode_here():
		"fish":
			return "Удить в проруби" if int(main.inv.get("fishing_rod", 0)) > 0 else "Нужна удочка (прорубь)"
		"clear":
			return "Расчистить прорубь" if _has_cutter() else "Прорубь замёрзла: нужен топор"
	if not _has_cutter() or float(hero.depth_under_ice) < 0.8:
		return ""
	var cm := thickness_at(hero.position.x, hero.position.z)
	if cm < SAFE_CM:
		return "Лёд тонкий: %d см" % int(cm)
	return "Прорубь: лёд %d см" % int(cm)

func ice_action() -> void:
	var hero = main.hero
	match ice_mode_here():
		"fish":
			var h := open_hole_near(hero.position, NEAR_HOLE)
			if int(main.inv.get("fishing_rod", 0)) <= 0:
				main._say("Прорубь готова, но удить нечем: нужна удочка (жердь, 3 лыка, крючок)")
				return
			_begin_ice_fish(h)
			return
		"clear":
			var h2 := hole_near(hero.position, NEAR_HOLE)
			if not _has_cutter():
				main._say("Прорубь затянуло коркой: нужен топор или пешня, чтобы расчистить")
				return
			_begin_cut("clear", h2["pos"])
			return
	if not _has_cutter():
		return
	var cm := thickness_at(hero.position.x, hero.position.z)
	if cm < SAFE_CM:
		main._say("Лёд всего %d см: прорубь не удержится, а лёд проломится. Ждите мороза или держитесь берега." % int(cm))
		return
	var yaw: float = hero.body.rotation.y
	var at: Vector3 = hero.position + Vector3(sin(yaw), 0.0, cos(yaw)) * 1.3
	var dep: float = float(main.water_level(at.x, at.z)) - float(main.ground_at(at.x, at.z))
	if dep < 0.8 or thickness_at(at.x, at.z) < SAFE_CM:
		main._say("Здесь мелко или лёд тоньше: рыба не стоит. Рубите дальше от берега.")
		return
	if not hole_near(at, 1.8).is_empty():
		# лунка прямо впереди (в т.ч. замёрзшая): не рубим вторую
		return
	_begin_cut("new", at)

func _cutter_id() -> String:
	return "ice_pick" if int(main.inv.get("ice_pick", 0)) > 0 else "axe"

func _begin_cut(kind: String, at: Vector3) -> void:
	var hero = main.hero
	if not bool(main.get("creative_mode")) and float(main.stamina) < 0.08:
		main._say("Нет сил рубить лёд")
		return
	var tid := _cutter_id()
	if hero.tools != null and not hero.tools.begin_ice(tid):
		return
	st = CUT
	_cut_kind = kind
	_cut_at = Vector3(at.x, float(main.water_level(at.x, at.z)), at.z)
	var pick := tid == "ice_pick"
	_cut_t = (1.8 if kind == "clear" else (4.0 if pick else 6.5))
	_cut_total = _cut_t
	_cut_el = 0.0
	_cut_hits = 0
	t = 0.0
	_cut_h = hole_near(at, 0.8) if kind == "clear" else {}
	_cut_skin0 = float(_cut_h.get("skin", 0.0)) if not _cut_h.is_empty() else 0.0
	hero.body.rotation.y = atan2(at.x - hero.position.x, at.z - hero.position.z)
	_start_cut_fx()
	var extra := ""
	if kind == "new" and holes.size() >= HOLE_MAX:
		extra = " (старая лунка зарастёт: больше %d не держится)" % HOLE_MAX
	main._say(("Расчищаем прорубь…" if kind == "clear" else "Рубим лёд " + ("пешнёй…" if pick else "топором…") + extra))

# --- вид рубки: трещины расходятся, лунка проступает, ледяная крошка на каждом ударе ---

const CHOP_L := 0.97     # период клипа TreeChopping
const CHOP_HIT := 0.18   # доля периода, где бьёт инструмент (как в hero_tools)

## Трещины звездой: ломаные лучи с ответвлениями; плоский меш (y = 0), радиус до ~1,5 м.
func _crack_mesh(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var stt := SurfaceTool.new()
	stt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rays := 9
	for i in rays:
		var a := TAU * (float(i) + rng.randf_range(-0.3, 0.3)) / float(rays)
		var p := Vector2(cos(a), sin(a)) * 0.18
		var len := rng.randf_range(0.9, 1.5)
		var segs := 4
		for k in segs:
			var a2 := a + rng.randf_range(-0.35, 0.35)
			var step := (len - 0.18) / float(segs)
			var q := p + Vector2(cos(a2), sin(a2)) * step
			var w0 := lerpf(0.026, 0.006, float(k) / float(segs))
			var w1 := lerpf(0.026, 0.006, float(k + 1) / float(segs))
			_crack_quad(stt, p, q, w0, w1)
			if k == 1 and rng.randf() < 0.7:
				var ab := a2 + (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.5, 0.9)
				_crack_quad(stt, q, q + Vector2(cos(ab), sin(ab)) * rng.randf_range(0.25, 0.5), 0.012, 0.004)
			p = q
	return stt.commit()

func _crack_quad(stt: SurfaceTool, a: Vector2, b: Vector2, w0: float, w1: float) -> void:
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	var v := [a + n * w0, a - n * w0, b - n * w1, b + n * w1]
	for idx: int in [0, 1, 2, 0, 2, 3]:
		stt.set_normal(Vector3.UP)
		stt.add_vertex(Vector3((v[idx] as Vector2).x, 0.0, (v[idx] as Vector2).y))

func _crack_material(alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.52, 0.68, alpha)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _start_cut_fx() -> void:
	_free_cut_fx()
	_cut_fx = Node3D.new()
	_cut_fx.top_level = true
	add_child(_cut_fx)
	_cut_fx.global_position = Vector3(_cut_at.x, _cut_at.y + 0.02, _cut_at.z)
	if _cut_kind == "new":
		_cut_crack = MeshInstance3D.new()
		_cut_crack.mesh = _crack_mesh(int(_cut_at.x * 31.0 + _cut_at.z * 17.0))
		_cut_crack.material_override = _crack_material(0.0)
		_cut_crack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cut_crack.scale = Vector3(0.2, 1.0, 0.2)
		_cut_fx.add_child(_cut_crack)
		_cut_disc = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = HOLE_R
		cm.bottom_radius = HOLE_R
		cm.height = 0.03
		cm.radial_segments = 14
		cm.rings = 1
		_cut_disc.mesh = cm
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color(0.05, 0.09, 0.13, 0.0)
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.roughness = 0.1
		_cut_disc.material_override = dm
		_cut_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cut_disc.scale = Vector3(0.01, 1.0, 0.01)
		_cut_fx.add_child(_cut_disc)
	_cut_chips = CPUParticles3D.new()
	_cut_chips.emitting = false
	_cut_chips.one_shot = true
	_cut_chips.amount = 18
	_cut_chips.lifetime = 0.8
	_cut_chips.explosiveness = 0.95
	_cut_chips.direction = Vector3(0, 1, 0)
	_cut_chips.spread = 50.0
	_cut_chips.initial_velocity_min = 1.2
	_cut_chips.initial_velocity_max = 2.8
	_cut_chips.gravity = Vector3(0, -9.8, 0)
	_cut_chips.angular_velocity_min = -500.0
	_cut_chips.angular_velocity_max = 500.0
	_cut_chips.local_coords = false
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.012, 0.02)
	var cmt := StandardMaterial3D.new()
	cmt.albedo_color = Color(0.9, 0.96, 1.0)
	cmt.roughness = 0.3
	bm.material = cmt
	_cut_chips.mesh = bm
	_cut_chips.position = Vector3(0, 0.04, 0)
	_cut_fx.add_child(_cut_chips)

## Завершить показ: ok — трещины остаются у новой проруби (дочерним узлом лунки).
func _end_cut_fx(keep: bool) -> void:
	_free_cut_fx()
	if not keep and not _cut_h.is_empty() and _cut_kind == "clear":
		_update_hole(_cut_h)
	var hero = main.hero if main != null else null
	if hero != null and hero.tools != null:
		hero.tools.end_ice()

func _free_cut_fx() -> void:
	if _cut_fx != null and is_instance_valid(_cut_fx):
		_cut_fx.queue_free()
	_cut_fx = null
	_cut_crack = null
	_cut_disc = null
	_cut_chips = null

func _cut_progress() -> float:
	return clampf(_cut_el / maxf(_cut_total, 0.01), 0.0, 1.0)

func _cut_hit() -> void:
	_cut_hits += 1
	var hero = main.hero
	hero.land_t = 0.3
	hero.land_k = 0.18
	var p := _cut_progress()
	if main.sfx != null:
		main.sfx.play_at("chop", _cut_at, -5.0, randf_range(1.35, 1.65))
		if p > 0.25 and (_cut_hits % 2 == 0 or p > 0.8):
			main.sfx.play_at("icecrack", _cut_at, -9.0 + 6.0 * p, randf_range(0.8, 1.3))
	if _cut_chips != null and is_instance_valid(_cut_chips):
		_cut_chips.restart()
		_cut_chips.emitting = true

func _cut_step(delta: float) -> void:
	var hero = main.hero
	_cut_t -= delta
	_cut_el += delta
	# удар — в такт клипа рубки (если клип идёт), иначе по собственному таймеру
	var tl: Node = hero.tools
	if tl != null and tl.act == "icecut":
		var ph := fposmod(float(tl.act_t), CHOP_L) / CHOP_L
		var prev := fposmod(float(tl.act_t) - delta, CHOP_L) / CHOP_L
		if prev < CHOP_HIT and ph >= CHOP_HIT and float(tl.act_t) > 0.1:
			_cut_hit()
	else:
		_chop_t -= delta
		if _chop_t <= 0.0:
			_chop_t = CHOP_L
			_cut_hit()
	var pr := _cut_progress()
	if _cut_crack != null and is_instance_valid(_cut_crack):
		var s := lerpf(0.2, 1.0, smoothstep(0.0, 0.85, pr))
		_cut_crack.scale = Vector3(s, 1.0, s)
		(_cut_crack.material_override as StandardMaterial3D).albedo_color.a = 0.8 * smoothstep(0.0, 0.3, pr)
	if _cut_disc != null and is_instance_valid(_cut_disc):
		var k := smoothstep(0.45, 1.0, pr)
		_cut_disc.scale = Vector3(maxf(k, 0.01), 1.0, maxf(k, 0.01))
		(_cut_disc.material_override as StandardMaterial3D).albedo_color.a = k
	if not _cut_h.is_empty():
		_cut_h["skin"] = lerpf(_cut_skin0, 0.0, pr)
		_update_hole(_cut_h)
	if not bool(main.get("creative_mode")):
		main.stamina = maxf(0.0, float(main.stamina) - delta * (0.006 if _cutter_id() == "ice_pick" else 0.011))
	if _cut_t > 0.0:
		return
	st = IDLE
	var keep_crack: MeshInstance3D = null
	if _cut_kind == "clear":
		var h := hole_near(_cut_at, 0.8)
		if not h.is_empty():
			h["skin"] = 0.0
			_update_hole(h)
		main._say("Прорубь расчищена. Можно удить")
		if main.sfx != null:
			main.sfx.play_at("splash", _cut_at, -8.0, 1.3)
	else:
		var nh := add_hole(_cut_at)
		if _cut_crack != null and is_instance_valid(_cut_crack) and nh.has("node"):
			keep_crack = _cut_crack
			_cut_crack.get_parent().remove_child(_cut_crack)
			(nh["node"] as Node3D).add_child(_cut_crack)
			_cut_crack.position = Vector3(0, 0.005, 0)
			_cut_crack.scale = Vector3.ONE
			(_cut_crack.material_override as StandardMaterial3D).albedo_color.a = 0.55
		if main.sfx != null:
			main.sfx.play_at("icecrack", _cut_at, -2.0, 0.8)
			main.sfx.play_at("splash", _cut_at, -6.0, 1.1)
		if _cut_chips != null and is_instance_valid(_cut_chips):
			_cut_chips.amount = 18
			_cut_chips.restart()
			_cut_chips.emitting = true
		main._say("Прорубь готова: жмите «Удить в проруби» (удочку берёте в руки сами). Лунка замерзает за ~10 часов мороза.")
	_cut_crack = null
	# крошка доигрывает на месте; узел fx убираем чуть позже
	var fx := _cut_fx
	_cut_fx = null
	_cut_disc = null
	_cut_chips = null
	if fx != null and is_instance_valid(fx):
		var tm := get_tree().create_timer(1.2)
		tm.timeout.connect(func() -> void:
			if is_instance_valid(fx):
				fx.queue_free())
	var hero2 = main.hero
	if hero2.tools != null:
		hero2.tools.end_ice()

## Новая прорубь (самые старые уходят, если больше HOLE_MAX).
func add_hole(p: Vector3) -> Dictionary:
	while holes.size() >= HOLE_MAX:
		_free_hole(holes[0])
		holes.remove_at(0)
	var h := {"pos": Vector3(p.x, 0.0, p.z), "skin": 0.0, "fish": FISH_MAX * 0.8}
	holes.append(h)
	_make_hole_node(h)
	return h

func _free_hole(h: Dictionary) -> void:
	var n: Variant = h.get("node")
	if n != null and is_instance_valid(n):
		(n as Node3D).queue_free()

func _make_hole_node(h: Dictionary) -> void:
	var root := Node3D.new()
	root.top_level = true
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = HOLE_R
	cm.bottom_radius = HOLE_R
	cm.height = 0.03
	cm.radial_segments = 14
	cm.rings = 1
	disc.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.09, 0.13)
	mat.roughness = 0.1
	disc.material_override = mat
	disc.name = "disc"
	root.add_child(disc)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = HOLE_R - 0.02
	tm.outer_radius = HOLE_R + 0.16
	tm.rings = 14
	tm.ring_segments = 4
	rim.mesh = tm
	rim.scale = Vector3(1, 0.25, 1)
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.85, 0.92, 0.96)
	rim.material_override = rm
	root.add_child(rim)
	add_child(root)
	var p: Vector3 = h["pos"]
	root.global_position = Vector3(p.x, float(main.water_level(p.x, p.z)) + 0.015, p.z)
	h["node"] = root
	h["mat"] = mat
	_update_hole(h)

## Цвет лунки: тёмная вода → белёсая корка.
func _update_hole(h: Dictionary) -> void:
	var mat: Variant = h.get("mat")
	if mat == null:
		return
	var k := clampf(float(h["skin"]), 0.0, 1.0)
	(mat as StandardMaterial3D).albedo_color = Color(0.05, 0.09, 0.13).lerp(Color(0.78, 0.88, 0.93), k)

func _begin_ice_fish(h: Dictionary) -> void:
	if float(h["fish"]) < 1.0:
		main._say("В этой проруби рыба кончилась: подождите пару часов или прорубите другую")
		return
	if main.hero.tools != null and not main.hero.tools.free_for_rod():
		return
	ice_mode = true
	target = Vector3((h["pos"] as Vector3).x, main.water_level((h["pos"] as Vector3).x, (h["pos"] as Vector3).z), (h["pos"] as Vector3).z)
	var hero = main.hero
	hero.body.rotation.y = atan2(target.x - hero.position.x, target.z - hero.position.z)
	hero.land_t = 0.4
	hero.land_k = 0.25
	if main.sfx != null:
		main.sfx.play_at("splash", target, -10.0, 1.2)
	main._say("Взяли удочку: леска в проруби. Ждите поклёвку; сдвинетесь — удочка смотается.")
	_start_wait()

func _tick_holes(delta: float) -> void:
	var now := _abs_h()
	if _last_abs < 0.0:
		_last_abs = now
	var dh := clampf(now - _last_abs, 0.0, 24.0)
	_last_abs = now
	if holes.is_empty():
		return
	if main.weather == null or float(main.weather.ice) < 0.85:
		for h: Dictionary in holes:
			_free_hole(h)
		holes.clear()
		if st != IDLE and (ice_mode or st == CUT):
			_stop("Лёд растаял")
		return
	var temp := float(main.weather.temp)
	var rate := clampf(-temp / 8.0, 0.25, 2.5) if temp < 0.0 else 0.0
	for h: Dictionary in holes:
		if dh > 0.0:
			var was := float(h["skin"])
			h["skin"] = minf(1.0, was + dh * rate / FREEZE_H)
			h["fish"] = minf(FISH_MAX, float(h["fish"]) + dh * 0.5)
			if absf(float(h["skin"]) - was) > 0.0:
				_update_hole(h)
	# молодой лёд трещит вокруг проруби
	var hero = main.hero
	if hero.state == "dead" or not bool(hero.on_ice):
		return
	var hp: Vector3 = hero.position
	if hole_near(hp, 2.2).is_empty() or thickness_at(hp.x, hp.z) >= 20.0:
		return
	_crack_t -= delta
	if _crack_t <= 0.0:
		_crack_t = randf_range(1.2, 2.6)
		if main.sfx != null:
			main.sfx.play_at("icecrack", hp, -3.0, randf_range(0.85, 1.15))
		# риск провала — только пока герой двигается или рубит; стоящий (в т.ч. с открытым рюкзаком) лишь слышит треск
		var active: bool = st == CUT or float(hero.vel.length()) > 0.3
		if not active:
			if not _warned_crack:
				_warned_crack = true
				main._say("Лёд у лунки потрескивает: не ходите здесь бегом и не рубите рядом")
		elif randf() < 0.05 + 0.1 * clampf((20.0 - thickness_at(hp.x, hp.z)) / 20.0, 0.0, 1.0):
			hero.break_ice()
			_stop("Лёд проломился")

# ---------- сохранение (раздел «fishing») ----------

func to_save() -> Dictionary:
	var SV = preload("res://scripts/save.gd")
	var out: Array = []
	for h: Dictionary in holes:
		out.append({"pos": SV.enc(h["pos"]), "skin": float(h["skin"]), "fish": float(h["fish"])})
	return {"holes": out}

func from_save(d: Dictionary) -> void:
	var SV = preload("res://scripts/save.gd")
	for h: Dictionary in holes:
		_free_hole(h)
	holes.clear()
	for e: Dictionary in d.get("holes", []):
		var h := {"pos": SV.dec(e["pos"]), "skin": float(e.get("skin", 0.0)), "fish": float(e.get("fish", FISH_MAX))}
		holes.append(h)
		_make_hole_node(h)
	while holes.size() > HOLE_MAX:
		_free_hole(holes[0])
		holes.remove_at(0)
