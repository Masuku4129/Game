extends SceneTree
## FPS/draw-call overlay must not clutter ordinary gameplay; PERF enables it for diagnostics.
func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var world = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	# Мир строится по кадрам: ждём конца загрузки (не дольше ~3000 кадров).
	var waited := 0
	while not world.boot_done and waited < 3000:
		await process_frame
		waited += 1
	await process_frame
	var hidden_by_default: bool = not world.fps_lbl.visible
	print("UI_DEBUG_OVERLAY_TEST hidden_by_default=", hidden_by_default)
	world.queue_free()
	quit(0 if hidden_by_default else 1)
