extends Node3D
## --- core: студия значков (STUDIO=icons, scenes/studio.tscn). Каждая вещь, постройка, мебель,
## зверь и картинка «Как…» строится из игровых моделей, кадрируется по своей рамке и
## снимается на прозрачном фоне; квадрат SIZE×SIZE сохраняется в ICON_DIR/<id>.png
## (затем файлы кладутся в res://icons и попадают в репозиторий).

const IT = preload("res://scripts/items.gd")
const IM = preload("res://scripts/item_models.gd")
const GEO = preload("res://scripts/build_geo.gd")
const GEO_CAMP = preload("res://scripts/build_geo_camp.gd")
const ST = preload("res://scripts/structures.gd")
const CAB = preload("res://scripts/cabin.gd")
const AM = preload("res://scripts/animal_model.gd")
const GD = preload("res://scripts/guide_data.gd")
const SIZE := 192

var pv
var geo
var geo_camp
var im
var cam := Camera3D.new()
var key := DirectionalLight3D.new()    # свет от камеры: тёмная кора и краска не уходят в чёрное
var jobs: Array = []    # [id, Callable -> Node3D, yaw, pitch]
var ji := 0
var wait := 0
var cur: Node3D
var dir := ""
var thin_axis := -1     # --- icons: длинный предмет (копьё, лук): ось и крен кадра ---
var tight := false

func _ready() -> void:
	dir = OS.get_environment("ICON_DIR")
	if dir == "":
		dir = OS.get_environment("SHOTS")
	pv = load("res://scripts/pveg.gd").new()
	geo = GEO.new(pv)
	geo_camp = GEO_CAMP.new(pv)
	im = IM.new(pv)
	get_viewport().transparent_bg = true
	for c in get_parent().get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = false
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
			env.background_mode = Environment.BG_CLEAR_COLOR
			env.ambient_light_energy = 0.8
	cam.fov = 30.0
	add_child(cam)
	cam.current = true
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.35
	fill.rotation_degrees = Vector3(-20, 150, 0)
	add_child(fill)
	key.light_energy = 0.7
	key.light_color = Color(1.0, 0.96, 0.9)
	add_child(key)
	for id: String in IT.DEF:
		jobs.append([id, im.make.bind(id), 35.0, 38.0])
	for k: String in ST.ORDER:
		jobs.append(["b_" + k, _building.bind(k), 35.0, 28.0])
	for k: String in CAB.FURN_ORDER:
		jobs.append(["f_" + k, geo.furniture.bind(k), 35.0, 28.0])
	for k: String in GD.ANIMALS:
		jobs.append(["a_" + k, _animal.bind(k), 65.0, 14.0])
	for k: String in GD.HOWTO:
		jobs.append([k, _howto.bind(k), 35.0, 30.0])
	var only := OS.get_environment("ICON_ONLY")
	if only != "":
		jobs = jobs.filter(func(j: Array) -> bool: return String(j[0]) in only.split(","))

func _building(k: String) -> Node3D:
	match k:
		"campfire":
			return geo.campfire()
		"leanto":
			return geo.lean_to()
		"tree_shelter":
			var n: Node3D = geo.tree_shelter()
			var t := MeshInstance3D.new()
			t.mesh = pv.spruce(101)[0]
			n.add_child(t)
			return n
		"snow_shelter":
			return geo.snow_shelter()
		"cache":
			return geo.cache()
		"chop_block":
			return geo.chop_block()
		"cabin":
			var c := Node3D.new()
			c.add_child(geo.cabin(GEO.NC, 1.0, []))
			c.add_child(geo.stove())
			return c
		# --- хозяйственные постройки (build_geo_camp.gd) ---
		"drying_rack":
			var r: Node3D = geo_camp.drying_rack()
			for ld: String in ["load_meat", "load_fish", "load_hide"]:
				var lo := r.get_node_or_null(ld)
				if lo != null:
					lo.visible = true
			return r
		"smokehouse":
			return geo_camp.smokehouse()
		"clay_oven":
			return geo_camp.clay_oven()
		"cellar":
			return geo_camp.cellar()
		"fence":
			return geo_camp.fence()
		"well":
			return geo_camp.well()
		"garden_bed":
			var gb: Node3D = geo_camp.garden_bed()
			var gpl := gb.get_node_or_null("plants") as MeshInstance3D
			if gpl != null:
				gpl.mesh = geo_camp.plant_mesh("turnip", 3, 6)
			return gb
		"snare":
			return geo_camp.snare()
		"deadfall":
			return geo_camp.deadfall()
	return Node3D.new()

func _animal(k: String) -> Node3D:
	var n := Node3D.new()
	AM.build(n, k, 1.0, true, false)
	return n

