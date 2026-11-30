extends Node
## Лесной пожар (main.weather.fire). Мир делится на клетки 8 м (64×64); у клетки — горючее (хвойный лес, лиственный лес,
## сухая трава; вода, болото, гарь, расчищенная полоса не горят) и состояние: 0 цела, 1 горит, 2 выгорела, 3 потушена.
## Огонь считается ТИКОМ 5 Гц по активным клеткам (без аллокаций): соседи загораются с вероятностью от горючего,
## сезона (лето/осень — быстрее), ветра (по ветру быстрее), уклона (вверх быстрее); дождь, мокрая земля, снег и мороз
## гасят. Выгоревшая клетка теряет деревья (прячутся, как при валке), на земле остаётся гарь — карта burn_map
## (128×128, RG8) читается шейдером земли и травы: R — обугленность, G — заросль (кипрей, ~2 недели).
## Постройки из дерева горят от жара рядом (изба долго, шалаш быстро); защита — вода рядом, расчищенная полоса,
## дождь, тушение (действие «Тушить»). Герой: жар рядом жжёт (в творческом режиме урона нет).
## Публичное: ignite_at(pos, strength) -> bool, heat_at(x, z, reach) -> float, action_label(), do_action(lbl),
## add_break(x, z, r), advance(dh) (из weather.step), to_save()/from_save() (раздел "wild" в save.gd).

const N := 64
const NN := N * N
const CELL := 8.0
const TICK := 0.2
const SECS_PER_HOUR := 75.0
const MIN_FUEL := 0.06
const K_SPREAD := 0.03
const GROW_DAYS := 14.0
const BURN_PX := 128
const MAX_BREAKS := 24
const BREAK_R := 9.0
## секунд полного жара до гибели постройки (нет в списке — не горит: глина, земля, снег)
const FLAMMABLE := {"leanto": 28.0, "tree_shelter": 38.0, "drying_rack": 22.0, "fence": 22.0, "chop_block": 34.0,
	"cabin": 100.0, "smokehouse": 45.0, "cache": 55.0, "well": 60.0, "snare": 12.0}
const CONIFER := ["spruce", "pine", "fir", "larch", "cedar"]

var main: Node3D
var weather
var rng := RandomNumberGenerator.new()
var half := 256.0
var inited := false

var fuel := PackedFloat32Array()
var gh := PackedFloat32Array()
var st := PackedByteArray()
var bt := PackedFloat32Array()
var bmax := PackedFloat32Array()
var bday := PackedFloat32Array()
var act := PackedInt32Array()
var act_n := 0
var breaks: Array = []          # [x, z, r]
var extra_pts := PackedVector3Array()   # горящие постройки (для огня и света)
var extra_n := 0

var dx8 := PackedInt32Array([-1, 0, 1, -1, 1, -1, 0, 1])
var dz8 := PackedInt32Array([-1, -1, -1, 0, 0, 1, 1, 1])
var dirk := PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1])

var burn_img: Image
var burn_tex: ImageTexture
var _dirty := false
var _hid_trees := false
var _pending_post := false
var _acc := 0.0
var _last_day := -1
var _cd := {}
var _episode := false
var _quiet := 0.0
var _scare_t := 0.0
var _struct_acc := 0.0
var _camp_acc := 0.0
var _markers: Array = []
var _marker_i := 0
var fx

# климат (пересчитывается каждый тик)
var dry_k := 0.0
var spread_k := 0.0
var rain_k := 0.0
var wet_k := 0.0
var wind_v := 0.0
var drift := Vector2(1, 0)

# герой / видимость
var nearest_d := 1e9
var nearest_cell := -1
var smoke_near := 0.0
var heat_hero := 0.0
var scare_cells := PackedInt32Array([-1, -1, -1, -1, -1, -1])
var scare_d := PackedFloat32Array([1e9, 1e9, 1e9, 1e9, 1e9, 1e9])
var ignited_total := 0
var _pf := 0          # прогрев горючего: сколько клеток уже посчитано по порядку
var burnt_total := 0

func _ready() -> void:
	fuel.resize(NN)
	fuel.fill(-1.0)
	gh.resize(NN)
	st.resize(NN)
	bt.resize(NN)
	bmax.resize(NN)
	bday.resize(NN)
	act.resize(NN)
	extra_pts.resize(8)
	for i in 4:
		var m := Node3D.new()
		add_child(m)
		_markers.append(m)

