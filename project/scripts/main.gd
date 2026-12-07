extends Node
## «Колея»: загрузка мира → вступление (герой садится в КамАЗ) → езда до контрольной точки.
const START_X := 7.9
const START_Z := 0.0
const SEAT_Y := 0.62
enum St { BOOT, INTRO, DRIVE, FINISH }

var st := St.BOOT
var world: World
var truck: Truck
var cam: Camera3D
var sun: DirectionalLight3D
var hud: Hud
var layer: CanvasLayer
var load_label: Label
var load_bar: ProgressBar
var snd
var hero: Soldier
var props: Props
var tracks: Tracks
var _drive_t := 0.0
var _door_l: Node3D
var _t := 0.0
var cam_yaw := 0.0
var _cam_pos := Vector3.ZERO
var finish_t := 0.0
var free_cam := false
var test_mode := false          # тесты: без вступления
var _boot_t := 0.0
var _last_dec := -1
var cam_off := 0.0
var bot := false                # тесты: управление ботом, ввод HUD игнорируется
var cam_pitch := 45.0
var cam_dist := 12.5
var _f1 := false
var safe := 0                   # 0 — как задумано; 1 — без теней/неба/постобработки; 2 — ещё и без предметов
var _finish_pos := Vector3.ZERO

func _ready() -> void:
	Engine.max_fps = 60
	var prev := Trace.reset()
	Trace.mark("start")
	safe = Trace.safe_level(prev)
	Trace.mark("safe %d" % safe)
	_build_ui()
	Trace.mark("ui")
	_show_prev_crash(prev)
	_build_env()
	Trace.mark("env")
	world = World.new()
	add_child(world)
	world.start()
	tracks = Tracks.new()
	add_child(tracks)
	Trace.mark("world.start")
	var m := Truck.new()
	truck = m
	add_child(truck)
	Trace.mark("truck")
	var model := KamazModel.build()
	if model:
		truck.attach_model(model)
	Trace.mark("model")
	truck.place(START_X, START_Z, 0.0)
	truck.freeze = false
	_load_sound_mode()
	_make_sound()
	Trace.mark("sound")
	cam = Camera3D.new()
	cam.fov = 66.0
	cam.near = 0.12
	cam.far = 520.0
	cam.current = true
	add_child(cam)
	_cam_pos = truck.global_position + Vector3(0, 4.0, 9.0)
	cam.global_position = _cam_pos
	_finish_pos = Vector3(Terrain.TX1, 0.0, Terrain.zc(Terrain.TX1))

const SND_FILES := ["res://scripts/kamaz_sound_taiga.gd", "res://scripts/kamaz_sound.gd"]
var snd_mode := 0               # 0 — звук из «Тайги» (по умолчанию), 1 — новый (бас приглушён)

func _load_sound_mode() -> void:
	if FileAccess.file_exists("user://snd.txt"):
		snd_mode = clampi(int(FileAccess.get_file_as_string("user://snd.txt")), 0, 1)

func _make_sound() -> void:
	if is_instance_valid(snd):
		snd.queue_free()
	var SND = load(SND_FILES[snd_mode])
	snd = SND.new()
	snd.setup(truck)
	hud.sound_label = "Звук: Тайга" if snd_mode == 0 else "Звук: новый"
	hud.queue_redraw()

func _toggle_sound() -> void:
	snd_mode = 1 - snd_mode
	var f := FileAccess.open("user://snd.txt", FileAccess.WRITE)
	if f:
		f.store_string(str(snd_mode))
		f.close()
	_make_sound()

func _show_prev_crash(prev: String) -> void:
	if prev.strip_edges() == "" or prev.contains("drive"):
		return
	var lines := prev.strip_edges().split("\n")
	var l := Label.new()
	l.text = "Прошлый запуск оборвался после этапа: %s\n%s" % [lines[lines.size() - 1], Trace.prev_log_tail()]
	l.add_theme_font_size_override("font_size", 20)
	l.position = Vector2(20, 20)
	l.size = Vector2(1500, 200)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(l)
	get_tree().create_timer(25.0).timeout.connect(l.queue_free)

