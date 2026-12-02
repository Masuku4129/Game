extends Node3D
## Мита: тело и анимации Quaternius, одежда по референсу (свитер с воротом, карго, массивные ботинки),
## длинные прямые волосы, катана Эбису на поясе сзади. Движение с весом и инерцией.
## Управление передаёт main.gd через input_dir (экранные оси) и want_run.

const MS = preload("res://scripts/mita_skin.gd")
const Pose = preload("res://scripts/mita_pose.gd")

const WALK_SPEED := 1.5     # м/с: темп анимации «Walk» совпадает с шагом при этом значении
const JOG_SPEED := 3.7
const ACC_START := 1.4      # м/с²: с места — тяжело, плавно
const ACC := 2.2
const DEC := 2.8            # торможение чуть быстрее разгона, но тоже с выбегом
const TURN_RATE := 5.5      # рад/с: поворот корпуса запаздывает за направлением

var model: Node3D
var ap: AnimationPlayer
var sk: Skeleton3D
var pose: SkeletonModifier3D
var world: Node = null      # площадь: height_at(), push_out()
var cam_yaw := 0.0
var input_dir := Vector2.ZERO
var want_run := false
var heading := 0.0
var vel := Vector3.ZERO
var speed := 0.0
var cur_anim := ""
var katana: Node3D

var _prev_vel := Vector3.ZERO
var _prev_heading := 0.0
var _acc_f := 0.0
var _acc_l := 0.0
var _gait := 0.0
var _hair: MeshInstance3D
var _hair_base := Transform3D()
var _hair_ang := Vector2.ZERO       # x — качание вперёд/назад, y — вбок
var _hair_vel := Vector2.ZERO
var _attach_cache := {}
var _t := 0.0

const HAIR_PIVOT := Vector3(0, 1.66, -0.03)

func _ready() -> void:
	var pal := {
		"jacket": Color(0.085, 0.08, 0.10),     # чёрный свитер
		"pants": Color(0.075, 0.07, 0.088),     # чёрные карго
		"boots": Color(0.05, 0.05, 0.06),       # чёрные ботинки
		"fur": Color(0.10, 0.095, 0.12),        # высокий ворот и манжеты чуть светлее
		"hair": Color(0.02, 0.02, 0.03),
	}
	var r: Dictionary = MS.build(self, pal)
	model = r["model"]
	ap = r["ap"]
	sk = r["sk"]
	model.scale = Vector3(0.82, 0.96, 0.86)   # уже в плечах и чуть ниже базовой мужской фигуры
	_build_hair()
	_build_outfit_details()
	_build_katana()
	# поправка позы поверх анимации: вес, инерция, перенос веса на ногу
	pose = Pose.new()
	sk.add_child(pose)
	# тихая подсветка героини: мрачная сцена, но силуэт должен читаться
	var fl := OmniLight3D.new()
	fl.position = Vector3(0, 2.2, 0.8)
	fl.light_color = Color(0.75, 0.82, 1.0)
	fl.light_energy = 0.8
	fl.omni_range = 6.0
	add_child(fl)
	_play("Idle")

# ---------- анимации ----------

func _play(n: String, sc: float = 1.0, blend: float = 0.25) -> void:
	if n != cur_anim and ap.has_animation(n):
		ap.play(n, blend)
		cur_anim = n
	ap.speed_scale = sc

# ---------- движение с инерцией ----------

