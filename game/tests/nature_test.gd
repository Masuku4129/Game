extends SceneTree
## Проверка природы (headless): godot --headless --script res://tests/nature_test.gd
## Экологическая раскладка gen_ver 3: породы по среде, возраст, плотность, разрежение, сезонность, сбор.

var fails := 0
var main: Node3D

func ok(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		fails += 1
		print("FAIL ", msg)

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	# фиксированный seed нового мира (gen_ver = текущий)
	var f := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	f.store_string("1012970336")
	f.close()
	call_deferred("_run")

func _pts(kind: String) -> Array:
	var a: Array = main.veg_census.get(kind, [])
	var out := []
	for i in range(0, a.size(), 3):
		out.append(Vector3(a[i], a[i + 1], a[i + 2]))
	return out

func _mean(vals: Array) -> float:
	if vals.is_empty():
		return 0.0
	var s := 0.0
	for v: float in vals:
		s += v
	return s / vals.size()

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 8000:
		await process_frame
		w += 1
	ok(main.boot_done, "мир загружен")
	ok(main.gen_ver >= 3, "gen_ver >= 3 (экологическая раскладка)")
	var eco = main.eco
	ok(eco != null, "ecology создан")

	# --- плотность и состав ---
	var total := 0
	for k in main.veg_census:
		total += (main.veg_census[k] as Array).size() / 3
	print("INFO total=", total)
	ok(total >= 48000, "плотность >= 1.4x прежней (35 тыс.): %d" % total)
	# бюджет: на сиде теста замер до правок — 50034 экземпляра; рост не более +15 %
	ok(total <= 57600, "бюджет экземпляров не превышен (<= +15 %% от 50034): %d" % total)
	var trees := 0
	for k in ["spruce", "fir", "pine", "larch", "cedar", "birch", "aspen"]:
		trees += _pts(k).size()
	ok(trees >= 5500, "деревьев достаточно: %d" % trees)
	for k in ["spruce", "fir", "pine", "larch", "cedar", "birch", "aspen"]:
		ok(_pts(k).size() >= 60, "порода есть: %s (%d)" % [k, _pts(k).size()])
	for k in ["fern", "moss", "bilberry", "lingon", "raspberry", "currant", "cloudberry", "cranberry", "mushroom", "chanterelle", "bells", "daisy", "flower", "fireweed", "stump", "log", "windfall", "twig", "cones", "bush", "yagel", "mosslog", "stump_rot"]:
		ok(_pts(k).size() > 0, "подлесок/мелочь есть: %s (%d)" % [k, _pts(k).size()])
	var dead := _pts("spruce_dead").size() + _pts("bare").size() + _pts("birch_dead").size() + _pts("fungus_snag").size() + _pts("snag").size()
	ok(dead >= 40, "сухостой и коряги: %d" % dead)

	# --- камни запрещены ---
	var rocks := 0
	for k in ["rock", "boulder", "slab", "outcrop", "split_rock", "scree", "mossrock"]:
		rocks += _pts(k).size()
	ok(rocks == 0, "крупных камней нет (%d)" % rocks)
	ok(_pts("pebble").size() > 0, "мелкие речные камни остались")

	# --- экология: порода соответствует среде ---
	var env := {}
	for k in ["spruce", "fir", "pine", "larch", "cedar", "birch"]:
		var el := []
		var mo := []
		var op := []
		var pts := _pts(k)
		for i in range(0, pts.size(), maxi(pts.size() / 250, 1)):
			var p: Vector3 = pts[i]
			var e: PackedFloat32Array = eco.env_at(p.x, p.y)
			el.append(e[eco.ELEV])
			mo.append(e[eco.MOIST])
			op.append(e[eco.OPEN])
		env[k] = [_mean(el), _mean(mo), _mean(op)]
		print("INFO env ", k, " elev=", snappedf(env[k][0], 0.01), " moist=", snappedf(env[k][1], 0.01), " open=", snappedf(env[k][2], 0.01))
	ok(env["pine"][1] < env["spruce"][1] - 0.03, "сосна суше ели")
	ok(env["fir"][1] > env["pine"][1] + 0.05, "пихта влажнее сосны")
	ok(env["cedar"][0] > env["spruce"][0] + 0.05, "кедр выше ели")
	ok(env["birch"][2] > env["spruce"][2] + 0.01, "берёза на более открытых местах, чем ель")

	# --- возрастные группы ---
	var sc := []
	for k in ["spruce", "pine", "fir", "larch", "cedar"]:
		for p: Vector3 in _pts(k):
			sc.append(p.z)
	var young := 0
	var old := 0
	for v: float in sc:
		if v < 0.62:
			young += 1
		elif v > 1.15:
			old += 1
	var yf := float(young) / maxf(sc.size(), 1)
	var of := float(old) / maxf(sc.size(), 1)
	print("INFO age young=", snappedf(yf, 0.01), " old=", snappedf(of, 0.01))
	ok(yf > 0.06 and yf < 0.45, "доля подроста разумна")
	ok(of > 0.04 and of < 0.4, "доля старых деревьев разумна")

	# --- разрежение крон и вода/локации ---
	var cell := {}
	var all := []
	for k in ["spruce", "fir", "pine", "larch", "cedar", "birch", "aspen"]:
		for p: Vector3 in _pts(k):
			if p.z >= 0.5:
				all.append(p)
				var kk := Vector2i(floori(p.x / 6.0), floori(p.y / 6.0))
				if not cell.has(kk):
					cell[kk] = []
				cell[kk].append(p)
	var close := 0
	var in_water := 0
	var in_clear := 0
	for p: Vector3 in all:
		var kk := Vector2i(floori(p.x / 6.0), floori(p.y / 6.0))
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var k2 := Vector2i(kk.x + dx, kk.y + dz)
				if cell.has(k2):
					for q: Vector3 in cell[k2]:
						if q != p and Vector2(p.x - q.x, p.y - q.y).length() < 0.9:
							close += 1
		# ствол стоит на берегу (выше уровня воды); затопленных стволов быть не должно
		if main.height(p.x, p.y) < main.water_level(p.x, p.y):
			in_water += 1
		if main.locations.clear_k(p.x, p.y) > 0.95:
			in_clear += 1
	ok(close <= all.size() / 100, "слипшихся стволов (<0.9 м) нет: %d пар" % [close / 2])
	ok(in_water == 0, "затопленных деревьев нет (%d)" % in_water)
	ok(in_clear == 0, "деревьев в центре полян и стоянок нет (%d)" % in_clear)
	var cedar_ok := true
	for s in main.locations.sites:
		if s["kind"] in ["homestead", "hunter_camp"]:
			for p: Vector3 in all:
				if Vector2(p.x - s["pos"].x, p.y - s["pos"].z).length() < 8.0:
					cedar_ok = false
	ok(cedar_ok, "у заимки и стоянки (8 м) стволов нет")

	# --- неравномерность: распределение по клеткам 32 м не однородно (нет шахматки) ---
	var grid := {}
	for p: Vector3 in all:
		var gk := Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))
		grid[gk] = int(grid.get(gk, 0)) + 1
	var cnts := []
	for gk in grid:
		cnts.append(float(grid[gk]))
	var mu := _mean(cnts)
	var varc := 0.0
	for c: float in cnts:
		varc += (c - mu) * (c - mu)
	varc /= maxf(cnts.size(), 1)
	var cv := sqrt(varc) / maxf(mu, 0.001)
	print("INFO cell32 mean=", snappedf(mu, 0.1), " cv=", snappedf(cv, 0.01))
	ok(cv > 0.35, "кластеризация: коэффициент вариации плотности по клеткам %.2f > 0.35" % cv)

	# --- детерминизм по seed ---
	var ecoB = load("res://scripts/ecology.gd").new()
	ecoB.setup(main)
	var same := true
	for i in 300:
		var x := -240.0 + float(i * 37 % 480)
		var z := -240.0 + float(i * 91 % 480)
		var a: PackedFloat32Array = eco.env_at(x, z)
		var b: PackedFloat32Array = ecoB.env_at(x, z)
		if a != b:
			same = false
		var r1 := RandomNumberGenerator.new()
		var r2 := RandomNumberGenerator.new()
		r1.seed = i
		r2.seed = i
		if eco.accept("e_t_spruce", x, z, r1) != ecoB.accept("e_t_spruce", x, z, r2):
			same = false
	ok(same, "детерминизм: поля и правила совпадают для одного seed")

	# --- сбор: места ресурсов восстановлены и привязаны к видам world_tools ---
	var spots := 0
	var berry_spots := 0
	for k in main.res_spots:
		for s: Array in main.res_spots[k]:
			spots += 1
			if s[1] in ["raspberry", "currant", "bilberry", "lingon", "cranberry", "cloudberry"]:
				berry_spots += 1
	ok(spots > 500, "места сбора (кусты, травы, мох, шишки): %d" % spots)
	ok(berry_spots > 100, "ягодные места: %d" % berry_spots)
	ok(not main.pickables.is_empty(), "подбираемые (грибы, хворост) есть")

	# --- сезонность ---
	var ECO = load("res://scripts/ecology.gd")
	ok(ECO.season_show("fern", 1.5, 1.0) < 0.1, "папоротник зимой под снегом скрыт")
	ok(ECO.season_show("fern", 3.5, 0.0) > 0.95, "папоротник летом виден")
	ok(ECO.season_show("flower", 3.4, 0.0) > 0.95 and ECO.season_show("flower", 1.5, 0.0) < 0.05, "цветы летом, не зимой")
	ok(ECO.season_show("mushroom", 3.9, 0.0) > 0.9 and ECO.season_show("mushroom", 1.6, 0.0) < 0.05, "грибы летом-осенью, не зимой")
	ok(ECO.in_window("raspberry", 3.8) and not ECO.in_window("raspberry", 1.5), "малина: лето да, зима нет")
	ok(ECO.in_window("lingon", 1.0) and ECO.in_window("cranberry", 2.5), "брусника под снегом, клюква весной")
	ok(not ECO.in_window("bilberry", 0.6), "черника поздней осенью не плодоносит")

	# --- материалы: природная палитра, без неонов ---
	var worst := 0.0
	for k in ["spruce", "pine", "birch", "leaf", "bush", "larch", "fir", "cedar", "willow", "fern", "alder", "moss"]:
		var m: ShaderMaterial = main.pv.mats[k]
		var lv = m.get_shader_parameter("col_light")
		if lv == null:
			continue
		var l: Color = lv
		worst = maxf(worst, l.g - maxf(l.r, l.b))
		ok(l.g < 0.7, "светлый тон %s не неоновый (g=%.2f)" % [k, l.g])
	for k in ["birch", "leaf", "bush", "larch", "willow", "fern", "rowan", "raspberry"]:
		ok(main.pv.mats[k].get_shader_parameter("col_autumn") != null, "осенний цвет задан: %s" % k)
	# сезонные виды сохраняют цвета после копирования материалов (ShaderMaterial.duplicate() сбрасывал параметры)
	for k in ["fern", "fireweed"]:
		var has := false
		for m: ShaderMaterial in main.pv.season_mats.get(k, []):
			if m.get_shader_parameter("col_light") != null and m.get_shader_parameter("col_dark") != null:
				has = true
		ok(has, "сезонный материал %s сохранил цвета" % k)
	print("NATURE_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
