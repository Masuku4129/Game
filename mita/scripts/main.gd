extends Node3D
## Сцена: площадь Домира в Эрниоле, Мита, изометрическая камера 45°, мрачный свет.

const Mita = preload("res://scripts/mita.gd")
const Plaza = preload("res://scripts/plaza.gd")
const Joy = preload("res://scripts/joystick.gd")

const CAM_PITCH := 45.0
const CAM_YAW := 28.0     # лёгкий поворот: видны две плоскости фасадов

var plaza: Node3D
var mita: Node3D
var cam: Camera3D
var joy: Control
var cam_size := 13.0
var focus_y := 1.0
var hint: Label

func _ready() -> void:
	_setup_input()
	_environment()
	plaza = Plaza.new()
	add_child(plaza)
	mita = Mita.new()
	mita.position = Vector3(0, 0, 14)
	mita.heading = PI
	mita.world = plaza
	add_child(mita)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = cam_size
	cam.near = 1.0
	cam.far = 240.0
	cam.rotation = Vector3(-deg_to_rad(CAM_PITCH), deg_to_rad(CAM_YAW), 0.0)
	add_child(cam)
	mita.cam_yaw = deg_to_rad(CAM_YAW)
	_ui()
	_follow(1.0)
	if OS.get_environment("MITA_SHOT") != "":
		_shot_run()

func _setup_input() -> void:
	var map := {"mv_l": [KEY_A, KEY_LEFT], "mv_r": [KEY_D, KEY_RIGHT], "mv_u": [KEY_W, KEY_UP], "mv_d": [KEY_S, KEY_DOWN], "run": [KEY_SHIFT]}
	for a in map:
		InputMap.add_action(a)
		for k in map[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
	for p in [["mv_l", JOY_AXIS_LEFT_X, -1.0], ["mv_r", JOY_AXIS_LEFT_X, 1.0], ["mv_u", JOY_AXIS_LEFT_Y, -1.0], ["mv_d", JOY_AXIS_LEFT_Y, 1.0]]:
		var ja := InputEventJoypadMotion.new()
		ja.axis = p[1]
		ja.axis_value = p[2]
		InputMap.action_add_event(p[0], ja)
	var jb := InputEventJoypadButton.new()
	jb.button_index = JOY_BUTTON_A
	InputMap.action_add_event("run", jb)

func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.015, 0.025, 0.06)
	sm.sky_horizon_color = Color(0.09, 0.11, 0.18)
	sm.ground_bottom_color = Color(0.03, 0.03, 0.05)
	sm.ground_horizon_color = Color(0.09, 0.11, 0.18)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.32, 0.40)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.07, 0.09, 0.14)
	env.fog_density = 0.006
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.85
	env.adjustment_contrast = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-52, -35, 0)
	moon.light_color = Color(0.72, 0.78, 0.95)
	moon.light_energy = 1.0
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 70.0
	add_child(moon)

func _ui() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	joy = Joy.new()
	cl.add_child(joy)
	hint = Label.new()
	hint.text = "WASD / стрелки / стик — идти    Shift — бежать    колесо — масштаб"
	hint.position = Vector2(24, 18)
	hint.add_theme_font_size_override("font_size", 20)
	hint.modulate = Color(1, 1, 1, 0.55)
	cl.add_child(hint)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_size = clampf(cam_size - 1.0, 7.0, 26.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_size = clampf(cam_size + 1.0, 7.0, 26.0)

var test_input := Vector2.ZERO
var test_active := false

func _physics_process(_d: float) -> void:
	var v := Input.get_vector("mv_l", "mv_r", "mv_u", "mv_d", 0.15)
	if joy.value.length() > 0.05:
		v = joy.value
	if test_active:
		v = test_input
	mita.input_dir = v
	mita.want_run = Input.is_action_pressed("run")

func _process(delta: float) -> void:
	cam.size = lerpf(cam.size, cam_size, 1.0 - exp(-6.0 * delta))
	_follow(1.0 - exp(-5.0 * delta))

func _follow(k: float) -> void:
	var target := mita.global_position + Vector3(0, focus_y, 0)
	var back := cam.basis * Vector3(0, 0, 60.0)
	var want := target + back
	cam.global_position = cam.global_position.lerp(want, k)

# ---------- режим скриншотов для проверки без экрана ----------

func _shot_run() -> void:
	var out := OS.get_environment("MITA_SHOT")
	test_active = true
	mita.position = Vector3(-6, 0, 12)
	mita.heading = 0.49
	cam_size = 2.6
	await get_tree().create_timer(2.0).timeout
	_save(out + "_front.png")
	mita.heading = -2.4
	mita.vel = Vector3.ZERO
	await get_tree().create_timer(0.6).timeout
	_save(out + "_back.png")
	# разгон вправо по экрану: кадры 0.3 / 0.9 / 2.0 с
	test_input = Vector2(1, 0)
	var t0 := Time.get_ticks_msec()
	for stamp in [0.35, 0.9, 2.2]:
		while (Time.get_ticks_msec() - t0) / 1000.0 < stamp:
			await get_tree().process_frame
		print("T=", stamp, " speed=", snappedf(mita.speed, 0.01), " pitch=", snappedf(mita.pose.get("lean_pitch"), 0.001), " anim=", mita.cur_anim)
		await _save(out + "_acc%d.png" % int(stamp * 100))
	# торможение
	test_input = Vector2.ZERO
	t0 = Time.get_ticks_msec()
	for stamp in [0.3, 1.2]:
		while (Time.get_ticks_msec() - t0) / 1000.0 < stamp:
			await get_tree().process_frame
		print("STOP T=", stamp, " speed=", snappedf(mita.speed, 0.01), " pitch=", snappedf(mita.pose.get("lean_pitch"), 0.001), " anim=", mita.cur_anim)
		await _save(out + "_stop%d.png" % int(stamp * 100))
	get_tree().quit()

func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)
