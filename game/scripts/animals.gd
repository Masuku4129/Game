extends Node3D
## Звери и птицы: расселение по биомам, логова, общий тик с уровнями детализации.

const Animal = preload("res://scripts/animal.gd")
const SHOW_R := 75.0
const NEAR_R := 70.0
const MID_R := 25.0   # ближайшая зона — животные детальнее реагируют
const NEAR_DT := 0.05 # близкая симуляция 30 Гц вместо каждого кадра; AnimPlayer продолжает интерполировать циклы
const MID_DT := 0.12  # средняя дистанция — 12,5 Гц

var main: Node3D
var list: Array = []
var birds: Array = []
var groups := {}
var rng := RandomNumberGenerator.new()
var _bird_acc := 0.0
var _classify_acc := 0.0
var _animal_slice := 0
var _far_toggle := 0
var _bird_update_acc := 0.0
var _spawn_serial := 0
var streamed_chunks: Dictionary = {}
var _built: Dictionary = {}   # чанки, уже заселённые в этом запуске (не сохраняется): защита от дублей после загрузки
var pending_saved_animals: Dictionary = {}
var bird_mesh := {}
# сетка зверей (ячейка GC м), перестраивается раз в 0,5 с: соседей ищем только в ближних ячейках
const GC := 32.0
var grid := {}
var _grid_t := 0.0
# туши: убитые звери, на которых ещё есть мясо
var carcasses: Array = []
var fish: Node3D

func populate() -> void:
	# Mobile-first population: do not instantiate the entire ecosystem at startup.
	# Animals are created deterministically by nearby chunk streaming instead.
	rng.seed = int(main.get("map_seed")) + 7741
	var start: Vector3 = main.hero.position
	_make_bird_mesh()
	# Ambient birds are intentionally local; distant flocks are streamed later.
	for gi in 4:
		var c := start + Vector3(rng.randf_range(-32.0, 32.0), 0.0, rng.randf_range(-32.0, 32.0))
		c.y = main.stand_y(c.x, c.z)
		for k in rng.randi_range(3, 5):
			var b := Bird.new()
			b.setup(self, _near(c, 3.0), rng.randi())
			add_child(b)
			birds.append(b)
	# Keep beaver dam associations intact; their population is small and tied
	# directly to the generated lodge records.
	for ci in main.beavers.colonies.size():
		var col: Dictionary = main.beavers.colonies[ci]
		var lp: Vector3 = col["lodge"]
		for k in 3:
			var bv: Node3D = _spawn("beaver", _near(lp, 3.5), rng.randf_range(0.9, 1.05), 500 + ci)
			bv.home = lp
			bv.door = col.get("door", Vector3.INF)
			col["beavers"].append(bv)
	_rebuild_grid()
	# Fish remain initialized at startup; fish system has its own lightweight update.
	fish = preload("res://scripts/fish.gd").new()
	fish.main = main
	add_child(fish)
	fish.setup()

## Заселить все чанки карты при загрузке (под экраном загрузки), ближние к герою первыми.
## Заселение чанка стоит десятки миллисекунд, на ходу оно давало бы микрофризы.
func populate_all(label: Label = null) -> void:
	var half: float = main.world_half()
	var hp: Vector3 = main.hero.position
	var todo: Array = []
	var n := int(half * 2.0 / 64.0)
	for cz in range(-n / 2, n / 2):
		for cx in range(-n / 2, n / 2):
			var d := Vector2(cx * 64.0 + 32.0 - hp.x, cz * 64.0 + 32.0 - hp.z).length()
			if main.streamed and d > 220.0:
				continue   # потоковый мир: дальше звери создаются по мере прихода героя (_stream_chunks)
			todo.append([d, Vector2i(cx, cz)])
	todo.sort_custom(func(u: Array, v: Array) -> bool: return float(u[0]) < float(v[0]))
	var i := 0
	for e: Array in todo:
		var c: Vector2i = e[1]
		populate_stream_chunk(c, hash(Vector3i(int(main.map_seed) & 0x7fffffff, c.x, c.y)))
		i += 1
		if label != null and is_instance_valid(label):
			label.text = "TAIGA\nЗаселение тайги… %d%%" % int(100.0 * float(i) / float(todo.size()))
		await get_tree().process_frame

## slice=true (игровой поток заселения): работа делится по кадрам — 8 порций поиска мест и по одному зверю за кадр
## (раньше весь участок за один кадр: 50–80 мс на ПК-замере, подвисание каждые несколько секунд езды).
## Общий rng между кадрами подменяется: чужие обращения к нему не сбивают раскладку участка.
func _slice_yield(ctx: Array) -> void:
	if not ctx[0]:
		return
	var mine := rng.state
	rng.state = ctx[1]
	await get_tree().process_frame
	ctx[1] = rng.state
	rng.state = mine

func _spawn_y(ctx: Array, kind: String, p: Vector3, sc: float, gid: int, tag: String) -> Node3D:
	await _slice_yield(ctx)
	return _spawn(kind, p, sc, gid, tag)

