extends Node3D
## Этап 2: кусок тайги 512×512 м в стиле 4: рельеф с обрывами и рекой,
## деревья с ветками-геометрией и хвоей/листвой из текстур.

const SIZE := 512.0
const SEG := 384
const WATER_Y := -2.0
const CELL := 64.0
const MAP_SEED := 20261127 # fallback для старых сохранений
const STATION_SEED := 20261206   # «Станция» (gen_ver 5): единственная фиксированная карта 3×3 км
const HILL_SEED := 20261207      # «Холм» (gen_ver 6): осень, дождь, шоссе и 3,7 км грязи на вершину
const STATION_START := Vector3(0.0, 0.0, 1340.0)   # старт у южного края карты
var streamed := false      # gen_ver >= 5: рельеф и растительность кусками вокруг героя (world_scene.gd)
var wscene: Node3D
var station: Node3D        # station.gd: полярная станция (только «Станция»)
var veg_lite := false       # КамАЗ едет: чанки строятся облегчённо (мелкая растительность в 10 раз реже), зверей не заселяем
var route: Node3D          # route_sites.gd: места вдоль дороги, ЛЭП, вешки, знаки (только «Станция»)
const PENDING_SEED_PATH := "user://pending_world_seed.txt"
var map_seed: int = MAP_SEED
const MapFog := preload("res://scripts/map_fog.gd")
var fog                      # map_fog.gd: туман войны и карта (создаётся при первом открытии)
var _picked := {}            # подобранные ягоды, грибы, камни…: "x*10,z*10,вид" → true (не возвращаются после загрузки)
var _map_reveal_t := 0.0
const FOREST_DENSITY_MULTIPLIER := 1.7
const FOREST_DENSITY_V3 := 2.5   # gen_ver 3: ориентир плана — 2,5× прежней плотности
var eco   # ecology.gd (gen_ver >= 3)
const WorldFn := preload("res://scripts/world_fn.gd")
var wf   # world_fn.gd: функции крупного мира 10×10 км (gen_ver >= 4), иначе null
const FOREST_DENSITY_SPECIES := ["spruce", "pine", "birch", "larch", "aspen", "bare", "spruce_dead", "bush", "fern", "reeds", "moss", "flower", "twig", "berry", "bilberry", "mushroom", "fir", "cedar", "willow", "alder", "cherry", "rose", "horsetail", "hummock", "sedge", "juniper", "stlanik", "rowan", "anthill", "mossrock", "stump_rot", "stump_mush", "fungus_snag", "birch_dead", "mosslog", "ledum", "cloudberry", "cranberry", "cotton", "lingon", "ernik", "raspberry", "currant", "bells", "daisy", "angelica", "brushpile", "chanterelle", "cones"]

var n_hill := FastNoiseLite.new()
var n_cliff := FastNoiseLite.new()
var n_detail := FastNoiseLite.new()
var n_forest := FastNoiseLite.new()
var n_crag := FastNoiseLite.new()
var n_crag2 := FastNoiseLite.new()
var n_biome := FastNoiseLite.new()
var n_zone := FastNoiseLite.new()
var n_open := FastNoiseLite.new()
var n_wet := FastNoiseLite.new()
var n_glade := FastNoiseLite.new()
const RP := preload("res://scripts/river_path.gd")
const LightCalc := preload("res://scripts/light_calc.gd")
## Озёра: [x, z, радиус, м]. Вдали от русла и от старта.
const LAKES := [[-174.0, -112.0, 38.0], [148.0, 132.0, 41.0], [-92.0, 184.0, 32.0], [172.0, -176.0, 35.0]]
var LAKES_F := PackedFloat64Array([-174.0, -112.0, 38.0, 148.0, 132.0, 41.0, -92.0, 184.0, 32.0, 172.0, -176.0, 35.0])

var t_hours := 14.0   # старт днём на дороге: к вечеру начнётся буря
var day_count := 1   # концепт «метеостанция»: всегда зима (weather.winter_lock)
var day_factor := 1.0
var hero
var rig
var joy
var hud
var mission
var hunger := 0.85
var warmth := 0.8
var stamina := 1.0
var blockers := {}
var seats := {}
var act_btn: Button
var fps_lbl: Label
## true, когда мир, герой и интерфейс полностью построены (загрузка завершена)
var boot_done := false
## Потоковое хранилище состояния чанков (read_state/write_state). Мир сейчас строится целиком,
## поэтому оно не создаётся; world_tools проверяет его на null и работает через сохранение tools.hidden.
var chunk_stream: Object = null
var locations: Node3D = null
var swamp_air := 0.0   # 0..1: герой в болоте (плотная зеленовато-серая дымка)
var _fps_t := 0.0
var weather
var sfx
var feet
var terrain_mat: ShaderMaterial
var health := 1.0
var thirst := 0.9
var bleed := 0.0
var injuries := {}
var inv := {}
var resource_gained := {}
var worn: Dictionary = {}
var skis_on := false   # лыжи надеты (кнопка «Надеть лыжи»); иначе лежат в коробе / висят на спине
var creative_mode := false
var pickables := {}
var animals
var flash: ColorRect
var dead_lbl: Label
var dead_t := 0.0
var msg_t := 0.0
var msg := ""
var water_mat: ShaderMaterial
var beavers
var inventory  # короб: inventory.gd
var survival  # survival.gd: промокание, груз, подсказки, значки состояний
var ail  # health.gd: болезни и лечение (простуда, обморожение, отравление, заражение ран…)
var raft  # raft.gd: плот
var road  # road.gd: полевая дорога через лес
var vehicle  # vehicle.gd: КамАЗ-5350 с кунгом

## За рулём: лишние кнопки интерфейса скрываются (остаются педали, выход и руль-стик).
func driving_now() -> bool:
	return vehicle != null and vehicle.driving
var fishing  # fishing.gd: удочка и подлёдный лов
var preserve  # preserve.gd: порча мяса и рыбы
var garden  # garden.gd: огород (грядки, посев, урожай)
# --- tools: инструменты, валка, брёвна, копья (world_tools.gd) ---
var tools_world
var res_spots := {}      # клетка 8 м → [[позиция, вид]] — кусты, ягодники (нож, руки)
var fallen_spots := {}   # клетка 16 м → [{kind, mm, i, xf, a, b, r}] — бурелом под топор
var hunt  # --- hunt: туши, разделка, кровь, запах крови (hunt.gd) ---
var camp  # --- build: лагерь и постройки (structures.gd) ---
var tow  # --- tow: буксировка туши и саней верёвкой (tow.gd) ---
var combat  # --- combat: удары, прицел, стрелы (combat.gd) ---
# Player-controlled wilderness survival.

