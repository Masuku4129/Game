extends SceneTree
## Выживание, вода, плот, лёд, топь: промокание и сушка у костра, подсказки и значки, баланс голода/жажды/тепла
## в игровых сутках, тонкий лёд, плот (спуск, посадка, ход шестом, высадка), половодье, сохранение.
##   xvfb-run -a godot --rendering-driver opengl3 --script res://tests/survival_test.gd   (или --headless)
const RP := preload("res://scripts/river_path.gd")

var main: Node3D
var fails := 0

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	print(("PASS " if ok else "FAIL ") + msg)
	if not ok:
		fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(20)
	await _t_balance()
	await _t_soak()
	await _t_hints()
	await _t_notices()
	await _t_ice()
	await _t_fishing()
	await _t_raft()
	await _t_flood()
	await _t_swamp_data()
	print("SURVIVAL_TEST fails=", fails)
	quit(1 if fails > 0 else 0)

func _reset_stats() -> void:
	main.health = 1.0
	main.hunger = 1.0
	main.thirst = 1.0
	main.warmth = 0.8
	main.stamina = 1.0
	main.bleed = 0.0
	main.injuries.clear()
	main.hero.soaked = 0.0

## Сутки = 1800 с = 7200 тиков по 0,25 с.
func _day(temp: float, moving: bool, run: bool, clothes: Dictionary) -> Dictionary:
	_reset_stats()
	main.worn = clothes
	main.weather.temp = temp
	main.weather.precip = 0.0
	main.weather.wet = 0.0
	main.weather.wind = 0.4
	main.hero.moving = moving
	main.hero.running = run
	var w0 := 0.0
	for i in 7200:
		main._update_stats(0.25)
	return {"hunger": main.hunger, "thirst": main.thirst, "warmth": main.warmth, "stamina": main.stamina, "health": main.health}

func _t_balance() -> void:
	main.weather.next_change = 1.0e9
	var idle := _day(8.0, false, false, {})
	var walk := _day(8.0, true, false, {})
	var winter_naked := _day(-15.0, false, false, {})
	var winter_dressed := _day(-15.0, false, false, {"head": "fur_hat", "body": "fur_coat", "feet": "fur_boots"})
	print("BALANCE за сутки (старт сытость 1, жажда 1):")
	print("  осень 8°C, на месте : сытость %.2f жажда %.2f тепло %.2f здоровье %.2f" % [idle["hunger"], idle["thirst"], idle["warmth"], idle["health"]])
	print("  осень 8°C, идёт     : сытость %.2f жажда %.2f тепло %.2f силы %.2f" % [walk["hunger"], walk["thirst"], walk["warmth"], walk["stamina"]])
	print("  зима -15°C без одежды: тепло %.2f здоровье %.2f" % [winter_naked["warmth"], winter_naked["health"]])
	print("  зима -15°C в мехах  : тепло %.2f здоровье %.2f" % [winter_dressed["warmth"], winter_dressed["health"]])
	_check(idle["hunger"] > 0.1 and idle["hunger"] < 0.5, "сытость за сутки падает на 50-90 %, не мгновенно")
	_check(idle["thirst"] > 0.05 and idle["thirst"] < 0.4, "жажда за сутки падает не быстрее ~1 суток на запас")
	_check(winter_dressed["warmth"] > 0.3, "зимой в мехах тепло держится выше критического")
	_check(winter_dressed["health"] > 0.5, "в мехах зимой за сутки здоровье не убивает")
	main.worn = {}
	_reset_stats()

