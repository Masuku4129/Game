extends Node3D
## Картинка лесного пожара (wildfire.gd). Бюджет фиксирован и не растёт с размером пожара:
## огонь — одна система частиц (≤ FLAME_AMOUNT) с точками эмиссии по ближайшим горящим клеткам (≤ 64 точек),
## дым — одна (≤ SMOKE_AMOUNT, ≤ 48 точек), пепел вокруг героя — одна (≤ ASH_AMOUNT),
## 2 огонька света у ближайших очагов (ночное зарево рядом), до 8 дальних «столбов дыма» (квады с шейдером;
## ночью у основания — оранжевое зарево). Обновление 5 Гц, в кадре только мерцание света.

const FLAME_AMOUNT := 260
const SMOKE_AMOUNT := 110
const ASH_AMOUNT := 90
const MAX_FP := 64
const MAX_SP := 48
const PLUMES := 8
const BK := 16          # корзин по стороне для столбов дыма (32 м)

var main: Node3D
var fire
var flames: GPUParticles3D
var smoke: GPUParticles3D
var ash: GPUParticles3D
var f_img: Image
var f_tex: ImageTexture
var s_img: Image
var s_tex: ImageTexture
var lights: Array = []
var plumes: Array = []
var plume_mat: ShaderMaterial
var _bk_n := PackedFloat32Array()
var _bk_c := PackedFloat32Array()
var _bk_x := PackedFloat32Array()
var _bk_z := PackedFloat32Array()
var _rot := 0
var _t := 0.0
var _idle := true
var light_base := PackedFloat32Array([0.0, 0.0])
var n_flame := 0
var n_smoke := 0
var n_plume := 0

func _ready() -> void:
	_bk_n.resize(BK * BK)
	_bk_c.resize(BK * BK)
	_bk_x.resize(BK * BK)
	_bk_z.resize(BK * BK)
	var soft := _soft_tex()
	var pf := _points(MAX_FP)
	f_img = pf[0]
	f_tex = pf[1]
	flames = _make_flames(soft)
	var ps := _points(MAX_SP)
	s_img = ps[0]
	s_tex = ps[1]
	smoke = _make_smoke(soft)
	ash = _make_ash()
	for i in 2:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.52, 0.2)
		l.omni_range = 16.0
		l.omni_attenuation = 1.4
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		lights.append(l)
	_make_plumes()

func _points(n: int) -> Array:
	var img := Image.create(n, 1, false, Image.FORMAT_RGBF)
	return [img, ImageTexture.create_from_image(img)]

func _soft_tex() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.55))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	return gt

func _ramp(cols: Array, offs: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offs)
	g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t

func _curve(pts: Array) -> CurveTexture:
	var c := Curve.new()
	for p: Vector2 in pts:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t

func _base_pm(tex: ImageTexture) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = tex
	pm.emission_point_count = 1
	pm.direction = Vector3(0, 1, 0)
	return pm

func _quad_mat(soft: Texture2D, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_texture = soft
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	return m

func _finish_ps(p: GPUParticles3D, amount: int, life: float) -> void:
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-270, -30, -270), Vector3(540, 120, 540))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visible = false
	add_child(p)

func _make_flames(soft: Texture2D) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := _base_pm(f_tex)
	pm.spread = 18.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3(0, 0.8, 0)
	pm.scale_min = 2.2
	pm.scale_max = 4.4
	pm.scale_curve = _curve([Vector2(0, 0.5), Vector2(0.25, 1.0), Vector2(1, 0.1)])
	pm.color_ramp = _ramp([Color(1.0, 0.82, 0.35, 0.0), Color(1.0, 0.62, 0.18, 0.85), Color(0.9, 0.25, 0.04, 0.55), Color(0.25, 0.05, 0.0, 0.0)], [0.0, 0.12, 0.55, 1.0])
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = _quad_mat(soft, true)
	p.draw_pass_1 = q
	_finish_ps(p, FLAME_AMOUNT, 0.9)
	return p