# ---------- инициализация мира ----------

func _try_init() -> void:
	if inited or main == null or not bool(main.get("boot_done")) or main.get("terrain_mat") == null or main.get("hero") == null:
		return
	half = float(main.SIZE) * 0.5
	rng.seed = int(main.map_seed) * 31 + 4242
	burn_img = Image.create(BURN_PX, BURN_PX, false, Image.FORMAT_RG8)
	burn_img.fill(Color(0, 0, 0, 1))
	burn_tex = ImageTexture.create_from_image(burn_img)
	(main.terrain_mat as ShaderMaterial).set_shader_parameter("burn_map", burn_tex)
	(main.terrain_mat as ShaderMaterial).set_shader_parameter("burn_size", float(main.SIZE))
	var pv = main.get("pv")
	if pv != null and pv.mats.has("tuft"):
		(pv.mats["tuft"] as ShaderMaterial).set_shader_parameter("burn_map", burn_tex)
		(pv.mats["tuft"] as ShaderMaterial).set_shader_parameter("burn_size", float(main.SIZE))
	fx = preload("res://scripts/wildfire_fx.gd").new()
	fx.main = main
	fx.fire = self
	main.add_child(fx)
	inited = true
	if _pending_post:
		_post_load()
	else:
		_repaint_all()

func idx_of(x: float, z: float) -> int:
	var ix := floori((x + half) / CELL)
	var iz := floori((z + half) / CELL)
	if ix < 0 or iz < 0 or ix >= N or iz >= N:
		return -1
	return iz * N + ix

func center_of(i: int) -> Vector3:
	var x := -half + float(i & (N - 1)) * CELL + CELL * 0.5
	var z := -half + float(i >> 6) * CELL + CELL * 0.5
	return Vector3(x, gh[i], z)

# ---------- горючее ----------

func _fuel(i: int) -> float:
	var f := fuel[i]
	if f >= 0.0:
		return f
	f = _calc_fuel(i)
	fuel[i] = f
	return f

func _calc_fuel(i: int) -> float:
	var c := center_of(i)
	var x := c.x
	var z := c.z
	gh[i] = main.height(x, z)
	var water := 0
	for o: Vector2 in [Vector2(0, 0), Vector2(-3, -3), Vector2(3, -3), Vector2(-3, 3), Vector2(3, 3)]:
		if main.height(x + o.x, z + o.y) < main.WATER_Y + 0.15:
			water += 1
	if water >= 2:
		return 0.0
	var zn: int = main.zone(x, z)
	if zn == 2 or zn == 1:
		return 0.04   # болото и старая гарь не горят
	for b: Array in breaks:
		if Vector2(x - float(b[0]), z - float(b[1])).length() < float(b[2]):
			return 0.0
	# деревья клетки: хвойные горят лучше лиственных, молодняк слабее
	var w := 0.0
	var gk := Vector2i(floori(x / 16.0), floori(z / 16.0))
	var x0 := x - CELL * 0.5
	var z0 := z - CELL * 0.5
	if main.tree_grid.has(gk):
		for rec: Array in main.tree_grid[gk]:
			var t: Transform3D = rec[2]
			if t.origin.y < -100.0 or t.origin.x < x0 or t.origin.x >= x0 + CELL or t.origin.z < z0 or t.origin.z >= z0 + CELL:
				continue
			var kind := String(rec[3]).rstrip("0123456789")
			var k := 1.0 if CONIFER.has(kind) else 0.55
			if t.basis.x.length() < 0.5:
				k *= 0.4
			w += k
	var f := minf(1.0, 0.22 + clampf(w / 5.0, 0.0, 1.0) * 0.78)
	if main.camp != null and main.camp.cleared(x, z):
		f = 0.05
	return f

func add_break(x: float, z: float, r: float = BREAK_R) -> void:
	breaks.append([x, z, r])
	while breaks.size() > MAX_BREAKS:
		breaks.pop_front()
	if not inited:
		return
	for i in NN:
		if st[i] == 0 and fuel[i] > 0.0:
			var c := center_of(i)
			if Vector2(c.x - x, c.z - z).length() < r:
				fuel[i] = 0.0