func _t_soak() -> void:
	_reset_stats()
	var sv = main.survival
	main.weather.temp = 10.0
	main.weather.precip = 0.7
	main.weather.wet = 0.8
	main.weather.wind = 0.5
	# под дождём в чистом поле (укрытия рядом нет)
	for i in 1200:
		sv.tick(0.25)
	var soaked_rain: float = main.hero.soaked
	_check(soaked_rain > 0.4, "5 минут под дождём промачивают тело (%.2f)" % soaked_rain)
	_check(sv.chips.any(func(c): return String(c[0]).begins_with("Промок")), "значок «Промокли» показан")
	# мокрая одежда греет хуже: целевое тепло ниже, чем у сухого
	main.weather.precip = 0.0
	main.weather.wet = 0.0
	var wet_bw: float = sv.body_wet()
	# костёр рядом: сушит быстрее, чем воздух
	var hp: Vector3 = main.hero.position
	var s: Dictionary = main.camp.place("campfire", Vector3(hp.x + 1.5, main.ground_at(hp.x + 1.5, hp.z), hp.z), 0.0)
	s["lit"] = true
	s["fuel"] = 1.5
	main.camp._register(s)
	var before: float = main.hero.soaked
	for i in 120:
		sv.tick(0.25)
	var dried_fire: float = before - main.hero.soaked
	main.hero.soaked = before
	s["lit"] = false
	for i in 120:
		sv.tick(0.25)
	var dried_air: float = before - main.hero.soaked
	_check(dried_fire > dried_air * 3.0, "у костра за 30 с сохнет в разы быстрее (%.3f против %.3f)" % [dried_fire, dried_air])
	_check(wet_bw > 0.3, "body_wet учитывает промокание")
	# отчёт о числах
	print("SOAK: дождь 0.7 за 5 мин -> %.2f; сушка у костра за 30 с: %.3f, на воздухе: %.3f" % [soaked_rain, dried_fire, dried_air])
	main.camp.list.erase(s)
	main.weather.precip = 0.0
	main.weather.wet = 0.0

func _t_hints() -> void:
	_reset_stats()
	var sv = main.survival
	sv.seen.clear()
	sv._gap = 0.0
	main.msg = ""
	main.thirst = 0.2
	sv.tick(0.25)
	_check(main.msg.contains("пить"), "подсказка при жажде говорит, что делать")
	_check(main.msg_t > 5.0, "подсказка висит достаточно долго")
	var d: Dictionary = sv.to_save()
	sv.seen.clear()
	sv.from_save(d)
	_check(sv.seen.has("thirst"), "показанные подсказки сохраняются")
	_check(is_equal_approx(float(d["soaked"]), float(main.hero.soaked)), "промокание сохраняется")
	main.thirst = 1.0
	sv.tick(0.25)
	_check(not sv.seen.has("thirst"), "подсказка взводится снова, когда жажда утолена")
	# кровь и голод
	main.bleed = 0.3
	sv._gap = 0.0
	sv.tick(0.25)
	_check(main.msg.contains("Перевязать"), "кровотечение: подсказка про перевязку")
	main.bleed = 0.0
	_reset_stats()

func _find_river_shore() -> Dictionary:
	var seed_v: int = main.map_seed
	for x in range(-200, 201, 10):
		var zc := RP.zc(float(x), seed_v)
		for side: float in [-1.0, 1.0]:
			# от центра русла к берегу
			var z := zc
			var steps := 0
			while steps < 80:
				z += side * 0.5
				steps += 1
				if main.ground_at(float(x), z) > main.water_level(float(x), z) + 0.25:
					break
			if steps >= 80 or steps < 6:
				continue
			# берег найден; проверяем, что в 6 м к воде глубина > 0.6
			var dep: float = main.water_level(float(x), z - side * 4.0) - main.ground_at(float(x), z - side * 4.0)
			var dep2: float = main.water_level(float(x), z - side * 2.5) - main.ground_at(float(x), z - side * 2.5)
			if dep > 0.55 and dep2 > 0.4 and not main.blocked(float(x), z, 1.0):
				return {"shore": Vector3(float(x), main.ground_at(float(x), z), z), "dir": Vector2(0.0, -side)}
	return {}

