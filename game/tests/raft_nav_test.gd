extends SceneTree
## Управляемость плота у реальных берегов (воспроизведение жалобы «прижимает к берегу, не поплыть»).
##   RAFT_SEED=123456 godot --headless --path . --script res://tests/raft_nav_test.gd
## Для набора стартовых позиций у берега × курсы корпуса × 8 направлений джойстика × cam_yaw × с шестом/без ×
## dt 1/30 и 1/60 × ветер/течение: плот должен поплыть туда, куда указывает джойстик (или скользить вдоль берега).
## Плюс случайное блуждание 40 с и отплытие из любого места, где плот оказался. Метрика: доля успехов (нужно 100%).

var fails := 0
var main: Node3D
var hero
var raft
const MIN_D := 0.4

func _initialize() -> void:
	var sd := OS.get_environment("RAFT_SEED")
	if sd == "":
		sd = "1012970336"
	OS.set_environment("SAVE_AUTO", "new")
	var sf := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	sf.store_string(sd)
	sf.close()
	call_deferred("_run")

func _old_ok(p: Vector2, yw: float) -> bool:
	var f := Vector2(sin(yw), cos(yw))
	var r := Vector2(f.y, -f.x)
	for c: Vector2 in [p, p + f * 1.25 + r * 0.95, p + f * 1.25 - r * 0.95, p - f * 1.25 + r * 0.95, p - f * 1.25 - r * 0.95]:
		if raft.depth_at(c.x, c.y) < MIN_D or main.blocked(c.x, c.y, 0.25):
			return false
	return true

func _wet(p: Vector2, extra: float) -> bool:
	return raft.depth_at(p.x, p.y) >= MIN_D + extra and not main.blocked(p.x, p.y, 0.25)

## Направление свободно: полоса шириной ±0.9 на 3,2 м без мели.
func _open(p: Vector2, u: Vector2) -> bool:
	var n := Vector2(-u.y, u.x)
	var s := 0.5
	while s <= 3.2:
		for o in [-0.9, 0.0, 0.9]:
			if not _wet(p + u * s + n * o, 0.1):
				return false
		s += 0.35
	return true

