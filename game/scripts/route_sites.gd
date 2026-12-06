extends Node3D
## Маршрут «Станция»: оформленные места вдоль дороги, дорожное оформление и ночные огни.
##
## Устройство:
##  • plan() — статический, зовётся из road.generate_station() ДО рельефа: выбирает ровные сухие места рядом с трассой
##    по длине пути, добавляет площадки (plats: ровное место + лес не растёт) и тупиковую ветку; результат — road.sites.
##  • setup() — после загрузки рельефа: один раз собирает геометрию каждого места (route_geo.gd) в «шаблон»,
##    ставит вешки, ЛЭП с проводами, знаки, километровые столбы; шаблоны хранятся, а в мир места попадают
##    вместе с чанками (world_scene.ready_hooks): чанк с местом загрузился — узел создан, коллизии зарегистрированы;
##    чанк выгрузился — узел удалён (коллизии снимает потоковая система по прямоугольнику чанка).
##  • Контейнеры (шкафы, ящики, багажники, бочки) используют существующую систему обыска станции: station._search()
##    и словарь looted (сохраняется вместе со станцией); бочки с топливом доливают бак КамАЗа.
##  • Огни — эмиссивные поверхности и гало (ночью ярче, красные мигают), без OmniLight на каждый.

const GEO := preload("res://scripts/route_geo.gd")
const WC := preload("res://scripts/world_chunk.gd")

# Места: s — желаемая длина пути от старта, off — смещение центра от оси, r — радиус площадки.
const SPEC := [
	{"id": "post", "name": "Заброшенный блокпост", "kind": "checkpoint", "s": 215, "off": 12.0, "r": 22.0},
	{"id": "bus", "name": "Сгоревший автобус", "kind": "wreck", "s": 470, "off": 11.0, "r": 22.0},
	{"id": "logging", "name": "Лесосека", "kind": "logging", "s": 715, "off": 17.0, "r": 28.0},
	{"id": "fork", "name": "Развилка", "kind": "fork", "s": 965, "off": 8.0, "r": 16.0},
	{"id": "geo", "name": "Посёлок геологов", "kind": "geologists", "s": 1170, "off": 24.0, "r": 36.0},
	{"id": "claws", "name": "Сломанный лес", "kind": "claws", "s": 1370, "off": 12.0, "r": 26.0},
	{"id": "ford", "name": "Брод", "kind": "ford", "s": -1, "off": 0.0, "r": 0.0},
	{"id": "relay", "name": "Радиорелейная вышка", "kind": "relay", "s": 1790, "off": 17.0, "r": 26.0},
	{"id": "gas", "name": "Заправка", "kind": "gas", "s": 2050, "off": 13.0, "r": 24.0},
]
const LOOT := {
	"locker": [{"bandage": 2, "salve": 1}, {"pemmican": 3, "meat_dried": 2}, {"torch": 2, "firewood": 4, "flint": 1}, {"rifle_round": 5}, {"hide_gloves": 1, "bandage": 1}],
	"crate": [{"rope": 1, "flint": 2, "hook": 2}, {"firewood": 6, "resin": 2}, {"pemmican": 2, "fish_dried": 2}, {"rifle_round": 4, "bandage": 1}],
	"wreck": [{"bandage": 1, "flask": 1}, {"rope": 1, "torch": 1}, {"fat": 2, "pemmican": 1}],
}
const LABEL := {"locker": "Шкаф", "crate": "Ящик", "wreck": "Находка"}
const POLE_STEP := 48.0
const POLE_OFF := 8.0

var main: Node3D
var road
var geo
var sites: Array = []            # = road.sites (+ вычисляемые поля)
var live := {}                   # id -> Node3D (в мире)
var _holder: Node3D
var _t := 0.0
var _chk := 0.0
var _night := 1.0
var _halo_k := {}
var pole_blk: Array = []         # [x, z, r] столбы ЛЭП
var dress_nodes: Array = []
var _mm_posts: Array = []

# =============================================================================================
# планирование (до рельефа)
# =============================================================================================

static func _tan(road, i: int) -> Vector2:
	var n: int = road.dense.size()
	return ((road.dense[mini(n - 1, i + 3)] as Vector2) - (road.dense[maxi(0, i - 3)] as Vector2)).normalized()

static func _score(road, main: Node3D, i: int, side: float, off: float, r: float, s_t: int) -> float:
	var t: Vector2 = _tan(road, i)
	var sd := Vector2(-t.y, t.x)
	var c: Vector2 = (road.dense[i] as Vector2) + sd * side * off
	var h0: float = road.prof[i]
	var sc := absf(float(i - s_t)) * 0.15
	for k in 9:
		var q := c
		if k > 0:
			var a := TAU * float(k) / 8.0
			q += Vector2(cos(a), sin(a)) * r * 0.75
		var hh: float = main.height(q.x, q.y)
		if hh < main.WATER_Y + 1.6:
			sc += 800.0
		sc += absf(hh - h0) * 9.0
		sc += maxf(0.0, (1.0 - float(main.normal_at(q.x, q.y).y)) - 0.05) * 400.0
		if main.river_dist(q.x, q.y) < r + 14.0 or main.lake_k(q.x, q.y) > 0.0:
			sc += 500.0
		if main.zone(q.x, q.y) != 0:
			sc += 40.0
	var n: int = road.dense.size()
	var a1: Vector2 = _tan(road, maxi(3, i - 35))
	var a2: Vector2 = _tan(road, mini(n - 4, i + 35))
	sc += acos(clampf(a1.dot(a2), -1.0, 1.0)) * 35.0
	sc += absf(float(road.prof[mini(n - 1, i + 40)]) - float(road.prof[maxi(0, i - 40)])) * 6.0
	return sc

## Выбирает места и добавляет площадки. Вызывается из road.generate_station() после _profile().
static func plan(road, main: Node3D) -> void:
	road.sites = []
	road.spurs = []
	road.pads = []
	var n: int = road.dense.size()
	var water: float = main.WATER_Y
	for sp in SPEC:
		var kind: String = sp["kind"]
		if kind == "ford":
			# брод: непрерывный участок, где полотно ниже воды +0,35 м
			var a := -1
			var b := -1
			for i in range(60, n - 60):
				if float(road.prof[i]) < water + 0.35:
					if a < 0:
						a = i
					b = i
			if a < 0:
				continue
			var mid := (a + b) / 2
			var pts := PackedVector2Array()
			var i2 := maxi(3, a - 14)
			while i2 <= mini(n - 4, b + 14):
				var tt: Vector2 = _tan(road, i2)
				pts.append((road.dense[i2] as Vector2) + Vector2(-tt.y, tt.x) * (road.HALF_W + 2.6))
				i2 += 3
			var o2: Vector2 = road.dense[mid]
			road.sites.append({"id": "ford", "name": sp["name"], "kind": kind, "i": mid, "pos": Vector3(o2.x, water, o2.y), "yaw": 0.0, "r": 40.0, "pts": pts, "ia": a, "ib": b})
			continue
		var best := 1e18
		var bi := int(sp["s"])
		var bside := 1.0
		var s_t: int = sp["s"]
		var sides := [1.0, -1.0]
		if kind == "fork":
			# щиты — на стороне, противоположной тупику (тупик уходит наружу поворота)
			var f1: Vector2 = _tan(road, s_t - 20)
			var f2: Vector2 = _tan(road, s_t + 60)
			var tn := f1.x * f2.y - f1.y * f2.x
			sides = [signf(tn) if absf(tn) > 0.02 else 1.0]
		for i in range(s_t - 70, s_t + 71, 7):
			if i < 80 or i > n - 90:
				continue
			for side in sides:
				var sc := _score(road, main, i, side, float(sp["off"]), float(sp["r"]), s_t)
				if sc < best:
					best = sc
					bi = i
					bside = side
		var t: Vector2 = _tan(road, bi)
		var sd := Vector2(-t.y, t.x)
		var p: Vector2 = road.dense[bi]
		var c: Vector2 = p + sd * bside * float(sp["off"])
		var h: float = road.prof[bi]
		var yaw := atan2(-t.y, t.x) + (0.0 if bside > 0.0 else PI)
		road.sites.append({"id": sp["id"], "name": sp["name"], "kind": kind, "i": bi, "side": bside, "pos": Vector3(p.x, h, p.y), "yaw": yaw, "r": float(sp["r"]), "c": c, "score": best})
		road.plats.append([c.x, c.y, float(sp["r"]), h, 24.0])
		road.pads.append([c.x, c.y, float(sp["r"]) * 0.6])
		if kind == "fork":
			_plan_spur(road, main, road.sites[road.sites.size() - 1], bi, t)