func _ready() -> void:
	# Видимый экран загрузки: генерация мира больше не должна выглядеть как зависание.
	var boot_ui := CanvasLayer.new()
	boot_ui.layer = 100
	boot_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(boot_ui)
	var boot_bg := ColorRect.new()
	boot_bg.color = Color(0.055, 0.075, 0.055, 0.94)
	boot_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	boot_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boot_ui.add_child(boot_bg)
	var boot_label := Label.new()
	boot_label.text = "TAIGA\nПодготовка мира…"
	boot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	boot_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	boot_label.add_theme_font_size_override("font_size", 34)
	boot_label.add_theme_color_override("font_color", Color(0.88, 0.91, 0.78))
	boot_ui.add_child(boot_label)
	_resolve_world_seed()
	_setup_noise()
	locations = preload("res://scripts/locations.gd").new()
	if gen_ver < 6:
		locations.plan(self)
	add_child(locations)
	weather = preload("res://scripts/weather.gd").new()
	weather.main = self
	weather.autumn_lock = gen_ver >= 6
	add_child(weather)
	_make_environment()
	boot_label.text = "TAIGA\nФормирование рельефа…"
	if streamed:
		# «Станция»: рельеф кусками вокруг героя (world_scene.gd), дорога и растительность — следующими этапами
		wscene = preload("res://scripts/world_scene.gd").new()
		wscene.name = "WorldScene"
		add_child(wscene)
		road = preload("res://scripts/road.gd").new()
		if gen_ver >= 6:
			road.generate_hill(self)
		else:
			road.generate_station(self)   # до рельефа: трасса, площадки, брод и насыпь вписываются в height()
		wscene.setup(self)
		await wscene.prime(_start_pos3(), boot_label)
		road.add_props(self)
	else:
		road = preload("res://scripts/road.gd").new()
		road.generate(self)   # до рельефа: полотно, брод и насыпь вписываются в height()
		await _make_terrain()
		_make_water()
		_make_edge_skirt()
		road.add_props(self)
	boot_label.text = "TAIGA\nСоздание леса и растительности…"
	if not streamed:
		await _scatter_all(boot_label)
	locations.build_props()
	grass_mesh_vars = [pv.tuft(1500), pv.tuft(1503, 1.3), pv.tuft(1504, 0.8)]
	hero = preload("res://scripts/hero.gd").new()
	hero.main = self
	add_child(hero)
	if gen_ver >= 6:
		mission = preload("res://scripts/hill_mission.gd").new()
		add_child(mission)
		mission.setup(self)
	feet = preload("res://scripts/footprints.gd").new()
	feet.main = self
	add_child(feet)
	hero.position = _find_start()
	# бобры: плотины, пруды и хатки (до зверей — бобров селят у хаток)
	beavers = preload("res://scripts/beavers.gd").new()
	beavers.main = self
	add_child(beavers)
	beavers.setup(hero.position)
	animals = preload("res://scripts/animals.gd").new()
	animals.main = self
	add_child(animals)
	animals.populate()
	await animals.populate_all(boot_label)
	sfx = preload("res://scripts/sfx.gd").new()
	sfx.main = self
	add_child(sfx)
	tools_world = preload("res://scripts/world_tools.gd").new()
	tools_world.main = self
	add_child(tools_world)
	# с собой только кремнёвый нож на поясе
	inv["knife"] = 1
	hero.tools.to_belt("knife")
	rig = preload("res://scripts/camera_rig.gd").new()
	rig.target = hero
	add_child(rig)
	rig.position = hero.position
	player_rig = hero
	var ui := CanvasLayer.new()
	add_child(ui)
	hud = preload("res://scripts/hud.gd").new()
	hud.anchor_right = 1.0
	hud.anchor_bottom = 1.0
	ui.add_child(hud)
	joy = preload("res://scripts/joystick.gd").new()
	joy.anchor_top = 1.0
	joy.anchor_bottom = 1.0
	joy.offset_left = 40.0
	joy.offset_right = 400.0
	joy.offset_top = -400.0
	joy.offset_bottom = -40.0
	ui.add_child(joy)
	act_btn = Button.new()
	act_btn.anchor_left = 1.0
	act_btn.anchor_right = 1.0
	act_btn.anchor_top = 1.0
	act_btn.anchor_bottom = 1.0
	act_btn.offset_left = -330.0
	act_btn.offset_right = -60.0
	act_btn.offset_top = -230.0
	act_btn.offset_bottom = -90.0
	act_btn.add_theme_font_size_override("font_size", 40)
	act_btn.focus_mode = Control.FOCUS_NONE
	act_btn.visible = false
	act_btn.pressed.connect(func(): hero.do_action())
	ui.add_child(act_btn)
	inventory = preload("res://scripts/inventory.gd").new()
	inventory.main = self
	ui.add_child(inventory)
	hud.setup(self)
	# --- hunt: разделка туш, кровь, запах крови (hunt.gd) ---
	hunt = preload("res://scripts/hunt.gd").new()
	hunt.main = self
	add_child(hunt)
	hunt.setup()
	# --- /hunt ---
	# --- combat: удары, прицел броска и лука, стрелы в звере (combat.gd) ---
	combat = preload("res://scripts/combat.gd").new()
	combat.main = self
	add_child(combat)
	combat.setup(ui)
	# --- /combat ---
	# --- build: лагерь, постройки, стройка (structures.gd + build_mode/cabin/camp_ui) ---
	camp = preload("res://scripts/structures.gd").new()
	camp.main = self
	add_child(camp)
	# --- /build ---
	# --- tow: туша и сани на верёвке (tow.gd) ---
	tow = preload("res://scripts/tow.gd").new()
	add_child(tow)
	tow.setup(self)
	# --- /tow ---
	
	fps_lbl = Label.new()
	fps_lbl.anchor_left = 0.0
	fps_lbl.anchor_right = 0.0
	fps_lbl.offset_left = 520.0
	fps_lbl.offset_right = 1000.0
	fps_lbl.offset_top = 14.0
	fps_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	fps_lbl.add_theme_font_size_override("font_size", 26)
	fps_lbl.add_theme_color_override("font_color", Color(0.85, 1.0, 0.8))
	fps_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	fps_lbl.add_theme_constant_override("outline_size", 6)
	fps_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(fps_lbl)
	fps_lbl.visible = true
	flash = ColorRect.new()
	flash.anchor_right = 1.0
	flash.anchor_bottom = 1.0
	flash.color = Color(0.6, 0.0, 0.0, 0.0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(flash)
	dead_lbl = Label.new()
	dead_lbl.anchor_right = 1.0
	dead_lbl.anchor_bottom = 1.0
	dead_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dead_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dead_lbl.add_theme_font_size_override("font_size", 64)
	dead_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	dead_lbl.add_theme_constant_override("outline_size", 10)
	dead_lbl.visible = false
	ui.add_child(dead_lbl)
	_update_sky()
	# --- core: настройки (качество, кадры, звук), сохранение, справочник, меню ---
	_core_setup(ui)
	# --- /core ---
	var _hx := OS.get_environment("CHIDE")
	if "s" in _hx:
		sun.shadow_enabled = false
	if "f" in _hx:
		env.fog_enabled = false
		env.volumetric_fog_enabled = false
	if "g" in _hx:
		for k in grass_cells:
			grass_cells[k].visible = false
	if "c" in _hx:
		for m in cliff_mmi:
			m.visible = false
	if "a" in _hx:
		animals.visible = false
	
	_update_near(true)
	# Grass cells are built incrementally by _process after the world becomes playable.
	# Do not synchronously prebuild the 5x5 ring here; it stalls the launch screen.
	# --- perf: PERF=1 — замер нагрузки без экрана (perf.gd) ---
	if OS.get_environment("PERF") != "":
		var pf: Node = preload("res://scripts/perf.gd").new()
		pf.set("main", self)
		add_child(pf)
	boot_ui.queue_free()
	if sfx != null and sfx.has_method("prewarm_async"):
		sfx.prewarm_async()
	if weather != null and weather.get("storm") != null:
		weather.storm._lazy()   # прогрев: свет/слои молнии создаются при загрузке, а не в момент первого удара
	boot_done = true


## Место КамАЗа: ровная точка в 7–16 м от старта героя, без препятствий и не у воды.
## Где поставить КамАЗ и куда он смотрит: на дороге в 14 м от старта, носом вдоль дороги.
func _start_pos3() -> Vector3:
	if gen_ver >= 6:
		return Vector3(Road.HILL_START.x, 0.0, Road.HILL_START.y)
	return STATION_START

func _car_pose() -> Array:
	if gen_ver >= 6:
		var hx := Road.HILL_START.x + 14.0
		return [Vector3(hx, 0.0, Road.zroad(hx) + 2.0), PI * 0.5 * 1.0 * -1.0]
	if streamed:
		var cz := STATION_START.z - 12.0
		return [Vector3(STATION_START.x + 4.0, 0.0, cz), 0.0]
	if road != null and road.dense.size() > 40:
		var rp: Dictionary = road.at(14)
		var q: Vector2 = rp["pos"]
		return [Vector3(q.x, 0.0, q.y), float(rp["yaw"])]
	return [_car_spot(), 0.6]

func _car_spot() -> Vector3:
	var o: Vector3 = hero.position
	for r in range(7, 40, 3):
		for k in 12:
			var a := TAU * float(k) / 12.0 + 0.8
			var x := o.x + cos(a) * float(r)
			var z := o.z + sin(a) * float(r)
			if absf(x) > world_half() - 30.0 or absf(z) > world_half() - 30.0:
				continue
			if ground_at(x, z) > WATER_Y + 0.6 and ground_normal(x, z).y > 0.97 and not blocked(x, z, 3.2, ground_at(x, z)):
				# КамАЗ длиной 7,7 м: оба конца и колёса тоже должны стоять на ровном и свободном месте (направление — как в setup, 0,6 рад)
				var ok := true
				for dz in [-4.4, 4.4]:
					var qx: float = x + sin(0.6) * dz
					var qz: float = z + cos(0.6) * dz
					if ground_at(qx, qz) < WATER_Y + 0.6 or ground_normal(qx, qz).y < 0.96 or blocked(qx, qz, 2.4, ground_at(qx, qz)):
						ok = false
				if ok:
					return Vector3(x, 0.0, z)
	return o + Vector3(8, 0, 0)

func _find_start() -> Vector3:
	if gen_ver >= 6:
		var sx := Road.HILL_START.x
		var sz := Road.zroad(sx) - 6.5
		return Vector3(sx, height(sx, sz), sz)
	if streamed:
		return Vector3(STATION_START.x, height(STATION_START.x, STATION_START.z), STATION_START.z)
	if road != null and road.dense.size() > 20:
		# старт — у обочины дороги, чуть в стороне от оси
		var rp: Dictionary = road.at(0)
		var d: Vector2 = rp["dir"]
		var q: Vector2 = rp["pos"] + Vector2(-d.y, d.x) * 4.2
		return Vector3(q.x, height(q.x, q.y), q.y)
	for r in range(0, 120, 3):
		for k in 16:
			var a := TAU * k / 16.0
			var x := cos(a) * r
			var z := sin(a) * r
			var y := height(x, z)
			if y > WATER_Y + 0.8 and normal_at(x, z).y > 0.93 and not blocked(x, z, 1.5):
				return Vector3(x, y, z)
	return Vector3(0, height(0, 0), 0)

func _add_blocker(x: float, z: float, r: float) -> void:
	var k := Vector2i(floori(x / 8.0), floori(z / 8.0))
	if not blockers.has(k):
		blockers[k] = []
	blockers[k].append(Vector3(x, z, r))

## Твёрдые тела, на которые можно встать: [вид, a, b, радиус, высота].
## 0 — купол камня (a — центр основания), 1 — бревно (ось a→b), 2 — пень-цилиндр.
var solids := {}

func _add_solid(sd: Array) -> void:
	var a: Vector3 = sd[1]
	var c := a
	var ext: float = sd[3] + 0.5
	if sd[0] == 1:
		var bb: Vector3 = sd[2]
		c = (a + bb) * 0.5
		ext += a.distance_to(bb) * 0.5
	for gx in range(floori((c.x - ext) / 8.0), floori((c.x + ext) / 8.0) + 1):
		for gz in range(floori((c.z - ext) / 8.0), floori((c.z + ext) / 8.0) + 1):
			var k := Vector2i(gx, gz)
			if not solids.has(k):
				solids[k] = []
			solids[k].append(sd)

## Лежащее бревно из экземпляра MultiMesh (мшистая валежина, валежник из GLB): капсула вдоль длинной оси меша.
func _add_log_solid(t: Transform3D, v: Array, kind: String) -> void:
	var bd: AABB = (v[0] as Mesh).get_aabb()
	var sc := t.basis.x.length()
	var along_x := bd.size.x >= bd.size.z
	var lng := bd.size.x if along_x else bd.size.z
	var shrt := bd.size.z if along_x else bd.size.x
	var rr := maxf(bd.size.y, shrt) * 0.5
	if kind == "mosslog":
		rr = float(v[2])
	var half := maxf(0.2, lng * 0.5 - rr * 0.5)
	var c := bd.get_center()
	var ay := bd.position.y + rr
	var da := Vector3(half, 0, 0) if along_x else Vector3(0, 0, half)
	var ca := Vector3(c.x, ay, c.z)
	_add_solid([1, t * (ca - da), t * (ca + da), rr * sc * 0.92, 0.0])

## Верх твёрдого тела в точке (или -1e9, если его нет).
func solid_top(x: float, z: float) -> float:
	var k := Vector2i(floori(x / 8.0), floori(z / 8.0))
	if not solids.has(k):
		return -1e9
	var best := -1e9
	for sd in solids[k]:
		var a: Vector3 = sd[1]
		var r: float = sd[3]
		match int(sd[0]):
			0:
				var d := Vector2(x - a.x, z - a.z).length()
				if d < r:
					best = maxf(best, a.y + float(sd[4]) * sqrt(1.0 - (d / r) * (d / r)))
			1:
				var bb: Vector3 = sd[2]
				var ab := Vector2(bb.x - a.x, bb.z - a.z)
				var t := clampf(Vector2(x - a.x, z - a.z).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
				var cp := a.lerp(bb, t)
				var d := Vector2(x - cp.x, z - cp.z).length()
				if d < r:
					best = maxf(best, cp.y + sqrt(r * r - d * d))
			2:
				if Vector2(x - a.x, z - a.z).length() < r:
					best = maxf(best, a.y + float(sd[4]))
	return best

## Высота опоры: земля или камень/бревно/пень сверху.
func ground_at(x: float, z: float) -> float:
	return maxf(height(x, z), solid_top(x, z))

## Высота, на которой стоят звери, туши и вещи: как ground_at, но на замёрзшей воде — поверхность льда
## (иначе они «проваливаются» на дно под лёд). Лёд держит при weather.ice >= 0.85, как для героя.
func stand_y(x: float, z: float) -> float:
	var g := ground_at(x, z)
	if weather != null and float(weather.ice) >= 0.85:
		var wl := water_level(x, z)
		if g < wl:
			return wl
	return g

## perf: опора по сетке рельефа (для зверей — в разы быстрее ground_at, совпадает с видимой землёй).
func ground_fast(x: float, z: float) -> float:
	return maxf(grid_height(x, z), solid_top(x, z))

func ground_normal(x: float, z: float) -> Vector3:
	var e := 0.3
	return Vector3(ground_at(x - e, z) - ground_at(x + e, z), 2.0 * e, ground_at(x, z - e) - ground_at(x, z + e)).normalized()

func _add_seat(p: Vector3, yaw: float) -> void:
	var k := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	if not seats.has(k):
		seats[k] = []
	seats[k].append([p, yaw])

## Ближайшее место, где можно сесть (в радиусе 1,5 м): [точка сиденья, поворот] или [].
func find_seat(p: Vector3) -> Array:
	var c := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	var best: Array = []
	var bd := 1.5 * 1.5
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not seats.has(k):
				continue
			for s in seats[k]:
				var sp: Vector3 = s[0]
				var dd := Vector2(sp.x - p.x, sp.z - p.z).length_squared()
				if dd < bd:
					bd = dd
					best = s
	return best

## Брёвна (твёрдые тела вида 1, радиус до LOG_CAP_RMAX) — капсулы вдоль оси: непроходимы, если верх бревна
## выше ног больше чем на LOG_STEP. fy — высота ног ходока; без неё (звери) блокирует всё бревно толще
## LOG_ANIMAL_R. Гребень бобровой плотины (r 1,2) — проходимая опора, не препятствие.
## Возвращает (dx, dz — куда выталкивать, глубина проникновения; 0 — свободно).
const LOG_STEP := 0.38
const LOG_CAP_RMAX := 0.8
const LOG_ANIMAL_R := 0.2

func _cap_pen(x: float, z: float, rad: float, fy: float) -> Vector3:
	var best := Vector3.ZERO
	# пустой плот на воде — твёрдое тело (повёрнутый прямоугольник)
	if raft != null and raft.has:
		best = raft.pen(x, z, rad)
	var k := Vector2i(floori(x / 8.0), floori(z / 8.0))
	if not solids.has(k):
		return best
	for sd in solids[k]:
		if int(sd[0]) != 1:
			continue
		var r: float = sd[3]
		if r > LOG_CAP_RMAX:
			continue
		var a: Vector3 = sd[1]
		var bb: Vector3 = sd[2]
		var abx := bb.x - a.x
		var abz := bb.z - a.z
		var t := clampf(((x - a.x) * abx + (z - a.z) * abz) / maxf(abx * abx + abz * abz, 0.001), 0.0, 1.0)
		var cx := a.x + abx * t
		var cz := a.z + abz * t
		var ddx := x - cx
		var ddz := z - cz
		var rr := r + rad
		var d2 := ddx * ddx + ddz * ddz
		if d2 >= rr * rr:
			continue
		if fy > 1e8:
			if r <= LOG_ANIMAL_R:
				continue
		elif a.y + (bb.y - a.y) * t + r - fy <= LOG_STEP:
			continue
		var d := sqrt(d2)
		if rr - d > best.z:
			best = Vector3(ddx / d, ddz / d, rr - d) if d > 0.001 else Vector3(1.0, 0.0, rr)
	return best

## Куда «перелезть» через бревно (ходок упёрся в него): точка на опоре за препятствием или INF.
## p — ноги, d — единичное горизонтальное направление шага. Перелезть можно, если верх выше ног на LOG_STEP..1,05 м.
func log_vault(p: Vector3, d: Vector3, rad: float) -> Vector3:
	var ahead := p + d * (rad + 0.25)
	var k := Vector2i(floori(ahead.x / 8.0), floori(ahead.z / 8.0))
	if not solids.has(k):
		return Vector3(INF, INF, INF)
	var rise := -1.0
	for sd in solids[k]:
		if int(sd[0]) != 1 or float(sd[3]) > LOG_CAP_RMAX:
			continue
		var a: Vector3 = sd[1]
		var bb: Vector3 = sd[2]
		var abx := bb.x - a.x
		var abz := bb.z - a.z
		var t := clampf(((ahead.x - a.x) * abx + (ahead.z - a.z) * abz) / maxf(abx * abx + abz * abz, 0.001), 0.0, 1.0)
		var dd := Vector2(ahead.x - (a.x + abx * t), ahead.z - (a.z + abz * t)).length()
		if dd < float(sd[3]) + rad:
			rise = maxf(rise, a.y + (bb.y - a.y) * t + float(sd[3]) - p.y)
	if rise <= LOG_STEP or rise > 1.05:
		return Vector3(INF, INF, INF)
	var s := 0.2
	while s <= 2.6:
		var q := p + d * s
		var gy := ground_at(q.x, q.z)
		if gy - p.y <= 0.8 and gy >= p.y - 1.2 and not blocked(q.x, q.z, rad, gy) and water_level(q.x, q.z) - gy < 0.5:
			return Vector3(q.x, gy, q.z)
		s += 0.15
	return Vector3(INF, INF, INF)

func blocked(x: float, z: float, rad: float, fy: float = 1e9) -> bool:
	if _cap_pen(x, z, rad, fy).z > 0.0:
		return true
	var c := Vector2i(floori(x / 8.0), floori(z / 8.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not blockers.has(k):
				continue
			for b in blockers[k]:
				var ddx: float = b.x - x
				var ddz: float = b.y - z
				var rr: float = b.z + rad
				if ddx * ddx + ddz * ddz < rr * rr:
					return true
	return false

## Глубина проникновения точки в самое глубокое препятствие, м (0 — свободно).
## Нужна, чтобы увязший в препятствии (кровать поставили на героя) мог выйти, а не стоял намертво.
func block_pen(x: float, z: float, rad: float, fy: float = 1e9) -> float:
	var c := Vector2i(floori(x / 8.0), floori(z / 8.0))
	var best := _cap_pen(x, z, rad, fy).z
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not blockers.has(k):
				continue
			for b in blockers[k]:
				var ddx: float = b.x - x
				var ddz: float = b.y - z
				var rr: float = b.z + rad
				var d2 := ddx * ddx + ddz * ddz
				if d2 < rr * rr:
					best = maxf(best, rr - sqrt(d2))
	return best

## Куда вытолкнуть точку из самого глубокого препятствия: (dx, dz — единичное направление, глубина).
func block_push(x: float, z: float, rad: float, fy: float = 1e9) -> Vector3:
	var c := Vector2i(floori(x / 8.0), floori(z / 8.0))
	var best := _cap_pen(x, z, rad, fy)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not blockers.has(k):
				continue
			for b in blockers[k]:
				var ddx: float = x - b.x
				var ddz: float = z - b.y
				var rr: float = b.z + rad
				var d2 := ddx * ddx + ddz * ddz
				if d2 < rr * rr:
					var d := sqrt(d2)
					if rr - d > best.z:
						best = Vector3(ddx / d, ddz / d, rr - d) if d > 0.001 else Vector3(1.0, 0.0, rr)
	return best

## Игра на телефоне и в окне: новая игра — карта «Станция». Автотесты (headless или SAVE_AUTO) остаются на прежних малых мирах,
## чтобы не ломать сценарии; «Станцию» они включают явно (STATION=1).
func _station_default() -> bool:
	return OS.get_environment("SAVE_AUTO") == "" and DisplayServer.get_name() != "headless"

func _resolve_world_seed() -> void:
	# Новый мир получает собственный seed; продолжение читает seed до генерации рельефа.
	gen_ver = GEN_VER
	if OS.get_environment("HILL") != "":
		gen_ver = 6
		map_seed = HILL_SEED
		streamed = true
		return
	if OS.get_environment("STATION") != "":
		gen_ver = 5
		map_seed = STATION_SEED
		streamed = true
		return
	if FileAccess.file_exists(PENDING_SEED_PATH):
		var pending := FileAccess.open(PENDING_SEED_PATH, FileAccess.READ)
		if pending != null:
			map_seed = int(pending.get_as_text().strip_edges())
			pending.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PENDING_SEED_PATH))
		if map_seed != 0:
			if _station_default():
				# «Холм»: новая игра всегда на единственной фиксированной карте (случайные миры отменены)
				gen_ver = 6
				map_seed = HILL_SEED
				streamed = true
			return
	var creative_selected := false
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		creative_selected = bool(cfg.get_value("game", "creative_mode", false))
	var save_path := "user://creative_save.json" if creative_selected else "user://save.json"
	if FileAccess.file_exists(save_path):
		var sf := FileAccess.open(save_path, FileAccess.READ)
		if sf != null:
			var parsed: Variant = JSON.parse_string(sf.get_as_text())
			sf.close()
			if parsed is Dictionary:
				var md: Dictionary = (parsed as Dictionary).get("main", {})
				if md.has("map_seed"):
					map_seed = int(md["map_seed"])
					gen_ver = int(md.get("gen_ver", 1))   # сохранение без gen_ver — прежняя раскладка леса
					streamed = gen_ver >= 5
					return
	if _station_default():
		gen_ver = 6
		map_seed = HILL_SEED
		streamed = true
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	map_seed = int(rng.randi() & 0x7fffffff)
	if map_seed == 0:
		map_seed = MAP_SEED

func fog_map():
	if fog == null:
		fog = MapFog.new()
		fog.setup(self)
	return fog

func _reveal_map_area() -> void:
	# Туман войны: открываем клетки 8 м вокруг героя (map_fog.gd)
	if hero == null or streamed or terrain_hs.is_empty():
		return
	fog_map().reveal(hero.position)

## Половина размера мира, м: 256 для gen_ver <= 3 (мир 512 м), 5000 для gen_ver >= 4 (10×10 км).
func map_size() -> float:
	return world_half() * 2.0

func world_half() -> float:
	return wf.half if wf != null else SIZE * 0.5

## Мягкая граница мира: 0 в глубине, 1 у самого края (последние ~30 м — непролазный бурелом и туман).
func edge_k(x: float, z: float) -> float:
	if wf != null:
		return wf.edge_k(x, z)
	var e := maxf(absf(x), absf(z))
	return smoothstep(SIZE * 0.5 - 48.0, SIZE * 0.5 - 12.0, e)

func _setup_noise() -> void:
	n_hill.seed = map_seed + 1640; n_hill.frequency = 0.004; n_hill.fractal_octaves = 4
	n_cliff.seed = map_seed + 77; n_cliff.frequency = 0.0045; n_cliff.fractal_octaves = 2
	n_detail.seed = map_seed + 5; n_detail.frequency = 0.05; n_detail.fractal_octaves = 3
	n_crag.seed = map_seed + 31; n_crag.frequency = 0.16; n_crag.fractal_octaves = 4
	n_crag2.seed = map_seed + 32; n_crag2.frequency = 0.55; n_crag2.fractal_octaves = 2
	n_biome.seed = map_seed + 4242; n_biome.frequency = 0.0042; n_biome.fractal_octaves = 2
	n_forest.seed = map_seed + 909; n_forest.frequency = 0.02; n_forest.fractal_octaves = 3
	n_zone.seed = map_seed + 2024; n_zone.noise_type = FastNoiseLite.TYPE_CELLULAR; n_zone.frequency = 0.018
	n_zone.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE; n_zone.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_open.seed = map_seed + 313; n_open.frequency = 0.0055; n_open.fractal_octaves = 2
	n_wet.seed = map_seed + 777; n_wet.frequency = 0.007; n_wet.fractal_octaves = 3
	n_glade.seed = map_seed + 555; n_glade.frequency = 0.011; n_glade.fractal_octaves = 2
	wf = null
	if gen_ver >= 4:
		wf = WorldFn.new()
		wf.setup(map_seed, 1500.0 if gen_ver >= 5 else WorldFn.HALF)

## Уровень воды в точке: у бобровых плотин выше (пруд) или ниже (после плотины).
func water_level(x: float, z: float) -> float:
	return WATER_Y + flood_h + (beavers.level_off(x, z) if beavers != null else 0.0)

## Весеннее половодье: уровень рек выше на f * FLOOD_MAX; гладь, дно у берега и бобровые полосы поднимаются вместе.
const FLOOD_MAX := 0.35
var flood_h := 0.0
var water_plane: MeshInstance3D
func set_flood(f: float) -> void:
	var h := clampf(f, 0.0, 1.0) * FLOOD_MAX
	if absf(h - flood_h) < 0.002:
		return
	flood_h = h
	if water_plane != null:
		water_plane.position.y = WATER_Y + h
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("water_y", WATER_Y + h)
	if beavers != null:
		for n: Node3D in beavers.strip_nodes:
			n.position.y = WATER_Y + h


## Расстояние до русла по нормали к оси (на крутой излучине река не сужается).
func river_dist(x: float, z: float) -> float:
	var d: float = RP.dzc(x, map_seed)
	return absf(z - RP.zc(x, map_seed)) / sqrt(1.0 + d * d)

## 1 в центре озера, плавно к 0 у берега.
func lake_k(x: float, z: float) -> float:
	var k := _old_lake_k(x, z)
	if wf != null and wf.far_k(x, z) > 0.0:
		k = maxf(k, wf_water(x, z).x)
	return k

func _old_lake_k(x: float, z: float) -> float:
	# плоский массив (x, z, r подряд): функцию зовут рабочие потоки генерации чанков, вложенные Array там небезопасны
	var k := 0.0
	var i := 0
	while i < LAKES_F.size():
		var lx: float = LAKES_F[i]
		var lz: float = LAKES_F[i + 1]
		var d := Vector2(x - lx, z - lz).length()
		var r: float = LAKES_F[i + 2] * (1.0 + n_detail.get_noise_2d(x * 0.6 + lx, z * 0.6) * 0.35)
		k = maxf(k, 1.0 - smoothstep(r * 0.55, r, d))
		i += 3
	return k

## gen_ver >= 4: Vector2(глубина чаши, маска близости воды) от больших озёр, прудов, болотных озерец и ручьёв.
func wf_water(x: float, z: float) -> Vector2:
	var a: Vector2 = wf.lakes(x, z)
	var c: Vector2 = wf.creeks_k(x, z, RP.zc(x, map_seed))
	return Vector2(maxf(a.x, c.x), maxf(a.y, c.y))

## Болотистость низины (0..1): плоская мочажинная равнина с озерками.
func wet_k(x: float, z: float, h: float) -> float:
	var nw := n_wet.get_noise_2d(x, z)
	if wf != null:
		nw += wf.region_wet(x, z) * 0.32
	return clampf((WATER_Y + 4.0 - h) / 3.0, 0.0, 1.0) * smoothstep(-0.08, 0.3, nw)

## Особые участки леса (ячейки ~90 м): 0 обычный, 1 гарь, 2 болото, 4 бурелом.
## Каменный биом удалён: отдельные скалы и валуны размещаются по уклону и геологии локально.
func zone(x: float, z: float) -> int:
	var jx := x + n_detail.get_noise_2d(x * 0.7, z * 0.7) * 9.0
	var jz := z + n_detail.get_noise_2d(z * 0.7 + 50.0, x * 0.7) * 9.0
	var v := n_zone.get_noise_2d(jx, jz)
	if v < -0.86:
		return 1
	# болото — отдельная местность в низине, а не полоса по любому берегу
	# perf: height() (≈15 вызовов шума) считается только там, где она решает исход (v < -0.5);
	# раньше — на каждый вызов zone()/swamp_depth_at() у каждого зондирования зверей
	if v < -0.5 and height(x, z) < WATER_Y + 4.5:
		return 2
	if v > 0.2 and v < 0.3:
		return 4
	return 0

## Глубина трясины: только заболоченная зона; неоднородные окна топкого грунта.
## Возвращает глубину потенциального провала в метрах (0..1.45), не подменяя уровень воды.
func swamp_depth_at(x: float, z: float) -> float:
	if road != null and road.on and road.dist(x, z) < road.HALF_W + 3.0:
		return 0.0      # насыпь дороги держит
	if zone(x, z) != 2:
		return 0.0
	# Топь — только в настоящем болоте (мочажинная низина), а не на берегу: у русла, у озёр и в полосе
	# размыва берега (река вырезана до ~26 м от оси) грунт держит; на плотинах, мостках и под любой
	# постройкой пол твёрдый (насыпь), провалиться в него нельзя.
	var bank := smoothstep(26.0, 38.0, river_dist(x, z))
	if bank > 0.0 and lake_k(x, z) > 0.0:
		return 0.0
	if bank <= 0.0:
		return 0.0
	if beavers != null:
		for c: Dictionary in beavers.colonies:
			var cp: Vector3 = c["c"]
			if Vector2(x - cp.x, z - cp.z).length() < 38.0:
				return 0.0   # плотина, хатка и их берега: грунт утоптан и подсыпан
	var h0 := height(x, z)
	var mire := smoothstep(0.12, 0.4, wet_k(x, z, h0))
	if mire <= 0.0:
		return 0.0
	if solid_top(x, z) > h0 + 0.12 or (camp != null and camp.overlaps(x, z, 0.3)):
		return 0.0
	var wet := smoothstep(-0.25, 0.42, n_wet.get_noise_2d(x * 0.72 + 137.0, z * 0.72 - 91.0))
	var pockets := smoothstep(-0.18, 0.5, n_detail.get_noise_2d(x * 0.42 - 53.0, z * 0.42 + 211.0))
	var low := clampf((WATER_Y + 3.8 - h0) / 3.2, 0.0, 1.0)
	var depth := (0.18 + wet * 0.72 + pockets * 0.38) * low * bank * mire
	# Дождь насыщает торф водой и усиливает провал; в устойчивый мороз
	# промёрзшая корка частично держит вес, но не превращает болото в сухую землю.
	if weather != null:
		depth *= 1.0 + clampf(weather.wet, 0.0, 1.0) * 0.18
		if weather.temp < -2.0:
			depth *= 1.0 - (1.0 - smoothstep(-12.0, -2.0, weather.temp)) * clampf(weather.snow, 0.0, 1.0) * 0.32
	return clampf(depth, 0.0, 1.45)

func biome(x: float, z: float) -> float:
	return clampf(n_biome.get_noise_2d(x, z) * 2.2, -1.0, 1.0)

## Рельеф: пологие холмы и редкие отвесные скальные уступы 5–20 м.
## Уступ — уровень шума n_cliff; линия рвётся мелким шумом, поэтому край неровный.
func cliff_k(x: float, z: float) -> float:
	var c := n_cliff.get_noise_2d(x, z) + n_crag.get_noise_2d(x * 0.35, z * 0.35) * 0.03 + n_crag2.get_noise_2d(x, z) * 0.004
	# отвесные скалы — редкость (≈3% карты; раньше порог 0,34 отдавал им ≈15%)
	var sharp := smoothstep(0.56, 0.575, c)
	# с части сторон уступ переходит в пологий подъём — наверх можно зайти
	var soft := smoothstep(0.36, 0.58, c)
	var g := smoothstep(-0.15, 0.15, n_biome.get_noise_2d(x * 2.3 - 500.0, z * 2.3))
	return lerpf(soft, sharp, g)

func cliff_h(x: float, z: float) -> float:
	return 5.0 + 15.0 * clampf(n_biome.get_noise_2d(x * 0.7 + 300.0, z * 0.7) * 1.4 + 0.5, 0.0, 1.0)

func height(x: float, z: float) -> float:
	var rocky := clampf(biome(x, z), 0.0, 1.0)
	var h := n_hill.get_noise_2d(x, z) * (3.0 + rocky * 2.0) + n_detail.get_noise_2d(x, z) * 0.35 + 2.5
	h += cliff_k(x, z) * cliff_h(x, z) * (0.3 if gen_ver >= 6 else 1.0)
	if gen_ver >= 6:
		h += hill_bump(x, z)
	h = maxf(h, WATER_Y + 0.6 + n_detail.get_noise_2d(x * 0.5, z * 0.5) * 0.3)
	var lk_new := 0.0
	var rdist := -1.0
	if wf != null and (wf.far_k(x, z) > 0.0 or wf.wall_k(x, z) > 0.0):
		var ww := wf_water(x, z)
		rdist = river_dist(x, z)
		lk_new = ww.x
		if gen_ver < 6:   # у «Холма» нет хребтов и стен: подъём задаёт только hill_bump
			h += wf.relief(x, z, maxf(ww.y, 1.0 - smoothstep(40.0, 220.0, rdist)), road.corridor_k(x, z) if road != null else 0.0)
	# «Холм»: реки, болота и озёра только на низине у шоссе — на склоне они вырезали бы каньоны
	var lowk := 1.0 if gen_ver < 6 else 1.0 - smoothstep(6.0, 20.0, hill_bump(x, z))
	# болотистая низина: ровная мочажина чуть выше воды, в ней озерки-окна
	var wk := wet_k(x, z, h) * lowk
	if wk > 0.0:
		h = lerpf(h, WATER_Y + 0.5 + n_detail.get_noise_2d(x * 0.8, z * 0.8) * 0.12, wk * 0.85)
		h = lerpf(h, WATER_Y - 0.9, smoothstep(-0.18, 0.08, n_detail.get_noise_2d(x * 0.25 + 90.0, z * 0.25)) * wk)
	h = lerpf(h, WATER_Y - 2.2, maxf(_old_lake_k(x, z), lk_new) * lowk)
	var r := (1.0 - smoothstep(7.0, 26.0, rdist if rdist >= 0.0 else river_dist(x, z))) * lowk
	h = lerpf(h, WATER_Y - 2.5, r)
	if gen_ver >= 6:
		var fk := Road.road_flat_k(x, z)
		if fk > 0.0:
			# шоссе вдоль южной части карты: ровная полоса без воды и хребтов
			h = lerpf(h, 2.5 + n_hill.get_noise_2d(x * 0.2, z * 0.2) * 0.8, fk)
	if road != null and road.on:
		h = road.mod_h(x, z, h)
	return h

## «Холм»: степень размокания грунта 0…1 (шоссе — 0, лесная колея — 0,5, ямы — до 1).
func hill_mud(x: float, z: float) -> float:
	var pv := Road.paved_k(x, z)
	if pv > 0.5:
		return 0.0
	return maxf(0.55, road.pit_k(x, z))

## «Холм»: большой пологий холм с поляной на вершине (центр — Road.HILL_TOP), подъём ≈130 м на 3,7 км пути.
func hill_bump(x: float, z: float) -> float:
	var dx := x - Road.HILL_TOP.x
	var dz := z - Road.HILL_TOP.y
	return 130.0 * exp(-(dx * dx + dz * dz) / (2.0 * 900.0 * 900.0))

func normal_at(x: float, z: float) -> Vector3:
	var e := 1.0
	return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

func forest_density(x: float, z: float) -> float:
	var b := biome(x, z)
	var d := n_forest.get_noise_2d(x, z) * 1.6 + 0.55
	if b > 0.0:
		d -= b * 0.75
	else:
		d += b * 0.5
	# густая тайга ↔ редколесье: широкое пятно открытости; поляны — округлые просветы
	d += n_open.get_noise_2d(x, z) * 0.55
	d *= 1.0 - smoothstep(0.5, 0.62, n_glade.get_noise_2d(x, z)) * 0.92
	if wf != null and wf.far_k(x, z) > 0.0:
		var ww := wf_water(x, z)
		var wm := maxf(ww.y, 1.0 - smoothstep(40.0, 220.0, river_dist(x, z)))
		d += wf.forest_adjust(x, z, wf.relief(x, z, wm))
	if locations != null:
		d *= 1.0 - locations.clear_k(x, z) * 0.97
	if gen_ver >= 6:
		# густой смешанный лес вдоль подъёма, просвет шоссе и открытая поляна на вершине
		d = maxf(d, 0.5)
		var tp := Vector2(x - Road.HILL_TOP.x, z - Road.HILL_TOP.y).length()
		d *= smoothstep(70.0, 135.0, tp)
		d *= smoothstep(11.0, 19.0, absf(z - Road.zroad(x))) if absf(x) < 1450.0 else 1.0
	return clampf(d, 0.0, 1.0)

var sky_mat: ShaderMaterial
var env: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D

func _make_environment() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	# небо меняется медленно: радиансу не нужно перерисовываться каждый кадр
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	# быстрый фильтр (как выбирал AUTOMATIC при TIME в шейдере), но карта пересчитывается только при смене параметров неба (4 Гц), а не каждый кадр
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env = Environment.new()
	# трава вокруг героя (клетки 3×3 по 32 м) вырастает между 20 и 32 м
	pv.mats["tuft"].set_shader_parameter("grass_r", 34.0)
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# рассеянный свет — цвет неба, считаем сами (дешевле, чем свёртка неба на телефоне)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.98
	env.tonemap_white = 1.6
	env.fog_enabled = true
	env.fog_density = 1.0
	# дымка по глубине: дальний лес растворяется раньше, чем кончается дальность видимости
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 40.0
	env.fog_depth_end = 120.0
	env.fog_depth_curve = 1.6
	env.fog_sky_affect = 0.55
	env.fog_sun_scatter = 0.25
	# лёгкое свечение светлых мест (солнце в каплях, снег, закат)
	env.glow_enabled = false
	env.glow_intensity = 0.0
	env.glow_strength = 0.9
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(0, 0.0)
	env.set_glow_level(1, 0.0)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.6)
	env.set_glow_level(4, 0.3)
	env.adjustment_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 24.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_blur = 1.2
	sun.light_cull_mask = 1   # слой 2 — внутренняя локация избы: солнце и луна её не освещают
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.62, 0.95)
	moon.rotation_degrees = Vector3(-48, 200, 0)
	moon.light_cull_mask = 1
	add_child(moon)
	_update_sky()