func populate_stream_chunk(coord: Vector2i, chunk_seed: int, slice := false) -> void:
	var key := "%d,%d" % [coord.x, coord.y]
	if _built.has(key):
		return
	_built[key] = true
	if streamed_chunks.has(key):
		_restore_pending_chunk_animals(key)
		return
	streamed_chunks[key] = true
	var ctx: Array = [slice, rng.state]
	var previous_seed := rng.seed
	rng.seed = chunk_seed ^ 0x35A91D7
	var origin := Vector3(float(coord.x) * 64.0, 0.0, float(coord.y) * 64.0)
	if rng.randf() > CHUNK_FAUNA:      # зверей стало заметно меньше: часть участков леса пуста
		rng.seed = previous_seed
		return
	var candidates: Array = []
	var bog_candidates: Array = []
	var forest_candidates: Array = []
	var open_candidates: Array = []
	var waterside_candidates: Array = []
	for attempt in range(176):
		if attempt % 24 == 23:
			await _slice_yield(ctx)
		var x := origin.x + rng.randf_range(3.0, 61.0)
		var z := origin.z + rng.randf_range(3.0, 61.0)
		var y: float = main.height(x, z)
		if y < main.WATER_Y + 0.35 or main.normal_at(x, z).y < 0.78:
			continue
		if main.river_dist(x, z) < 4.0 or main.lake_k(x, z) > 0.55:
			continue
		if main.blocked(x, z, 0.8):
			continue
		var candidate := Vector3(x, y, z)
		candidates.append(candidate)
		var local_zone: int = main.zone(x, z)
		var local_forest: float = main.forest_density(x, z)
		var local_wet: float = main.wet_k(x, z, y)
		var river_d: float = main.river_dist(x, z)
		if local_zone == 2 or local_wet > 0.62:
			bog_candidates.append(candidate)
		if local_forest > 0.48 and local_zone != 1:
			forest_candidates.append(candidate)
		if local_forest < 0.38 and local_zone != 2:
			open_candidates.append(candidate)
		if river_d < 28.0 and river_d > 5.0:
			waterside_candidates.append(candidate)
	if candidates.is_empty():
		rng.seed = previous_seed
		return
	var zone_id: int = main.zone(origin.x + 32.0, origin.z + 32.0)
	var group_id := 100000000 + posmod(chunk_seed, 900000000)
	var herd_kind := "roe"
	if zone_id == 2:
		herd_kind = "moose" if rng.randf() < 0.38 else "boar"
	elif main.biome(origin.x + 32.0, origin.z + 32.0) > 0.48:
		herd_kind = "deer" if rng.randf() < 0.65 else "bear"
	elif rng.randf() < 0.24:
		herd_kind = "boar"
	var habitat_candidates: Array = candidates
	if herd_kind in ["moose", "boar"] and not bog_candidates.is_empty() and zone_id == 2:
		habitat_candidates = bog_candidates
	elif herd_kind in ["deer", "roe"] and not forest_candidates.is_empty():
		habitat_candidates = forest_candidates
	elif herd_kind in ["fox", "wolf"] and not open_candidates.is_empty():
		habitat_candidates = open_candidates
	var center_pos: Vector3 = habitat_candidates[rng.randi_range(0, habitat_candidates.size() - 1)]
	var herd_size := rng.randi_range(1, 3) if herd_kind in ["roe", "deer", "boar"] else 1
	var moms: Array = []   # кандидаты в матери выводка (см. _chunk_young)
	for i in range(herd_size):
		var p := center_pos
		if i > 0:
			p = _near(center_pos, 7.0)
		moms.append(await _spawn_y(ctx, herd_kind, p, rng.randf_range(0.82, 1.08), group_id, "chunk:%s:herd:%d" % [key, i]))
	# Chunks spanning distinct habitats may support a second, smaller local group.
	# Its species and center are selected from the secondary habitat pool, so a
	# single chunk can transition from forest animals to open-ground animals.
	var secondary_pool: Array = []
	var secondary_kind := ""
	if not forest_candidates.is_empty() and not open_candidates.is_empty():
		if forest_candidates.size() > open_candidates.size() and rng.randf() < 0.42:
			secondary_pool = open_candidates
			secondary_kind = "hare" if rng.randf() < 0.62 else "roe"
		elif open_candidates.size() > forest_candidates.size() and rng.randf() < 0.30:
			secondary_pool = forest_candidates
			secondary_kind = "squirrel" if rng.randf() < 0.24 else "deer"
	elif not waterside_candidates.is_empty() and not forest_candidates.is_empty() and rng.randf() < 0.22:
		secondary_pool = waterside_candidates
		secondary_kind = "beaver" if rng.randf() < 0.18 else "boar"
	if not secondary_pool.is_empty() and secondary_kind != "":
		var secondary_center: Vector3 = secondary_pool[rng.randi_range(0, secondary_pool.size() - 1)]
		var secondary_count := rng.randi_range(1, 2)
		for secondary_i in range(secondary_count):
			var secondary_pos := secondary_center if secondary_i == 0 else _near(secondary_center, 5.5)
			await _spawn_y(ctx, secondary_kind, secondary_pos, rng.randf_range(0.84, 1.06), group_id + 4, "chunk:%s:secondary:%d" % [key, secondary_i])	# Riparian encounters are independent of the forest/open-ground pairing:
	# small water-edge populations can occur even in otherwise inland chunks
	# that include a narrow stream corridor.
	if not waterside_candidates.is_empty() and rng.randf() < 0.16:
		var bank_center: Vector3 = waterside_candidates[rng.randi_range(0, waterside_candidates.size() - 1)]
		var bank_species := "beaver" if rng.randf() < 0.22 else ("boar" if rng.randf() < 0.35 else "roe")
		var bank_count := 1 if bank_species == "beaver" else rng.randi_range(1, 2)
		for bank_i in range(bank_count):
			var bank_pos := bank_center if bank_i == 0 else _near(bank_center, 4.5)
			await _spawn_y(ctx, bank_species, bank_pos, rng.randf_range(0.86, 1.05), group_id + 5, "chunk:%s:bank:%d" % [key, bank_i])
	# Мелкая живность населяет каждый подходящий лесной чанк; белки появляются
	# только там, где уже создана древесная опора для карабканья.
	if rng.randf() < 0.96:
		var small_kind := "hare"
		if main.forest_density(center_pos.x, center_pos.z) > 0.55 and rng.randf() < 0.55:
			small_kind = "squirrel"
		var small_pool: Array = forest_candidates if small_kind == "squirrel" and not forest_candidates.is_empty() else open_candidates if small_kind == "hare" and not open_candidates.is_empty() else candidates
		var small_center: Vector3 = small_pool[rng.randi_range(0, small_pool.size() - 1)]
		var small_group := rng.randi_range(1, 3)
		for small_i in range(small_group):
			var small_pos := small_center if small_i == 0 else _near(small_center, 4.0)
			await _spawn_y(ctx, small_kind, small_pos, rng.randf_range(0.88, 1.08), -1, "chunk:%s:small:%d" % [key, small_i])
	# Независимые одиночные встречи добавляют разнообразие между стадами:
	# лесные хищники, росомаха и кабарга имеют собственные предпочтения среды.
	var forest_k: float = main.forest_density(center_pos.x, center_pos.z)
	var biome_k: float = main.biome(center_pos.x, center_pos.z)
	var extra_kind := ""
	var extra_chance := 0.0
	if zone_id == 2:
		extra_kind = "wolverine"
		extra_chance = 0.12
	elif forest_k > 0.62 and biome_k < 0.45:
		extra_kind = "lynx"
		extra_chance = 0.10
	elif forest_k < 0.35:
		extra_kind = "fox"
		extra_chance = 0.13
	if extra_kind != "" and rng.randf() < extra_chance:
		var extra_pool: Array = bog_candidates if extra_kind == "wolverine" and not bog_candidates.is_empty() else forest_candidates if extra_kind == "lynx" and not forest_candidates.is_empty() else open_candidates if extra_kind == "fox" and not open_candidates.is_empty() else candidates
		var extra_pos: Vector3 = extra_pool[rng.randi_range(0, extra_pool.size() - 1)]
		await _spawn_y(ctx, extra_kind, extra_pos, rng.randf_range(0.9, 1.1), group_id + 2, "chunk:%s:extra:%s" % [key, extra_kind])
	# Лиса или волк появляются редко, чтобы не создавать искусственную плотность хищников.
	if rng.randf() < 0.20:
		var predator := "fox" if zone_id != 4 or rng.randf() < 0.5 else "wolf"
		var predator_pos: Vector3 = candidates[rng.randi_range(0, candidates.size() - 1)]
		moms.append(await _spawn_y(ctx, predator, predator_pos, rng.randf_range(0.9, 1.08), group_id + 1, "chunk:%s:predator:0" % key))
	# Rare ground birds appear on forest edges as a separate encounter from
	# the ambient airborne flock; deterministic IDs keep them stable when chunks reload.
	if not forest_candidates.is_empty() and rng.randf() < 0.075:
		var bird_group := rng.randi_range(1, 2)
		var bird_center: Vector3 = forest_candidates[rng.randi_range(0, forest_candidates.size() - 1)]
		for bird_i in range(bird_group):
			var bird_pos := bird_center if bird_i == 0 else _near(bird_center, 5.0)
			await _spawn_y(ctx, "capercaillie", bird_pos, rng.randf_range(0.88, 1.06), group_id + 3, "chunk:%s:groundbird:%d" % [key, bird_i])
	_chunk_young(key, chunk_seed, moms)
	rng.seed = previous_seed