func _covered(x: float, z: float) -> bool:
	for b: Array in breaks:
		if Vector2(x - float(b[0]), z - float(b[1])).length() < float(b[2]):
			return true
	return false

# ---------- ход времени ----------

## dh — игровые часы (из weather.step). Тик 5 Гц реального времени; при перемотке шаги крупнее.
func advance(dh: float) -> void:
	if not inited:
		_try_init()
		if not inited:
			return
	_acc = minf(_acc + dh * SECS_PER_HOUR, 3600.0)
	var step := maxf(TICK, _acc / 120.0)
	while _acc >= step:
		_acc -= step
		_tick(step)

func _climate() -> void:
	var w = weather
	var s: float = float(w.year_pos()) * 4.0
	var season := 0.0
	if s < 1.0:
		season = lerpf(0.85, 0.55, s)
	elif s < 2.0:
		season = 0.0
	elif s < 3.0:
		season = lerpf(0.2, 0.7, s - 2.0)
	else:
		season = lerpf(1.0, 0.9, s - 3.0)
	var temp: float = w.temp
	rain_k = float(w.precip) if temp >= 0.5 else 0.0
	wet_k = float(w.wet)
	dry_k = season * smoothstep(0.5, 8.0, temp) * (1.0 - smoothstep(0.0, 0.3, float(w.snow))) * (1.0 - wet_k * 0.88)
	spread_k = dry_k * clampf(1.0 - rain_k * 1.4, 0.0, 1.0)
	wind_v = float(w.wind)
	var a: float = w.wind_angle
	drift = Vector2(cos(a), sin(a))
	for k in 8:
		var l := sqrt(float(dx8[k] * dx8[k] + dz8[k] * dz8[k]))
		var dd := (float(dx8[k]) * drift.x + float(dz8[k]) * drift.y) / l
		dirk[k] = clampf(1.0 + wind_v * 0.55 * dd, 0.25, 3.0) * (0.7 if l > 1.2 else 1.0)

func _tick(dt: float) -> void:
	_climate()
	var cold: bool = float(weather.temp) < 0.5 or float(weather.snow) > 0.25
	var quench := dt * (1.0 + rain_k * 7.0 + wet_k * 1.5) + (40.0 if cold else 0.0)
	var i := 0
	while i < act_n:
		var c := act[i]
		var t := bt[c] - quench
		if t <= 0.0:
			if cold or rain_k > 0.5:
				_set_out(c)
			else:
				_finish(c)
			act[i] = act[act_n - 1]
			act_n -= 1
			continue
		bt[c] = t
		if spread_k > 0.0:
			_spread(c, dt)
		i += 1
	_prefill(6)
	_hero_pass(dt)
	_struct_acc += dt
	if _struct_acc >= 1.0:
		_structures(_struct_acc)
		_struct_acc = 0.0
	_camp_acc += dt
	if _camp_acc >= 1.0:
		_camp_sparks(_camp_acc)
		_camp_acc = 0.0
	_scare_t += dt
	if _scare_t >= 1.0:
		_scare_t = 0.0
		_scare_animals()
	var day := int(main.day_count)
	if day != _last_day:
		_last_day = day
		_regrow()
	if _hid_trees:
		_hid_trees = false
		main._update_near(true)
	if _dirty:
		_dirty = false
		burn_tex.update(burn_img)
	if dt <= 1.0 and fx != null:
		fx.update_fx(dt)
	_cool_episode(dt)

## Горючее клеток считается заранее, по 6 клеток за тик (весь мир ≈ 2 мин): к началу пожара без пиков в кадре.
func _prefill(n: int) -> void:
	while n > 0 and _pf < NN:
		_fuel(_pf)
		_pf += 1
		n -= 1