func _howto(k: String) -> Node3D:
	var n := Node3D.new()
	match k:
		"h_fell":
			var lg: Node3D = im.make("log")
			n.add_child(lg)
			var ax: Node3D = im.make("axe")
			ax.position = Vector3(0.1, 0.27, 0.0)
			ax.rotation.y = 0.6
			n.add_child(ax)
			var fw: Node3D = im.make("firewood")
			fw.position = Vector3(0.3, 0.0, 0.45)
			n.add_child(fw)
		"h_butcher":
			var c: Node3D = im.make("carcass_small")
			n.add_child(c)
			var kn: Node3D = im.make("knife")
			kn.position = Vector3(0.25, 0.0, 0.25)
			n.add_child(kn)
			var m: Node3D = im.make("meat_raw")
			m.position = Vector3(-0.25, 0.0, 0.3)
			n.add_child(m)
		"h_cabin":
			n.add_child(_building("cabin"))
		"h_fight":
			var sp: Node3D = im.make("spear")
			n.add_child(sp)
			var bw: Node3D = im.make("bow")
			bw.position = Vector3(0.1, 0, 0.5)
			n.add_child(bw)
			var ar: Node3D = im.make("arrow")
			ar.position = Vector3(0.3, 0, 0.8)
			n.add_child(ar)
		"h_logs":
			for i in 3:
				var lg2: Node3D = im.make("log")
				lg2.position = Vector3(0, 0.25 * float(i / 2), float(i % 2) * 0.27 + (0.13 if i == 2 else 0.0))
				n.add_child(lg2)
			var rp: Node3D = im.make("rope")
			rp.position = Vector3(0.9, 0, 0.6)
			n.add_child(rp)
		"h_cook":
			n.add_child(geo.campfire())
			var p: Node3D = im.make("clay_pot")
			p.position = Vector3(0.9, 0, 0.6)
			p.scale = Vector3.ONE * 2.0
			n.add_child(p)
		"h_traps":
			n.add_child(_building("snare"))
			var bt: Node3D = im.make("berry")
			bt.position = Vector3(0.9, 0, 0.5)
			n.add_child(bt)
		"h_icefish":
			var ip: Node3D = im.make("ice_pick")
			n.add_child(ip)
			var fr: Node3D = im.make("fishing_rod")
			fr.position = Vector3(0.1, 0, 0.5)
			n.add_child(fr)
			var fi: Node3D = im.make("fish_raw")
			fi.position = Vector3(0.5, 0, 0.9)
			n.add_child(fi)
		"h_preserve":
			var rk: Node3D = _building("drying_rack")
			n.add_child(rk)
			var md: Node3D = im.make("meat_dried")
			md.position = Vector3(1.4, 0, 0.6)
			n.add_child(md)
		"h_carve":
			var bn: Node3D = im.make("bone")
			n.add_child(bn)
			var ft: Node3D = im.make("fat")
			ft.position = Vector3(0.3, 0, 0.3)
			n.add_child(ft)
			var kn2: Node3D = im.make("knife")
			kn2.position = Vector3(-0.2, 0, 0.35)
			n.add_child(kn2)
		"h_storm":
			n.add_child(geo.lean_to())
			var sb: Node3D = im.make("branch")
			sb.position = Vector3(1.2, 0, 0.8)
			n.add_child(sb)
		"h_wildfire":
			n.add_child(geo.campfire())
			var wj: Node3D = im.make("jug")
			wj.position = Vector3(0.9, 0, 0.6)
			wj.scale = Vector3.ONE * 2.0
			n.add_child(wj)
		"h_events":
			var el: Node3D = im.make("log")
			n.add_child(el)
			var ek: Node3D = im.make("knife")
			ek.position = Vector3(0.3, 0.0, 0.5)
			n.add_child(ek)
		"h_health":
			var bd: Node3D = im.make("bandage")
			n.add_child(bd)
			var pl: Node3D = im.make("plantain")
			pl.position = Vector3(0.3, 0, 0.3)
			n.add_child(pl)
			var ct: Node3D = im.make("chamomile_tea")
			ct.position = Vector3(-0.25, 0, 0.3)
			ct.scale = Vector3.ONE * 2.0
			n.add_child(ct)
		"h_herbs":
			for hi in 3:
				var hb: Node3D = im.make(["plantain", "chamomile", "hypericum"][hi])
				hb.position = Vector3(-0.3 + 0.3 * hi, 0, 0.1 * (hi % 2))
				n.add_child(hb)
			var yr: Node3D = im.make("yarrow")
			yr.position = Vector3(0.0, 0, 0.4)
			n.add_child(yr)
		"h_garden":
			var gbed: Node3D = _building("garden_bed")
			n.add_child(gbed)
			var gs: Node3D = im.make("seed_carrot")
			gs.position = Vector3(1.5, 0, 0.9)
			gs.scale = Vector3.ONE * 1.5
			n.add_child(gs)
			var gt: Node3D = im.make("turnip")
			gt.position = Vector3(-1.4, 0, 0.9)
			gt.scale = Vector3.ONE * 1.5
			n.add_child(gt)
		"h_stock":
			n.add_child(_building("cellar"))
			var sk1: Node3D = im.make("cabbage")
			sk1.position = Vector3(1.4, 0, 0.8)
			n.add_child(sk1)
			var sk2: Node3D = im.make("dried_berry")
			sk2.position = Vector3(1.1, 0, 1.4)
			sk2.scale = Vector3.ONE * 1.6
			n.add_child(sk2)
			var sk3: Node3D = im.make("soaked_lingon")
			sk3.position = Vector3(1.8, 0, 1.3)
			n.add_child(sk3)
		"h_warm":
			n.add_child(geo.lean_to())
			var f: Node3D = geo.campfire()
			f.position = Vector3(0, 0, 2.2)
			n.add_child(f)
	return n