## Время суток и года: солнце, луна, цвета неба, рассеянный свет, дымка, туман в низинах,
## цветокоррекция по сезону и погоде, свет факела у героя.
var _stars_on := false
var _star_clock := 0.0
var _star_acc := 0.0

func _update_sky() -> void:
	var e := sin((t_hours / 24.0) * TAU - PI * 0.5)
	var d := smoothstep(-0.05, 0.25, e)
	var dusk := clampf(1.0 - absf(e) * 4.0, 0.0, 1.0)
	var lowsun := 1.0 - smoothstep(0.02, 0.45, e)
	var cl: float = weather.cloud if weather != null else 0.0
	var wet_air: float = weather.precip if weather != null else 0.0
	var fogv: float = weather.fogv if weather != null else 0.0
	var mist: float = weather.mist if weather != null else 0.0
	# сезон: 0 осень, 1 зима, 2 весна, 3 лето; летом солнце выше и теплее, зимой низкое и бледное
	var yp: float = weather.year_pos() if weather != null else 0.0
	var summer := clampf(cos((yp - 0.875) * TAU) * 0.5 + 0.5, 0.0, 1.0)
	var winter := clampf(cos((yp - 0.375) * TAU) * 0.5 + 0.5, 0.0, 1.0)
	var autumn: float = weather.autumn * (1.0 - winter) if weather != null else 0.0
	var snow_cov: float = weather.snow if weather != null else 0.0
	# луна: фаза по дню (цикл 12 суток), освещённая доля задаёт свет ночью
	var moon_ph: float = LightCalc.moon_phase(day_count, t_hours)
	var moon_k: float = LightCalc.moon_illum(moon_ph)
	var lc: Dictionary = LightCalc.calc(e, cl, fogv, snow_cov, lamp_lit, moon_k, wet_air)
	var sk: float = lc["snow_k"]
	var max_elev := lerpf(34.0, 64.0, summer)
	var elev := clampf(e, 0.0, 1.0) * max_elev + 5.0
	sun.rotation_degrees = Vector3(-elev, 40.0 + (t_hours - 12.0) * 15.0, 0)
	sun.light_energy = lc["sun"]
	var noon := Color(1.0, 0.95, 0.86).lerp(Color(0.95, 0.96, 1.0), winter * 0.6)
	sun.light_color = Color(1.0, 0.52, 0.27).lerp(Color(1.0, 0.76, 0.52), smoothstep(0.0, 0.2, e)).lerp(noon, smoothstep(0.18, 0.5, e))
	# пасмурно: холодный рассеянный свет вместо тёплого прямого
	sun.light_color = sun.light_color.lerp(Color(0.8, 0.87, 1.0), clampf(cl * 0.8 + wet_air * 0.2, 0.0, 0.85))
	sun.visible = e > -0.02
	# в пасмурную погоду тени мягкие и бледные, ясным днём — чёткие
	# тени мягче: днём в лесу тень пропускает часть рассеянного света (раньше — чёрные пятна)
	sun.shadow_opacity = clampf(0.8 - cl * 0.5 - fogv * 0.3 - wet_air * 0.2, 0.2, 0.8)
	sun.shadow_blur = lerpf(0.8, 3.2, clampf(cl + fogv * 0.5, 0.0, 1.0))
	moon.light_energy = lc["moon"]
	moon.visible = d < 0.98 and float(lc["moon"]) > 0.005
	# луна противоположна солнцу, ночью высоко (ниже 20° свет скользил бы по земле)
	var moon_elev := 22.0 + clampf(-e, 0.0, 1.0) * 40.0
	moon.rotation_degrees = Vector3(-moon_elev, 40.0 + (t_hours - 12.0) * 15.0 + 180.0, 0)
	sky_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	sky_mat.set_shader_parameter("sun_color", sun.light_color)
	sky_mat.set_shader_parameter("sun_k", clampf(1.0 - cl * 0.85, 0.0, 1.0) * (1.0 - fogv * 0.6) * smoothstep(-0.05, 0.1, e))
	sky_mat.set_shader_parameter("moon_dir", moon.global_transform.basis.z)
	sky_mat.set_shader_parameter("moon_phase", moon_ph)
	sky_mat.set_shader_parameter("moon_k", (1.0 - d) * (1.0 - cl * 0.8) * (1.0 - fogv * 0.7) * (0.35 + 0.65 * moon_k) * (1.0 - 0.5 * wet_air))
	var star_k: float = (1.0 - smoothstep(0.0, 0.7, d)) * (1.0 - cl * 0.95) * (1.0 - fogv) * (1.0 - wet_air) * (1.0 - 0.75 * moon_k)
	sky_mat.set_shader_parameter("star_k", star_k)
	_stars_on = star_k > 0.001
	var day_top := Color(0.31, 0.41, 0.53).lerp(Color(0.42, 0.48, 0.56), winter * 0.5)
	var day_hor := Color(0.58, 0.62, 0.64)
	var night_top := Color(0.012, 0.022, 0.055)
	var night_hor := Color(0.04, 0.06, 0.11)
	var top := night_top.lerp(day_top, d).lerp(Color(0.28, 0.3, 0.46), dusk * 0.55)
	var hor := night_hor.lerp(day_hor, d).lerp(Color(0.95, 0.56, 0.32), dusk * 0.75)
	var grey := Color(0.5, 0.53, 0.56) * (0.12 + d * 0.88)
	top = top.lerp(grey, cl * 0.8)
	hor = hor.lerp(grey.lightened(0.15), cl * 0.6)
	sky_mat.set_shader_parameter("top_color", top)
	sky_mat.set_shader_parameter("horizon_color", hor)
	sky_mat.set_shader_parameter("ground_horizon_color", hor.darkened(0.15))
	sky_mat.set_shader_parameter("ground_bottom_color", hor.darkened(0.6))
	sky_mat.set_shader_parameter("sun_angle_max", lerpf(25.0, 8.0, cl))
	# дымка: тёплая к закату, сизая днём, тёмно-синяя ночью; в дождь и туман светлее и серее
	var haze := hor.lerp(top, 0.25).darkened(0.05)
	haze = haze.lerp(Color(0.62, 0.65, 0.67) * (0.15 + d * 0.85), maxf(maxf(fogv, wet_air), mist * 0.6) * 0.5)
	env.fog_light_color = haze
	# закатное солнце «зажигает» дымку: золотой воздух в лесу, длинные светлые полосы между стволами
	env.fog_sun_scatter = (0.18 + lowsun * 0.55) * d * (1.0 - cl) + dusk * 0.3
	# рассеянный свет: днём от неба (голубой сверху + зелёный отсвет леса), ночью — лунный сизый
	var amb_day := top.lerp(hor, 0.45).lerp(Color(0.5, 0.58, 0.42), 0.18)
	# золотой час: рассеянный свет тёплый, тени остаются холодными за счёт цвета неба — контраст тёплого и холодного
	amb_day = amb_day.lerp(Color(0.62, 0.45, 0.34), lowsun * d * 0.55 * (1.0 - cl))
	# пасмурно: рассеянный свет холодный и серый (нет прямого тёплого)
	amb_day = amb_day.lerp(Color(0.52, 0.6, 0.7), clampf(cl * 0.6 + wet_air * 0.3, 0.0, 0.7))
	var amb_night := Color(0.24, 0.3, 0.5)
	env.ambient_light_color = amb_night.lerp(amb_day, d)
	env.ambient_light_energy = lc["ambient"]
	# цветокоррекция: осень теплее и насыщеннее, зима и дождь — приглушённее, ночь — бледнее
	env.adjustment_saturation = clampf(0.86 + autumn * 0.02 + summer * 0.03 - winter * 0.12 - wet_air * 0.14 - fogv * 0.1 - (1.0 - d) * 0.2 * (1.0 - 0.6 * sk), 0.6, 1.2)
	# контраст 1,10 обрезал в ноль каналы тёмной зелени (пиксели вида 0,50,0): тени становились чёрными пятнами
	env.adjustment_contrast = 1.0 + lowsun * d * 0.03 - fogv * 0.03
	env.adjustment_brightness = lc["brightness"]
	# экспозиция: цель по свету и снегу; глаз подстраивается к ней плавно (_process), у огня зрачок сужается
	var bright_src := 1.0 if lamp_lit else (_fire_near(7.0) * 0.8)
	_exp_target = clampf(float(lc["exposure"]) * (1.0 - 0.22 * (1.0 - d) * bright_src), EXP_MIN, EXP_MAX)
	if _exp_cur < 0.0:
		_exp_cur = _exp_target
		env.tonemap_exposure = _exp_cur
	RenderingServer.global_shader_parameter_set("sky_light", float(lc["sky_light"]))
	env.glow_hdr_threshold = lc["glow_threshold"]
	# свечение: лампы, огонь и закат мягко «цветут»; днём выключено ради скорости
	var glow_k := clampf((1.0 - d) * 1.2 + dusk * 0.8 + lowsun * d * 0.25, 0.0, 1.0)
	env.glow_enabled = glow_k > 0.05
	env.glow_intensity = 0.55 * glow_k
	env.glow_bloom = 0.04 * glow_k
	_update_vignette(d, cl, fogv)
	if weather != null:
		# глубинная дымка: в тумане и дождь начинается ближе и гуще
		# камера ниже — видно дальше: дымка ближе, чтобы дальний край мира не появлялся на глазах
		var low: float = clampf((45.0 - float(rig.pitch)) / 20.0, 0.0, 1.0) if rig != null else 0.0
		env.fog_depth_begin = 40.0 - low * 14.0 - fogv * 32.0 - wet_air * 12.0 - mist * 7.0
		env.fog_depth_end = 118.0 - low * 20.0 - fogv * 58.0 - wet_air * 22.0
		# туман в низинах: высотная дымка над рекой и в лощинах (утром и после дождя)
		env.fog_height = WATER_Y + 1.6 + mist * 1.6
		env.fog_height_density = mist * 0.22
		# туман мягко растворяет дальний лес (только днём и в сумерки: ночью цвет дымки тёмный, она не светится)
		env.fog_depth_end -= mist * 16.0
		# лучи сквозь туман: дымка у солнца светлеет (дешёвый градиент вокруг направления солнца, без volumetric)
		env.fog_sun_scatter += mist * 0.3 * d * (1.0 - cl)
		# дым лесного пожара: воздух мутнеет и буреет
		var smk: float = weather.smoke
		if smk > 0.01:
			env.fog_depth_begin -= smk * 16.0
			env.fog_depth_end -= smk * 40.0
			env.fog_light_color = env.fog_light_color.lerp(Color(0.5, 0.4, 0.32) * (0.2 + d * 0.8), smk * 0.55)
		# у края мира туман сгущается: дальний край земли скрыт, герой идёт «в молоко»
		if hero != null:
			var ek := edge_k(hero.position.x, hero.position.z)
			if ek > 0.0:
				env.fog_depth_begin = lerpf(env.fog_depth_begin, 5.0, ek)
				env.fog_depth_end = lerpf(env.fog_depth_end, 46.0, ek)
		# болото: в топи воздух плотнее, зеленовато-серая дымка у земли; плавно, без скачка на границе
		var in_bog := 0.0
		if hero != null:
			in_bog = 1.0 if zone(hero.position.x, hero.position.z) == 2 else 0.0
		swamp_air = lerpf(swamp_air, in_bog, minf(1.0, 0.8 * get_process_delta_time()))
		if swamp_air > 0.01:
			env.fog_depth_begin -= swamp_air * 14.0
			env.fog_depth_end -= swamp_air * 34.0
			env.fog_height = maxf(env.fog_height, WATER_Y + 2.6)
			env.fog_height_density = maxf(env.fog_height_density, swamp_air * 0.3)
			env.fog_light_color = env.fog_light_color.lerp(Color(0.34, 0.4, 0.3) * (0.3 + d * 0.7), swamp_air * 0.55)
	if hero != null:
		# свет у героя — только от горящего факела или жирника; сам он не светится
		_torch_base = float(lc["torch"])
		hero.torch.light_energy = _torch_base
		hero.torch.visible = _torch_base > 0.01
		hero.torch.omni_attenuation = lc["torch_att"]
		hero.torch.omni_range = 17.0 if lamp_lit else 11.0
	
	day_factor = d
	# ночная переменная для воды: пена, круги и блики ночью тусклее (иначе белый ореол у героя)
	if water_mat != null:
		water_mat.set_shader_parameter("night", 1.0 - d)
	if beavers != null and beavers.get("strip_mat") != null:
		(beavers.strip_mat as ShaderMaterial).set_shader_parameter("night", 1.0 - d)

## Виньетка: края кадра темнее; сильнее ночью, в непогоду и в избе (там ещё и теплее).
var _vig_mat: ShaderMaterial
var _vig_k := 0.3

const EXP_MIN := 0.55
const EXP_MAX := 1.9
var _exp_target := 1.25
var _exp_cur := -1.0
var _torch_base := 0.0

## Сбросить адаптацию глаза: следующая экспозиция применяется сразу (загрузка, тесты).
func eye_reset() -> void:
	_exp_cur = -1.0

## Есть ли зажжённый костёр, печь или огонь поблизости (0..1, ближе — больше): глаз привыкает к яркому.
func _fire_near(r: float) -> float:
	if camp == null or hero == null:
		return 0.0
	var best := 0.0
	for s: Dictionary in camp.list:
		var lit := bool(s.get("lit", false)) or bool(s.get("stove_lit", false))
		if not lit:
			continue
		var p: Vector3 = s["pos"]
		var dd := Vector2(p.x - hero.position.x, p.z - hero.position.z).length()
		best = maxf(best, 1.0 - clampf(dd / r, 0.0, 1.0))
	return best

## Плавная адаптация глаза каждый кадр: к яркому привыкаем быстро (1,5 с), к темноте медленно (~6 с).
func _eye_step(delta: float) -> void:
	if _exp_cur < 0.0 or env == null:
		return
	var rate := 0.55 if _exp_target > _exp_cur else 1.6
	_exp_cur = lerpf(_exp_cur, _exp_target, 1.0 - exp(-rate * delta))
	env.tonemap_exposure = _exp_cur
	# пламя факела живое: лёгкое мерцание без пересвета
	if hero != null and _torch_base > 0.01:
		var tt := Time.get_ticks_msec() * 0.001
		hero.torch.light_energy = _torch_base * (1.0 + 0.07 * sin(tt * 11.0) + 0.05 * sin(tt * 23.0 + 1.7) + 0.03 * sin(tt * 37.0))

func _update_vignette(d: float, cl: float, fogv: float) -> void:
	if _vig_mat == null:
		var cl_layer := CanvasLayer.new()
		cl_layer.layer = -1
		add_child(cl_layer)
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sh := Shader.new()
		sh.code = "shader_type canvas_item;\nuniform float strength = 0.3;\nuniform vec3 tint = vec3(0.02, 0.03, 0.05);\nvoid fragment() {\n\tvec2 q = UV * 2.0 - 1.0;\n\tq.x *= 0.8;\n\tfloat r = dot(q, q);\n\tCOLOR = vec4(tint, smoothstep(0.3, 1.5, r) * strength);\n}\n"
		_vig_mat = ShaderMaterial.new()
		_vig_mat.shader = sh
		rect.material = _vig_mat
		cl_layer.add_child(rect)
	var inside: bool = camp != null and camp.get("cabin_ctl") != null and camp.cabin_ctl.inside
	var strength := 0.07 + (1.0 - d) * 0.2 + cl * 0.05 + fogv * 0.04
	var tint := Color(0.02, 0.03, 0.05)
	if inside:
		strength = 0.38
		tint = Color(0.06, 0.03, 0.015)
	_vig_k = lerpf(_vig_k, strength, 0.08)
	_vig_mat.set_shader_parameter("strength", _vig_k)
	_vig_mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))

var hmap_tex: ImageTexture
var terrain_hs := PackedFloat32Array()
var terrain_cols := PackedColorArray()

