extends SceneTree
## Мир 10×10 км (gen_ver 4): чистые функции мира. Этапы 1 и 4 плана (docs/WORLD_10KM_DESIGN.md).
##   godot --headless --script res://tests/world_stream_test.gd
## 1) старые сиды (gen_ver 3) воспроизводятся бит-в-бит (золотые отпечатки tests/golden/world_fp_v3.json);
## 2) gen_ver 4: стартовая область |x|,|z|<=256 совпадает с gen_ver 3;
## 3) детерминизм (два независимых экземпляра дают одно и то же) и непрерывность на стыках чанков 128 м;
## 4) уклоны вне стены края проходимы, стена края — непроходима, высоты конечны на ±5 км;
## 5) воды достаточно: доля точек суши с водой в радиусе 150 м и доля 2-минутных прогулок с водой;
## 6) float-точность на ±5 км.
const FP := preload("res://tests/world_fp_gen.gd")
const MainS := preload("res://scripts/main.gd")
var fails := 0

func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _mk(gv: int, sd: int) -> Node3D:
	var m: Node3D = MainS.new()
	m.map_seed = sd
	m.gen_ver = gv
	m._setup_noise()
	return m

func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	# 1) золото
	var gold: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/golden/world_fp_v3.json"))
	var m3: Node3D = MainS.new()
	for sd in gold:
		var fp: Dictionary = FP.fingerprint(m3, 3, int(sd))
		var g: Dictionary = gold[sd]
		for k in ["h", "f", "l", "w"]:
			_c(absf(float(fp[k]) - float(g[k])) < 0.0002, "gen_ver 3 seed %s: отпечаток %s %f != %f" % [sd, k, float(fp[k]), float(g[k])])
		_c(int(fp["z"]) == int(g["z"]), "gen_ver 3 seed %s: зоны" % sd)
	# 2) стартовая область gen_ver 4 == gen_ver 3
	var seeds := [20261127, 1, 7, 12345, 99991, 424242]
	for sd in seeds:
		var a := _mk(3, sd)
		var b := _mk(4, sd)
		var diff := 0
		for i in 400:
			var x := -256.0 + float((i * 37) % 513)
			var z := -256.0 + float((i * 91) % 513)
			if absf(a.height(x, z) - b.height(x, z)) > 1e-5 or absf(a.forest_density(x, z) - b.forest_density(x, z)) > 1e-5 or a.zone(x, z) != b.zone(x, z) or absf(a.lake_k(x, z) - b.lake_k(x, z)) > 1e-5:
				diff += 1
		_c(diff == 0, "seed %d: стартовая область gen_ver 4 отличается от gen_ver 3 в %d точках" % [sd, diff])
	# 3) детерминизм и непрерывность
	var wa := _mk(4, 777)
	var wb := _mk(4, 777)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var worst_jump := 0.0
	var worst_slope := 0.0
	var steep_over := 0
	var total_slope_pts := 0
	var nan_count := 0
	for i in 3000:
		var x := rng.randf_range(-4600.0, 4600.0)
		var z := rng.randf_range(-4600.0, 4600.0)
		var h: float = wa.height(x, z)
		if is_nan(h) or is_inf(h):
			nan_count += 1
		_c(absf(h - wb.height(x, z)) < 1e-6, "детерминизм height %.1f,%.1f" % [x, z])
		# стык чанка 128 м: две точки по разные стороны границы на 0,05 м
		var bx := roundf(x / 128.0) * 128.0
		var h1: float = wa.height(bx - 0.025, z)
		var h2: float = wa.height(bx + 0.025, z)
		# уступы n_cliff есть и в старом мире (до 20 м отвесно): сравниваем только вне уступов
		if wa.cliff_k(bx - 3.0, z) < 0.02 and wa.cliff_k(bx + 3.0, z) < 0.02:
			worst_jump = maxf(worst_jump, absf(h1 - h2))
		# новые слои на стыке: рельеф, озёра, ручьи — без скачков вообще
		var w0: Vector2 = wa.wf_water(bx - 0.025, z)
		var w1: Vector2 = wa.wf_water(bx + 0.025, z)
		_c(absf(w0.x - w1.x) < 0.02 and absf(w0.y - w1.y) < 0.02, "скачок воды на стыке %.1f,%.1f" % [bx, z])
		_c(absf(wa.wf.relief(bx - 0.025, z, 0.0) - wa.wf.relief(bx + 0.025, z, 0.0)) < 0.05, "скачок рельефа на стыке")
		var e := 1.0
		var sl := Vector2(wa.height(x + e, z) - wa.height(x - e, z), wa.height(x, z + e) - wa.height(x, z - e)).length() / (2.0 * e)
		worst_slope = maxf(worst_slope, sl)
		total_slope_pts += 1
		if sl > 1.0 and wa.cliff_k(x, z) < 0.02:
			steep_over += 1
		# слои: lake_k, zone, forest_density — те же в двух экземплярах
		_c(absf(wa.lake_k(x, z) - wb.lake_k(x, z)) < 1e-6 and wa.zone(x, z) == wb.zone(x, z) and absf(wa.forest_density(x, z) - wb.forest_density(x, z)) < 1e-6, "детерминизм слоёв")
	_c(nan_count == 0, "NaN/inf в высоте")
	_c(worst_jump < 0.25, "разрыв высоты на стыке чанка %.3f" % worst_jump)
	print("WORLD_STREAM worst_jump=%.3f worst_slope=%.2f steep(>1.0)=%d/%d" % [worst_jump, worst_slope, steep_over, total_slope_pts])
	_c(float(steep_over) / float(total_slope_pts) < 0.04, "слишком много непроходимых склонов вне края: %d/%d" % [steep_over, total_slope_pts])
	# 4) стена края
	var wall_ok := 0
	for i in 40:
		var t := rng.randf_range(-4500.0, 4500.0)
		var h_in: float = wa.height(4600.0, t)
		var h_top: float = wa.height(4790.0, t)
		if h_top - h_in > 40.0:
			wall_ok += 1
	_c(wall_ok >= 36, "стена края слабая: %d/40" % wall_ok)
	var max_wall_slope := 0.0
	for xx in range(4700, 4770, 2):
		var s := absf(wa.height(float(xx) + 1.0, 100.0) - wa.height(float(xx) - 1.0, 100.0)) / 2.0
		max_wall_slope = maxf(max_wall_slope, s)
	_c(max_wall_slope > 1.5, "стена края проходима: максимальный уклон %.2f" % max_wall_slope)
	print("WORLD_STREAM wall max_slope=%.2f edge_k(4600)=%.2f edge_k(4800)=%.2f" % [max_wall_slope, wa.edge_k(4600.0, 0.0), wa.edge_k(4800.0, 0.0)])
	# 5) вода
	var land := 0
	var near_water := 0
	var walks := 0
	var walks_water := 0
	var wsum := 0.0
	var samples := 0
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 99
	var water_pts := 0
	var all_pts := 0
	for i in 600:
		var x := rng2.randf_range(-4400.0, 4400.0)
		var z := rng2.randf_range(-4400.0, 4400.0)
		all_pts += 1
		if wa.height(x, z) < -2.05:
			water_pts += 1
			continue
		land += 1
		if _water_within(wa, x, z, 150.0):
			near_water += 1
		# 2-минутная прогулка по прямой ≈ 300 м
		var ang := rng2.randf() * TAU
		var seen := false
		for s in range(0, 301, 60):
			if _water_within(wa, x + cos(ang) * s, z + sin(ang) * s, 150.0):
				seen = true
				break
		walks += 1
		if seen:
			walks_water += 1
	var share_near := float(near_water) / float(maxi(land, 1))
	var share_walk := float(walks_water) / float(maxi(walks, 1))
	print("WORLD_STREAM water_area=%.1f%% near150=%.1f%% walk2min=%.1f%%" % [100.0 * float(water_pts) / float(all_pts), 100.0 * share_near, 100.0 * share_walk])
	_c(share_near > 0.22 and share_near < 0.40, "доля точек с водой в 150 м вне диапазона 22–40%%: %.1f%%" % (100.0 * share_near))
	# 6) float-точность на ±5 км
	var base := 5000.0
	var ulp := 0.0
	var f32 := PackedFloat32Array([base + 0.001])
	ulp = absf(f32[0] - (base + 0.001))
	_c(ulp < 0.001, "float32 на 5 км грубее 1 мм: %f" % ulp)
	print("WORLD_STREAM float_err_5km=%.6f ms=%d fails=%d" % [ulp, Time.get_ticks_msec() - t0, fails])
	quit(1 if fails > 0 else 0)

func _water_within(w: Node3D, x: float, z: float, r: float) -> bool:
	if w.height(x, z) < -2.05:
		return true
	var step := 30.0
	var a := -r
	while a <= r:
		var b := -r
		while b <= r:
			if a * a + b * b <= r * r and w.height(x + a, z + b) < -2.05:
				return true
			b += step
		a += step
	return false
