extends SceneTree
## Вода у бобровых плотин без дыр: для сетки точек зоны плотины (u вдоль течения, расстояние до русла < HALF_W)
## полоса воды (beavers.strip_grid) должна покрывать каждую точку (иначе общая гладь в зоне discard-ится и видно дно),
## а river_d шейдера water.gdshader обязан совпадать с main.river_dist (RP.zc/dzc) при любом seed мира.
##   godot --headless --script res://tests/water_coverage_test.gd
const RP := preload("res://scripts/river_path.gd")
const B := preload("res://scripts/beavers.gd")

# порт river_d из shaders/paint/water.gdshader
func _sh_zc(x: float, ph: float) -> float:
	return 70.0 * sin(x / 95.0 + 0.271 + ph) + 20.0 + 18.0 * sin(x / 41.0 + 1.571 + ph * 1.7) + 7.0 * sin(x / 17.0 + 0.672 + ph * 2.3)
func _sh_dz(x: float, ph: float) -> float:
	return 70.0 / 95.0 * cos(x / 95.0 + 0.271 + ph) + 18.0 / 41.0 * cos(x / 41.0 + 1.571 + ph * 1.7) + 7.0 / 17.0 * cos(x / 17.0 + 0.672 + ph * 2.3)
func _sh_river_d(x: float, z: float, ph: float) -> float:
	var d := _sh_dz(x, ph)
	return absf(z - _sh_zc(x, ph)) / sqrt(1.0 + d * d)

func _initialize() -> void:
	var fails := 0
	var pts := 0
	var src := FileAccess.get_file_as_string("res://shaders/paint/water.gdshader")
	if not src.contains("uniform float river_ph") or src.contains("70.0 * sin(p.x / 95.0) - 20.0"):
		print("FAIL: шейдер воды снова использует упрощённую ось реки")
		fails += 1
	for sd in [20261127, 1, 7, 12345, 99991, 424242, 777777]:
		var ph := float(posmod(sd, 1000003)) / 1000003.0 * TAU
		for x in range(-230, 231, 23):
			# совпадение оси реки шейдера и мира
			for dz in [-30.0, -9.0, 0.0, 12.0, 28.0]:
				var z: float = RP.zc(float(x), sd) + dz
				var a := _sh_river_d(float(x), z, ph)
				var b := absf(z - RP.zc(float(x), sd)) / sqrt(1.0 + RP.dzc(float(x), sd) * RP.dzc(float(x), sd))
				if absf(a - b) > 0.01:
					fails += 1
					print("FAIL river_d seed=%d x=%d: shader %.3f world %.3f" % [sd, x, a, b])
			# покрытие зоны полосой
			var cp := Vector3(float(x), 0.0, RP.zc(float(x), sd))
			var t := Vector3(1.0, 0.0, RP.dzc(float(x), sd)).normalized()
			var across := Vector3(-t.z, 0.0, t.x)
			var g := B.strip_grid(cp, t, across, sd)
			var verts: PackedVector3Array = g["verts"]
			var umin := INF
			var umax := -INF
			var vmin := INF
			var vmax := -INF
			for p in verts:
				var d := p - cp
				umin = minf(umin, d.dot(t))
				umax = maxf(umax, d.dot(t))
				vmin = minf(vmin, d.dot(across))
				vmax = maxf(vmax, d.dot(across))
			var bad := 0
			var wx := cp.x - B.UP_LEN - 20.0
			while wx <= cp.x + B.DOWN_LEN + 20.0:
				var zc: float = RP.zc(wx, sd)
				var wz := zc - 60.0
				while wz <= zc + 60.0:
					var u := (wx - cp.x) * t.x + (wz - cp.z) * t.z
					var rd := _sh_river_d(wx, wz, ph)
					if u > -B.UP_LEN and u < B.DOWN_LEN and rd < B.HALF_W:
						pts += 1
						var d2 := Vector3(wx, 0.0, wz) - cp
						var uu := d2.dot(t)
						var vv := d2.dot(across)
						if uu < umin or uu > umax or vv < vmin or vv > vmax:
							bad += 1
					wz += 1.5
				wx += 1.5
			if bad > 0:
				fails += 1
				print("FAIL coverage seed=%d x=%d: точек зоны вне полосы %d" % [sd, x, bad])
	print("WATER_COVERAGE points=", pts, " fails=", fails)
	quit(1 if fails > 0 else 0)