func _make_terrain() -> void:
	var n := SEG + 1
	var step := SIZE / SEG
	var half := SIZE * 0.5
	var verts := PackedVector3Array(); verts.resize(n * n)
	var norms := PackedVector3Array(); norms.resize(n * n)
	var cols := PackedColorArray(); cols.resize(n * n)
	var hs := PackedFloat32Array(); hs.resize(n * n)
	var zuv := PackedVector2Array(); zuv.resize(n * n)
	var zuv2 := PackedVector2Array(); zuv2.resize(n * n)
	for iz in n:
		for ix in n:
			hs[iz * n + ix] = height(ix * step - half, iz * step - half)
		if iz % 12 == 0:
			await get_tree().process_frame
	for iz in n:
		for ix in n:
			var x := ix * step - half
			var z := iz * step - half
			var i := iz * n + ix
			var y := hs[i]
			verts[i] = Vector3(x, y, z)
			var hl := hs[iz * n + maxi(ix - 1, 0)]
			var hr := hs[iz * n + mini(ix + 1, n - 1)]
			var hd := hs[maxi(iz - 1, 0) * n + ix]
			var hu := hs[mini(iz + 1, n - 1) * n + ix]
			norms[i] = Vector3(hl - hr, 2.0 * step, hd - hu).normalized()
			var fd := forest_density(x, z)
			var grass := clampf(1.0 - fd * 1.4, 0.0, 1.0)
			grass *= 1.0 - smoothstep(0.08, 0.22, 1.0 - norms[i].y)
			var mud := clampf((WATER_Y + 1.2 - y) / 1.5, 0.0, 1.0)
			var leaves := clampf(n_detail.get_noise_2d(x * 2.0, z * 2.0) * 0.8 + fd * 0.5, 0.0, 1.0)
			cols[i] = Color(fd, mud, leaves)
			var zn := zone(x, z)
			zuv[i] = Vector2(1.0 if zn == 1 else 0.0, 1.0 if zn == 2 else 0.0)
			zuv2[i] = Vector2(clampf(swamp_depth_at(x, z) / 1.45, 0.0, 1.0) if zn == 2 else 0.0, 1.0 if zn == 4 else 0.0)
		if iz % 12 == 0:
			await get_tree().process_frame
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, hs.to_byte_array())
	hmap_tex = ImageTexture.create_from_image(himg)
	var zb := PackedByteArray(); zb.resize(n * n * 4)
	for i in n * n:
		zb[i * 4] = int(zuv[i].x * 255.0); zb[i * 4 + 1] = int(zuv[i].y * 255.0)
		zb[i * 4 + 2] = int(zuv2[i].x * 255.0); zb[i * 4 + 3] = int(zuv2[i].y * 255.0)
	var zone_tex := ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, zb))
	terrain_hs = hs
	terrain_cols = cols
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/paint/ground.gdshader")
	mat.set_shader_parameter("water_y", WATER_Y)
	mat.set_shader_parameter("zone_tex", zone_tex)
	terrain_mat = mat
	# земля кусками 32×32 клетки: камера отсекает невидимые куски
	var CH := 32
	for cz in SEG / CH:
		for cx in SEG / CH:
			var m := CH + 1
			var v2 := PackedVector3Array(); v2.resize(m * m)
			var n2 := PackedVector3Array(); n2.resize(m * m)
			var c2 := PackedColorArray(); c2.resize(m * m)
			var u2 := PackedVector2Array(); u2.resize(m * m)
			var u3 := PackedVector2Array(); u3.resize(m * m)
			for jz in m:
				for jx in m:
					var i := (cz * CH + jz) * n + cx * CH + jx
					u2[jz * m + jx] = zuv[i]
					u3[jz * m + jx] = zuv2[i]
					v2[jz * m + jx] = verts[i]
					n2[jz * m + jx] = norms[i]
					c2[jz * m + jx] = cols[i]
			var idx := PackedInt32Array()
			for iz in CH:
				for ix in CH:
					var a := iz * m + ix
					idx.append_array([a, a + 1, a + m, a + 1, a + m + 1, a + m])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v2
			arr[Mesh.ARRAY_NORMAL] = n2
			arr[Mesh.ARRAY_COLOR] = c2
			arr[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 2.0  # снег поднимает поверхность в шейдере
			add_child(mi)
		if cz % 2 == 0:
			await get_tree().process_frame

## Кромка мира: земля продолжается за краем карты плоской «юбкой» с теми же высотами, что на границе.
## В тумане (у края он сгущается, см. edge_k) она неотличима от дальней тайги, поэтому обрыва в пустоту нет.
func _make_edge_skirt() -> void:
	var half := SIZE * 0.5
	var ds := [0.0, 40.0, 160.0, 700.0]
	var per := 64                      # отсчётов на сторону (шаг 8 м)
	var m := per * 4
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var norms := PackedVector3Array()
	for d: float in ds:
		var hk := half + d
		for i in m:
			var t := float(i) / float(per)
			var side := int(floor(t))
			var u := t - float(side)
			var x := 0.0
			var z := 0.0
			match side:
				0:
					x = -hk + 2.0 * hk * u
					z = -hk
				1:
					x = hk
					z = -hk + 2.0 * hk * u
				2:
					x = hk - 2.0 * hk * u
					z = hk
				_:
					x = -hk
					z = hk - 2.0 * hk * u
			var bx := clampf(x, -half + 0.01, half - 0.01)
			var bz := clampf(z, -half + 0.01, half - 0.01)
			var y := maxf(grid_height(bx, bz), WATER_Y + 0.35) - 0.05
			verts.append(Vector3(x, y, z))
			var fd := forest_density(bx, bz)
			cols.append(Color(0.2 - fd * 0.05, 0.3 - fd * 0.06, 0.15 - fd * 0.03))
			norms.append(Vector3.UP)
	var idx := PackedInt32Array()
	for k in ds.size() - 1:
		for i in m:
			var a := k * m + i
			var b := k * m + (i + 1) % m
			var c := (k + 1) * m + i
			var e := (k + 1) * m + (i + 1) % m
			idx.append_array([a, b, c, b, e, c])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "EdgeSkirt"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1000.0
	add_child(mi)

func _make_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE, SIZE)
	plane.subdivide_width = 2
	plane.subdivide_depth = 2
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/paint/water.gdshader")
	mat.set_shader_parameter("hmap", hmap_tex)
	mat.set_shader_parameter("zone_tex", terrain_mat.get_shader_parameter("zone_tex"))
	mat.set_shader_parameter("hsize", SIZE)
	mat.set_shader_parameter("river_ph", float(posmod(map_seed, 1000003)) / 1000003.0 * TAU)   # = RP._phase
	plane.material = mat
	water_mat = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position.y = WATER_Y + flood_h
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_plane = mi
	add_child(mi)

# ---------- растительность ----------

var veg = preload("res://scripts/veg.gd").new()
var pv = preload("res://scripts/pveg.gd").new()
var player_rig: Node3D
var grass_mesh_vars: Array = []
var grass_cells := {}
var grass_timer := 0.0
var _sky_timer := 0.0
## Трава клетками 32 м вокруг героя (3×3): меньше вызовов отрисовки, чем 5×5 клеток по 16 м;
## клетка строится по частям за несколько кадров, без рывка.
const GCELL := 32.0
var grass_rad := 2        # радиус травы в клетках (настройка качества: 1 / 2); раньше константа GRADIUS
var veg_range_k := 1.0    # множитель дальности мелкой растительности (настройка качества)
var _gb := {}

var _shot_n := 0
## Режим кадров для проверки в облаке: SHOTS=папка — снять несколько ракурсов и выйти.
var _shot_kinds: Array = []