func _spread(c: int, dt: float) -> void:
	var cx := c & (N - 1)
	var cz := c >> 6
	var src := 0.6 + 0.4 * fuel[c]
	var h0 := gh[c]
	for k in 8:
		var nx := cx + dx8[k]
		var nz := cz + dz8[k]
		if nx < 0 or nz < 0 or nx >= N or nz >= N:
			continue
		var n := nz * N + nx
		if st[n] != 0:
			continue
		var fn := _fuel(n)
		if fn < MIN_FUEL:
			continue
		var slope := clampf(1.0 + (gh[n] - h0) * 0.12, 0.6, 1.8)
		var p := dt * K_SPREAD * sqrt(fn) * spread_k * src * dirk[k] * slope
		if rng.randf() < minf(p, 0.6):
			_ignite(n)
	# искры по ветру: перепрыгивают через клетку
	if wind_v > 1.1 and rng.randf() < dt * 0.05 * (wind_v - 1.0) * spread_k:
		var nx2 := cx + int(roundf(drift.x * 2.0))
		var nz2 := cz + int(roundf(drift.y * 2.0))
		if nx2 >= 0 and nz2 >= 0 and nx2 < N and nz2 < N:
			var n2 := nz2 * N + nx2
			if st[n2] == 0 and _fuel(n2) >= MIN_FUEL:
				_ignite(n2)

func _ignite(i: int) -> void:
	if st[i] != 0:
		return
	var f := _fuel(i)
	if f < MIN_FUEL:
		return
	st[i] = 1
	var dur := 8.0 + 55.0 * f * f   # трава — секунд десять, густой лес — около минуты
	bt[i] = dur
	bmax[i] = dur
	act[act_n] = i
	act_n += 1
	ignited_total += 1
	_paint(i, 0.45, 0.0)
	_quiet = 0.0

func _finish(i: int) -> void:
	st[i] = 2
	bday[i] = float(main.day_count) + float(main.t_hours) / 24.0
	burnt_total += 1
	_paint(i, 1.0, 0.0)
	_burn_trees(i)

func _set_out(i: int) -> void:
	st[i] = 3
	bt[i] = 0.0
	_paint(i, 0.3, 0.0)

## Потушить клетку вручную (деревья целы).
func douse_cell(i: int) -> void:
	if st[i] != 1:
		return
	for k in act_n:
		if act[k] == i:
			act[k] = act[act_n - 1]
			act_n -= 1
			break
	_set_out(i)

func _burn_trees(i: int) -> void:
	var c := center_of(i)
	var gk := Vector2i(floori(c.x / 16.0), floori(c.z / 16.0))
	if not main.tree_grid.has(gk):
		return
	var x0 := c.x - CELL * 0.5
	var z0 := c.z - CELL * 0.5
	var tw = main.tools_world
	if tw == null:
		return
	for rec: Array in main.tree_grid[gk]:
		var t: Transform3D = rec[2]
		if t.origin.y < -100.0 or t.origin.x < x0 or t.origin.x >= x0 + CELL or t.origin.z < z0 or t.origin.z >= z0 + CELL:
			continue
		if tw.fells.has(int(rec[4])):
			continue
		tw._hide_tree(rec, false)
		_hid_trees = true

# ---------- карта гари ----------

func _paint(i: int, r: float, g: float) -> void:
	if burn_img == null:
		return
	var px := (i & (N - 1)) * 2
	var pz := (i >> 6) * 2
	var col := Color(r, g, 0.0, 1.0)
	burn_img.set_pixel(px, pz, col)
	burn_img.set_pixel(px + 1, pz, col)
	burn_img.set_pixel(px, pz + 1, col)
	burn_img.set_pixel(px + 1, pz + 1, col)
	_dirty = true

func _regrow() -> void:
	if burn_img == null:
		return
	var now := float(main.day_count) + float(main.t_hours) / 24.0
	for i in NN:
		if st[i] == 2:
			_paint(i, 1.0, clampf((now - bday[i]) / GROW_DAYS, 0.0, 1.0))

func _repaint_all() -> void:
	if burn_img == null:
		return
	burn_img.fill(Color(0, 0, 0, 1))
	var now := float(main.day_count) + float(main.t_hours) / 24.0
	for i in NN:
		match int(st[i]):
			1:
				_paint(i, 0.45, 0.0)
			2:
				_paint(i, 1.0, clampf((now - bday[i]) / GROW_DAYS, 0.0, 1.0))
			3:
				_paint(i, 0.3, 0.0)
	burn_tex.update(burn_img)
	_dirty = false

# ---------- герой, подсказки ----------

