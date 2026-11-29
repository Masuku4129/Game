extends Node3D
## Изометрическая камера под 45°: следует за героем; палец вне джойстика вращает,
## два пальца приближают и вращают; вверх-вниз — наклон 25–45°.

var pitch := 45.0
var distance := 12.0
var target: Node3D
var touches := {}
var last_pinch := 0.0
var last_angle := 0.0
var cam := Camera3D.new()

func _ready() -> void:
	cam.fov = 45.0
	cam.near = 0.5
	cam.far = 150.0
	add_child(cam)
	_update()

func _process(delta: float) -> void:
	if target != null:
		# по горизонтали — плотно за героем, по высоте — мягко, чтобы не дёргало на кочках и прыжках
		var tp: Vector3 = target.position
		position.x = lerpf(position.x, tp.x, 1.0 - exp(-9.0 * delta))
		position.z = lerpf(position.z, tp.z, 1.0 - exp(-9.0 * delta))
		position.y = lerpf(position.y, tp.y, 1.0 - exp(-3.0 * delta))
	_update()

## Фактическая дистанция: камера приближается к герою, если между ними склон, скала или ствол.
var _eff := -1.0
const MIN_DIST := 4.0
const RAY_STEPS := 18

func _free_distance(world: Node, want: float) -> float:
	if world == null:
		return want
	var sp := sin(deg_to_rad(pitch))
	var cp := cos(deg_to_rad(pitch))
	var yaw := Basis(Vector3.UP, rotation.y)
	var head := global_position + Vector3(0, 1.2, 0)
	var dir: Vector3 = yaw * Vector3(0, sp, cp)
	var ok := want
	for i in range(1, RAY_STEPS + 1):
		var d := want * float(i) / float(RAY_STEPS)
		var q: Vector3 = global_position + dir * d
		q.y += 0.0
		var margin := 0.45
		var ground: float = world.ground_at(q.x, q.z)
		var solid: float = world.solid_top(q.x, q.z)
		var hit: bool = q.y < ground + margin or q.y < solid + margin
		if not hit and q.y < ground + 1.6 and d > 2.0 and world.blocked(q.x, q.z, 0.25):
			hit = true
		if hit:
			ok = maxf(MIN_DIST, want * float(i - 1) / float(RAY_STEPS) - 0.35)
			break
	return ok

func _update() -> void:
	var want := distance
	var w: Node = target.get("main") if target != null else null
	var free := _free_distance(w, want)
	if _eff < 0.0:
		_eff = free
	var dt := get_process_delta_time()
	# к герою — быстро (чтобы стена не успела закрыть экран), обратно — плавно
	_eff = lerpf(_eff, free, 1.0 - exp(-(22.0 if free < _eff else 3.5) * dt))
	var d := minf(_eff, want)
	cam.position = Vector3(0, sin(deg_to_rad(pitch)) * d, cos(deg_to_rad(pitch)) * d)
	cam.look_at(global_position + Vector3(0, 1.0, 0), Vector3.UP)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			touches[e.index] = e.position
		else:
			touches.erase(e.index)
		if touches.size() == 2:
			var p: Array = touches.values()
			last_pinch = p[0].distance_to(p[1])
			last_angle = (p[1] - p[0]).angle()
	elif e is InputEventScreenDrag:
		touches[e.index] = e.position
		if touches.size() == 1:
			rotation.y -= e.relative.x * 0.006
			# вверх-вниз пальцем — наклон камеры от 25° до 45°
			pitch = clampf(pitch + e.relative.y * 0.08, 25.0, 45.0)
		elif touches.size() == 2:
			var p: Array = touches.values()
			var d: float = p[0].distance_to(p[1])
			var a: float = (p[1] - p[0]).angle()
			if last_pinch > 0.0:
				distance = clampf(distance * last_pinch / d, 6.0, 16.0)
			rotation.y -= a - last_angle
			last_pinch = d
			last_angle = a
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(6.0, distance * 0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(16.0, distance * 1.1)
