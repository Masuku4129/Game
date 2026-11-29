extends SceneTree
## Снимки освещения по сезонам и времени суток (xvfb + программный OpenGL):
##   SHOT_DIR=/tmp/light/after LIGHT_CASES=winter_evening,summer_night_water \
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/light_shot.gd
## Случаи: имя -> [день, часы, снег, облачность, осадки, температура].
## Сезон: 12 дней на сезон, день 1 — начало осени (осень 1..12, зима 13..24, весна 25..36, лето 37..48).

const CASES := {
	"winter_evening": [18, 20.68, 1.0, 0.2, 0.0, -19.0],
	"winter_night": [18, 1.0, 1.0, 0.1, 0.0, -22.0],
	"winter_noon": [18, 12.5, 1.0, 0.05, 0.0, -10.0],
	"winter_blizzard": [18, 15.0, 1.0, 0.95, 0.9, -12.0],
	"summer_night_water": [42, 0.7, 0.0, 0.1, 0.0, 14.0],
	"summer_night": [42, 0.7, 0.0, 0.1, 0.0, 14.0],
	"summer_day": [42, 13.0, 0.0, 0.1, 0.0, 22.0],
	"autumn_day": [6, 13.0, 0.0, 0.15, 0.0, 8.0],
	"autumn_cloudy": [6, 14.0, 0.0, 0.9, 0.0, 5.0],
	"autumn_dusk": [6, 18.3, 0.0, 0.2, 0.0, 5.0],
}

var main: Node3D
var out_dir := "/tmp/light/after"
var start_pos := Vector3.ZERO

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out_dir = d
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	start_pos = main.hero.position
	var names := OS.get_environment("LIGHT_CASES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(CASES.keys())
	for n in names:
		await _case(n)
	quit(0)

func _water_spot() -> Vector3:
	var best := Vector3.INF
	var bd := 99.0
	for gx in range(-200, 200, 4):
		for gz in range(-200, 200, 4):
			var h: float = main.height(gx, gz)
			var dep: float = main.WATER_Y - h
			if dep >= 1.4 and dep < bd:
				# вокруг тоже вода, чтобы круг вокруг героя был виден целиком
				var ok := true
				for k in 8:
					var a := TAU * k / 8.0
					if main.height(gx + cos(a) * 4.0, gz + sin(a) * 4.0) > main.WATER_Y - 0.8:
						ok = false
				if ok:
					bd = dep
					best = Vector3(gx, 0, gz)
	return best

func _put_hero(p: Vector3, yaw: float, dist: float, pitch: float = 40.0) -> void:
	p.y = maxf(main.ground_at(p.x, p.z), main.height(p.x, p.z))
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch

func hold_t(c: Array) -> float:
	return c[1]

## Применить погоду и свет сразу, не дожидаясь тиков (кадры в программном GL очень дорогие).
func _settle(t: float) -> void:
	main.t_hours = t
	for i in 40:
		main._update_sky()
	main.weather.apply(main.veg.fade_list, main.pv.fade_list, main.terrain_mat, main.pv.mats["tuft"], main.water_mat)

func _case(n: String) -> void:
	var c: Array = CASES[n]
	var wt = main.weather
	main.day_count = c[0]
	main.t_hours = c[1]
	wt.next_change = 1.0e9
	wt.snow = c[2]
	wt.cloud = c[3]
	wt.t_cloud = c[3]
	wt.precip = c[4]
	wt.t_precip = c[4]
	wt.fogv = 0.0
	wt.t_fog = 0.0
	wt.wind = 0.2
	wt.t_wind = 0.2
	wt.temp = c[5]
	wt.ice = 0.0
	_settle(hold_t(c))
	if n.ends_with("water"):
		var sp := _water_spot()
		print("WATER_SPOT ", sp)
		if sp == Vector3.INF:
			return
		_put_hero(sp, 0.4, 7.0, 38.0)
	else:
		_put_hero(start_pos, 0.6, 9.0, 40.0)
	_settle(hold_t(c))
	await _frames(30 if n.ends_with("water") else 10)
	_settle(hold_t(c))
	await _frames(4)
	var probe := OS.get_environment("LIGHT_PROBE")
	if probe != "":
		# диагностика: заморозить небо и по очереди менять параметры (torch, amb, moon, exp, bright, glow)
		main._sky_timer = 1.0e9
		var k := 0
		for spec in probe.split(";", false):
			for kv in spec.split(",", false):
				var pr := kv.split("=")
				var v := float(pr[1])
				match pr[0]:
					"torch": main.hero.torch.light_energy = v
					"amb": main.env.ambient_light_energy = v
					"moon": main.moon.light_energy = v
					"exp": main.env.tonemap_exposure = v
					"bright": main.env.adjustment_brightness = v
					"glow": main.env.glow_enabled = v > 0.5
					"sun": main.sun.light_energy = v
					"tatt": main.hero.torch.omni_attenuation = v
					"trange": main.hero.torch.omni_range = v
					"sat": main.env.adjustment_saturation = v
			await _frames(5)
			root.get_viewport().get_texture().get_image().save_png("%s/%s_p%d.png" % [out_dir, n, k])
			print("PROBE ", n, " p", k, " ", spec)
			k += 1
		return
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, n])
	print("SHOT ", n, " day_factor=", snappedf(main.day_factor, 0.01), " amb=", snappedf(main.env.ambient_light_energy, 0.01), " sun=", snappedf(main.sun.light_energy, 0.01), " moon=", snappedf(main.moon.light_energy, 0.01), " exp=", snappedf(main.env.tonemap_exposure, 0.01))