## Жар в точке: сумма по горящим клеткам в радиусе reach м от края клетки.
func heat_at(x: float, z: float, reach: float) -> float:
	if act_n == 0:
		return 0.0
	var heat := 0.0
	var ci := floori((x + half) / CELL)
	var cj := floori((z + half) / CELL)
	var r := int(ceil(reach / CELL)) + 1
	for jz in range(maxi(cj - r, 0), mini(cj + r, N - 1) + 1):
		for jx in range(maxi(ci - r, 0), mini(ci + r, N - 1) + 1):
			var i := jz * N + jx
			if st[i] != 1:
				continue
			var x0 := -half + float(jx) * CELL
			var z0 := -half + float(jz) * CELL
			var ddx := maxf(maxf(x0 - x, x - (x0 + CELL)), 0.0)
			var ddz := maxf(maxf(z0 - z, z - (z0 + CELL)), 0.0)
			var d := sqrt(ddx * ddx + ddz * ddz)
			if d < reach:
				heat += (1.0 - d / reach) * (0.45 + 0.55 * fuel[i])
	return minf(heat, 1.6)

func _say(key: String, text: String, secs: float) -> void:
	var now := Time.get_ticks_msec()
	if _cd.has(key) and now - int(_cd[key]) < int(secs * 1000.0):
		return
	_cd[key] = now
	main._say(text)

func _hero_pass(dt: float) -> void:
	var hp: Vector3 = main.hero.position
	nearest_d = 1e9
	nearest_cell = -1
	var sm := 0.0
	for k in 6:
		scare_cells[k] = -1
		scare_d[k] = 1e9
	for k in act_n:
		var i := act[k]
		var cx := -half + float(i & (N - 1)) * CELL + CELL * 0.5
		var cz := -half + float(i >> 6) * CELL + CELL * 0.5
		var d := sqrt((cx - hp.x) * (cx - hp.x) + (cz - hp.z) * (cz - hp.z))
		if d < nearest_d:
			nearest_d = d
			nearest_cell = i
		if d < 130.0:
			var q := 1.0 - d / 130.0
			sm += q * q * (0.25 + 0.75 * fuel[i]) * 0.35
		if d < 70.0:
			# 6 ближайших очагов — от них бегут звери
			var s := 0
			while s < 6 and scare_d[s] <= d:
				s += 1
			if s < 6:
				for m in range(5, s, -1):
					scare_d[m] = scare_d[m - 1]
					scare_cells[m] = scare_cells[m - 1]
				scare_d[s] = d
				scare_cells[s] = i
	var target := minf(sm, 1.0)
	smoke_near = lerpf(smoke_near, target, minf(1.0, dt * 0.8))
	if smoke_near < 0.005 and target <= 0.0:
		smoke_near = 0.0
	weather.smoke = smoke_near
	var heat := heat_at(hp.x, hp.z, 5.0)
	if float(main.hero.swimb) > 0.5:
		heat *= 0.1
	if main.camp != null and main.camp.cabin_ctl != null and main.camp.cabin_ctl.inside:
		var cur: Dictionary = main.camp.cabin_ctl.cur
		heat *= 1.0 if float(cur.get("burn", 0.0)) > 0.5 else 0.2
	heat_hero = heat
	if act_n > 0:
		_alerts(hp)
	if heat > 0.05 and dt <= 1.0 and not bool(main.creative_mode) and main.hero.state != "dead" and float(main.health) > 0.0:
		main.health = maxf(0.0, float(main.health) - 0.05 * heat * dt)
		var fc: Color = main.flash.color
		fc.a = maxf(fc.a, clampf(0.12 + heat * 0.18, 0.0, 0.4))
		main.flash.color = fc
		main.injuries["ожог"] = 30.0
		main.stamina = maxf(0.0, float(main.stamina) - 0.01 * dt)
		_say("heat", "Жар обжигает! Уходите от огня", 4.0)
		if float(main.health) <= 0.0:
			main._die("fire")
	elif smoke_near > 0.35 and dt <= 1.0 and not bool(main.creative_mode):
		main.stamina = maxf(0.0, float(main.stamina) - 0.004 * smoke_near * dt)

