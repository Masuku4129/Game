extends SceneTree
## Плавность движения зверей: симуляция тикает редко (8–20 Гц), а видимая позиция модели
## должна меняться равномерно каждый кадр, без скачков и застоев.
const AnimalScript = preload("res://scripts/animal.gd")

class Walker extends AnimalScript:
	var v := 2.0
	var turn := 0.0
	func _tick_sim(d: float) -> void:
		position += Vector3(sin(heading), 0.0, cos(heading)) * v * d
		heading += turn * d
		rotation.y = heading

func _initialize() -> void:
	call_deferred("run_test")

func _vis(a: Node3D) -> Vector3:
	return a.position + Basis(Vector3.UP, a.heading) * a.parts["model"].position

func run_test() -> void:
	var bad := 0
	for cfg: Array in [[0.05, 60.0], [0.12, 60.0], [0.12, 30.0], [0.2, 45.0]]:
		var dt_tick: float = cfg[0]
		var fps: float = cfg[1]
		var a := Walker.new()
		root.add_child(a)
		a.parts = {"model": Node3D.new()}
		a.add_child(a.parts["model"])
		a.position = Vector3(5, 0, 5)
		a.turn = 0.8
		var frame := 1.0 / fps
		var acc := 0.0
		var last := _vis(a)
		var last_yaw: float = a.heading + a.parts["model"].rotation.y
		var max_step := 0.0
		var min_step := 99.0
		var max_yaw := 0.0
		var frames := int(fps * 4.0)
		for i in frames:
			acc += frame
			if acc >= dt_tick:
				a.tick(acc)
				acc = 0.0
			if a._pv_dur > 0.0:
				a.pv_step(frame)
			if i > fps * 0.5:
				var cur := _vis(a)
				var st := (cur - last).length()
				max_step = maxf(max_step, st)
				min_step = minf(min_step, st)
				var yaw: float = a.heading + a.parts["model"].rotation.y
				max_yaw = maxf(max_yaw, absf(wrapf(yaw - last_yaw, -PI, PI)))
				last_yaw = yaw
			last = _vis(a)
			last_yaw = a.heading + a.parts["model"].rotation.y
		var expect := a.v * frame
		# без сглаживания шаг в кадр тика равен v*dt_tick, а в остальные кадры 0
		var ok: bool = max_step < expect * 1.6 and min_step > expect * 0.4 and max_yaw < a.turn * frame * 1.6 and max_yaw > a.turn * frame * 0.4
		print("ANIMAL_SMOOTH tick=", dt_tick, " fps=", fps, " step[min,max]=", snapped(min_step, 0.0001), ",", snapped(max_step, 0.0001), " ожидалось=", snapped(expect, 0.0001), " yaw_max=", snapped(max_yaw, 0.0001), " ", "OK" if ok else "FAIL")
		if not ok:
			bad += 1
		a.queue_free()
	quit(1 if bad > 0 else 0)