func _shots() -> void:
	_shot_n += 1
	var dir := OS.get_environment("SHOTS")
	var plan := [[20, 0.6, 7.5], [40, 0.0, 12.0], [60, 2.2, 12.0], [80, 4.0, 16.0]]
	if _shot_n == 2:
		# крупный план: по одному зверю каждого вида с готовой моделью рядом с героем
		var k := 0
		for a in animals.list:
			if a.kind in ["roe", "deer", "wolf", "fox"] and k < 4 and not (a.kind in _shot_kinds):
				_shot_kinds.append(a.kind)
				var ang := 0.6 + k * 0.9
				a.position = hero.position + Vector3(cos(ang), 0, sin(ang)) * (3.0 + k * 1.2)
				a.home = a.position
				a.state = "graze" if k % 2 == 0 else "wander"
				a.position.y = ground_at(a.position.x, a.position.z)
				a.rotation.y = ang + PI * 0.5
				a.visible = true
				if a.parts.has("ap"):
					a.parts["ap"].active = true
					a.speed = 0.0
					a._animate_model(0.016)
				k += 1
		# звери замирают на месте, чтобы попасть в кадр (анимации идут)
		animals.set_process(false)
	for p in plan:
		if _shot_n == p[0] - 12:
			rig.rotation.y = p[1]
			rig.distance = p[2]
		if _shot_n == p[0]:
			get_viewport().get_texture().get_image().save_png(dir + "/game_%d.png" % p[0])
			print("shot game ", p[0], " tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	# замер: сколько треугольников дают звери и птицы
	if _shot_n == 81:
		animals.visible = false
	if _shot_n == 83:
		print("shot no-animals tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		hero.visible = false
	if _shot_n == 85:
		print("shot no-hero tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		for k in grass_cells:
			grass_cells[k].visible = false
		for m in cliff_mmi:
			m.visible = false
	if _shot_n == 87:
		print("shot no-cliff-no-grass tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		sun.shadow_enabled = false
	if _shot_n == 89:
		print("shot no-shadow tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	if _shot_n > 90:
		get_tree().quit()

var _dbgf := 0
var _visual_uniform_t := 0.0 # perf: обновляем пакет uniforms 10 раз/с
var _wind_phase := 0.0
var _atmo_t := 0.0
var _g_dew := -1.0
var _g_frost := -1.0
## Роса и иней в шейдеры (global uniform dew_k / frost_k): 2 раза в секунду и только при заметном изменении.
func push_atmo_globals() -> void:
	if weather == null:
		return
	var dw: float = weather.dew_k
	var fr: float = weather.frost_k
	if absf(dw - _g_dew) > 0.004 or (dw == 0.0 and _g_dew != 0.0):
		_g_dew = dw
		RenderingServer.global_shader_parameter_set("dew_k", dw)
	if absf(fr - _g_frost) > 0.004 or (fr == 0.0 and _g_frost != 0.0):
		_g_frost = fr
		RenderingServer.global_shader_parameter_set("frost_k", fr)
func _process(delta: float) -> void:
	if streamed and wscene != null and hero != null:
		wscene.tick(hero.position, delta)
	_dbgf += 1
	if weather != null:
		# фаза покачивания = интеграл скорости ветра; кратна TAU*100, чтобы не было шва при обороте
		_wind_phase = fposmod(_wind_phase + delta * (0.8 + float(weather.wind)), TAU * 100.0)
		RenderingServer.global_shader_parameter_set("wind_phase", _wind_phase)
		_atmo_t -= delta
		if _atmo_t <= 0.0:
			_atmo_t = 0.5
			push_atmo_globals()
	if hero == null or joy == null:
		return
	if OS.get_environment("SHOTS") != "":
		_shots()
	var hp: Vector3 = hero.position + Vector3(0, 1.0, 0)
	var cp: Vector3 = rig.cam.global_position
	# Обновление uniforms на каждом кадре обходило весь список растительности и
	# создавало лишнюю CPU-нагрузку. 20 Гц достаточно для плавного fade и реакции воды.
	_visual_uniform_t -= delta
	if _visual_uniform_t <= 0.0:
		_visual_uniform_t = 0.1
		_season_t -= 0.1
		if _season_t <= 0.0:
			_season_t = 2.0
			update_veg_season()
		for m in veg.fade_list:
			m.set_shader_parameter("hero_pos", hp)
			m.set_shader_parameter("cam_pos", cp)
		for m in pv.fade_list:
			m.set_shader_parameter("hero_pos", hp)
			m.set_shader_parameter("cam_pos", cp)
		pv.mats["tuft"].set_shader_parameter("hero_pos", hp)
		pv.mats["tuft"].set_shader_parameter("cam_pos", cp)
		pv.mats["tuft"].set_shader_parameter("grass_now", Time.get_ticks_msec() * 0.001)
		water_mat.set_shader_parameter("hero_pos", hero.position)
		water_mat.set_shader_parameter("swim", hero.swimb)
		water_mat.set_shader_parameter("swim_move", clampf(hero.run_mag, 0.0, 1.0))
	_fps_t -= delta
	if _fps_t <= 0.0:
		_fps_t = 0.5
		if OS.get_environment("PERF") != "":
			fps_lbl.text = "FPS %d · вызовов %d · треуг. %.1f тыс." % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0]
		else:
			fps_lbl.text = "FPS %d" % Engine.get_frames_per_second()
	flash.color.a = maxf(0.0, flash.color.a - delta * 0.6)
	if dead_t > 0.0:
		dead_t -= delta
		if dead_t <= 0.0:
			_respawn()
	_map_reveal_t -= delta
	if _map_reveal_t <= 0.0 and hero != null:
		_map_reveal_t = 0.5
		_reveal_map_area()
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = _near_update_interval
		_update_near()
	if joy != null:
		hero.move_vec = joy.value if health > 0.0 else Vector2.ZERO
		hero.cam_yaw = rig.rotation.y
	_eye_step(delta)
	# время суток: 1 игровой час за 75 секунд
	t_hours += delta / 75.0
	weather.step(delta / 75.0)
	weather.update_visual(rig.position)
	if t_hours >= 24.0:
		t_hours -= 24.0
		day_count += 1
	# мерцание звёзд: 15 Гц и только пока звёзды видны (иначе радиансная карта неба пересчитывалась бы каждый кадр)
	if _stars_on:
		_star_clock += delta
		_star_acc += delta
		if _star_acc >= 0.066:
			_star_acc = 0.0
			sky_mat.set_shader_parameter("star_t", _star_clock)
	_sky_timer -= delta
	if _sky_timer <= 0.0:
		_sky_timer = 0.25
		_update_sky()
		_update_stats(0.25)
		_core_tick(0.25)  # core
		weather.apply(veg.fade_list, pv.fade_list, terrain_mat, pv.mats["tuft"], water_mat)
		if joy != null:
			var lbl: String = hero.action_label()
			act_btn.visible = lbl != "" and not driving_now()      # за рулём «Выйти» рисует сама машина (vehicle.gd): работает вместе со стиком
			act_btn.text = lbl
	if player_rig == null:
		return
	# недостроенная клетка травы: следующая полоса за кадр
	if not _gb.is_empty():
		_grass_step()
		return
	grass_timer -= delta
	if grass_timer > 0.0:
		return
	grass_timer = 0.1
	var c := Vector2i(floori((player_rig.position.x + SIZE * 0.5) / GCELL), floori((player_rig.position.z + SIZE * 0.5) / GCELL))
	# удалить далёкие клетки
	for k in grass_cells.keys():
		if absi(k.x - c.x) > grass_rad + 1 or absi(k.y - c.y) > grass_rad + 1:
			grass_cells[k].queue_free()
			grass_cells.erase(k)
	# построить одну недостающую клетку за раз: ближайшую, а из равных — ту, что впереди по
	# взгляду камеры и по ходу героя (туда, куда смотрим, трава должна быть готова заранее)
	var fwd := Vector2(-sin(rig.rotation.y), -cos(rig.rotation.y))
	var hv: Vector3 = hero.vel
	var mv := Vector2(hv.x, hv.z)
	if mv.length() > 0.5:
		fwd = (fwd + mv.normalized() * 1.5).normalized()
	var best := Vector2i.ZERO
	var best_d := 1e9
	for dz in range(-grass_rad, grass_rad + 1):
		for dx in range(-grass_rad, grass_rad + 1):
			var k := Vector2i(c.x + dx, c.y + dz)
			if grass_cells.has(k) or (not streamed and (k.x < 0 or k.y < 0 or k.x >= int(SIZE / GCELL) or k.y >= int(SIZE / GCELL))):
				continue
			var d := float(dx * dx + dz * dz) - Vector2(dx, dz).dot(fwd) * 1.2
			if d < best_d:
				best_d = d
				best = k
	if best_d < 1e9:
		_grass_begin(best)

## Применить дальность мелкой растительности и травы (вызывает settings.gd при смене качества).
func apply_range_quality(k: float, grass_radius: int) -> void:
	veg_range_k = k
	grass_rad = grass_radius
	for n in get_children():
		if n is MultiMeshInstance3D and n.has_meta("vr0"):
			(n as MultiMeshInstance3D).visibility_range_end = float(n.get_meta("vr0")) * k

func _update_stats(dt: float) -> void:
	# Survival needs are tracked for the player.
	hunger = maxf(0.0, hunger - 0.0004 * dt)
	thirst = maxf(0.0, thirst - 0.0005 * dt * (1.5 if hero.running else 1.0))
	var gh := dt / 75.0
	if health > 0.0:
		# кровотечение, голод, жажда, холод — урон; сытый и в тепле — заживает
		health -= bleed * 0.004 * dt
		bleed = maxf(0.0, bleed - 0.0015 * dt)
		if hunger <= 0.0 or thirst <= 0.0:
			health -= 0.0012 * dt
		if warmth < 0.1:
			health -= 0.001 * dt
		if bleed <= 0.01 and hunger > 0.2 and thirst > 0.2:
			health = minf(1.0, health + gh * (0.02 if hero.state != "sit" else 0.035))
		for k in injuries.keys():
			injuries[k] = float(injuries[k]) - gh
			if injuries[k] <= 0.0:
				injuries.erase(k)
		if health <= 0.0:
			health = 0.0
			_die("")
	msg_t -= dt
	var tc: float = weather.temp
	var soak: float = survival.body_wet() if survival != null else maxf(float(weather.wet) * 0.6, float(hero.soaked))
	var clothing_warmth := 0.0
	for slot: String in worn:
		var clothing_id := String(worn[slot])
		clothing_warmth += float(preload("res://scripts/items.gd").DEF.get(clothing_id, {}).get("warm", 0.0))
	clothing_warmth *= 1.0 - soak * 0.45  # мокрая одежда греет хуже
	var target_w := clampf(0.55 + tc * 0.025 - soak * 0.35 - weather.wind * 0.05 - (0.25 + clampf((8.0 - tc) / 20.0, 0.0, 0.35) if hero.swimb > 0.5 else 0.0) + clothing_warmth, 0.02, 0.95)
	# --- build: костёр, шалаш, изба с печью греют; укрытие ослабляет ветер ---
	if camp != null:
		target_w = clampf(target_w + camp.warm_bonus() + weather.wind * 0.05 * (1.0 - camp.wind_k()), 0.02, 0.98)
	var veh_heat := 0.0
	if vehicle != null:
		veh_heat = vehicle.warm_bonus()
		if veh_heat > 0.0:
			# в закрытой кабине/кунге ветер не дует: возвращаем его вычет и греем быстрее
			target_w = clampf(target_w + veh_heat + weather.wind * 0.05, 0.02, 0.98)
	if station != null:
		target_w = clampf(target_w + station.warm_bonus(), 0.02, 0.98)
	# --- /build ---
	if survival != null:
		survival.tick(dt)
	warmth = lerpf(warmth, target_w, 0.01 * dt * (12.0 if veh_heat > 0.0 and target_w > warmth else 4.0))
	if hero.moving:
		# шаг почти не утомляет; бег, лазание и плавание — заметно
		var drain := 0.0015
		if hero.running:
			drain = 0.018
		if hero.climbing > 0.5:
			drain = 0.02
		if hero.state == "climb":
			drain = 0.035
		if hero.swimb > 0.5:
			drain = 0.012
		# по колено в снегу или грязи — тяжело, по пояс — очень тяжело
		var sk: float = hero.sink + hero.mud_sink * 1.5
		drain = drain * (1.0 + sk * 3.0) + sk * 0.01 + hero.ski_drain()
		if survival != null:
			drain *= 1.0 + survival.load_k * 0.5  # тяжёлый короб утомляет
		stamina = maxf(0.0, stamina - drain * dt)
	else:
		stamina = minf(1.0, stamina + (0.14 if hero.state == "sit" else 0.07) * dt)
	if creative_mode:
		health = 1.0
		hunger = 1.0
		thirst = 1.0
		warmth = 1.0
		stamina = 1.0
		bleed = 0.0
		injuries.clear()
	var hh := int(t_hours)
	var mm := int((t_hours - hh) * 60.0)
	var temp := int(round(tc))
	if camp != null and camp.get("cabin_ctl") != null and camp.cabin_ctl.inside:
		temp = int(round(camp.room_tick(tc, dt)))   # в избе показываем температуру помещения
	elif camp != null:
		camp.room_reset()
	var info := ""
	if bleed > 0.02:
		info += "Кровотечение! "
	if not injuries.is_empty():
		info += ", ".join(PackedStringArray(injuries.keys())) + " "
	if msg_t > 0.0:
		info = msg + "   " + info
	hud.set_state([health, hunger, thirst, warmth, stamina], "%s, день %d · %02d:%02d · %d°C · %s" % [weather.season_name(), day_count, hh, mm, temp, weather.kind], info)

## Высота видимой земли: билинейно по сетке рельефа (как её рисует сетка, в десятки раз быстрее height()).
func grid_height(x: float, z: float) -> float:
	if streamed:
		return wscene.height_at(x, z)
	var n := SEG + 1
	var fx := clampf((x + SIZE * 0.5) / (SIZE / SEG), 0.0, SEG - 0.001)
	var fz := clampf((z + SIZE * 0.5) / (SIZE / SEG), 0.0, SEG - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * n + ix
	return lerpf(lerpf(terrain_hs[i], terrain_hs[i + 1], tx), lerpf(terrain_hs[i + n], terrain_hs[i + n + 1], tx), tz)

## Трава вокруг точки заранее, пока игрок не видит карту (при старте), без «вырастания» на глазах.
func _grass_prebuild(c: Vector3) -> void:
	var ck := Vector2i(floori((c.x + SIZE * 0.5) / GCELL), floori((c.z + SIZE * 0.5) / GCELL))
	for r in range(0, grass_rad + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var k := Vector2i(ck.x + dx, ck.y + dz)
				if grass_cells.has(k) or (not streamed and (k.x < 0 or k.y < 0 or k.x >= int(SIZE / GCELL) or k.y >= int(SIZE / GCELL))):
					continue
				_grass_begin(k)
				while not _gb.is_empty():
					_grass_step()

func _grass_begin(k: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	var world_cx := floori(float(k.x * GCELL) / CELL)
	var world_cz := floori(float(k.y * GCELL) / CELL)
	rng.seed = _chunk_seed(world_cx, world_cz) + k.y * 7919 + k.x * 104729 + 13
	var per_var := []
	for v in grass_mesh_vars:
		per_var.append([])
	_gb = {"k": k, "rng": rng, "pv": per_var, "z": 0.0}
	_grass_step()

## Полоса клетки травы глубиной 8 м; после последней — собрать MultiMesh.
func _grass_step() -> void:
	var k: Vector2i = _gb["k"]
	var rng: RandomNumberGenerator = _gb["rng"]
	var per_var: Array = _gb["pv"]
	var x0 := k.x * GCELL - SIZE * 0.5
	var z0 := k.y * GCELL - SIZE * 0.5
	var step := 0.92
	var z: float = _gb["z"]
	var z_end := minf(z + 8.0, GCELL)
	while z < z_end:
		var x := 0.0
		while x < GCELL:
			var px := x0 + x + rng.randf_range(-0.4, 0.4)
			var pz := z0 + z + rng.randf_range(-0.4, 0.4)
			x += step
			# высоты — из сетки рельефа (быстро и ровно по видимой земле), без шума на каждую точку
			var y := grid_height(px, pz)
			if y < water_level(px, pz) + 0.15:
				continue
			if camp != null and camp.cleared(px, pz):  # build: под постройкой травы нет
				continue
			# на болоте луговой травы нет (там мох, кочки и осока); дешёвая отсечка по высоте
			if y < WATER_Y + 4.6 and zone(px, pz) == 2:
				continue
			var fd := forest_density(px, pz)
			var h1 := grid_height(px + 1.0, pz)
			var h2 := grid_height(px - 1.0, pz)
			var h3 := grid_height(px, pz + 1.0)
			var h4 := grid_height(px, pz - 1.0)
			var slope := 1.0 - Vector3(h2 - h1, 2.0, h4 - h3).normalized().y
			# сплошной ковёр: на лугу густо, в лесу реже; пятна шума меняют только высоту
			var patch := n_detail.get_noise_2d(px * 3.0, pz * 3.0) + n_forest.get_noise_2d(px * 6.0, pz * 6.0) * 0.5
			if slope > 0.22 or rng.randf() > (1.0 - fd) * 0.75 + 0.25:
				continue
			if maxf(maxf(h1, h2), maxf(h3, h4)) - minf(minf(h1, h2), minf(h3, h4)) > 1.0:
				continue
			var s := rng.randf_range(1.1, 1.6)
			var tall := clampf(0.8 + patch * 0.6, 0.55, 1.4) * rng.randf_range(0.85, 1.15)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * tall, s))
			per_var[rng.randi() % grass_mesh_vars.size()].append(Transform3D(b, Vector3(px, y - 0.03, pz)))
		z += step
	_gb["z"] = z
	if z < GCELL:
		return
	_gb = {}
	var holder := Node3D.new()
	for vi in grass_mesh_vars.size():
		var xs: Array = per_var[vi]
		if xs.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = grass_mesh_vars[vi][0]
		mm.use_custom_data = true
		mm.instance_count = xs.size()
		# время постройки клетки: шейдер по нему плавно выращивает траву
		var born := Color(0.0, 0.0, -100.0, 0.0)  # уже выросла: трава не «вырастает» на глазах
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_custom_data(i, born)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# клетка видна целиком, пока трава в ней не ушла за grass_r (там шейдер её уже убрал)
		mmi.visibility_range_end = 72.0
		holder.add_child(mmi)
	add_child(holder)
	grass_cells[k] = holder

## Варианты: [mesh, высота]. Несколько вариантов на породу, чтобы лес не повторялся.
func _variants(kind: String) -> Array:
	# GLB — единственный источник геометрии для пород, для которых подготовлены импортируемые модели.
	# Они используются и в ближнем, и в дальнем MultiMesh; процедурный fallback оставлен
	# только для видов, для которых GLB-ассет ещё не создан.
	var glb: Array = pv.model_variants(kind)
	if glb.size() > 0:
		return glb
	var out := []
	match kind:
		"spruce":
			for i in 6: out.append(pv.spruce(100 + i))
		"spruce_dead":
			for i in 2: out.append(pv.dead_tree(200 + i))
		"pine":
			for i in 5: out.append(pv.pine(300 + i))
		"birch":
			for i in 5: out.append(pv.birch(400 + i))
		"bare":
			for i in 2: out.append(pv.dead_tree(500 + i))
			out.append(pv.dead_tree(510))
		"bush":
			for i in 5: out.append(pv.bush(600 + i))
		"larch":
			for i in 5: out.append(pv.birch(1400 + i, "larch"))
		"aspen":
			for i in 5: out.append(pv.birch(1500 + i, "leaf"))
		"berry":
			for i in 3: out.append(pv.berry_bush(1600 + i))
		"mushroom":
			for i in 2: out.append(pv.mushroom(1700 + i, true))
			for i in 3: out.append(pv.mushroom(1710 + i, false))
		"anthill":
			out.append(pv.anthill(1800))
		"fir":
			for i in 5: out.append(pv.spruce(1900 + i, "fir"))
		"cedar":
			for i in 5: out.append(pv.pine(2000 + i, "cedar"))
		"willow":
			for i in 4: out.append(pv.bush(2100 + i, "willow"))
		"juniper":
			for i in 4: out.append(pv.bush(2200 + i, "juniper"))
		"rowan":
			for i in 2: out.append(pv.birch(2300 + i, "rowan"))
		"fern":
			for i in 4: out.append(pv.fern(700 + i))
		"grass":
			for i in 4: out.append(veg.grass(800 + i))
		"rock":
			for i in 8: out.append(pv.rock(900 + i))
		"pebble":
			for i in 3: out.append(pv.rock(950 + i))
		"reeds":
			for i in 3: out.append(pv.reeds(1200 + i))
		"twig":
			for i in 4: out.append(pv.twig(1300 + i))
		"stump":
			out.append(pv.stump(1000))
		"log":
			for i in 3: out.append(pv.log_fallen(1100 + i))
		"fallen0":
			for i in 3: out.append(pv.fallen(3000 + i, 0))
		"fallen1":
			for i in 3: out.append(pv.fallen(3100 + i, 1))
		"snag":
			for i in 3: out.append(pv.snag(3200 + i, false))
		"snag_b":
			for i in 3: out.append(pv.snag(3300 + i, true))
		"windfall":
			for i in 2: out.append(pv.windfall(3400 + i))
		"rose":
			for i in 3: out.append(pv.shrub(3500 + i, "rose"))
		"alder":
			for i in 5: out.append(pv.shrub(3600 + i, "alder"))
		"cherry":
			for i in 2: out.append(pv.cherry(3700 + i))
		"bilberry":
			for i in 3: out.append(pv.bilberry(3800 + i))
		"hummock":
			for i in 3: out.append(pv.hummock(3900 + i))
		"horsetail":
			for i in 3: out.append(pv.horsetail(4000 + i))
		"fireweed":
			for i in 3: out.append(pv.fireweed(4100 + i))
		"stlanik":
			for i in 3: out.append(pv.stlanik(4200 + i))
		"sedge":
			for i in 2: out.append(pv.tuft(4300 + i, 2.2))
		"slab":
			for i in 4: out.append(pv.rock(4400 + i))
		"mossrock":
			for i in 6: out.append(pv.mossrock(5000 + i))
		"split_rock":
			for i in 2: out.append(pv.split_rock(5100 + i))
		"outcrop":
			for i in 3: out.append(pv.outcrop(5200 + i))
		"scree":
			for i in 3: out.append(pv.scree(5300 + i))
		"stump_rot":
			for i in 4: out.append(pv.stump2(5400 + i, false))
		"stump_mush":
			for i in 4: out.append(pv.stump2(5500 + i, true))
		"fungus_snag":
			for i in 3: out.append(pv.fungus_snag(5600 + i, false))
		"birch_dead":
			for i in 2: out.append(pv.fungus_snag(5700 + i, true))
		"mosslog":
			for i in 5: out.append(pv.mosslog(5800 + i))
		"ledum":
			for i in 2: out.append(pv.low_patch(5900 + i, "ledum", "white", 14, 0.45))
		"cloudberry":
			for i in 2: out.append(pv.low_patch(6000 + i, "bilberry", "orange", 10, 0.15))
		"yagel":
			for i in 5: out.append(pv.low_patch(6100 + i, "yagel", "", 0, 0.12))
		"sphagnum":
			for i in 5: out.append(pv.low_patch(6200 + i, "sphag", "", 0, 0.1))
		"lingon":
			for i in 2: out.append(pv.low_patch(6300 + i, "moss", "berry", 16, 0.12))
		"cranberry":
			for i in 2: out.append(pv.low_patch(6400 + i, "moss", "berry", 12, 0.08))
		"ernik":
			for i in 3: out.append(pv.shrub(6500 + i, "ernik"))
		"raspberry":
			for i in 3: out.append(pv.shrub(6600 + i, "raspberry"))
		"currant":
			for i in 2: out.append(pv.shrub(6700 + i, "currant"))
		"cotton":
			for i in 2: out.append(pv.cotton(6800 + i))
		"bells":
			for i in 2: out.append(pv.flowers(6900 + i, "blue"))
		"daisy":
			for i in 2: out.append(pv.flowers(7000 + i, "white"))
		"angelica":
			for i in 2: out.append(pv.angelica(7100 + i))
		"brushpile":
			for i in 2: out.append(pv.brushpile(7200 + i))
		"chanterelle":
			for i in 2: out.append(pv.chanterelles(7300 + i))
		"cones":
			for i in 2: out.append(pv.cones(7400 + i))
		"bones":
			out.append(pv.bones(7500))
	return out

const TREE_KINDS := ["spruce", "pine", "birch", "larch", "aspen", "fir", "cedar", "rowan"]
const NEAR_R := 60.0
const TREE_CHUNK_M := 24.0   # размер куска MultiMesh деревьев (м): см. расстановку
const CHUNK_TRIS_MIN := 12000    # нижний порог «n экземпляров × треугольники» для дробления не-деревьев
const CARD_CULL_MARGIN := 2.0   # запас AABB куска MultiMesh (м): качание крон, карточки листвы (их размер добавляет вершинный шейдер)
const NEAR_CHUNK_M := 24.0   # то же для детальных деревьев вокруг камеры
var tree_grid := {}
var near_mesh := {}
var near_mmi := {}           # все MultiMesh пула детальных деревьев (для чужих проверок «не трогать»)
var _near_pool: Array = []
var _near_slot := {}         # кусок Vector3i(номер вида, клетка x, клетка z) -> MultiMeshInstance3D
var _near_key_ids := {}
var _near_at := Vector3(1e9, 0, 0)
var _near_t := 0.0
var _near_update_interval := 0.2
var _tree_id := 0
## Версия генерации мира: 1 — старые сохранения (раскладка леса не зависела от seed, id деревьев — порядковые),
## 2 — раскладка от seed+ячейка, id дерева — хэш вида и позиции (стабилен при смене порядка правил),
## 3 — экологическая раскладка (ecology.gd, nature_rules.gd): породы по влажности/высоте/экспозиции, возрасты, разрежение крон.
const GEN_VER := 3
var gen_ver := GEN_VER
var _tree_ids := {}

## id дерева для сохранения срубленных. gen_ver 1 — порядковый номер; gen_ver 2 — хэш (вид, позиция) ≥ 1e9.
func _next_tree_id(o: Vector3, kind: String) -> int:
	if gen_ver < 2:
		_tree_id += 1
		return _tree_id
	var h := ((roundi(o.x * 8.0) * 73856093) ^ (roundi(o.z * 8.0) * 19349663) ^ (kind.hash() * 83492791)) & 0x3fffffff
	var id := 1000000000 + h
	while _tree_ids.has(id):
		id += 1
	_tree_ids[id] = true
	return id

## Детальные деревья только вблизи: в радиусе NEAR_R дерево берётся из полной модели.
## Дальняя лёгкая модель на краю круга не прячется щелчком, а перетекает в детальную
## дизерингом (шейдер сравнивает расстояние до near_c), поэтому смены моделей не видно.
func _update_near(force: bool = false) -> void:
	var c: Vector3 = rig.position
	# Detail models are prepared ahead of the camera so the visible forest does not pop in at the view edge.
	var view_forward := Vector3(sin(rig.rotation.y), 0.0, -cos(rig.rotation.y))
	c += view_forward * 30.0
	if not force and Vector2(c.x - _near_at.x, c.z - _near_at.z).length_squared() < 2.25:
		return
	_near_at = c
	var by_key := {}
	var r2 := NEAR_R * NEAR_R
	var g0 := Vector2i(floori((c.x - NEAR_R) / 16.0), floori((c.z - NEAR_R) / 16.0))
	var g1 := Vector2i(floori((c.x + NEAR_R) / 16.0), floori((c.z + NEAR_R) / 16.0))
	for gz in range(g0.y, g1.y + 1):
		for gx in range(g0.x, g1.x + 1):
			var gk := Vector2i(gx, gz)
			if not tree_grid.has(gk):
				continue
			for rec in tree_grid[gk]:
				if rec.size() < 4:
					continue
				var t: Transform3D = rec[2]
				if t.origin.y < -100.0:
					continue   # срубленное дерево спрятано под землёй: в кусок его не берём (раздувало бы его AABB на 500 м вниз)
				if (t.origin.x - c.x) * (t.origin.x - c.x) + (t.origin.z - c.z) * (t.origin.z - c.z) > r2:
					continue
				var key: String = rec[3]
				if not by_key.has(key):
					by_key[key] = []
				by_key[key].append(t)
	for m in veg.fade_list + pv.fade_list:
		m.set_shader_parameter("near_c", c)
		m.set_shader_parameter("near_r", NEAR_R)
	# Детальные деревья — куски по NEAR_CHUNK_M м: одна MultiMesh на весь круг радиусом 60 м всегда пересекала пирамиду
	# камеры, и рисовались все ~250 деревьев вокруг (половина — позади и сбоку), плюс те же деревья ещё раз в карте теней.
	var want := {}   # кусок Vector3i(номер вида, клетка x, клетка z) -> [ключ вида, [трансформы]]
	for key in by_key.keys():
		if not _near_key_ids.has(key):
			_near_key_ids[key] = _near_key_ids.size()
		var kid: int = _near_key_ids[key]
		for t: Transform3D in by_key[key]:
			var nm := Vector3i(kid, floori(t.origin.x / NEAR_CHUNK_M), floori(t.origin.z / NEAR_CHUNK_M))
			if not want.has(nm):
				want[nm] = [key, []]
			(want[nm][1] as Array).append(t)
	var used := {}
	var todo: Array = []
	for nm in want.keys():
		if _near_slot.has(nm):
			used[_near_slot[nm]] = true
		else:
			todo.append(nm)
	for nm in _near_slot.keys():
		if not want.has(nm):
			_near_slot.erase(nm)
	var free: Array = []
	for n: MultiMeshInstance3D in _near_pool:
		if not used.has(n):
			free.append(n)
	for nm in todo:
		var node: MultiMeshInstance3D = free.pop_back() if not free.is_empty() else null
		if node == null:
			node = MultiMeshInstance3D.new()
			var mm0 := MultiMesh.new()
			mm0.transform_format = MultiMesh.TRANSFORM_3D
			mm0.use_custom_data = true
			node.multimesh = mm0
			node.extra_cull_margin = CARD_CULL_MARGIN
			add_child(node)
			_near_pool.append(node)
			near_mmi["pool%d" % _near_pool.size()] = node
		_near_slot[nm] = node
		used[node] = true
	for nm in want.keys():
		var node2: MultiMeshInstance3D = _near_slot[nm]
		var mm: MultiMesh = node2.multimesh
		var key2: String = want[nm][0]
		if mm.mesh != near_mesh[key2]:
			mm.mesh = near_mesh[key2]
		var xs: Array = want[nm][1]
		# кусок не изменился с прошлого обновления (камера прошла несколько метров, состав деревьев тот же) — буфер не переписываем
		var sig: int = xs.hash() ^ key2.hash()
		if int(node2.get_meta("sig", 0)) != sig or mm.instance_count != xs.size():
			if mm.instance_count != xs.size():
				mm.instance_count = xs.size()
			for i in xs.size():
				mm.set_instance_transform(i, xs[i])
				mm.set_instance_custom_data(i, Color(0.0, 1.0, 0.0, 0.0))
			node2.set_meta("sig", sig)
		node2.visible = true
	for n: MultiMeshInstance3D in _near_pool:
		if not used.has(n):
			n.visible = false

const PICK := ["berry", "mushroom", "twig", "pebble"]
const PICK_NAME := {"berry": "ягоды", "mushroom": "гриб", "amanita": "мухомор", "twig": "хворост", "pebble": "камень", "flint": "кремень"}

func _add_pick(p: Vector3, kind: String, mm: MultiMesh, i: int) -> void:
	var k := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	if not pickables.has(k):
		pickables[k] = []
	pickables[k].append([p, kind, mm, i])

## Ближайшее, что можно подобрать (до 1,4 м).
func find_pick(p: Vector3) -> Array:
	var c := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	var best: Array = []
	var bd := 1.4 * 1.4
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not pickables.has(k):
				continue
			for it in pickables[k]:
				var q: Vector3 = it[0]
				var dd := Vector2(q.x - p.x, q.z - p.z).length_squared()
				if dd < bd and (gen_ver < 3 or veg_in_season(String(it[1]))):
					bd = dd
					best = it
	return best

func _record_resource(kind: String, amount: int = 1) -> bool:
	if amount <= 0:
		return false
	var before := int(inv.get(kind, 0))
	if inventory != null:
		if not inventory.add_item(kind, amount):
			return false
	else:
		inv[kind] = before + amount
	var received := int(inv.get(kind, 0)) - before
	if received != amount:
		# Защита от частичной выдачи: откатить то, что успело попасть в инвентарь.
		if received > 0:
			inv[kind] = before
			if before <= 0:
				inv.erase(kind)
		return false
	resource_gained[kind] = int(resource_gained.get(kind, 0)) + received
	return true

func _pick_key(q: Vector3, kind: String) -> String:
	return "%d,%d,%s" % [roundi(q.x * 10.0), roundi(q.z * 10.0), kind]

## После загрузки убрать из мира то, что игрок уже подобрал (иначе ресурсы появляются заново).
func _restore_picked(keys: Array) -> void:
	_picked = {}
	for k: Variant in keys:
		_picked[String(k)] = true
	if _picked.is_empty():
		return
	for cell: Variant in pickables.keys():
		var arr: Array = pickables[cell]
		for it: Array in arr.duplicate():
			var q: Vector3 = it[0]
			if not _picked.has(_pick_key(q, String(it[1]))):
				continue
			arr.erase(it)
			var mm: MultiMesh = it[2]
			mm.set_instance_transform(it[3], Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), q - Vector3(0, 5, 0)))
		if arr.is_empty():
			pickables.erase(cell)

func take_pick(it: Array) -> bool:
	# Подбор — атомарная операция: предмет остаётся в мире, если инвентарь не принимает его.
	if it.size() < 4:
		return false
	var q: Vector3 = it[0]
	var k := Vector2i(floori(q.x / 8.0), floori(q.z / 8.0))
	if not pickables.has(k) or not (pickables[k] as Array).has(it):
		return false
	var kind: String = String(it[1])
	if inventory != null and not inventory.can_add(kind):
		_say("Короб полон")
		return false
	# Сначала подтверждаем фактическое получение. Только после этого удаляем
	# экземпляр из мира — при отказе инвентаря ресурс остаётся доступен.
	var stored := false
	if inventory != null:
		stored = _record_resource(kind, 1)
		if not stored:
			_say("Не удалось положить ресурс в короб")
			return false
	_picked[_pick_key(q, kind)] = true
	(pickables[k] as Array).erase(it)
	if (pickables[k] as Array).is_empty():
		pickables.erase(k)
	var mm: MultiMesh = it[2]
	mm.set_instance_transform(it[3], Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), q - Vector3(0, 5, 0)))
	# Ягоды и грибы в коробе не съедаются автоматически. Без инвентаря действует прежний сбор. 
	if inventory != null and kind in ["berry", "mushroom", "amanita"]:
		_say("+1 %s — в короб" % PICK_NAME.get(kind, kind))
		return true
	match kind:
		"berry":
			hunger = minf(1.0, hunger + 0.05)
			thirst = minf(1.0, thirst + 0.03)
			_say("Съел горсть ягод")
		"mushroom":
			hunger = minf(1.0, hunger + 0.07)
			_say("Съел гриб")
		"amanita":
			health = maxf(0.05, health - 0.2)
			hunger = maxf(0.0, hunger - 0.05)
			flash.color.a = 0.25
			_say("Мухомор! Отравление")
		_:
			if inventory == null and not _record_resource(kind, 1):
				return false
			_say("+1 %s" % PICK_NAME.get(kind, kind))
	return true

func near_water(p: Vector3) -> bool:
	for a in 8:
		var v := Vector3(cos(a * TAU / 8.0), 0, sin(a * TAU / 8.0)) * 1.3
		if height(p.x + v.x, p.z + v.z) < water_level(p.x + v.x, p.z + v.z) - 0.05:
			return true
	return false

## Зимой: у горящего костра можно растопить снег в ёмкость (нужен кувшин, бурдюк или туесок со свободным местом).
func water_space() -> int:
	var vol := 0
	var IT3 = preload("res://scripts/items.gd")
	for cid: String in ["jug", "water_skin", "flask"]:
		vol += int(inv.get(cid, 0)) * int(3 if cid == "jug" else int(IT3.DEF.get(cid, {}).get("cap_water", 0)))
	return vol - int(inv.get("water", 0))

func melt_ready() -> bool:
	if feet == null or camp == null:
		return false
	var in_cabin: bool = camp.get("cabin_ctl") != null and camp.cabin_ctl.inside
	# в избе снег берут с порога: нужен снег на улице
	if (in_cabin and float(weather.snow) < 0.12) or (not in_cabin and float(feet.snow_depth(hero.position.x, hero.position.z)) < 0.04):
		return false
	return bool(camp.station_near("fire")) and water_space() > 0

func melt_snow() -> void:
	var add := mini(water_space(), 2)   # из ведра снега выходит мало воды: порция — 2 глотка
	if add <= 0:
		_say("Нет свободной ёмкости для воды")
		return
	while add > 0 and inventory != null and not inventory.can_add("water", add):
		add -= 1
	if add <= 0:
		_say("Воду не унести: короб полон")
		return
	if inventory != null:
		inventory.add_item("water", add)
	else:
		inv["water"] = int(inv.get("water", 0)) + add
	if sfx != null:
		sfx.play_at("splash", hero.position + Vector3(0, 0.4, 0), -8.0, 1.3)
	_say("Растопил снег у огня: +%d воды" % add)

func drink() -> void:
	thirst = minf(1.0, thirst + 0.35)
	if ail != null:
		ail.on_drink()
	if sfx != null:
		sfx.play_at("gulp", hero.position + Vector3(0, 0.8, 0), -3.0, randf_range(0.92, 1.08))
	# --- core: кувшины наполняются у воды (3 глотка на кувшин) ---
	# ёмкости (кувшин 3 глотка, бурдюк 4, туесок 2) наполняются у воды; вода весит 0,5 кг за глоток
	var vol := 0
	var IT2 = preload("res://scripts/items.gd")
	for cid: String in ["jug", "water_skin", "flask"]:
		vol += int(inv.get(cid, 0)) * int(3 if cid == "jug" else int(IT2.DEF.get(cid, {}).get("cap_water", 0)))
	if vol > 0 and int(inv.get("water", 0)) < vol:
		var add := vol - int(inv.get("water", 0))
		if inventory != null:
			while add > 0 and not inventory.can_add("water", add):
				add -= 1
			if add > 0:
				inventory.add_item("water", add)
				_say("Напился и набрал воды в ёмкости")
				return
			_say("Напился. Воду не унести: короб полон")
			return
		inv["water"] = vol
		_say("Напился и набрал воды в ёмкости")
		return
	# --- /core ---
	_say("Напился")

func bandage() -> void:
	# --- hunt: повязка из короба; без неё — только зажать рану (hunt.gd) ---
	if hunt != null and hunt.bandage():
		return
	# --- /hunt ---
	bleed = 0.0
	for k in injuries.keys():
		if k != "перелом ноги":
			injuries[k] = minf(float(injuries[k]), 24.0)
	if ail != null:
		ail.on_dressed()
	_say("Раны перевязаны")

# --- build: станции ремесла (inventory.station_ok) — костёр "fire", печь "stove", верстак "camp" ---
func station_near(st: String) -> bool:
	return camp != null and bool(camp.station_near(st))
# --- /build ---

func _say(t: String) -> void:
	msg = t
	msg_t = 3.0

## Ближайший ствол (по сетке препятствий) или INF.
func nearest_tree(p: Vector3, r: float) -> Vector3:
	var c := Vector2i(floori(p.x / 16.0), floori(p.z / 16.0))
	var best := Vector3.INF
	var bd := r * r
	var n := int(ceil(r / 16.0))
	for dz in range(-n, n + 1):
		for dx in range(-n, n + 1):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not tree_grid.has(k):
				continue
			for rec in tree_grid[k]:
				if rec.size() < 4:
					continue
				var t: Transform3D = rec[2]
				var dd := Vector2(t.origin.x - p.x, t.origin.z - p.z).length_squared()
				if dd < bd:
					bd = dd
					best = Vector3(t.origin.x, t.origin.y, t.origin.z)
	return best

## Укрытие от дождя под кроной хвойного дерева, 0..1: ель, пихта и кедр с густыми лапами укрывают почти полностью, сосна — слабо.
const CROWN_COVER := {"spruce": [2.0, 0.9], "fir": [2.0, 0.9], "cedar": [2.2, 0.85], "pine": [1.3, 0.35], "larch": [1.2, 0.25]}
func conifer_cover(p: Vector3) -> float:
	var c := Vector2i(floori(p.x / 16.0), floori(p.z / 16.0))
	var best := 0.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not tree_grid.has(k):
				continue
			for rec in tree_grid[k]:
				if rec.size() < 4:
					continue
				var info: Variant = CROWN_COVER.get(String(rec[3]).rstrip("0123456789"))
				if info == null:
					continue
				var t: Transform3D = rec[2]
				if t.origin.y > p.y + 3.0 or t.origin.y < p.y - 3.0:
					continue
				var sc: float = t.basis.get_scale().y
				var d := Vector2(t.origin.x - p.x, t.origin.z - p.z).length()
				if sc < 0.6:
					continue   # молодняк и подрост не укрывают
				var rad: float = float(info[0]) * minf(sc, 1.6)
				if d < rad:
					# у самого края кроны укрытие слабее, у ствола — полное
					best = maxf(best, float(info[1]) * clampf((rad - d) / (rad * 0.5), 0.0, 1.0))
	return best

## Высота ближайшей GLB-модели дерева; белки не принимают валуны и кусты за стволы.
func tree_height_at(p: Vector3) -> float:
	var c := Vector2i(floori(p.x / 16.0), floori(p.z / 16.0))
	var best := 1e9
	var result := 0.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := Vector2i(c.x + dx, c.y + dz)
			if not tree_grid.has(k):
				continue
			for rec in tree_grid[k]:
				var t: Transform3D = rec[2]
				var d := Vector2(t.origin.x - p.x, t.origin.z - p.z).length_squared()
				if d < best:
					best = d
					var key: String = rec[3]
					if near_mesh.has(key):
						result = (near_mesh[key] as Mesh).get_aabb().size.y * t.basis.get_scale().y
	return result

## Радиус ствола по реальному GLB-габариту и масштабу экземпляра.
func tree_radius_at(p: Vector3) -> float:
	# Крона намного шире ствола; для лазания используем оценку диаметра коры
	# по высоте конкретного экземпляра, а не AABB всей кроны.
	return clampf(0.22 + tree_height_at(p) * 0.026, 0.26, 0.46)

## Удар зверя: часть тела, кровотечение, переломы, отбрасывание.
func hurt(amount: float, from: Vector3, kind: String) -> void:
	# Damage is applied to the player.
	# В творческом режиме урон не должен даже кратковременно запускать смерть,
	# отбрасывание, кровотечение или прерывание текущего действия.
	if creative_mode:
		health = 1.0
		bleed = 0.0
		injuries.clear()
		return
	if health <= 0.0:
		return
	var big := kind in ["bear", "tiger"]
	var roll := randf()
	var part := "нога"
	if roll < (0.2 if big else 0.06):
		part = "голова"
	elif roll < (0.45 if big else 0.2):
		part = "грудь"
	elif roll < 0.65:
		part = "рука"
	var dmg := amount * (1.7 if big and part in ["голова", "грудь"] else 1.0)
	if hero.state == "sit":
		hero._stand_up()
	if inventory != null:
		inventory.abort()
	health = maxf(0.0, health - dmg)
	bleed = minf(1.0, bleed + dmg * 0.6)
	# --- hunt: брызги крови, кровь на одежде, разделка прерывается ---
	if hunt != null:
		hunt.on_hero_hurt(dmg, part, from)
	# --- /hunt ---
	var key := "рана: " + part
	injuries[key] = float(injuries.get(key, 0.0)) + 24.0 + dmg * 80.0
	if ail != null:
		ail.on_hurt(part, kind)
	if part == "нога" and (big or kind == "boar") and randf() < 0.35:
		injuries["перелом ноги"] = 96.0
	var away: Vector3 = hero.position - from
	away.y = 0
	hero.vel += away.normalized() * (6.0 if big else 3.0)
	hero.land_t = 0.4
	hero.land_k = 0.5
	flash.color.a = clampf(0.25 + dmg, 0.0, 0.6)
	if health <= 0.0:
		_die(kind)

func _die(kind: String) -> void:
	if kind == "" and ail != null:
		kind = ail.death_cause()   # смерть от болезни: подпись в экране смерти
	hero.state = "dead"
	dead_t = 6.0
	var who: String = {"wolf": "волки", "bear": "медведь", "tiger": "тигр", "boar": "кабан", "moose": "лось", "wolverine": "росомаха", "fall": "падение с высоты", "fire": "лесной пожар", "lightning": "молния", "infection": "заражение раны", "poison": "отравление", "hypothermia": "переохлаждение", "frost": "обморожение", "sick": "болезнь", "heat": "тепловой удар"}.get(kind, "")
	dead_lbl.text = "Вы погибли" + ("\n" + who if who != "" else "")
	dead_lbl.visible = true

func _respawn() -> void:
	dead_lbl.visible = false
	health = 0.6
	bleed = 0.0
	injuries.clear()
	if ail != null:
		ail.reset()
	hero.soaked = 0.0
	hunger = maxf(hunger, 0.5)
	thirst = maxf(thirst, 0.5)
	warmth = maxf(warmth, 0.5)
	stamina = 1.0
	for k in inv.keys():
		if not preload("res://scripts/items.gd").DEF.get(k, {}).has("tool"):
			inv[k] = int(inv[k]) / 2
	hero.revive(_find_start())

## Множитель скорости от ран: хромота при ранах ноги, сильнее при переломе.
func move_factor() -> float:
	var f := 1.0
	if injuries.has("перелом ноги"):
		f = 0.5
	elif injuries.has("рана: нога"):
		f = 0.78
	if ail != null:
		f *= ail.move_k()
	return f * (0.6 + 0.4 * clampf(health * 2.0, 0.0, 1.0))

const BLOCK_R := {"fungus_snag": 0.22, "birch_dead": 0.2, "snag": 0.25, "snag_b": 0.25, "cherry": 0.15, "fir": 0.36, "cedar": 0.38, "rowan": 0.2, "spruce": 0.4, "pine": 0.32, "birch": 0.28, "bare": 0.3, "spruce_dead": 0.3, "stump": 0.45, "rock": 0.5, "boulder": 0.6, "larch": 0.32, "aspen": 0.26}

func _chunk_seed(cx: int, cz: int) -> int:
	# Один детерминированный seed для каждого чанка, производный от общего seed карты.
	return map_seed + cx * 73856093 + cz * 19349663

const SCATTER_SLICE_USEC := 25000

## Сезонная видимость растений (цветы, грибы, папоротники под снегом): uniform show_k у копий материалов вида (pv.seasonalize).
const ECO := preload("res://scripts/ecology.gd")
const SEASONAL_KINDS := ["fern", "horsetail", "flower", "fireweed", "bells", "daisy", "angelica", "mushroom", "chanterelle"]
var _season_last := {}
var _season_t := 0.0

## Положение в году 0..4 (0 — начало осени, 1 — зима, 2 — весна, 3 — лето).
func veg_season_s() -> float:
	return weather.year_pos() * 4.0 if weather != null else 0.0

## Есть ли вид в сезоне (ягоды, грибы): сбор вне сезона невозможен.
func veg_in_season(kind: String) -> bool:
	return ECO.in_window(kind, veg_season_s())

func update_veg_season(force: bool = false) -> void:
	if weather == null:
		return
	var s := veg_season_s()
	for kind: String in pv.season_mats:
		var v: float = ECO.season_show(kind, s, weather.snow)
		if not force and absf(v - float(_season_last.get(kind, -1.0))) < 0.02:
			continue
		_season_last[kind] = v
		for m: ShaderMaterial in pv.season_mats[kind]:
			m.set_shader_parameter("show_k", v)

## Перепись растительности (для nature_test и замеров): вид -> [x, z, масштаб, ...].
var veg_census := {}
func _census_add(kind: String, x: float, z: float, s: float) -> void:
	if not veg_census.has(kind):
		veg_census[kind] = []
	var a: Array = veg_census[kind]
	a.append(x)
	a.append(z)
	a.append(s)

func _scatter_all(progress_label: Label = null) -> void:
	# вид, попыток на клетку 32 м, масштаб, дальность видимости, тень, правило
	var rules := [
		["spruce", 30, Vector2(0.75, 1.15), 80.0, true, "spruce_t"],
		["pine", 14, Vector2(0.85, 1.15), 80.0, true, "pine_t"],
		["birch", 16, Vector2(0.8, 1.15), 80.0, true, "birch_t"],
		["birch", 5, Vector2(0.8, 1.15), 80.0, true, "edge"],
		["bare", 3, Vector2(0.8, 1.2), 80.0, true, "edge"],
		["spruce_dead", 2, Vector2(0.7, 1.0), 80.0, true, "tree"],
		["spruce", 8, Vector2(0.18, 0.35), 60.0, true, "under"],
		["bush", 30, Vector2(0.8, 1.5), 60.0, false, "under"],
		["fern", 70, Vector2(0.7, 1.2), 45.0, false, "fern"],
		["reeds", 14, Vector2(0.8, 1.4), 80.0, false, "reed"],
		["twig", 60, Vector2(0.8, 1.3), 40.0, false, "under"],
		["pebble", 40, Vector2(0.15, 0.45), 40.0, false, "pebble"],
		["stump", 3, Vector2(0.8, 1.2), 60.0, true, "under"],
		["log", 2, Vector2(0.9, 1.1), 70.0, true, "under"],
		["larch", 3, Vector2(0.85, 1.15), 80.0, true, "larch_t"],
		["aspen", 8, Vector2(0.8, 1.15), 80.0, true, "edge"],
		["berry", 25, Vector2(0.7, 1.3), 40.0, false, "under"],
		["mushroom", 14, Vector2(0.8, 1.4), 30.0, false, "under"],
		["anthill", 1, Vector2(0.8, 1.2), 50.0, true, "under"],
		# --- разнообразие: породы, кустарник и подлесок по среде (раньше были потеряны) ---
		["fir", 8, Vector2(0.85, 1.15), 80.0, true, "fir_t"],
		["cedar", 5, Vector2(0.9, 1.25), 80.0, true, "cedar_t"],
		["rowan", 2, Vector2(0.8, 1.1), 70.0, true, "edge"],
		["willow", 9, Vector2(0.8, 1.4), 60.0, false, "bank"],
		["alder", 8, Vector2(0.8, 1.3), 60.0, false, "bank"],
		["currant", 3, Vector2(0.8, 1.2), 50.0, false, "bank"],
		["horsetail", 8, Vector2(0.8, 1.3), 40.0, false, "bank"],
		["sedge", 8, Vector2(0.8, 1.3), 45.0, false, "bank"],
		["juniper", 5, Vector2(0.8, 1.3), 60.0, false, "rocky_z"],
		["ernik", 5, Vector2(0.8, 1.3), 55.0, false, "rocky_z"],
		["stlanik", 4, Vector2(0.8, 1.3), 55.0, false, "rocky_z"],
		["rose", 4, Vector2(0.8, 1.3), 50.0, false, "meadow"],
		["bells", 8, Vector2(0.8, 1.3), 35.0, false, "meadow"],
		["daisy", 8, Vector2(0.8, 1.3), 35.0, false, "meadow"],
		["angelica", 3, Vector2(0.8, 1.3), 45.0, false, "meadow"],
		["raspberry", 4, Vector2(0.8, 1.3), 45.0, false, "edge"],
		["cherry", 2, Vector2(0.8, 1.1), 60.0, true, "edge"],
		["bilberry", 14, Vector2(0.8, 1.3), 35.0, false, "under"],
		["lingon", 8, Vector2(0.8, 1.3), 30.0, false, "under"],
		["yagel", 10, Vector2(0.8, 1.3), 30.0, false, "under"],
		["cones", 10, Vector2(0.8, 1.2), 30.0, false, "under"],
		["chanterelle", 3, Vector2(0.8, 1.2), 30.0, false, "under"],
		["brushpile", 2, Vector2(0.8, 1.3), 50.0, false, "under"],
		["mosslog", 3, Vector2(0.8, 1.2), 65.0, true, "under"],
		["stump_rot", 3, Vector2(0.8, 1.2), 55.0, true, "under"],
		["stump_mush", 2, Vector2(0.8, 1.2), 50.0, true, "under"],
		["fungus_snag", 1, Vector2(0.8, 1.2), 70.0, true, "tree"],
		["birch_dead", 1, Vector2(0.8, 1.2), 70.0, true, "edge"],
		# болото — только в болотной местности
		["hummock", 14, Vector2(0.8, 1.3), 45.0, false, "bog_z"],
		["sphagnum", 14, Vector2(0.8, 1.3), 40.0, false, "bog_z"],
		["ledum", 8, Vector2(0.8, 1.3), 40.0, false, "bog_z"],
		["cloudberry", 6, Vector2(0.8, 1.3), 35.0, false, "bog_z"],
		["cranberry", 8, Vector2(0.8, 1.3), 35.0, false, "bog_z"],
		["cotton", 8, Vector2(0.8, 1.3), 45.0, false, "bog_z"],
		["sedge", 10, Vector2(0.8, 1.3), 45.0, false, "bog_z"],
		# гарь и бурелом
		["snag_b", 10, Vector2(0.8, 1.2), 70.0, true, "burnt_z"],
		["fireweed", 14, Vector2(0.8, 1.3), 40.0, false, "burnt_z"],
		["windfall", 4, Vector2(0.8, 1.2), 70.0, true, "windfall_z"],
		["snag", 5, Vector2(0.8, 1.2), 70.0, true, "windfall_z"],
		# валуны, плиты и осыпи убраны из мира по просьбе игрока (остались мелкие речные камни и камни кострищ)
		# локации (locations.gd)
		["cedar", 40, Vector2(1.15, 1.55), 85.0, true, "g_cedar"],
		["cones", 30, Vector2(0.8, 1.2), 30.0, false, "g_cone"],
		["chanterelle", 14, Vector2(0.8, 1.2), 30.0, false, "g_chanterelle"],
		["birch", 40, Vector2(0.95, 1.25), 85.0, true, "g_birch"],
		["daisy", 20, Vector2(0.8, 1.3), 35.0, false, "g_birch_flower"],
		["mushroom", 12, Vector2(0.8, 1.3), 30.0, false, "g_birch_flower"],
		["bells", 40, Vector2(0.8, 1.4), 40.0, false, "g_glade_flower"],
		["daisy", 30, Vector2(0.8, 1.4), 40.0, false, "g_glade_flower"],
		["angelica", 10, Vector2(0.9, 1.4), 50.0, false, "g_glade_flower"],
		["raspberry", 28, Vector2(0.9, 1.3), 50.0, false, "g_berry"],
		["bilberry", 24, Vector2(0.9, 1.3), 40.0, false, "g_berry"],
		["currant", 10, Vector2(0.9, 1.3), 50.0, false, "g_berry"],
		["berry", 14, Vector2(0.9, 1.3), 40.0, false, "g_berry"],
		["juniper", 40, Vector2(0.9, 1.5), 60.0, false, "g_stone_juniper"],
		["ernik", 16, Vector2(0.8, 1.2), 55.0, false, "g_stone_juniper"],
		["stump", 26, Vector2(0.7, 1.2), 60.0, true, "g_clearcut"],
		["fireweed", 40, Vector2(0.8, 1.3), 40.0, false, "g_clearcut"],
		["raspberry", 12, Vector2(0.9, 1.3), 50.0, false, "g_clearcut"],
		["spruce", 10, Vector2(0.18, 0.35), 60.0, true, "g_clearcut"],
		["mushroom", 36, Vector2(0.8, 1.3), 30.0, false, "g_mush"],
		["chanterelle", 24, Vector2(0.8, 1.2), 30.0, false, "g_mush"],
	]
	if gen_ver >= 3:
		rules = preload("res://scripts/nature_rules.gd").RULES.duplicate()
		eco = preload("res://scripts/ecology.gd").new()
		eco.setup(self)
	var _scatter_t0 := Time.get_ticks_msec()
	var tree_count := 0
	var cache := {}
	var cache_lod := {}
	var _scatter_slice_t0 := Time.get_ticks_usec()
	for r in rules:
		if not cache.has(r[0]):
			cache[r[0]] = _variants(r[0])
			if gen_ver >= 3 and r[0] in SEASONAL_KINDS:
				pv.seasonalize(String(r[0]), cache[r[0]])
			if r[0] in TREE_KINDS:
				pv.lod = true
				cache_lod[r[0]] = _variants(r[0])
				pv.lod = false
	var cells := int(SIZE / CELL)
	for cz in cells:
		for cx in cells:
			var rng := RandomNumberGenerator.new()
			# gen_ver 2: раскладка зависит от seed мира и ячейки; gen_ver 1 (старые сохранения) — прежняя фиксированная
			rng.seed = (cz * 1000 + cx) if gen_ver < 2 else _chunk_seed(cx, cz) ^ 0x5bd1e995
			var x0 := cx * CELL - SIZE * 0.5
			var z0 := cz * CELL - SIZE * 0.5
			for r in rules:
				var vars: Array = cache[r[0]]
				if vars.is_empty():
					push_warning("Scatter skipped species with no mesh variants: " + String(r[0]))
					continue
				var per_var := []
				for v in vars:
					per_var.append([])
				var pick_kind: String = r[0] if r[0] in PICK else ""
				var attempts := int(r[1]) * 4
				if r[0] in FOREST_DENSITY_SPECIES:
					attempts = int(round(float(attempts) * (FOREST_DENSITY_V3 if gen_ver >= 3 else FOREST_DENSITY_MULTIPLIER)))
				var v3_tree: bool = gen_ver >= 3 and r[0] in TREE_KINDS and (String(r[5]).begins_with("e_") )
				for k in attempts:
					var x := x0 + rng.randf() * CELL
					var z := z0 + rng.randf() * CELL
					if not _accept(r[5], x, z, rng):
						continue
					var vi := rng.randi() % vars.size()
					var sc: Vector2 = r[2]
					var s := rng.randf_range(sc.x, sc.y)
					if v3_tree and String(r[5]) != "e_young_conifer":
						s = eco.tree_scale(String(r[0]), eco.env_at(x, z), rng)
					if gen_ver >= 3 and (r[0] in TREE_KINDS or r[0] in ["bare", "spruce_dead", "birch_dead", "snag", "snag_b", "fungus_snag"]):
						var cr: float = eco.crown_r(String(r[0]), s)
						if not eco.spacing_ok(x, z, cr):
							continue
						eco.spacing_add(x, z, cr)
					var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.1), s))
					if r[0] == "log":
						# наклон по рельефу: концы лежат на земле
						var ax0: Vector3 = b.x.normalized()
						var h1 := height(x + ax0.x * 2.5, z + ax0.z * 2.5)
						var h0 := height(x - ax0.x * 2.5, z - ax0.z * 2.5)
						var tilt := atan2(h1 - h0, 5.0)
						b = Basis(ax0.cross(Vector3.UP).normalized(), tilt) * b
					per_var[vi].append(Transform3D(b, Vector3(x, height(x, z) - 0.05, z)))
					_census_add(String(r[0]), x, z, s)
					if r[0] in TREE_KINDS:
						tree_count += 1
					var by: float = height(x, z) - 0.05
					if r[0] in ["rock", "mossrock", "slab", "outcrop", "split_rock"]:
						# камень — твёрдый купол: на него можно встать или залезть
						var rsc: Vector3 = vars[vi][2]
						var hr: float = (rsc.x + rsc.z) * 0.45 * s
						var ht: float = rsc.y * 0.9 * s
						if ht > 0.12:
							_add_solid([0, Vector3(x, by, z), Vector3.ZERO, hr, ht])
						# высокий камень (выше пояса) — преграда для людей и зверей; низкий можно перешагнуть
						if ht > 0.85:
							_add_blocker(x, z, maxf(hr * 0.96 + 0.12, 0.55))
					elif r[0] == "stump":
						_add_solid([2, Vector3(x, by, z), Vector3.ZERO, 0.45 * s, 0.75 * s])
					elif r[0] == "log":
						var ax1: Vector3 = b.x
						var o := Vector3(x, by, z)
						var lhalf: float = maxf(1.6, (vars[vi][0] as Mesh).get_aabb().size.x * 0.5 - 0.2)
						_add_solid([1, o - ax1 * lhalf + b.y * 0.3, o + ax1 * lhalf + b.y * 0.28, 0.34 * s, 0.0])
					elif r[0] == "mosslog" or r[0] == "windfall":
						_add_log_solid(Transform3D(b, Vector3(x, by, z)), vars[vi], String(r[0]))
					else:
						var br: float = BLOCK_R.get(r[0], 0.0)
						if br > 0.0 and not (r[0] == "spruce" and (r[5] == "under" or r[5] == "e_young_conifer")):
							_add_blocker(x, z, br * s)
					if r[0] == "log":
						var ax: Vector3 = b.x.normalized()
						var yaw := atan2(ax.z, -ax.x)
						for t in [-1.2, 1.2]:
							var sx: float = x + ax.x * t
							var sz: float = z + ax.z * t
							_add_seat(Vector3(sx, height(sx, sz) + 0.62 * s, sz), yaw)
					if r[0] == "stump":
						_add_seat(Vector3(x, height(x, z) + 0.7 * s, z), rng.randf() * TAU)
				for vi in vars.size():
					var all_xs: Array = per_var[vi]
					if all_xs.is_empty():
						continue
					var is_tree: bool = cache_lod.has(r[0])
					# Узкие куски MultiMesh: камера отсекает MultiMesh целиком по его AABB. Куски по клетке 64 м почти всегда
					# задевали пирамиду камеры, и рисовались деревья позади и сбоку (замер: 1,9 млн из 2,5 млн треугольников деревьев
					# были вне кадра). Деревья и тяжёлые группы кустов режутся на куски по 16 м.
					var csz: float = _scatter_chunk_m(is_tree, vars[vi][0], all_xs.size())
					var chunks: Array = _chunk_indices(all_xs, csz)
					# id деревьев выдаются в прежнем порядке (по экземплярам вида), чтобы сохранения «срубленных» не сбились
					var tree_ids_all := []
					if is_tree:
						for t0: Transform3D in all_xs:
							tree_ids_all.append(_next_tree_id(t0.origin, String(r[0])))
					for ch: Array in chunks:
						var xs: Array = []
						for ii in ch:
							xs.append(all_xs[ii])
						var mm := MultiMesh.new()
						mm.transform_format = MultiMesh.TRANSFORM_3D
						mm.mesh = cache_lod[r[0]][vi][0] if is_tree else vars[vi][0]
						mm.instance_count = xs.size()
						for i in xs.size():
							mm.set_instance_transform(i, xs[i])
						var mmi := MultiMeshInstance3D.new()
						mmi.multimesh = mm
						if csz > 0.0:
							# карточки листвы — одна точка в сетке, а размер добавляет вершинный шейдер: AABB занижен на размер карточки
							mmi.extra_cull_margin = CARD_CULL_MARGIN if is_tree else 2.0
						mmi.visibility_range_end = r[3] * (1.0 if is_tree else veg_range_k)
						if not is_tree:
							mmi.set_meta("vr0", float(r[3]))   # исходная дальность: настройки качества пересчитывают её
						mmi.visibility_range_end_margin = 22.0
						mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
						mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if r[4] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						add_child(mmi)
						_tools_records(mm, xs, String(r[0]), vars[vi])
						# Кадр уступаем только когда бюджет времени исчерпан: один кадр на каждую группу
						# давал тысячи кадров загрузки; деревья регистрируются ниже без пропусков.
						if Time.get_ticks_usec() - _scatter_slice_t0 > SCATTER_SLICE_USEC:
							if progress_label != null and is_instance_valid(progress_label):
								progress_label.text = "TAIGA\\nВосстановление леса… %d%%" % int(100.0 * float(cz * cells + cx) / float(cells * cells))
							await get_tree().process_frame
							_scatter_slice_t0 = Time.get_ticks_usec()
						if is_tree:
							var key: String = r[0] + str(vi)
							near_mesh[key] = vars[vi][0]
							for i in xs.size():
								var o: Vector3 = xs[i].origin
								var gk := Vector2i(floori(o.x / 16.0), floori(o.z / 16.0))
								if not tree_grid.has(gk):
									tree_grid[gk] = []
								tree_grid[gk].append([mm, i, xs[i], key, tree_ids_all[ch[i]]])
						if pick_kind != "":
							var pk := pick_kind
							if pk == "mushroom" and vi < 2:
								pk = "amanita"
							for i in xs.size():
								var po0: Vector3 = xs[i].origin
								var pki0 := pk
								# среди камней на скалистом месте и у каждого четвёртого попадается кремень
								if pk == "pebble" and (cliff_k(po0.x, po0.z) > 0.15 or posmod(int(po0.x * 7.3) + int(po0.z * 3.1), 4) == 0):
									pki0 = "flint"
								_add_pick(po0, pki0, mm, i)

	# Fail-safe: if biome/zone filters leave the starting area empty, place a small visible grove around spawn.
	# This only activates when the whole map scatter produced fewer than 12 tree placements.
	if tree_count < 12:
		var start := _find_start()
		var fallback: Array = cache.get("spruce", [])
		if fallback.is_empty():
			fallback = []
			for i in 6:
				fallback.append(pv.spruce(88000 + i))
		var grouped := []
		for v in fallback:
			grouped.append([])
		var frng := RandomNumberGenerator.new()
		frng.seed = map_seed + 887766
		for i in 24:
			var a := TAU * float(i) / 24.0 + frng.randf_range(-0.12, 0.12)
			var radius := frng.randf_range(13.0, 32.0)
			var x := start.x + cos(a) * radius
			var z := start.z + sin(a) * radius
			if height(x, z) < water_level(x, z) + 0.3:
				continue
			var vi := frng.randi() % grouped.size()
			var scale := frng.randf_range(0.85, 1.25)
			var basis := Basis(Vector3.UP, frng.randf() * TAU).scaled(Vector3(scale, scale, scale))
			grouped[vi].append(Transform3D(basis, Vector3(x, height(x, z) - 0.05, z)))
		for vi in grouped.size():
			if grouped[vi].is_empty() or fallback[vi].size() < 2 or not (fallback[vi][0] is Mesh):
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = fallback[vi][0]
			mm.instance_count = grouped[vi].size()
			for j in grouped[vi].size():
				mm.set_instance_transform(j, grouped[vi][j])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mmi)
			print("SCATTER_START_GROVE variant=", vi, " instances=", mm.instance_count)
	print("SCATTER_TREE_TOTAL=", tree_count, " fallback_grove=", tree_count < 12, " gen_ver=", gen_ver, " scatter_ms=", Time.get_ticks_msec() - _scatter_t0)

