extends SceneTree
## Крутые подъёмы и спуски на реальном рельефе: герой с зажатым джойстиком идёт к цели вверх/вниз/по склону,
## пешком, с грузом и на лыжах. Метрики: достигает цели (или сносит вниз вдоль склона на слишком крутом),
## не стоит на месте дольше 0,7 с при нажатом джойстике.
##   godot --headless --path . --script res://tests/slope_walk_test.gd
## SLOPE_REPORT=1 — печатать таблицу по каждому сценарию.

const STALL_T := 0.7
const STALL_D := 0.12     # за STALL_T сдвиг меньше — «стоит»
const L := 10.0           # длина маршрута, м
## Полосы среднего уклона (tan угла): [имя, от, до, проходимо ли вверх]
const BANDS := [["15-27°", 0.27, 0.5, true], ["27-39°", 0.5, 0.8, true], ["39-47°", 0.8, 1.08, true], ["47-56°", 1.08, 1.5, false], ["56-68°", 1.5, 2.5, false]]

var fails := 0
var main: Node3D
var hero
var rows: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()
	var sd := OS.get_environment("SLOPE_SEED")   # фиксированный мир для воспроизведения (по умолчанию 7771)
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string(sd if sd != "" else "7771")
	sf.close()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	hero = main.hero
	hero.set_process(false)
	main.creative_mode = false
	main.weather.ice = 0.0
	var routes := _find_routes()
	for mode in ["пешком", "с грузом", "лыжи"]:
		_set_mode(mode)
		for r in routes:
			_run_route(r, mode)
	if OS.get_environment("SLOPE_REPORT") != "":
		for line in rows:
			print(line)
	print("slope_walk_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails, " сценариев=", rows.size())
	quit(0 if fails == 0 else 1)

func _set_mode(mode: String) -> void:
	main.inv = {}
	main.skis_on = false
	main.weather.snow = 0.0
	if mode == "с грузом":
		var inv = main.inventory
		var guard := 0
		while inv.weight() < inv.capacity() * 0.92 and guard < 400:
			main.inv["stone"] = int(main.inv.get("stone", 0)) + 1
			guard += 1
	elif mode == "лыжи":
		main.inv = {"skis": 1}
		main.skis_on = true
		main.weather.snow = 1.0
		main.feet.snow_m = 0.85

## Маршруты: случайные старт и направление на реальной местности, 10 м без воды и препятствий,
## по 3 на (полоса уклона × вверх/вниз).
func _find_routes() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var buckets := {}
	for it in 40000:
		var x := rng.randf_range(-165.0, 165.0)
		var z := rng.randf_range(-165.0, 165.0)
		var a := rng.randf() * TAU
		var dir := Vector2(cos(a), sin(a))
		var h0: float = main.ground_at(x, z)
		var h1: float = main.ground_at(x + dir.x * L, z + dir.y * L)
		var tn := absf(h1 - h0) / L
		var bi := -1
		for b in BANDS.size():
			if tn >= float(BANDS[b][1]) and tn < float(BANDS[b][2]):
				bi = b
		if bi < 0:
			continue
		var up := h1 > h0
		var key := "%d%s" % [bi, "u" if up else "d"]
		if (buckets.get(key, []) as Array).size() >= 3:
			continue
		if not _route_clean(x, z, dir, tn):
			continue
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append([x, z, dir, bi, up, tn])
	var out: Array = []
	for k in buckets:
		for r in buckets[k]:
			out.append(r)
	return out

func _route_clean(x: float, z: float, dir: Vector2, tn: float) -> bool:
	var hp: float = main.ground_at(x, z)
	for i in range(0, int(L / 0.5) + 2):
		var px := x + dir.x * 0.5 * i
		var pz := z + dir.y * 0.5 * i
		if main.height(px, pz) < main.WATER_Y + 0.5 or main.blocked(px, pz, 0.7) or main.swamp_depth_at(px, pz) > 0.05:
			return false
		if main.ground_normal(px, pz).y < 0.25:
			return false
		# равномерный склон: локальный уклон шага 0,5 м близок к среднему (без уступов и ям)
		var hh: float = main.ground_at(px, pz)
		if i > 0 and absf(absf(hh - hp) / 0.5 - tn) > maxf(0.12, tn * 0.35):
			return false
		hp = hh
	return true

func _run_route(r: Array, mode: String) -> void:
	var start := Vector3(r[0], 0, r[1])
	start.y = main.ground_at(start.x, start.z)
	var dir: Vector2 = r[2]
	var goal := Vector2(start.x + dir.x * L, start.z + dir.y * L)
	hero.position = start
	hero.vel = Vector3.ZERO
	hero.airborne = false
	hero.vy = 0.0
	hero.sliding = 0.0
	hero.state = "walk"
	hero.cam_yaw = 0.0
	hero.land_t = 0.0
	var dt := 1.0 / 60.0
	var tmax := 22.0
	var name_dbg := "%s %.2f" % [mode, float(r[5])]
	var t := 0.0
	var hist: Array = []
	var stall := 0.0
	var stall_run := 0.0
	var reached := -1.0
	var best_d := 1e9
	while t < tmax:
		main.stamina = 1.0
		var to := goal - Vector2(hero.position.x, hero.position.z)
		var prog := (Vector2(hero.position.x, hero.position.z) - Vector2(start.x, start.z)).dot(dir)
		if prog >= L - 0.8 and reached < 0.0:
			reached = t
			break
		hero.move_vec = to.normalized()
		hero._process_main(dt)
		if OS.get_environment("SLOPE_TRACE") != "" and name_dbg.contains(OS.get_environment("SLOPE_TRACE")) and int(round(t * 60.0)) % 20 == 0:
			print("  t=%.2f pos=(%.1f %.1f %.1f) vel=%.2f sl=%.2f n.y=%.2f st=%s air=%s" % [t, hero.position.x, hero.position.y, hero.position.z, hero.vel.length(), hero.sliding, main.ground_normal(hero.position.x, hero.position.z).y, hero.state, str(hero.airborne)])
		t += dt
		best_d = minf(best_d, maxf(0.0, L - prog))
		hist.append(Vector2(hero.position.x, hero.position.z))
		if hist.size() > int(STALL_T / dt):
			var old: Vector2 = hist[hist.size() - 1 - int(STALL_T / dt)]
			if old.distance_to(hist[hist.size() - 1]) < STALL_D:
				stall_run += dt
				stall = maxf(stall, stall_run)
			else:
				stall_run = 0.0
	var band: Array = BANDS[int(r[3])]
	var up: bool = bool(r[4])
	var name := "%s %s %s tan=%.2f" % [mode, band[0], "вверх" if up else "вниз", float(r[5])]
	var end_h: float = hero.position.y
	var ok := true
	var note := ""
	if reached < 0.0:
		ok = false
		note = "не дошёл, осталось %.1f м, y %.1f→%.1f" % [best_d, start.y, end_h]
	if stall > 0.0:
		ok = false
		note += " простой %.1f с" % stall
	# слишком крутой подъём (> 56°) по замыслу не проходим, но герой не должен вмерзать: простоя нет, сносит вниз
	var expected := bool(band[3]) or not up
	rows.append("%s %s %s t=%.1f" % ["OK  " if ok else ("FAIL" if expected else "info"), name, note, t])
	if not ok and expected:
		_check(false, name + " " + note)
	elif not ok and stall > 0.0:
		_check(false, name + " " + note)
