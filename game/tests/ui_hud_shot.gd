extends SceneTree
## Снимок кружков HUD: SHOT_DIR=/tmp/ui xvfb-run -a godot --rendering-driver opengl3 --resolution 2340x1080 --script res://tests/ui_hud_shot.gd
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d == "":
		d = "/tmp/ui"
	DirAccess.make_dir_recursive_absolute(d)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	var h = main.hud
	main.survival = null
	main.hunger = 0.15
	main.warmth = 0.4
	main.thirst = 0.7
	main.health = 0.9
	main.stamina = 0.5
	h.set_chips([["На плоту", Color(0.35, 0.55, 0.7), "raft", -1.0], ["Промокли", Color(0.38, 0.55, 0.72), "wet", 0.55], ["Мёрзнете", Color(0.35, 0.55, 0.85), "cold", 0.4],
		["Кровотечение", Color(0.75, 0.2, 0.18), "bleed", 0.9], ["Перелом ноги", Color(0.7, 0.25, 0.2), "fracture", -1.0], ["Хромота", Color(0.7, 0.4, 0.25), "limp", -1.0],
		["Тяжёлая ноша", Color(0.6, 0.5, 0.35), "heavy", 0.85], ["Вязнете в топи", Color(0.35, 0.42, 0.2), "swamp", 0.5], ["Тонкий лёд", Color(0.5, 0.7, 0.85), "thin_ice", -1.0],
		["Тепло у огня", Color(0.8, 0.45, 0.22), "warm", -1.0], ["В укрытии", Color(0.5, 0.58, 0.38), "shelter", -1.0], ["Творческий режим", Color(0.55, 0.45, 0.75), "creative", -1.0]])
	await _frames(10)
	root.get_viewport().get_texture().get_image().save_png(d + "/hud_rings.png")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = h.rings.circles()[2][0]
	h.rings._gui_input(ev)
	await _frames(6)
	root.get_viewport().get_texture().get_image().save_png(d + "/hud_rings_tap.png")
	print("SHOT ok")
	quit(0)