## Выводки: весной и летом у части самок на новом участке есть детёныши (не более YOUNG_CAP в мире).
## Свой генератор (от seed участка): раскладка остальных зверей не меняется. Детёныш — обычный зверь
## меньшего размера, ходит за матерью, к зиме вырастает.
const YOUNG_CAP := 12
const YOUNG_KINDS := {"roe": [0.5, 0.45], "deer": [0.45, 0.5], "boar": [0.55, 0.42], "bear": [0.25, 0.42], "wolf": [0.3, 0.5], "fox": [0.35, 0.5], "moose": [0.3, 0.45], "lynx": [0.3, 0.5], "tiger": [0.25, 0.45]}   # [шанс выводка у самки, масштаб]
func young_count() -> int:
	var n := 0
	for a in list:
		if a.young:
			n += 1
	return n

func _chunk_young(key: String, chunk_seed: int, moms: Array) -> void:
	var w = main.weather
	if w == null:
		return
	var si: int = w.season_index()
	var yr := RandomNumberGenerator.new()
	yr.seed = chunk_seed ^ 0x77A1C0DE
	var born_h: float = float(main.t_hours) + float(main.day_count) * 24.0
	var idx := 0
	for m in moms:
		var kd := String(m.kind)
		var roll := yr.randf()
		var big := yr.randf()
		if not YOUNG_KINDS.has(kd) or si < 2 or young_count() >= YOUNG_CAP:
			continue
		if roll > float(YOUNG_KINDS[kd][0]):
			continue
		var cubs := 1 + (1 if big < 0.4 and kd in ["boar", "wolf", "fox", "bear"] else 0)
		if kd == "boar":
			cubs += 1
		for ci in cubs:
			if young_count() >= YOUNG_CAP:
				break
			var a_off := yr.randf() * TAU
			var pos: Vector3 = m.position + Vector3(cos(a_off), 0, sin(a_off)) * yr.randf_range(1.5, 3.5)
			var y: Node3D = _spawn(kd, pos, m.scale_k * float(YOUNG_KINDS[kd][1]), m.group, "chunk:%s:young:%d" % [key, idx])
			idx += 1
			y.make_young(m, born_h)
			if m.male:
				m.male = false   # мать — самка (у оленей и кабанов самцы с рогами и клыками)
				m._build(m.winter_skin)

func _restore_pending_chunk_animals(chunk_key: String) -> void:
	var prefix := "chunk:%s:" % chunk_key
	var restore_ids: Array = []
	for id: String in pending_saved_animals:
		if id.begins_with(prefix):
			restore_ids.append(id)
	for id: String in restore_ids:
		var saved: Dictionary = pending_saved_animals[id]
		var kind := String(saved.get("kind", "hare"))
		var position_data: Variant = saved.get("p", null)
		if position_data == null:
			pending_saved_animals.erase(id)
			continue
		var SV = preload("res://scripts/save.gd")
		var p: Vector3 = SV.dec(position_data)
		var rest: Node3D = _spawn(kind, p, float(saved.get("scale", 1.0)), int(saved.get("group", -1)), id)
		if bool(saved.get("young", false)):
			var mom: Node3D = null
			var mid := String(saved.get("mother", ""))
			for o in list:
				if o.world_id == mid:
					mom = o
					break
			rest.make_young(mom, float(saved.get("born", 0.0)))

func _spot(cond: Callable, start: Vector3, min_d: float) -> Vector3:
	var half: float = main.world_half() - 20.0
	for t in 400:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		if Vector2(x - start.x, z - start.z).length() < min_d:
			continue
		var y: float = main.height(x, z)
		if y < main.WATER_Y + 0.2 and not cond.call(x, z):
			continue
		if main.normal_at(x, z).y < 0.75 or main.blocked(x, z, 0.8):
			continue
		if cond.call(x, z):
			return Vector3(x, y, z)
	return Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))

func _near(c: Vector3, r: float) -> Vector3:
	for t in 32:
		var a := rng.randf() * TAU
		var p := c + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.5, r)
		var ground_y: float = main.height(p.x, p.z)
		if ground_y < main.water_level(p.x, p.z) + 0.18:
			continue
		if main.normal_at(p.x, p.z).y < 0.72:
			continue
		if main.blocked(p.x, p.z, 0.5):
			continue
		return Vector3(p.x, ground_y, p.z)
	return c

func _spawn(k: String, p: Vector3, sc: float, grp: int, stable_id: String = "") -> Node3D:
	var a := Animal.new()
	add_child(a)
	a.setup(k, main, self, Vector3(p.x, main.stand_y(p.x, p.z), p.z), rng.randi(), sc)
	# Random phase spreads wildlife state updates across frames instead of a spawn burst.
	a._acc = rng.randf_range(0.0, 0.18)
	_spawn_serial += 1
	a.world_id = stable_id if stable_id != "" else "base:%d" % _spawn_serial
	a.group = grp
	list.append(a)
	if pending_saved_animals.has(a.world_id):
		_apply_saved_animal(a, pending_saved_animals[a.world_id])
		pending_saved_animals.erase(a.world_id)
	if grp >= 0:
		if not groups.has(grp):
			groups[grp] = []
		groups[grp].append(a)
	return a

