extends RefCounted
## --- core: 3D-модели всех вещей из items.gd (геометрия, не «капли»): для вещей на земле
## (hunt.drop_item) и для значков/миниатюр справочника (студия STUDIO=icons → res://icons).
## Инструменты — tool_models.gd, мясо и шкура — hunt_models.gd, остальное собрано здесь
## из примитивов build_geo.gd (тела вращения, жерди, бруски, гранёные камни).
## make(id) -> Node3D (начало координат — низ вещи, на земле).

const TM = preload("res://scripts/tool_models.gd")
const HM = preload("res://scripts/hunt_models.gd")
const GEO = preload("res://scripts/build_geo.gd")

const C_WOOD := Color(0.62, 0.47, 0.3)
const C_WOOD_D := Color(0.45, 0.32, 0.2)
const C_CLAY_F := Color(0.56, 0.34, 0.24)   # обожжённая глина
const C_CLAY := Color(0.55, 0.47, 0.38)     # сырая
const C_SOUP := Color(0.5, 0.33, 0.16)
const C_TEA := Color(0.55, 0.36, 0.12)
const C_WATER := Color(0.32, 0.45, 0.5)

var geo
var pv

func _init(p_pv) -> void:
	pv = p_pv
	geo = GEO.new(pv)

## Модель вещи (или null, если делать нечего).
func make(id: String) -> Node3D:
	var root := Node3D.new()
	geo.rng.seed = id.hash()
	var tm := TM.mesh_of(id)
	if tm != null:
		# инструмент лежит на боку
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.rotation = Vector3(0, 0, PI * 0.5)
		mi.position.y = 0.03
		root.add_child(mi)
		return root
	match id:
		"meat_raw", "meat_cooked":
			for i in 2:
				var mi2 := MeshInstance3D.new()
				mi2.mesh = HM.meat_mesh(11 + i, id == "meat_cooked")
				mi2.position = Vector3(i * 0.1 - 0.05, 0.0, i * 0.05)
				mi2.rotation.y = i * 1.3
				root.add_child(mi2)
			return root
		"hide", "fur":
			var mi3 := MeshInstance3D.new()
			var flat := func(_x: float, _z: float) -> float: return 0.0
			mi3.mesh = HM.hide_mesh(0.9, Color(0.5, 0.36, 0.24) if id == "hide" else Color(0.42, 0.3, 0.2), Color(0.8, 0.72, 0.6), 7, flat)
			root.add_child(mi3)
			return root
		"carcass_small":
			var n := Node3D.new()
			root.add_child(n)
			preload("res://scripts/animal_model.gd").build(n, "hare", 1.0, true, false)
			n.rotation = Vector3(0, 0.5, PI * 0.5)
			n.position.y = 0.07
			return root
	_build(id)
	geo.emit(root, id, true)
	return root

