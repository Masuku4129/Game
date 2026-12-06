extends Node3D
## Сборка игры: атмосфера, мир, лес, КамАЗ, камера, интерфейс, условие финиша.
const WORLD = preload("res://scripts/world.gd")
const FOREST = preload("res://scripts/forest.gd")
const VEH = preload("res://scripts/vehicle.gd")
const HUD = preload("res://scripts/hud.gd")
const ATM = preload("res://scripts/atmosphere.gd")
var world: Node3D
var forest: Node3D
var veh: Node3D
var hud: CanvasLayer
var cam: Camera3D
var _cam_yaw := 0.0
var _cam_pos := Vector3.ZERO
var _done_t := 0.0
var finished := false
var _start_pos := Vector3.ZERO

func _ready() -> void:
	var atm := Node3D.new()
	atm.set_script(ATM)
	add_child(atm)
	world = Node3D.new()
	world.set_script(WORLD)
	add_child(world)
	forest = Node3D.new()
	forest.set_script(FOREST)
	add_child(forest)
	var st: Dictionary = world.route.start
	_start_pos = Vector3(st.x, 0, st.z)
	world.start_at(_start_pos)
	forest.start_at(_start_pos)
	veh = Node3D.new()
	veh.set_script(VEH)
	add_child(veh)
	veh.setup(world, _start_pos, 0.0)
	veh.driving = true
	cam = Camera3D.new()
	cam.fov = 62
	cam.far = 900
	cam.near = 0.15
	add_child(cam)
	cam.make_current()
	_cam_yaw = veh.yaw
	_snap_cam()
	hud = HUD.new()
	add_child(hud)
	hud.reverse_pressed.connect(func(): veh.set_reverse(not veh.reverse))

func _cam_target() -> Vector3:
	return Vector3(veh.position.x, veh.yc + 2.4, veh.position.z)

func _snap_cam() -> void:
	var f := Vector3(-sin(_cam_yaw), 0, -cos(_cam_yaw))
	_cam_pos = _cam_target() - f * 12.0 + Vector3(0, 3.2, 0)
	cam.position = _cam_pos
	cam.look_at(_cam_target() + f * 4.0)

func _process(dt: float) -> void:
	if veh == null:
		return
	veh.set_input(hud.gas, hud.brake, hud.steer)
	world.focus = veh.position
	forest.focus = veh.position
	# камера: плавно следует за курсом, не уходит под землю
	_cam_yaw = lerp_angle(_cam_yaw, veh.yaw, clampf(dt * 2.2, 0.0, 1.0))
	var f := Vector3(-sin(_cam_yaw), 0, -cos(_cam_yaw))
	var want := _cam_target() - f * 12.0 + Vector3(0, 3.4, 0)
	_cam_pos = _cam_pos.lerp(want, clampf(dt * 6.0, 0.0, 1.0))
	var gh: float = world.ground_h(_cam_pos.x, _cam_pos.z)
	_cam_pos.y = maxf(_cam_pos.y, gh + 1.0)
	cam.position = _cam_pos
	cam.look_at(_cam_target() + f * 5.0, Vector3.UP)
	var prog: Vector2 = world.route_progress(veh.position)
	var tp: Vector3 = world.target_pos()
	var dist := Vector2(veh.position.x - tp.x, veh.position.z - tp.z).length()
	hud.show_state(absf(veh.speed) * 3.6, veh.gear, veh.reverse, prog.x, world.total_length(), dist)
	if not finished:
		if dist < 9.0 and absf(veh.speed) < 0.4:
			_done_t += dt
			if _done_t > 1.5:
				finished = true
				veh.driving = false
				hud.message("Точка достигнута!")
		else:
			_done_t = 0.0