func _build_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY if safe == 0 else Environment.BG_COLOR
	env.background_color = Color(0.64, 0.68, 0.70)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.40, 0.45, 0.51)
	sm.sky_horizon_color = Color(0.66, 0.70, 0.72)
	sm.ground_horizon_color = Color(0.64, 0.68, 0.70)
	sm.ground_bottom_color = Color(0.60, 0.64, 0.66)
	sm.ground_curve = 0.05
	sm.sky_curve = 0.18
	sm.sun_angle_max = 0.0
	sm.sky_energy_multiplier = 1.0
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	if safe == 0:
		env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if safe == 0 else Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.70, 0.72)
	env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY if safe == 0 else Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.64, 0.68, 0.70)
	env.fog_density = 0.0075
	env.fog_sky_affect = 1.0
	env.fog_aerial_perspective = 0.25
	env.adjustment_enabled = safe == 0
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, 32.0, 0.0)
	sun.light_energy = 0.8
	sun.light_color = Color(0.88, 0.92, 1.0)
	sun.shadow_enabled = safe == 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 38.0
	sun.shadow_blur = 1.6
	sun.light_angular_distance = 1.5
	add_child(sun)

func _build_ui() -> void:
	layer = CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	hud = Hud.new()
	hud.shown = false
	layer.add_child(hud)
	hud.shift_up.connect(func(): if st == St.DRIVE: truck.shift_up())
	hud.shift_down.connect(func(): if st == St.DRIVE: truck.shift_down())
	hud.cam_drag.connect(_on_cam_drag)
	hud.sound_toggle.connect(_toggle_sound)
	var bg := ColorRect.new()
	bg.name = "Load"
	bg.color = Color(0.1, 0.12, 0.12, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	load_label = Label.new()
	load_label.text = "КОЛЕЯ"
	load_label.add_theme_font_size_override("font_size", 96)
	load_label.set_anchors_preset(Control.PRESET_CENTER)
	load_label.position = Vector2(-160, -120)
	bg.add_child(load_label)
	load_bar = ProgressBar.new()
	load_bar.custom_minimum_size = Vector2(520, 14)
	load_bar.set_anchors_preset(Control.PRESET_CENTER)
	load_bar.position = Vector2(-260, 20)
	load_bar.show_percentage = false
	bg.add_child(load_bar)

func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	if not _f1:
		_f1 = true
		Trace.mark("frame1")
	_t += dt
	match st:
		St.BOOT:
			_boot_t += dt
			world.pump(7.0)
			load_bar.value = world.progress() * 100.0
			var dec := int(world.progress() * 10.0)
			if dec != _last_dec:
				_last_dec = dec
				Trace.mark("load %d0%%" % dec)
			if world.ready_all and _boot_t > 0.2:
				layer.get_node("Load").queue_free()
				_begin_intro()
		St.INTRO:
			_intro(dt)
		St.DRIVE:
			_drive(dt)
		St.FINISH:
			_drive(dt)
	if is_instance_valid(snd):
		snd.update(truck, dt)
	if tracks and st == St.DRIVE:
		tracks.update(truck)
	if props and st != St.BOOT:
		props.update(dt, truck.global_position, st == St.FINISH)
	if st != St.INTRO and not free_cam:
		_update_camera(dt)

func _begin_intro() -> void:
	Trace.mark("world.ready")
	st = St.INTRO
	_t = 0.0
	if safe < 2:
		props = Props.new()
		add_child(props)
		props.build()
		Trace.mark("props")
	if test_mode:
		_start_drive()
		return
	hero = Soldier.new()
	hero.build()
	add_child(hero)
	var hx := 3.4
	var hz := -2.55
	hero.position = Vector3(hx, Terrain.H(hx, hz), hz)
	hero.rotation.y = PI / 2.0
	_door_l = truck.model.get_node_or_null("door_l") if truck.model else null

func _unhandled_input(e: InputEvent) -> void:
	if st == St.INTRO and ((e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed) or (e is InputEventKey and e.pressed)):
		if _t < 6.0:
			_t = 6.0

## Вступление (≈6 с): герой подходит к левой двери, садится, дверь закрывается, запускается двигатель
func _intro(dt: float) -> void:
	var hx0 := 3.4
	var hz := -2.55
	var gy := Terrain.H(hx0, hz)
	var t := _t
	var seat := Vector3(7.42, SEAT_Y, -2.95)
	if t < 0.9:
		hero.stand()
		hero.position = Vector3(hx0, gy, hz)
	elif t < 3.2:
		var k := (t - 0.9) / 2.3
		hero.walk(1.4)
		hero.position = Vector3(lerpf(hx0, 6.3, k), gy, hz)
	elif t < 3.7:
		hero.stand()
		hero.position = Vector3(6.3, gy, hz)
	else:
		var k := clampf((t - 3.7) / 1.5, 0.0, 1.0)
		hero.sit_enter() if k < 0.85 else hero.sit()
		var s := smoothstep(0.0, 1.0, k)
		hero.position = Vector3(lerpf(6.3, seat.x, s), lerpf(gy, seat.y, smoothstep(0.3, 1.0, k)), lerpf(hz, seat.z, s))
	if _door_l:
		var open := smoothstep(2.6, 3.5, t) - smoothstep(5.0, 5.7, t)
		_door_l.rotation.y = -1.25 * open
	# камера: общий план спереди-слева → плавный переход в обычную «сзади-сверху»
	var a := Vector3(1.6, 1.5, 0.2)
	var look := Vector3(6.5, 1.25, -2.6)
	if t < 3.0:
		a = a.lerp(Vector3(2.4, 1.6, -0.4), t / 3.0)
	var k2 := smoothstep(5.0, 6.6, t)
	_update_camera(dt)
	var chase_pos := cam.global_position
	var chase_basis := cam.global_transform.basis
	var cam_xf := Transform3D(Basis.looking_at((look - a).normalized(), Vector3.UP), a)
	cam.global_transform = cam_xf.interpolate_with(Transform3D(chase_basis, chase_pos), k2)
	if t > 6.7:
		_start_drive()

func _start_drive() -> void:
	if st == St.DRIVE:
		return
	if hero and truck.model:
		var gt := hero.global_transform
		hero.reparent(truck.model.get_node("body"), false)
		hero.global_transform = gt
		hero.sit()
	if _door_l:
		_door_l.rotation.y = 0.0
	_drive_t = 0.0
	Trace.mark("drive")
	st = St.DRIVE
	truck.enabled = true
	truck.gi = 2
	hud.shown = true
	hud.show_hint("Доедь до контрольной точки", 5.0)

func _drive(dt: float) -> void:
	_drive_t += dt
	if not bot:
		truck.in_steer = hud.steer
		truck.in_gas = hud.gas if (_drive_t > 1.9 or test_mode) else 0.0
	truck.in_brake = hud.brake
	hud.gear_text = truck.gear_name()
	hud.rpm_k = clampf((truck.rpm - 700.0) / 1800.0, 0.0, 1.0)
	if st == St.DRIVE:
		var p := truck.global_position
		if p.x > Terrain.TX1 - 3.0 and absf(Terrain.lat(p.x, p.z)) < 7.0:
			st = St.FINISH
			hud.show_hint("Контрольная точка достигнута", 8.0)
			truck.in_gas = 0.0
	if st == St.FINISH:
		truck.in_gas = 0.0
		truck.in_brake = 0.6
		hud.gas = 0.0

## Орбитальная камера: по умолчанию 45° сверху сзади; палец по свободной части экрана вращает (влево/вправо) и меняет угол (25°…70°)
func _update_camera(dt: float) -> void:
	var tp := truck.global_position
	var heading := -truck.global_transform.basis.z
	var yaw := atan2(heading.x, heading.z)             # направление «вперёд»
	cam_yaw = lerp_angle(cam_yaw, yaw + cam_off, 1.0 - exp(-4.0 * dt))
	var fwd := Vector3(sin(cam_yaw), 0.0, cos(cam_yaw))
	var pr := deg_to_rad(cam_pitch)
	var target := tp + Vector3(0, 1.7, 0) + fwd * 2.0
	var want := target - fwd * (cos(pr) * cam_dist) + Vector3(0, sin(pr) * cam_dist, 0)
	var sp := get_viewport().world_3d.direct_space_state
	var rq := PhysicsRayQueryParameters3D.create(target, want, 1)
	var hit := sp.intersect_ray(rq)
	if not hit.is_empty():
		want = target.lerp(hit.position, 0.88)
	var gy := Terrain.H(want.x, want.z) + 1.0
	want.y = maxf(want.y, gy)
	_cam_pos = _cam_pos.lerp(want, 1.0 - exp(-14.0 * dt))
	cam.global_position = _cam_pos
	cam.look_at(target, Vector3.UP)

func _on_cam_drag(rel: Vector2) -> void:
	cam_off = wrapf(cam_off - rel.x * 0.006, -PI, PI)
	cam_pitch = clampf(cam_pitch + rel.y * 0.12, 25.0, 70.0)