## Тупиковая ветка от развилки: уходит наружу поворота и упирается в снежный завал.
static func _plan_spur(road, main: Node3D, fork: Dictionary, i: int, t: Vector2) -> void:
	var n: int = road.dense.size()
	var a1: Vector2 = _tan(road, maxi(3, i - 20))
	var a2: Vector2 = _tan(road, mini(n - 4, i + 60))
	var turn := a1.x * a2.y - a1.y * a2.x   # знак: куда поворачивает основная дорога
	var out := -signf(turn) if absf(turn) > 0.02 else 1.0
	var best_pts := PackedVector2Array()
	for ang_deg in [30.0, 40.0, 22.0, 50.0]:
		for sgn in [out, -out]:
			var dir := t.rotated(deg_to_rad(ang_deg) * sgn)
			var pts := PackedVector2Array()
			var okc := true
			var q: Vector2 = road.dense[i]
			for k in 8:
				q += dir.rotated(0.05 * k * sgn) * 12.0
				pts.append(q)
				var hh: float = main.height(q.x, q.y)
				if hh < main.WATER_Y + 1.4 or main.river_dist(q.x, q.y) < 18.0 or main.lake_k(q.x, q.y) > 0.0 or (1.0 - float(main.normal_at(q.x, q.y).y)) > 0.14:
					okc = false
			if okc:
				best_pts = pts
				break
		if not best_pts.is_empty():
			break
	if best_pts.is_empty():
		push_warning("route: тупик не нашёл места")
		return
	var start: Vector2 = road.dense[i]
	var full := PackedVector2Array([start])
	full.append_array(best_pts)
	road.spurs.append(full)
	for k in range(1, full.size()):
		var q2: Vector2 = full[k]
		var hq: float = main.height(q2.x, q2.y)
		road.plats.append([q2.x, q2.y, 7.0, hq, 9.0])
	var endp: Vector2 = full[full.size() - 1]
	var prevp: Vector2 = full[full.size() - 2]
	var d := (endp - prevp).normalized()
	var he: float = main.height(endp.x, endp.y)
	var yaw := atan2(-d.y, d.x)
	var c2 := endp + Vector2(-d.y, d.x) * 0.0
	road.plats.append([c2.x, c2.y, 15.0, he, 12.0])
	road.sites.append({"id": "deadend", "name": "Завал на лесной дороге", "kind": "deadend", "i": i, "side": 1.0, "pos": Vector3(endp.x, he, endp.y), "yaw": yaw, "r": 24.0, "c": endp})

# =============================================================================================
# сборка (после рельефа)
# =============================================================================================

func setup(m: Node3D) -> void:
	main = m
	road = m.road
	name = "RouteSites"
	_holder = Node3D.new()
	_holder.name = "templates"
	_holder.visible = false
	add_child(_holder)
	geo = GEO.new(main.pv)
	for mt in geo.weather_mats():
		if not main.pv.fade_list.has(mt):
			main.pv.fade_list.append(mt)
	sites = road.sites
	# начальный лагерь у КамАЗа — тоже «место»: его координаты фиксированы
	_add_camp()
	for s in sites:
		_build_template(s)
		_register_locations(s)
	_build_dress()
	main.wscene.ready_hooks.append(_on_chunk)
	for k in main.wscene.tiles:
		_on_chunk(k, main.wscene.tiles[k])

func _add_camp() -> void:
	var cp: Vector3 = main._car_pose()[0]
	var sp: Vector2 = road.START_POS
	var h: float = float(road.plats[0][3])
	sites.append({"id": "camp", "name": "Лагерь у КамАЗа", "kind": "camp", "i": 0, "side": 1.0, "pos": Vector3(sp.x - 16.0, h, sp.y - 4.0), "yaw": 0.0, "r": 26.0, "c": Vector2(sp.x - 16.0, sp.y - 4.0), "car": cp})

func _register_locations(s: Dictionary) -> void:
	# те же «найденные места», что у локаций: уведомление при подходе и метка на карте (locations.gd)
	if main.locations == null:
		return
	var id_n := 100 + sites.find(s)
	s["lid"] = id_n
	var p: Vector3 = s["pos"]
	if s["kind"] == "camp":
		return
	main.locations.sites.append({"id": id_n, "name": s["name"], "kind": "route_" + String(s["kind"]), "pos": p, "r": maxf(float(s["r"]) * 1.1, 30.0), "yaw": s["yaw"], "seen": false})

# ---------- содержимое мест (оси: дорога вдоль +X, содержимое на +Z) ----------