func _t_ice() -> void:
	var sh := _find_river_shore()
	_check(not sh.is_empty(), "найден берег реки для проверки льда и плота")
	if sh.is_empty():
		return
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	var hero = main.hero
	var p := Vector3(sp.x + dir.x * 3.0, 0.0, sp.z + dir.y * 3.0)
	p.y = main.water_level(p.x, p.z)
	main.weather.ice = 0.88
	main.weather.temp = -12.0
	main.weather.next_change = 1.0e9
	hero.position = p
	hero.on_raft = false
	await _frames(3)
	hero.position = p
	hero.ice_hole_t = 0.0
	await _frames(2)
	_check(hero.on_ice, "на льду on_ice (глубина под льдом %.2f)" % hero.depth_under_ice)
	_check(hero.on_thin_ice, "лёд 0.88 — тонкий")
	hero.soaked = 0.0
	var broke := false
	for i in 6000:
		hero.ice_hole_t = 0.0
		hero._thin_ice_tick(0.1, hero.speed)
		if hero.ice_hole_t > 0.0:
			broke = true
			break
	_check(broke, "по тонкому льду при ходьбе возможен провал")
	_check(hero.soaked >= 0.99, "после провала промок насквозь")
	await _frames(2)
	_check(hero.depth > 0.3, "в полынье вода, а не лёд (глубина %.2f)" % hero.depth)
	# толстый лёд держит: риск 0
	main.weather.ice = 1.0
	hero.ice_hole_t = 0.0
	hero.on_thin_ice = false
	var broke2 := false
	hero.position = p
	await _frames(3)
	for i in 600:
		if hero.on_thin_ice:
			hero._thin_ice_tick(0.1, hero.speed)
		if hero.ice_hole_t > 0.0:
			broke2 = true
	_check(not broke2 and not hero.on_thin_ice, "толстый лёд (1.0) не тонкий и не ломается")
	main.weather.ice = 0.0
	main.weather.temp = 10.0
	hero.ice_hole_t = 0.0

func _t_raft() -> void:
	var sh := _find_river_shore()
	if sh.is_empty():
		return
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	var hero = main.hero
	var rf = main.raft
	main.weather.ice = 0.0
	main.weather.temp = 12.0
	_reset_stats()
	var items = preload("res://scripts/items.gd").DEF
	_check(items.has("raft") and items["raft"]["craft"].has("plank"), "рецепт плота есть в items")
	main.inv["raft"] = 1
	main.inv["bog_pole"] = 1
	hero.position = Vector3(sp.x, sp.y, sp.z)
	hero.body.rotation.y = atan2(dir.x, dir.y)
	await _frames(4)
	hero.position = Vector3(sp.x, sp.y, sp.z)
	hero.body.rotation.y = atan2(dir.x, dir.y)
	rf._spot_t = 0.0
	_check(rf.action_label() == "Спустить плот", "у берега лицом к воде: «Спустить плот» (%s)" % rf.action_label())
	rf.do_action()
	_check(rf.has, "плот спущен")
	_check(int(main.inv.get("raft", 0)) == 0, "предмет «Плот» потрачен")
	_check(rf.depth_at(rf.pos.x, rf.pos.z) >= rf.MIN_DEPTH, "плот стоит на глубине")
	# подойти и взойти
	hero.position = Vector3(rf.pos.x - dir.x * 1.5, sp.y, rf.pos.z - dir.y * 1.5)
	await _frames(3)
	var near_lbl: String = rf.action_label()
	_check(near_lbl == "Взойти на плот", "рядом с плотом: «Взойти на плот» (%s)" % near_lbl)
	_check(rf.moored, "спущенный плот привязан к берегу")
	rf.do_action()
	await _frames(40)   # плавный шаг на борт (hop_to), не телепорт
	_check(hero.on_raft and rf.boarded, "герой на плоту")
	await _frames(3)
	var hp_on: Vector3 = hero.position
	_check(absf(hp_on.y - rf._deck_y()) < 0.4 and Vector2(hp_on.x - rf.pos.x, hp_on.z - rf.pos.z).length() < 0.2, "герой стоит на настиле плота")
	# сила без шеста слабая, с шестом — ход
	var p0 := Vector2(rf.pos.x, rf.pos.z)
	main.joy.value = Vector2(0.0, -1.0)  # вперёд по камере
	hero.cam_yaw = atan2(-dir.x, -dir.y) + PI  # камера смотрит вдоль курса на реку
	var moved := 0.0
	for i in 120:
		await process_frame
		moved = maxf(moved, Vector2(rf.pos.x, rf.pos.z).distance_to(p0))
	main.joy.value = Vector2.ZERO
	_check(moved > 0.5 or rf.vel.length() > 0.2, "плот плывёт под шестом/течением (сместился %.2f м, v=%.2f)" % [moved, rf.vel.length()])
	_check(hero.on_raft, "герой остаётся на плоту в пути")
	# течение сносит брошенный на воде
	var fl: Vector2 = rf.flow_at(rf.pos.x, rf.pos.z)
	print("RAFT: течение здесь %.2f м/с, плот v=%.2f" % [fl.length(), rf.vel.length()])
	# назад к берегу и высадка
	rf.dismount()
	_check(not hero.on_raft and not rf.boarded, "высадка снимает героя с плота")
	await _frames(50)
	var g: float = main.ground_at(hero.position.x, hero.position.z)
	_check(absf(hero.position.y - g) < 1.5, "после высадки герой на земле или у воды")
	# лёд сковывает плот
	main.weather.ice = 1.0
	rf.vel = Vector2.ZERO
	var fz: Vector2 = rf.flow_at(rf.pos.x, rf.pos.z)
	_check(fz.length() < 0.001, "подо льдом течения нет")
	main.weather.ice = 0.0
	# сохранение плота
	var sd: Dictionary = rf.to_save()
	rf.has = false
	rf.from_save(sd)
	_check(rf.has and absf(rf.pos.x - float(sd["x"])) < 0.001, "плот сохраняется и загружается")
	main.inv.erase("bog_pole")

