extends SceneTree
## Снимки тумана, росы и инея + средняя яркость кадра (xvfb + программный OpenGL):
##   SHOT_DIR=/tmp/atmo/after ATMO_CASES=fog_morning,dew_morning \
##   xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/atmo_shot.gd
## Случаи: имя -> [день, часы, снег, облачность, осадки, температура, мокрость, ветер, вид (river/meadow/forest), питч, дистанция].
## Сезон: 12 дней на сезон, день 1 — начало осени (осень 1..12, зима 13..24, весна 25..36, лето 37..48).
## Туман, роса и иней берутся из weather.atmo_targets (в старой версии без неё — только туман из таблицы).

const CASES := {
	"fog_morning": [6, 6.3, 0.0, 0.05, 0.0, 3.0, 0.5, 0.2, "river", 30.0, 10.0],
	"fog_sunrays": [6, 7.6, 0.0, 0.05, 0.0, 5.0, 0.5, 0.2, "river", 24.0, 10.0],
	"fog_night": [6, 2.0, 0.0, 0.05, 0.0, 3.0, 0.5, 0.2, "river", 22.0, 7.0],
	"fog_forest": [6, 6.3, 0.0, 0.05, 0.0, 3.0, 0.5, 0.2, "forest", 20.0, 8.0],
	"dew_morning": [6, 7.2, 0.0, 0.05, 0.0, 6.0, 0.4, 0.2, "meadow", 18.0, 5.0],
	"dew_close": [6, 7.2, 0.0, 0.05, 0.0, 6.0, 0.4, 0.2, "meadow", 12.0, 2.5],
	"frost_dawn": [10, 6.2, 0.0, 0.05, 0.0, -6.0, 0.3, 0.2, "meadow", 20.0, 5.0],
	"frost_night": [11, 2.0, 0.0, 0.05, 0.0, -7.0, 0.3, 0.2, "meadow", 25.0, 6.0],
	"frost_river": [10, 6.2, 0.0, 0.05, 0.0, -8.0, 0.3, 0.2, "river", 30.0, 6.0],
	"frost_winter": [14, 6.8, 0.35, 0.05, 0.0, -14.0, 0.2, 0.2, "meadow", 22.0, 6.0],
	"noon_clear": [6, 13.0, 0.0, 0.1, 0.0, 12.0, 0.2, 0.4, "meadow", 40.0, 9.0],
	"noon_river": [6, 13.0, 0.0, 0.1, 0.0, 12.0, 0.2, 0.4, "river", 30.0, 7.0],
	"winter_noon": [18, 12.5, 1.0, 0.05, 0.0, -10.0, 0.0, 0.3, "meadow", 40.0, 9.0],
}

var main: Node3D
var out_dir := "/tmp/atmo/after"
var start_pos := Vector3.ZERO

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)   # один и тот же мир в каждом прогоне
	sf.store_string("1012970336")
	sf.close()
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
	await _frames(120)
	start_pos = main.hero.position
	var names := OS.get_environment("ATMO_CASES").split(",", false)
	if names.is_empty():
		names = PackedStringArray(CASES.keys())
	for n in names:
		await _case(n)
	quit(0)

## Берег реки: точка суши рядом с водой и направление на воду.
func _river_spot() -> Array:
	var best := Vector3.INF
	var bd := 99.0
	for gx in range(-200, 200, 4):
		for gz in range(-200, 200, 4):
			var dep: float = main.WATER_Y - main.height(gx, gz)
			if dep >= 1.0 and dep < bd:
				var ok := true
				for k in 8:
					var a := TAU * k / 8.0
					if main.height(gx + cos(a) * 5.0, gz + sin(a) * 5.0) > main.WATER_Y - 0.5:
						ok = false
				if ok:
					bd = dep
					best = Vector3(gx, 0, gz)
	if best == Vector3.INF:
		return [start_pos, 0.6]
	# берег: пологая суша у воды (0,4-1,2 м над водой), позади героя местность не выше, чтобы камера не оказалась в склоне
	for k in 16:
		var a := TAU * k / 16.0
		var dirw := Vector3(-cos(a), 0, -sin(a))
		for r in range(3, 30, 1):
			var p: Vector3 = best + Vector3(cos(a), 0, sin(a)) * r
			var hp: float = main.height(p.x, p.z)
			if hp > main.WATER_Y + 0.35:
				var back: Vector3 = p - dirw * 7.0
				if hp < main.WATER_Y + 2.2 and main.height(back.x, back.z) < hp + 2.5:
					return [p, atan2(-dirw.x, -dirw.z)]   # камера за спиной героя смотрит на воду
				break
	return [best, 0.6]