func _compose(s: Dictionary) -> void:
	var g = geo
	match String(s["kind"]):
		"checkpoint":
			g.barrier(0.0, 5.4, 6.4, 1.2)
			# сломанная вторая стрела валяется на обочине напротив
			g.LG(Vector3(-3.0, 0.2, -7.5), Vector3(3.5, 0.15, -6.4), 0.06, 0.06, GEO.C_RED, "paint")
			g.G(0.0, -7.2, 0.4, 0.4, 1.0, GEO.C_CONC, "facet")
			g.guard_booth(-7.0, 11.0, 0.12)
			g.concrete_block(9.0, 7.5, 0.12, 2)
			g.concrete_block(-12.0, 6.8, -0.1, 1)
			g.concrete_block(14.0, 9.0, 0.5, 1)
			g.post_sign(4.0, 4.4, 2.4, 0.9, 0.9, GEO.C_RED, 0.0, "СТОП", Color(0.95, 0.95, 0.92))
			g.post_sign(-5.0, 4.2, 2.6, 1.3, 0.55, GEO.C_BLUE, 0.0, "ПОСТ №3", Color(0.95, 0.95, 0.92))
			g.lamp_post(-3.0, 5.0, 4.2, "or")
			g.lamp_post(7.0, 5.0, 4.2, "or")
			g.barrel(10.5, 13.0, GEO.C_RED, 0.0, false)
			g.tire_stack(-14.0, 11.0, 4)
			g.crate(-2.0, 14.0, 1.0, GEO.C_WOOD_D, 0.2, true)
			g.add_loot(Vector3(-2.0, 0, 14.0), "crate", "ящик", "post")
			g.barrel(4.0, 15.5, GEO.C_BLUE, 0.0, true)
			g.fire_pit(0.0, 13.5, true)
			g.mound(Vector3(14.0, 0, 15.0), 3.0, 1.0, 2.0)
			# колючая проволока по краям
			for k in 6:
				g.LG(Vector3(-16.0 + k * 1.2, 0.0, 15.5 + k * 0.1), Vector3(-16.0 + k * 1.2, 1.1, 15.5 + k * 0.1), 0.045, 0.04, GEO.C_WOOD_D, "wood")
			g.PL(Vector3(-16.0, 0.9, 15.5), Vector3(-9.2, 0.9, 16.0), 0.04, 0.04, GEO.C_METAL_D)
		"wreck":
			g.burnt_bus(0.0, 9.5, 0.1)
			g.uaz(-14.5, 11.5, 2.5, 0.08)
			g.snapped_tree(-17.5, 8.0, 6.5, 0.8, 0.22)
			g.barrel(8.0, 15.0, GEO.C_RED, 1.0)
			g.jerrycan(-10.0, 16.0)
			g.jerrycan(-9.6, 16.4, GEO.C_OLIVE.darkened(0.2), 0.7)
			# аварийный знак и светоотражатель (треугольник) у проезжей части
			g.post_sign(6.0, 4.8, 1.3, 0.7, 0.6, GEO.C_RED, 0.0)
			g.GL("glow_rr", Vector3(6.0, 0.85, 4.9), Vector3(0.3, 0.3, 0.03))
			g.mound(Vector3(-6.0, 0, 4.2), 3.0, 0.2, 1.1, Color(0.2, 0.19, 0.18))   # тормозной путь и сажа
			g.mound(Vector3(10.0, 0, 6.5), 2.2, 0.5, 1.4)
			g.lantern_on_ground(-3.5, 4.8)
		"logging":
			g.logpile(-9.0, 18.0, 7.0, 4, 0.05)
			g.logpile(2.0, 23.0, 7.5, 5, -0.04)
			g.logpile(12.0, 18.0, 6.0, 3, 0.2)
			g.trailer_cabin(-15.0, 11.0, 0.1)
			g.sawhorse(0.0, 12.0)
			g.sawhorse(3.0, 12.5)
			g.fire_pit(-2.0, 9.0, true)
			g.log_seat(-2.0, 11.5, 0.0)
			g.log_seat(-4.8, 8.8, 1.57)
			g.crate(8.0, 11.0, 1.0, GEO.C_WOOD_D, 0.4)
			g.add_loot(Vector3(8.0, 0, 11.0), "crate", "ящик с инструментом", "log")
			g.barrel(10.0, 11.5, GEO.C_BLUE, 0.0, true)
			g.barrel(10.8, 12.2, GEO.C_RED, 0.0, true)
			for k in 11:
				var a := 0.7 + k * 0.52
				g.stump(5.0 + cos(a) * (13.0 + (k % 3) * 2.0), 18.0 + sin(a) * (7.0 + (k % 3)), 0.28 + (k % 4) * 0.07)
			g.lantern_on_ground(-8.0, 9.5)
			g.lamp_post(-1.0, 6.0, 4.0, "or")
		"fork":
			# указатели: общий столб с двумя щитами; «Метеостанция →» вдоль основной дороги
			var km: float = (float(road.dense.size()) - float(s["i"])) / 1000.0
			g.CY(Vector3(0.0, 0.0, 5.2), Vector3(0.0, 4.2, 5.2), 0.09, GEO.C_METAL_D)
			g.B(Vector3(0.9, 3.7, 5.2), Vector3(2.2, 0.55, 0.06), GEO.C_BLUE, "paint")
			g.B(Vector3(2.2, 3.7, 5.2), Vector3(0.45, 0.45, 0.06), GEO.C_BLUE, "paint", 0.785)
			g.label(Vector3(0.9, 3.7, 5.26), "Метеостанция  →", 0.25, 0.0, Color(0.96, 0.96, 0.92))
			g.label(Vector3(0.9, 3.7, 5.14), "Метеостанция  →", 0.25, PI, Color(0.96, 0.96, 0.92))
			g.B(Vector3(-0.9, 3.0, 5.2), Vector3(2.0, 0.5, 0.06), GEO.C_YEL.darkened(0.2), "paint")
			g.label(Vector3(-0.9, 3.0, 5.26), "←  Лесосека-2", 0.26, 0.0, Color(0.1, 0.1, 0.1))
			g.label(Vector3(-0.9, 3.0, 5.14), "←  Лесосека-2", 0.26, PI, Color(0.1, 0.1, 0.1))
			g.B(Vector3(0.0, 2.2, 5.2), Vector3(1.3, 0.4, 0.06), GEO.C_WHITE.darkened(0.1), "paint")
			g.label(Vector3(0.0, 2.2, 5.26), "%.1f км" % km, 0.3, 0.0, Color(0.1, 0.1, 0.1))
			g.label(Vector3(0.0, 2.2, 5.14), "%.1f км" % km, 0.3, PI, Color(0.1, 0.1, 0.1))
			g.lamp_post(3.0, 4.6, 4.4, "or")
			g.concrete_block(-6.0, 7.5, 0.1, 1)
			g.mound(Vector3(-3.0, 0, 8.0), 2.5, 0.8, 1.5)
			g.crate(5.0, 10.0, 0.9, GEO.C_WOOD_D, 0.3)
			g.add_loot(Vector3(5.0, 0, 10.0), "crate", "дорожный ящик", "fork")
		"deadend":
			# снежный завал поперёк просеки, из него торчат поваленные ёлки и кузов грузовика
			for k in 6:
				g.mound(Vector3(7.0 + (k % 2) * 1.5, 0, -8.0 + k * 3.2), 4.2, 2.2 + (k % 3) * 0.3, 3.0, Color(0.84, 0.87, 0.92), 0.4 * k)
			for k in 7:
				var zz := -10.0 + k * 3.3
				g.LG(Vector3(3.0 + (k % 3), 0.5, zz), Vector3(11.0, 2.4 + (k % 2) * 0.8, zz + 1.5 - (k % 3)), 0.22, 0.1, Color(0.36, 0.28, 0.2), "bark")
				for q in 4:
					var t := 0.3 + q * 0.17
					var bp := Vector3(3.0 + (k % 3), 0.5, zz).lerp(Vector3(11.0, 2.4 + (k % 2) * 0.8, zz + 1.5 - (k % 3)), t)
					g.LG(bp, bp + Vector3(0.5, 0.4, (q % 2) * 1.6 - 0.8), 0.03, 0.01, Color(0.14, 0.24, 0.18), "bark")
			g.blk_line(Vector3(6.0, 0, -11.0), Vector3(9.0, 0, 11.0), 1.8)
			g.wrecked_truck(-1.0, 7.0, 0.5)
			g.post_sign(-7.0, -3.0, 2.2, 1.2, 0.7, GEO.C_RED, 0.5, "ПРОЕЗДА НЕТ", Color(0.96, 0.96, 0.92))
			g.barrel(-4.0, -6.0, GEO.C_BLUE, 0.0, true)
			g.crate(-3.0, 3.0, 0.9, GEO.C_WOOD_D, 0.1)
			g.add_loot(Vector3(-3.0, 0, 3.0), "crate", "ящик в снегу", "dead")
		"geologists":
			g.house(-15.0, 20.0, 7.0, 5.0, 2.5, GEO.C_PANEL, 1, 0.08, true)
			g.house(0.0, 27.0, 6.2, 4.6, 2.5, GEO.C_PANEL2, 2, -0.1, true)
			g.house(15.0, 21.0, 5.2, 4.2, 2.4, GEO.C_BURNT.lightened(0.15), 0, 0.15, false)
			g.house(-3.0, 13.0, 3.6, 3.0, 2.2, GEO.C_PANEL.darkened(0.15), 1, 0.0, false, false)
			# вывеска партии над крыльцом главного дома
			g.B(Vector3(-15.0, 3.3, 22.6), Vector3(3.2, 0.5, 0.08), GEO.C_WHITE.darkened(0.2), "paint", 0.08)
			g.label(Vector3(-15.0, 3.3, 22.66), "ГЕОЛОГ. ПАРТИЯ №4", 0.28, 0.08, Color(0.12, 0.12, 0.12))
			_watch_tower(22.0, 33.0)
			g.crate(-8.0, 12.5, 1.0, GEO.C_WOOD_D, 0.2, true)
			g.add_loot(Vector3(-8.0, 0, 12.5), "crate", "ящик с образцами", "geo")
			g.barrel(8.0, 12.5, GEO.C_RED, 0.0, true)
			g.barrel(8.8, 13.2, GEO.C_BLUE)
			g.barrel(8.1, 14.0, GEO.C_RED, 1.0)
			# дровяник, бельё на верёвке, кабельная катушка
			g.logpile(10.0, 31.0, 4.5, 3, 0.1)
			g.LG(Vector3(-22.0, 0.0, 12.0), Vector3(-22.0, 2.2, 12.0), 0.06, 0.05, GEO.C_WOOD_D, "wood")
			g.LG(Vector3(-17.0, 0.0, 13.5), Vector3(-17.0, 2.2, 13.5), 0.06, 0.05, GEO.C_WOOD_D, "wood")
			g.PL(Vector3(-22.0, 2.1, 12.0), Vector3(-17.0, 2.1, 13.5), 0.02, 0.02, GEO.C_METAL_D)
			for k in 3:
				g.B(Vector3(-21.0 + k * 1.5, 1.65, 12.3 + k * 0.45), Vector3(0.5, 0.9, 0.02), [Color(0.7, 0.3, 0.2), Color(0.3, 0.4, 0.55), Color(0.75, 0.7, 0.55)][k], "paint", 0.3)
			g.CY(Vector3(3.0, 0.5, 15.5), Vector3(3.0, 0.62, 15.5), 0.5, GEO.C_WOOD, "wood", 12)
			g.CY(Vector3(3.0, 0.1, 15.5), Vector3(3.0, 0.12, 15.5), 0.6, GEO.C_METAL_D, "paint", 12)
			g.lamp_post(-8.0, 6.0, 4.2, "or")
			g.lamp_post(5.0, 8.0, 4.2, "or")
			g.fire_pit(-1.0, 19.0, false)
			g.log_seat(-1.0, 21.2, 0.0)
		"claws":
			# полоса слома поперёк дороги: от тайги слева к тайге справа
			g.snapped_tree(-6.0, 26.0, 8.0, 4.4, 0.24)
			g.snapped_tree(-2.0, 20.0, 7.0, 5.0, 0.2)
			g.snapped_tree(2.0, 16.0, 9.0, 4.2, 0.26)
			g.snapped_tree(5.0, 9.5, 6.0, 1.2, 0.18)
			g.snapped_tree(-9.0, 14.0, 7.5, 3.9, 0.22)
			g.snapped_tree(9.0, 21.0, 8.0, 0.9, 0.24)
			g.clawed_tree(-10.0, 6.0, 5.5, 0.6)
			g.clawed_tree(10.0, 8.0, 5.0, 2.6)
			# цепочка следов с огромной лапы: два следа на шаг, широкий шаг
			for k in 11:
				var zz := 28.0 - k * 2.6
				var xx := -4.0 + k * 0.5 + (0.5 if k % 2 == 0 else -0.5)
				g.claw_print(xx, zz, 4.7 + sin(k) * 0.12, 1.15)
			g.torn_pack(3.5, 6.0, 0.4)
			g.add_loot(Vector3(3.5, 0, 6.0), "wreck", "разорванный рюкзак", "claws")
			# кости и клок меха у кострища, которое никто не разводил
			for k in 5:
				g.LG(Vector3(-4.0 + k * 0.7, 0.05, 11.0 + (k % 2) * 0.5), Vector3(-3.5 + k * 0.7, 0.07, 11.2 + (k % 2) * 0.5), 0.04, 0.035, Color(0.85, 0.82, 0.74), "wood")
			g.mound(Vector3(-3.0, 0, 11.4), 1.6, 0.05, 1.0, Color(0.32, 0.12, 0.1))
			g.lantern_on_ground(-1.0, 5.0)
		"ford":
			_compose_ford(s)
		"relay":
			g.lattice_tower(0.0, 20.0, 27.0, 4.6, 1.2, true)
			g.house(10.0, 17.0, 4.6, 3.4, 2.4, GEO.C_OLIVE, 1, 0.1, false)
			g.house(-9.0, 14.0, 3.4, 3.0, 2.3, GEO.C_METAL, 2, -0.06, false, false)
			g.tank(-10.0, 22.0, 3.6, 0.9, GEO.C_RUST, 0.0)
			g.barrel(14.0, 12.0, GEO.C_BLUE, 0.0, true)
			g.barrel(14.8, 12.7, GEO.C_RED)
			g.crate(5.0, 11.0, 1.0, GEO.C_WOOD_D, 0.2)
			g.add_loot(Vector3(5.0, 0, 11.0), "crate", "ящик связистов", "relay")
			# ограда площадки
			for k in 9:
				var xx := -14.0 + k * 3.5
				g.LG(Vector3(xx, 0, 28.0), Vector3(xx, 1.8, 28.0), 0.05, 0.05, GEO.C_METAL, "paint")
			g.PL(Vector3(-14.0, 1.7, 28.0), Vector3(14.0, 1.7, 28.0), 0.04, 0.04, GEO.C_METAL_D)
			g.PL(Vector3(-14.0, 0.9, 28.0), Vector3(14.0, 0.9, 28.0), 0.04, 0.04, GEO.C_METAL_D)
			g.blk_line(Vector3(-14.0, 0, 28.0), Vector3(14.0, 0, 28.0), 0.3)
			g.lamp_post(6.0, 7.0, 4.4, "or")
			g.post_sign(-5.0, 6.5, 2.3, 0.9, 0.6, GEO.C_YEL, 0.0, "ОПАСНО", Color(0.1, 0.1, 0.1))
		"gas":
			g.canopy(0.0, 12.0, 11.0, 6.0, 4.0, GEO.C_WHITE.darkened(0.12))
			g.fuel_pump(-2.5, 12.0)
			g.fuel_pump(2.5, 12.0)
			g.house(14.0, 19.0, 6.0, 4.4, 2.5, GEO.C_PANEL2, 2, 0.05, true)
			g.tank(-13.0, 21.0, 6.0, 1.2, GEO.C_RUST.lightened(0.05), 0.0)
			g.tank(-13.0, 26.0, 6.0, 1.2, GEO.C_METAL, 0.0)
			for k in 6:
				g.barrel(4.0 + (k % 3) * 0.85, 22.0 + (k / 3) * 0.85, GEO.C_RED if k % 2 == 0 else GEO.C_BLUE, 0.0, k < 2)
			g.CY(Vector3(-8.0, 0.0, 7.0), Vector3(-8.0, 6.0, 7.0), 0.1, GEO.C_METAL_D)
			g.B(Vector3(-8.0, 6.3, 7.0), Vector3(1.6, 1.2, 0.12), GEO.C_RED, "paint")
			g.label(Vector3(-8.0, 6.3, 7.08), "АЗС", 0.7, 0.0, Color(0.96, 0.96, 0.92))
			g.label(Vector3(-8.0, 6.3, 6.94), "АЗС", 0.7, PI, Color(0.96, 0.96, 0.92))
			g.lamp_post(7.0, 6.0, 4.4, "or")
			g.lamp_post(-6.0, 6.0, 4.4, "or")
			g.tire_stack(8.0, 12.0, 3)
			g.crate(10.0, 12.0, 1.0, GEO.C_WOOD_D, 0.2)
			g.add_loot(Vector3(10.0, 0, 12.0), "crate", "ящик на заправке", "gas")
		"camp":
			_compose_camp(s)