func _physics_process(delta: float) -> void:
	_t += delta
	var mag := minf(input_dir.length(), 1.0)
	var target_vel := Vector3.ZERO
	var dir := Vector3.ZERO
	if mag > 0.12:
		dir = Vector3(input_dir.x, 0.0, input_dir.y).rotated(Vector3.UP, cam_yaw).normalized()
		var run := want_run or mag > 0.9
		var tspeed := JOG_SPEED if run else WALK_SPEED * clampf(mag * 1.25, 0.6, 1.0)
		# пока корпус не развернулся к направлению, быстро идти нельзя: сначала поворот, потом шаг
		var diff := absf(angle_difference(heading, atan2(dir.x, dir.z)))
		tspeed *= smoothstep(1.9, 0.5, diff)
		target_vel = dir * tspeed
	var rate := ACC if target_vel.length() > vel.length() else DEC
	if vel.length() < 0.35 and target_vel.length() > 0.0:
		rate = ACC_START
	vel = vel.move_toward(target_vel, rate * delta)
	speed = vel.length()
	# направление корпуса: на малой скорости — к желаемому, на ходу — по вектору скорости
	if mag > 0.12 or speed > 0.25:
		var face := atan2(dir.x, dir.z) if (speed < 0.7 and mag > 0.12) else atan2(vel.x, vel.z)
		heading = lerp_angle(heading, face, 1.0 - exp(-TURN_RATE * delta))
	if speed > 0.01:
		position += vel * delta
	if world != null:
		position = world.push_out(position, 0.38)
		position.y = world.height_at(position.x, position.z)
	model.rotation.y = heading
	# ускорения в осях корпуса: продольное и боковое (в повороте — центростремительное)
	var f := Vector3(sin(heading), 0.0, cos(heading))
	var a := (vel - _prev_vel) / maxf(delta, 0.0001)
	var yaw_rate := angle_difference(_prev_heading, heading) / maxf(delta, 0.0001)
	_acc_f = lerpf(_acc_f, a.dot(f), 1.0 - exp(-8.0 * delta))
	_acc_l = lerpf(_acc_l, speed * yaw_rate, 1.0 - exp(-8.0 * delta))
	_prev_vel = vel
	_prev_heading = heading
	_gait = lerpf(_gait, clampf(speed / WALK_SPEED, 0.0, 1.25), 1.0 - exp(-6.0 * delta))
	# наклон корпуса: вперёд при разгоне и ходьбе, назад при торможении; крен в поворот
	var tp := clampf(_acc_f * 0.05 + speed * 0.014, -0.17, 0.17)
	var tr := clampf(-_acc_l * 0.045, -0.15, 0.15)
	var k := 1.0 - exp(-7.0 * delta)
	pose.set("lean_pitch", lerpf(pose.get("lean_pitch"), tp, k))
	pose.set("lean_roll", lerpf(pose.get("lean_roll"), tr, k))
	pose.set("gait", _gait)
	pose.set("breathe", sin(_t * 1.6) * (1.0 - clampf(speed, 0.0, 1.0)))
	_anim_select()
	_hair_step(delta)

func _anim_select() -> void:
	var sp := speed
	if cur_anim == "Idle" or cur_anim == "":
		if sp > 0.3:
			_play("Walk", clampf(sp / WALK_SPEED, 0.5, 1.3), 0.35)
		else:
			_play("Idle", 1.0, 0.4)
	elif cur_anim == "Walk":
		if sp < 0.12:
			_play("Idle", 1.0, 0.45)
		elif sp > 2.6:
			_play("Jog_Fwd", clampf(sp / 3.8, 0.8, 1.4), 0.4)
		else:
			_play("Walk", clampf(sp / WALK_SPEED, 0.5, 1.3), 0.0)
	else:
		if sp < 2.2:
			_play("Walk", clampf(sp / WALK_SPEED, 0.5, 1.3), 0.4)
		else:
			_play("Jog_Fwd", clampf(sp / 3.8, 0.8, 1.4), 0.0)