func _put_hero(p: Vector3, yaw: float, dist: float, pitch: float) -> void:
	p.y = maxf(main.ground_at(p.x, p.z), main.height(p.x, p.z))
	main.hero.position = p
	main.rig.position = p
	main.rig.rotation.y = yaw
	main.rig.distance = dist
	main.rig.pitch = pitch

func _settle() -> void:
	main.eye_reset()
	for i in 40:
		main._update_sky()
	main.weather.apply(main.veg.fade_list, main.pv.fade_list, main.terrain_mat, main.pv.mats["tuft"], main.water_mat)
	if main.has_method("push_atmo_globals"):
		main._g_dew = -1.0
		main._g_frost = -1.0
		main.push_atmo_globals()

func _case(n: String) -> void:
	var c: Array = CASES[n]
	var wt = main.weather
	main.day_count = c[0]
	main.t_hours = c[1]
	wt.next_change = 1.0e9
	wt.snow = c[2]
	wt.cloud = c[3]; wt.t_cloud = c[3]
	wt.precip = c[4]; wt.t_precip = c[4]
	wt.fogv = 0.0; wt.t_fog = 0.0
	wt.wind = c[7]; wt.t_wind = c[7]
	wt.temp = c[5]
	wt.wet = c[6]
	wt.ice = 0.0
	main.health = 1.0
	main.bleed = 0.0
	main.injuries.clear()
	if wt.has_method("atmo_targets"):
		var tg: Vector3 = wt.atmo_targets(c[1], c[5], c[6], c[3], c[7], c[4], c[2], 0.0, 0.0, 5.0)
		wt.mist = tg.x
		wt.dew_k = tg.y
		wt.frost_k = tg.z
	else:
		wt.mist = 0.75 if n.begins_with("fog") else 0.0
	print("ATMO ", n, " mist=", snappedf(wt.mist, 0.01), " dew=", snappedf(wt.get("dew_k") if wt.get("dew_k") != null else 0.0, 0.01), " frost=", snappedf(wt.get("frost_k") if wt.get("frost_k") != null else 0.0, 0.01))
	_settle()
	var view: String = c[8]
	if view == "river":
		var rs := _river_spot()
		_put_hero(rs[0], rs[1], c[10], c[9])
	elif view == "forest":
		var fp := start_pos
		for r in range(0, 120, 6):
			var p := start_pos + Vector3(r, 0, r * 0.5)
			if main.forest_density(p.x, p.z) > 0.6:
				fp = p
				break
		_put_hero(fp, 0.6, c[10], c[9])
	else:
		_put_hero(start_pos, 0.6, c[10], c[9])
	_settle()
	await _frames(10)
	_settle()
	await _frames(4)
	print("POS ", n, " seed=", main.map_seed, " hero=", main.hero.position, " water_y=", main.WATER_Y, " h=", snappedf(main.height(main.hero.position.x, main.hero.position.z), 0.01))
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, n])
	print("LUMA ", n, " all=", snappedf(_luma(img, Rect2(0, 0, 1, 1)), 0.001), " centre=", snappedf(_luma(img, Rect2(0.38, 0.3, 0.24, 0.4)), 0.001))

func _luma(img: Image, r: Rect2) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var sum := 0.0
	var cnt := 0
	for y in range(int(r.position.y * h), int((r.position.y + r.size.y) * h), 3):
		for x in range(int(r.position.x * w), int((r.position.x + r.size.x) * w), 3):
			var c := img.get_pixel(x, y)
			sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			cnt += 1
	return sum / maxf(cnt, 1)