func _watch_tower(x: float, z: float) -> void:
	var g = geo
	var h := 9.0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			g.LG(Vector3(x + sx * 1.3, 0.0, z + sz * 1.3), Vector3(x + sx * 0.95, h, z + sz * 0.95), 0.12, 0.09, Color(0.42, 0.34, 0.25), "wood")
			g.blk_at(Vector3(x + sx * 1.3, 0, z + sz * 1.3), 0.3)
	for lv in [2.5, 5.5]:
		for k in 4:
			var a := k * PI * 0.5
			var p0 := Vector3(x + cos(a) * 1.2 - sin(a) * 1.2, lv, z + sin(a) * 1.2 + cos(a) * 1.2)
			var p1 := Vector3(x + cos(a + PI * 0.5) * 1.2 - sin(a + PI * 0.5) * 1.2, lv, z + sin(a + PI * 0.5) * 1.2 + cos(a + PI * 0.5) * 1.2)
			g.LG(p0, p1, 0.05, 0.05, GEO.C_WOOD_D, "wood")
			g.LG(p0, p1 + Vector3(0, 3.0, 0) * 0.0 + (p0 - p1) * 0.0 + Vector3(0, 3.0, 0), 0.03, 0.03, GEO.C_WOOD_D, "wood")
	# площадка, перила и будка наблюдателя под скатной крышей
	g.G(x, z, 2.8, 2.8, 0.14, GEO.C_WOOD, "wood", 0.0, h)
	for sg in [-1.0, 1.0]:
		g.G(x + sg * 1.35, z, 0.06, 2.7, 0.9, GEO.C_WOOD_D, "wood", 0.0, h + 0.14)
		g.G(x, z + sg * 1.35, 2.7, 0.06, 0.9, GEO.C_WOOD_D, "wood", 0.0, h + 0.14)
	g.G(x, z, 2.0, 2.0, 1.8, GEO.C_PANEL, "wood", 0.0, h + 0.14)
	g.G(x, z + 1.01, 1.2, 0.05, 0.7, GEO.C_GLASS, "paint", 0.0, h + 0.9)
	g.PL(Vector3(x - 1.6, h + 1.8, z), Vector3(x, h + 2.6, z), 3.0, 0.08, GEO.C_RUST_D, "paint", Vector3(0, 0, 1))
	g.PL(Vector3(x + 1.6, h + 1.8, z), Vector3(x, h + 2.6, z), 3.0, 0.08, GEO.C_RUST_D, "paint", Vector3(0, 0, 1))
	# лестница
	for k in 11:
		g.B(Vector3(x - 0.6, 0.4 + k * 0.8, z + 1.4 + 0.0), Vector3(0.7, 0.05, 0.06), GEO.C_WOOD_D, "wood")
	g.LG(Vector3(x - 0.95, 0.0, z + 1.45), Vector3(x - 0.95, h, z + 1.1), 0.04, 0.04, GEO.C_WOOD_D, "wood")
	g.LG(Vector3(x - 0.25, 0.0, z + 1.45), Vector3(x - 0.25, h, z + 1.1), 0.04, 0.04, GEO.C_WOOD_D, "wood")
	g.halo(Vector3(x, h + 1.4, z + 1.05), "or", 2.4)
	g.GL("glow_or", Vector3(x, h + 1.4, z + 1.05), Vector3(0.14, 0.14, 0.06))

