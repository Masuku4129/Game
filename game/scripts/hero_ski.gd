extends RefCounted
## Лыжная походка героя: скользящий шаг (не бег), палки в руках, широкая постановка ног, «ёлочка» в горку,
## присед на спуске, торможение «плугом», наклон тела по уклону, снежная пыль и звук скольжения.
## Герой (hero.gd) держит экземпляр в ski_fx и каждый кадр зовёт update(); пока лыжи надеты и герой идёт
## пешком, базовый клип — Idle (плавно, через AnimationPlayer), а ноги, таз, корпус и руки ведёт модификатор
## скелета SkiMod (после клипа, до инструментов в руке). Вес модификатора on_w плавно растёт и спадает (0,25 с),
## поэтому переходы «пешком ↔ лыжи» без рывка. Лыжные доски на ногах (hero_gear.tick) берут поворот стопы
## из foot_yaw(): в «ёлочке» носки разведены, в «плуге» сведены.
## Режимы (pick): stand — стоит; kick — скользящий шаг по ровному; glide — накат без толчков;
## herring — «ёлочка» в горку; tuck — присед на спуске; brake — плуг при торможении.
## Чистая логика (pick, mix, step_weights, stride_freq, stride_amp, pitch_for) — без сцены, тест tests/ski_anim_test.gd.

const MODES := ["stand", "kick", "glide", "herring", "tuck", "brake"]

## Параметры режимов. stance — полуширина постановки ног (м), amp — размах скольжения стопы,
## drop — присед таза (м), lean — наклон корпуса вперёд (рад), yaw — разворот носков наружу (рад),
## stag — одна нога впереди другой (м), hx/hy/hz — рука относительно груди, hs — размах руки,
## pd — направление палки (вектор вниз-назад).
const P := {
	"stand": {"stance": 0.19, "amp": 0.0, "drop": 0.05, "lean": 0.06, "yaw": 0.04, "stag": 0.0, "hx": 0.30, "hy": -0.28, "hz": 0.28, "hs": 0.0, "pd": Vector3(0.05, -1.0, -0.10), "lift": 0.0},
	"kick": {"stance": 0.17, "amp": 0.28, "drop": 0.10, "lean": 0.24, "yaw": 0.06, "stag": 0.0, "hx": 0.30, "hy": -0.26, "hz": 0.26, "hs": 0.30, "pd": Vector3(0.08, -1.0, -0.55), "lift": 0.02},
	"glide": {"stance": 0.19, "amp": 0.03, "drop": 0.12, "lean": 0.28, "yaw": 0.03, "stag": 0.10, "hx": 0.26, "hy": -0.34, "hz": 0.40, "hs": 0.0, "pd": Vector3(0.05, -1.0, -0.90), "lift": 0.0},
	"herring": {"stance": 0.31, "amp": 0.10, "drop": 0.09, "lean": 0.30, "yaw": 0.50, "stag": 0.0, "hx": 0.42, "hy": -0.20, "hz": 0.46, "hs": 0.14, "pd": Vector3(0.30, -1.0, 0.15), "lift": 0.07},
	"tuck": {"stance": 0.20, "amp": 0.0, "drop": 0.30, "lean": 0.78, "yaw": 0.0, "stag": 0.07, "hx": 0.16, "hy": -0.22, "hz": 0.46, "hs": 0.0, "pd": Vector3(0.02, -0.25, -1.0), "lift": 0.0},
	"brake": {"stance": 0.30, "amp": 0.0, "drop": 0.17, "lean": 0.04, "yaw": -0.30, "stag": 0.0, "hx": 0.50, "hy": -0.22, "hz": 0.30, "hs": 0.0, "pd": Vector3(0.60, -1.0, 0.10), "lift": 0.0},
}

const FOOT_Y := 0.0865          # высота сустава стопы в позе покоя: подошва на земле, доска лежит на снегу (м модели)
const BLEND_RATE := 6.0         # скорость перетекания весов режимов, 1/с
const ON_RATE := 4.0            # вес модификатора: 0,25 с
const HOLD := 0.3               # режим держится не меньше (с): без мигания на порогах
const POLE_LEN := 1.3

# ---------- чистая логика ----------

