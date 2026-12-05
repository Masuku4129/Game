extends SkeletonModifier3D
## Живая поправка позы поверх анимации Walk/Jog/Idle. Работает после AnimationPlayer.
## Даёт ощущение веса: наклон корпуса при разгоне и торможении, крен на поворотах,
## в такт шагу поворот таза и обратный поворот плеч (женская походка), перенос веса на опорную ногу.

var lean_pitch := 0.0      # + вперёд, рад (от ускорения и скорости)
var lean_roll := 0.0       # + к правому боку героини, рад (крен в поворот)
var gait := 0.0            # 0..1.2: насколько выражена походка (по скорости)
var hip_yaw_k := 0.085     # рад, поворот таза на полном шаге
var hip_roll_k := 0.045    # рад, перекос таза на опорной ноге
var breathe := 0.0         # лёгкое дыхание в покое

var _b := {}

func _bone(n: String) -> int:
	if not _b.has(n):
		_b[n] = get_skeleton().find_bone(n)
	return _b[n]

## Повернуть кость на R (в осях скелета), сохранив положение корня кости.
func _rot(sk: Skeleton3D, n: String, r: Basis) -> void:
	var i := _bone(n)
	if i < 0:
		return
	var par := sk.get_bone_parent(i)
	var pg := sk.get_bone_global_pose(par).basis if par >= 0 else Basis()
	var g := sk.get_bone_global_pose(i).basis
	sk.set_bone_pose_rotation(i, (pg.inverse() * r * g).get_rotation_quaternion())

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	# фаза шага берётся из текущей позы ног: кто впереди и кто опорная
	var fl := sk.get_bone_global_pose(_bone("foot_l")).origin
	var fr := sk.get_bone_global_pose(_bone("foot_r")).origin
	var ahead := clampf((fl.z - fr.z) / 0.35, -1.0, 1.0)      # + левая нога впереди
	var stance := clampf((fr.y - fl.y) / 0.12, -1.0, 1.0)     # + опорная левая
	var g := gait
	# таз: вращается вслед за выносимой вперёд ногой и чуть заваливается от опорной
	var pel_yaw := -ahead * hip_yaw_k * g
	var pel_roll := -stance * hip_roll_k * g
	_rot(sk, "pelvis", Basis.from_euler(Vector3(0.0, pel_yaw, pel_roll)))
	# позвоночник: общий наклон делится на три части, плечи вращаются против таза
	var pitch := lean_pitch + breathe * 0.012
	var roll := lean_roll - pel_roll * 0.8
	var chest_yaw := ahead * hip_yaw_k * 1.15 * g - pel_yaw
	_rot(sk, "spine_01", Basis.from_euler(Vector3(pitch * 0.4, chest_yaw * 0.30, roll * 0.35)))
	_rot(sk, "spine_02", Basis.from_euler(Vector3(pitch * 0.35 - breathe * 0.01, chest_yaw * 0.35, roll * 0.35)))
	_rot(sk, "spine_03", Basis.from_euler(Vector3(pitch * 0.25, chest_yaw * 0.35, roll * 0.30)))
	# голова остаётся «смотрящей вперёд» и гасит часть наклона
	_rot(sk, "Head", Basis.from_euler(Vector3(-pitch * 0.5, 0.0, -roll * 0.4)))
