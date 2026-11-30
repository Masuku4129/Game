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
var vrel := Vector2.ZERO      # скорость относительно воды (на плоту)
var boarded := false
var speed01 := 0.0
var disp := Node3D.new()
var _logs := Node3D.new()
var _pole := Node3D.new()
var _foam := MeshInstance3D.new()
var _foam_mat := ShaderMaterial.new()
var _t := 0.0
var _push_t := 0.0
var _vdir_s := Vector2(0.0, 1.0)   # сглаженное направление хода в осях корпуса (кильватер)
var _bump_t := 0.0
var _hint_pole := false
var _spot := Vector3.INF      # найденное для спуска место (кэш action_label)
var _spot_t := 0.0
var moored := false           # привязан к колышку на берегу: течение не сносит, пока на плоту никого нет
var _peg := Vector3.INF       # колышек на берегу (мир)
var _boarding := false        # герой «шагает» на борт (hop_to), плот держится
var _push_board := 0.0
var _self_chk := false        # ok_at проверяет сам плот: его собственный корпус не препятствие
var _rope := MeshInstance3D.new()
var _peg_mi := MeshInstance3D.new()
const MOOR_DIST := 4.0        # привязывается, если берег ближе (от середины плота; от борта ~3 м)
const DRIFT_K := 0.3          # брошенный непривязанный плот дрейфует со скоростью течения x DRIFT_K
const POLE_HOLD := 0.3        # шест упёрт в дно, ввода нет: течение действует на 30%
const HAND_THRUST := 1.3      # тяга руками без шеста
const POLE_THRUST := 2.1      # тяга шестом

const FOAM_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix;
// Один плоский меш под плотом (локальные оси корпуса): мягкая пена у бортов, медленные круги от корпуса,
// V-образный кильватер за ходом и круги от шеста. Все края — гауссианы и сглаженный спад к границе меша.
uniform float amt = 0.4;       // общая сила (растёт со скоростью)
uniform float night = 0.0;     // 1 - день: ночью пена тусклая (unshaded не должна светиться белой рамкой)
uniform float spd = 0.0;       // скорость 0..1
uniform float push = 0.0;      // гребок шестом 0..1
uniform float pole_ph = 0.0;   // фаза гребков 0..1
uniform vec2 vdir = vec2(0.0, 1.0);   // направление хода в осях корпуса (x вправо, y вперёд)
varying vec2 lp;

void vertex() {
	lp = VERTEX.xz;
}

float sd_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float g(float x, float w) {
	return exp(-x * x / (w * w));
}

