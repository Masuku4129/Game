extends SceneTree
## Автопрохождение: ведёт КамАЗ по маршруту (ключевые точки колеи) и пишет скорость, прогресс и кадры.
func _initialize(): call_deferred("_run")
func _run():
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	var route: Dictionary = m.world.route
	var pts := []
	for p in route.highway.slice(0, int(route.junction_s / 2.0)): pts.append(Vector2(p[0], p[1]))
	for p in route.track: pts.append(Vector2(p[0], p[1]))
	var idx := 0
	var ks := OS.get_environment("KSTART")
	if ks != "":
		idx = int(ks)
		var q: Vector2 = pts[idx]; var q2: Vector2 = pts[idx + 3]
		m.veh.position = Vector3(q.x, 0, q.y)
		m.veh.yaw = atan2(-(q2.x - q.x), -(q2.y - q.y))
		m.world.start_at(m.veh.position)
		m.veh.yc = m.world.ground_h(q.x, q.y)
		m.veh._settle()
	var t := 0.0
	var shots := {2.0: "shot_" + OS.get_environment("KSTART")}
	var done := {}
	var last_log := 0.0
	while t < float(OS.get_environment("KT") if OS.get_environment("KT") != "" else "420") and not m.finished:
		await physics_frame
		t += 1.0 / 60.0
		var v = m.veh
		var pos: Vector2 = Vector2(v.position.x, v.position.z)
		while idx < pts.size() - 1 and pos.distance_to(pts[idx]) < 9.0: idx += 1
		var tg: Vector2 = pts[mini(idx + 2, pts.size() - 1)]
		var fwd := Vector2(-sin(v.yaw), -cos(v.yaw))
		var to: Vector2 = (tg - pos).normalized()
		var ang := fwd.angle_to(to)
		var spd_t := 5.0 if idx > 280 else 9.0
		var dist: float = Vector2(m.world.target_pos().x, m.world.target_pos().z).distance_to(pos)
		var gas := 1.0 if (v.speed < spd_t and dist > 12.0) else 0.0
		var br := 1.0 if dist < 12.0 and v.speed > 1.0 else 0.0
		m.hud.gas = 0.0; 
		v.set_input(gas, br, clampf(ang * 2.0, -1, 1))
		m.hud.steer = 0.0
		m._process(1.0 / 60.0)
		m.hud.gas = 0.0
		v.set_input(gas, br, clampf(ang * 2.0, -1, 1))
		for k in (shots.keys() if DisplayServer.get_name() != "headless" else []):
			if t >= k and not done.has(k):
				done[k] = true
				for i in 2: await process_frame
				root.get_viewport().get_texture().get_image().save_png("/tmp/work/%s.png" % shots[k])
		if t - last_log >= 20.0:
			last_log = t
			print("t=%3d  v=%4.1f км/ч  перед. %d  idx %d/%d  до цели %4d м  mud=%.2f sl=%.2f ruts=%.2f rpm=%d slip=%.2f stuck=%s sink=%.2f fres=%d freq=%d" % [t, absf(v.speed) * 3.6, v.gear, idx, pts.size(), dist, m.world.mud_at(v.position.x, v.position.z), m.world.ground_n(v.position.x, v.position.z).z, m.world.rut_at(v.position.x, v.position.z), v.rpm, Array(v._slip).max(), v.stuck, Array(v._sink).max(), v.dbg_fres, v.dbg_freq])
	print("итог: t=%.1f финиш=%s" % [t, m.finished])
	quit()