## Размер куска MultiMesh (м) для расстановки: деревья и тяжёлые группы кустов и мелочи — 16 м, остальное — как раньше (клетка 64 м).
var _mesh_tris_cache := {}
func _mesh_tris(m: Mesh) -> int:
	if m == null:
		return 0
	if _mesh_tris_cache.has(m):
		return _mesh_tris_cache[m]
	var t := 0
	for si in m.get_surface_count():
		t += m.surface_get_array_index_len(si) / 3 if m.surface_get_array_index_len(si) > 0 else m.surface_get_array_len(si) / 3
	_mesh_tris_cache[m] = t
	return t

func _scatter_chunk_m(is_tree: bool, m: Mesh, n: int = 0) -> float:
	if OS.get_environment("TAIGA_NO_CHUNKS") != "":
		return 0.0   # переключатель для замеров «до/после» (tests/gfx_probe.gd): прежние куски по клетке 64 м
	if is_tree:
		return TREE_CHUNK_M
	# не деревья: режем лишь группы, где за пределами кадра легко пропадает много треугольников (n экземпляров × треугольники >= порога).
	# Каждый MultiMesh стоит ~4 КБ памяти, поэтому лёгкие и редкие группы остаются целыми (замер: порог 12000 даёт +2 тыс. MultiMesh и
	# снимает основную долю лишних треугольников кустов, папоротников и мелочи)
	return 16.0 if n * _mesh_tris(m) >= CHUNK_TRIS_MIN else 0.0

