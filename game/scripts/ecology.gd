extends RefCounted
## Экология растительности (gen_ver >= 3): где какой лес растёт и почему.
##
## Поля среды считаются из рельефа и шумов мира детерминированно от seed:
##   elev  — перцентиль высоты среди суши (0 низина .. 1 грива),
##   moist — влажность 0..1 (низина, близость воды, северный склон, мочажины, лощины),
##   north — экспозиция склона (+1 северный, прохладный и сырой; -1 южный, сухой и тёплый),
##   canopy — сомкнутость полога (редины, колки и поляны из шумов + main.forest_density).
## Из них получаются «пригодности» пород: ельник и пихтач — сырые низины и северные склоны;
## сосняк (брусника, ягель) — сухие песчаные гривы и южные склоны; лиственничник — холодные
## редины; кедрач — высокие прохладные места; берёзово-осиновые колки — опушки, гари и вырубки.
## Породы выбираются по доле пригодности в точке, поэтому границы плавные, а крупные пятна
## чистых древостоев (лоскутность) задают отдельные медленные шумы. Возраст древостоя — свой шум:
## подрост, средний и старый ярус разной высоты, редкий сухостой.

const SP := ["spruce", "fir", "pine", "larch", "cedar", "birch", "aspen"]
## Эффективный радиус кроны для разрежения (доля от половины габарита модели) и высота тени.
const BOG_NO := ["e_bush", "e_fern", "e_ravine_fern", "e_raspberry", "e_flower", "e_bilberry", "e_lingon"]
const CROWN := {"spruce": 1.0, "fir": 1.3, "pine": 1.5, "larch": 0.75, "cedar": 2.0, "birch": 1.05, "aspen": 0.8, "bare": 0.7, "spruce_dead": 0.7, "birch_dead": 0.6, "snag": 0.4, "snag_b": 0.4}
const SPACING_K := 1.0

var main: Node3D
var n_m := FastNoiseLite.new()
var n_age := FastNoiseLite.new()
var n_clump := FastNoiseLite.new()
var n_p: Array = []        # шумы пятен пород
var n_under := FastNoiseLite.new()
var n_litter := FastNoiseLite.new()
const WCh := preload("res://scripts/world_chunk.gd")
## gen_ver >= 4: окно рельефа чанка (world_chunk.terrain_tile) — поля среды берутся из него, а не из height()/zone()
## (в ~10 раз дешевле; кеш _env при смене окна сбрасывается, поэтому результат чанка не зависит от порядка загрузки).
var tile: Dictionary = {}
var _h_sorted := PackedFloat32Array()
var _h_wet_ref := 6.0
var _grid := {}            # разрежение: клетка 4 м -> [Vector3(x, z, r)]
var stats := {}

func setup(m: Node3D) -> void:
	main = m
	var sd: int = int(main.map_seed)
	n_m.seed = sd + 6101; n_m.frequency = 0.012; n_m.fractal_octaves = 2
	n_age.seed = sd + 6102; n_age.frequency = 0.016; n_age.fractal_octaves = 2
	n_clump.seed = sd + 6103; n_clump.frequency = 0.07; n_clump.fractal_octaves = 2
	n_under.seed = sd + 6104; n_under.frequency = 0.05; n_under.fractal_octaves = 2
	n_litter.seed = sd + 6105; n_litter.frequency = 0.21
	n_p.clear()
	for i in 8:
		var nz := FastNoiseLite.new()
		nz.seed = sd + 6200 + i * 17
		nz.frequency = 0.010 + 0.0015 * i
		nz.fractal_octaves = 2
		n_p.append(nz)
	# перцентили высоты суши: пороги не привязаны к абсолютным числам рельефа
	var hs: Array = []
	var half: float = float(main.SIZE) * 0.5 - 8.0
	var st := 12.0
	var z := -half
	while z < half:
		var x := -half
		while x < half:
			var y: float = main.height(x, z)
			if y > main.WATER_Y + 0.4:
				hs.append(y)
			x += st
		z += st
	hs.sort()
	_h_sorted = PackedFloat32Array(hs)
	if _h_sorted.size() > 20:
		_h_wet_ref = maxf(_h_sorted[int(_h_sorted.size() * 0.8)] - float(main.WATER_Y), 3.0)
	_grid.clear()

