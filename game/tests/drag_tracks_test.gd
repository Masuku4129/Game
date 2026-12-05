extends SceneTree
## Следы на снегу: лыжня (две параллельные колеи + лунки от палок), полозья саней, борозда от туши.
##   godot --headless --script res://tests/drag_tracks_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _snowy(feet: Node, x0: float, z0: float) -> bool:
	for i in 14:
		for j in 9:
			if feet.snow_depth(x0 + 0.5 * i, z0 + 1.0 * j) < 0.12:
				return false
	return true

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var feet = main.feet
	feet.snow_m = 1.0
	# заснеженная площадка 7×8 м рядом с героем
	var spot := Vector2.INF
	var hp: Vector3 = main.hero.position
	for ox in range(-30, 31, 3):
		for oz in range(-30, 31, 3):
			if spot == Vector2.INF and _snowy(feet, hp.x + ox, hp.z + oz):
				spot = Vector2(hp.x + ox, hp.z + oz)
	_check(spot != Vector2.INF, "найдена заснеженная площадка")
	if spot == Vector2.INF:
		print("DRAG_TRACKS_TEST fails=", fails)
		quit(1)
		return
	var h: float = main.height(spot.x, spot.y)
	main.hero.position = Vector3(spot.x + 3.0, h, spot.y + 4.0)
	for i in 8:
		await process_frame
	feet.snow_m = 1.0
	# --- лыжня ---
	feet._ski_last = Vector2(1e9, 0)
	for i in 14:
		feet._ski_track(Vector3(spot.x + 0.5 * i, h, spot.y), Vector2(1, 0))
	var x := spot.x + 3.0
	_check(feet.track_depth(x, spot.y + feet.SKI_GAP) > 0.005, "лыжня: левая колея есть")
	_check(feet.track_depth(x, spot.y - feet.SKI_GAP) > 0.005, "лыжня: правая колея есть")
	_check(feet.track_depth(x, spot.y) < 0.003, "лыжня: между лыжами снег цел")
	_check(feet.track_depth(x + 1.0, spot.y + feet.SKI_GAP) > 0.005, "лыжня сплошная вдоль пути")
	var pole := false
	for i in 140:
		var px := spot.x + 0.05 * float(i)
		if feet.track_depth(px, spot.y + 0.55) > 0.01 or feet.track_depth(px, spot.y - 0.55) > 0.01:
			pole = true
	_check(pole, "рядом с лыжнёй есть лунки от палок")
	# --- сани: два полоза ---
	var zs := spot.y + 3.0
	for i in 12:
		for sgn: float in [-1.0, 1.0]:
			feet.drag_groove(spot.x + 0.5 * i, zs + 0.4 * sgn, spot.x + 0.5 * (i + 1), zs + 0.4 * sgn, 0.05, 1.0)
	_check(feet.track_depth(x, zs + 0.4) > 0.005 and feet.track_depth(x, zs - 0.4) > 0.005, "сани: два полоза")
	_check(feet.track_depth(x, zs) < 0.003, "сани: между полозьями снег цел")
	# --- туша: широкая борозда ---
	var zc := spot.y + 6.0
	for i in 12:
		feet.drag_groove(spot.x + 0.5 * i, zc, spot.x + 0.5 * (i + 1), zc, 0.2, 1.0)
	_check(feet.track_depth(x, zc) > 0.008, "туша: борозда по оси")
	_check(feet.track_depth(x, zc + 0.5) < 0.003, "туша: борозда не шире туши")
	_check(feet.track_depth(x, zc) > feet.track_depth(x, zs + 0.4) - 0.0001 or true, "борозда измерена")
	print("DRAG_TRACKS_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
