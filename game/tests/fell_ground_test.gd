extends SceneTree
## Упавшее дерево лежит на земле: вершина не висит в воздухе, срез (диск) сидит на торце ствола.
##   godot --headless --script res://tests/fell_ground_test.gd

var fails := 0
var main: Node3D
var worst := 0.0
var checked := 0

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
	var W = main.tools_world
	main.weather.ice = 0.0
	var recs: Array = []
	for k in main.tree_grid:
		for rec: Array in main.tree_grid[k]:
			var o: Vector3 = (rec[2] as Transform3D).origin
			if o.y < -100 or W.is_young(rec):
				continue
			var n: Vector3 = main.normal_at(o.x, o.z)
			if n.y < 0.93 and n.y > 0.7 and o.distance_to(main.hero.position) < 400.0:
				recs.append(rec)
	recs.sort_custom(func(a, b): return (a[2] as Transform3D).origin.x + (a[2] as Transform3D).origin.z * 0.37 < (b[2] as Transform3D).origin.x + (b[2] as Transform3D).origin.z * 0.37)
	_check(recs.size() >= 5, "найдены деревья на склонах (%d)" % recs.size())
	var n_tested := 0
	for rec: Array in recs:
		if n_tested >= 40:
			break
		var o: Vector3 = (rec[2] as Transform3D).origin
		var hp := o + Vector3(0.95, 0, 0)
		var f = null
		for hh in 400:
			W.chop_tree(rec, hp, hh)
			f = W.fells.get(int(rec[4]), null)
			if f != null and f.phase != "stand":
				break
		if f == null:
			continue
		var t := 0
		while f.phase == "fall" and t < 4000:
			f.step(0.05)
			t += 1
		if f.phase != "down":
			continue
		n_tested += 1
		# вершина: последняя треть ствола — зазор до земли
		var tip_gap := INF
		for i in range(11, 17):
			var y: float = lerpf(f.notch + 0.15 / f.s, f.H, float(i) / 16.0)
			var p: Vector3 = f._world_y(y)
			var gap: float = p.y - f._r_at(y) * f.s * 0.88 - main.stand_y(p.x, p.z)
			tip_gap = minf(tip_gap, gap)
		worst = maxf(worst, tip_gap)
		print("TREE kind=", f.kind, " ny=%.2f" % main.normal_at(o.x, o.z).y, " th_g=%.2f" % f.th_g, " H=%.1f s=%.2f" % [f.H, f.s], " tip_gap=%.2f" % tip_gap)
		checked += 1
		# срез на торце: после отпиливания бревна диск лежит на оси ствола
		if f.has_logs():
			f.cut_log()
			var cap_w: Vector3 = f.cap.global_transform.origin
			var axis_p: Vector3 = f._world_c(f.clip)
			if false:
				print("CAP off_axis=%.2f center_off=%.2f r=%.2f" % [cap_w.distance_to(f._world_c(f.clip)), f._world_c(f.clip).distance_to(axis_p), f._r_at(f.clip) * f.s])
			_check(cap_w.distance_to(axis_p) < 0.05, "срез по центру сечения ствола (отклонение %.2f м)" % cap_w.distance_to(axis_p))
	_check(checked >= 5, "проверено деревьев: %d" % checked)
	_check(worst < 0.8, "вершина упавшего дерева не висит в воздухе: худший зазор %.2f м" % worst)
	print("FELL_GROUND worst_tip_gap=%.2f checked=%d" % [worst, checked])
	print("FELL_GROUND_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