func _build(id: String) -> void:
	var g = geo
	match id:
		"rifle_round":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.012, 0.0), Vector2(0.012, 0.032), Vector2(0.009, 0.043), Vector2(0.0, 0.043)], Color(0.66, 0.48, 0.22), 10)
			g.lathe("paint", Vector3(0, 0.043, 0), [Vector2(0.0, 0.0), Vector2(0.008, 0.0), Vector2(0.006, 0.016), Vector2(0.0, 0.02)], Color(0.42, 0.39, 0.32), 10)
		"berry":
			for k in 9:
				var a := k * 2.4
				var d := 0.025 * sqrt(float(k))
				g.stone_like("paint", Vector3(cos(a) * d, 0.012 + (0.01 if k < 3 else 0.0), sin(a) * d), Vector3(0.011, 0.011, 0.011), Basis(), Color(0.7, 0.1, 0.12))
			for k in 3:
				var a2 := k * 2.1
				g.tri("paint", Vector3(0, 0.02, 0), Vector3(cos(a2) * 0.07, 0.01, sin(a2) * 0.07), Vector3(cos(a2 + 0.4) * 0.05, 0.015, sin(a2 + 0.4) * 0.05), Color(0.25, 0.42, 0.18))
		"mushroom", "amanita":
			var red := id == "amanita"
			g.lathe("paint", Vector3.ZERO, [Vector2(0.018, 0), Vector2(0.016, 0.06), Vector2(0.012, 0.075), Vector2(0.0, 0.075)], Color(0.94, 0.9, 0.82), 10)
			var cap := Color(0.78, 0.12, 0.08) if red else Color(0.5, 0.31, 0.16)
			g.lathe("paint", Vector3(0, 0.06, 0), [Vector2(0.0, 0.0), Vector2(0.045, 0.004), Vector2(0.05, 0.015), Vector2(0.038, 0.04), Vector2(0.0, 0.05)], cap, 14)
			if red:
				for k in 6:
					var a3 := k * 1.1
					g.stone_like("paint", Vector3(cos(a3) * 0.03, 0.098 - 0.006 * (k % 2), sin(a3) * 0.03), Vector3(0.005, 0.003, 0.005), Basis(), Color(0.97, 0.95, 0.9))
		"twig":
			for k in 4:
				var a4 := k * 0.5 - 0.7
				g.logp(Vector3(-0.22, 0.012 + k * 0.012, a4 * 0.1), Vector3(0.22, 0.015 + k * 0.01, -a4 * 0.08), 0.009, 0.006, Color(0.42, 0.3, 0.2), "bark", true, 5, 0.1)
		"pebble":
			g.stone_like("facet_n", Vector3(0, 0.035, 0), Vector3(0.07, 0.04, 0.055), Basis(Vector3.UP, 0.4), Color(0.55, 0.55, 0.52))
			g.stone_like("facet_n", Vector3(0.08, 0.025, 0.04), Vector3(0.04, 0.028, 0.035), Basis(), Color(0.46, 0.46, 0.44))
		"flint":
			g.stone_like("facet", Vector3(0, 0.02, 0), Vector3(0.06, 0.022, 0.035), Basis(Vector3.UP, 0.8), Color(0.33, 0.3, 0.29))
		"bark":
			# свёрнутая лента бересты
			for k in 10:
				var t0 := k / 10.0
				var t1 := (k + 1) / 10.0
				var a0 := t0 * PI * 1.4
				var a1 := t1 * PI * 1.4
				var r0 := 0.05 - t0 * 0.015
				var r1 := 0.05 - t1 * 0.015
				var p0 := Vector3(cos(a0) * r0, 0.05 + sin(a0) * r0, 0)
				var p1 := Vector3(cos(a1) * r1, 0.05 + sin(a1) * r1, 0)
				g.quad("paint", p0 + Vector3(0, 0, -0.12), p1 + Vector3(0, 0, -0.12), p1 + Vector3(0, 0, 0.12), p0 + Vector3(0, 0, 0.12), Color(0.93, 0.9, 0.82) if k % 3 != 1 else Color(0.8, 0.76, 0.68))
		"fiber":
			for k in 7:
				var o := (k - 3) * 0.008
				g.logp(Vector3(-0.2, 0.01 + absf(o), o), Vector3(0.2, 0.012, o * 1.4), 0.004, 0.003, Color(0.66, 0.56, 0.36).darkened(k * 0.03), "paint", true, 4, 0.0)
			g.lashing(Vector3(0, 0.012, 0), Vector3.RIGHT, 0.02)
		"branch":
			g.logp(Vector3(-0.7, 0.025, 0), Vector3(0.7, 0.02, 0.02), 0.025, 0.016, GEO.C_LOG, "bark")
			g.logp(Vector3(0.2, 0.025, 0.0), Vector3(0.32, 0.03, 0.12), 0.01, 0.006, GEO.C_LOG, "bark")
		"spruce_twigs":
			for k in 3:
				g.frond(Vector3(-0.3, 0.03 + k * 0.02, (k - 1) * 0.1), Vector3(1, 0.05, (k - 1) * 0.15), Vector3.UP, 0.6, 0.22)
		"log":
			g.logp(Vector3(-0.62, 0.13, 0), Vector3(0.62, 0.13, 0), 0.13, 0.12, GEO.C_LOG, "bark")
		"firewood":
			for k in 3:
				var y := 0.05 + (0.07 if k == 2 else 0.0)
				var z := (k - 0.5) * 0.09 if k < 2 else 0.0
				g._split_wood(Vector3(-0.2, y, z), Vector3(0.2, y, z), 0.04)
		"plank":
			g.box("wood", Transform3D(Basis(), Vector3(0, 0.02, 0)), Vector3(1.2, 0.04, 0.22), GEO.C_PLANK)
			g.box("wood", Transform3D(Basis(Vector3.UP, 0.15), Vector3(0.05, 0.06, 0.04)), Vector3(1.1, 0.04, 0.2), GEO.C_PLANK * 0.93)
		"clay":
			g.stone_like("paint", Vector3(0, 0.05, 0), Vector3(0.09, 0.05, 0.08), Basis(Vector3.UP, 0.3), C_CLAY)
			g.stone_like("paint", Vector3(0.07, 0.03, 0.05), Vector3(0.05, 0.03, 0.045), Basis(), C_CLAY * 0.92)
		"moss":
			pv.moss_pad(g.S("moss"), g.S("moss_card"), Vector3(0, 0.03, 0), Vector3(0.16, 0.1, 0.14))
		"bandage":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.035, 0.0), Vector2(0.038, 0.06), Vector2(0.035, 0.12), Vector2(0.0, 0.12)], GEO.C_LINEN, 12)
			g.quad("paint", Vector3(0.036, 0.0, -0.02), Vector3(0.036, 0.0, 0.02), Vector3(0.16, 0.0, 0.03), Vector3(0.16, 0.0, -0.03), GEO.C_LINEN * 0.95)
		"fish_raw", "fish_cooked", "fish_dried":
			var col := Color(0.6, 0.62, 0.6) if id == "fish_raw" else (Color(0.66, 0.46, 0.22) if id == "fish_cooked" else Color(0.55, 0.42, 0.26))
			# веретено на боку: голова → спина → хвост, хвостовой плавник
			g.logp(Vector3(-0.18, 0.04, 0), Vector3(-0.02, 0.045, 0), 0.02, 0.042, col, "paint", true, 10, 0.02)
			g.logp(Vector3(-0.02, 0.045, 0), Vector3(0.15, 0.04, 0), 0.042, 0.012, col, "paint", true, 10, 0.02)
			g.tri("paint", Vector3(0.14, 0.04, 0), Vector3(0.22, 0.08, 0), Vector3(0.22, 0.0, 0), col * 0.85)
			g.tri("paint", Vector3(0.14, 0.04, 0), Vector3(0.22, 0.0, 0), Vector3(0.22, 0.08, 0), col * 0.85)
			g.tri("paint", Vector3(-0.04, 0.08, 0), Vector3(0.04, 0.1, 0), Vector3(0.06, 0.075, 0), col * 0.8)
		"meat_dried":
			for k in 3:
				g.box("paint", Transform3D(Basis(Vector3.UP, k * 0.3), Vector3(k * 0.04, 0.01 + k * 0.012, k * 0.02)), Vector3(0.22, 0.014, 0.05), Color(0.62, 0.27, 0.17))
			g.lashing(Vector3(0.03, 0.03, 0.02), Vector3.FORWARD, 0.02)
		"fur_hat":
			g.lathe("fur", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.13, 0.05), Vector2(0.11, 0.12), Vector2(0.06, 0.17), Vector2(0.0, 0.18)], Color(0.45, 0.33, 0.22), 14)
			g.lathe("fur", Vector3(0, 0.0, 0), [Vector2(0.11, 0.0), Vector2(0.15, 0.01), Vector2(0.15, 0.05), Vector2(0.11, 0.06)], Color(0.55, 0.42, 0.3), 14)
		"fur_coat":
			g.lathe("fur", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.3, 0.0), Vector2(0.26, 0.4), Vector2(0.22, 0.75), Vector2(0.12, 0.82), Vector2(0.0, 0.82)], Color(0.44, 0.32, 0.22), 14)
			for sx: float in [-1.0, 1.0]:
				g.logp(Vector3(sx * 0.2, 0.74, 0), Vector3(sx * 0.42, 0.3, 0.05), 0.08, 0.07, Color(0.42, 0.31, 0.21), "fur")
			g.box("paint", Transform3D(Basis(), Vector3(0, 0.45, 0.24)), Vector3(0.03, 0.75, 0.02), Color(0.3, 0.2, 0.12))
		"fur_boots":
			for sx2: float in [-0.09, 0.09]:
				g.logp(Vector3(sx2, 0.0, -0.02), Vector3(sx2, 0.26, -0.02), 0.06, 0.055, Color(0.45, 0.33, 0.22), "fur")
				g.logp(Vector3(sx2, 0.04, -0.02), Vector3(sx2, 0.04, 0.14), 0.045, 0.04, Color(0.38, 0.28, 0.18), "fur")
		# ---------- деревянная утварь ----------
		"rope":
			# моток верёвки: витки-кольца
			for k in 6:
				var pts: Array = []
				for i in 13:
					var a6 := TAU * i / 12.0
					pts.append(Vector3(cos(a6) * (0.09 - k * 0.004), 0.012 + k * 0.009, sin(a6) * (0.07 - k * 0.003)))
				for i in 12:
					g.logp(pts[i], pts[i + 1], 0.008, 0.008, GEO.C_FIBER.darkened(k * 0.03), "paint", false, 5, 0.0)
		"handle":
			g.logp(Vector3(-0.3, 0.025, 0), Vector3(0.0, 0.022, 0.0), 0.02, 0.018, C_WOOD, "wood")
			g.logp(Vector3(0.0, 0.022, 0), Vector3(0.28, 0.03, 0.04), 0.018, 0.024, C_WOOD, "wood")
		"spoon":
			g.lathe("wood", Vector3(0.09, 0.0, 0), [Vector2(0.0, 0.0), Vector2(0.025, 0.004), Vector2(0.032, 0.014), Vector2(0.028, 0.016), Vector2(0.0, 0.008)], C_WOOD, 10)
			g.logp(Vector3(0.06, 0.012, 0), Vector3(-0.12, 0.03, 0), 0.007, 0.008, C_WOOD, "wood", true, 6, 0.0)
		"mug":
			_cup(Vector3.ZERO, 0.045, 0.1, C_WOOD, "wood")
			g.logp(Vector3(0.05, 0.03, 0), Vector3(0.075, 0.05, 0), 0.008, 0.008, C_WOOD_D, "wood", true, 6, 0.0)
			g.logp(Vector3(0.075, 0.05, 0), Vector3(0.05, 0.08, 0), 0.008, 0.008, C_WOOD_D, "wood", true, 6, 0.0)
		"bowl", "clay_bowl":
			var cb := C_WOOD if id == "bowl" else C_CLAY_F
			var key := "wood" if id == "bowl" else "paint"
			g.lathe(key, Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.1, 0.04), Vector2(0.11, 0.065), Vector2(0.1, 0.065), Vector2(0.085, 0.03), Vector2(0.0, 0.012)], cb, 16)
		"ladle":
			g.lathe("wood", Vector3(0.0, 0.0, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.005), Vector2(0.05, 0.035), Vector2(0.045, 0.04), Vector2(0.0, 0.012)], C_WOOD, 12)
			g.logp(Vector3(0.045, 0.035, 0), Vector3(0.32, 0.12, 0), 0.009, 0.008, C_WOOD, "wood", true, 6, 0.0)
		# ---------- глина ----------
		"clay_pot":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.07, 0.0), Vector2(0.11, 0.07), Vector2(0.105, 0.14), Vector2(0.08, 0.17), Vector2(0.09, 0.185), Vector2(0.08, 0.185), Vector2(0.07, 0.17), Vector2(0.0, 0.06)], C_CLAY_F, 16)
			for k in 2:
				g.lathe("paint", Vector3(0, 0.1 + k * 0.025, 0), [Vector2(0.108, 0.0), Vector2(0.112, 0.004), Vector2(0.108, 0.008)], C_CLAY_F * 0.8, 16)
		"jug", "water":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.09, 0.08), Vector2(0.075, 0.15), Vector2(0.035, 0.2), Vector2(0.03, 0.25), Vector2(0.04, 0.26), Vector2(0.025, 0.26), Vector2(0.0, 0.2)], C_CLAY_F, 14)
			g.logp(Vector3(0.03, 0.235, 0), Vector3(0.095, 0.2, 0), 0.01, 0.01, C_CLAY_F * 0.9, "paint", true, 6, 0.0)
			g.logp(Vector3(0.095, 0.2, 0), Vector3(0.08, 0.11, 0), 0.01, 0.01, C_CLAY_F * 0.9, "paint", true, 6, 0.0)
			if id == "water":
				g.lathe("paint", Vector3(0, 0.25, 0), [Vector2(0.0, 0.0), Vector2(0.026, 0.0)], C_WATER, 10)
		"oil_lamp":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.04, 0.0), Vector2(0.07, 0.03), Vector2(0.065, 0.04), Vector2(0.05, 0.02), Vector2(0.0, 0.015)], C_CLAY_F, 14)
			g.tri("paint", Vector3(0.05, 0.035, -0.02), Vector3(0.11, 0.04, 0.0), Vector3(0.05, 0.035, 0.02), C_CLAY_F * 0.9)
			g.logp(Vector3(0.09, 0.035, 0), Vector3(0.1, 0.055, 0), 0.004, 0.004, GEO.C_FIBER, "paint", true, 5, 0.0)
			g.stone_like("paint_f", Vector3(0.1, 0.07, 0), Vector3(0.008, 0.02, 0.008), Basis(), Color(1.0, 0.75, 0.3))
		"fat":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.065, 0.03), Vector2(0.0, 0.04)], Color(0.92, 0.88, 0.74), 12)
		"stew", "fish_soup":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.1, 0.04), Vector2(0.11, 0.065), Vector2(0.1, 0.065), Vector2(0.085, 0.03), Vector2(0.0, 0.012)], C_CLAY_F, 16)
			g.lathe("paint", Vector3(0, 0.05, 0), [Vector2(0.0, 0.0), Vector2(0.098, 0.0)], C_SOUP if id == "stew" else Color(0.75, 0.66, 0.42), 16)
			for k in 4:
				var a5 := k * 1.6
				g.stone_like("paint", Vector3(cos(a5) * 0.05, 0.055, sin(a5) * 0.05), Vector3(0.018, 0.01, 0.015), Basis(), Color(0.45, 0.24, 0.15) if id == "stew" else Color(0.85, 0.8, 0.7))
		"broth", "tea":
			_cup(Vector3.ZERO, 0.045, 0.1, C_WOOD, "wood")
			g.lathe("paint", Vector3(0, 0.085, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.0)], C_TEA if id == "tea" else C_SOUP, 12)
			if id == "tea":
				g.frond(Vector3(0.02, 0.09, 0.0), Vector3(0.6, 1.0, 0.1), Vector3.FORWARD, 0.05, 0.025)
		# ---------- таёжный набор: сырьё ----------
		"resin":
			# янтарная капля-наплыв на кусочке коры
			g.box("wood", Transform3D(Basis(Vector3.UP, 0.3), Vector3(0, 0.01, 0)), Vector3(0.14, 0.02, 0.1), Color(0.34, 0.24, 0.16))
			for k in 3:
				g.stone_like("paint_f", Vector3(-0.03 + k * 0.03, 0.035 + (0.012 if k == 1 else 0.0), 0.0 + k * 0.01), Vector3(0.026 - k * 0.003, 0.03, 0.024), Basis(), Color(0.86, 0.6, 0.18))
		"yarrow", "ivan":
			var fl := Color(0.92, 0.9, 0.84) if id == "yarrow" else Color(0.74, 0.3, 0.52)
			for k in 4:
				var o := Vector3(-0.04 + k * 0.03, 0.0, (k % 2) * 0.03 - 0.015)
				g.logp(o, o + Vector3(0.015 * (k - 1.5), 0.24 + k * 0.015, 0.01), 0.004, 0.003, Color(0.34, 0.5, 0.22), "paint", false, 5, 0.0)
				var tp := o + Vector3(0.015 * (k - 1.5), 0.25 + k * 0.015, 0.01)
				for j in 5:
					var a7 := TAU * j / 5.0
					g.stone_like("paint", tp + Vector3(cos(a7) * 0.02, 0.004, sin(a7) * 0.02), Vector3(0.013, 0.007, 0.013), Basis(), fl)
				g.frond(o + Vector3(0, 0.07, 0), Vector3(1 if k % 2 == 0 else -1, 0.3, 0), Vector3.UP, 0.1, 0.03)
		"plantain":
			# розетка широких жилковатых листьев и колосок
			for k in 6:
				var ap := TAU * k / 6.0
				g.frond(Vector3(0, 0.02, 0), Vector3(cos(ap), 0.35, sin(ap)), Vector3.UP, 0.15, 0.06, 0.1)
			g.logp(Vector3(0, 0.02, 0), Vector3(0.01, 0.2, 0), 0.004, 0.003, Color(0.4, 0.5, 0.25), "paint", false, 5, 0.0)
			g.logp(Vector3(0.01, 0.2, 0), Vector3(0.012, 0.27, 0), 0.008, 0.004, Color(0.45, 0.4, 0.2), "paint", true, 6, 0.0)
		"chamomile", "hypericum":
			var fl2 := Color(0.97, 0.97, 0.94) if id == "chamomile" else Color(0.98, 0.82, 0.12)
			for k in 4:
				var o2 := Vector3(-0.045 + k * 0.03, 0.0, (k % 2) * 0.03 - 0.015)
				g.logp(o2, o2 + Vector3(0.012 * (k - 1.5), 0.2 + k * 0.012, 0.01), 0.004, 0.003, Color(0.34, 0.5, 0.22), "paint", false, 5, 0.0)
				var tp2 := o2 + Vector3(0.012 * (k - 1.5), 0.21 + k * 0.012, 0.01)
				for j in 8:
					var a10 := TAU * j / 8.0
					g.stone_like("paint", tp2 + Vector3(cos(a10) * 0.026, 0.002, sin(a10) * 0.026), Vector3(0.013, 0.004, 0.006), Basis(Vector3.UP, -a10), fl2)
				g.stone_like("paint", tp2 + Vector3(0, 0.006, 0), Vector3(0.012, 0.009, 0.012), Basis(), Color(0.95, 0.75, 0.1) if id == "chamomile" else Color(0.85, 0.55, 0.08))
				g.frond(o2 + Vector3(0, 0.06, 0), Vector3(1 if k % 2 == 0 else -1, 0.3, 0), Vector3.UP, 0.08, 0.02)
		"cedar_nut":
			for k in 7:
				var a8 := k * 2.3
				var d8 := 0.022 * sqrt(float(k))
				g.stone_like("paint", Vector3(cos(a8) * d8, 0.01 + (0.008 if k > 4 else 0.0), sin(a8) * d8), Vector3(0.012, 0.01, 0.009), Basis(Vector3.UP, a8), Color(0.55, 0.36, 0.2))
		"rosehip":
			for k in 6:
				var a9 := k * 1.9
				var d9 := 0.026 * sqrt(float(k))
				g.stone_like("paint", Vector3(cos(a9) * d9, 0.014, sin(a9) * d9), Vector3(0.012, 0.016, 0.012), Basis(), Color(0.78, 0.16, 0.1))
			g.frond(Vector3(0, 0.03, 0), Vector3(1, 0.1, 0.3), Vector3.UP, 0.1, 0.04)
		"leather":
			# свёрнутая выделанная шкура
			for k in 7:
				var t1 := k / 7.0
				var t2 := (k + 1) / 7.0
				var a1 := t1 * PI * 1.8
				var a2 := t2 * PI * 1.8
				var r1 := 0.07 - t1 * 0.03
				var r2 := 0.07 - t2 * 0.03
				g.quad("paint", Vector3(cos(a1) * r1, 0.07 + sin(a1) * r1, -0.14), Vector3(cos(a2) * r2, 0.07 + sin(a2) * r2, -0.14), Vector3(cos(a2) * r2, 0.07 + sin(a2) * r2, 0.14), Vector3(cos(a1) * r1, 0.07 + sin(a1) * r1, 0.14), Color(0.55, 0.38, 0.22).darkened(0.05 * (k % 2)))
			g.lashing(Vector3(0, 0.07, 0.0), Vector3.FORWARD, 0.075)
		# ---------- снасти ----------
		"hook":
			g.logp(Vector3(0, 0.0, 0), Vector3(0, 0.09, 0), 0.004, 0.004, Color(0.42, 0.4, 0.38), "paint", true, 5, 0.0)
			g.logp(Vector3(0, 0.0, 0), Vector3(0.025, -0.01, 0), 0.004, 0.003, Color(0.42, 0.4, 0.38), "paint", true, 5, 0.0)
			g.logp(Vector3(0.025, -0.01, 0), Vector3(0.03, 0.025, 0), 0.003, 0.002, Color(0.5, 0.48, 0.45), "paint", true, 5, 0.0)
			g.lashing(Vector3(0, 0.085, 0), Vector3.UP, 0.006)
		"fishing_rod":
			g.logp(Vector3(-0.8, 0.03, 0), Vector3(0.8, 0.1, 0.0), 0.02, 0.006, GEO.C_LOG, "bark", true, 8, 0.04)
			g.lashing(Vector3(-0.6, 0.04, 0), Vector3.RIGHT, 0.022)
			g.logp(Vector3(0.8, 0.1, 0), Vector3(0.82, -0.12, 0.0), 0.002, 0.002, GEO.C_FIBER, "paint", false, 4, 0.0)
			g.logp(Vector3(0.82, -0.12, 0), Vector3(0.83, -0.16, 0.0), 0.003, 0.002, Color(0.45, 0.43, 0.4), "paint", false, 4, 0.0)
		"fish_net":
			# разложенная сеть: ячейки из лыка и поплавки
			for i in 7:
				g.logp(Vector3(-0.3, 0.01, -0.21 + i * 0.07), Vector3(0.3, 0.012, -0.21 + i * 0.07), 0.004, 0.004, GEO.C_FIBER, "paint", false, 4, 0.0)
			for j in 9:
				g.logp(Vector3(-0.3 + j * 0.075, 0.01, -0.21), Vector3(-0.3 + j * 0.075, 0.012, 0.21), 0.004, 0.004, GEO.C_FIBER, "paint", false, 4, 0.0)
			for k in 4:
				g.logp(Vector3(-0.2 + k * 0.14, 0.015, -0.22), Vector3(-0.2 + k * 0.14, 0.03, -0.22), 0.018, 0.014, GEO.C_LOG, "bark", true, 6, 0.0)
		"flask":
			# берестяной туесок: цилиндр с крышкой и лыковой ручкой
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.056, 0.08), Vector2(0.05, 0.14), Vector2(0.0, 0.14)], Color(0.9, 0.86, 0.76), 14)
			g.lathe("paint", Vector3(0, 0.14, 0), [Vector2(0.0, 0.0), Vector2(0.054, 0.0), Vector2(0.056, 0.016), Vector2(0.0, 0.02)], Color(0.62, 0.5, 0.34), 14)
			for k in 3:
				g.lathe("paint", Vector3(0, 0.03 + k * 0.04, 0), [Vector2(0.052, 0.0), Vector2(0.059, 0.003), Vector2(0.052, 0.006)], Color(0.22, 0.17, 0.12), 14)
			g.logp(Vector3(-0.05, 0.12, 0), Vector3(0.0, 0.2, 0), 0.004, 0.004, GEO.C_FIBER, "paint", false, 4, 0.0)
			g.logp(Vector3(0.0, 0.2, 0), Vector3(0.05, 0.12, 0), 0.004, 0.004, GEO.C_FIBER, "paint", false, 4, 0.0)
		"water_skin":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.07, 0.015), Vector2(0.1, 0.09), Vector2(0.08, 0.17), Vector2(0.035, 0.22), Vector2(0.02, 0.27), Vector2(0.0, 0.27)], Color(0.55, 0.37, 0.22), 14)
			g.lashing(Vector3(0, 0.25, 0), Vector3.UP, 0.025)
			g.logp(Vector3(0, 0.26, 0), Vector3(0.0, 0.3, 0), 0.016, 0.01, Color(0.4, 0.28, 0.18), "paint", true, 6, 0.0)
		# ---------- одежда ----------
		"hide_cap", "hide_gloves", "fur_mittens":
			var lc := Color(0.5, 0.35, 0.22) if id != "fur_mittens" else Color(0.5, 0.38, 0.27)
			if id == "hide_cap":
				g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.11, 0.0), Vector2(0.12, 0.05), Vector2(0.1, 0.11), Vector2(0.05, 0.15), Vector2(0.0, 0.16)], lc, 14)
				g.lathe("paint", Vector3.ZERO, [Vector2(0.11, 0.0), Vector2(0.135, 0.0), Vector2(0.135, 0.03), Vector2(0.11, 0.03)], lc.darkened(0.2), 14)
			else:
				for sx2: float in [-0.065, 0.065]:
					var fk := "fur" if id == "fur_mittens" else "paint"
					g.logp(Vector3(sx2, 0.0, 0), Vector3(sx2, 0.1, 0), 0.04, 0.045, lc, fk, true, 10, 0.0)
					g.stone_like(fk, Vector3(sx2, 0.13, 0), Vector3(0.045, 0.045, 0.035), Basis(), lc)
					g.stone_like(fk, Vector3(sx2 + (0.036 if sx2 < 0 else -0.036), 0.1, 0.01), Vector3(0.016, 0.03, 0.016), Basis(), lc)
					g.logp(Vector3(sx2, 0.0, 0), Vector3(sx2, 0.02, 0), 0.047, 0.047, Color(0.62, 0.52, 0.34), "paint", true, 10, 0.0)
		"bast_shirt", "hide_jacket":
			var jc := Color(0.7, 0.6, 0.38) if id == "bast_shirt" else Color(0.5, 0.34, 0.2)
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.28, 0.0), Vector2(0.25, 0.4), Vector2(0.21, 0.7), Vector2(0.11, 0.78), Vector2(0.0, 0.78)], jc, 14)
			for sx3: float in [-1.0, 1.0]:
				g.logp(Vector3(sx3 * 0.2, 0.7, 0), Vector3(sx3 * 0.46, 0.3 if id == "hide_jacket" else 0.45, 0.05), 0.08, 0.065, jc * 0.95, "paint", true, 10, 0.0)
			g.box("paint", Transform3D(Basis(), Vector3(0, 0.38, 0.235)), Vector3(0.025, 0.7, 0.02), jc.darkened(0.35))
			if id == "hide_jacket":
				for yy: float in [0.12, 0.28, 0.44, 0.6]:
					g.lathe("paint", Vector3(0.0, yy, 0.25), [Vector2(0.0, 0.0), Vector2(0.014, 0.0), Vector2(0.014, 0.01), Vector2(0.0, 0.012)], Color(0.82, 0.74, 0.55), 8)
			else:
				for k in 6:
					g.box("paint", Transform3D(Basis(), Vector3(0, 0.1 + k * 0.12, 0.257)), Vector3(0.3, 0.012, 0.012), jc.lightened(0.18))
		"hide_pants", "fur_pants":
			var pc := Color(0.48, 0.33, 0.2) if id == "hide_pants" else Color(0.45, 0.34, 0.24)
			var pk := "paint" if id == "hide_pants" else "fur"
			for sx4: float in [-0.1, 0.1]:
				g.logp(Vector3(sx4, 0.08, 0), Vector3(sx4 * 1.25, 0.62, 0), 0.075, 0.1, pc, pk, true, 10, 0.0)
			g.logp(Vector3(-0.2, 0.66, 0), Vector3(0.2, 0.66, 0), 0.1, 0.1, pc.darkened(0.15), "paint", true, 10, 0.0)
			g.lashing(Vector3(0, 0.66, 0.0), Vector3.RIGHT, 0.11)
		"bast_shoes", "hide_boots":
			var bc := Color(0.7, 0.58, 0.34) if id == "bast_shoes" else Color(0.42, 0.28, 0.17)
			for sx5: float in [-0.09, 0.09]:
				var ht := 0.1 if id == "bast_shoes" else 0.26
				g.logp(Vector3(sx5, 0.0, -0.02), Vector3(sx5, ht, -0.02), 0.058, 0.05, bc, "paint", true, 10, 0.0)
				g.logp(Vector3(sx5, 0.035, -0.02), Vector3(sx5, 0.035, 0.15), 0.048, 0.04, bc * 0.9, "paint", true, 10, 0.0)
				if id == "bast_shoes":
					for k in 4:
						g.box("paint", Transform3D(Basis(Vector3.UP, 0.4), Vector3(sx5, 0.02 + k * 0.022, 0.03)), Vector3(0.1, 0.008, 0.012), bc.lightened(0.15))
				else:
					g.logp(Vector3(sx5, ht, -0.02), Vector3(sx5, ht + 0.02, -0.02), 0.062, 0.062, Color(0.62, 0.5, 0.34), "paint", true, 10, 0.0)
		"snowshoes":
			for sx6: float in [-0.12, 0.12]:
				# овальная рама из гнутой жерди и плетёная сетка
				var pts6: Array = []
				for i in 17:
					var a6 := TAU * i / 16.0
					pts6.append(Vector3(sx6 + cos(a6) * 0.09, 0.02, sin(a6) * 0.27 + (0.04 if sin(a6) > 0 else 0.0)))
				for i in 16:
					g.logp(pts6[i], pts6[i + 1], 0.012, 0.012, GEO.C_LOG, "bark", false, 5, 0.0)
				for k in 7:
					g.logp(Vector3(sx6 - 0.09, 0.02, -0.2 + k * 0.07), Vector3(sx6 + 0.09, 0.02, -0.2 + k * 0.07), 0.004, 0.004, GEO.C_FIBER, "paint", false, 4, 0.0)
				g.logp(Vector3(sx6, 0.02, -0.27), Vector3(sx6, 0.02, 0.31), 0.006, 0.006, GEO.C_FIBER, "paint", false, 4, 0.0)
		"skis":
			for sx7: float in [-0.09, 0.09]:
				g.box("wood", Transform3D(Basis(), Vector3(sx7, 0.02, 0)), Vector3(0.07, 0.025, 1.4), GEO.C_PLANK)
				g.box("wood", Transform3D(Basis().rotated(Vector3.RIGHT, 0.5), Vector3(sx7, 0.05, 0.74)), Vector3(0.07, 0.025, 0.16), GEO.C_PLANK)
				g.box("paint", Transform3D(Basis(), Vector3(sx7, 0.04, 0.0)), Vector3(0.075, 0.012, 0.18), Color(0.34, 0.22, 0.14))
				g.lashing(Vector3(sx7, 0.045, 0.0), Vector3.RIGHT, 0.04)
			# лыжные палки рядом: древко, ручка, кольцо у острия
			for sp: float in [-0.27, 0.27]:
				g.logp(Vector3(sp, 0.03, -0.62), Vector3(sp + 0.02, 0.03, 0.62), 0.011, 0.008, Color(0.74, 0.6, 0.36), "paint", true, 6, 0.0)
				g.logp(Vector3(sp, 0.035, -0.62), Vector3(sp, 0.035, -0.5), 0.018, 0.018, Color(0.27, 0.17, 0.1), "paint", true, 6, 0.0)
				g.stone_like("paint", Vector3(sp + 0.019, 0.03, 0.52), Vector3(0.05, 0.012, 0.05), Basis(), Color(0.3, 0.2, 0.12))
		# ---------- рюкзаки ----------
		"pack_bark", "pack_hide", "pack_frame":
			var kc := Color(0.9, 0.86, 0.76) if id == "pack_bark" else Color(0.5, 0.34, 0.2)
			var kk := "paint"
			var h7 := 0.4 if id != "pack_frame" else 0.3
			if id == "pack_frame":
				# рама из жердей и мешок поверх
				for sx8: float in [-0.17, 0.17]:
					g.logp(Vector3(sx8, 0.0, -0.05), Vector3(sx8, 0.62, -0.05), 0.016, 0.014, GEO.C_LOG, "bark", true, 6, 0.03)
				for yy2: float in [0.05, 0.3, 0.58]:
					g.logp(Vector3(-0.17, yy2, -0.05), Vector3(0.17, yy2, -0.05), 0.014, 0.014, GEO.C_LOG, "bark", true, 6, 0.0)
			g.lathe(kk, Vector3(0, 0.02 if id != "pack_frame" else 0.14, 0), [Vector2(0.0, 0.0), Vector2(0.17, 0.0), Vector2(0.2, h7 * 0.5), Vector2(0.17, h7), Vector2(0.0, h7)], kc, 14)
			g.lathe(kk, Vector3(0, (0.02 if id != "pack_frame" else 0.14) + h7, 0), [Vector2(0.0, 0.0), Vector2(0.17, 0.0), Vector2(0.15, 0.06), Vector2(0.0, 0.09)], kc.darkened(0.12), 14)
			g.lashing(Vector3(0, h7 * 0.9 + (0.02 if id != "pack_frame" else 0.14), 0), Vector3.UP, 0.172)
			for sx9: float in [-0.1, 0.1]:
				g.logp(Vector3(sx9, h7 * 0.8 + 0.02, 0.17), Vector3(sx9, 0.05, 0.14), 0.014, 0.014, GEO.C_FIBER, "paint", false, 5, 0.0)
		# ---------- лекарства ----------
		"poultice":
			g.stone_like("paint", Vector3(0, 0.03, 0), Vector3(0.06, 0.03, 0.05), Basis(), Color(0.34, 0.42, 0.2))
			g.frond(Vector3(0.01, 0.05, 0), Vector3(1, 0.1, 0.2), Vector3.UP, 0.1, 0.04)
			g.lashing(Vector3(0, 0.03, 0), Vector3.UP, 0.055)
		"salve":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.045, 0.0), Vector2(0.05, 0.035), Vector2(0.045, 0.045), Vector2(0.0, 0.045)], C_CLAY_F, 12)
			g.lathe("paint", Vector3(0, 0.043, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.0), Vector2(0.0, 0.01)], Color(0.62, 0.52, 0.18), 12)
		"splint":
			g.logp(Vector3(-0.3, 0.02, -0.02), Vector3(0.3, 0.02, -0.02), 0.014, 0.012, GEO.C_LOG, "bark", true, 6, 0.0)
			g.logp(Vector3(-0.3, 0.02, 0.02), Vector3(0.3, 0.02, 0.02), 0.014, 0.012, GEO.C_LOG, "bark", true, 6, 0.0)
			for k in 3:
				g.lashing(Vector3(-0.2 + k * 0.2, 0.02, 0), Vector3.RIGHT, 0.028)
		"herbal_tea", "rosehip_tea", "chamomile_tea", "hypericum_tea":
			_cup(Vector3.ZERO, 0.045, 0.1, C_WOOD, "wood")
			var tcol := Color(0.7, 0.46, 0.14)
			if id == "rosehip_tea":
				tcol = Color(0.72, 0.22, 0.12)
			elif id == "chamomile_tea":
				tcol = Color(0.86, 0.74, 0.3)
			elif id == "hypericum_tea":
				tcol = Color(0.62, 0.3, 0.12)
			g.lathe("paint", Vector3(0, 0.085, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.0)], tcol, 12)
			g.logp(Vector3(0.05, 0.03, 0), Vector3(0.075, 0.05, 0), 0.008, 0.008, C_WOOD_D, "wood", true, 6, 0.0)
		"morse":
			_cup(Vector3.ZERO, 0.045, 0.1, C_WOOD, "wood")
			g.lathe("paint", Vector3(0, 0.085, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.0)], Color(0.6, 0.1, 0.16), 12)
		# ---------- еда ----------
		"baked_mushroom":
			for k in 3:
				g.lathe("paint", Vector3(-0.05 + k * 0.05, 0.0, (k % 2) * 0.04), [Vector2(0.014, 0), Vector2(0.012, 0.04), Vector2(0.0, 0.04)], Color(0.86, 0.78, 0.6), 8)
				g.lathe("paint", Vector3(-0.05 + k * 0.05, 0.04, (k % 2) * 0.04), [Vector2(0.0, 0.0), Vector2(0.032, 0.002), Vector2(0.03, 0.014), Vector2(0.0, 0.026)], Color(0.45, 0.28, 0.14), 10)
		"mushroom_soup":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.1, 0.04), Vector2(0.11, 0.065), Vector2(0.1, 0.065), Vector2(0.085, 0.03), Vector2(0.0, 0.012)], C_CLAY_F, 16)
			g.lathe("paint", Vector3(0, 0.05, 0), [Vector2(0.0, 0.0), Vector2(0.098, 0.0)], Color(0.62, 0.5, 0.32), 16)
			for k in 4:
				var a10 := k * 1.6
				g.stone_like("paint", Vector3(cos(a10) * 0.05, 0.055, sin(a10) * 0.05), Vector3(0.02, 0.01, 0.017), Basis(), Color(0.4, 0.26, 0.14))
		"smoked_meat", "smoked_fish":
			if id == "smoked_meat":
				for k in 3:
					g.box("paint", Transform3D(Basis(Vector3.UP, k * 0.35), Vector3(k * 0.04, 0.012 + k * 0.014, k * 0.02)), Vector3(0.22, 0.03, 0.07), Color(0.62, 0.34, 0.17))
			else:
				g.logp(Vector3(-0.18, 0.04, 0), Vector3(-0.02, 0.045, 0), 0.02, 0.04, Color(0.72, 0.5, 0.2), "paint", true, 10, 0.02)
				g.logp(Vector3(-0.02, 0.045, 0), Vector3(0.15, 0.04, 0), 0.04, 0.012, Color(0.72, 0.5, 0.2), "paint", true, 10, 0.02)
				g.tri("paint", Vector3(0.14, 0.04, 0), Vector3(0.22, 0.08, 0), Vector3(0.22, 0.0, 0), Color(0.4, 0.27, 0.12))
				g.tri("paint", Vector3(0.14, 0.04, 0), Vector3(0.22, 0.0, 0), Vector3(0.22, 0.08, 0), Color(0.4, 0.27, 0.12))
		"table":
			g.box("wood", Transform3D(Basis(), Vector3(0, 0.36, 0)), Vector3(0.7, 0.04, 0.45), GEO.C_PLANK)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					g.logp(Vector3(sx * 0.3, 0.0, sz * 0.18), Vector3(sx * 0.3, 0.34, sz * 0.18), 0.03, 0.027, GEO.C_LOG, "bark")
		"raft":
			# семь брёвен на лыке, две поперечины, настил (как scripts/raft.gd), брёвна вдоль x
			for k in 7:
				var zz := -0.39 + k * 0.13
				g.logp(Vector3(-0.62, 0.065, zz), Vector3(0.62, 0.065, zz), 0.065, 0.06, GEO.C_LOG.darkened(0.06 * (k % 3)), "bark")
			for xx: float in [-0.38, 0.38]:
				g.box("wood", Transform3D(Basis(), Vector3(xx, 0.145, 0.0)), Vector3(0.08, 0.035, 1.0), GEO.C_PLANK)
				g.lashing(Vector3(xx, 0.16, -0.3), Vector3.FORWARD, 0.03)
				g.lashing(Vector3(xx, 0.16, 0.3), Vector3.FORWARD, 0.03)
			for xx: float in [-0.2, 0.2]:
				g.box("wood", Transform3D(Basis(), Vector3(xx, 0.17, 0.0)), Vector3(0.3, 0.025, 0.8), GEO.C_PLANK * 0.95)
		"bone":
			# крупная трубчатая кость с утолщёнными концами
			var bc := Color(0.86, 0.82, 0.72)
			g.logp(Vector3(-0.13, 0.04, 0), Vector3(0.13, 0.04, 0.01), 0.022, 0.02, bc, "paint", true, 8, 0.0)
			for bx: float in [-0.14, 0.14]:
				g.stone_like("paint", Vector3(bx, 0.045, 0), Vector3(0.036, 0.03, 0.032), Basis(), bc * 0.96)
				g.stone_like("paint", Vector3(bx, 0.045, 0.03 if bx < 0.0 else -0.025), Vector3(0.026, 0.026, 0.024), Basis(), bc * 0.92)
		"spoiled":
			# позеленевший кусок с тёмными пятнами
			for k in 2:
				g.stone_like("paint", Vector3(k * 0.07 - 0.035, 0.03, k * 0.03), Vector3(0.07, 0.03, 0.05), Basis(Vector3.UP, k * 1.1), Color(0.38, 0.4, 0.2))
			g.stone_like("paint", Vector3(0.0, 0.055, 0.0), Vector3(0.03, 0.012, 0.026), Basis(), Color(0.24, 0.3, 0.16))
		"pemmican":
			# два плотных бруска, перевязанных лыком
			for k in 2:
				g.box("paint", Transform3D(Basis(Vector3.UP, k * 0.5 - 0.2), Vector3(k * 0.02, 0.02 + k * 0.034, 0)), Vector3(0.17, 0.034, 0.075), Color(0.42, 0.24, 0.17))
			g.lashing(Vector3(0.0, 0.04, 0.0), Vector3.RIGHT, 0.045)
		"ice_pick":
			# жердь с костяным остриём
			g.logp(Vector3(-0.6, 0.03, 0), Vector3(0.45, 0.03, 0.01), 0.022, 0.018, GEO.C_LOG, "bark")
			g.logp(Vector3(0.45, 0.03, 0.01), Vector3(0.62, 0.03, 0.012), 0.025, 0.004, Color(0.86, 0.82, 0.72), "paint", true, 6, 0.0)
			g.lashing(Vector3(0.44, 0.03, 0.01), Vector3.RIGHT, 0.03)
		"bog_pole":
			# длинная жердь с обмотанной лыком рукоятью и вилкой-упором на конце
			g.logp(Vector3(-0.8, 0.03, 0), Vector3(0.8, 0.03, 0.02), 0.03, 0.022, GEO.C_LOG, "bark")
			g.logp(Vector3(0.8, 0.03, 0.02), Vector3(0.9, 0.03, 0.1), 0.014, 0.01, GEO.C_LOG, "bark")
			g.logp(Vector3(0.8, 0.03, 0.02), Vector3(0.9, 0.03, -0.06), 0.014, 0.01, GEO.C_LOG, "bark")
			for k in 4:
				g.lashing(Vector3(-0.62 + k * 0.05, 0.03, 0.0), Vector3.RIGHT, 0.03)
		# ---------- огород: семена, овощи, сушёное ----------
		"seed_radish", "seed_turnip", "seed_onion", "seed_carrot", "seed_cabbage", "seed_pea":
			# холщовый мешочек, перевязанный лыком, рядом несколько семян
			var sc: Color = {"seed_radish": Color(0.74, 0.2, 0.22), "seed_turnip": Color(0.62, 0.45, 0.62), "seed_onion": Color(0.8, 0.62, 0.3), "seed_carrot": Color(0.9, 0.5, 0.15), "seed_cabbage": Color(0.45, 0.65, 0.4), "seed_pea": Color(0.5, 0.7, 0.3)}[id]
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.005), Vector2(0.065, 0.04), Vector2(0.045, 0.085), Vector2(0.02, 0.105), Vector2(0.0, 0.105)], Color(0.78, 0.72, 0.58), 12)
			g.lashing(Vector3(0, 0.09, 0), Vector3.UP, 0.026)
			g.lathe("paint", Vector3(0, 0.1, 0), [Vector2(0.03, 0.0), Vector2(0.04, 0.02), Vector2(0.02, 0.035), Vector2(0.0, 0.035)], sc, 8)
			for k in 7:
				var a11 := k * 2.3
				g.stone_like("paint", Vector3(0.11 + cos(a11) * 0.035, 0.008, sin(a11) * 0.035), Vector3(0.008, 0.006, 0.008), Basis(), sc)
		"radish":
			for k in 2:
				var ox := k * 0.09 - 0.045
				g.lathe("paint", Vector3(ox, 0.0, k * 0.03), [Vector2(0.0, 0.0), Vector2(0.03, 0.03), Vector2(0.038, 0.06), Vector2(0.022, 0.09), Vector2(0.0, 0.095)], Color(0.8, 0.14, 0.2), 10)
				g.logp(Vector3(ox, 0.0, k * 0.03 - 0.08), Vector3(ox, 0.005, k * 0.03), 0.004, 0.012, Color(0.9, 0.85, 0.85), "paint", false, 5, 0.0)
				for j in 3:
					g.tri("paint", Vector3(ox, 0.09, k * 0.03), Vector3(ox + 0.07 * (j - 1), 0.12, k * 0.03 + 0.07), Vector3(ox + 0.03, 0.1, k * 0.03 + 0.1), Color(0.3, 0.52, 0.22))
		"turnip":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.03), Vector2(0.075, 0.07), Vector2(0.055, 0.1), Vector2(0.0, 0.11)], Color(0.86, 0.82, 0.86), 12)
			g.lathe("paint", Vector3(0, 0.07, 0), [Vector2(0.075, 0.0), Vector2(0.07, 0.025), Vector2(0.05, 0.045), Vector2(0.0, 0.055)], Color(0.55, 0.32, 0.52), 12)
			for j in 4:
				var a12 := j * 1.6
				g.tri("paint", Vector3(0, 0.12, 0), Vector3(cos(a12) * 0.09, 0.17, sin(a12) * 0.09), Vector3(cos(a12 + 0.5) * 0.06, 0.15, sin(a12 + 0.5) * 0.06), Color(0.34, 0.5, 0.25))
			g.logp(Vector3(0.0, 0.0, 0.0), Vector3(0.0, -0.01, -0.07), 0.01, 0.003, Color(0.85, 0.8, 0.7), "paint", false, 5, 0.0)
		"carrot":
			g.logp(Vector3(-0.1, 0.025, 0.0), Vector3(0.1, 0.03, 0.0), 0.003, 0.03, Color(0.92, 0.5, 0.1), "paint", true, 9, 0.0)
			for j in 4:
				g.tri("paint", Vector3(0.1, 0.03, 0.0), Vector3(0.2, 0.06 + j * 0.01, (j - 1.5) * 0.04), Vector3(0.18, 0.04, (j - 1.5) * 0.04 + 0.02), Color(0.3, 0.56, 0.25))
		"onion":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.04, 0.02), Vector2(0.06, 0.05), Vector2(0.04, 0.085), Vector2(0.008, 0.11), Vector2(0.0, 0.11)], Color(0.82, 0.6, 0.26), 12)
			g.logp(Vector3(0.0, 0.1, 0.0), Vector3(0.015, 0.16, 0.01), 0.007, 0.002, Color(0.6, 0.55, 0.3), "paint", false, 5, 0.0)
			for j in 4:
				g.logp(Vector3(0.0, 0.0, 0.0), Vector3((j - 1.5) * 0.015, -0.005, -0.04), 0.002, 0.002, Color(0.9, 0.85, 0.7), "paint", false, 4, 0.0)
		"cabbage":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.09, 0.02), Vector2(0.125, 0.085), Vector2(0.1, 0.16), Vector2(0.0, 0.18)], Color(0.55, 0.72, 0.48), 14)
			for j in 6:
				var a13 := j * 1.05
				g.tri("paint", Vector3(cos(a13) * 0.07, 0.03, sin(a13) * 0.07), Vector3(cos(a13) * 0.18, 0.1, sin(a13) * 0.18), Vector3(cos(a13 + 0.6) * 0.14, 0.02, sin(a13 + 0.6) * 0.14), Color(0.4, 0.58, 0.4))
				g.tri("paint", Vector3(cos(a13) * 0.07, 0.03, sin(a13) * 0.07), Vector3(cos(a13 + 0.6) * 0.14, 0.02, sin(a13 + 0.6) * 0.14), Vector3(cos(a13) * 0.18, 0.1, sin(a13) * 0.18), Color(0.4, 0.58, 0.4))
		"peas":
			for k in 3:
				var zz := (k - 1) * 0.045
				g.logp(Vector3(-0.1, 0.02, zz), Vector3(0.1, 0.025, zz + 0.01), 0.014, 0.012, Color(0.46, 0.7, 0.26), "paint", true, 6, 0.0)
				g.logp(Vector3(0.1, 0.025, zz + 0.01), Vector3(0.13, 0.03, zz + 0.02), 0.01, 0.002, Color(0.4, 0.6, 0.22), "paint", false, 4, 0.0)
		"baked_turnip":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.03), Vector2(0.07, 0.07), Vector2(0.05, 0.1), Vector2(0.0, 0.105)], Color(0.72, 0.5, 0.26), 12)
			g.stone_like("paint", Vector3(0.0, 0.1, 0.0), Vector3(0.025, 0.015, 0.025), Basis(), Color(0.95, 0.88, 0.7))
			for j in 3:
				g.stone_like("paint", Vector3(cos(j * 2.1) * 0.05, 0.05, sin(j * 2.1) * 0.05), Vector3(0.016, 0.01, 0.014), Basis(), Color(0.3, 0.2, 0.12))
		"veg_stew":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.1, 0.04), Vector2(0.11, 0.065), Vector2(0.1, 0.065), Vector2(0.085, 0.03), Vector2(0.0, 0.012)], C_CLAY_F, 16)
			g.lathe("paint", Vector3(0, 0.05, 0), [Vector2(0.0, 0.0), Vector2(0.098, 0.0)], Color(0.72, 0.52, 0.22), 16)
			for k in 5:
				var a14 := k * 1.3
				g.stone_like("paint", Vector3(cos(a14) * 0.05, 0.055, sin(a14) * 0.05), Vector3(0.018, 0.01, 0.015), Basis(), [Color(0.92, 0.5, 0.1), Color(0.88, 0.84, 0.8), Color(0.8, 0.62, 0.3), Color(0.4, 0.58, 0.28), Color(0.92, 0.5, 0.1)][k])
		"dried_berry":
			for k in 10:
				var a15 := k * 2.4
				var d2 := 0.022 * sqrt(float(k))
				g.stone_like("paint", Vector3(cos(a15) * d2, 0.008 + (0.006 if k < 3 else 0.0), sin(a15) * d2), Vector3(0.011, 0.006, 0.01), Basis(Vector3.UP, a15), Color(0.34, 0.08, 0.1))
		"dried_mushroom":
			g.logp(Vector3(-0.12, 0.03, 0.0), Vector3(0.12, 0.035, 0.0), 0.003, 0.003, C_WOOD_D, "wood", true, 5, 0.0)
			for k in 4:
				g.lathe("paint", Vector3(-0.09 + k * 0.06, 0.0, 0.0), [Vector2(0.0, 0.0), Vector2(0.026, 0.0), Vector2(0.024, 0.014), Vector2(0.0, 0.02)], Color(0.55, 0.4, 0.22), 9)
		"soaked_lingon":
			g.lathe("paint", Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.065, 0.05), Vector2(0.055, 0.1), Vector2(0.06, 0.1), Vector2(0.045, 0.098), Vector2(0.045, 0.02), Vector2(0.0, 0.015)], C_CLAY_F, 14)
			g.lathe("paint", Vector3(0, 0.085, 0), [Vector2(0.0, 0.0), Vector2(0.046, 0.0)], Color(0.55, 0.08, 0.14), 14)
			for k in 5:
				var a16 := k * 1.9
				g.stone_like("paint", Vector3(cos(a16) * 0.025, 0.09, sin(a16) * 0.025), Vector3(0.008, 0.008, 0.008), Basis(), Color(0.75, 0.1, 0.14))
		_:
			g.stone_like("paint", Vector3(0, 0.04, 0), Vector3(0.06, 0.04, 0.06), Basis(), Color(0.5, 0.42, 0.3))


## Кружка/туесок: стенка снаружи и внутри, дно.
func _cup(c: Vector3, r: float, h: float, col: Color, key: String) -> void:
	geo.lathe(key, c, [Vector2(0.0, 0.0), Vector2(r, 0.0), Vector2(r * 1.05, h), Vector2(r * 0.88, h), Vector2(r * 0.85, h * 0.15), Vector2(0.0, h * 0.15)], col, 14)