func reset_spacing() -> void:
	_grid.clear()

## Независимая копия для чанка: общие (только читаемые) шумы и таблица высот, свои кеши и разрежение.
func fork() -> RefCounted:
	var e = get_script().new()
	e.main = main
	e.n_m = n_m; e.n_age = n_age; e.n_clump = n_clump; e.n_p = n_p; e.n_under = n_under; e.n_litter = n_litter
	e._h_sorted = _h_sorted
	e._h_wet_ref = _h_wet_ref
	return e

func set_tile(t: Dictionary) -> void:
	tile = t
	_env.clear()
	_grid.clear()

func _hy(x: float, z: float) -> float:
	return WCh.th(tile, x, z) if not tile.is_empty() else main.height(x, z)

func _zn(x: float, z: float) -> int:
	return WCh.tzone(tile, x, z) if not tile.is_empty() else main.zone(x, z)

## Перцентиль высоты среди суши.
func elev(y: float) -> float:
	var n := _h_sorted.size()
	if n < 2:
		return 0.5
	var lo := 0
	var hi := n
	while lo < hi:
		var mid := (lo + hi) >> 1
		if _h_sorted[mid] < y:
			lo = mid + 1
		else:
			hi = mid
	return float(lo) / float(n)

## Экспозиция: +1 склон смотрит на север (-Z), -1 на юг.
func north(x: float, z: float) -> float:
	var n: Vector3 = main.normal_at(x, z)
	return clampf(-n.z * 7.0, -1.0, 1.0)

## Лощина: ниже окрестности (овраг, ложбина) -> 1.
func hollow(x: float, z: float, y: float) -> float:
	var a: float = main.height(x + 7.0, z) + main.height(x - 7.0, z) + main.height(x, z + 7.0) + main.height(x, z - 7.0)
	return clampf((a * 0.25 - y) / 0.9, 0.0, 1.0)

func moisture(x: float, z: float, y: float, nth: float) -> float:
	var low := 1.0 - clampf((y - float(main.WATER_Y)) / _h_wet_ref, 0.0, 1.0)
	var m: float = low * 0.42 + (n_m.get_noise_2d(x, z) * 0.5 + 0.5) * 0.28 + (main.n_wet.get_noise_2d(x, z) * 0.5 + 0.5) * 0.18 + nth * 0.07 + 0.08
	var rd: float = main.river_dist(x, z)
	if rd < 18.0:
		m += (1.0 - rd / 18.0) * 0.28
	return clampf(m, 0.0, 1.0)

## Все поля в точке одним вызовом. Поля плавные (масштаб от 14 м), поэтому считаются на сетке 3 м
## и кешируются: правила зовут одну и ту же среду десятки тысяч раз.
const Y := 0
const NTH := 1
const ELEV := 2
const MOIST := 3
const CAN := 4
const FD := 5
const ZONE := 6
const HOL := 7
const SLOPE := 8
const AGE := 9
const OPEN := 10
const WSUM := 11
const W0 := 12
const CELL_M := 3.0
var _env := {}
var env_hits := 0
var env_miss := 0

func env_at(x: float, z: float) -> PackedFloat32Array:
	var key := Vector2i(floori(x / CELL_M), floori(z / CELL_M))
	if _env.has(key):
		env_hits += 1
		return _env[key]
	env_miss += 1
	var e := _compute((float(key.x) + 0.5) * CELL_M, (float(key.y) + 0.5) * CELL_M)
	_env[key] = e
	return e