## Индексы экземпляров, сгруппированные по клеткам size метров (0 — одна группа). Порядок внутри группы сохраняется.
## Группы — обычные Array (ссылочные): PackedInt32Array внутри словаря при append копируется и остаётся пустым.
func _chunk_indices(xs: Array, size: float) -> Array:
	if size <= 0.0 or xs.size() <= 1:
		var all := []
		for i in xs.size():
			all.append(i)
		return [all]
	var groups := {}
	for i in xs.size():
		var o: Vector3 = (xs[i] as Transform3D).origin
		var gk := Vector2i(floori(o.x / size), floori(o.z / size))
		if not groups.has(gk):
			groups[gk] = []
		groups[gk].append(i)
	return groups.values()

func _split_cell(xs: Array, x0: float, z0: float, fine: bool) -> Array:
	if not fine:
		return [xs]
	var g: Array = [[], [], [], []]
	for t: Transform3D in xs:
		var qx := 1 if t.origin.x - x0 >= CELL * 0.5 else 0
		var qz := 1 if t.origin.z - z0 >= CELL * 0.5 else 0
		g[qz * 2 + qx].append(t)
	return g.filter(func(a: Array) -> bool: return not a.is_empty())

## MultiMesh с плавным исчезновением по дальности: в custom.x — дальность, custom.y = -1 у
## лёгкой дальней версии дерева (вблизи она перетекает в детальную, см. fade.gdshaderinc).
func _vis_multimesh(mesh: Mesh, xs: Array, far: float, lod_tree: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xs.size()
	var cd := Color(far, -1.0 if lod_tree else 0.0, 0.0, 0.0)
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
		mm.set_instance_custom_data(i, cd)
	return mm

func _place_cell_records(mm: MultiMesh, xs: Array, r: Array, vi: int, vars: Array, is_tree: bool, pick_kind: String) -> void:
	if is_tree:
		var key: String = r[0] + str(vi)
		near_mesh[key] = vars[vi][0]
		for i in xs.size():
			var o: Vector3 = xs[i].origin
			var gk := Vector2i(floori(o.x / 16.0), floori(o.z / 16.0))
			if not tree_grid.has(gk):
				tree_grid[gk] = []
			_tree_id += 1
			tree_grid[gk].append([mm, i, xs[i], key, _tree_id])
	if pick_kind != "":
		var pk := pick_kind
		if pk == "mushroom" and vi < 2:
			pk = "amanita"
		for i in xs.size():
			var po: Vector3 = xs[i].origin
			# --- tools: среди камней на скалистом месте попадается кремень
			var pki := pk
			if pk == "pebble" and (cliff_k(po.x, po.z) > 0.15 or posmod(int(po.x * 7.3) + int(po.z * 3.1), 4) == 0):
				pki = "flint"
			_add_pick(po, pki, mm, i)
	_tools_records(mm, xs, String(r[0]), vars[vi])

## --- tools: места сбора (кусты, ягодники) и бурелом под топор.
func _tools_records(mm: MultiMesh, xs: Array, kind: String, v: Array) -> void:
	# --- core: замшелые камни, гнилые пни и валежины — места сбора мха (world_tools.MOSS_KINDS) ---
	if kind in ["mossrock", "stump_rot", "stump_mush", "mosslog"]:
		for t: Transform3D in xs:
			var mk := Vector2i(floori(t.origin.x / 8.0), floori(t.origin.z / 8.0))
			if not res_spots.has(mk):
				res_spots[mk] = []
			res_spots[mk].append([t.origin, kind])
	# --- /core ---
	if kind in ["bush", "willow", "alder", "reeds", "sedge", "cotton", "juniper", "stlanik", "rowan", "rose", "ernik", "cherry", "fireweed", "raspberry", "currant", "bilberry", "lingon", "cranberry", "cloudberry", "daisy", "bells", "angelica", "horsetail", "cones"]:
		for t: Transform3D in xs:
			var k := Vector2i(floori(t.origin.x / 8.0), floori(t.origin.z / 8.0))
			if not res_spots.has(k):
				res_spots[k] = []
			res_spots[k].append([t.origin, kind])
	elif kind in ["fallen0", "fallen1", "mosslog"]:
		for i in xs.size():
			var t: Transform3D = xs[i]
			var s := t.basis.x.length()
			var a := Vector3.ZERO
			var b := Vector3.ZERO
			var r := 0.3
			if kind == "mosslog":
				var hl: float = float(v[1]) * 0.5
				r = float(v[2]) * s
				a = t * Vector3(-hl, float(v[2]) * 0.8, 0)
				b = t * Vector3(hl, float(v[2]) * 0.7, 0)
			else:
				r = float(v[2]) * s
				a = t * Vector3(float(v[4]), float(v[3]), 0)
				b = t * Vector3(float(v[4]) + float(v[1]) * 0.85, 0.12, 0)
			var k := Vector2i(floori((a.x + b.x) * 0.5 / 16.0), floori((a.z + b.z) * 0.5 / 16.0))
			if not fallen_spots.has(k):
				fallen_spots[k] = []
			fallen_spots[k].append({"kind": kind, "mm": mm, "i": i, "xf": t, "a": a, "b": b, "r": r})

# ---------- занятость места: стволы, камни и поваленные деревья не пересекаются ----------
var occ := {}
const FOOT_R := {"scree": 1.2, "brushpile": 0.9, "bones": 0.8, "cones": 0.9, "windfall": 1.5, "stump": 0.4, "stump_rot": 0.5, "stump_mush": 0.45, "anthill": 0.6, "hummock": 0.4, "berry": 0.3, "bilberry": 0.6, "ledum": 0.6, "cloudberry": 0.6, "cranberry": 0.6, "lingon": 0.6, "bush": 0.4, "juniper": 0.5, "stlanik": 0.8}
const HUG := ["scree", "brushpile", "bones", "cones", "chanterelle", "twig", "pebble", "bilberry", "ledum", "cloudberry", "cranberry", "lingon", "hummock", "mushroom"]
const ROCKISH := ["rock", "slab", "mossrock", "split_rock", "outcrop", "scree"]
var cliff_mmi: Array = []

func _rock_half_extents(v: Array) -> Vector3:
	if v.size() > 2 and v[2] is Vector3:
		return v[2]
	if not v.is_empty() and v[0] is Mesh:
		return (v[0] as Mesh).get_aabb().size * 0.5
	return Vector3.ONE

func _occ_radius(kind: String, v: Array, s: float) -> float:
	if kind in TREE_KINDS or kind in ["bare", "spruce_dead", "snag", "snag_b"]:
		return (0.5 if s > 0.5 else 0.0) * s
	if kind in ROCKISH:
		var rsc: Vector3 = _rock_half_extents(v)
		return (rsc.x + rsc.z) * 0.62 * s
	if kind in ["fungus_snag", "birch_dead"]:
		return 0.4 * s
	match kind:
		"stump", "anthill", "stump_rot", "stump_mush", "brushpile":
			return 0.6 * s
		"scree":
			return 1.3 * s
		"windfall":
			return 2.2 * s
		"bush", "willow", "alder", "juniper", "stlanik", "rose", "berry", "cherry", "raspberry", "currant", "ernik", "angelica":
			return 0.35 * s
	return 0.0

func _occ_free(x: float, z: float, r: float) -> bool:
	var gx := floori(x / 4.0)
	var gz := floori(z / 4.0)
	var reach := int(ceil((r + 3.0) / 4.0))
	for ix in range(gx - reach, gx + reach + 1):
		for iz in range(gz - reach, gz + reach + 1):
			var k := Vector2i(ix, iz)
			if not occ.has(k):
				continue
			for e: Vector3 in occ[k]:
				if Vector2(x - e.x, z - e.y).length() < r + e.z:
					return false
	return true

func _occ_add(x: float, z: float, r: float) -> void:
	var k := Vector2i(floori(x / 4.0), floori(z / 4.0))
	if not occ.has(k):
		occ[k] = []
	occ[k].append(Vector3(x, z, minf(r, 3.0)))

func _occ_free_line(a: Vector3, b: Vector3, r: float) -> bool:
	var n := int(ceil(a.distance_to(b) / 1.2)) + 1
	for i in n:
		var p := a.lerp(b, float(i) / float(n - 1))
		if not _occ_free(p.x, p.z, r):
			return false
	return true

func _occ_add_line(a: Vector3, b: Vector3, r: float) -> void:
	var n := int(ceil(a.distance_to(b) / 1.2)) + 1
	for i in n:
		var p := a.lerp(b, float(i) / float(n - 1))
		_occ_add(p.x, p.z, r)

## Скальные стены уступов: высокие глыбы вдоль обрыва и осыпь камней у подножия.
func _cliff_rocks(vars: Array) -> void:
	if vars.is_empty():
		push_warning("Cliff rock variants are empty; skipping cliff scatter")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed + 4711
	var per_var := []
	for v in vars:
		per_var.append([])
	var half := SIZE * 0.5 - 4.0
	var step := 3.2
	var z := -half
	while z < half:
		var x := -half
		while x < half:
			var px := x + rng.randf_range(-0.8, 0.8)
			var pz := z + rng.randf_range(-0.8, 0.8)
			var gx := height(px + 1.0, pz) - height(px - 1.0, pz)
			var gz := height(px, pz + 1.0) - height(px, pz - 1.0)
			var g := Vector2(gx, gz)
			if g.length() > 3.0:
				var up := g.normalized()
				var hb := height(px - up.x * 2.5, pz - up.y * 2.5)
				var ht := height(px + up.x * 2.5, pz + up.y * 2.5)
				var dh := ht - hb
				if dh > 3.0:
					var vi := rng.randi() % vars.size()
					var rsc: Vector3 = _rock_half_extents(vars[vi])
					var sxz := rng.randf_range(2.0, 3.2)
					var sy := dh * rng.randf_range(0.75, 1.05) / rsc.y
					var b := Basis(Vector3.UP, atan2(up.x, up.y) + rng.randf_range(-0.5, 0.5)).scaled(Vector3(sxz, sy, sxz * 0.8))
					var o := Vector3(px - up.x * 0.6, hb - 0.4, pz - up.y * 0.6)
					per_var[vi].append(Transform3D(b, o))
					_add_blocker(o.x, o.z, sxz * 0.72)
					_occ_add(o.x, o.z, sxz * 0.9)
					# осыпь у подножия
					for k in 2:
						if rng.randf() < 0.4:
							var d := rng.randf_range(1.8, 4.5)
							var sx2 := px - up.x * d + rng.randf_range(-1.5, 1.5)
							var sz2 := pz - up.y * d + rng.randf_range(-1.5, 1.5)
							var s2 := rng.randf_range(0.3, 1.1)
							var vj := rng.randi() % vars.size()
							per_var[vj].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s2, s2, s2)), Vector3(sx2, height(sx2, sz2) - 0.08, sz2)))
			x += step
		z += step
	for vi in vars.size():
		var xs: Array = per_var[vi]
		if xs.is_empty():
			continue
		# по клеткам 64 м: одна сетка на всю карту не отсекалась и рисовалась целиком
		var groups := {}
		for t: Transform3D in xs:
			var gk := Vector2i(floori(t.origin.x / CELL), floori(t.origin.z / CELL))
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(t)
		for gk in groups:
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = _vis_multimesh(vars[vi][0], groups[gk], 95.0, false)
			mmi.visibility_range_end = 0.0 # дальность контролирует per-instance fade, без резкого появления чанка
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
			cliff_mmi.append(mmi)
	print("cliff rocks ", per_var.reduce(func(acc, a): return acc + a.size(), 0))

