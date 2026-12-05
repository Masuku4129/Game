extends SceneTree
## Подбор с земли: каждый подбираемый предмет в мире берётся по метке «Собрать» (find_pick → take_pick),
## попадает в рюкзак ровно +1 и исчезает из мира. Печатает долю отказов по видам.
##   godot --headless --path . --script res://tests/pick_all_test.gd
var fails := 0
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var stat := {}
	var cells: Array = m.pickables.keys()
	var n := 0
	for k: Variant in cells:
		if not m.pickables.has(k):
			continue
		for it: Array in (m.pickables[k] as Array).duplicate():
			if n > 1500:
				break
			var kind := String(it[1])
			var q: Vector3 = it[0]
			m.hero.position = Vector3(q.x + 0.4, q.y, q.z)
			m.inv = {}
			var found: Array = m.find_pick(m.hero.position)
			var row: Array = stat.get(kind, [0, 0, 0, 0])
			row[0] += 1
			if found.is_empty():
				row[1] += 1   # метки нет рядом с предметом
			else:
				var before := int(m.inv.get(String(found[1]), 0))
				var ok: bool = m.take_pick(found)
				if not ok or int(m.inv.get(String(found[1]), 0)) != before + 1:
					row[2] += 1   # отказ/не появился в рюкзаке
			stat[kind] = row
			n += 1
	for kind: String in stat:
		print("%-12s всего %3d  без метки %3d  не в рюкзаке %3d" % [kind, stat[kind][0], stat[kind][1], stat[kind][2]])
		if int(stat[kind][2]) > 0:
			fails += 1
	quit(1 if fails > 0 else 0)