func _compose_ford(s: Dictionary) -> void:
	# понтонный настил рядом с бродом: точки оси брода в осях места (дорога — мировая сетка, поворота нет)
	var g = geo
	var o: Vector3 = s["pos"]
	var pts: PackedVector2Array = s["pts"]
	var loc: Array = []
	for q in pts:
		loc.append(Vector3(q.x - o.x, 0.0, q.y - o.z))
	var dy := 0.14
	g.pontoon(loc, dy)
	# солидные тела настила: по ним героя можно провести над водой (капсулы-«брёвна» под настилом)
	s["solids"] = []
	for i in loc.size() - 1:
		var a: Vector3 = loc[i]
		var b: Vector3 = loc[i + 1]
		s["solids"].append([Vector3(o.x + a.x, o.y + dy - 0.9, o.z + a.z), Vector3(o.x + b.x, o.y + dy - 0.9, o.z + b.z), 0.9])
	var first: Vector3 = loc[0]
	var last: Vector3 = loc[loc.size() - 1]
	for e in [first, last]:
		var ev: Vector3 = e
		# береговые мосточки и якорь-швартов, водомерная рейка и фонарь на берегу
		g.CY(Vector3(ev.x, -0.5, ev.z - 3.0), Vector3(ev.x, 2.2, ev.z - 3.0), 0.05, GEO.C_WHITE)
		for k in 6:
			g.G(ev.x, ev.z - 3.0, 0.14, 0.14, 0.25, GEO.C_RED, "paint", 0.0, -0.4 + k * 0.5)
		g.lamp_post(ev.x - 2.0, ev.z + 2.0, 4.0, "or")
	var f0: Vector3 = loc[0]
	g.post_sign(f0.x + 3.0, f0.z - 4.0, 2.4, 1.0, 0.9, GEO.C_YEL, 0.0, "БРОД", Color(0.1, 0.1, 0.1))
	g.crate(f0.x + 4.5, f0.z + 3.0, 1.0, GEO.C_WOOD_D, 0.3)
	g.add_loot(Vector3(f0.x + 4.5, 0.0, f0.z + 3.0), "crate", "спасательный ящик", "ford")
	g.rockp(Vector3(f0.x - 1.0, 0.0, f0.z - 5.0), Vector3(0.8, 0.6, 0.7), 0.4)

func _compose_camp(s: Dictionary) -> void:
	# лагерь: у костра сидят на брёвнах, две палатки, навес с припасами, фонарь-мачта, нарты
	var g = geo
	g._xf = Transform3D(Basis.IDENTITY, Vector3(-10.0, 0.0, 0.0))   # лагерь стоит западнее КамАЗа (он справа, x≈+20 в осях места)
	g.fire_pit(12.0, 4.0, true)
	g.log_seat(12.0, 7.0, 0.0)
	g.log_seat(9.2, 3.8, 1.57)
	g.log_seat(14.8, 4.3, 1.4)
	g.tent(4.0, -3.0, 0.2)
	g.tent(4.5, 8.5, -0.3, Color(0.35, 0.5, 0.6))
	# навес на жердях с ящиками
	for sx in [-1.0, 1.0]:
		g.LG(Vector3(18.0 + sx * 2.0, 0.0, -4.0), Vector3(18.0 + sx * 2.0, 2.3, -4.0), 0.07, 0.06, GEO.C_WOOD_D, "wood")
		g.LG(Vector3(18.0 + sx * 2.0, 0.0, -1.0), Vector3(18.0 + sx * 2.0, 1.9, -1.0), 0.07, 0.06, GEO.C_WOOD_D, "wood")
	g.PL(Vector3(18.0, 2.3, -4.0), Vector3(18.0, 1.9, -1.0), 4.8, 0.04, Color(0.32, 0.4, 0.32), "paint", Vector3(1, 0, 0))
	g.crate(17.0, -2.5, 1.0, GEO.C_WOOD_D, 0.0, true)
	g.crate(19.2, -2.3, 0.9, GEO.C_WOOD, 0.2)
	g.add_loot(Vector3(17.0, 0.0, -2.5), "crate", "ящик с припасами", "camp")
	g.add_loot(Vector3(19.2, 0.0, -2.3), "crate", "ящик с инструментом", "camp2")
	g.jerrycan(15.5, -0.6, GEO.C_ORANGE.darkened(0.2))
	g.jerrycan(15.1, -0.4, GEO.C_OLIVE, 0.5)
	g.barrel(21.5, 0.5, GEO.C_RED, 0.0, true)
	# дрова и нарты
	g.logpile(8.0, -8.0, 3.2, 2, 0.3)
	g.PL(Vector3(2.0, 0.12, 13.0), Vector3(5.2, 0.12, 13.2), 0.5, 0.05, GEO.C_WOOD, "wood", Vector3(0, 1, 0))
	g.PL(Vector3(2.0, 0.12, 13.9), Vector3(5.2, 0.12, 14.1), 0.5, 0.05, GEO.C_WOOD, "wood", Vector3(0, 1, 0))
	g.G(3.6, 13.5, 2.6, 1.0, 0.1, GEO.C_WOOD_D, "wood", 0.04, 0.22)
	# мачта с фонарём и антенной
	g.CY(Vector3(8.0, 0.0, 12.0), Vector3(8.0, 5.0, 12.0), 0.07, GEO.C_METAL_D)
	g.CY(Vector3(8.0, 4.0, 12.0), Vector3(8.0, 6.4, 12.0), 0.02, GEO.C_METAL, "paint", 5)
	g.lamp_post(10.0, 10.0, 4.4, "or")
	g.lantern_on_ground(7.0, 1.0)
	g.lantern_on_ground(16.0, 3.5)
	# оранжевый флажок на мачте
	g.B(Vector3(8.5, 4.7, 12.0), Vector3(0.9, 0.5, 0.03), GEO.C_ORANGE, "paint", 0.0)
	g.mound(Vector3(-2.0, 0, 8.0), 3.0, 0.7, 2.0)

