extends SceneTree
## Трясина только в настоящем болоте. Берег (река, озёра, полоса размыва), бобровые плотины, постройки и
## твёрдые полы трясины не имеют; карта глубины для шейдера совпадает с swamp_depth_at; на болоте нет
## обычных трав и кустов. Несколько сидов.
var fails := 0

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	print(("PASS " if ok else "FAIL ") + msg)
	if not ok:
		fails += 1

func _run() -> void:
	var seeds := [1012970336, 4242]
	if OS.get_environment("SEEDS") != "":
		seeds = []
		for s in OS.get_environment("SEEDS").split(","):
			seeds.append(int(s))
	for sd in seeds:
		var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
		sf.store_string(str(sd))
		sf.close()
		var main: Node3D = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		var w := 0
		while not main.boot_done and w < 4000:
			await process_frame
			w += 1
		for i in 5:
			await process_frame
		_seed(main, sd)
		main.queue_free()
		await process_frame
	print("SWAMP_SHORE fails=", fails)
	quit(1 if fails > 0 else 0)

func _seed(main: Node3D, sd: int) -> void:
	var tag := "[сид %d] " % sd
	# 1) берег: у реки (до 26 м от оси) и у озёр топи нет; везде глубина в 0..1.45 и только в зоне болота
	var bank_bad := 0
	var bank_n := 0
	var zone_bad := 0
	var bog: Array = []
	for gx in range(-230, 231, 4):
		for gz in range(-230, 231, 4):
			var d: float = main.swamp_depth_at(gx, gz)
			var rd: float = main.river_dist(gx, gz)
			var near_water: bool = rd < 26.0 or main.lake_k(gx, gz) > 0.0
			if near_water:
				bank_n += 1
				if d > 0.0:
					bank_bad += 1
			if d > 0.0 and (main.zone(gx, gz) != 2 or d > 1.45):
				zone_bad += 1
			if d > 0.22:
				bog.append(Vector2(gx, gz))
	_check(bank_n > 500 and bank_bad == 0, tag + "на берегу трясины нет (%d из %d точек у воды)" % [bank_bad, bank_n])
	_check(zone_bad == 0, tag + "глубина только в зоне болота и не больше 1,45")
	# 2) бобровые плотины и берега вокруг: ровно 0
	var dam_bad := 0
	var dam_n := 0
	for c: Dictionary in main.beavers.colonies:
		for k in 21:
			var p: Vector3 = main.beavers._dam_pt(c, k / 20.0)
			for off in [Vector3.ZERO, c["t"] * 2.0, c["t"] * -2.0, c["across"] * 1.5]:
				dam_n += 1
				if main.swamp_depth_at(p.x + off.x, p.z + off.z) > 0.0:
					dam_bad += 1
	_check(dam_n > 0 and dam_bad == 0, tag + "на плотинах трясины нет (%d из %d точек)" % [dam_bad, dam_n])
	# 3) настоящее болото: если оно есть, глубина там реальная, а под постройкой и на любом твёрдом полу — 0
	if bog.is_empty():
		print("INFO ", tag, "болота глубже 0,22 на этом сиде нет (проверка построек пропущена)")
	else:
		var b: Vector2 = bog[bog.size() / 2]
		var d0: float = main.swamp_depth_at(b.x, b.y)
		_check(d0 > 0.22, tag + "в настоящем болоте трясина есть (%.2f)" % d0)
		var h: float = main.height(b.x, b.y)
		main._add_solid([0, Vector3(b.x, h, b.y), Vector3.ZERO, 2.5, 0.6])   # пол/насыпь
		_check(main.swamp_depth_at(b.x, b.y) == 0.0, tag + "на твёрдом полу посреди болота трясины нет")
		# все постройки лагеря: центр и круги основания
		if main.camp != null:
			var bad_b := 0
			var n_b := 0
			for t: String in main.camp.DEFS.keys():
				var pos := Vector3(b.x + 12.0, main.height(b.x + 12.0, b.y), b.y)
				for c: Vector3 in main.camp.world_circles(t, pos, 0.0):
					n_b += 1
					var before: float = main.swamp_depth_at(c.x, c.y)
					var rec: Dictionary = main.camp.place(t, pos, 0.0)
					if main.swamp_depth_at(c.x, c.y) > 0.0:
						bad_b += 1
					main.camp.remove(rec)
					break
			_check(bad_b == 0, tag + "под всеми постройками (%d видов) на болоте пол твёрдый (плохих %d)" % [n_b, bad_b])
	# 4) карта глубины для шейдера: канал B зоны = глубина/1,45 в вершинах сетки
	var tex: ImageTexture = main.terrain_mat.get_shader_parameter("zone_tex")
	var img := tex.get_image()
	var n: int = img.get_width()
	var step: float = main.SIZE / (n - 1)
	var worst := 0.0
	var cnt := 0
	for iz in range(0, n, 7):
		for ix in range(0, n, 7):
			var x: float = ix * step - main.SIZE * 0.5
			var z: float = iz * step - main.SIZE * 0.5
			var want: float = clampf(main.swamp_depth_at(x, z) / 1.45, 0.0, 1.0) if main.zone(x, z) == 2 else 0.0
			var got: float = img.get_pixel(ix, iz).b
			# погода на момент сборки карты и сейчас может чуть отличаться
			worst = maxf(worst, absf(got - want))
			cnt += 1
	_check(worst < 0.25, tag + "карта глубины совпадает с swamp_depth_at (макс. расхождение %.2f по %d узлам)" % [worst, cnt])
	# 5) растительность: на болоте нет обычных трав, кустов и цветов
	var veg_bad := 0
	var rg := RandomNumberGenerator.new()
	rg.seed = sd
	var zs := 0
	for gx in range(-230, 231, 6):
		for gz in range(-230, 231, 6):
			if main.zone(gx, gz) != 2:
				continue
			zs += 1
			for kind in ["grass", "under", "fern"]:
				if main._accept(kind, gx, gz, rg):
					veg_bad += 1
					print("  bad ", kind, " ", gx, " ", gz)
			for rule in ["e_bush", "e_fern", "e_ravine_fern", "e_raspberry", "e_flower", "e_bilberry", "e_lingon"]:
				for i in 3:
					if main.eco.accept(rule, gx, gz, rg):
						veg_bad += 1
						print("  bad ", rule, " ", gx, " ", gz, " zone ", main.zone(gx, gz))
	_check(veg_bad == 0, tag + "на болоте (%d точек) нет обычной травы, кустов, цветов (нарушений %d)" % [zs, veg_bad])
