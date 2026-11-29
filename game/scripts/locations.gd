extends Node3D
## Локации: придуманные места, которые делают мир не однообразным.
##
## Места выбираются детерминированно от seed ДО рельефа и леса (plan): в местах-полянах лес
## разрежается через clear_k(), в рощах и на каменном круге растительность подбирается правилами
## accept() (их использует main._scatter_all, поэтому деревья рубятся, а камни держат героя так же,
## как везде). Рукотворные детали заимки и стоянки (брёвна, камни очага, пни, кости) расставляет
## build_props() после леса.
##
## Виды:  homestead  — заброшенная заимка: остатки сруба, пни, хворост, кости;
##        hunter_camp — старая стоянка охотников: кострище из камней, брёвна-сиденья;
##        elk_glade  — лосиная поляна: цветы, высокая трава, стадо зверей;
##        berry_meadow — ягодная поляна: малина, черника, смородина;
##        cedar_grove — кедровая роща: могучие кедры, шишки, лисички;
##        birch_grove — берёзовая роща: белые стволы, ромашки, грибы;
##        juniper_heath — можжевеловая пустошь: заросли можжевельника и круглоплодника;
##        clearcut — старая вырубка: пни, брёвна, иван-чай, малина;
##        mushroom_glade — грибная поляна: лисички, сыроежки, мухоморы.

const KINDS := ["elk_glade", "homestead", "cedar_grove", "hunter_camp", "berry_meadow", "birch_grove", "juniper_heath", "clearcut", "elk_glade", "mushroom_glade", "cedar_grove", "hunter_camp", "clearcut", "mushroom_glade", "juniper_heath"]
const NAMES := {
	"homestead": "Заброшенная заимка",
	"hunter_camp": "Старая стоянка охотников",
	"elk_glade": "Лосиная поляна",
	"berry_meadow": "Ягодная поляна",
	"cedar_grove": "Кедровая роща",
	"birch_grove": "Берёзовая роща",
	"juniper_heath": "Можжевеловая пустошь",
	"clearcut": "Старая вырубка",
	"mushroom_glade": "Грибная поляна",
}
## радиус влияния и радиус расчистки (доля от радиуса): расчищаем лес только на полянах и стоянках
const RADIUS := {"homestead": 26.0, "hunter_camp": 16.0, "elk_glade": 38.0, "berry_meadow": 32.0, "cedar_grove": 30.0, "birch_grove": 30.0, "juniper_heath": 28.0, "clearcut": 24.0, "mushroom_glade": 22.0}
const CLEARS := ["homestead", "hunter_camp", "elk_glade", "berry_meadow", "juniper_heath", "clearcut"]

var main: Node3D
var sites: Array = []        # [{id, name, kind, pos: Vector3, r: float, yaw: float, seen: bool}]
var _near: Dictionary = {}   # kind -> [индексы], чтобы accept() не ходил по всем местам

func plan(m: Node3D) -> void:
	main = m
	sites.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(main.map_seed) * 31 + 90210
	var half: float = float(main.SIZE) * 0.5 - 50.0
	for i in KINDS.size():
		var kind: String = KINDS[i]
		var r: float = RADIUS[kind]
		var found := false
		for attempt in 1500:
			var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
			# первое место — недалеко от старта, чтобы игрок увидел его в первые минуты
			if i == 0:
				var a := rng.randf() * TAU
				var d := rng.randf_range(55.0, 105.0)
				p = Vector2(cos(a), sin(a)) * d
			if _fits(p, r, kind):
				var y: float = main.height(p.x, p.y)
				sites.append({"id": i, "name": NAMES[kind], "kind": kind, "pos": Vector3(p.x, y, p.y), "r": r, "yaw": rng.randf() * TAU, "seen": false})
				found = true
				break
		if not found:
			push_warning("Локация не нашла места: " + kind)
	_near.clear()