func _accept(kind: String, x: float, z: float, rng: RandomNumberGenerator) -> bool:
	if road != null and road.dist(x, z) < road.CLEAR:
		return false
	var y := height(x, z)
	if kind == "boulder":
		return (1.0 - normal_at(x, z).y) > 0.3 and y > WATER_Y + 0.5 and rng.randf() < 0.35
	if kind == "reed":
		return y > WATER_Y - 0.5 and y < WATER_Y + 0.35 and rng.randf() < 0.9
	if kind == "pebble":
		return y > WATER_Y - 0.6 and y < WATER_Y + 1.2 or rng.randf() < 0.15
	if y < WATER_Y + 0.3:
		return kind == "rock" and y > WATER_Y - 0.8 and rng.randf() < 0.3
	if kind.begins_with("g_"):
		# rng расходуется как раньше (раскладка не сдвигается); у воды локационные деревья не растут
		var g_ok: bool = locations != null and locations.accept(kind, x, z, rng)
		if g_ok and y < WATER_Y + 0.35 and kind in ["g_cedar", "g_birch", "g_clearcut", "g_stone_juniper"]:
			return false
		return g_ok
	if kind.begins_with("e_"):
		return eco != null and eco.accept(kind, x, z, rng)
	var slope := 1.0 - normal_at(x, z).y
	var fd := forest_density(x, z)
	var bio := biome(x, z)
	var zn := zone(x, z)
	match kind:
		"burnt_z":
			return zn == 1 and slope < 0.35 and rng.randf() < 0.85
		"windfall_z":
			return zn == 4 and slope < 0.3 and rng.randf() < 0.8
		"bog_z":
			return zn == 2 and slope < 0.2 and rng.randf() < 0.9
		"rocky_z":
			# Камни остаются локальными элементами склонов, а не отдельным биомом.
			return slope > 0.16 and y > WATER_Y + 0.8 and rng.randf() < clampf((slope - 0.12) * 1.8, 0.08, 0.42)
		"meadow":
			return zn == 0 and slope < 0.2 and rng.randf() < (1.0 - fd) * 0.8
		"bank":
			return slope < 0.3 and y < WATER_Y + 0.9 and river_dist(x, z) < 22.0 and rng.randf() < 0.8
	# на гари и болоте живого леса мало; отдельного каменного биома больше нет
	if zn == 2 and kind in ["grass", "under", "fern"]:
		return false   # на болоте обычной травы, кустов и папоротника нет
	var zk: float = [1.0, 0.06, 0.25, 0.3, 0.7][zn]
	if kind.ends_with("_t") or kind in ["tree", "edge", "under", "fern"]:
		if rng.randf() > zk:
			return false
	match kind:
		"spruce_t":
			return slope < 0.25 and rng.randf() < fd * fd * clampf(1.0 - bio * 0.8 - 0.2, 0.15, 1.0)
		"pine_t":
			return slope < 0.25 and rng.randf() < fd * clampf(0.3 + bio * 0.8, 0.05, 1.0)
		"birch_t":
			return slope < 0.25 and rng.randf() < fd * clampf(0.15 - bio * 0.9, 0.0, 1.0)
		"fir_t":
			# пихтач: тёмные сырые низины
			return slope < 0.25 and y < WATER_Y + 6.0 and rng.randf() < fd * fd * clampf(0.5 - bio * 0.8, 0.0, 1.0)
		"cedar_t":
			# кедрач: возвышенности
			return slope < 0.3 and y > WATER_Y + 6.0 and rng.randf() < fd * clampf(0.15 + bio * 0.5, 0.0, 0.6)
		"river":
			return slope < 0.35 and river_dist(x, z) < 16.0 and rng.randf() < 0.6
		"rocky":
			return rng.randf() < clampf(bio, 0.0, 1.0) * 0.8 + slope * 0.5
		"larch_t":
			return slope < 0.3 and rng.randf() < fd * clampf(0.2 + bio * 0.6, 0.05, 0.8)
		"tree":
			return slope < 0.25 and rng.randf() < fd * fd
		"edge":
			return slope < 0.25 and rng.randf() < fd * (1.0 - fd) * 3.0
		"under":
			return slope < 0.3 and rng.randf() < fd * 0.8
		"fern":
			return slope < 0.3 and rng.randf() < fd * 0.7
		"grass":
			return slope < 0.32 and rng.randf() < (1.0 - fd) * 0.9 + 0.15
		"rock":
			return slope > 0.15 or rng.randf() < 0.15 + maxf(bio, 0.0) * 0.6
		"boulder":
			return slope > 0.3 and rng.randf() < 0.3
	return true


# ======================================================================
# --- core: сохранение (save.gd), настройки (settings.gd), справочник (guide.gd), меню,
# утварь (миска, ложка, горячее), жирник. ---

var saver            # save.gd: реестр разделов, автосохранение
var settings         # settings.gd: качество, кадры, звук; панель
var guide            # guide.gd: «Справочник»
var core_ui: CanvasLayer  # слой справочника, настроек и меню
var lamp_lit := false
var _lamp_h := 0.0

func _core_setup(_ui: CanvasLayer) -> void:
	# свой слой поверх листов лагеря (camp_ui — слой 2)
	var ui := CanvasLayer.new()
	ui.layer = 5
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	core_ui = ui
	settings = preload("res://scripts/settings.gd").new()
	settings.main = self
	ui.add_child(settings)
	guide = preload("res://scripts/guide.gd").new()
	guide.main = self
	ui.add_child(guide)
	survival = preload("res://scripts/survival.gd").new()
	survival.setup(self)
	add_child(survival)
	ail = preload("res://scripts/health.gd").new()
	ail.main = self
	add_child(ail)
	raft = preload("res://scripts/raft.gd").new()
	raft.main = self
	add_child(raft)
	vehicle = preload("res://scripts/vehicle.gd").new()
	add_child(vehicle)
	var cpose := _car_pose()
	vehicle.setup(self, cpose[0], cpose[1])
	if streamed and gen_ver < 6:
		station = preload("res://scripts/station.gd").new()
		add_child(station)
		station.setup(self)
		route = preload("res://scripts/route_sites.gd").new()
		add_child(route)
		route.setup(self)     # после станции: контейнеры мест используют её обыск и сохранение
	fishing = preload("res://scripts/fishing.gd").new()
	fishing.main = self
	add_child(fishing)
	preserve = preload("res://scripts/preserve.gd").new()
	preserve.main = self
	add_child(preserve)
	garden = preload("res://scripts/garden.gd").new()
	garden.main = self
	add_child(garden)
	saver = preload("res://scripts/save.gd").new()
	saver.main = self
	add_child(saver)
	saver.register("main", self, 10)
	saver.register("weather", weather, 20)
	saver.register("feet", feet, 30)
	saver.register("tools", tools_world, 40)
	saver.register("camp", camp, 50)
	saver.register("garden", garden, 55)   # garden.gd: посевы на грядках (после построек)
	saver.register("locations", locations, 60)
	saver.register("animals", animals, 80)
	saver.register("wild", weather.fire, 85)   # wildfire.gd: пожар, гарь, молнии, события дня
	saver.register("hunt", hunt, 90)
	saver.register("raft", raft, 95)
	saver.register("preserve", preserve, 96)
	saver.register("fishing", fishing, 97)
	saver.register("health", ail, 98)
	# меню «Продолжить / Новая игра» (без экрана и в тестах — сразу в игру)
	var auto := OS.get_environment("SAVE_AUTO")
	if OS.get_environment("UI_SHOTS") != "":
		var us: Node = preload("res://scripts/ui_shots.gd").new()
		us.set("main", self)
		add_child(us)
	if OS.get_environment("SAVE_TEST") != "":
		var st: Node = preload("res://scripts/save_test.gd").new()
		st.set("main", self)
		st.set("mode", OS.get_environment("SAVE_TEST"))
		add_child(st)
	if DisplayServer.get_name() == "headless" or OS.get_environment("SHOTS") != "" or OS.get_environment("UI_SHOTS") != "" or auto != "":
		if auto == "load":
			saver.load_game()
		saver.enabled = auto != ""
		return
	# Новая игра перезагружает сцену ради применения нового seed до генерации мира.
	# Флаг, созданный стартовым меню, запрещает повторно показывать меню и оставлять
	# дерево на паузе после этой перезагрузки.
	if FileAccess.file_exists("user://pending_new_game.flag"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://pending_new_game.flag"))
		get_tree().paused = false
		saver.enabled = true
		return
	if FileAccess.file_exists("user://pending_continue.flag"):
		# продолжение из стартовой сцены (boot.gd): сразу загружаем сохранение
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://pending_continue.flag"))
		get_tree().paused = false
		saver.load_game()
		saver.enabled = true
		_say("Игра загружена")
		return
	var menu: Control = preload("res://scripts/start_menu.gd").new()
	menu.main = self
	ui.add_child(menu)

## Еда и питьё из короба: из миски (и ложкой) сытнее, горячее греет. Возвращает [сытость, жажда, здоровье].
func core_eat(id: String, e: Array) -> Array:
	var d: Dictionary = preload("res://scripts/items.gd").DEF.get(id, {})
	var k := 1.0
	var cooked: bool = bool(d.get("bowl", false)) or id in ["meat_cooked", "fish_cooked"]
	if cooked and float(e[0]) > 0.0 and (int(inv.get("bowl", 0)) > 0 or int(inv.get("clay_bowl", 0)) > 0):
		k = 1.25 + (0.1 if int(inv.get("spoon", 0)) > 0 else 0.0)
	if d.has("warm"):
		warmth = minf(1.0, warmth + float(d["warm"]))
	return [float(e[0]) * k, e[1], e[2]]

## Раз в 0,25 с: жирник ночью горит, пока есть жир (кусок — на 6 игровых часов).
func _core_tick(dt: float) -> void:
	var want: bool = int(inv.get("oil_lamp", 0)) > 0 and day_factor < 0.5 and (int(inv.get("fat", 0)) > 0 or _lamp_h > 0.0)
	var torch_on: bool = hero != null and hero.tools != null and hero.tools.has_method("torch_lit") and bool(hero.tools.torch_lit())
	if want:
		_lamp_h -= dt / 75.0
		if _lamp_h <= 0.0:
			if int(inv.get("fat", 0)) > 0:
				inv["fat"] = int(inv["fat"]) - 1
				if int(inv["fat"]) <= 0:
					inv.erase("fat")
				_lamp_h = 6.0
			else:
				want = false
	want = want or torch_on
	if want != lamp_lit:
		lamp_lit = want
		if want and not torch_on:
			_say("Жирник зажжён")

## Раздел «main» сохранения: время, герой, статы, короб, рука и пояс.
func to_save() -> Dictionary:
	var SV = preload("res://scripts/save.gd")
	var t: Node = hero.tools
	return {"t_hours": t_hours, "day": day_count, "map_seed": map_seed, "gen_ver": gen_ver, "fog": fog_map().to_save(), "picked": _picked.keys(), "station": station.to_save() if station != null else {}, "stream": chunk_stream.to_save() if streamed and chunk_stream != null else {}, "hunger": hunger, "thirst": thirst, "warmth": warmth,
		"stamina": stamina, "health": health, "bleed": bleed, "injuries": injuries.duplicate(),
		"inv": inv.duplicate(), "worn": worn.duplicate(true), "skis_on": skis_on, "car": [vehicle.position.x, vehicle.position.z, vehicle.yaw, vehicle.fuel, vehicle.missing.duplicate()] if vehicle != null else [], "pos": SV.enc(_save_pos()), "yaw": float(hero.body.rotation.y),
		"cam_yaw": float(rig.rotation.y), "held": String(t.held) if t != null else "",
		"belt": (t.belt as Array).duplicate() if t != null else [], "lamp_h": _lamp_h, "torch_left": float(t.get("torch_left")) if t != null and t.get("torch_left") != null else 0.0,
		"back": String(t.get("back")) if t != null and t.get("back") != null else "",
		"logs": int(t.get("logs")) if t != null and t.get("logs") != null else 0,
		"bundle": _bundle_save(t), "surv": survival.to_save() if survival != null else {}}

## Позиция для сохранения: внутри избы внутренняя локация висит над миром — пишем место у двери снаружи.
func _save_pos() -> Vector3:
	if station != null and station.inside:
		return station.outside_pos()
	if vehicle != null and vehicle.kunga != null and vehicle.kunga.inside:
		return vehicle.kunga.outside_pos()
	if camp != null and camp.get("cabin_ctl") != null and camp.cabin_ctl.inside and not camp.cabin_ctl.cur.is_empty():
		var sc: Dictionary = camp.cabin_ctl.cur
		var p: Vector3 = camp._xf(sc) * Vector3(0, 0, camp.GEO.CD * 0.5 + 1.5)
		p.y = height(p.x, p.z)
		return p
	return hero.position

## Связка брёвен на верёвке (hero_tools.bundle, log_bundle.gd): брёвна [{r, L, bark}].
func _bundle_save(t: Node) -> Array:
	var SV = preload("res://scripts/save.gd")
	var out: Array = []
	if t == null or t.get("bundle") == null:
		return out
	for lg: Dictionary in t.bundle.logs:
		out.append({"r": float(lg["r"]), "L": float(lg["L"]), "bark": SV.enc(lg["bark"])})
	return out

func from_save(d: Dictionary) -> void:
	var SV = preload("res://scripts/save.gd")
	map_seed = int(d.get("map_seed", map_seed))
	gen_ver = int(d.get("gen_ver", gen_ver))
	if d.has("fog"):
		fog_map().from_save(d["fog"])
	else:
		fog_map().clear()
	_restore_picked(d.get("picked", []))
	if station != null and d.has("station"):
		station.from_save(d["station"])
	if streamed and chunk_stream != null and d.has("stream") and not (d["stream"] as Dictionary).is_empty():
		chunk_stream.from_save(d["stream"])
		wscene.reapply_state()
	t_hours = float(d.get("t_hours", t_hours))
	day_count = int(d.get("day", day_count))
	hunger = float(d.get("hunger", hunger))
	thirst = float(d.get("thirst", thirst))
	warmth = float(d.get("warmth", warmth))
	stamina = float(d.get("stamina", stamina))
	health = maxf(0.05, float(d.get("health", health)))
	bleed = float(d.get("bleed", 0.0))
	_lamp_h = float(d.get("lamp_h", 0.0))
	injuries = {}
	var inj: Dictionary = d.get("injuries", {})
	for k: String in inj:
		injuries[k] = float(inj[k])
	inv = SV.int_dict(d.get("inv", {}))
	worn = d.get("worn", {}).duplicate(true)
	skis_on = bool(d.get("skis_on", false))
	if String(worn.get("snow", "")) == "skis":   # старое сохранение: лыжи были в слоте «По снегу»
		worn.erase("snow")
		skis_on = true
	if hero != null:
		hero.refresh_clothing()
	var cs: Array = d.get("car", [])
	if vehicle != null and cs.size() >= 4:
		vehicle.position = Vector3(float(cs[0]), ground_at(float(cs[0]), float(cs[1])), float(cs[1]))
		vehicle.yaw = float(cs[2])
		vehicle.fuel = float(cs[3])
		if cs.size() >= 5:
			vehicle.missing = Array(cs[4])
			vehicle.broken = not vehicle.missing.is_empty()
		vehicle.driving = false
		vehicle._settle()
	var p: Vector3 = SV.dec(d.get("pos", SV.enc(hero.position)))
	hero.position = p
	hero.vel = Vector3.ZERO
	hero.body.rotation.y = float(d.get("yaw", 0.0))
	rig.rotation.y = float(d.get("cam_yaw", rig.rotation.y))
	rig.position = p
	var t: Node = hero.tools
	if t != null:
		t.held = String(d.get("held", ""))
		if t.get("torch_left") != null:
			t.torch_left = float(d.get("torch_left", 0.0))
		var b: Array = []
		for x: Variant in d.get("belt", []):
			b.append(String(x))
		t.belt = b
		# combat: спина, брёвна на плече, связка на верёвке
		if t.get("back") != null:
			t.back = String(d.get("back", ""))
		if t.get("logs") != null:
			t.logs = int(d.get("logs", 0))
			if t.held == "log" and t.logs <= 0:
				t.logs = 1
		if "bundle" in t and t.bundle != null:
			t.bundle.queue_free()
			t.bundle = null
		var bl: Array = d.get("bundle", [])
		if not bl.is_empty() and "bundle" in t:
			var list: Array = []
			for e: Dictionary in bl:
				list.append({"r": float(e["r"]), "L": float(e["L"]), "bark": SV.dec(e["bark"])})
			var bn: Node3D = preload("res://scripts/log_bundle.gd").new()
			bn.set("main", self)
			tools_world.add_child(bn)
			var yaw: float = hero.body.rotation.y
			bn.call("setup", list, hero.position, Vector3(sin(yaw), 0, cos(yaw)))
			t.bundle = bn
		t.sync()
	if survival != null and d.has("surv"):
		survival.from_save(d["surv"])
	_update_near(true)
	_update_sky()
# --- /core ---