void fragment() {
	vec2 p = lp;
	float d = sd_box(p, vec2(0.95, 1.25), 0.3);
	float n1 = 0.5 + 0.5 * sin(p.x * 3.3 + TIME * 0.9 + sin(p.y * 2.4 + TIME * 0.7) * 1.6);
	float n2 = 0.5 + 0.5 * sin(p.y * 4.1 - TIME * 1.3 + sin(p.x * 3.7 - TIME * 0.5) * 1.4);
	float nn = 0.35 + 0.65 * n1 * (0.6 + 0.4 * n2);
	// ватерлиния: широкая мягкая подсветка воды у бортов + узкая рваная пена (без чёткой рамки вокруг корпуса)
	float breath = 0.85 + 0.15 * sin(TIME * 1.4);
	float wide = g(max(d, 0.0), 0.34 * breath) * smoothstep(-0.2, 0.0, d);
	float lap = smoothstep(0.38, 0.85, nn + 0.25 * sin(p.x * 7.0 + p.y * 5.0 + TIME * 1.7));
	float narrow = g(max(d, 0.0), 0.10 * breath) * smoothstep(-0.1, 0.02, d) * lap;
	float a = wide * 0.16 + narrow * 0.4;
	// расходящиеся от корпуса круги (три, со сдвигом по фазе)
	float dr = sd_box(p, vec2(0.7, 1.0), 0.65);   // круглее корпуса: круги не повторяют углы
	float ang = atan(p.y, p.x);
	float rings = 0.0;
	for (int k = 0; k < 3; k++) {
		float ph = fract(TIME * 0.2 + float(k) * 0.3333);
		float rr = 0.25 + ph * 1.3;
		float brk = 0.3 + 0.7 * smoothstep(0.1, 0.9, 0.5 + 0.5 * sin(ang * 3.0 + float(k) * 2.1 + TIME * 0.5 + sin(ang * 5.0 - TIME * 0.4) * 1.2));
		rings += g(dr - rr, 0.06 + 0.05 * ph) * pow(1.0 - ph, 1.8) * smoothstep(0.0, 0.1, ph) * brk;
	}
	a = max(a, rings * 0.3);
	// кильватер: V-образные усы от носа и пенная полоса за кормой
	vec2 bk = -normalize(vdir);
	vec2 sd = vec2(-bk.y, bk.x);
	vec2 rel = p + bk * 1.15;
	float w = dot(rel, bk);
	float l = dot(rel, sd);
	float arm_c = 0.36 * w + 0.15;
	float da = abs(abs(l) - arm_c);
	float arms = g(da, 0.09 + 0.05 * w) * smoothstep(0.0, 0.5, w) * exp(-w * 0.42);
	arms *= 0.55 + 0.45 * sin(w * 9.0 - TIME * 2.6 + sign(l) * 1.3);
	float tur = smoothstep(1.3, 0.1, abs(l)) * smoothstep(1.6, 2.4, w) * exp(-(w - 2.0) * 0.55);
	tur *= 0.5 + 0.5 * n2;
	float wake = max(arms * 0.75, tur * 0.7) * smoothstep(0.05, 0.4, spd);
	a = max(a * amt * 1.3, wake * (0.45 + 0.55 * spd));
	// круги от шеста у борта: расходятся, пока идёт гребок
	vec2 pp = vec2(1.2, -0.3);
	float rd = length(p - pp);
	float pr = 0.0;
	for (int k = 0; k < 2; k++) {
		float ph = fract(pole_ph + float(k) * 0.5);
		pr += g(rd - ph * 0.9, 0.06 + 0.04 * ph) * pow(1.0 - ph, 1.4) * smoothstep(0.0, 0.1, ph);
	}
	a = max(a, pr * push * 0.55);
	// спад к границе меша — без видимых краёв квадрата
	float fade = smoothstep(4.0, 2.6, length(p));
	float nk = 1.0 - night * 0.85;
	ALBEDO = mix(vec3(0.8, 0.9, 0.95), vec3(0.95, 0.98, 1.0), a) * nk;
	ALPHA = clamp(a, 0.0, 0.42) * fade * (1.0 - night * 0.55);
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

## Столкновение плота с дном/берегом — круг радиуса HULL_R (а не повёрнутый прямоугольник): курс корпуса
## (чисто визуальный) не влияет на проходимость, поэтому разворот не сажает плот на мель, а берег скользит вдоль нормали.
const HULL_R := 1.2
const HULL_N := 12
var _slide_sign := 1.0
var _slide_side := 1.0
var _slide_lock := 0.0
var _pcache := {}        # недавние пробы (точка → результат): следующий кадр берёт запас у только что проверенной точки
var _pcache_age := 0.0
var _ring: Array = []   # единичные направления проб по кругу

func _ring_init() -> void:
	if _ring.is_empty():
		for k in HULL_N:
			var a := TAU * float(k) / float(HULL_N)
			_ring.append(Vector2(cos(a), sin(a)))

## Запас под днищем в центре и по кругу: (margin, nx, nz); n — единичная нормаль «от мели» (0, если мели нет).
func _probe(p: Vector2) -> Vector3:
	if _pcache.has(p):
		return _pcache[p]
	var r := _probe_raw(p)
	if _pcache.size() > 40:
		_pcache.clear()
	_pcache[p] = r
	return r

func _probe_raw(p: Vector2) -> Vector3:
	_ring_init()
	_self_chk = true
	var m := depth_at(p.x, p.y) - MIN_DEPTH
	var bp0: float = main.block_pen(p.x, p.y, 0.25)
	if bp0 > 0.0:
		m = minf(m, -bp0)
	if m > 2.2 and bp0 <= 0.0:
		_self_chk = false
		return Vector3(m, 0.0, 0.0)   # глубоко в середине реки: берега рядом нет — кольцо проб не нужно (дёшево)
	var n := Vector2.ZERO
	for u: Vector2 in _ring:
		var q := p + u * HULL_R
		var mm := depth_at(q.x, q.y) - MIN_DEPTH
		var bpq: float = main.block_pen(q.x, q.y, 0.25)
		if bpq > 0.0:
			mm = minf(mm, -bpq)
		if mm < 0.15:
			n -= u * (0.15 - mm)
		m = minf(m, mm)
	_self_chk = false
	var nl := n.length()
	if nl > 0.0001:
		n /= nl
	return Vector3(m, n.x, n.y)

## Нормаль «от мели» как градиент запаса (конечные разности): плавная, не привязана к 12 пробам по кругу.
func _grad_n(p: Vector2, m0: float, fallback: Vector2) -> Vector2:
	var e := 0.12
	var g := Vector2(_probe(p + Vector2(e, 0.0)).x - _probe(p - Vector2(e, 0.0)).x, _probe(p + Vector2(0.0, e)).x - _probe(p - Vector2(0.0, e)).x)
	if g.length() < 0.004:
		return fallback
	return g.normalized()

func ok_at(p: Vector2, _yw: float = 0.0) -> bool:
	return _probe(p).x >= 0.0

## Запас под днищем (минимум по кругу; блокер — сильный минус). Курс не важен.
func margin_at(p: Vector2, _yw: float = 0.0) -> float:
	return _probe(p).x

## Твёрдое тело пустого плота (повёрнутый прямоугольник HALF): (dx, dz — куда выталкивать, глубина) для точки
## с радиусом ходока rad; z = 0 — свободно. Пока герой на плоту, плот не препятствие.
func pen(x: float, z: float, rad: float) -> Vector3:
	if not has or boarded or _boarding or _self_chk:
		return Vector3.ZERO
	var dx := x - pos.x
	var dz := z - pos.z
	if absf(dx) > 3.0 or absf(dz) > 3.0:
		return Vector3.ZERO
	var f := Vector2(sin(yaw), cos(yaw))
	var rt := Vector2(f.y, -f.x)
	var u := dx * rt.x + dz * rt.y
	var v := dx * f.x + dz * f.y
	var qx := absf(u) - HALF.x
	var qz := absf(v) - HALF.y
	var ox := maxf(qx, 0.0)
	var oz := maxf(qz, 0.0)
	var dist := sqrt(ox * ox + oz * oz)
	var out_l := Vector2.ZERO
	if dist > 0.0:
		out_l = Vector2(ox * signf(u), oz * signf(v)) / dist
	else:
		dist = maxf(qx, qz)
		out_l = Vector2(signf(u) if u != 0.0 else 1.0, 0.0) if qx > qz else Vector2(0.0, signf(v) if v != 0.0 else 1.0)
	if dist >= rad:
		return Vector3.ZERO
	var w := rt * out_l.x + f * out_l.y
	return Vector3(w.x, w.y, rad - dist)

## Расстояние от точки (в плоскости) до борта плота; < 0 — внутри.
func edge_dist(x: float, z: float) -> float:
	var dx := x - pos.x
	var dz := z - pos.z
	var f := Vector2(sin(yaw), cos(yaw))
	var rt := Vector2(f.y, -f.x)
	var qx := absf(dx * rt.x + dz * rt.y) - HALF.x
	var qz := absf(dx * f.x + dz * f.y) - HALF.y
	var ox := maxf(qx, 0.0)
	var oz := maxf(qz, 0.0)
	return sqrt(ox * ox + oz * oz) + minf(maxf(qx, qz), 0.0)

## Ближайшая сухая точка берега от p в пределах maxd (Vector3.INF — нет).
func shore_point(p: Vector2, maxd: float) -> Vector3:
	var d := 0.5
	while d <= maxd:
		var best := Vector3.INF
		var bs := 1e9
		for k in 24:
			var a := TAU * k / 24.0
			var q := p + Vector2(cos(a), sin(a)) * d
			var gh: float = main.ground_at(q.x, q.y)
			if gh > main.water_level(q.x, q.y) + 0.1 and not main.blocked(q.x, q.y, 0.2):
				var sc := absf(angle_difference(a, atan2(-cos(yaw), sin(yaw))))
				if sc < bs:
					bs = sc
					best = Vector3(q.x, gh, q.y)
		if best != Vector3.INF:
			return best
		d += 0.5
	return Vector3.INF

## Привязать к берегу, если он ближе MOOR_DIST. Возвращает true при успехе.
func try_moor() -> bool:
	var sp := shore_point(Vector2(pos.x, pos.z), MOOR_DIST)
	if sp == Vector3.INF:
		moored = false
		_peg = Vector3.INF
		return false
	moored = true
	_peg = sp
	vel = Vector2.ZERO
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
	return edge_dist(hp.x, hp.z) < 1.8

func action_label() -> String:
	var hero = main.hero
	if _boarding or hero.hopping():
		return ""
	if hero.state != "walk" and not hero.on_raft:
		return ""
	if hero.on_raft:
		return "Сойти с плота"
	if has and _near_hero():
		return "Забрать плот" if bool(hero.crouch) and not _boarding else "Взойти на плот"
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
	elif lbl == "Забрать плот":
		pick_up()

## Забрать плот в короб (присев у борта): плот исчезает из мира, предмет «плот» возвращается в инвентарь
## (и в обычном, и в творческом режиме — плот один, как реальный объект).
func pick_up() -> void:
	if not has or boarded or _boarding:
		return
	if not main.inventory.add_item("raft", 1):
		main._say("В коробе нет места для плота")
		return
	has = false
	moored = false
	_peg = Vector3.INF
	vel = Vector2.ZERO
	disp.visible = false
	if main.hero.tools != null:
		main.hero.tools.sync()
	main._say("Плот забран в короб")
	if main.sfx != null:
		main.sfx.play_at("splash", pos, -6.0, 1.1)

func launch() -> void:
	var sp := find_spot()
	if sp == Vector3.INF:
		main._say("Здесь плот не спустить: нужна вода глубже колена")
		return
	# плот становится объектом мира и уходит из инвентаря в любом режиме (в творческом — тоже, иначе остаётся дубль)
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
	_boarding = false
	disp.visible = true
	var tied := try_moor()
	main._say("Плот на воде" + (", привязан к колышку на берегу" if tied else "") + ". Подойдите и нажмите «Взойти на плот» (сам отвяжется); править — шестом (жердь). Присесть у борта и нажать «Забрать плот» — вернуть в короб.")
	main.msg_t = 6.0
	if main.sfx != null:
		main.sfx.play_at("splash", sp, 0.0, 0.8)

## Взойти: плавный шаг на настил (без телепорта); плот в это время держится на месте.
func board() -> void:
	var hero = main.hero
	if _boarding or hero.on_raft:
		return
	_boarding = true
	hero.crouch = false
	hero.swimb = 0.0
	hero.depth = 0.0
	var was_moored := moored
	moored = false
	_peg = Vector3.INF
	vel = Vector2.ZERO
	var to := Vector3(pos.x, _deck_y(), pos.z)
	var dv := Vector2(to.x - hero.position.x, to.z - hero.position.z)
	hero.hop_to(to, clampf(dv.length() / 3.5, 0.3, 0.6), 0.3)
	var has_pole := int(main.inv.get("bog_pole", 0)) > 0
	var tail := "На плоту. Ведите джойстиком — шест упирается в дно (на глубине больше 2,5 м не достаёт)." if has_pole else "На плоту без шеста: гребёте руками еле-еле. Нужна жердь (2 жерди + лыко)."
	main._say(("Плот отвязан. " if was_moored else "") + tail)
	main.msg_t = 6.0

func _finish_board() -> void:
	var hero = main.hero
	_boarding = false
	hero.on_raft = true
	boarded = true
	hero.vel = Vector3.ZERO
	hero.swimb = 0.0
	hero.depth = 0.0
	hero.position = Vector3(pos.x, _deck_y(), pos.z)

## Сойти: плавно на ближайший берег (до 4,5 м), иначе — в воду рядом. У берега (ближе 3 м) плот привязывается сам.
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
	var slipped := false
	if best != Vector3.INF:
		out = best
	elif frozen():
		var q2 := Vector2(pos.x, pos.z) + f * 2.0
		out = Vector3(q2.x, main.water_level(q2.x, q2.y), q2.y)
	else:
		# в воду: за бортом, вне прямоугольника плота
		var q3 := Vector2(pos.x, pos.z) + f * (HALF.y + 0.6)
		out = Vector3(q3.x, main.water_level(q3.x, q3.y) - 1.0, q3.y)
		slipped = true
	hero.on_raft = false
	boarded = false
	hero.vel = Vector3.ZERO
	hero.land_t = 0.3
	var dd := Vector2(out.x - hero.position.x, out.z - hero.position.z).length()
	hero.hop_to(out, clampf(dd / 3.5, 0.35, 0.8), 0.3)
	vel = Vector2.ZERO
	var tied := try_moor()
	if slipped:
		main._say("Вы соскользнули в воду" + ("; плот привязан к берегу" if tied else ", плот медленно уносит"))
	elif best != Vector3.INF:
		main._say("Вы сошли на берег" + ("; плот привязан" if tied else ""))
	else:
		main._say("Вы сошли на лёд")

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
		thrust = (POLE_THRUST if pole_ok else HAND_THRUST) * mag * (1.0 - load * 0.3) * (0.35 if tired else 1.0) * (1.0 - ice_k * 0.8)
		var cost := (0.014 if pole_ok else 0.02) * mag
		main.stamina = maxf(0.0, float(main.stamina) - cost * delta)
		if not pole_ok and not _hint_pole and int(main.inv.get("bog_pole", 0)) <= 0:
			_hint_pole = true
			main._say("Без шеста плот почти не движется. Жердь: 2 жерди + лыко.")
	elif pole_ok and not frozen():
		fl *= POLE_HOLD   # шест упёрт в дно: плот стоит почти на месте, течение сносит лишь слегка
	if frozen():
		vrel = Vector2.ZERO
		fl = Vector2.ZERO
	# скорость относительно воды хранится отдельно: упор в берег гасит только «лишнюю» тягу, не копит откат
	vrel += d * thrust * delta
	vrel *= exp(-1.0 * delta)
	if vrel.length() > MAX_SPEED:
		vrel = vrel.normalized() * MAX_SPEED
	_slide_lock = maxf(0.0, _slide_lock - delta)
	_pcache_age += delta
	if _pcache_age > 0.2:      # уровень воды и препятствия меняются — кэш короткоживущий
		_pcache_age = 0.0
		_pcache.clear()
	var p2 := Vector2(pos.x, pos.z)
	var pr := _probe(p2)
	var n0 := Vector2(pr.y, pr.z)
	var contact := n0.length() > 0.5 and pr.x < 0.12
	if contact:
		n0 = _grad_n(p2, pr.x, n0)
		# контакт с берегом/мелью: «в стенку» скорость не копится (скользим вдоль), лоб — мягкий увод вбок, где воды больше
		var vrn := vrel.dot(n0)
		if vrn < 0.0:
			vrel -= n0 * vrn
		if d.length() > 0.1 and d.dot(n0) < -0.5:
			var tg2 := Vector2(-n0.y, n0.x)
			if absf(d.dot(tg2)) < 0.5:
				var own := d.dot(tg2)
				var ms := _probe(p2 + tg2 * 1.2).x
				var mo := _probe(p2 - tg2 * 1.2).x
				var ft := fl.dot(tg2)       # течение вдоль берега — идём по течению, а не против него
				if absf(own) > 0.15:
					_slide_side = signf(own)                   # игрок и сам тянет вдоль берега в эту сторону — помогаем, не спорим
				elif _slide_lock <= 0.0 and absf(ft) > 0.08:
					_slide_side = signf(ft)
				elif _slide_lock <= 0.0 and absf(ms - mo) > 0.05:
					_slide_side = 1.0 if ms > mo else -1.0     # сторону выбираем один раз, пока давим в берег (без дрожи)
				else:
					var m_cur := ms if _slide_side > 0.0 else mo
					var m_oth := mo if _slide_side > 0.0 else ms
					if m_cur < -0.02 and m_oth > 0.0:
						_slide_side = -_slide_side              # путь вдоль берега закрыт, а в другую сторону открыт
				_slide_lock = 0.6
				vrel += tg2 * _slide_side * thrust * 0.7 * delta
	vel = vrel + fl
	# ветер сносит плот понемногу
	if w != null:
		vel += Vector2(cos(w.wind_angle), sin(w.wind_angle)) * float(w.wind) * 0.05
	if contact:
		var vn2 := vel.dot(n0)
		if vn2 < 0.0:
			vel -= n0 * vn2
		if pr.x < 0.04:
			vel += n0 * (0.04 - pr.x) * 3.0   # мягко держим запас под днищем
	if pr.x < 0.0:
		# сидим на мели: сами выталкиваемся к глубокой воде (шестом от дна), тяга игрока всё равно работает
		var nn := Vector2(pr.y, pr.z)
		if nn.length() < 0.5:
			var bm := pr.x
			for k in 8:
				var dv := Vector2(cos(TAU * k / 8.0), sin(TAU * k / 8.0))
				var mm := _probe(p2 + dv * 0.6).x
				if mm > bm:
					bm = mm
					nn = dv
		vel += nn * 1.0
	var step := vel * delta
	if step.length() > 0.00001:
		var m0 := pr.x
		var ok_step := func(st: Vector2) -> bool:
			var mq := _probe(p2 + st).x
			return mq >= 0.0 or (m0 < 0.03 and mq >= m0 - 0.003)   # у самой кромки шаг, не ухудшающий запас, разрешён
		var moved := false
		var slid := false
		if ok_step.call(step):
			p2 += step
			moved = true
		else:
			# упёрлись (берег, мель, камень): обходим — поворачиваем шаг в обе стороны, пока не пройдёт; скользит вдоль берега
			slid = true
			var n2 := n0 if contact else Vector2(pr.y, pr.z)
			# скольжение по нормали берега: убираем из шага составляющую «в берег»
			if n2.length() > 0.5:
				var sn := step - n2 * minf(0.0, step.dot(n2))
				if sn.length() > 0.2 * step.length() and ok_step.call(sn):
					p2 += sn
					moved = true
					slid = false
			var sgn := _slide_sign
			if n2.length() > 0.5:
				var tg := Vector2(-n2.y, n2.x)
				if absf(step.dot(tg)) > 0.15 * step.length():
					sgn = signf(step.dot(tg))
			for a in [0.4, 0.8, 1.2, 1.57, 2.0]:
				var done := moved
				for sg in [sgn, -sgn]:
					var st: Vector2 = step.rotated(a * float(sg)) * (1.0 if a < 1.0 else 0.8)
					if ok_step.call(st):
						p2 += st
						moved = true
						_slide_sign = float(sg)
						done = true
						break
				if done:
					break
			if moved and n2.length() > 0.5:
				var vn := vrel.dot(n2)
				if vn < 0.0:
					vrel -= n2 * vn      # тяга в берег гасится
		if not moved:
			if vel.length() > 0.8 and _bump_t <= 0.0:
				_bump_t = 0.8
				if main.sfx != null:
					main.sfx.play_at("thud", Vector3(pos.x, pos.y, pos.z), -6.0, 0.7)
			vrel *= 0.5
		elif slid:
			vel = (p2 - Vector2(pos.x, pos.z)) / delta
	_bump_t = maxf(0.0, _bump_t - delta)
	pos.x = p2.x
	pos.z = p2.y
	pos.y = main.water_level(pos.x, pos.z)
	speed01 = clampf(vel.length() / MAX_SPEED, 0.0, 1.0)
	# курс — только вид: плавный разворот носом по тяге/движению (на проходимость не влияет)
	var want := yaw
	if d.length() > 0.1:
		want = atan2(d.x, d.y)
	elif vel.length() > 0.3:
		want = atan2(vel.x, vel.y)
	yaw = wrapf(yaw + clampf(angle_difference(yaw, want) * 4.0 * delta, -2.0 * delta, 2.0 * delta), -PI, PI)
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
	return pos.y + 0.17 - _draught() + _heave

## Осадка: немного сидит в воде всегда, глубже — с героем на борту и под грузом (survival.load_k).
func _draught() -> float:
	var load: float = main.survival.load_k if main.survival != null else 0.0
	return 0.03 + (0.035 + load * 0.06 if boarded else 0.0)

## Лёгкая бегущая волна (две синусоиды по положению и времени): плот качается по разности высот у носа, кормы и бортов,
## а не «дышит» на месте. Вода в water.gdshader плоская (только рябь в пикселях), так что подъёма поверхности под плотом нет.
func _wave_h(x: float, z: float) -> float:
	return 0.5 * (sin(x * 0.9 + z * 0.5 + _t * 1.3) + 0.6 * sin(-x * 0.4 + z * 1.1 + _t * 1.9 + 1.7))

func _rough() -> float:
	var w = main.weather
	return 0.03 + (float(w.wind) * 0.025 if w != null else 0.0) + speed01 * 0.015

var _heave := 0.0
var _pitch := 0.0
var _roll := 0.0

func _update_wave() -> void:
	var f := Vector2(sin(yaw), cos(yaw))
	var rt := Vector2(f.y, -f.x)
	var c := Vector2(pos.x, pos.z)
	var bow := c + f * 1.2
	var stern := c - f * 1.2
	var rgt := c + rt * 0.9
	var lft := c - rt * 0.9
	var hb := _wave_h(bow.x, bow.y)
	var hs := _wave_h(stern.x, stern.y)
	var hr := _wave_h(rgt.x, rgt.y)
	var hl := _wave_h(lft.x, lft.y)
	var r := _rough()
	_heave = (hb + hs + hr + hl) * 0.25 * r
	_pitch = -atan((hb - hs) * r / 2.4)
	_roll = atan((hr - hl) * r / 1.8)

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
	if _boarding:
		# герой шагает на борт: плот держится, по окончании шага — герой на плоту
		vel = Vector2.ZERO
		pos.y = main.water_level(pos.x, pos.z)
		if not main.hero.hopping():
			_finish_board()
	elif not boarded:
		if moored:
			# привязан к колышку: стоит на месте, течение не срывает
			vel = Vector2.ZERO
			if _peg == Vector3.INF:
				_peg = shore_point(Vector2(pos.x, pos.z), MOOR_DIST * 1.5)
				if _peg == Vector3.INF:
					moored = false
		else:
			# брошенный далеко от берега плот дрейфует медленно (DRIFT_K от течения), пока не упрётся
			var fl := flow_at(pos.x, pos.z) * DRIFT_K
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
		_auto_board(delta)
	_update_wave()
	disp.position = Vector3(pos.x, pos.y + 0.02 - _draught() + _heave, pos.z)
	disp.rotation = Vector3(_pitch, yaw, _roll)
	# шест: упирается в дно по ходу гребка
	var push := 0.0
	if boarded and main.hero.move_vec.length() > 0.12 and not frozen():
		push = 0.5 + 0.5 * sin(_t * 5.4)
	_pole.visible = boarded
	_pole.rotation.x = lerpf(_pole.rotation.x, -0.35 - push * 0.55, minf(1.0, 8.0 * delta))
	_foam_mat.set_shader_parameter("amt", 0.4 + speed01 * 0.4)
	_foam_mat.set_shader_parameter("spd", speed01)
	_foam_mat.set_shader_parameter("night", clampf(1.0 - float(main.get("day_factor") if main.get("day_factor") != null else 1.0), 0.0, 1.0))
	_foam_mat.set_shader_parameter("push", push)
	_foam_mat.set_shader_parameter("pole_ph", fposmod(_t * 5.4 / TAU, 1.0))
	if vel.length() > 0.05:
		var fwd := Vector2(sin(yaw), cos(yaw))
		var rt := Vector2(fwd.y, -fwd.x)
		var vd := Vector2(vel.dot(rt), vel.dot(fwd)).normalized()
		_vdir_s = _vdir_s.lerp(vd, minf(1.0, 4.0 * delta)).normalized() if _vdir_s.length() > 0.01 else vd
	_foam_mat.set_shader_parameter("vdir", _vdir_s)
	_foam.global_position = Vector3(pos.x, pos.y + 0.04, pos.z)
	_foam.global_rotation = Vector3(0.0, yaw, 0.0)
	_foam.visible = not frozen()
	_update_rope()

## Шаг на борт без кнопки: герой упирается в плот и идёт на него — через 0,35 с взошёл.
func _auto_board(delta: float) -> void:
	var hero = main.hero
	var hp: Vector3 = hero.position
	var mv: Vector2 = hero.move_vec
	if hero.state != "walk" or hero.on_raft or hero.hopping() or mv.length() < 0.5 or edge_dist(hp.x, hp.z) > 0.7:
		_push_board = 0.0
		return
	var dd := Vector3(mv.x, 0.0, mv.y).normalized().rotated(Vector3.UP, hero.cam_yaw)
	var to := Vector2(pos.x - hp.x, pos.z - hp.z).normalized()
	if Vector2(dd.x, dd.z).dot(to) > 0.6:
		_push_board += delta
		if _push_board > 0.35:
			_push_board = 0.0
			board()
	else:
		_push_board = 0.0

func _update_rope() -> void:
	var show := has and moored and _peg != Vector3.INF and not boarded and disp.visible
	_rope.visible = show
	_peg_mi.visible = show
	if not show:
		return
	_peg_mi.global_position = _peg + Vector3(0, 0.2, 0)
	# верёвка — от ближнего борта плота к колышку
	var f := Vector2(sin(yaw), cos(yaw))
	var rt := Vector2(f.y, -f.x)
	var a2 := Vector2(_peg.x - pos.x, _peg.z - pos.z)
	var side := signf(a2.dot(rt)) if absf(a2.dot(rt)) > 0.01 else 1.0
	var fw := clampf(a2.dot(f), -HALF.y, HALF.y)
	var a := Vector3(pos.x, pos.y + 0.24, pos.z) + Vector3(rt.x, 0, rt.y) * side * HALF.x + Vector3(f.x, 0, f.y) * fw
	var b := _peg + Vector3(0, 0.38, 0)
	var dv := b - a
	var ln := maxf(dv.length(), 0.05)
	var y := dv / ln
	var x := y.cross(Vector3(0, 0, 1) if absf(y.z) < 0.9 else Vector3(1, 0, 0)).normalized()
	_rope.global_transform = Transform3D(Basis(x, y * ln, x.cross(y).normalized()), a)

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
	# швартов: колышек на берегу и верёвка к борту (видны только у привязанного пустого плота)
	var rcm := CylinderMesh.new()
	rcm.top_radius = 0.02
	rcm.bottom_radius = 0.02
	rcm.height = 1.0
	rcm.radial_segments = 5
	rcm.rings = 1
	_rope.mesh = _cmesh(rcm, rope_c)
	_rope.visible = false
	_rope.top_level = true
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rope)
	_rope.position = Vector3.ZERO
	var pgm := CylinderMesh.new()
	pgm.top_radius = 0.04
	pgm.bottom_radius = 0.05
	pgm.height = 0.5
	pgm.radial_segments = 6
	pgm.rings = 1
	_peg_mi.mesh = _cmesh(pgm, Color(0.45, 0.33, 0.21))
	_peg_mi.visible = false
	_peg_mi.top_level = true
	add_child(_peg_mi)
	# пена по краю: у воды, не качается с плотом
	var sh := Shader.new()
	sh.code = FOAM_SHADER
	_foam_mat.shader = sh
	var pl := PlaneMesh.new()
	pl.size = Vector2(8.0, 8.0)
	_foam.mesh = pl
	_foam.material_override = _foam_mat
	_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_foam)
	_foam.top_level = true

# ---------- сохранение ----------

func to_save() -> Dictionary:
	return {"has": has, "x": pos.x, "y": pos.y, "z": pos.z, "yaw": yaw, "boarded": boarded, "moored": moored}

func from_save(d: Dictionary) -> void:
	has = bool(d.get("has", false))
	pos = Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
	yaw = float(d.get("yaw", 0.0))
	vel = Vector2.ZERO
	boarded = bool(d.get("boarded", false)) and has
	moored = bool(d.get("moored", false)) and has and not boarded
	_peg = Vector3.INF
	_boarding = false
	disp.visible = has
	if main != null and main.hero != null:
		main.hero.on_raft = boarded
		if boarded:
			main.hero.position = Vector3(pos.x, pos.y + 0.2, pos.z)
