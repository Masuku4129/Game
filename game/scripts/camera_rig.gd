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
var _lead := Vector3.ZERO
var locked := false   # true — жесты камеры отключены (расстановка мебели)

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
		# камера чуть «ведёт» героя вперёд по ходу движения и мягко догоняет, а не прибита к спине
		var hv: Variant = target.get("vel")
		var v3 := hv as Vector3 if hv is Vector3 else Vector3.ZERO
		_lead = _lead.lerp(Vector3(v3.x, 0.0, v3.z) * 0.32, 1.0 - exp(-2.2 * delta))
		position.x = lerpf(position.x, tp.x + _lead.x, 1.0 - exp(-6.5 * delta))
		position.z = lerpf(position.z, tp.z + _lead.z, 1.0 - exp(-6.5 * delta))
		position.y = lerpf(position.y, tp.y, 1.0 - exp(-3.0 * delta))
	_update()

## Камера всегда на заданной дистанции (приближается только пальцами/колёсиком): автоприближения нет.
func _update() -> void:
	var d := distance
	cam.position = Vector3(0, sin(deg_to_rad(pitch)) * d, cos(deg_to_rad(pitch)) * d)
	cam.look_at(global_position + Vector3(0, 1.0, 0), Vector3.UP)

func _unhandled_input(e: InputEvent) -> void:
	if locked:
		return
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
			pitch = 45.0   # вид сверху строго под 45° (концепт «метеостанция»)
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