func _fits(p: Vector2, r: float, kind: String) -> bool:
	if p.length() < 40.0:
		return false
	for s in sites:
		var sp: Vector3 = s["pos"]
		if Vector2(sp.x, sp.z).distance_to(p) < float(s["r"]) + r + 28.0:
			return false
	# плоско, сухо, вдали от воды: проверяем центр и кольцо на половине радиуса
	for k in 9:
		var q := p
		if k > 0:
			var a := TAU * float(k) / 8.0
			q += Vector2(cos(a), sin(a)) * r * 0.5
		var y: float = main.height(q.x, q.y)
		if y < main.WATER_Y + 1.6 or main.normal_at(q.x, q.y).y < 0.95:
			return false
		if main.lake_k(q.x, q.y) > 0.0 or main.river_dist(q.x, q.y) < 9.0:
			return false
		if main.zone(q.x, q.y) != 0:
			return false
	return true

func _sites_of(kind: String) -> Array:
	if not _near.has(kind):
		var a := []
		for s in sites:
			if s["kind"] == kind:
				a.append(s)
		_near[kind] = a
	return _near[kind]

## Расчистка леса: 1 в центре места-поляны, плавно до 0 к краю.
func clear_k(x: float, z: float) -> float:
	var k := 0.0
	for s in sites:
		if not (s["kind"] in CLEARS):
			continue
		var sp: Vector3 = s["pos"]
		var r: float = s["r"]
		var d2 := (x - sp.x) * (x - sp.x) + (z - sp.z) * (z - sp.z)
		if d2 < r * r:
			k = maxf(k, 1.0 - smoothstep(r * 0.45, r, sqrt(d2)))
	return k

## Близость к месту вида kind: 1 в центре, 0 за радиусом.
func in_site(kind: String, x: float, z: float, inner: float = 0.0, outer: float = 1.0) -> float:
	var best := 0.0
	for s in _sites_of(kind):
		var sp: Vector3 = s["pos"]
		var d := Vector2(x - sp.x, z - sp.z).length() / float(s["r"])
		if d >= inner and d <= outer:
			best = maxf(best, 1.0 - d)
	return best

## Правила размещения для main._accept: kind начинается с "g_".
func accept(kind: String, x: float, z: float, rng: RandomNumberGenerator) -> bool:
	var slope: float = 1.0 - main.normal_at(x, z).y
	if slope > 0.3:
		return false
	match kind:
		"g_cedar":
			return rng.randf() < in_site("cedar_grove", x, z) * 1.1
		"g_cone":
			return rng.randf() < in_site("cedar_grove", x, z) * 0.9
		"g_chanterelle":
			return rng.randf() < in_site("cedar_grove", x, z, 0.0, 0.8) * 0.5
		"g_birch":
			return rng.randf() < in_site("birch_grove", x, z) * 1.1
		"g_birch_flower":
			return rng.randf() < in_site("birch_grove", x, z) * 0.8
		"g_glade_flower":
			return rng.randf() < (in_site("elk_glade", x, z) + in_site("homestead", x, z) * 0.5) * 0.9
		"g_berry":
			return rng.randf() < in_site("berry_meadow", x, z) * 0.9
		"g_stone_juniper":
			return rng.randf() < in_site("juniper_heath", x, z) * 0.8
		"g_clearcut":
			return rng.randf() < in_site("clearcut", x, z) * 0.9
		"g_mush":
			return rng.randf() < in_site("mushroom_glade", x, z) * 0.9
	return false

func site_at(p: Vector3) -> Dictionary:
	for s in sites:
		var sp: Vector3 = s["pos"]
		if Vector2(p.x - sp.x, p.z - sp.z).length() < float(s["r"]) * 0.9:
			return s
	return {}

# ---------------------------------------------------------------------------------------------
# рукотворные детали

var _mm_acc: Dictionary = {}   # kind -> [[Transform3D...] по вариантам]

func _put(kind: String, vi_seed: int, t: Transform3D) -> int:
	var vars: Array = main._variants(kind) if not _mm_acc.has(kind + "#v") else _mm_acc[kind + "#v"]
	_mm_acc[kind + "#v"] = vars
	if vars.is_empty():
		return -1
	var vi: int = vi_seed % vars.size()
	if not _mm_acc.has(kind):
		var arr := []
		for v in vars:
			arr.append([])
		_mm_acc[kind] = arr
	_mm_acc[kind][vi].append(t)
	return vi