# ---------- шаблоны, мир ----------

func _build_template(s: Dictionary) -> void:
	geo.reset()
	geo.rng.seed = String(s["id"]).hash()
	_compose(s)
	var root := Node3D.new()
	root.name = "site_" + String(s["id"])
	geo.emit(root, "body", true)
	for h in geo.halos:
		_add_halo(root, h[0], String(h[1]), float(h[2]))
	for pl in geo.pools:
		_add_pool(root, pl[0], float(pl[1]), String(pl[2]))
	for lb in geo.labels:
		_add_label(root, lb)
	root.set_meta("tpl", true)
	_holder.add_child(root)
	s["tpl"] = root
	# координаты коллизий и контейнеров — в мировых
	var o: Vector3 = s["pos"]
	var rot := Basis(Vector3.UP, float(s["yaw"]))
	var wb: Array = []
	for b in geo.blk:
		var w := rot * Vector3(b[0], 0.0, b[1])
		wb.append(Vector3(o.x + w.x, o.z + w.z, b[2]))
	s["wblk"] = wb
	var wl: Array = []
	var li := 0
	for lt in geo.loot:
		var w2 := rot * Vector3(lt["x"], 0.0, lt["z"])
		wl.append({"x": o.x + w2.x, "z": o.z + w2.z, "kind": lt["kind"], "label": lt["label"], "tag": lt["tag"], "id": "rs:%s:%d" % [s["id"], li]})
		li += 1
	s["wloot"] = wl
	var cc := Vector2(o.x, o.z)
	s["chunk"] = Vector2i(floori(cc.x / WC.CH), floori(cc.y / WC.CH))
	if s.has("solids"):
		pass

func _halo_shader() -> Shader:
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_add, cull_disabled, depth_draw_never;\nuniform vec3 col;\nuniform float k;\nvoid vertex() {\n\tMODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);\n}\nvoid fragment() {\n\tfloat d = clamp(length(UV - 0.5) * 2.0, 0.0, 1.0);\n\tfloat a = pow(1.0 - d, 2.4);\n\tALBEDO = col * a * k;\n}\n"
	return sh

func _pool_shader() -> Shader:
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_add, cull_disabled, depth_draw_never;\nuniform vec3 col;\nuniform float k;\nvoid fragment() {\n\tfloat d = clamp(length(UV - 0.5) * 2.0, 0.0, 1.0);\n\tfloat a = pow(1.0 - d, 1.7);\n\tALBEDO = col * a * k;\n}\n"
	return sh

var _halo_sh: Shader
var _pool_sh: Shader
var _hm := {}   # "or"/"red"/"wh" -> ShaderMaterial (общие на все огни одного цвета)
var _pm := {}
var _quad: QuadMesh
const HCOL := {"or": Vector3(1.0, 0.55, 0.16), "red": Vector3(1.0, 0.1, 0.06), "wh": Vector3(0.85, 0.93, 1.0)}

func _halo_mat(kind: String) -> ShaderMaterial:
	if not _hm.has(kind):
		if _halo_sh == null:
			_halo_sh = _halo_shader()
		var m := ShaderMaterial.new()
		m.shader = _halo_sh
		m.set_shader_parameter("col", HCOL[kind])
		m.set_shader_parameter("k", 0.2)
		_hm[kind] = m
	return _hm[kind]

func _pool_mat(kind: String) -> ShaderMaterial:
	if not _pm.has(kind):
		if _pool_sh == null:
			_pool_sh = _pool_shader()
		var m := ShaderMaterial.new()
		m.shader = _pool_sh
		m.set_shader_parameter("col", HCOL[kind] * 0.55)
		m.set_shader_parameter("k", 0.0)
		_pm[kind] = m
	return _pm[kind]

func _add_halo(parent: Node3D, p: Vector3, kind: String, size: float) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	mi.material_override = _halo_mat(kind)
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 260.0
	parent.add_child(mi)

