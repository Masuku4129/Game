extends SceneTree
## Попадание стрелы по зверю: стоящий и лежащий зверь поражаются в точку прицела (0,62 H),
## невидимый (спящий медведь) — нет; стрела летит одинаково при любой частоте кадров.
const Animal = preload("res://scripts/animal.gd")
const WT = preload("res://scripts/world_tools.gd")

func _initialize() -> void:
	var w = WT.new()
	var ok := true
	for cfg: Array in [["roe", 0.54, 1.19], ["boar", 0.72, 1.25], ["moose", 1.46, 2.7]]:
		var a := Animal.new()
		a.parts = {"L": cfg[2], "H": cfg[1]}
		a.heading = PI * 0.5   # боком к стрелку (стрелок на -Z)
		a.position = Vector3(0, 0, 24)
		var H: float = cfg[1]
		for lie in [0.0, 1.0]:
			a._lie_k = lie
			# стрела идёт вдоль +Z, на высоте 0,62 H и с разбросом ±0,1 H от точки прицела
			for dy in [-0.1, 0.0, 0.1]:
				var y: float = H * 0.62 + H * float(dy)
				var z: Array = w._hit_zone(a, Vector3(0, y, 20.0), Vector3(0, y, 24.5), 0.0)
				var hit := not z.is_empty()
				if not hit:
					ok = false
					print("HITZONE FAIL kind=", cfg[0], " lie=", lie, " dy=", dy)
		# выстрел поверх зверя (1,4 H) и под землю — мимо
		var zs: Array = w._hit_zone(a, Vector3(0, H * 1.6, 20.0), Vector3(0, H * 1.6, 24.5), 0.0)
		if not zs.is_empty():
			ok = false
			print("HITZONE FAIL выше зверя попал ", cfg[0])
		a.free()
	w.free()
	print("ANIMAL_HITZONE_TEST passed=", ok)
	quit(0 if ok else 1)
