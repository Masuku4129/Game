extends Node3D
## Гроза (main.weather.storm): молнии, гром, удары по деревьям и по герою, поджог леса.
## Работает, пока weather.storm_k() > 0 (тёплая буря: плотные тучи и сильный ветер). Каждые 5–20 с реального времени —
## вспышка: молния бьёт в одинокое высокое дерево (чем выше и свободнее, тем вероятнее), иногда в землю, иногда
## (риск hero_risk(): открытое место, вода, нет деревьев рядом; лес, шалаш, изба снижают) — в героя.
## Гром приходит с задержкой по расстоянию (≈ 110 м/с игрового звука), звук — через sfx.play_at.
## Поджог: wildfire.ignite_at(): шанс падает с влажностью и дождём (в начале грозы, когда сухо, — высокий).
## Безопасный режим: молнии и гром есть, урона герою и постройкам нет.

const SOUND_SPEED := 110.0
const BASE_H := {"spruce": 16.0, "pine": 18.0, "fir": 17.0, "larch": 19.0, "cedar": 19.0, "birch": 13.0, "aspen": 15.0, "rowan": 7.0}
const SEGS := 14

var main: Node3D
var weather
var fire
var rng := RandomNumberGenerator.new()
var t_next := 8.0
var flash_t := 9.0
var flash_peak := 0.0
var light: DirectionalLight3D
var rect: ColorRect
var layer: CanvasLayer
var bolt: MeshInstance3D
var bolt_mesh: ImmediateMesh
var bolt_t := 9.0
var th_t := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var th_pos := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var th_db := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var th_near := PackedByteArray([0, 0, 0, 0, 0, 0])
var th_on := PackedByteArray([0, 0, 0, 0, 0, 0])
var _ready_fx := false
var _warned := false
var _calm := 0.0
var strikes := 0
var last_target := Vector3.ZERO
var last_mode := 0
var last_dist := 0.0

func _ready() -> void:
	rng.seed = (int(main.map_seed) * 7 + 99) if main != null else 99

func _lazy() -> bool:
	if _ready_fx:
		return true
	if main == null or main.get("sfx") == null or main.get("hero") == null:
		return false
	_ready_fx = true
	light = DirectionalLight3D.new()
	light.light_color = Color(0.78, 0.84, 1.0)
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.visible = true   # всегда включён (энергия 0): смена числа источников пересобирает шейдеры и даёт фриз
	add_child(light)
	layer = CanvasLayer.new()
	layer.layer = 0   # под HUD: кнопки не перекрываются
	add_child(layer)
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color(0.85, 0.9, 1.0, 0.0)
	rect.visible = false
	layer.add_child(rect)
	bolt_mesh = ImmediateMesh.new()
	bolt = MeshInstance3D.new()
	bolt.mesh = bolt_mesh
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.extra_cull_margin = 400.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.82, 0.88, 1.0, 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	bolt.material_override = m
	bolt.visible = false
	add_child(bolt)
	main.sfx.synth["thunder_near"] = _thunder(true)
	main.sfx.synth["thunder_far"] = _thunder(false)
	return true