func _compute(x: float, z: float) -> PackedFloat32Array:
	var tl := not tile.is_empty()
	var y: float = WCh.th(tile, x, z) if tl else main.height(x, z)
	var nrm: Vector3 = WCh.tnrm(tile, x, z) if tl else main.normal_at(x, z)
	var nth := clampf(-nrm.z * 7.0, -1.0, 1.0)
	var e := elev(y)
	var m := moisture(x, z, y, nth)
	var fd: float = WCh.tfd(tile, x, z) if tl else main.forest_density(x, z)
	var cn := clampf(fd * (0.78 + 0.46 * (n_clump.get_noise_2d(x, z) * 0.5 + 0.5)), 0.0, 1.0)
	var zn: int = WCh.tzone(tile, x, z) if tl else main.zone(x, z)
	var hol := (clampf(((WCh.th(tile, x + 7.0, z) + WCh.th(tile, x - 7.0, z) + WCh.th(tile, x, z + 7.0) + WCh.th(tile, x, z - 7.0)) * 0.25 - y) / 0.9, 0.0, 1.0)) if tl else hollow(x, z, y)
	var slope := 1.0 - nrm.y
	var a: Array = []
	for i in 8:
		a.append((n_p[i] as FastNoiseLite).get_noise_2d(x, z) * 1.6)
	var age: float = clampf(n_age.get_noise_2d(x, z) * 1.8, -1.0, 1.0)
	var burn := 1.0 if zn == 1 else 0.0
	var open := 1.0 - fd
	var w := PackedFloat32Array()
	w.resize(7)
	w[0] = maxf(0.0, (0.22 + 1.0 * m + 0.22 * nth + 0.25 * hol) * (0.72 + 0.4 * a[0]))
	w[1] = maxf(0.0, (0.04 + 0.95 * smoothstep(0.38, 0.8, m) * (0.62 + 0.38 * nth) * (0.35 + 0.65 * smoothstep(0.1, 0.5, e))) * (0.55 + 0.6 * a[1]))
	w[2] = maxf(0.0, (0.08 + 1.25 * pow(1.0 - m, 1.7) * (0.55 + 0.9 * e) - 0.18 * nth) * (0.7 + 0.45 * a[2]))
	w[3] = maxf(0.0, (0.1 + 0.4 * open + 0.4 * smoothstep(0.25, 0.7, e) * (1.0 - 0.5 * m)) * (0.5 + 0.7 * a[3]))
	w[4] = maxf(0.0, (1.6 * smoothstep(0.5, 0.85, e) * (0.45 + 0.35 * nth + 0.2 * m)) * (0.5 + 0.7 * a[4]))
	w[5] = maxf(0.0, (0.07 + 0.95 * pow(open, 1.2) + 0.55 * burn + 0.12 * (1.0 - absf(m - 0.5))) * (0.6 + 0.55 * a[5]))
	w[6] = maxf(0.0, (0.05 + 0.5 * open * smoothstep(0.25, 0.65, m) + 0.35 * burn + 0.1 * hol) * (0.5 + 0.6 * a[6]))
	var tot := 0.0
	for i in 7:
		tot += w[i]
	var out := PackedFloat32Array([y, nth, e, m, cn, fd, float(zn), hol, slope, age, open, maxf(tot, 0.001)])
	out.append_array(w)
	return out

## Доля породы в точке (0..1, сумма по породам = 1).
func share(kind: String, e: PackedFloat32Array) -> float:
	var i := SP.find(kind)
	return e[W0 + i] / e[WSUM] if i >= 0 else 0.0

## Масштаб дерева: подрост (жерди), средний и старый ярусы; возраст древостоя задаёт шум.
func tree_scale(kind: String, e: PackedFloat32Array, rng: RandomNumberGenerator) -> float:
	var age: float = float(e[AGE])
	var r := rng.randf()
	var young_p := 0.13 + 0.1 * clampf(-age, 0.0, 1.0) + 0.1 * float(e[OPEN])
	var old_p := 0.12 + 0.16 * clampf(age, 0.0, 1.0)
	if kind in ["birch", "aspen"]:
		old_p *= 0.45    # лиственные живут меньше и мельче хвойных
	if r < young_p:
		return rng.randf_range(0.3, 0.62)
	if r > 1.0 - old_p:
		var cap := 1.3 if kind in ["spruce", "fir", "pine", "cedar", "larch"] else 1.2
		return rng.randf_range(1.1, cap)
	return clampf(rng.randfn(0.92 + 0.08 * age, 0.1), 0.7, 1.15)