func _run() -> void:
	var w := 0
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	hero = main.hero
	raft = main.raft
	hero.set_process(false)
	raft.set_process(false)
	main.creative_mode = false
	main.weather.ice = 0.0
	main.weather.next_change = 1.0e9
	hero.state = "walk"
	var spots := _spots(int(OS.get_environment("RAFT_N") if OS.get_environment("RAFT_N") != "" else "20"))
	print("RAFTNAV seed=", main.map_seed, " стартовых позиций: ", spots.size())
	_check(spots.size() > 5, "найдены позиции у берега")
	var tot := 0
	var good := 0
	var bad: Array = []
	var slide_tot := 0
	var slide_good := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for sp: Vector2 in spots:
		for yw: float in [0.0, 1.9, 4.1]:
			if not _old_ok(sp, yw):
				continue
			for k in 8:
				var cy := rng.randf_range(0.0, TAU) if k % 2 == 0 else float(k) * 0.7
				var a := TAU * float(k) / 8.0 + 0.2
				var jv := Vector2(sin(a), -cos(a))      # джойстик (экранные оси)
				var wd := Vector3(jv.x, 0.0, jv.y).rotated(Vector3.UP, cy)
				var u := Vector2(wd.x, wd.z).normalized()
				var pole: bool = (k % 4) < 2
				var dt := 1.0 / 30.0 if (k % 3) == 0 else 1.0 / 60.0
				var open := _open(sp, u)
				var near_open := false
				if not open:
					for q in 12:
						var uu := u.rotated(deg_to_rad(-75.0 + 150.0 * float(q) / 11.0))
						if _open(sp, uu):
							near_open = true
							break
				if not open and not near_open:
					continue
				var r := _go(sp, yw, jv, cy, pole, dt, 6.0, rng.randf_range(0.0, 1.0), rng.randf_range(0.0, TAU))
				var along: float = (r["end"] - sp).dot(u)
				var moved: float = r["maxd"]    # скользит туда-обратно по берегу — не залип: берём максимальный отход
				if open:
					tot += 1
					if along >= 1.5 and r["bad"] == 0:
						good += 1
					else:
						bad.append("open pos=%s yaw=%.1f dir=%.0f° pole=%s dt=%.3f along=%.2f bad=%d" % [sp, yw, rad_to_deg(u.angle()), pole, dt, along, r["bad"]])
				else:
					slide_tot += 1
					if moved >= 0.75 and r["bad"] == 0:
						slide_good += 1
					else:
						bad.append("slide pos=%s yaw=%.1f dir=%.0f° pole=%s dt=%.3f moved=%.2f bad=%d jv=%s cy=%.3f" % [sp, yw, rad_to_deg(u.angle()), pole, dt, moved, r["bad"], jv, cy])
	print("RAFTNAV отплытие: ", good, "/", tot, "  скольжение: ", slide_good, "/", slide_tot)
	for i in mini(bad.size(), 12):
		print("  FAIL-case ", bad[i])
	_check(good == tot, "доля успешных отплытий %d/%d" % [good, tot])
	_check(slide_good == slide_tot, "скольжение вдоль берега %d/%d" % [slide_good, slide_tot])
	_wander(spots, rng)
	print("raft_nav_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## Позиции у берега: вода 0.5–2 м, где-то в 3 м есть мель; равномерно по карте.
func _spots(n: int) -> Array:
	var c: Array = []
	for xi in range(-230, 230, 3):
		for zi in range(-230, 230, 3):
			var p := Vector2(float(xi), float(zi))
			var d: float = raft.depth_at(p.x, p.y)
			if d < 0.55 or d > 2.0 or main.lake_k(p.x, p.y) > 0.9:
				continue
			var shore := false
			for a in 8:
				var q := p + Vector2(cos(a * PI / 4.0), sin(a * PI / 4.0)) * 2.6
				if raft.depth_at(q.x, q.y) < 0.1:
					shore = true
					break
			if shore and _old_ok(p, 0.0):
				c.append(p)
	var out: Array = []
	if c.is_empty():
		return out
	var step := maxf(1.0, float(c.size()) / float(n))
	var i := 0.0
	while int(i) < c.size() and out.size() < n:
		out.append(c[int(i)])
		i += step
	return out

## Один прогон: возвращает {end, bad}; bad — сколько раз центр оказался на суше (проникновение).
func _go(sp: Vector2, yw: float, jv: Vector2, cy: float, pole: bool, dt: float, secs: float, wind: float, wang: float) -> Dictionary:
	raft.has = true
	raft.boarded = true
	raft._boarding = false
	raft.moored = false
	hero.on_raft = true
	raft.pos = Vector3(sp.x, main.water_level(sp.x, sp.y), sp.y)
	raft.yaw = yw
	raft.vel = Vector2.ZERO
	if "vrel" in raft:
		raft.vrel = Vector2.ZERO
	main.inv["bog_pole"] = 1 if pole else 0
	main.weather.wind = wind
	main.weather.wind_angle = wang
	hero.cam_yaw = cy
	hero.move_vec = jv
	var bad := 0
	var maxd := 0.0
	for i in int(secs / dt):
		main.stamina = 1.0
		raft.hero_tick(dt)
		maxd = maxf(maxd, Vector2(raft.pos.x, raft.pos.z).distance_to(sp))
		if raft.depth_at(raft.pos.x, raft.pos.z) < 0.15:
			bad += 1
	hero.move_vec = Vector2.ZERO
	return {"end": Vector2(raft.pos.x, raft.pos.z), "bad": bad, "maxd": maxd}

## Блуждание: случайный джойстик 40 с, затем из полученного места — отплытие во все 8 сторон, где вода открыта.
func _wander(spots: Array, rng: RandomNumberGenerator) -> void:
	var tot := 0
	var good := 0
	var stuck_cases: Array = []
	for si in mini(spots.size(), 10):
		var sp: Vector2 = spots[si]
		for run in 3:
			raft.has = true
			raft.boarded = true
			hero.on_raft = true
			raft.moored = false
			raft.pos = Vector3(sp.x, main.water_level(sp.x, sp.y), sp.y)
			raft.yaw = rng.randf_range(0.0, TAU)
			raft.vel = Vector2.ZERO
			if "vrel" in raft:
				raft.vrel = Vector2.ZERO
			main.inv["bog_pole"] = run % 2
			main.weather.wind = 1.0
			main.weather.wind_angle = rng.randf_range(0.0, TAU)
			hero.cam_yaw = rng.randf_range(0.0, TAU)
			var jv := Vector2.ZERO
			var t := 0.0
			var dt := 1.0 / 45.0
			while t < 40.0:
				if fmod(t, 2.0) < dt:
					var a := rng.randf_range(0.0, TAU)
					jv = Vector2(cos(a), sin(a)) * rng.randf_range(0.5, 1.0)
				hero.move_vec = jv
				main.stamina = 1.0
				raft.hero_tick(dt)
				t += dt
			hero.move_vec = Vector2.ZERO
			var here := Vector2(raft.pos.x, raft.pos.z)
			var yw: float = raft.yaw
			for k in 8:
				var u := Vector2(cos(TAU * k / 8.0), sin(TAU * k / 8.0))
				if not _open(here, u):
					continue
				tot += 1
				hero.cam_yaw = 0.0
				var jv2 := Vector2(u.x, u.y)       # cam_yaw = 0: move_vec = мировое направление
				var r := _go(here, yw, jv2, 0.0, run % 2 == 0, 1.0 / 40.0, 6.0, 0.5, 1.0)
				if (r["end"] - here).dot(u) >= 1.5:
					good += 1
				else:
					stuck_cases.append("here=%s dir=%d° along=%.2f" % [here, k * 45, (r["end"] - here).dot(u)])
	print("RAFTNAV после блуждания отплыть: ", good, "/", tot)
	for i in mini(stuck_cases.size(), 8):
		print("  STUCK ", stuck_cases[i])
	_check(good == tot, "после блуждания залипли: %d/%d" % [good, tot])
	hero.on_raft = false
	raft.boarded = false