func _alerts(hp: Vector3) -> void:
	var d := nearest_d
	if d < 90.0:
		var c := center_of(nearest_cell)
		var toh := Vector2(hp.x - c.x, hp.z - c.z).normalized()
		var pushed := toh.dot(drift) > 0.4 and wind_v > 0.6
		_episode = true
		if d < 30.0:
			_say("close", "Огонь рядом! Бегите к воде или против ветра", 12.0)
		elif pushed:
			_say("wind", "Ветер несёт огонь к вам", 25.0)
		else:
			_say("near", "Лесной пожар близко. Расчистите полосу или уходите к реке", 40.0)
	elif not _episode and d < 300.0:
		_episode = true
		_say("far", "Вдали дым: лесной пожар", 1.0)

func _cool_episode(dt: float) -> void:
	if act_n == 0:
		_quiet += dt
		if _quiet > 120.0:
			_episode = false
	else:
		_quiet = 0.0

func _scare_animals() -> void:
	var an = main.get("animals")
	if an == null or act_n == 0:
		return
	for k in 6:
		var ci := scare_cells[k]
		if ci < 0:
			continue
		var c := center_of(ci)
		var marker: Node3D = _markers[_marker_i]
		_marker_i = (_marker_i + 1) % _markers.size()
		marker.position = c
		for a in an.near(c, 26.0):
			if a.dead or a.state == "flee" or a.state == "inlodge" or a.get("flying") == true:
				continue
			a._flee_from(marker, 8.0)

# ---------- постройки ----------

func _structures(dt: float) -> void:
	extra_n = 0
	var camp = main.camp
	if camp == null:
		return
	var creative: bool = bool(main.creative_mode)
	for s: Dictionary in camp.list.duplicate():
		var type := String(s["type"])
		var T: float = float(FLAMMABLE.get(type, 0.0))
		if T <= 0.0:
			continue
		if creative:
			s["burn"] = 0.0
			continue
		var p: Vector3 = s["pos"]
		var burn := float(s.get("burn", 0.0))
		var heat := heat_at(p.x, p.z, 7.0) if act_n > 0 else 0.0
		var m := 1.0
		if _covered(p.x, p.z):
			m *= 0.2
		if not s.has("wcool"):
			s["wcool"] = 0.4 if _water_near(p.x, p.z, 14.0) else 1.0
		m *= float(s["wcool"]) * (1.0 - 0.7 * wet_k) * (1.0 - 0.8 * rain_k)
		if burn >= 0.5:
			burn += dt / (T * 0.7) + heat * m * dt / T
			burn -= dt * 0.03 * rain_k
			if burn < 0.5:
				burn = 0.5
		elif heat * m > 0.02:
			burn += heat * m * dt / T
			if burn >= 0.2:
				_say("sf", "Постройка вот-вот загорится. Залейте водой", 30.0)
		else:
			burn = maxf(0.0, burn - dt * 0.01)
		s["burn"] = burn
		if burn >= 1.0:
			_burn_down(s)
		elif burn >= 0.4 and extra_n < 8:
			extra_pts[extra_n] = p + Vector3(0, 1.0, 0)
			extra_n += 1

func _water_near(x: float, z: float, r: float) -> bool:
	for a in 8:
		var an := float(a) * TAU / 8.0
		for rr: float in [r * 0.5, r]:
			if main.height(x + cos(an) * rr, z + sin(an) * rr) < main.WATER_Y - 0.05:
				return true
	return false

func _burn_down(s: Dictionary) -> void:
	var camp = main.camp
	var type := String(s["type"])
	if type == "cabin" and camp.cabin_ctl != null and camp.cabin_ctl.inside:
		camp.cabin_ctl.leave(true)
	main._say("Сгорело: %s. Всё внутри пропало" % String(camp.DEFS[type]["name"]).to_lower())
	var p: Vector3 = s["pos"]
	camp.remove(s)
	var i := idx_of(p.x, p.z)
	if i >= 0 and st[i] == 0 and _fuel(i) >= MIN_FUEL:
		_ignite(i)

## Ударить по постройке жаром напрямую (молния).
func hit_structure(pos: Vector3, r: float, amount: float) -> void:
	if main.camp == null or bool(main.creative_mode):
		return
	for s: Dictionary in main.camp.list:
		if float(FLAMMABLE.get(String(s["type"]), 0.0)) > 0.0 and Vector2(s["pos"].x - pos.x, s["pos"].z - pos.z).length() < r:
			s["burn"] = float(s.get("burn", 0.0)) + amount