## Логово: холм из земли и камня с тёмным лазом.
func _den(p: Vector3, r: float, h: float) -> void:
	var y: float = main.stand_y(p.x, p.z)
	var mound := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = h * 2.0
	sm.radial_segments = 14
	sm.rings = 7
	mound.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.26, 0.2)
	m.albedo_texture = preload("res://scripts/animal_model.gd").fur_tex(false)
	m.uv1_scale = Vector3(4, 4, 4)
	m.roughness = 1.0
	mound.material_override = m
	mound.position = Vector3(p.x, y - h * 0.25, p.z)
	mound.visibility_range_end = 90.0
	add_child(mound)
	var hole := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = r * 0.32
	hm.height = r * 0.5
	hole.mesh = hm
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.03, 0.025, 0.02)
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hole.material_override = dm
	hole.position = Vector3(p.x + r * 0.82, y + h * 0.2, p.z)
	hole.scale = Vector3(0.35, 1.0, 1.0)
	hole.visibility_range_end = 60.0
	add_child(hole)
	main._add_solid([0, Vector3(p.x, y - h * 0.25, p.z), Vector3.ZERO, r * 0.95, h * 0.75])

## Ближний хищник, опасный для зверя a.
## perf: таблица хищников — константа (раньше словарь из массивов создавался на каждый вызов, т.е. на каждое решение зверя)
const BASE_PREDS := {"hare": ["fox", "wolf", "tiger"], "squirrel": ["fox"], "roe": ["wolf", "tiger", "bear"], "deer": ["wolf", "tiger", "bear"], "beaver": ["wolf", "fox"], "fox": ["wolf", "tiger"], "boar": ["tiger"]}
func nearest_predator(a: Node3D, r: float) -> Node3D:
	var preds: Array = BASE_PREDS.get(a.kind, []) + TAIGA_PREDS.get(a.kind, [])
	if preds.is_empty():
		return null
	var best: Node3D = null
	var best_score := -INF
	for o in near(a.position, r):
		if o.dead or not (o.kind in preds) or o.state in ["sleep", "inlodge"]:
			continue
		var visibility := 0.4
		match o.state:
			"chase":
				visibility = 1.0
			"stalk":
				visibility = 0.55
			"ambush":
				visibility = 0.15
		# Active movement raises detectability regardless of AI state.
		if o.speed > 1.8:
			visibility = maxf(visibility, 0.72)
		elif o.speed > 0.6:
			visibility = maxf(visibility, 0.52)
		var d: float = a.position.distance_to(o.position)
		if d >= r * visibility:
			continue
		# Close range and sudden movement raise the threat response.
		var urgency := 1.0 - d / maxf(r * visibility, 0.01)
		var score := urgency * visibility + (0.18 if o.state == "chase" else 0.0)
		if score > best_score:
			best_score = score
			best = o
	return best