## Гром: низкочастотный шум, к концу глуше; ближний — с резким треском в начале.
func _thunder(near: bool) -> AudioStreamWAV:
	var rate := 16000
	var n := int((3.4 if near else 4.8) * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 77 if near else 78
	var lp1 := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / n
		var nz := r.randf_range(-1.0, 1.0)
		var a := lerpf(0.16, 0.035, t) if near else lerpf(0.07, 0.02, t)
		lp1 += (nz - lp1) * a
		lp2 += (lp1 - lp2) * a * 1.4
		var env := exp(-t * 1.5) if near else smoothstep(0.0, 0.16, t) * exp(-t * 1.1)
		var roll := 0.62 + 0.38 * sin(t * 41.0 + sin(t * 13.0) * 2.5)
		var c := 0.0
		if near and t < 0.06:
			c = nz * (1.0 - t / 0.06) * 0.8
		var v := tanh(lp2 * 9.0 * env * roll) * 0.9 + c
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = b
	return w

# ---------- риск и цели ----------

## Вероятность, что очередная молния выберет героя. 0 в творческом режиме и в избе.
func hero_risk() -> float:
	var hero = main.hero
	if bool(main.creative_mode) or hero.state == "dead":
		return 0.0
	var camp = main.camp
	if camp != null and camp.cabin_ctl != null and camp.cabin_ctl.inside:
		return 0.0
	var hp: Vector3 = hero.position
	var shelter := 1.0
	if camp != null and (camp._hero_in("leanto", false) or camp._hero_in("tree_shelter", false)):
		shelter = 0.15
	var fd: float = main.forest_density(hp.x, hp.z)
	var open := 1.0 - smoothstep(0.2, 0.65, fd)
	var cover := 0.3 if main.nearest_tree(hp, 12.0) != Vector3.INF else 1.0
	var water := 2.2 if float(hero.swimb) > 0.5 else 1.0
	return 0.007 * (0.12 + 0.88 * open) * cover * shelter * water

func _tall_tree(c: Vector3, r: float) -> Vector3:
	var best := Vector3.INF
	var bs := 0.0
	var g0 := Vector2i(floori((c.x - r) / 16.0), floori((c.z - r) / 16.0))
	var g1 := Vector2i(floori((c.x + r) / 16.0), floori((c.z + r) / 16.0))
	for gz in range(g0.y, g1.y + 1):
		for gx in range(g0.x, g1.x + 1):
			var cell: Array = main.tree_grid.get(Vector2i(gx, gz), [])
			var iso := 1.0 / (1.0 + float(cell.size()) * 0.08)
			for rec: Array in cell:
				var t: Transform3D = rec[2]
				if t.origin.y < -100.0 or Vector2(t.origin.x - c.x, t.origin.z - c.z).length() > r:
					continue
				var kind := String(rec[3]).rstrip("0123456789")
				var h: float = float(BASE_H.get(kind, 10.0)) * t.basis.get_scale().y
				var sc := h * iso + rng.randf() * 2.0
				if sc > bs:
					bs = sc
					best = t.origin
	return best

func pick_target(hp: Vector3) -> Array:
	if rng.randf() < hero_risk():
		return [Vector3(hp.x + rng.randf_range(-1.0, 1.0), hp.y, hp.z + rng.randf_range(-1.0, 1.0)), 2]
	var ang := rng.randf() * TAU
	var dist := rng.randf_range(16.0, 45.0) if rng.randf() < 0.12 else 45.0 + 240.0 * pow(rng.randf(), 1.4)
	var lim: float = main.world_half() - 6.0
	var c := Vector3(clampf(hp.x + cos(ang) * dist, -lim, lim), 0.0, clampf(hp.z + sin(ang) * dist, -lim, lim))
	var tp := _tall_tree(c, 28.0)
	if tp != Vector3.INF:
		return [tp, 1]
	c.y = main.ground_at(c.x, c.z)
	return [c, 0]

# ---------- удар ----------

## Одна молния. Возвращает режим: 0 земля, 1 дерево, 2 герой.
func strike(tgt: Vector3, mode: int) -> void:
	var hp: Vector3 = main.hero.position
	var dist := Vector2(tgt.x - hp.x, tgt.z - hp.z).length()
	strikes += 1
	last_target = tgt
	last_mode = mode
	last_dist = dist
	_show_bolt(tgt, dist)
	flash_peak = clampf(1.25 - dist / 260.0, 0.18, 1.0)
	flash_t = 0.0
	var dir := Vector3(tgt.x - hp.x, 0.0, tgt.z - hp.z).normalized() if dist > 0.5 else Vector3.FORWARD
	light.rotation = Vector3(deg_to_rad(-55.0), atan2(-dir.x, -dir.z), 0.0)
	_queue_thunder(hp, dir, dist)
	if dist < 60.0:
		_say_cd("near", "Молния ударила совсем рядом!", 25.0)
	# урон герою (в безопасном режиме и в избе — нет)
	if not bool(main.creative_mode) and main.hero.state != "dead":
		var cabin: bool = main.camp != null and main.camp.cabin_ctl != null and main.camp.cabin_ctl.inside
		if not cabin:
			var dh := Vector2(tgt.x - hp.x, tgt.z - hp.z).length()
			if dh < 3.0:
				_hurt_hero(rng.randf_range(0.55, 0.85), tgt, "Молния ударила в вас!")
			elif dh < 12.0:
				_hurt_hero(0.1 + 0.2 * (1.0 - dh / 12.0), tgt, "Рядом ударила молния: ток по земле!")
	# постройки и поджог
	if fire != null:
		fire.hit_structure(tgt, 4.0, 0.7)
		var s := 0.8 if mode == 1 else (0.5 if mode == 2 else 0.4)
		if fire.ignite_at(tgt, s) and dist < 220.0:
			_say_cd("ign", "Молния подожгла лес!", 20.0)

func _hurt_hero(dmg: float, tgt: Vector3, text: String) -> void:
	var shelter := 1.0
	var camp = main.camp
	if camp != null and (camp._hero_in("leanto", false) or camp._hero_in("tree_shelter", false)):
		shelter = 0.5
	main.health = maxf(0.0, float(main.health) - dmg * shelter)
	main.injuries["ожог от молнии"] = 40.0
	main.stamina = maxf(0.0, float(main.stamina) - 0.4)
	var fc: Color = main.flash.color
	fc.a = 0.6
	main.flash.color = fc
	var away: Vector3 = main.hero.position - tgt
	away.y = 0.0
	main.hero.vel += away.normalized() * 4.0
	main.hero.land_t = 0.9
	main.hero.land_k = 0.8
	main._say(text)
	if float(main.health) <= 0.0:
		main._die("lightning")

var _cd := {}
func _say_cd(key: String, text: String, secs: float) -> void:
	var now := Time.get_ticks_msec()
	if _cd.has(key) and now - int(_cd[key]) < int(secs * 1000.0):
		return
	_cd[key] = now
	main._say(text)

func _queue_thunder(hp: Vector3, dir: Vector3, dist: float) -> void:
	var slot := -1
	for i in 6:
		if th_on[i] == 0:
			slot = i
			break
	if slot < 0:
		return
	th_on[slot] = 1
	th_t[slot] = 0.04 if dist < 40.0 else dist / SOUND_SPEED
	th_pos[slot] = hp + dir * minf(dist, 60.0) + Vector3(0, 8, 0)
	th_db[slot] = lerpf(8.0, -4.0, clampf(dist / 300.0, 0.0, 1.0))
	th_near[slot] = 1 if dist < 110.0 else 0

func _show_bolt(tgt: Vector3, dist: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam != null else main.hero.position + Vector3(0, 3, 0)
	var top := tgt + Vector3(rng.randf_range(-14.0, 14.0), 120.0, rng.randf_range(-14.0, 14.0))
	var w := 0.12 + dist * 0.012
	bolt_mesh.clear_surfaces()
	bolt_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in SEGS + 1:
		var k := float(i) / SEGS
		var p := top.lerp(tgt, k)
		if i > 0 and i < SEGS:
			p += Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * (3.5 + 6.0 * sin(k * PI))
		var d := (tgt - top).normalized()
		var side := d.cross((cp - p).normalized()).normalized() * w * (1.0 - k * 0.5)
		bolt_mesh.surface_add_vertex(p - side)
		bolt_mesh.surface_add_vertex(p + side)
	bolt_mesh.surface_end()
	bolt.visible = true
	bolt_t = 0.0

# ---------- ход ----------

func _process(delta: float) -> void:
	if weather == null or main == null:
		return
	var k: float = weather.storm_k()
	if k > 0.02 or flash_t < 1.0 or _any_thunder():
		if not _lazy():
			return
	if not _ready_fx:
		return
	# вспышка: два быстрых всплеска и затухание
	if flash_t < 1.0:
		flash_t += delta
		var f := maxf(exp(-flash_t * 6.0), 0.8 * exp(-maxf(flash_t - 0.13, 0.0) * 5.0) * (1.0 if flash_t > 0.13 else 0.0)) * flash_peak
		light.light_energy = f * 6.0
		rect.visible = f > 0.02
		rect.color.a = minf(f * 0.85, 0.8)
		if flash_t >= 1.0:
			light.light_energy = 0.0
			rect.visible = false
	if bolt_t < 1.0:
		bolt_t += delta
		bolt.visible = bolt_t < 0.32 and (int(bolt_t * 30.0) % 3 != 2)
		if bolt_t >= 0.32:
			bolt_t = 9.0
			bolt.visible = false
	# гром с задержкой
	for i in 6:
		if th_on[i] != 0:
			th_t[i] -= delta
			if th_t[i] <= 0.0:
				th_on[i] = 0
				# гром не привязан к точке: 3D-затухание делало его еле слышным (особенно при малой громкости) — играем «вокруг»
				var tn: String = "thunder_near" if th_near[i] == 1 else "thunder_far"
				main.sfx._play(main.sfx.get_s(tn), th_db[i] + 4.0, rng.randf_range(0.92, 1.08), &"SFX", 4)
	if k < 0.1:
		_calm += delta
		if _calm > 60.0:
			_warned = false
		return
	_calm = 0.0
	if not _warned and k > 0.4:
		_warned = true
		main._say("Гроза: на открытом месте и у одиноких деревьев опасно. Укройтесь в лесу, шалаше или избе")
	t_next -= delta * (0.5 + k)
	if t_next <= 0.0 and k > 0.3:
		t_next = rng.randf_range(5.0, 18.0) / (0.5 + k * 0.5)
		var hp: Vector3 = main.hero.position
		if rng.randf() < 0.3:
			# зарница: далёкая вспышка без видимого удара
			flash_peak = rng.randf_range(0.12, 0.3)
			flash_t = 0.0
			var d := rng.randf_range(150.0, 300.0)
			var a := rng.randf() * TAU
			light.rotation = Vector3(deg_to_rad(-40.0), a, 0.0)
			_queue_thunder(hp, Vector3(cos(a), 0.0, sin(a)), d)
		else:
			var tg: Array = pick_target(hp)
			strike(tg[0], int(tg[1]))

func _any_thunder() -> bool:
	for i in 6:
		if th_on[i] != 0:
			return true
	return false

func to_save() -> Dictionary:
	return {"rng": rng.state, "t_next": t_next, "warned": _warned}

func from_save(d: Dictionary) -> void:
	if d.has("rng"):
		rng.state = int(d["rng"])
	t_next = float(d.get("t_next", t_next))
	_warned = bool(d.get("warned", false))