## Режим по скорости тела spd (м/с), уклону вперёд incline (>0 — в горку), нажатию джойстика input (0..1);
## prev — прежний режим (гистерезис порогов).
static func pick(spd: float, incline: float, input: float, prev: String) -> String:
	var pushing := input > 0.12
	if not pushing:
		var steep := incline < -0.12
		if spd > 2.5 or (steep and spd > 1.2):
			return "brake"
		if spd > 0.4:
			return "glide"
		return "stand"
	var up_on := 0.22
	var up_off := 0.12
	if prev == "herring":
		up_on = up_off
	if incline > up_on:
		return "herring"
	var dn_on := -0.20
	var dn_spd := 2.4
	if prev == "tuck":
		dn_on = -0.10
		dn_spd = 1.6
	if incline < dn_on and spd > dn_spd:
		return "tuck"
	if spd < 0.08:
		return "stand"
	return "kick"

## Частота шага (циклов двух ног в секунду) по скорости.
static func stride_freq(spd: float) -> float:
	return clampf(0.55 + 0.22 * spd, 0.55, 1.3)

## Размах скольжения стопы вперёд-назад (м) по скорости: короче медленно, длиннее быстро.
static func stride_amp(spd: float) -> float:
	return clampf(0.14 + 0.04 * spd, 0.14, 0.30)

## Наклон модели по уклону: положительный — нос вниз (под горку), отрицательный — вверх.
static func pitch_for(incline: float) -> float:
	return clampf(-atan(incline), -0.55, 0.55)

## Веса режимов: каждый тянется к цели со скоростью BLEND_RATE, сумма остаётся 1.
static func step_weights(w: Dictionary, target: String, dt: float) -> void:
	var k := minf(1.0, BLEND_RATE * dt)
	var sum := 0.0
	for m: String in MODES:
		var goal := 1.0 if m == target else 0.0
		w[m] = lerpf(float(w.get(m, 0.0)), goal, k)
		sum += float(w[m])
	if sum > 0.0001:
		for m: String in MODES:
			w[m] = float(w[m]) / sum

static func new_weights() -> Dictionary:
	var w := {}
	for m: String in MODES:
		w[m] = 1.0 if m == "stand" else 0.0
	return w

static func mix(w: Dictionary, key: String) -> float:
	var s := 0.0
	for m: String in MODES:
		s += float(w[m]) * float((P[m] as Dictionary)[key])
	return s

static func mix_v(w: Dictionary, key: String) -> Vector3:
	var s := Vector3.ZERO
	for m: String in MODES:
		s += float(w[m]) * ((P[m] as Dictionary)[key] as Vector3)
	return s

## Уклон вперёд по нормали земли и курсу: >0 — в горку (как в hero.gd).
static func incline_of(n: Vector3, yaw: float) -> float:
	var down := Vector3(n.x, 0.0, n.z)
	var slope := down.length() / maxf(n.y, 0.01)
	if down.length() < 0.001:
		return 0.0
	down = down.normalized()
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	return clampf(-fwd.dot(down) * slope, -0.9, 0.9)

# ---------- состояние ----------

var hero: Node3D
var sk: Skeleton3D
var mode := "stand"
var w := new_weights()
var active := false          # лыжная анимация ведёт героя в этом кадре
var on_w := 0.0              # вес модификатора 0..1
var pitch := 0.0             # наклон модели по уклону (рад)
var roll := 0.0              # крен в повороте
var phase := 0.0             # фаза шага, рад
var incline := 0.0
var spd := 0.0
var _hold := 0.0
var _yaw := 0.0
var _have_yaw := false
var _bones := {}
var _mod: SkeletonModifier3D
var _poles: Array = []       # [левая, правая] палки (в пространстве скелета)
var _fx: CPUParticles3D
var _snd_t := 0.0
var _n_t := 0.0
var _is_off := true
var _n := Vector3.UP
var _kick_n := 0
var _pole_n := 0
var _foot := {}              # кость стопы → полуширина (для foot_yaw)

class SkiMod extends SkeletonModifier3D:
	var fx
	func _process_modification() -> void:
		if fx != null:
			fx.modify(get_skeleton())

