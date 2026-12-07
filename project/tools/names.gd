extends SceneTree
func _initialize():
	var r := HeroSkin.build(Node3D.new())
	var ap: AnimationPlayer = r["ap"]
	print("ANIMS ", ap.get_animation_list().size())
	var out := []
	for n in ap.get_animation_list():
		if "Sit" in n or "Idle" in n or "Walk" in n or "Drive" in n or "Enter" in n or "Door" in n or "Jog" in n or "Carry" in n:
			out.append(n)
	print("NAMES ", out)
	var sk: Skeleton3D = r["sk"]
	for b in ["Head","spine_03","hand_r","pelvis","neck_01"]:
		print(b, sk.get_bone_global_rest(sk.find_bone(b)).origin)
	quit()