func _flush() -> void:
	for kind in _mm_acc.keys():
		if (kind as String).ends_with("#v"):
			continue
		var vars: Array = _mm_acc[kind + "#v"]
		for vi in vars.size():
			var xs: Array = _mm_acc[kind][vi]
			if xs.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = vars[vi][0]
			mm.instance_count = xs.size()
			for i in xs.size():
				mm.set_instance_transform(i, xs[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.visibility_range_end = 95.0
			mmi.visibility_range_end_margin = 14.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mmi)
	_mm_acc.clear()

func _ground(x: float, z: float) -> float:
	return main.height(x, z) - 0.05

## Бревно длиной ~5 м·s вдоль yaw, лежит на земле, с опорой, чтобы на него можно было встать.
func _log(c: Vector3, yaw: float, s: float, lift: float, sit: bool) -> void:
	var ax := Vector3(cos(yaw), 0, -sin(yaw))
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s))
	var h1: float = main.height(c.x + ax.x * 2.5 * s, c.z + ax.z * 2.5 * s)
	var h0: float = main.height(c.x - ax.x * 2.5 * s, c.z - ax.z * 2.5 * s)
	b = Basis(ax.cross(Vector3.UP).normalized(), atan2(h1 - h0, 5.0 * s)) * b
	var by: float = _ground(c.x, c.z) + lift
	_put("log", int(absf(c.x * 7.0 + c.z * 13.0)), Transform3D(b, Vector3(c.x, by, c.z)))
	var o := Vector3(c.x, by, c.z)
	var ax1: Vector3 = b.x
	main._add_solid([1, o - ax1 * 2.3 + b.y * 0.3, o + ax1 * 2.3 + b.y * 0.28, 0.31 * s, 0.0])
	if sit:
		var an := ax1.normalized()
		for t in [-1.2, 1.2]:
			var sx: float = c.x + an.x * t * s
			var sz: float = c.z + an.z * t * s
			main._add_seat(Vector3(sx, main.height(sx, sz) + 0.62 * s + lift, sz), atan2(an.z, -an.x))

func _rock(p: Vector3, s: float, rng: RandomNumberGenerator) -> void:
	var vars: Array = main._variants("rock")
	if vars.is_empty():
		return
	var vi := rng.randi() % vars.size()
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
	var by: float = _ground(p.x, p.z)
	_put("rock", vi, Transform3D(b, Vector3(p.x, by, p.z)))
	var rsc: Vector3 = vars[vi][2]
	var hr: float = (rsc.x + rsc.z) * 0.45 * s
	var ht: float = rsc.y * 0.9 * s
	if ht > 0.12:
		main._add_solid([0, Vector3(p.x, by, p.z), Vector3.ZERO, hr, ht])
	if ht > 0.85:
		main._add_blocker(p.x, p.z, maxf(hr * 0.96 + 0.12, 0.55))

func _stump(p: Vector3, s: float, rng: RandomNumberGenerator) -> void:
	var by: float = _ground(p.x, p.z)
	_put("stump", 0, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, by, p.z)))
	main._add_solid([2, Vector3(p.x, by, p.z), Vector3.ZERO, 0.45 * s, 0.75 * s])
	main._add_seat(Vector3(p.x, main.height(p.x, p.z) + 0.7 * s, p.z), rng.randf() * TAU)

func _deco(kind: String, p: Vector3, s: float, rng: RandomNumberGenerator) -> void:
	_put(kind, rng.randi(), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, _ground(p.x, p.z), p.z)))

func build_props() -> void:
	for s in sites:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(main.map_seed) + int(s["id"]) * 977
		match s["kind"]:
			"homestead":
				_build_homestead(s, rng)
			"hunter_camp":
				_build_camp(s, rng)
			"clearcut":
				# несколько брёвен, оставшихся после рубки
				var cc: Vector3 = s["pos"]
				for k in 4:
					var a := rng.randf() * TAU
					var q := cc + Vector3(cos(a), 0, sin(a)) * rng.randf_range(3.0, 14.0)
					_log(q, rng.randf() * TAU, rng.randf_range(0.8, 1.1), 0.0, k % 2 == 0)
	_flush()