## Волосы запаздывают за телом: пружина по продольному и боковому ускорению.
func _hair_step(delta: float) -> void:
	if _hair == null:
		return
	var tgt := Vector2(_acc_f * 0.06 + speed * 0.03, -_acc_l * 0.05)
	var acc := (tgt - _hair_ang) * 55.0 - _hair_vel * 8.5
	_hair_vel += acc * delta
	_hair_ang += _hair_vel * delta
	_hair_ang = _hair_ang.clamp(Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
	var rot := Basis.from_euler(Vector3(_hair_ang.x, 0.0, _hair_ang.y))
	_hair.transform = _hair_base * Transform3D(rot, HAIR_PIVOT - rot * HAIR_PIVOT)

# ---------- крепление к костям ----------

func _ba(bone: String) -> BoneAttachment3D:
	if _attach_cache.has(bone):
		return _attach_cache[bone]
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	sk.add_child(ba)
	_attach_cache[bone] = ba
	return ba

## Положить меш на кость так, чтобы в позе покоя он стоял в точке want (координаты скелета).
func _put(bone: String, mesh: Mesh, m: Material, want: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.transform = sk.get_bone_global_rest(sk.find_bone(bone)).affine_inverse() * want
	_ba(bone).add_child(mi)
	return mi

# ---------- волосы ----------

func _strip(st: SurfaceTool, pts: Array, widths: Array, tang: Vector3) -> void:
	var pl := Vector3.ZERO
	var pr := Vector3.ZERO
	for i in pts.size():
		var c: Vector3 = pts[i]
		var l := c - tang * float(widths[i])
		var r := c + tang * float(widths[i])
		if i > 0:
			st.add_vertex(pl); st.add_vertex(pr); st.add_vertex(l)
			st.add_vertex(pr); st.add_vertex(r); st.add_vertex(l)
		pl = l
		pr = r

## Длинные прямые волосы с пробором: пряди сзади до поясницы и две пряди спереди на плечи.
func _build_hair() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cy := 1.70
	var strands := 30
	for k in strands:
		var phi := lerpf(-2.1, 2.1, float(k) / float(strands - 1))   # 0 — строго назад
		var centre := 1.0 - absf(phi) / 2.4
		var y_end := 1.12 - 0.12 * centre - rng.randf() * 0.07          # центральные длиннее
		var segs := 10
		var pts := []
		var ws := []
		for s in segs + 1:
			var t := float(s) / float(segs)
			var y := lerpf(cy + 0.02, y_end, t)
			var rad := lerpf(0.112, 0.22, minf(t * 1.5, 1.0))
			var ph := phi * lerpf(1.0, 0.6, t)
			pts.append(Vector3(sin(ph) * rad, y, -0.02 - cos(ph) * rad * 0.95 - t * 0.045 + sin(t * 7.0 + float(k)) * 0.004))
			ws.append(lerpf(0.032, 0.008, t * t))
		_strip(st, pts, ws, Vector3(cos(phi * 0.7), 0.0, sin(phi * 0.7)))
	# передние пряди от висков на грудь, по бокам лица
	for side in [-1.0, 1.0]:
		for j in 6:
			var sx: float = side
			var x0 := sx * (0.098 + 0.004 * j)
			var pts2 := []
			var ws2 := []
			for s in 10:
				var t := float(s) / 9.0
				var y := lerpf(1.735, 1.18 - 0.02 * j, t)
				var x := lerpf(x0, sx * (0.150 + 0.008 * j), smoothstep(0.0, 0.6, t))
				var z := lerpf(0.045, 0.19, smoothstep(0.1, 0.55, t))
				pts2.append(Vector3(x, y, z))
				ws2.append(lerpf(0.017, 0.006, t))
			_strip(st, pts2, ws2, Vector3(1, 0, 0))
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.015, 0.015, 0.024)
	m.roughness = 0.3
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.rim_enabled = true
	m.rim = 0.55
	m.rim_tint = 0.0
	m.emission_enabled = true
	m.emission = Color(0.012, 0.022, 0.07)
	m.emission_energy_multiplier = 1.0
	_hair = MeshInstance3D.new()
	_hair.mesh = st.commit()
	_hair.material_override = m
	_hair_base = sk.get_bone_global_rest(sk.find_bone("Head")).affine_inverse()
	_hair.transform = _hair_base
	_ba("Head").add_child(_hair)

# ---------- одежда: детали ----------

static func _mat(c: Color, rough: float, metal: float = 0.0, rim: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if rim > 0.0:
		m.rim_enabled = true
		m.rim = rim
		m.rim_tint = 0.2
	return m

func _build_outfit_details() -> void:
	var hip_y := sk.get_bone_global_rest(sk.find_bone("pelvis")).origin.y
	var leather := _mat(Color(0.035, 0.03, 0.033), 0.55, 0.0, 0.3)
	var steel := _mat(Color(0.2, 0.2, 0.23), 0.3, 0.8)
	var cloth := _mat(Color(0.095, 0.09, 0.11), 0.85, 0.0, 0.3)
	var sole := _mat(Color(0.025, 0.025, 0.03), 0.6, 0.0, 0.2)
	# пояс с квадратной пряжкой
	var tm := TorusMesh.new()
	tm.inner_radius = 0.17
	tm.outer_radius = 0.195
	tm.rings = 28
	tm.ring_segments = 8
	_put("pelvis", tm, leather, Transform3D(Basis().scaled(Vector3(1.0, 0.5, 0.86)), Vector3(0, hip_y + 0.10, -0.012)))
	var bk := BoxMesh.new()
	bk.size = Vector3(0.055, 0.05, 0.014)
	_put("pelvis", bk, steel, Transform3D(Basis(), Vector3(0, hip_y + 0.10, 0.17)))
	# карманы карго на бёдрах и массивная подошва ботинок
	for side in [-1.0, 1.0]:
		var sx: float = side
		var bone := "thigh_l" if sx > 0.0 else "thigh_r"
		var pm := BoxMesh.new()
		pm.size = Vector3(0.065, 0.17, 0.14)
		_put(bone, pm, cloth, Transform3D(Basis(), Vector3(sx * 0.2, hip_y - 0.27, 0.01)))
		var fm := BoxMesh.new()
		fm.size = Vector3(0.07, 0.05, 0.15)
		_put(bone, fm, cloth, Transform3D(Basis(), Vector3(sx * 0.2, hip_y - 0.175, 0.01)))
		var foot := "foot_l" if sx > 0.0 else "foot_r"
		var fo := sk.get_bone_global_rest(sk.find_bone(foot)).origin
		var sm := BoxMesh.new()
		sm.size = Vector3(0.125, 0.05, 0.31)
		_put(foot, sm, sole, Transform3D(Basis(), Vector3(fo.x, 0.022, fo.z + 0.075)))

# ---------- катана Эбису ----------

## Цилиндр вдоль оси Z катаны: от z0 до z1.
func _cyl(parent: Node3D, r0: float, r1: float, z0: float, z1: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r1
	cm.top_radius = r0
	cm.height = absf(z1 - z0)
	cm.radial_segments = 12
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.rotation_degrees = Vector3(90, 0, 0)    # ось Y цилиндра → ось Z
	mi.position = Vector3(0, 0, (z0 + z1) * 0.5)
	parent.add_child(mi)

## Катана лежит поперёк поясницы за спиной: рукоять у левого бока, ножны уходят к правому с небольшим уклоном вниз.
func _build_katana() -> void:
	var rest := sk.get_bone_global_rest(sk.find_bone("pelvis"))
	katana = Node3D.new()
	katana.name = "Ebisu"
	var tip := Vector3(-1.0, -0.2, -0.05).normalized()
	var want := Transform3D(Basis.looking_at(tip, Vector3.UP), Vector3(0.20, rest.origin.y + 0.075, -0.265))
	katana.transform = rest.affine_inverse() * want
	_ba("pelvis").add_child(katana)
	var saya := _mat(Color(0.02, 0.02, 0.03), 0.22, 0.0, 0.8)           # чёрный лак
	var wrap := _mat(Color(0.03, 0.03, 0.045), 0.9)                      # обмотка рукояти
	var gold := _mat(Color(0.55, 0.42, 0.2), 0.35, 0.9)                  # цуба, кучиками, наконечник
	_cyl(katana, 0.024, 0.028, -0.03, -0.90, saya)                       # ножны
	_cyl(katana, 0.021, 0.021, 0.0, 0.27, wrap)                          # рукоять (цука)
	_cyl(katana, 0.026, 0.026, 0.27, 0.29, gold)                         # кашира
	_cyl(katana, 0.05, 0.05, -0.012, 0.004, gold)                        # цуба
	_cyl(katana, 0.03, 0.03, -0.03, -0.08, gold)                         # кучиками
	_cyl(katana, 0.029, 0.029, -0.86, -0.92, gold)                       # коджири