func _add_pool(parent: Node3D, p: Vector3, r: float, kind: String) -> void:
	var mi := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(r * 2.0, r * 2.0)
	mi.mesh = q
	mi.material_override = _pool_mat(kind)
	mi.position = p + Vector3(0, 0.1, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 120.0
	parent.add_child(mi)

func _add_label(parent: Node3D, lb: Array) -> void:
	var l := Label3D.new()
	l.text = String(lb[1])
	l.pixel_size = 0.0045 * float(lb[2]) / 0.3
	l.font_size = 64
	l.outline_size = 8
	l.modulate = lb[4]
	l.outline_modulate = Color(0.04, 0.04, 0.04, 0.9)
	l.position = lb[0]
	l.rotation.y = float(lb[3])
	l.shaded = false
	l.double_sided = false
	l.visibility_range_end = 70.0
	parent.add_child(l)

var _pend: Array = []            # места, чьи узлы достраиваются по частям: {h: Node3D, src: Array, i: int}

## Узел места собирается по одному дочернему узлу за раз в _process (не больше ~1,5 мс за кадр): раньше duplicate() целого
## шаблона одним вызовом давал разовый скачок кадра до 170 мс на въезде в чанк с местом.
func _spawn(s: Dictionary) -> void:
	var id: String = s["id"]
	if live.has(id):
		return
	var h := Node3D.new()
	h.position = s["pos"]
	h.rotation.y = float(s["yaw"])
	add_child(h)
	live[id] = h
	_pend.append({"h": h, "src": (s["tpl"] as Node3D).get_children(), "i": 0})

func _pump_spawn() -> void:
	var t0 := Time.get_ticks_usec()
	while not _pend.is_empty() and Time.get_ticks_usec() - t0 < 1500:
		var p: Dictionary = _pend[0]
		var h: Node3D = p["h"]
		if not is_instance_valid(h):
			_pend.pop_front()
			continue
		var src: Array = p["src"]
		var i: int = p["i"]
		if i >= src.size():
			_pend.pop_front()
			continue
		h.add_child((src[i] as Node).duplicate())
		p["i"] = i + 1

func _on_chunk(k: Vector2i, _tile: Dictionary) -> void:
	for s in sites:
		if (s["chunk"] as Vector2i) == k:
			_spawn(s)
		# коллизии: те, что попали в этот чанк (потоковая система снимает их при выгрузке чанка)
		for b in (s["wblk"] as Array):
			var bv: Vector3 = b
			if Vector2i(floori(bv.x / WC.CH), floori(bv.y / WC.CH)) == k:
				main._add_blocker(bv.x, bv.y, bv.z)
		if s.has("solids"):
			for sd in (s["solids"] as Array):
				var a: Vector3 = sd[0]
				if Vector2i(floori(a.x / WC.CH), floori(a.z / WC.CH)) == k:
					main._add_solid([1, a, sd[1], float(sd[2]), 0.0])
	for pb in pole_blk:
		var pv: Vector3 = pb
		if Vector2i(floori(pv.x / WC.CH), floori(pv.y / WC.CH)) == k:
			main._add_blocker(pv.x, pv.y, pv.z)

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	_t += delta
	_pump_spawn()
	_chk -= delta
	if _chk <= 0.0:
		_chk = 0.5
		# узлы мест живут, пока загружен чанк с началом места
		for id in live.keys():
			var s := _site(id)
			if s.is_empty() or not main.wscene.tiles.has(s["chunk"]):
				(live[id] as Node3D).queue_free()
				live.erase(id)
		var e := sin((float(main.t_hours) / 24.0) * TAU - PI * 0.5)
		_night = 1.0 - smoothstep(-0.05, 0.25, e)
	# огни: оранжевые и белые — ночью яркие; красные мигают (2 с период, 40% горят)
	var blink := 1.0 if fmod(_t, 2.0) < 0.8 else 0.12
	for kind in _hm:
		var k := (0.14 + 0.9 * _night)
		if kind == "red":
			k = (0.35 + 0.9 * _night) * blink
		(_hm[kind] as ShaderMaterial).set_shader_parameter("k", k)
	for kind in _pm:
		(_pm[kind] as ShaderMaterial).set_shader_parameter("k", 0.9 * _night)
	if geo != null:
		var rm: StandardMaterial3D = geo.mats["glow_red"]
		rm.emission_energy_multiplier = 3.0 * blink + 0.2
		var om: StandardMaterial3D = geo.mats["glow_or"]
		om.emission_energy_multiplier = 0.5 + 2.0 * _night

func _site(id: String) -> Dictionary:
	for s in sites:
		if s["id"] == id:
			return s
	return {}

# =============================================================================================
# дорожное оформление: вешки, ЛЭП, знаки
# =============================================================================================

func _mesh_of(tag: String) -> ArrayMesh:
	var tmp := Node3D.new()
	var mi: MeshInstance3D = geo.emit(tmp, tag, false)
	var m: ArrayMesh = mi.mesh
	tmp.free()
	return m

func _build_dress() -> void:
	var dr := Node3D.new()
	dr.name = "dress"
	add_child(dr)
	var n: int = road.dense.size()
	# --- вешки: белые с оранжевым поясом; справа красные отражатели, слева жёлтые ---
	for side in [1.0, -1.0]:
		geo.reset()
		geo._xf = Transform3D.IDENTITY
		geo.G(0, 0, 0.1, 0.1, 2.0, GEO.C_WHITE)
		geo.G(0, 0, 0.11, 0.11, 0.28, GEO.C_ORANGE, "paint", 0.0, 1.05)
		geo.G(0, 0, 0.11, 0.11, 0.2, GEO.C_ORANGE, "paint", 0.0, 0.55)
		geo.G(0, 0, 0.12, 0.12, 0.06, GEO.C_BURNT, "paint", 0.0, 2.0)
		geo.GL("glow_rr" if side > 0.0 else "glow_rf", Vector3(0, 1.62, 0.056), Vector3(0.09, 0.22, 0.015))
		var mesh := _mesh_of("post")
		var xs: Array = []
		var i := 8
		while i < n - 8:
			var t := _tan(road, i)
			var sdv := Vector2(-t.y, t.x)
			var q: Vector2 = (road.dense[i] as Vector2) + sdv * side * (road.HALF_W + 0.9)
			var y: float = main.height(q.x, q.y)
			var ok: bool = y > main.WATER_Y + 0.25
			if ok:
				# лицом к дороге: локальный +Z смотрит на ось
				var yaw := atan2(-sdv.x * side, -sdv.y * side)
				xs.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(q.x, y - 0.1, q.y)))
			i += 21
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xs.size()
		for k in xs.size():
			mm.set_instance_transform(k, xs[k])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.name = "road_posts_" + ("r" if side > 0.0 else "l")
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 240.0
		dr.add_child(mmi)
	# --- ЛЭП: столбы по правой стороне через ~48 м, провода с провесом; кусками по 6 столбов ---
	var poles: Array = []
	var i2 := 60
	while i2 < n - 40:
		var t2 := _tan(road, i2)
		var sd2 := Vector2(-t2.y, t2.x)
		var q2: Vector2 = (road.dense[i2] as Vector2) - sd2 * POLE_OFF
		var y2: float = main.height(q2.x, q2.y)
		var ok2: bool = y2 > main.WATER_Y + 0.8 and main.river_dist(q2.x, q2.y) > 20.0
		if ok2:
			for s in sites:
				if s.has("c") and s["kind"] != "camp":
					var cs: Vector2 = s["c"]
					if cs.distance_to(q2) < float(s["r"]) * 0.8:
						ok2 = false
		if ok2:
			poles.append(Vector3(q2.x, y2, q2.y))
		i2 += int(POLE_STEP)
	var g := 0
	while g < poles.size():
		var chunk: Array = poles.slice(g, mini(poles.size(), g + 7))
		_pole_run(dr, chunk)
		g += 6
	# --- знаки: километровые щиты «Метеостанция N км», шевроны на поворотах ---
	var k_i := 400
	while k_i < n - 200:
		_sign_km(dr, k_i, (float(n) - float(k_i)) / 1000.0)
		k_i += 400
	_chevrons(dr)

func _pole_run(parent: Node3D, pts: Array) -> void:
	if pts.size() < 1:
		return
	var o: Vector3 = pts[0]
	geo.reset()
	geo._xf = Transform3D(Basis.IDENTITY, -o)
	var tops: Array = []
	for k in pts.size():
		var p: Vector3 = pts[k]
		var h := 8.0 + (k % 2) * 0.3
		geo.logp(geo._xf * (p + Vector3(0, -0.4, 0)), geo._xf * (p + Vector3(0, h, 0)), 0.17, 0.12, Color(0.4, 0.32, 0.24), "wood", true, 8, 0.05)
		# направление линии: к следующему/предыдущему столбу
		var nxt: Vector3 = pts[mini(k + 1, pts.size() - 1)] if k + 1 < pts.size() else p + (p - (pts[k - 1] if k > 0 else p + Vector3.RIGHT)).normalized() * 10.0
		var d := (nxt - p)
		d.y = 0.0
		d = d.normalized() if d.length() > 0.1 else Vector3.RIGHT
		var perp := Vector3(-d.z, 0, d.x)
		# траверса и изоляторы
		geo.plank("wood", geo._xf * (p + Vector3(0, h - 0.5, 0) - perp * 0.9), geo._xf * (p + Vector3(0, h - 0.5, 0) + perp * 0.9), Vector3.UP, 0.12, 0.12, GEO.C_WOOD_D)
		geo.plank("wood", geo._xf * (p + Vector3(0, h - 1.3, 0) - d * 0.6 * 0.0 - perp * 0.6), geo._xf * (p + Vector3(0, h - 0.5, 0)), Vector3.UP, 0.05, 0.05, GEO.C_WOOD_D)
		var ins: Array = []
		for sx in [-0.8, 0.0, 0.8]:
			var ip = p + Vector3(0, h - 0.3, 0) + perp * sx
			geo.logp(geo._xf * (ip + Vector3(0, -0.05, 0)), geo._xf * (ip + Vector3(0, 0.22, 0)), 0.045, 0.06, Color(0.34, 0.52, 0.5), "paint", true, 6, 0.0)
			ins.append(ip + Vector3(0, 0.24, 0))
		tops.append(ins)
		pole_blk.append(Vector3(p.x, p.z, 0.3))
	# провода между столбами с провесом
	for k in tops.size() - 1:
		var a: Array = tops[k]
		var b: Array = tops[k + 1]
		for w in 3:
			var pa: Vector3 = a[w]
			var pb: Vector3 = b[w]
			var L := pa.distance_to(pb)
			var sag := L * 0.014
			var segs := 8
			var prev := pa
			for q in range(1, segs + 1):
				var t := float(q) / segs
				var cur := pa.lerp(pb, t)
				cur.y -= sag * 4.0 * t * (1.0 - t)
				geo.plank("paint", geo._xf * prev, geo._xf * cur, Vector3.UP, 0.035, 0.035, GEO.C_BURNT)
				prev = cur
	var mesh := _mesh_of("pole_run")
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = o
	mi.name = "power_line"
	mi.visibility_range_end = 380.0
	mi.visibility_range_end_margin = 30.0
	mi.extra_cull_margin = 60.0
	parent.add_child(mi)

