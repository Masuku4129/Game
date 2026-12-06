extends SceneTree
## Дорога 3 км: длина, брод через реку (мелкий), насыпь через болото, уклоны, время построения.
var fails := 0
func _ok(c: bool, t: String) -> void:
	print(("ok   " if c else "FAIL ") + t)
	if not c:
		fails += 1
func _initialize() -> void:
	var scn: PackedScene = load("res://scenes/main.tscn")
	var m: Node = scn.instantiate()
	root.add_child(m)
	for _i in 600:
		await process_frame
		if m.road != null and m.road.on and m.hero != null and m.vehicle != null:
			break
	await create_timer(1.0).timeout
	var r = m.road
	_ok(r.dense.size() > 2900, "длина дороги %d м" % r.dense.size())
	var maxg := 0.0
	var maxwd := 0.0
	var minh := 99.0
	var maxslope := 0.0
	for i in range(0, r.dense.size() - 6, 3):
		var a: Vector2 = r.dense[i]
		var b: Vector2 = r.dense[i + 3]
		var ha: float = m.ground_at(a.x, a.y)
		var hb: float = m.ground_at(b.x, b.y)
		maxg = maxf(maxg, absf(hb - ha) / 3.0)
		maxwd = maxf(maxwd, m.WATER_Y - ha)
		minh = minf(minh, ha)
		# поперечный уклон на полотне
		var d: Vector2 = (b - a).normalized()
		var nr := Vector2(-d.y, d.x)
		var l: float = m.ground_at(a.x + nr.x * 2.5, a.y + nr.y * 2.5)
		var rr: float = m.ground_at(a.x - nr.x * 2.5, a.y - nr.y * 2.5)
		maxslope = maxf(maxslope, absf(l - rr) / 5.0)
	print("броды: ", r.fords, " насыпи: ", r.banks, " макс.продольный %.2f глубина воды %.2f поперечный %.2f" % [maxg, maxwd, maxslope])
	_ok(maxg < 0.3, "продольный уклон < 0.3 (%.2f)" % maxg)
	_ok(maxwd < 0.7, "вода на дороге мельче 0.7 м (%.2f)" % maxwd)
	_ok(maxslope < 0.35, "поперечный уклон < 0.35 (%.2f)" % maxslope)
	_ok(r.fords >= 1, "есть брод через реку: %d" % r.fords)
	var s: Dictionary = r.at(0)
	var q: Vector2 = s["pos"]
	_ok(m.ground_at(q.x, q.y) > m.WATER_Y + 1.0, "старт на сухом месте")
	print("итого провалов: ", fails)
	quit(fails)
