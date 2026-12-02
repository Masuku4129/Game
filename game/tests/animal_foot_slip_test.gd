extends SceneTree
## Скольжение лап: для стоящей на земле лапы скорость относительно тела вдоль хода должна равняться
## скорости зверя (с обратным знаком). Печатает среднюю относительную ошибку по видам и скоростям.
const AnimalScript = preload("res://scripts/animal.gd")
const AM = preload("res://scripts/animal_model.gd")

const STANCE := 0.08
class MockWorld extends Node3D:
	var hero = null
	func ground_at(_x: float, _z: float) -> float:
		return 0.0

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var world := MockWorld.new()
	root.add_child(world)
	var bad := 0
	var lim := 0.3
	for kind: String in ["moose", "lynx", "wolverine", "muskdeer", "hare", "squirrel", "boar", "bear", "tiger"]:
		var sp: Dictionary = AM.SPECIES[kind]
		var res := []
		for f: float in [0.0, 0.5, 1.0]:
			var a := AnimalScript.new()
			world.add_child(a)
			a.kind = kind
			a.main = world
			a.sp = sp
			a.scale_k = 1.0
			a._build(false)
			var walk: float = sp["walk"]
			var run: float = sp["run"]
			var spd := lerpf(walk, run, f)
			a.speed = spd
			a.state = "wander"
			var skel: Skeleton3D = a.parts["skel"]
			var legs: Array = a.parts["def"]["legs"]
			var dt := 1.0 / 60.0
			for i in 120:
				a._animate_rig(dt)
			var series := []
			for i in legs.size():
				series.append([])
			for i in 300:
				a._animate_rig(dt)
				for k in legs.size():
					var bs: Array = legs[k]["b"]
					var g: Transform3D = skel.get_bone_global_pose(bs[bs.size() - 1])
					series[k].append(g.origin)
			var tot := 0.0
			var n := 0
			for k in legs.size():
				var ys := []
				for p: Vector3 in series[k]:
					ys.append(p.y)
				var ymin: float = ys.min()
				var ymax: float = ys.max()
				for i in range(1, series[k].size()):
					var p: Vector3 = series[k][i]
					if p.y < ymin + (ymax - ymin) * STANCE:
						var vz: float = ((series[k][i] as Vector3).z - (series[k][i - 1] as Vector3).z) / dt
						tot += -vz
						n += 1
			var rel := tot / maxf(n, 1) / maxf(spd, 0.01)  # c: скорость лапы назад / скорость тела (1 — нет скольжения)
			res.append("%.1f:%.2f" % [spd, rel])
			if absf(rel - 1.0) > lim and f == 0.0:  # на шагу — строго; на беге (прыжковая фаза) только справочно
				bad += 1
			a.queue_free()
		print("FOOT_SLIP ", kind, " ", res)
	print("ANIMAL_FOOT_SLIP bad=", bad)
	quit(0 if bad == 0 else 1)