func _sign_node(parent: Node3D, pos: Vector3, yaw: float, tag: String) -> Node3D:
	var nd := Node3D.new()
	nd.position = pos
	nd.rotation.y = yaw
	nd.name = tag
	parent.add_child(nd)
	return nd

func _finish_sign(parent: Node3D, pos: Vector3, yaw: float, tag: String) -> void:
	var nd := _sign_node(parent, pos, yaw, tag)
	geo.emit(nd, "body", true)
	for h in geo.halos:
		_add_halo(nd, h[0], String(h[1]), float(h[2]))
	for lb in geo.labels:
		_add_label(nd, lb)
	for ch in nd.get_children():
		if ch is GeometryInstance3D:
			(ch as GeometryInstance3D).visibility_range_end = maxf((ch as GeometryInstance3D).visibility_range_end, 200.0)

func _sign_km(parent: Node3D, i: int, km: float) -> void:
	var t := _tan(road, i)
	var sdv := Vector2(-t.y, t.x)
	var q: Vector2 = (road.dense[i] as Vector2) - sdv * (road.HALF_W + 2.4)   # слева по ходу: справа — вешки и ЛЭП
	var y: float = main.height(q.x, q.y)
	if y < main.WATER_Y + 0.4:
		return
	geo.reset()
	geo.CY(Vector3(-0.8, 0, 0), Vector3(-0.8, 2.6, 0), 0.05, GEO.C_METAL_D)
	geo.CY(Vector3(0.8, 0, 0), Vector3(0.8, 2.6, 0), 0.05, GEO.C_METAL_D)
	geo.B(Vector3(0, 2.0, 0.04), Vector3(2.2, 1.0, 0.05), GEO.C_BLUE, "paint")
	geo.B(Vector3(0, 2.0, 0.015), Vector3(2.28, 1.08, 0.03), GEO.C_WHITE, "paint")
	geo.label(Vector3(0, 2.22, 0.075), "МЕТЕОСТАНЦИЯ", 0.3, 0.0, Color(0.96, 0.96, 0.92))
	geo.label(Vector3(0, 1.78, 0.075), "%.1f км  ↑" % km, 0.38, 0.0, Color(1.0, 0.82, 0.3))
	geo.GL("glow_rf", Vector3(-0.95, 2.45, 0.075), Vector3(0.12, 0.12, 0.012))
	geo.GL("glow_rf", Vector3(0.95, 2.45, 0.075), Vector3(0.12, 0.12, 0.012))
	# щит лицом против хода: путник, едущий к станции, читает его
	var yaw := atan2(-t.x, -t.y)
	_finish_sign(parent, Vector3(q.x, y - 0.1, q.y), yaw, "km_sign")

func _chevrons(parent: Node3D) -> void:
	var n: int = road.dense.size()
	var last := -999
	var i := 90
	while i < n - 90:
		var a := _tan(road, i - 25)
		var b := _tan(road, i + 25)
		var ang := acos(clampf(a.dot(b), -1.0, 1.0))
		if ang > 0.5 and i - last > 120:
			var turn := a.x * b.y - a.y * b.x
			var outside := -signf(turn)       # наружная сторона поворота
			var t := _tan(road, i)
			var sdv := Vector2(-t.y, t.x)
			for k in range(-1, 2):
				var j := clampi(i + k * 9, 4, n - 5)
				var tj := _tan(road, j)
				var sj := Vector2(-tj.y, tj.x)
				var q: Vector2 = (road.dense[j] as Vector2) + sj * outside * (road.HALF_W + 2.3)
				var y: float = main.height(q.x, q.y)
				if y < main.WATER_Y + 0.4:
					continue
				geo.reset()
				geo.CY(Vector3(0, 0, 0), Vector3(0, 1.9, 0), 0.04, GEO.C_METAL_D)
				geo.B(Vector3(0, 1.55, 0.03), Vector3(0.95, 0.65, 0.04), GEO.C_YEL, "paint")
				var dirx := -outside * 1.0
				geo.B(Vector3(-0.1 * dirx, 1.62, 0.055), Vector3(0.42, 0.09, 0.02), GEO.C_BURNT, "paint", 0.7 * dirx)
				geo.B(Vector3(-0.1 * dirx, 1.48, 0.055), Vector3(0.42, 0.09, 0.02), GEO.C_BURNT, "paint", -0.7 * dirx)
				geo.GL("glow_rf", Vector3(0, 1.9, 0.05), Vector3(0.1, 0.1, 0.012))
				_finish_sign(parent, Vector3(q.x, y - 0.1, q.y), atan2(-sj.x * outside, -sj.y * outside), "chevron")
			last = i
		i += 6

# =============================================================================================
# контейнеры: поиск и обыск (общая система обыска — station._search / looted)
# =============================================================================================

func _nearest_loot() -> Dictionary:
	if main.hero == null or main.station == null or main.station.inside:
		return {}
	var hp: Vector3 = main.hero.position
	for s in sites:
		var o: Vector3 = s["pos"]
		if absf(hp.x - o.x) > 90.0 or absf(hp.z - o.z) > 90.0:
			continue
		for lt in (s["wloot"] as Array):
			if main.station.looted.has(String(lt["id"])):
				continue
			if Vector2(hp.x - float(lt["x"]), hp.z - float(lt["z"])).length() < 2.4:
				return lt
	return {}

func action_label() -> String:
	var lt := _nearest_loot()
	if lt.is_empty():
		return ""
	if lt["kind"] == "fuel":
		return "Слить топливо: бочка"
	return "Обыскать: " + String(lt["label"])

func do_action() -> void:
	var lt := _nearest_loot()
	if lt.is_empty():
		return
	var id := String(lt["id"])
	if lt["kind"] == "fuel":
		var veh = main.vehicle
		if veh == null:
			return
		var vp: Vector3 = veh.position
		if Vector2(vp.x - float(lt["x"]), vp.z - float(lt["z"])).length() > 28.0:
			main._say("Бочка с топливом. Подгоните КамАЗ ближе — перелить нечем")
			return
		if float(veh.fuel) >= float(veh.FUEL_MAX) * 0.97:
			main._say("Бак КамАЗа и так полон")
			return
		main.station.looted[id] = true
		veh.fuel = minf(float(veh.FUEL_MAX), float(veh.fuel) + float(veh.FUEL_MAX) * 0.3)
		main._say("Перелили топливо в бак КамАЗа: %d%%" % int(float(veh.fuel) / float(veh.FUEL_MAX) * 100.0))
		return
	var pool: Array = LOOT.get(String(lt["kind"]), LOOT["crate"])
	var hsh := absi(("%s|%s" % [id, lt["tag"]]).hash())
	var items: Dictionary = pool[hsh % pool.size()]
	main.station._search(id, items, String(LABEL.get(String(lt["kind"]), "Находка")) + ": " + String(lt["label"]))