func setup(h: Node3D, skel: Skeleton3D) -> void:
	hero = h
	sk = skel
	for bn in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "clavicle_r", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]:
		_bones[bn] = sk.find_bone(bn)
	_mod = SkiMod.new()
	_mod.fx = self
	sk.add_child(_mod)
	for i in 2:
		var p := _make_pole()
		p.name = "SkiPoleL" if i == 0 else "SkiPoleR"
		p.visible = false
		sk.add_child(p)
		_poles.append(p)
	_fx = _make_dust()
	hero.add_child(_fx)

## Палка: бамбуковое древко, ручка с темляком, кольцо-«лапка» у острия. Начало — в руке, острие вниз (−Y).
func _make_pole() -> Node3D:
	var n := Node3D.new()
	n.name = "SkiPole"
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.011
	cm.bottom_radius = 0.008
	cm.height = POLE_LEN
	cm.radial_segments = 6
	cm.rings = 1
	shaft.mesh = cm
	shaft.position = Vector3(0, -POLE_LEN * 0.5 + 0.1, 0)
	shaft.material_override = _mat(Color(0.74, 0.6, 0.36))
	n.add_child(shaft)
	var grip := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.019
	gm.bottom_radius = 0.019
	gm.height = 0.14
	gm.radial_segments = 6
	gm.rings = 1
	grip.mesh = gm
	grip.position = Vector3(0, 0.0, 0)
	grip.material_override = _mat(Color(0.27, 0.17, 0.1))
	n.add_child(grip)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.045
	tm.outer_radius = 0.06
	tm.rings = 10
	tm.ring_segments = 4
	ring.mesh = tm
	ring.position = Vector3(0, -POLE_LEN + 0.2, 0)
	ring.scale = Vector3(1, 0.5, 1)
	ring.material_override = _mat(Color(0.3, 0.2, 0.12))
	n.add_child(ring)
	return n

static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m

## Снежная пыль из-под лыж: мелкие белые комки, летят назад и вверх.
func _make_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "SkiDust"
	p.amount = 36
	p.lifetime = 0.8
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3(0, 1, -1)
	p.spread = 38.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.8
	p.gravity = Vector3(0, -3.2, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.28
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 5
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.97, 1.0, 0.9)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.material = m
	p.mesh = sm
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.85))
	g.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = g
	return p

## Поворот стопы доски (рад) вокруг вертикали: левая — наружу плюс, правая — минус. Для hero_gear.tick().
func foot_yaw(bone: String) -> float:
	if on_w < 0.01:
		return 0.0
	var side := 1.0 if bone.ends_with("_l") else -1.0
	return side * mix(w, "yaw") * on_w

## Пыль и звук идут от этой скорости (м/с).
const DUST_MIN := 1.1

func _wants_active() -> bool:
	var h = hero
	if h == null or not h.on_skis():
		return false
	if h.state != "walk" or h.on_raft or float(h.swimb) > 0.4 or h.crouch:
		return false
	if h.airborne and float(h.vy) < -2.5:
		return false
	var tl = h.tools
	if tl != null and tl.anim_override():
		return false
	return true

## Каждый кадр из hero._animate_model: веса режимов, наклон, пыль, звук, палки. v — скорость тела (м/с).
func update(delta: float, v: float) -> void:
	active = _wants_active()
	spd = v
	var tgt := 1.0 if active else 0.0
	on_w = move_toward(on_w, tgt, ON_RATE * delta)
	if on_w <= 0.0 and not active:
		if not _is_off:
			_is_off = true
			_idle_off()
		return
	_is_off = false
	var yaw: float = hero.body.rotation.y
	# нормаль земли — 10 раз в секунду (4 выборки высоты): дешевле, чем каждый кадр, а наклон всё равно сглажен
	_n_t -= delta
	if _n_t <= 0.0:
		_n_t = 0.1
		_n = hero.main.ground_normal(hero.position.x, hero.position.z)
	var inc_goal := incline_of(_n, yaw)
	incline = lerpf(incline, inc_goal, minf(1.0, 5.0 * delta))
	var input: float = hero.move_vec.length()
	_hold = maxf(0.0, _hold - delta)
	var want := pick(v, incline, input, mode)
	if want != mode and _hold <= 0.0:
		mode = want
		_hold = HOLD
	step_weights(w, mode, delta)
	# наклон модели по склону (доски лежат на снегу) и крен в повороте
	if active:
		pitch = lerpf(pitch, pitch_for(incline), minf(1.0, 5.0 * delta))
	else:
		pitch = move_toward(pitch, 0.0, 2.2 * delta)   # лыжи сняты/сели: наклон уходит за те же 0,25 с, что и вес позы
	if not _have_yaw:
		_yaw = yaw
		_have_yaw = true
	var yr := wrapf(yaw - _yaw, -PI, PI) / maxf(delta, 0.001)
	_yaw = yaw
	roll = lerpf(roll, clampf(yr * 0.02, -0.12, 0.12) * clampf(v / 3.0, 0.0, 1.0), minf(1.0, 6.0 * delta))
	# фаза шага: частота растёт со скоростью; в накате и приседе почти стоит
	var rate := mix(w, "amp") / 0.28 * stride_freq(v) + 0.1
	var prev := phase
	phase = fposmod(phase + TAU * rate * delta * (1.0 if active else 0.0), TAU * 1000.0)
	_poles_show()
	_fx_tick(delta, v)
	_sound_tick(delta, v, prev)