## Искра от костра: в сушь и ветер горящий костёр у сухой травы может поджечь клетку.
func _camp_sparks(dt: float) -> void:
	if main.camp == null or dry_k < 0.45 or wind_v < 0.9 or bool(main.creative_mode):
		return
	for s: Dictionary in main.camp.list:
		if String(s["type"]) != "campfire" or not bool(s.get("lit", false)):
			continue
		var p: Vector3 = s["pos"]
		if _covered(p.x, p.z):
			continue
		var i := idx_of(p.x, p.z)
		if i >= 0 and st[i] == 0 and _fuel(i) >= 0.15 and rng.randf() < dt * 0.0006 * dry_k * wind_v:
			_ignite(i)
			main._say("Искра от костра подожгла сухую траву!")

# ---------- поджог (молния и прочее) ----------

## Попытка поджечь точку: шанс зависит от горючего, влажности и дождя. true — загорелось.
func ignite_at(pos: Vector3, strength: float) -> bool:
	_try_init()
	if not inited:
		return false
	var i := idx_of(pos.x, pos.z)
	if i < 0 or st[i] != 0:
		return false
	var f := _fuel(i)
	if f < MIN_FUEL:
		return false
	_climate()
	var warm := smoothstep(0.5, 6.0, float(weather.temp)) * (1.0 - smoothstep(0.0, 0.3, float(weather.snow)))
	var p := strength * clampf(f * 1.2, 0.0, 1.0) * (1.0 - 0.75 * wet_k) * (1.0 - 0.7 * rain_k) * warm
	if rng.randf() < p:
		_ignite(i)
		return true
	return false

## Принудительный поджог (тесты, отладка).
func force_ignite(x: float, z: float) -> bool:
	_try_init()
	var i := idx_of(x, z)
	if not inited or i < 0:
		return false
	if _fuel(i) < MIN_FUEL or st[i] != 0:
		return false
	_ignite(i)
	return true

# ---------- действия героя ----------

func _near_burning_struct() -> Dictionary:
	var camp = main.camp
	if camp == null:
		return {}
	var hp: Vector3 = main.hero.position
	for s: Dictionary in camp.list:
		if float(s.get("burn", 0.0)) >= 0.25 and Vector2(s["pos"].x - hp.x, s["pos"].z - hp.z).length() < 5.0:
			return s
	return {}

func _near_burning_cell() -> int:
	if act_n == 0:
		return -1
	var hp: Vector3 = main.hero.position
	var best := -1
	var bd := 3.5
	var ci := floori((hp.x + half) / CELL)
	var cj := floori((hp.z + half) / CELL)
	for jz in range(maxi(cj - 1, 0), mini(cj + 1, N - 1) + 1):
		for jx in range(maxi(ci - 1, 0), mini(ci + 1, N - 1) + 1):
			var i := jz * N + jx
			if st[i] != 1:
				continue
			var x0 := -half + float(jx) * CELL
			var z0 := -half + float(jz) * CELL
			var ddx := maxf(maxf(x0 - hp.x, hp.x - (x0 + CELL)), 0.0)
			var ddz := maxf(maxf(z0 - hp.z, hp.z - (z0 + CELL)), 0.0)
			var d := sqrt(ddx * ddx + ddz * ddz)
			if d < bd:
				bd = d
				best = i
	return best

func action_label() -> String:
	if not inited or main.hero == null or main.hero.state == "dead":
		return ""
	if not _near_burning_struct().is_empty():
		return "Тушить постройку"
	if _near_burning_cell() >= 0:
		return "Тушить огонь"
	if act_n > 0 and nearest_d < 90.0 and float(main.hero.swimb) < 0.3:
		return "Расчистить полосу"
	return ""

