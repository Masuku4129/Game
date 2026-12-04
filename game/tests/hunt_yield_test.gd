extends SceneTree
## Мех от размера шкуры: чем больше шкура, тем больше «шкур» (и меха) с туши.
##   godot --headless --script res://tests/hunt_yield_test.gd
func _initialize() -> void:
	var H = load("res://scripts/hunt.gd")
	var fails := 0
	var prev := 0
	for L: float in [0.45, 0.8, 1.2, 1.6, 2.0, 2.2]:
		var n: int = H.hide_units(L)
		if n < prev:
			fails += 1
			print("FAIL: шкура длиннее, а шкур меньше (L=%.2f: %d < %d)" % [L, n, prev])
		prev = n
	if H.hide_units(0.45) != 1:
		fails += 1
		print("FAIL: самая мелкая шкура должна давать 1")
	if H.hide_units(2.2) < 5:
		fails += 1
		print("FAIL: самая крупная шкура должна давать не меньше 5 (даёт %d)" % H.hide_units(2.2))
	print("HUNT_YIELD_TEST fails=", fails, " [", H.hide_units(0.6), H.hide_units(1.0), H.hide_units(1.4), H.hide_units(2.0), "]")
	quit(1 if fails > 0 else 0)