func _idle_off() -> void:
	pitch = 0.0
	roll = 0.0
	w = new_weights()
	mode = "stand"
	for p: Node3D in _poles:
		p.visible = false
	if _fx != null:
		_fx.emitting = false

func _poles_show() -> void:
	var tl = hero.tools
	var show := on_w > 0.5 and active and (tl == null or String(tl.held) == "")
	for p: Node3D in _poles:
		p.visible = show

func _fx_tick(_delta: float, v: float) -> void:
	if _fx == null:
		return
	var cover: float = hero.ski_cover()
	var yaw: float = hero.body.rotation.y
	var back := Vector3(-sin(yaw), 0.0, -cos(yaw))
	_fx.global_position = hero.global_position + back * 0.3 + Vector3(0, 0.08, 0)
	_fx.direction = (back * 1.0 + Vector3(0, 0.9, 0)).normalized()
	var braking: float = float(w["brake"])
	var go: bool = active and cover > 0.25 and (v > DUST_MIN or braking > 0.5 and v > 0.8)
	_fx.emitting = go
	if go:
		var k := clampf(v / 6.0, 0.0, 1.0)
		_fx.initial_velocity_max = 1.4 + 2.6 * k + 1.8 * braking
		_fx.initial_velocity_min = 0.5 + 0.8 * k
		_fx.spread = 34.0 + 40.0 * braking
		_fx.emission_sphere_radius = 0.22 + 0.3 * braking

## Звук скольжения: свист при каждом толчке, шорох доски на ходу, скрежет при торможении, щелчок палки.
func _sound_tick(delta: float, v: float, prev_phase: float) -> void:
	var m = hero.main
	if m == null or m.sfx == null or not active:
		return
	var at: Vector3 = hero.position + Vector3(0, 0.15, 0)
	var cover: float = hero.ski_cover()
	_snd_t = maxf(0.0, _snd_t - delta)
	var k_now := int(floor(phase / PI))
	var k_prev := int(floor(prev_phase / PI))
	if k_now != k_prev and (float(w["kick"]) > 0.5 or float(w["herring"]) > 0.5) and v > 0.3:
		m.sfx.play_at("whoosh", at + Vector3(0, 0.3, 0), -22.0 + 4.0 * cover, randf_range(0.5, 0.62))
	var p_now := int(floor((phase + PI * 0.5) / PI))
	var p_prev := int(floor((prev_phase + PI * 0.5) / PI))
	if p_now != p_prev and (float(w["kick"]) > 0.5 or float(w["herring"]) > 0.5) and v > 0.3:
		m.sfx.play_at("thunk", at + Vector3(0, 0, 0.3), -27.0, randf_range(2.1, 2.5))
	if _snd_t <= 0.0:
		if float(w["brake"]) > 0.5 and v > 0.8:
			_snd_t = 0.32
			m.sfx.play_at("cut", at, -14.0 + 3.0 * cover, randf_range(0.8, 0.95))
		elif v > 2.2 and (float(w["glide"]) > 0.5 or float(w["tuck"]) > 0.5):
			_snd_t = 0.55
			m.sfx.play_at("cut", at, -26.0 + 4.0 * cover, randf_range(1.3, 1.6) + clampf(v * 0.03, 0.0, 0.25))