func crown_r(kind: String, scale: float) -> float:
	return float(CROWN.get(kind, 0.8)) * scale

## Разрежение: ствол не ближе суммы эффективных радиусов крон (слипшихся крон нет).
func spacing_ok(x: float, z: float, r: float) -> bool:
	var gx := floori(x / 4.0)
	var gz := floori(z / 4.0)
	var reach := int(ceil((r + 2.2) / 4.0))
	for ix in range(gx - reach, gx + reach + 1):
		for iz in range(gz - reach, gz + reach + 1):
			var k := Vector2i(ix, iz)
			if not _grid.has(k):
				continue
			for q: Vector3 in _grid[k]:
				var dx := x - q.x
				var dz := z - q.y
				var lim := (r + q.z) * SPACING_K
				if dx * dx + dz * dz < lim * lim:
					return false
	return true

func spacing_add(x: float, z: float, r: float) -> void:
	var k := Vector2i(floori(x / 4.0), floori(z / 4.0))
	if not _grid.has(k):
		_grid[k] = []
	(_grid[k] as Array).append(Vector3(x, z, r))

## Сколько стволов хвойных/лиственных рядом (для опада: шишки, хвоя, валежник у старых деревьев).
func trees_near(x: float, z: float, rad: float) -> int:
	var n := 0
	var reach := int(ceil(rad / 4.0)) + 1
	var gx := floori(x / 4.0)
	var gz := floori(z / 4.0)
	for ix in range(gx - reach, gx + reach + 1):
		for iz in range(gz - reach, gz + reach + 1):
			var k := Vector2i(ix, iz)
			if _grid.has(k):
				for q: Vector3 in _grid[k]:
					if (q.x - x) * (q.x - x) + (q.y - z) * (q.y - z) < rad * rad and q.z > 0.5:
						n += 1
	return n

## Правила e_*: возвращают true, если здесь растёт. Деревья — по доле породы и сомкнутости.
func accept(rule: String, x: float, z: float, rng: RandomNumberGenerator) -> bool:
	if not _accept(rule, x, z, rng):
		return false
	# границу болота проверяем точно (поля кешируются на сетке 3 м): обычных кустов и трав там нет
	if rule in BOG_NO and _zn(x, z) == 2:
		return false
	# поля кешируются на сетке 3 м; у воды и на полянах границы резче, поэтому проверяем точно
	if rule.begins_with("e_t_") or rule in ["e_dead", "e_young_conifer", "e_burn_birch"]:
		if _hy(x, z) < main.water_level(x, z) + 0.35:
			return false
		if main.locations != null and main.locations.clear_k(x, z) > 0.45:
			return false
	elif _hy(x, z) < main.water_level(x, z) + 0.1 and rule != "e_bank_tree":
		return false
	return true