func _t_notices() -> void:
	_reset_stats()
	var sv = main.survival
	var w = main.weather
	sv.seen.clear()
	sv._gap = 0.0
	sv._last_kind = "Ясно"
	sv._last_season = w.season_index()
	sv.sheltered = false
	w.kind = "Дождь"
	main.msg = ""
	sv._notices()
	_check(main.msg.contains("дождь"), "смена погоды на дождь объясняется игроку")
	var cur: int = w.season_index()
	sv._last_season = (cur + 1) % 4
	sv._gap = 0.0
	sv._notices()
	_check(main.msg.begins_with(["Осень", "Зима", "Весна", "Лето"][cur]), "смена сезона объявляется (%s)" % main.msg.substr(0, 20))
	w.kind = "Ясно"
	sv._last_kind = "Ясно"

func _t_fishing() -> void:
	var sh := _find_river_shore()
	if sh.is_empty():
		return
	var sp: Vector3 = sh["shore"]
	var dir: Vector2 = sh["dir"]
	var hero = main.hero
	var fi = main.fishing
	main.weather.ice = 0.0
	main.weather.temp = 12.0
	_reset_stats()
	main.inv.erase("fishing_rod")
	hero.position = Vector3(sp.x, sp.y, sp.z)
	hero.body.rotation.y = atan2(dir.x, dir.y)
	await _frames(4)
	hero.position = Vector3(sp.x, sp.y, sp.z)
	hero.body.rotation.y = atan2(dir.x, dir.y)
	fi._cast_cache_t = 0.0
	_check(fi.action_label() == "", "без удочки «Закинуть» нет")
	main.inv["fishing_rod"] = 1
	fi._cast_cache_t = 0.0
	_check(fi.action_label() == "Закинуть удочку", "с удочкой у воды: «Закинуть удочку» (%s)" % fi.action_label())
	_check(hero.action_label() == "Закинуть удочку", "кнопка действия героя показывает заброс (%s)" % hero.action_label())
	hero.do_action()
	_check(fi.st == fi.CAST, "заброс начат")
	await _frames(60)
	_check(fi.st == fi.WAIT or fi.st == fi.BITE, "после заброса ждём поклёвку (st=%d)" % fi.st)
	_check(fi.action_label() == "Смотать удочку" or fi.action_label() == "Подсечь", "во время ловли подпись: " + fi.action_label())
	# ловля до улова: поклёвка принудительно, подсечка
	var got := 0
	for i in 40:
		if fi.st == fi.WAIT:
			fi.t = 0.0
			await _frames(3)
		if fi.st == fi.BITE:
			var before := int(main.inv.get("fish_raw", 0))
			hero.do_action()
			if int(main.inv.get("fish_raw", 0)) > before:
				got += 1
				break
		if fi.st == fi.IDLE:
			hero.position = Vector3(sp.x, sp.y, sp.z)
			fi._cast_cache_t = 0.0
			fi.do_action()
		await _frames(2)
	_check(got > 0 and int(main.inv.get("fish_raw", 0)) > 0, "поклёвка -> подсечка -> рыба в коробе")
	var items = preload("res://scripts/items.gd").DEF
	_check(items["fish_cooked"]["station"] == "fire" and items["fish_cooked"]["craft"].has("fish_raw"), "жарка рыбы на костре есть в рецептах")
	# шевельнули джойстиком — снасть смотана
	hero.position = Vector3(sp.x, sp.y, sp.z)
	fi._cast_cache_t = 0.0
	if fi.st == fi.IDLE or fi.st == fi.REEL:
		fi.st = fi.IDLE
		fi.do_action()
	main.joy.value = Vector2(1.0, 0.0)
	await _frames(4)
	main.joy.value = Vector2.ZERO
	_check(fi.st == fi.IDLE, "движение сматывает удочку")
	main.inv.erase("fishing_rod")
	main.inv.erase("fish_raw")