func do_action(lbl: String) -> bool:
	if lbl == "Расчистить полосу":
		var hp: Vector3 = main.hero.position
		add_break(hp.x, hp.z)
		main._say("Полоса расчищена: сухая трава и хворост убраны, огонь здесь не пройдёт")
		main.hero.land_t = 0.8
		main.hero.land_k = 0.6
		return true
	if lbl != "Тушить огонь" and lbl != "Тушить постройку":
		return false
	var power := 0.0
	if main.near_water(main.hero.position):
		power = 1.0
		main._say("Вы заливаете огонь водой")
	elif int(main.inv.get("water", 0)) > 0:
		main.inv["water"] = int(main.inv["water"]) - 1
		power = 0.8
		main._say("Вы плещете водой на огонь")
	else:
		for id: String in ["spruce_twigs", "branch"]:
			if int(main.inv.get(id, 0)) > 0:
				main.inv[id] = int(main.inv[id]) - 1
				power = 0.35
				main._say("Вы сбиваете пламя лапником")
				break
	if power <= 0.0:
		main._say("Нечем тушить: нужна вода рядом, глоток из кувшина или лапник")
		return true
	var s := _near_burning_struct()
	if lbl == "Тушить постройку" and not s.is_empty():
		s["burn"] = maxf(0.0, float(s["burn"]) - 0.45 * power)
	else:
		var i := _near_burning_cell()
		if i >= 0:
			if power >= 0.8:
				douse_cell(i)
			else:
				bt[i] -= bmax[i] * power
				if bt[i] <= 0.0:
					douse_cell(i)
	main.hero.land_t = 0.6
	main.hero.land_k = 0.5
	return true

# ---------- сохранение ----------

func to_save() -> Dictionary:
	var burnt: Array = []
	var days: Array = []
	var doused: Array = []
	var burning: Array = []
	for i in NN:
		match int(st[i]):
			1:
				burning.append([i, bt[i], bmax[i]])
			2:
				burnt.append(i)
				days.append(bday[i])
			3:
				doused.append(i)
	var sb: Array = []
	if main != null and main.camp != null:
		for s: Dictionary in main.camp.list:
			if float(s.get("burn", 0.0)) > 0.05:
				sb.append([float(s["pos"].x), float(s["pos"].z), float(s["burn"])])
	return {"burnt": burnt, "days": days, "doused": doused, "burning": burning, "breaks": breaks.duplicate(true),
		"sb": sb, "rng": rng.state, "episode": _episode,
		"storm": weather.storm.to_save() if weather != null and weather.storm != null else {},
		"events": weather.events.to_save() if weather != null and weather.events != null else {}}

func from_save(d: Dictionary) -> void:
	st.fill(0)
	bt.fill(0.0)
	bmax.fill(0.0)
	bday.fill(0.0)
	act_n = 0
	breaks = []
	for b in d.get("breaks", []):
		breaks.append([float(b[0]), float(b[1]), float(b[2])])
	var burnt: Array = d.get("burnt", [])
	var days: Array = d.get("days", [])
	for k in burnt.size():
		var i := int(burnt[k])
		if i >= 0 and i < NN:
			st[i] = 2
			bday[i] = float(days[k]) if k < days.size() else 0.0
	for v in d.get("doused", []):
		var i2 := int(v)
		if i2 >= 0 and i2 < NN:
			st[i2] = 3
	for e in d.get("burning", []):
		var i3 := int(e[0])
		if i3 >= 0 and i3 < NN:
			st[i3] = 1
			bt[i3] = float(e[1])
			bmax[i3] = float(e[2])
			act[act_n] = i3
			act_n += 1
	if d.has("rng"):
		rng.state = int(d["rng"])
	_episode = bool(d.get("episode", false))
	if weather != null:
		if weather.storm != null and d.has("storm"):
			weather.storm.from_save(d["storm"])
		if weather.events != null and d.has("events"):
			weather.events.from_save(d["events"])
	if main != null and main.camp != null:
		for e in d.get("sb", []):
			for s: Dictionary in main.camp.list:
				if absf(float(s["pos"].x) - float(e[0])) < 0.2 and absf(float(s["pos"].z) - float(e[1])) < 0.2:
					s["burn"] = float(e[2])
	# клетки с изменённым горючим: пересчитать при первом обращении
	fuel.fill(-1.0)
	_pf = 0
	_last_day = -1
	if inited:
		_post_load()
	else:
		_pending_post = true

func _post_load() -> void:
	_pending_post = false
	for i in NN:
		if st[i] == 2:
			_burn_trees(i)
		elif st[i] == 1:
			_fuel(i)
	if _hid_trees:
		_hid_trees = false
		main._update_near(true)
	_repaint_all()
