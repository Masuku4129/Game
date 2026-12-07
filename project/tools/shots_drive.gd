extends SceneTree
## Едем по грязи ботом и снимаем следы: SHOT_OUT=/tmp/sh godot ... --script res://tools/shots_drive.gd
var main
func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.test_mode = true
	root.add_child(main)
	call_deferred("run")
func run() -> void:
	var g := 0
	while main.st != 2 and g < 8000:
		await process_frame
		g += 1
	var tr: Truck = main.truck
	tr.place(110.0, Terrain.zc(110.0), -PI / 2.0)
	main.hud.shown = true
	tr.enabled = true
	main.bot = true
	tr.gi = 1
	var f := 0
	while f < 900:
		await process_frame
		f += 1
		var pos := tr.global_position
		var ax := pos.x + 14.0
		var to := (Vector3(ax, 0, Terrain.zc(ax)) - Vector3(pos.x, 0, pos.z)).normalized()
		var ang := (-tr.global_transform.basis.z).signed_angle_to(to, Vector3.UP)
		tr.in_steer = clampf(-ang * 2.2, -1.0, 1.0)
		tr.in_gas = 1.0 if f > 60 else 0.0
		if f == 30:
			tr.shift_up()
		if f == 300 and tr.rpm > 1800.0:
			tr.shift_up()
		if f == 600 and tr.rpm > 1800.0:
			tr.shift_up()
		if f == 880:
			main.cam_pitch = 45.0
			main.cam_off = 0.0
		if f == 899:
			root.get_texture().get_image().save_png(OS.get_environment("SHOT_OUT") + "/drive45.png")
			main.cam_pitch = 25.0
			main.cam_off = 0.9
	for i in 30:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_environment("SHOT_OUT") + "/drive25.png")
	print("DONE x=", tr.global_position.x, " v=", tr.speed, " n=", main.tracks._n)
	quit()