## Рамка всех мешей узла (в мировых координатах).
func _aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for c in n.find_children("*", "GeometryInstance3D", true, false):
		var g := c as GeometryInstance3D
		if c is GPUParticles3D or c is CPUParticles3D:
			continue
		var bb: AABB = g.global_transform * g.get_aabb()
		if first:
			out = bb
			first = false
		else:
			out = out.merge(bb)
	return out

## Длинные тонкие вещи (копьё, лук, удочка): утолщаем поперёк оси, чтобы значок читался,
## кадр кренится так, чтобы вещь шла по диагонали, затем обрезка по рамке (_fit_tight).
const THIN := ["bog_pole", "branch", "axe", "spear", "shovel", "bow", "arrow", "rifle", "handle", "ladle", "fishing_rod", "torch", "ice_pick"]
const TIGHT_ONLY := ["b_snare", "b_deadfall"]

func _prepare_thin(id: String) -> void:
	thin_axis = -1
	tight = id in THIN or id in TIGHT_ONLY
	if id not in THIN:
		return
	var bb := _aabb(cur)
	var sz := bb.size
	var ax := 0
	if sz.y > sz[ax]:
		ax = 1
	if sz.z > sz[ax]:
		ax = 2
	thin_axis = ax
	var k := 2.6
	var sc := Vector3(k, k, k)
	sc[ax] = 1.0
	cur.scale = sc

func _roll_diagonal(c: Vector3, bb: AABB) -> void:
	var dirv := Vector3.ZERO
	dirv[thin_axis] = 1.0
	var half := bb.size[thin_axis] * 0.5
	var best := 0.0
	var best_err := 1e9
	for roll: float in [0.0, 0.4, 0.8, 1.2, 1.6, 2.0, 2.4, 2.8, -0.4, -0.8, -1.2, -1.6, -2.0, -2.4, -2.8]:
		cam.look_at(c, Vector3.UP)
		cam.rotate_object_local(Vector3(0, 0, 1), roll)
		var a := cam.unproject_position(c - dirv * half)
		var b := cam.unproject_position(c + dirv * half)
		var d := b - a
		var ang := absf(atan2(d.y, d.x))    # хотим ±45° / ±135° — диагональ
		var err := minf(absf(ang - PI * 0.25), absf(ang - PI * 0.75))
		if err < best_err:
			best_err = err
			best = roll
	cam.look_at(c, Vector3.UP)
	cam.rotate_object_local(Vector3(0, 0, 1), best)

## Обрезка по непрозрачной рамке и вписывание в квадрат с полями.
func _fit_tight(img: Image) -> Image:
	var r := img.get_used_rect()
	if r.size.x < 2 or r.size.y < 2:
		return img
	var m := int(float(maxi(r.size.x, r.size.y)) * 0.05) + 1
	var side := maxi(r.size.x, r.size.y) + m * 2
	var out := Image.create(side, side, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	out.blit_rect(img.get_region(r), Rect2i(Vector2i.ZERO, r.size), Vector2i((side - r.size.x) / 2, (side - r.size.y) / 2))
	return out

func _process(_d: float) -> void:
	if ji >= jobs.size():
		print("icons done ", jobs.size())
		get_tree().quit()
		return
	var j: Array = jobs[ji]
	if wait == 0:
		if cur != null:
			cur.queue_free()
		cur = (j[1] as Callable).call()
		add_child(cur)
		_prepare_thin(String(j[0]))
		for p in cur.find_children("*", "GPUParticles3D", true, false):
			(p as GPUParticles3D).visible = false
		for l in cur.find_children("*", "OmniLight3D", true, false):
			(l as OmniLight3D).visible = false
	if wait == 1:
		var bb := _aabb(cur)
		var c := bb.get_center()
		var r := maxf(bb.size.length() * 0.5, 0.05)
		var yaw := deg_to_rad(float(j[2]))
		var pitch := deg_to_rad(float(j[3]))
		var d := r / sin(deg_to_rad(cam.fov * 0.5)) * 0.92
		cam.position = c + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * d
		cam.near = maxf(0.01, d - r * 2.0)
		cam.far = d + r * 3.0
		cam.look_at(c, Vector3.UP)
		if thin_axis >= 0:
			_roll_diagonal(c, bb)
		key.global_transform = Transform3D(Basis.looking_at(c - cam.position + Vector3(0.0, -0.35, 0.0), Vector3.UP), Vector3.ZERO)
	wait += 1
	if wait < 5:
		return
	wait = 0
	var img := get_viewport().get_texture().get_image()
	var h := img.get_height()
	var w := img.get_width()
	var sq := img.get_region(Rect2i((w - h) / 2, 0, h, h))
	if tight:
		sq = _fit_tight(sq)
	sq.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	sq.save_png(dir + "/" + String(j[0]) + ".png")
	ji += 1
