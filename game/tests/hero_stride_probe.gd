extends SceneTree
## Замер «естественной» скорости земли у клипов героя: стопа в фазе опоры идёт назад со скоростью клипа.
## Печатает для каждого клипа: скорость опоры (м/с в мировых единицах модели с масштабом героя).
const HS = preload("res://scripts/hero_skin.gd")
const SK = preload("res://scripts/skin.gd")

func _initialize() -> void:
	await process_frame
	var root := Node3D.new()
	get_root().add_child(root)
	var r: Dictionary = HS.build(root)
	var model: Node3D = r["model"]
	var ap: AnimationPlayer = r["ap"]
	var sk: Skeleton3D = r["sk"]
	var sc: float = model.global_transform.basis.get_scale().y
	print("PROBE scale=", sc)
	var feet: Array = []
	for n in sk.get_bone_count():
		var nm := sk.get_bone_name(n)
		if nm.to_lower() == "foot_l" or nm.to_lower() == "foot_r":
			feet.append(n)
	print("PROBE feet=", feet.size())
	for clip in ["Walk", "Jog_Fwd", "Sprint", "Crouch_Fwd", "Swim_Fwd", "Walk_Carry", "Run"]:
		var a := SK.find_anim(ap, [clip])
		if a == "":
			print("PROBE ", clip, " нет")
			continue
		var an: Animation = ap.get_animation(a)
		ap.play(a)
		ap.speed_scale = 1.0
		ap.seek(0.0, true)
		ap.advance(0.0)
		var N := 120
		var Z: Array = [[], []]
		var Y: Array = [[], []]
		for i in N:
			ap.advance(an.length / N)
			for k in 2:
				var p: Vector3 = sk.get_bone_global_pose(feet[k]).origin * sc
				Z[k].append(p.z)
				Y[k].append(p.y)
		var vs: Array = []
		var ymin := 9e9
		for k in 2:
			for y in Y[k]:
				ymin = minf(ymin, y)
		for i in N:
			var j := (i + 1) % N
			var k := 0 if Y[0][i] + Y[0][j] <= Y[1][i] + Y[1][j] else 1
			if Y[k][i] < ymin + 0.04 and Y[k][j] < ymin + 0.04:
				vs.append((Z[k][i] - Z[k][j]) / (an.length / N))
		if vs.size() < 4:
			print("PROBE ", clip, " мало кадров опоры ", vs.size())
			continue
		vs.sort()
		var NN: int = vs.size()
		var q1: float = vs[NN / 4]
		var med: float = vs[NN / 2]
		var q3: float = vs[NN * 3 / 4]
		print("PROBE ", clip, " len=", snappedf(an.length, 0.001), " v_med=", snappedf(med, 0.01), " q1=", snappedf(q1, 0.01), " q3=", snappedf(q3, 0.01), " n=", NN)
	quit()