# ---------- модификатор скелета ----------

static func rot_g(skel: Skeleton3D, b: int, q: Quaternion) -> void:
	var par := skel.get_bone_parent(b)
	var gq := skel.get_bone_global_pose(par).basis.get_rotation_quaternion()
	var lp := skel.get_bone_pose_rotation(b)
	skel.set_bone_pose_rotation(b, (gq.inverse() * (q * (gq * lp))).normalized())

## Двухзвенная ИК (нога или рука): конец цепи в target, сгиб в сторону pole; доля wt.
static func ik2(skel: Skeleton3D, bu: int, bl: int, be: int, target: Vector3, pole: Vector3, wt: float) -> void:
	if wt <= 0.001:
		return
	var gp := skel.get_bone_global_pose(skel.get_bone_parent(bu))
	var lu := skel.get_bone_pose(bu)
	var ll := skel.get_bone_pose(bl)
	var le := skel.get_bone_pose(be)
	var gu := gp * lu
	var gl := gu * ll
	var ge := gl * le
	var s := gu.origin
	var e := gl.origin
	var h := ge.origin
	var a := s.distance_to(e)
	var b := e.distance_to(h)
	var tv := target - s
	var c := clampf(tv.length(), absf(a - b) + 0.02, (a + b) * 0.995)
	var d := tv.normalized()
	var x := (a * a - b * b + c * c) / (2.0 * c)
	var hh := sqrt(maxf(a * a - x * x, 0.0))
	var pv := pole - s
	var perp := pv - d * pv.dot(d)
	if perp.length() < 0.0001:
		perp = Vector3(0, 0, 1)
	perp = perp.normalized()
	var e2 := s + d * x + perp * hh
	var t2 := s + d * c
	var q1 := Quaternion((e - s).normalized(), (e2 - s).normalized())
	var gu2 := Transform3D(Basis(q1) * gu.basis, s)
	var gl2 := gu2 * ll
	var wc := (gl2 * le).origin
	var q2 := Quaternion((wc - gl2.origin).normalized(), (t2 - gl2.origin).normalized())
	var gl3 := Transform3D(Basis(q2) * gl2.basis, gl2.origin)
	var nu := (gp.basis.inverse() * gu2.basis).get_rotation_quaternion()
	var nl := (gu2.basis.inverse() * gl3.basis).get_rotation_quaternion()
	skel.set_bone_pose_rotation(bu, lu.basis.get_rotation_quaternion().slerp(nu, wt))
	skel.set_bone_pose_rotation(bl, ll.basis.get_rotation_quaternion().slerp(nl, wt))

## Для тестов: после модификатора запоминать позиции костей (скелет сам откатывает позу после модификаторов).
var capture := false
var snap := {}

