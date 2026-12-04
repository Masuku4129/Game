extends SceneTree
## Лёд: звери, туши и вещи стоят на поверхности льда, а не на дне под ним; бобры зимой не работают на воде.
##   godot --headless --script res://tests/ice_stand_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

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
	# вода глубже полуметра
	var spot := Vector2.INF
	var step := 6.0
	var half: float = float(main.SIZE) * 0.5
	var x := -half + 20.0
	while x < half - 20.0 and spot == Vector2.INF:
		var z := -half + 20.0
		while z < half - 20.0:
			if main.water_level(x, z) - main.height(x, z) > 0.6:
				spot = Vector2(x, z)
				break
			z += step
		x += step
	_check(spot != Vector2.INF, "на карте найдена вода глубже 0,6 м")
	if spot != Vector2.INF:
		var wl: float = main.water_level(spot.x, spot.y)
		main.weather.ice = 0.0
		_check(main.stand_y(spot.x, spot.y) < wl - 0.3, "без льда стоят на дне (%.2f < %.2f)" % [main.stand_y(spot.x, spot.y), wl])
		main.weather.ice = 1.0
		_check(absf(main.stand_y(spot.x, spot.y) - wl) < 0.01, "лёд держит: стоят на поверхности льда (%.2f ≈ %.2f)" % [main.stand_y(spot.x, spot.y), wl])
		main.weather.ice = 0.5
		_check(main.stand_y(spot.x, spot.y) < wl - 0.3, "тонкий лёд не держит")
		# туша на льду лежит на поверхности
		main.weather.ice = 1.0
		var hy: float = main.hunt.surface_y(spot.x, spot.y)
		_check(hy >= wl - 0.02, "туша на льду не уходит под воду (%.2f >= %.2f)" % [hy, wl])
		main.weather.ice = 0.0
		_check(main.hunt.surface_y(spot.x, spot.y) < wl - 0.3, "без льда поверхность — дно")
	# бобры: зимой колония не работает
	if main.beavers != null and not main.beavers.colonies.is_empty():
		var c: Dictionary = main.beavers.colonies[0]
		c["phase"] = "rest"
		c["tm"] = 0.0
		main.weather.ice = 1.0
		main.beavers._tick_colony(c, 1.0)
		_check(String(c["phase"]) == "rest" and float(c["tm"]) >= 15.0, "зимой бобры остаются в хатке (фаза %s, tm=%.0f)" % [c["phase"], float(c["tm"])])
	print("ICE_STAND_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