func _make_smoke(soft: Texture2D) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := _base_pm(s_tex)
	pm.spread = 20.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 3.6
	pm.gravity = Vector3(0, 0.9, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 2.6
	pm.scale_max = 4.6
	pm.scale_curve = _curve([Vector2(0, 0.35), Vector2(1, 1.7)])
	pm.color_ramp = _ramp([Color(0.2, 0.19, 0.18, 0.0), Color(0.24, 0.22, 0.2, 0.5), Color(0.33, 0.32, 0.31, 0.3), Color(0.4, 0.4, 0.4, 0.0)], [0.0, 0.12, 0.6, 1.0])
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = _quad_mat(soft, false)
	p.draw_pass_1 = q
	_finish_ps(p, SMOKE_AMOUNT, 5.5)
	return p

func _make_ash() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(14, 1, 14)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 30.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0.6, -0.5, 0.2)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.color = Color(0.2, 0.19, 0.18, 0.8)
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.draw_pass_1 = q
	_finish_ps(p, ASH_AMOUNT, 8.0)
	p.visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 40, 60))
	return p

func _make_plumes() -> void:
	plume_mat = ShaderMaterial.new()
	plume_mat.shader = preload("res://shaders/wildfire_plume.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.center_offset = Vector3(0, 0.5, 0)
	q.material = plume_mat
	for i in PLUMES:
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 200.0
		add_child(mi)
		plumes.append(mi)

# ---------- обновление 5 Гц ----------

func _set_idle(v: bool) -> void:
	if v == _idle:
		return
	_idle = v
	flames.emitting = not v
	smoke.emitting = not v
	flames.visible = not v
	smoke.visible = not v
	if v:
		for l: OmniLight3D in lights:
			l.visible = false
			l.light_energy = 0.0
		for p: MeshInstance3D in plumes:
			p.visible = false
		n_flame = 0
		n_smoke = 0
		n_plume = 0

func update_fx(_dt: float) -> void:
	var hp: Vector3 = main.hero.position
	var n: int = fire.act_n
	var ne: int = fire.extra_n
	# пепел: по дыму у героя
	var sm: float = fire.smoke_near
	ash.visible = sm > 0.04
	ash.emitting = sm > 0.04
	ash.amount_ratio = clampf(sm * 1.6, 0.05, 1.0)
	ash.global_position = hp + Vector3(0, 7.0, 0)
	if n == 0 and ne == 0:
		_set_idle(true)
		return
	_set_idle(false)
	var w = fire.weather
	var wd := Vector3(fire.drift.x, 0.0, fire.drift.y) * float(w.wind)
	(flames.process_material as ParticleProcessMaterial).gravity = Vector3(wd.x * 0.9, 0.8, wd.z * 0.9)
	(smoke.process_material as ParticleProcessMaterial).gravity = Vector3(wd.x * 1.6, 0.9, wd.z * 1.6)
	(ash.process_material as ParticleProcessMaterial).gravity = Vector3(wd.x * 0.8, -0.5, wd.z * 0.8)
	# сбор точек: ближние клетки (огонь) и средние (дым), корзины для дальних столбов
	_rot += 1
	var cnt_f := 0
	var cnt_s := 0
	var near_f := 0
	var near_s := 0
	_bk_n.fill(0.0)
	_bk_c.fill(0.0)
	_bk_x.fill(0.0)
	_bk_z.fill(0.0)
	var half: float = fire.half
	var acts: PackedInt32Array = fire.act
	for k in n:
		var i := acts[k]
		var cx := -half + float(i & 63) * 8.0 + 4.0
		var cz := -half + float(i >> 6) * 8.0 + 4.0
		var d2 := (cx - hp.x) * (cx - hp.x) + (cz - hp.z) * (cz - hp.z)
		if d2 < 8100.0:
			near_f += 1
		if d2 < 25600.0:
			near_s += 1
		var bx := clampi(int((cx + half) / 32.0), 0, BK - 1)
		var bz := clampi(int((cz + half) / 32.0), 0, BK - 1)
		var b := bz * BK + bx
		_bk_n[b] += 0.3 + 0.7 * float(fire.fuel[i])
		_bk_c[b] += 1.0
		_bk_x[b] += cx
		_bk_z[b] += cz
	var sf := maxi(1, near_f / MAX_FP)
	var ss := maxi(1, near_s / MAX_SP)
	var fi := 0
	var si := 0
	for k in n:
		var i2 := acts[(k + _rot) % n]
		var cx2 := -half + float(i2 & 63) * 8.0 + 4.0
		var cz2 := -half + float(i2 >> 6) * 8.0 + 4.0
		var d3 := (cx2 - hp.x) * (cx2 - hp.x) + (cz2 - hp.z) * (cz2 - hp.z)
		if d3 < 8100.0:
			if cnt_f < MAX_FP and fi % sf == 0:
				f_img.set_pixel(cnt_f, 0, Color(cx2 + randf_range(-3.2, 3.2), float(fire.gh[i2]) + 0.1, cz2 + randf_range(-3.2, 3.2)))
				cnt_f += 1
			fi += 1
		if d3 < 25600.0:
			if cnt_s < MAX_SP and si % ss == 0:
				s_img.set_pixel(cnt_s, 0, Color(cx2 + randf_range(-3.0, 3.0), float(fire.gh[i2]) + 1.5, cz2 + randf_range(-3.0, 3.0)))
				cnt_s += 1
			si += 1
	# горящие постройки: огонь и дым над крышей
	for e in ne:
		var ep: Vector3 = fire.extra_pts[e]
		if cnt_f < MAX_FP:
			f_img.set_pixel(cnt_f, 0, Color(ep.x + randf_range(-0.8, 0.8), ep.y, ep.z + randf_range(-0.8, 0.8)))
			cnt_f += 1
		if cnt_s < MAX_SP:
			s_img.set_pixel(cnt_s, 0, Color(ep.x, ep.y + 1.5, ep.z))
			cnt_s += 1
	n_flame = cnt_f
	n_smoke = cnt_s
	if cnt_f > 0:
		f_tex.update(f_img)
		(flames.process_material as ParticleProcessMaterial).emission_point_count = cnt_f
	if cnt_s > 0:
		s_tex.update(s_img)
		(smoke.process_material as ParticleProcessMaterial).emission_point_count = cnt_s
	flames.emitting = cnt_f > 0
	smoke.emitting = cnt_s > 0
	flames.amount_ratio = clampf(0.25 + float(cnt_f) / float(MAX_FP) * 0.75, 0.0, 1.0)
	smoke.amount_ratio = clampf(0.25 + float(cnt_s) / float(MAX_SP) * 0.75, 0.0, 1.0)
	_update_plumes(hp)
	_update_lights(hp)

func _update_plumes(hp: Vector3) -> void:
	var used := 0
	var day: float = float(main.day_factor)
	plume_mat.set_shader_parameter("night", 1.0 - day)
	plume_mat.set_shader_parameter("day", day)
	for pi in PLUMES:
		var best := -1
		var bn := 0.0
		for b in BK * BK:
			if _bk_n[b] > bn:
				bn = _bk_n[b]
				best = b
		var mi: MeshInstance3D = plumes[pi]
		if best < 0 or bn < 0.3:
			mi.visible = false
			continue
		var cnt := maxf(1.0, _bk_c[best])
		var cx := _bk_x[best] / cnt
		var cz := _bk_z[best] / cnt
		_bk_n[best] = 0.0
		var gy := 0.0
		var ci: int = fire.idx_of(cx, cz)
		if ci >= 0:
			gy = float(fire.gh[ci])
		var q := clampf(bn / 12.0, 0.0, 1.0)
		mi.visible = true
		mi.position = Vector3(cx, gy, cz)
		mi.scale = Vector3(16.0 + 26.0 * q, 40.0 + 90.0 * q, 1.0)
		used += 1
	n_plume = used

func _update_lights(hp: Vector3) -> void:
	for k in 2:
		var l: OmniLight3D = lights[k]
		var ci: int = fire.scare_cells[k]
		if ci >= 0 and float(fire.scare_d[k]) < 55.0:
			var c: Vector3 = fire.center_of(ci)
			l.visible = true
			l.global_position = Vector3(c.x, c.y + 2.5, c.z)
			light_base[k] = 3.2 * (1.0 - float(fire.scare_d[k]) / 55.0) + 0.4
			l.omni_range = 16.0 + 6.0 * float(fire.fuel[ci])
		else:
			l.visible = false
			light_base[k] = 0.0
	if fire.extra_n > 0 and not lights[1].visible:
		var ep: Vector3 = fire.extra_pts[0]
		var l1: OmniLight3D = lights[1]
		l1.visible = true
		l1.global_position = ep + Vector3(0, 1.5, 0)
		light_base[1] = 2.0

func _process(delta: float) -> void:
	if _idle:
		return
	_t += delta
	for k in 2:
		var l: OmniLight3D = lights[k]
		if l.visible:
			l.light_energy = light_base[k] * (0.82 + 0.18 * sin(_t * 13.0 + float(k) * 2.0) + 0.1 * sin(_t * 29.0))
