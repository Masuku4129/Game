extends SceneTree
## Замер «естественной» скорости земли у клипов Walk/Gallop моделей Quaternius (roe/deer/wolf/fox):
## стопа (IK-цель FF/FFB) в фазе опоры идёт назад со скоростью клипа (м/с с учётом масштаба модели).
## Для сравнения печатается игровая скорость вида. Запуск: godot --headless --script res://tests/animal_quat_stride_probe.gd
const SK = preload("res://scripts/skin.gd")
const AM = preload("res://scripts/animal_model.gd")

func _initialize() -> void:
	await process_frame
	for kind in ["roe", "deer", "wolf", "fox"]:
		var cfg: Dictionary = SK.ANIMALS[kind]
		var root := Node3D.new()
		get_root().add_child(root)
		var r: Dictionary = SK.build_animal(root, kind, 1.0, false)
		var model: Node3D = r["model"]
		var ap: AnimationPlayer = r["ap"]
		var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		var sc: float = cfg["scale"]
		var feet := []
		for nm in ["FF.L", "FF.R", "FFB.L", "FFB.R"]:
			feet.append(sk.find_bone(nm))
		for clip in ["Walk", "Gallop"]:
			var a := SK.find_anim(ap, [clip])
			var an: Animation = ap.get_animation(a)
			ap.play(a)
			ap.speed_scale = 1.0
			ap.seek(0.0, true)
			ap.advance(0.0)
			var N := 120
			var Z := []
			var Y := []
			for k in 4:
				Z.append([])
				Y.append([])
			for i in N:
				ap.advance(an.length / N)
				for k in 4:
					var p: Vector3 = sk.global_transform * sk.get_bone_global_pose(feet[k]).origin
					Z[k].append(p.z)
					Y[k].append(p.y)
			var vs := []
			for k in 4:
				var ymin := 9e9
				var ymax := -9e9
				for y: float in Y[k]:
					ymin = minf(ymin, y)
					ymax = maxf(ymax, y)
				for i in N:
					var j := (i + 1) % N
					if Y[k][i] < ymin + (ymax - ymin) * 0.12 and Y[k][j] < ymin + (ymax - ymin) * 0.12:
						vs.append((Z[k][i] - Z[k][j]) / (an.length / N))
			vs.sort()
			var med: float = vs[vs.size() / 2] if vs.size() > 3 else 0.0
			var game: float = float(AM.SPECIES[kind]["walk" if clip == "Walk" else "run"])
			print("QSTRIDE ", kind, " ", clip, " len=", snappedf(an.length, 0.01), " v_clip=", snappedf(med, 0.01), " v_game=", game, " n=", vs.size())
		root.queue_free()
	quit()