func _t_flood() -> void:
	var y0: float = main.water_level(0.0, 0.0)
	main.set_flood(1.0)
	var y1: float = main.water_level(0.0, 0.0)
	_check(absf((y1 - y0) - main.FLOOD_MAX) < 0.01, "половодье поднимает уровень воды на %.2f м" % (y1 - y0))
	_check(absf(main.water_plane.position.y - (main.WATER_Y + main.FLOOD_MAX)) < 0.01, "гладь воды поднимается вместе с уровнем")
	main.set_flood(0.0)
	_check(absf(main.water_level(0.0, 0.0) - y0) < 0.01, "после спада вода вернулась")
	# погода сама даёт половодье весной
	var w = main.weather
	var save_day: int = main.day_count
	main.day_count = int(w.DAYS_PER_SEASON * 2.4) + 1
	main.t_hours = 12.0
	w.step(0.01)
	_check(w.season_index() == 2 and w.flood > 0.3, "ранней весной половодье > 0.3 (%.2f)" % w.flood)
	main.day_count = int(w.DAYS_PER_SEASON * 3.5) + 1
	w.step(0.01)
	_check(w.flood < 0.01, "летом половодья нет")
	main.day_count = save_day
	w.flood = 0.0
	main.set_flood(0.0)

func _t_swamp_data() -> void:
	var best := 0.0
	var bp := Vector2.ZERO
	for gx in range(-220, 220, 6):
		for gz in range(-220, 220, 6):
			var dd: float = main.swamp_depth_at(gx, gz)
			if dd > best:
				best = dd
				bp = Vector2(gx, gz)
	# топь только в настоящем болоте вдали от берега (swamp_shore_test): на части сидов её может не быть вовсе
	_check(best > 0.3 or best < 0.22, "топь либо настоящая, либо её нет (глубина до %.2f)" % best)
	if best < 0.22:
		return
	var tex: ImageTexture = main.terrain_mat.get_shader_parameter("zone_tex")
	var img := tex.get_image()
	var n: int = img.get_width()
	var step: float = main.SIZE / (n - 1)
	var px := roundi((bp.x + main.SIZE * 0.5) / step)
	var pz := roundi((bp.y + main.SIZE * 0.5) / step)
	var cb := 0.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			cb = maxf(cb, img.get_pixel(clampi(px + dx, 0, n - 1), clampi(pz + dz, 0, n - 1)).b)   # узлы карты не лежат на сетке теста
	_check(cb > 0.1, "карта зоны несёт глубину трясины для шейдера (%.2f рядом с самой глубокой точкой)" % cb)
