extends SceneTree
## Кадры вступления: SHOT_OUT=/tmp/sh godot ... --script res://tools/shots_intro.gd
var main
func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	call_deferred("run")
func run() -> void:
	var guard := 0
	while main.st != 1 and guard < 8000:
		await process_frame
		guard += 1
	var marks := [0.6, 1.8, 2.6, 3.4, 4.0, 5.2, 7.0]
	var i := 0
	while i < marks.size() and guard < 20000:
		await process_frame
		guard += 1
		if main._t >= marks[i] or main.st == 2 and main._drive_t >= marks[i] - 4.8:
			root.get_texture().get_image().save_png("%s/intro_%d.png" % [OS.get_environment("SHOT_OUT"), i])
			print("SHOT intro ", i, " t=", main._t, " st=", main.st)
			i += 1
	quit()