func _accept(rule: String, x: float, z: float, rng: RandomNumberGenerator) -> bool:
	var e := env_at(x, z)
	var y: float = e[Y]
	var wy: float = main.water_level(x, z)
	if y < wy + 0.35:
		return false
	var slope: float = e[SLOPE]
	var m: float = e[MOIST]
	var cn: float = e[CAN]
	var fd: float = e[FD]
	var zn := int(e[ZONE])
	# на болоте обычных кустов, трав, цветов и лесных ягод нет (там мох, осока, клюква, багульник — правила bog_z)
	if zn == 2 and rule in BOG_NO:
		return false
	var open: float = e[OPEN]
	var nth: float = e[NTH]
	var ev: float = e[ELEV]
	var hol: float = e[HOL]
	# на гари и в топи живого леса мало, на буреломе слегка меньше
	var zk: float = [1.0, 0.10, 0.28, 0.35, 0.78][zn]
	if rule.begins_with("e_t_"):
		var k := rule.substr(4)
		if slope > 0.27:
			return false
		var p: float = cn * share(k, e) * zk * 0.95
		return rng.randf() < p
	match rule:
		"e_dead":
			# сухостой: старые густые древостои, сухие гривы, гарь
			return slope < 0.3 and rng.randf() < cn * zk * (0.05 + 0.07 * clampf(e[AGE], 0.0, 1.0) + 0.05 * (1.0 - m)) + (0.12 if zn == 1 else 0.0) * 0.3
		"e_young_conifer":
			# подрост хвойных: полог не сплошной, но семенники рядом
			return slope < 0.3 and rng.randf() < zk * fd * (0.25 + 0.5 * (1.0 - cn)) * (0.5 + m * 0.7)
		"e_bush":
			# кустарник: опушки, поляны, сырые лощины; под плотным пологом реже
			return slope < 0.32 and rng.randf() < zk * (0.1 + 0.7 * (1.0 - absf(fd - 0.45) * 1.4) * (0.4 + 0.6 * m)) * (0.6 + 0.8 * (n_under.get_noise_2d(x, z) * 0.5 + 0.5))
		"e_fern":
			# папоротники: тень, влага, овраги
			var base := smoothstep(0.35, 0.75, m) * (0.25 + 0.75 * cn)
			return slope < 0.35 and rng.randf() < zk * (base * 0.7 + hol * 0.45 * m)
		"e_ravine_fern":
			return slope < 0.4 and hol > 0.25 and rng.randf() < hol * (0.4 + 0.6 * m)
		"e_moss":
			# моховые низины и ельник: зелёные мхи, ковёр
			return slope < 0.3 and rng.randf() < zk * smoothstep(0.45, 0.8, m) * (0.3 + 0.7 * cn)
		"e_lichen":
			# ягель на сухих сосновых гривах
			return slope < 0.3 and rng.randf() < zk * pow(1.0 - m, 1.5) * (0.2 + 0.8 * share("pine", e)) * (0.6 + 0.4 * ev)
		"e_bilberry":
			# черника — свежий ельник/пихтач/смешанный лес, средняя влага
			return slope < 0.3 and rng.randf() < zk * cn * (share("spruce", e) + share("fir", e) * 1.2 + 0.2) * smoothstep(0.3, 0.6, m) * (1.0 - smoothstep(0.8, 0.95, m)) * 0.8
		"e_lingon":
			# брусника — сухой сосняк, гривы
			return slope < 0.3 and rng.randf() < zk * (0.3 + cn * 0.7) * (share("pine", e) * 1.3 + share("larch", e) * 0.5 + 0.08) * (1.0 - smoothstep(0.45, 0.75, m))
		"e_raspberry":
			# малина и смородина: опушки, прогалины, лощины
			return slope < 0.3 and rng.randf() < zk * (1.0 - absf(fd - 0.5) * 1.6) * (0.2 + 0.8 * smoothstep(0.35, 0.7, m)) * (0.4 + 0.6 * (n_under.get_noise_2d(x + 99.0, z) * 0.5 + 0.5)) * 0.7
		"e_mushroom":
			# грибы: влажная лесная подстилка рядом с деревьями
			return slope < 0.3 and rng.randf() < zk * cn * smoothstep(0.3, 0.6, m) * (1.0 - smoothstep(0.82, 0.98, m)) * (0.35 + 0.65 * (n_litter.get_noise_2d(x, z) * 0.5 + 0.5))
		"e_chanterelle":
			return slope < 0.3 and rng.randf() < zk * cn * (share("pine", e) + share("spruce", e) * 0.8 + share("birch", e) * 0.6) * smoothstep(0.3, 0.6, m) * 0.6
		"e_flower":
			# цветы: поляны и опушки, разнотравье
			return slope < 0.25 and rng.randf() < zk * smoothstep(0.35, 0.8, open) * (0.45 + 0.55 * (n_under.get_noise_2d(x - 40.0, z + 17.0) * 0.5 + 0.5)) * (0.3 + 0.7 * m)
		"e_cones":
			# шишки и хвоя под зрелыми хвойными
			var tn := trees_near(x, z, 4.5)
			return slope < 0.35 and tn > 0 and rng.randf() < minf(1.0, 0.25 + 0.2 * tn)
		"e_twig":
			var tn2 := trees_near(x, z, 5.0)
			return slope < 0.4 and rng.randf() < zk * (0.12 + 0.4 * cn) * (0.5 + 0.12 * minf(float(tn2), 4.0))
		"e_stump":
			return slope < 0.3 and rng.randf() < zk * cn * (0.2 + 0.6 * clampf(e[AGE], 0.0, 1.0)) * 0.7
		"e_log":
			# валежник: сырой старый лес
			return slope < 0.3 and rng.randf() < zk * cn * (0.25 + 0.5 * m) * (0.3 + 0.7 * clampf(e[AGE] + 0.3, 0.0, 1.0))
		"e_rot":
			# гнилые пни, коряги, трутовики — старый сырой лес
			return slope < 0.32 and rng.randf() < zk * cn * smoothstep(0.35, 0.75, m) * (0.4 + 0.6 * clampf(e[AGE] + 0.4, 0.0, 1.0))
		"e_bank_tree":
			# ольшаник и ивняк по берегам
			return slope < 0.3 and y < wy + 1.6 and main.river_dist(x, z) < 24.0 and rng.randf() < 0.75
		"e_burn_birch":
			# берёзово-осиновый подрост на гари и вырубках
			return zn == 1 and slope < 0.3 and rng.randf() < 0.45
	return false