func _build_homestead(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector3 = s["pos"]
	var yaw: float = s["yaw"]
	var fw := Vector3(cos(yaw), 0, -sin(yaw))   # вдоль «длинной» стены
	var sd := Vector3(sin(yaw), 0, cos(yaw))    # поперёк
	var L := 6.4   # длина стен, м
	var W := 5.2
	# остатки сруба: нижние венцы по периметру, местами выпавшие; со стороны входа — проём
	for layer in 3:
		for side in 4:
			var along: Vector3 = fw if side < 2 else sd
			var across: Vector3 = sd if side < 2 else fw
			var half_len := (L if side < 2 else W) * 0.5
			var off := (W if side < 2 else L) * 0.5 * (1.0 if side % 2 == 0 else -1.0)
			var segs := 2
			for k in segs:
				if layer == 2 and rng.randf() < 0.65:
					continue     # верхние венцы почти все осыпались
				if layer == 1 and rng.randf() < 0.25:
					continue
				if side == 0 and k == 1 and layer < 2:
					continue     # проём входа
				var t := (float(k) - 0.5 * (segs - 1)) * half_len
				var p := c + along * t + across * off
				_log(p, yaw + (0.0 if side < 2 else PI * 0.5) + rng.randf_range(-0.05, 0.05), half_len * 0.4 / 1.0 * 0.5 + 0.55, 0.28 * layer + rng.randf_range(0.0, 0.05), false)
	# печь: куча камней
	for k in 7:
		var a := rng.randf() * TAU
		_rock(c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.3, 1.2) - fw * 1.0, rng.randf_range(0.35, 0.65), rng)
	# двор: пни от вырубки, хворост, кости, упавший плетень из сухих стволов
	for k in 5:
		var a := rng.randf() * TAU
		_stump(c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(8.0, 14.0), rng.randf_range(0.8, 1.15), rng)
	for k in 3:
		var a := rng.randf() * TAU
		_deco("brushpile", c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(6.0, 12.0), rng.randf_range(0.9, 1.3), rng)
	for k in 2:
		var a := rng.randf() * TAU
		_deco("bones", c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(4.5, 9.0), rng.randf_range(0.8, 1.1), rng)
	for k in 4:
		var a := TAU * float(k) / 4.0 + rng.randf() * 0.5
		var p := c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(13.0, 16.0)
		_log(p, a + PI * 0.5 + rng.randf_range(-0.3, 0.3), rng.randf_range(0.8, 1.1), 0.0, false)

func _build_camp(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector3 = s["pos"]
	# кострище: кольцо камней, вокруг — три бревна-сиденья
	for k in 9:
		var a := TAU * float(k) / 9.0
		_rock(c + Vector3(cos(a), 0, sin(a)) * 1.05, rng.randf_range(0.34, 0.5), rng)
	for k in 3:
		var a := TAU * float(k) / 3.0 + 0.4
		var p := c + Vector3(cos(a), 0, sin(a)) * 3.1
		_log(p, a + PI * 0.5, rng.randf_range(0.55, 0.7), 0.0, true)
	for k in 2:
		var a := rng.randf() * TAU
		_deco("bones", c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(4.0, 7.0), 1.0, rng)
	_deco("brushpile", c + Vector3(5.5, 0, -3.0), 1.1, rng)
	for k in 2:
		var a := rng.randf() * TAU
		_stump(c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(6.0, 9.0), 1.0, rng)

# ---------------------------------------------------------------------------------------------
# открытие мест: уведомление и отметка на карте исследования

var _check := 0.0
func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	_check -= delta
	if _check > 0.0:
		return
	_check = 0.5
	var hp: Vector3 = main.hero.position
	for s in sites:
		if s["seen"]:
			continue
		var sp: Vector3 = s["pos"]
		if Vector2(hp.x - sp.x, hp.z - sp.z).length() < float(s["r"]) * 0.8:
			s["seen"] = true
			main.msg = "Найдено место: " + String(s["name"])
			main.msg_t = 6.0

func to_save() -> Dictionary:
	var seen := []
	for s in sites:
		if s["seen"]:
			seen.append(int(s["id"]))
	return {"seen": seen}

func from_save(d: Dictionary) -> void:
	var seen: Array = d.get("seen", [])
	for s in sites:
		s["seen"] = int(s["id"]) in seen
