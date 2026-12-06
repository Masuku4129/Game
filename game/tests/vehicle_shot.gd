extends SceneTree
## Снимки КамАЗа в лёгкой сцене-заглушке (ровная земля с бугром): xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/vehicle_shot.gd
class Stub extends Node3D:
	const WATER_Y := -2.0
	var feet = null
	var hero = null
	var blockers := {}
	func ground_at(x: float, z: float) -> float:
		return 0.5 * exp(-((x - 3.0) * (x - 3.0) + (z + 2.0) * (z + 2.0)) / 5.0)
	func ground_normal(_x: float, _z: float) -> Vector3:
		return Vector3.UP
	func blocked(_x, _z, _r, _y = 0.0) -> bool:
		return false
	func world_half() -> float:
		return 500.0
	func _say(_t: String) -> void:
		pass
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.72, 0.78, 0.84)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.75, 0.8)
	e.ambient_light_energy = 0.9
	var env := WorldEnvironment.new()
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.92, 0.94, 0.97)
	ground.material_override = gm
	root.add_child(ground)
	var st := Stub.new()
	root.add_child(st)
	var v = load("res://scripts/vehicle.gd").new()
	st.add_child(v)
	v.setup(st, Vector3(0, 0, 0), 0.0)
	v.broken = false
	var cam := Camera3D.new()
	cam.fov = 42.0
	root.add_child(cam)
	cam.make_current()
	# 1) стоит, дверь водителя открыта, правая закрыта
	v._door_to[0] = 1.0
	v._door_to[1] = 0.0
	for i in 60:
		await process_frame
	var shots := {"a_front34": [Vector3(-10, 4.5, -12), 1], "b_side": [Vector3(-15, 2.4, 0.5), 1], "c_rear34": [Vector3(10, 4, 12), 1], "d_top45": [Vector3(0, 12, 12), 1]}
	for k in shots:
		cam.position = shots[k][0]
		cam.look_at(Vector3(0, 1.6, 0.2))
		for i in 4:
			await process_frame
		get_root().get_texture().get_image().save_png("/tmp/kz/s_%s.png" % k)
	# 2) едем с поворотом: колёса, крен
	v.driving = true
	v.lights_on = false
	v.toggle_lights()
	v._door_to[0] = 0.0
	for i in 200:
		v._in_gas = 1.0
		v._in_brake = 0.0
		v._steer_in = 1.0
		v._step(1.0 / 60.0)
	v._apply_visual(0.0)
	cam.position = v.position + Vector3(-9, 4, -7)
	cam.look_at(v.position + Vector3(0, 1.4, 0))
	for i in 4:
		await process_frame
	get_root().get_texture().get_image().save_png("/tmp/kz/s_e_turn.png")
	var bs := Basis(Vector3.UP, v.yaw)
	cam.position = v.position + bs * Vector3(-3.0, 1.1, -4.6)
	cam.look_at(v.position + bs * Vector3(-0.9, 0.8, -2.3))
	for i in 4:
		await process_frame
	get_root().get_texture().get_image().save_png("/tmp/kz/s_f_wheel.png")
	cam.position = v.position + bs * Vector3(-2.6, 2.8, -6.5)
	cam.look_at(v.position + bs * Vector3(0.0, 2.2, -3.0))
	for i in 4:
		await process_frame
	get_root().get_texture().get_image().save_png("/tmp/kz/s_g_cab.png")
	quit()