## Сезонность сбора и вида (s — положение в году 0..4: 0 осень, 1 зима, 2 весна, 3 лето; ~1 месяц = 1/3).
## Окна даны в месяцах от 1 сентября (s = месяц/3).
const WINDOWS := {
	"raspberry": [[3.45, 4.12]],
	"currant": [[3.4, 4.18]],
	"bilberry": [[3.4, 4.12]],
	"cloudberry": [[3.5, 3.98]],
	"lingon": [[3.75, 4.3], [0.0, 1.05], [2.25, 2.95]],
	"cranberry": [[0.2, 1.05], [2.25, 2.95]],
	"berry": [[3.5, 4.2]],
	"rowan": [[3.8, 4.3], [0.0, 1.5]],
	"mushroom": [[3.3, 4.3], [0.0, 0.85]],
	"amanita": [[3.2, 4.3], [0.0, 0.95]],
	"chanterelle": [[3.35, 4.3], [0.0, 0.75]],
}

static func in_window(kind: String, s: float) -> bool:
	if not WINDOWS.has(kind):
		return true
	for w: Array in WINDOWS[kind]:
		if (s >= float(w[0]) and s <= float(w[1])) or (s + 4.0 >= float(w[0]) and s + 4.0 <= float(w[1])):
			return true
	return false

static func _win(s: float, a: float, b: float, fa: float = 0.12, fb: float = 0.12) -> float:
	# плавное окно [a, b] в годовом цикле 0..4 (с переходом через границу года)
	var best := 0.0
	for off in [0.0, 4.0, -4.0]:
		var x: float = s + off
		best = maxf(best, smoothstep(a - fa, a + fa, x) * (1.0 - smoothstep(b - fb, b + fb, x)))
	return best

## Доля видимых экземпляров вида: цветы цветут не весь год, грибы — по сезону, папоротники сохнут осенью
## и скрыты под снегом (snow 0..1), весной отрастают после схода снега.
static func season_show(kind: String, s: float, snow: float) -> float:
	var bury := 1.0 - smoothstep(0.3, 0.8, snow)
	match kind:
		"fern", "horsetail":
			return bury * clampf(_win(s, 2.3, 3.9, 0.35, 0.25) + 0.04, 0.0, 1.0)
		"flower", "bells", "daisy", "angelica":
			return bury * _win(s, 2.65, 3.9, 0.2, 0.12)
		"fireweed":
			return bury * _win(s, 2.9, 4.1, 0.2, 0.2)
		"mushroom", "amanita", "chanterelle":
			var v := 0.0
			for w: Array in WINDOWS.get(kind if kind != "mushroom" else "mushroom", [[0.0, 4.0]]):
				v = maxf(v, _win(s, float(w[0]), float(w[1]), 0.12, 0.12))
			return bury * v
	return 1.0