func modify(skel: Skeleton3D) -> void:
	if on_w < 0.01 or _bones.is_empty():
		return
	var wt := smoothstep(0.0, 1.0, on_w)
	var B := _bones
	var drop := mix(w, "drop")
	var lean_m := mix(w, "lean")
	# корпус: наклон вперёд минус часть уклона (тело держится ближе к вертикали, доски лежат на склоне)
	var lean := lean_m - pitch * 0.55
	var tuck := float(w["tuck"])
	# --- таз: присед и сдвиг назад при наклоне ---
	var pb: int = B["pelvis"]
	var par := skel.get_bone_parent(pb)
	var pbasis := skel.get_bone_global_pose(par).basis
	var dv := Vector3(0, -drop * wt, -0.10 * tuck * wt - 0.03 * lean_m * wt)
	skel.set_bone_pose_position(pb, skel.get_bone_pose_position(pb) + pbasis.inverse() * dv)
	# --- спина ---
	var lq := lean * wt
	rot_g(skel, B["spine_01"], Quaternion(Vector3.RIGHT, lq * 0.35))
	rot_g(skel, B["spine_02"], Quaternion(Vector3.RIGHT, lq * 0.33))
	rot_g(skel, B["spine_03"], Quaternion(Vector3.RIGHT, lq * 0.32))
	rot_g(skel, B["Head"], Quaternion(Vector3.RIGHT, -clampf(lq * 0.75, -0.4, 0.7)))
	# --- ноги: стопы скользят по снегу, ИК ---
	var stance := mix(w, "stance")
	var amp := mix(w, "amp") * clampf(stride_amp(spd) / 0.28, 0.5, 1.07)
	var stag := mix(w, "stag")
	var lift := mix(w, "lift")
	var yawm := mix(w, "yaw")
	var kk := float(w["kick"])
	var hk := float(w["herring"])
	var alt := kk + hk
	var s_ph := sin(phase)
	for side in [1.0, -1.0]:
		var sg: float = side
		var sn := "l" if sg > 0.0 else "r"
		var ph_s := s_ph * (1.0 if sg > 0.0 else -1.0)      # нога в противофазе
		var dz := amp * ph_s + stag * sg * (1.0 - alt)
		var lf := lift * maxf(0.0, cos(phase) * (1.0 if sg > 0.0 else -1.0)) * clampf(alt, 0.0, 1.0)
		# в «ёлочке» нога шагает наружу-вперёд, в «плуге» стопа остаётся на месте
		var tx := sg * (stance + 0.03 * hk * maxf(0.0, ph_s))
		var tgt := Vector3(tx, FOOT_Y + lf, dz)
		var bu: int = B["thigh_" + sn]
		var bl: int = B["calf_" + sn]
		var bf: int = B["foot_" + sn]
		var knee_pole := tgt + Vector3(sg * (0.05 + 0.1 * hk), 0.6, 1.0)
		ik2(skel, bu, bl, bf, tgt, knee_pole, wt)
		# стопа лежит ровно (поза покоя стоит подошвой на земле) и повёрнута носком наружу (yaw)
		var gcalf := skel.get_bone_global_pose(bl).basis
		var flat := Basis(Vector3.UP, sg * yawm) * skel.get_bone_global_rest(bf).basis
		var want := (gcalf.inverse() * flat).get_rotation_quaternion()
		skel.set_bone_pose_rotation(bf, skel.get_bone_pose_rotation(bf).slerp(want, wt))
	# --- руки и палки ---
	_arms(skel, wt, lq)
	if capture:
		for bn: String in ["pelvis", "foot_l", "foot_r", "hand_l", "hand_r", "Head", "spine_03"]:
			snap[bn] = skel.get_bone_global_pose(B[bn]).origin

func _arms(skel: Skeleton3D, wt: float, lq: float) -> void:
	var B := _bones
	var tl = hero.tools
	var free: bool = tl == null or String(tl.held) == ""
	var chest := skel.get_bone_global_pose(B["spine_03"]).origin
	var lean_b := Basis(Vector3.RIGHT, lq * 0.3)
	var hx := mix(w, "hx")
	var hy := mix(w, "hy")
	var hz := mix(w, "hz")
	var hs := mix(w, "hs")
	var pd := mix_v(w, "pd")
	var s_ph := sin(phase)
	var kick_k := float(w["kick"]) + float(w["herring"])
	for side in [1.0, -1.0]:
		var sg: float = side
		var sn := "l" if sg > 0.0 else "r"
		var sw := -s_ph * sg                     # рука вперёд, когда противоположная нога впереди
		var off := Vector3(sg * hx, hy, hz + hs * sw)
		var target := chest + lean_b * off
		var shoulder := skel.get_bone_global_pose(B["upperarm_" + sn]).origin
		var pole := shoulder + Vector3(sg * 0.5, -0.3, -0.45)
		var aw := wt if free else 0.0
		ik2(skel, B["upperarm_" + sn], B["lowerarm_" + sn], B["hand_" + sn], target, pole, aw)
		var pnode: Node3D = _poles[0 if sg > 0.0 else 1]
		var hand := skel.get_bone_global_pose(B["hand_" + sn]).origin
		var dir := Vector3(pd.x * sg, pd.y, pd.z)
		# в шаге палка уходит назад у махнувшей назад руки и ставится вперёд у выброшенной
		dir.z += -0.45 * (1.0 - sw) * kick_k + 0.2 * sw * kick_k
		dir = dir.normalized()
		var q := Quaternion(Vector3.DOWN, dir)
		pnode.transform = Transform3D(Basis(q), hand + Vector3(0, 0.02, 0.02))