func nearest_of(a: Node3D, kinds: Array, r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for o in near(a.position, r):
		if o == a or o.dead or not (o.kind in kinds) or o.scale_k < 0.5 and a.kind == "fox":
			continue
		if o.state == "inlodge" or o.climb_h > 1.0:
			continue
		var d: float = a.position.distance_to(o.position)
		if d < bd:
			bd = d
			best = o
	return best

func pack_hunt(a: Node3D, prey: Node3D) -> void:
	if a.group < 0 or not groups.has(a.group):
		return
	var g: Array = groups[a.group]
	for i in g.size():
		var w = g[i]
		if w.dead or w == a:
			continue
		w.prey = prey
		w.state = "stalk"
		w.state_t = 25.0
		w.pack_slot = TAU * float(i) / float(g.size())

## Стая перешла на бег: все, кто подкрадывался к той же добыче, — в погоню.
func pack_chase(a: Node3D, prey: Node3D) -> void:
	if a.group < 0 or not groups.has(a.group):
		return
	for w in groups[a.group]:
		if w != a and not w.dead and w.state == "stalk" and w.prey == prey:
			w.state = "chase"
			w.state_t = 25.0

## Вожак группы: первый живой.
func group_leader(g: int) -> Node3D:
	if not groups.has(g):
		return null
	for o in groups[g]:
		if not o.dead:
			return o
	return null

func group_has(g: int, st: String) -> bool:
	if not groups.has(g):
		return false
	for o in groups[g]:
		if not o.dead and o.state == st:
			return true
	return false

## Стадо идёт на водопой за вожаком: каждый — к своему месту у воды рядом.
func group_drink(a: Node3D, spot: Vector3, slot: int) -> void:
	var i := 0
	for o in groups[a.group]:
		if o == a or o.dead or not (o.state in ["wander", "graze", "rest", "watch"]):
			continue
		i += 1
		var x: float = spot.x + (float(i) * 1.6 + 0.8) * (1.0 if i % 2 == 0 else -1.0)
		var p: Vector3 = o._bank_spot(x, o._bank_side(spot))
		if p != Vector3.INF:
			o._go_drink(p, slot)

# --- hunt: запах крови (hunt.gd добавляет: кровь героя, разделка, мясо в коробе) ---
# [позиция, сила 0..2, до (с)]; хищник, учуяв, идёт проверить (animal.gd, состояние investigate)
var scents: Array = []

func add_scent(p: Vector3, strength: float, ttl: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	for s: Array in scents:
		if (s[0] as Vector3).distance_to(p) < 6.0:
			s[0] = p
			s[1] = maxf(float(s[1]), strength)
			s[2] = maxf(float(s[2]), now + ttl)
			return
	if scents.size() >= 48:
		scents.pop_front()
	scents.append([p, strength, now + ttl])

## Кровь, которую зверь в точке p учуял (r — чутьё при силе 1), или INF. Чем слабее и дальше — тем реже.
func scent_near(p: Vector3, r: float) -> Vector3:
	var now := Time.get_ticks_msec() * 0.001
	var best := Vector3.INF
	var bk := 0.0
	for i in range(scents.size() - 1, -1, -1):
		var s: Array = scents[i]
		if float(s[2]) < now:
			scents.remove_at(i)
			continue
		var d := (s[0] as Vector3).distance_to(p)
		var R := r * float(s[1])
		if d < R:
			var k := float(s[1]) * (1.0 - d / R)
			if k > bk:
				bk = k
				best = s[0]
	if best != Vector3.INF and rng.randf() > 0.3 * bk:
		return Vector3.INF
	return best
# --- /hunt ---

## Туши.
func add_carcass(a: Node3D) -> void:
	if not carcasses.has(a):
		carcasses.append(a)

func carcass_near(p: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for c in carcasses:
		if c.meat <= 0.0:
			continue
		var d: float = p.distance_to(c.position)
		if d < bd:
			bd = d
			best = c
	return best

## Кто сильнее у этой туши (ест в 7 м от неё): медведь отгоняет волков, волки — лису и росомаху.
func rival_at(food: Node3D, me: Node3D) -> Node3D:
	var my: float = Animal.RANK.get(me.kind, 1.0)
	for o in near(food.position, 8.0):
		if o == me or o.dead or o.food != food or o.state != "feed":
			continue
		if float(Animal.RANK.get(o.kind, 1.0)) > my and o.position.distance_to(food.position) < 7.0:
			return o
	return null

## Хищник на ходу рядом с точкой (птицы взлетают).
func moving_predator_near(p: Vector3, r: float) -> Node3D:
	for o in near(p, r):
		if not o.dead and o.speed > 1.2 and Animal.RANK.has(o.kind) and Vector2(o.position.x - p.x, o.position.z - p.z).length() < r:
			return o
	return null

func _rebuild_grid() -> void:
	grid.clear()
	for a in list:
		if a.dead or a.state == "inlodge":
			continue
		var k := Vector2i(floori(a.position.x / GC), floori(a.position.z / GC))
		var cell: Array = grid.get(k, [])
		if cell.is_empty():
			grid[k] = cell
		cell.append(a)

## Звери в ячейках, перекрывающих круг радиуса r (без точной проверки расстояния).
func near(p: Vector3, r: float, slack: float = 0.0) -> Array:
	# slack: запас на устаревание сетки (она перестраивается раз в 0,75 с, а бегущий зверь делает до 13 м/с);
	# ячейки берём по r + slack, а точную проверку по текущей позиции — по r. Для попаданий ставить 10.
	var out: Array = []
	var r2 := r * r
	var rc := r + slack
	for gz in range(floori((p.z - rc) / GC), floori((p.z + rc) / GC) + 1):
		for gx in range(floori((p.x - rc) / GC), floori((p.x + rc) / GC) + 1):
			var k := Vector2i(gx, gz)
			var cell: Array = grid.get(k, [])
			if cell.is_empty():
				continue
			for a in cell:
				if a == null or not is_instance_valid(a):
					continue
				var dx: float = a.position.x - p.x
				var dz: float = a.position.z - p.z
				if dx * dx + dz * dz <= r2:
					out.append(a)
	return out

## Тревога в стаде: все бегут вместе.
func alarm(a: Node3D, threat: Node3D) -> void:
	if a.group < 0 or not groups.has(a.group):
		return
	for o in groups[a.group]:
		if o != a and not o.dead and o.state != "flee" and o.state != "inlodge" and not (o.kind in ["wolf", "boar"] and o.scale_k > 0.6):
			o._flee_from(threat, 5.0)

## Заселение чанков 64×64 м вокруг героя: по одному за кадр, детерминированно от seed.
## Карта конечна (SIZE), поэтому ограничиваемся её пределами; порядок загрузки на содержимое не влияет.
const CHUNK_FAUNA := 0.5   # доля участков 64×64 м, где вообще есть звери
const STREAM_R := 192.0
const ANIMAL_BUDGET_US := 4500   # потолок времени на тики зверей за кадр
var _rot := 0
var stream_enabled := OS.get_environment("NO_STREAM") == ""   # NO_STREAM=1 — для A/B-замеров
var _stream_acc := 0.0
var _pop_busy := false
func _stream_chunks(hp: Vector3, delta: float) -> void:
	if _pop_busy or bool(main.get("veg_lite")):
		return   # пока КамАЗ едет, новых зверей не заселяем (догонит на остановке)
	_stream_acc -= delta
	if _stream_acc > 0.0:
		return
	_stream_acc = 0.1
	var half: float = main.world_half()
	var cx0 := floori((hp.x - STREAM_R) / 64.0)
	var cx1 := floori((hp.x + STREAM_R) / 64.0)
	var cz0 := floori((hp.z - STREAM_R) / 64.0)
	var cz1 := floori((hp.z + STREAM_R) / 64.0)
	var best := Vector2i.ZERO
	var bd := 1.0e12
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			if float(cx) * 64.0 < -half or float(cx + 1) * 64.0 > half or float(cz) * 64.0 < -half or float(cz + 1) * 64.0 > half:
				continue
			if streamed_chunks.has("%d,%d" % [cx, cz]):
				continue
			var d := Vector2(cx * 64.0 + 32.0 - hp.x, cz * 64.0 + 32.0 - hp.z).length()
			if d < bd:
				bd = d
				best = Vector2i(cx, cz)
	if bd < 1.0e11:
		var cs: int = hash(Vector3i(int(main.map_seed) & 0x7fffffff, best.x, best.y))
		_pop_busy = true
		await populate_stream_chunk(best, cs, true)
		_pop_busy = false

func _process(delta: float) -> void:
	if main == null or main.hero == null or main.get("boot_done") == false:
		return
	var hp: Vector3 = main.rig.position
	if stream_enabled and main.get("boot_done") == true:
		_stream_chunks(hp, delta)
	_grid_t -= delta
	if _grid_t <= 0.0:
		_grid_t = 0.75
		_rebuild_grid()
		for i in range(carcasses.size() - 1, -1, -1):
			if carcasses[i].meat <= 0.0:
				carcasses.remove_at(i)
	_tick_animals(delta, hp)
	# perf: птицы вблизи — каждый кадр, дальше 50 м — раз в 0,2 с (накопленным шагом)
	_bird_update_acc += delta
	var bird_update := _bird_update_acc >= 0.033
	var bird_dt := _bird_update_acc
	if bird_update:
		_bird_update_acc = fmod(_bird_update_acc, 0.033)
	_bird_acc += delta
	var bird_slow := _bird_acc >= 0.2
	var bird_slow_dt := _bird_acc
	if bird_slow:
		_bird_acc = fmod(_bird_acc, 0.2)
	for b in birds:
		# летящая птица рядом — каждый кадр (по времени): на 60–120 Гц тик в 30 Гц давал бы ступеньки
		var flying_near: bool = b.state == "fly" and b.visible
		if not bird_update and not bird_slow and not flying_near:
			continue

		var bird_dx: float = b.position.x - hp.x
		var bird_dz: float = b.position.z - hp.z
		var d2: float = bird_dx * bird_dx + bird_dz * bird_dz
		b.visible = d2 < 45.0 * 45.0
		if d2 < 50.0 * 50.0:
			if flying_near:
				b.tick(delta)
			elif bird_update:
				b.tick(bird_dt)
		elif d2 < 90.0 * 90.0 and bird_slow:
			b.tick(bird_slow_dt)

## Планировщик тиков зверей (вынесен из _process, чтобы тестироваться отдельно) + покадровая отрисовка.
var _clock := 0.0   # реальное время менеджера: звери получают в тик ровно прошедшее время (без искажения от нарезки по кадрам)
const ANIM_NEAR_R := 40.0   # ближе — лапы/корпус анимируются каждый кадр, дальше — 60 Гц (по времени)
const ANIM_FAR_DT := 0.0167
const ANIM_BUDGET_US := 2500   # потолок времени на анимацию дальних зверей за кадр (ближние — всегда)
## Число зверей с покадровой анимацией (ближайшие N, настройка качества); остальные в радиусе 40 м — 30 Гц.
## Замер (tests/perf_budget_test.gd): 100 зверей в 40 м без лимита — 2,6 мс/кадр, это главный разгон CPU.
var anim_full_n := 12
const ANIM_SLOW_DT := 0.0333   # ранги N..2N — 30 Гц
const ANIM_SLOWER_DT := 0.05   # дальше 2N — 20 Гц (на таком удалении лапы в кадре — пара пикселей)
var _full_ids := {}
var _rank_t := 0.0
var _rank_buf: Array = []
func _rank_anim(delta: float, hp: Vector3) -> void:
	_rank_t -= delta
	if _rank_t > 0.0:
		return
	_rank_t = 0.15
	_rank_buf.clear()
	for a in list:
		if a.visible and not a.far and not a.dead:
			var dx: float = a.position.x - hp.x
			var dz: float = a.position.z - hp.z
			var d2 := dx * dx + dz * dz
			if d2 < ANIM_NEAR_R * ANIM_NEAR_R:
				_rank_buf.append([d2, a])
	if _rank_buf.size() > anim_full_n:
		_rank_buf.sort_custom(func(p, q): return p[0] < q[0])
	_full_ids.clear()
	for i in _rank_buf.size():
		var a = _rank_buf[i][1]
		var full := i < anim_full_n
		if full:
			_full_ids[a.get_instance_id()] = true
		a._anim_iv = 0.0 if full else (ANIM_SLOW_DT if i < anim_full_n * 2 else ANIM_SLOWER_DT)
func _tick_animals(delta: float, hp: Vector3) -> void:
	_clock += delta
	# часы отрисовки раньше тиков: снимки тика получают точное время кадра (а не прошлого кадра)
	for a in list:
		if a._pv_dur > 0.0:
			a.pv_step(delta)
	# Animal orchestration is capped at 30 Hz; simulation time accumulates,
	# so intervals remain consistent while per-frame list traversal is reduced.
	# Split the existing 30 Hz wildlife workload across alternating frame slices.
	# Each animal receives the accumulated elapsed time on its own slice; total
	# simulation rate and world population remain intact while peak work is spread.
	_classify_acc += delta
	var classify_now := _classify_acc >= 0.15
	if classify_now:
		_classify_acc = fmod(_classify_acc, 0.15)
	var slice_count := 2
	var animal_count := list.size()
	var slice_size := ceili(float(animal_count) / float(slice_count))
	var slice_start := _animal_slice * slice_size
	var slice_end := mini(animal_count, slice_start + slice_size)
	_animal_slice = (_animal_slice + 1) % slice_count
	if _animal_slice == 0:
		_far_toggle = 1 - _far_toggle
	# Бюджет времени на кадр: при перегрузке остаток зверей обрабатывается в следующем кадре
	# (с места остановки), а не одним скачком; их накопленное время тика не теряется.
	var _budget_t0 := Time.get_ticks_usec()
	var slice_n := slice_end - slice_start
	var rot_off := _rot % maxi(slice_n, 1)
	for step_k in range(slice_n):
		var animal_i := slice_start + (step_k + rot_off) % slice_n
		if step_k > 0 and Time.get_ticks_usec() - _budget_t0 > ANIMAL_BUDGET_US:
			_rot = (rot_off + step_k) % maxi(slice_n, 1)
			break
		var a = list[animal_i]
		# далёкие невидимые звери обрабатываются вдвое реже (их тик и так раз в ~0,85 с)
		if a.far and ((animal_i >> 1) + _far_toggle) & 1 == 1:
			continue
		if a._t_seen < 0.0:
			a._t_seen = _clock - delta
		var el: float = _clock - a._t_seen   # точное время с прошлой обработки (кадры неравномерны, срезы чередуются)
		a._t_seen = _clock
		a._acc += el        # кредит частоты тиков (остаток переносится: средняя частота = номинальная)
		a._tick_dt += el    # реальное время, которое симуляция проживёт в тике (без двойного счёта остатка)
		if classify_now:
			var animal_dx: float = a.position.x - hp.x
			var animal_dz: float = a.position.z - hp.z
			var d2: float = animal_dx * animal_dx + animal_dz * animal_dz
			var was_far: bool = a.far
			a.far = d2 > NEAR_R * NEAR_R
			# гистерезис 3 м: на границе зон интервал тиков не дребезжит
			var mid_r := MID_R - 3.0 if a._sim_tick_interval == MID_DT else MID_R
			a._sim_tick_interval = 0.85 if a.far else (NEAR_DT if d2 < mid_r * mid_r else MID_DT)
			a._sim_hint = MID_DT if d2 > (MID_R - 8.0) * (MID_R - 8.0) else NEAR_DT   # заранее растим задержку отрисовки у границы зон
			a._anim_iv = (0.0 if (_full_ids.has(a.get_instance_id()) or _full_ids.is_empty()) else ANIM_SLOW_DT) if d2 < ANIM_NEAR_R * ANIM_NEAR_R else ANIM_FAR_DT
			if was_far and not a.far:
				a._acc = rng.randf_range(0.0, a._sim_tick_interval)
			var show_r: float = 40.0 if a.kind in ["hare", "squirrel", "beaver"] else SHOW_R
			a.visible = d2 < show_r * show_r and (not a.dead or a.meat > 0.0) and a.state != "sleep" and a.state != "inlodge"
			if a.parts.has("ap"):
				a.parts["ap"].active = a.visible and not a.dead and not a.far
		# Wildlife decisions are time-based, independent of slice cadence.
		if a._acc >= a._sim_tick_interval:
			a.ext_anim = true
			var tdt: float = a._tick_dt
			a._tick_dt = 0.0
			a._acc = fmod(a._acc, a._sim_tick_interval)
			a.tick(tdt)
	# отрисовка зверей между тиками симуляции: интерполяция снимков + покадровая анимация
	_rank_anim(delta, hp)
	var anim_t0 := Time.get_ticks_usec()
	for a in list:
		if a.ext_anim and a.visible and not a.far and not a.dead:
			if a._anim_iv > 0.0 and Time.get_ticks_usec() - anim_t0 > ANIM_BUDGET_US:
				a._anim_acc += delta   # перегрузка: дальний зверь доиграет в следующем кадре накопленным шагом
				continue
			a.frame_animate(delta)

func _make_bird_mesh() -> void:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	var body := SphereMesh.new()
	body.radius = 0.06
	body.height = 0.11
	body.radial_segments = 8
	body.rings = 4
	var head := SphereMesh.new()
	head.radius = 0.035
	head.height = 0.07
	head.radial_segments = 6
	head.rings = 3
	var wing := BoxMesh.new()
	wing.size = Vector3(0.16, 0.008, 0.08)
	var tail := BoxMesh.new()
	tail.size = Vector3(0.05, 0.006, 0.09)
	bird_mesh = {"body": body, "head": head, "wing": wing, "tail": tail}
	var cols := [Color(0.25, 0.22, 0.2), Color(0.42, 0.33, 0.24), Color(0.55, 0.5, 0.42), Color(0.15, 0.15, 0.17)]
	bird_mesh["mats"] = []
	for c in cols:
		var mm := m.duplicate()
		mm.vertex_color_use_as_albedo = false
		mm.albedo_color = c
		bird_mesh["mats"].append(mm)

## Птица: клюёт на земле или сидит на ветке, вспархивает от человека, летит дугой, садится.
class Bird extends Node3D:
	var mgr: Node3D
	var main: Node3D
	var state := "perch"
	var t := 0.0
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var fly_t := 0.0
	var fly_d := 1.0
	var wl := Node3D.new()
	var wr := Node3D.new()
	var body := Node3D.new()
	var rng := RandomNumberGenerator.new()
	var on_tree := false
	var scan_t := 0.0
	var from := Vector3.ZERO

	func setup(m: Node3D, p: Vector3, s: int) -> void:
		mgr = m
		main = m.main
		rng.seed = s
		var bm: Dictionary = m.bird_mesh
		var mat: Material = bm["mats"][rng.randi() % bm["mats"].size()]
		add_child(body)
		var bi := MeshInstance3D.new()
		bi.mesh = bm["body"]
		bi.material_override = mat
		bi.scale = Vector3(0.9, 0.85, 1.5)
		bi.position.y = 0.07
		bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(bi)
		var hi := MeshInstance3D.new()
		hi.mesh = bm["head"]
		hi.material_override = mat
		hi.position = Vector3(0, 0.12, 0.075)
		hi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(hi)
		var ti := MeshInstance3D.new()
		ti.mesh = bm["tail"]
		ti.material_override = mat
		ti.position = Vector3(0, 0.08, -0.12)
		ti.rotation.x = -0.3
		ti.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(ti)
		for sd in [-1.0, 1.0]:
			var w: Node3D = wl if sd < 0 else wr
			w.position = Vector3(sd * 0.04, 0.1, 0)
			body.add_child(w)
			var wi := MeshInstance3D.new()
			wi.mesh = bm["wing"]
			wi.material_override = mat
			wi.position = Vector3(sd * 0.08, 0, 0)
			wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			w.add_child(wi)
		for gi: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
			gi.visibility_range_end = 70.0
		position = Vector3(p.x, main.stand_y(p.x, p.z), p.z)
		rotation.y = rng.randf() * TAU
		t = rng.randf_range(3.0, 12.0)

	func tick(delta: float) -> void:
		t -= delta
		var hero: Node3D = main.hero
		var dh := Vector2(position.x - hero.position.x, position.z - hero.position.z).length()
		if state == "perch":
			wl.rotation.z = -1.3
			wr.rotation.z = 1.3
			if not on_tree:
				# клюёт и подпрыгивает
				var pk := maxf(0.0, sin(Time.get_ticks_msec() * 0.006 + rng.seed % 10))
				body.rotation.x = pk * 0.6
				if rng.randf() < delta * 0.5:
					rotation.y += rng.randf_range(-1.2, 1.2)
					var f := Vector3(sin(rotation.y), 0, cos(rotation.y)) * 0.12
					position += f
					position.y = main.stand_y(position.x, position.z)
			else:
				body.rotation.x = 0.0
			var scare := 9.0 * (1.0 + float(hero.run_mag))
			from = hero.position
			var scared := dh < scare
			# хищник на ходу рядом — стайка срывается
			scan_t -= delta
			if not scared and scan_t <= 0.0:
				scan_t = 0.4 + rng.randf() * 0.3
				var pr: Node3D = mgr.moving_predator_near(position, 10.0)
				if pr != null:
					scared = true
					from = pr.position
			if scared or t <= 0.0:
				_take_off(scared)
		else:
			fly_t += delta
			var k := clampf(fly_t / fly_d, 0.0, 1.0)
			var p := a.lerp(b, k)
			p.y += sin(k * PI) * (3.0 + fly_d * 1.5)
			var dir := b - a
			rotation.y = atan2(dir.x, dir.z)
			position = p
			var flap := sin(fly_t * 38.0)
			var glide := 1.0 if k < 0.85 else 0.4
			wl.rotation.z = flap * 1.1 * glide
			wr.rotation.z = -flap * 1.1 * glide
			body.rotation.x = -0.15
			if k >= 1.0:
				state = "perch"
				t = rng.randf_range(6.0, 25.0)

	func _take_off(scared: bool) -> void:
		var away := (position - from)
		away.y = 0
		var ang := atan2(away.x, away.z) if scared else rng.randf() * TAU
		ang += rng.randf_range(-0.6, 0.6)
		var dist := rng.randf_range(18.0, 40.0)
		var tp := position + Vector3(sin(ang), 0, cos(ang)) * dist
		var half: float = main.world_half() - 15.0
		tp.x = clampf(tp.x, -half, half)
		tp.z = clampf(tp.z, -half, half)
		on_tree = false
		var tr: Vector3 = main.nearest_tree(tp, 8.0)
		# вороньё слетается к туше
		var cc: Node3D = mgr.carcass_near(position, 60.0) if not scared and rng.randf() < 0.5 else null
		if cc != null:
			var ca := rng.randf() * TAU
			tp = cc.position + Vector3(cos(ca), 0, sin(ca)) * rng.randf_range(0.8, 2.0)
			tp.y = main.stand_y(tp.x, tp.z)
		elif tr != Vector3.INF and rng.randf() < 0.55:
			tp = Vector3(tr.x + 0.4, main.stand_y(tr.x, tr.z) + rng.randf_range(4.0, 7.0), tr.z)
			on_tree = true
		else:
			tp.y = maxf(main.stand_y(tp.x, tp.z), main.WATER_Y + 0.05)
		a = position
		b = tp
		fly_t = 0.0
		fly_d = a.distance_to(b) / 7.0
		state = "fly"

# ---------- Новые звери тайги: лось, рысь, росомаха, кабарга, глухарь ----------
# Каждого вида — несколько групп по всей карте и хотя бы одна группа в 60–120 м от старта,
# чтобы их можно было найти. Места — по образу жизни вида.

const TAIGA_PREDS := {"hare": ["lynx", "wolverine"], "roe": ["lynx"], "beaver": ["wolverine"], "moose": ["wolf", "tiger", "bear"],
	"muskdeer": ["wolf", "lynx", "wolverine", "tiger"], "capercaillie": ["fox", "lynx", "wolverine"],
	"lynx": ["wolf", "tiger"], "wolverine": ["wolf", "tiger", "bear"]}

func _populate_taiga(start: Vector3) -> void:
	# лоси: поймы, болотистые берега и редколесье; быки поодиночке, лосихи с лосятами
	var mc := _spot_ring(func(x, z): return main.forest_density(x, z) < 0.65, start, 60.0, 110.0)
	_taiga_moose(mc, 700)
	for gi in 9:
		var c := _spot(func(x, z): return main.river_dist(x, z) < 35.0 or main.forest_density(x, z) < 0.4, start, 80.0)
		_taiga_moose(c, 701 + gi)
	# рыси: густой лес, поодиночке
	_spawn("lynx", _spot_ring(func(x, z): return main.forest_density(x, z) > 0.45, start, 70.0, 120.0), 1.0, -1)
	for i in 5:
		_spawn("lynx", _spot(func(x, z): return main.forest_density(x, z) > 0.55, start, 100.0), rng.randf_range(0.9, 1.05), -1)
	# росомахи: каменистые гривы и глухая тайга, поодиночке, ходят далеко
	_spawn("wolverine", _spot_ring(func(x, z): return main.biome(x, z) > 0.0 or main.forest_density(x, z) > 0.55, start, 80.0, 120.0), 1.0, -1)
	for i in 4:
		_spawn("wolverine", _spot(func(x, z): return main.biome(x, z) > 0.15, start, 120.0), rng.randf_range(0.9, 1.05), -1)
	# кабарга: крутые каменистые склоны и скалы, по одной-две
	var kc := _spot_ring(func(x, z): return main.biome(x, z) > 0.1 or main.normal_at(x, z).y < 0.93, start, 60.0, 120.0)
	_spawn_sex("muskdeer", kc, 1.0, 900, true)
	_spawn_sex("muskdeer", _near(kc, 5.0), 0.95, 900, false)
	for gi in 6:
		var c := _spot(func(x, z): return main.biome(x, z) > 0.2 and main.normal_at(x, z).y < 0.96, start, 60.0)
		for k in rng.randi_range(1, 2):
			_spawn_sex("muskdeer", _near(c, 5.0), rng.randf_range(0.92, 1.05), 901 + gi, k == 0)
	# глухари: токовища в хвойном лесу — петух и 2–3 глухарки
	for gi in 9:
		var c := _spot_ring(func(x, z): return main.forest_density(x, z) > 0.45, start, 60.0, 110.0) if gi < 2 else _spot(func(x, z): return main.forest_density(x, z) > 0.5, start, 50.0)
		_spawn_sex("capercaillie", c, rng.randf_range(0.95, 1.05), 800 + gi, true)
		for k in rng.randi_range(2, 3):
			_spawn_sex("capercaillie", _near(c, 6.0), rng.randf_range(0.68, 0.76), 800 + gi, false)

## Лосиная группа: бык-одиночка, лосиха с лосёнком или все трое.
func _taiga_moose(c: Vector3, grp: int) -> void:
	var t := rng.randi() % 3
	if t != 1:
		_spawn_sex("moose", c, rng.randf_range(0.95, 1.05), grp, true)
	if t != 0:
		_spawn_sex("moose", _near(c, 6.0), rng.randf_range(0.85, 0.92), grp, false)
		_spawn_sex("moose", _near(c, 4.0), rng.randf_range(0.5, 0.6), grp, false)

func _spawn_sex(k: String, p: Vector3, sc: float, grp: int, is_male: bool) -> Node3D:
	var a = _spawn(k, p, sc, grp)
	if a.male != is_male:
		a.male = is_male
		a._build(false)
	return a

## Место в кольце r0..r1 от старта (для встреч недалеко от начала игры).
func _spot_ring(cond: Callable, start: Vector3, r0: float, r1: float) -> Vector3:
	for t in 400:
		var ang := rng.randf() * TAU
		var r := rng.randf_range(r0, r1)
		var x := start.x + cos(ang) * r
		var z := start.z + sin(ang) * r
		var half: float = main.world_half() - 20.0
		if absf(x) > half or absf(z) > half:
			continue
		if main.height(x, z) < main.WATER_Y + 0.2 or main.normal_at(x, z).y < 0.75 or main.blocked(x, z, 0.8):
			continue
		if cond.call(x, z):
			return Vector3(x, main.height(x, z), z)
	return _spot(cond, start, r0)

# --- core: сохранение (save.gd, раздел «animals»): где звери, кто убит, сколько мяса осталось.
# Порядок зверей в list задаётся генерацией (одинаков при каждом запуске). ---
func to_save() -> Dictionary:
	var SV = preload("res://scripts/save.gd")
	var out: Array = []
	for a in list:
		var e := {"id": a.world_id, "kind": a.kind, "p": SV.enc(a.position), "h": float(a.heading), "scale": float(a.scale_k), "group": int(a.group)}
		if a.young:
			e["young"] = true
			e["born"] = float(a.born_at)
			if a.mother != null and is_instance_valid(a.mother):
				e["mother"] = a.mother.world_id
		if a.hp_left != int(a.TOUGH.get(a.kind, 1)) and not a.young:
			e["hp"] = int(a.hp_left)   # ранен — после загрузки не воскресает здоровым
		if a.dead:
			e["dead"] = true
			e["meat"] = float(a.meat)
			e["resp"] = float(a.respawn_at)
		out.append(e)
	return {"n": list.size(), "list": out, "streamed_chunks": streamed_chunks.duplicate(true)}

func _apply_saved_animal(a: Node3D, e: Dictionary) -> void:
	var SV = preload("res://scripts/save.gd")
	a.position = SV.dec(e.get("p", SV.enc(a.position)))
	a.heading = float(e.get("h", a.heading))
	a.rotation.y = a.heading
	if e.has("hp") and not a.dead:
		a.hp_left = maxi(1, int(e["hp"]))
	if bool(e.get("dead", false)):
		if not a.dead:
			a.kill()
		a.meat = float(e.get("meat", a.meat))
		a.respawn_at = float(e.get("resp", a.respawn_at))

func from_save(d: Dictionary) -> void:
	var arr: Array = d.get("list", [])
	streamed_chunks = d.get("streamed_chunks", {}).duplicate(true)
	pending_saved_animals.clear()
	var legacy: bool = arr.size() > 0 and not arr[0].has("id") and int(d.get("n", -1)) == list.size()
	if legacy:
		for i in mini(arr.size(), list.size()):
			_apply_saved_animal(list[i], arr[i])
		return
	for e: Variant in arr:
		if not e is Dictionary:
			continue
		var id := String(e.get("id", ""))
		if id == "":
			continue
		pending_saved_animals[id] = e
	for a in list:
		if pending_saved_animals.has(a.world_id):
			_apply_saved_animal(a, pending_saved_animals[a.world_id])
			pending_saved_animals.erase(a.world_id)
# --- /core ---