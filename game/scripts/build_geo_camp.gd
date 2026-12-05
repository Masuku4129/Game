extends "res://scripts/build_geo.gd"
## Хозяйственные постройки тайги: вешало, коптильня, глиняная печь-очаг, погреб, жердевая
## изгородь, колодец-журавль, силок. Достраивает build_geo.gd (те же материалы и примитивы);
## structures.gd создаёт именно этот класс. Начало координат — на земле в центре постройки,
## вход и рабочая сторона — +Z. Узлы: "flames", "light", "smoke" у огня; "load_*" у вешала.

const C_CLAYD := Color(0.6, 0.45, 0.34)

## Четыре перекрещённые карточки пламени (материал flame); w — ширина, h — высота.
func _flame_node(w: float, h: float, at: Vector3) -> MeshInstance3D:
	var flames := MeshInstance3D.new()
	flames.name = "flames"
	var fs := SurfaceTool.new()
	fs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var a := PI * k / 4.0
		var d := Vector3(cos(a), 0, sin(a)) * w
		var ph := Color(float(k) / 4.0, 0, 0, 1)
		var pts: Array = [[-d, Vector2(0, 0)], [d, Vector2(1, 0)], [d * 0.6 + Vector3(0, h, 0), Vector2(1, 1)], [-d * 0.6 + Vector3(0, h, 0), Vector2(0, 1)]]
		for i: int in [0, 1, 2, 0, 2, 3]:
			_v(fs, pts[i][0], Vector3.UP, pts[i][1], ph)
	var fm := ArrayMesh.new()
	fs.commit(fm)
	fm.surface_set_material(0, mats["flame"])
	flames.mesh = fm
	flames.position = at
	flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return flames

func _fire_light(at: Vector3, rng_m: float) -> OmniLight3D:
	var lt := OmniLight3D.new()
	lt.name = "light"
	lt.light_color = Color(1.0, 0.62, 0.3)
	lt.omni_range = rng_m
	lt.light_energy = 1.6
	lt.position = at
	lt.shadow_enabled = false
	return lt

## Вешало: две рогатины-козлы, перекладина и нижняя жердь; на ней сушатся мясо, рыба, шкура
## (узлы load_meat / load_fish / load_hide показывает structures по тому, что сохнет).
func drying_rack() -> Node3D:
	rng.seed = 701
	var root := Node3D.new()
	var hw := 0.85
	var top := 1.55
	for sx: float in [-1.0, 1.0]:
		var x := sx * hw
		# козлы: две жерди, сведённые вверху, одна подпорка назад
		logp(Vector3(x, -0.05, 0.28), Vector3(x + sx * 0.02, top + 0.05, 0.0), 0.04, 0.032, C_LOG, "bark")
		logp(Vector3(x, -0.05, -0.28), Vector3(x + sx * 0.02, top + 0.05, 0.0), 0.04, 0.032, C_LOG, "bark")
		lashing(Vector3(x + sx * 0.02, top + 0.0, 0.0), Vector3(0, 0, 1), 0.045)
		logp(Vector3(x, 0.95, 0.12), Vector3(x, 0.95, -0.12), 0.022, 0.02, C_LOG, "bark")
	logp(Vector3(-hw - 0.25, top + 0.04, 0.0), Vector3(hw + 0.25, top + 0.04, 0.0), 0.04, 0.036, C_LOG, "bark")
	logp(Vector3(-hw - 0.05, 1.12, 0.0), Vector3(hw + 0.05, 1.12, 0.0), 0.03, 0.028, C_LOG, "bark")
	for k in 5:
		var x2 := -0.6 + k * 0.3
		logp(Vector3(x2, top + 0.04, 0.0), Vector3(x2, top - 0.12, 0.02), 0.008, 0.007, C_FIBER, "paint", false, 4, 0.0)
	emit(root, "frame")
	# мясо: тёмные полосы на нижней жерди
	for k in 6:
		var x3 := -0.7 + k * 0.28
		box("paint", Transform3D(Basis(Vector3.UP, 0.1 * k), Vector3(x3, 0.98, 0.01)), Vector3(0.1, 0.32, 0.03), Color(0.4, 0.17, 0.12))
		logp(Vector3(x3, 1.13, 0.0), Vector3(x3, 1.16, 0.0), 0.006, 0.006, C_FIBER, "paint", false, 4, 0.0)
	var m := emit(root, "load_meat")
	m.visible = false
	for k in 5:
		var x4 := -0.6 + k * 0.3
		logp(Vector3(x4 - 0.01, 1.0, 0.0), Vector3(x4 + 0.015, 1.12, 0.0), 0.022, 0.012, Color(0.62, 0.64, 0.6), "paint", true, 8, 0.01)
		logp(Vector3(x4 - 0.01, 1.0, 0.0), Vector3(x4 - 0.015, 0.78, 0.0), 0.022, 0.008, Color(0.62, 0.64, 0.6), "paint", true, 8, 0.01)
		tri("paint", Vector3(x4 - 0.015, 0.78, 0.0), Vector3(x4 + 0.02, 0.7, 0.0), Vector3(x4 - 0.05, 0.7, 0.0), Color(0.5, 0.5, 0.48))
		tri("paint", Vector3(x4 - 0.015, 0.78, 0.0), Vector3(x4 - 0.05, 0.7, 0.0), Vector3(x4 + 0.02, 0.7, 0.0), Color(0.5, 0.5, 0.48))
	var f := emit(root, "load_fish")
	f.visible = false
	quad("paint", Vector3(-0.45, top - 0.1, 0.02), Vector3(0.45, top - 0.1, 0.02), Vector3(0.55, 0.62, 0.02), Vector3(-0.55, 0.62, 0.02), Color(0.45, 0.32, 0.22))
	quad("paint", Vector3(0.45, top - 0.1, -0.02), Vector3(-0.45, top - 0.1, -0.02), Vector3(-0.55, 0.62, -0.02), Vector3(0.55, 0.62, -0.02), Color(0.5, 0.36, 0.25))
	var h := emit(root, "load_hide")
	h.visible = false
	return root

## Коптильня: сруб-будка 1,3 × 1,3 м, двускатная кровля из драни, у земли — топка с камнями,
## наверху — дымовое отверстие. Пока горит, из щелей и трубы идёт дым.
func smokehouse() -> Node3D:
	rng.seed = 711
	var root := Node3D.new()
	var hw := 0.65
	var courses := 9
	for c in courses:
		var y := 0.16 + c * 0.2
		var jit := rng.randf_range(-0.01, 0.01)
		# задняя и боковые стены — сплошные венцы; передняя — с проёмом (топка внизу, дверца вверху)
		logp(Vector3(-hw - 0.08, y, -hw), Vector3(hw + 0.08, y + jit, -hw), 0.1, 0.095, C_LOG, "bark", true, 8, 0.04)
		for sx: float in [-1.0, 1.0]:
			logp(Vector3(sx * hw, y, -hw - 0.08), Vector3(sx * hw, y + jit, hw + 0.08), 0.1, 0.095, C_LOG, "bark", true, 8, 0.04)
		if c >= 3 and c <= 7:
			continue
		logp(Vector3(-hw - 0.08, y, hw), Vector3(hw + 0.08, y, hw), 0.1, 0.095, C_LOG, "bark", true, 8, 0.04)
	# передние стойки проёма
	for sx2: float in [-0.42, 0.42]:
		logp(Vector3(sx2, 0.1, hw + 0.02), Vector3(sx2, 1.95, hw + 0.02), 0.05, 0.045, C_LOG, "bark")
	# дверца из досок с верёвочной петлёй
	for k in 4:
		box("wood", Transform3D(Basis(), Vector3(-0.27 + k * 0.18, 1.25, hw + 0.06)), Vector3(0.17, 1.15, 0.04), C_PLANK * (0.92 + 0.05 * (k % 2)))
	box("wood", Transform3D(Basis(), Vector3(0, 1.0, hw + 0.09)), Vector3(0.8, 0.05, 0.03), C_LOG)
	logp(Vector3(0.28, 1.2, hw + 0.1), Vector3(0.28, 1.45, hw + 0.1), 0.012, 0.012, C_FIBER, "paint", false, 5, 0.0)
	# кровля из драни и конёк
	for sx3: float in [-1.0, 1.0]:
		var a := Transform3D(Basis(Vector3(0, 0, 1), -sx3 * 0.62), Vector3(sx3 * 0.5, 2.2, 0))
		box("wood", a, Vector3(0.95, 0.07, 1.6), C_PLANK * 0.85)
		box("wood", Transform3D(a.basis, a.origin + Vector3(0, 0.05, 0)), Vector3(0.9, 0.04, 1.62), C_ROOF)
	logp(Vector3(0, 2.52, -0.85), Vector3(0, 2.52, 0.85), 0.06, 0.055, C_LOG, "bark")
	# дымовая труба-заслонка наверху
	box("wood", Transform3D(Basis(), Vector3(0, 2.66, 0.0)), Vector3(0.2, 0.22, 0.2), C_PLANK * 0.7)
	# топка у земли: камни кладкой и чёрный проём
	for k in 9:
		var a0 := PI * 0.1 + PI * 0.8 * k / 8.0
		stone(Vector3(cos(a0) * 0.45, 0.0, hw + 0.1 + sin(a0) * 0.28), Vector3(0.13, 0.09, 0.11), a0)
	box("paint", Transform3D(Basis(), Vector3(0, 0.32, hw + 0.04)), Vector3(0.55, 0.38, 0.04), C_DARK)
	# жерди внутри, на которых висит продукт (видны в щели дверцы)
	for k in 2:
		logp(Vector3(-hw + 0.05, 1.55 + k * 0.25, 0.0), Vector3(hw - 0.05, 1.55 + k * 0.25, 0.0), 0.02, 0.02, C_LOG, "bark", true, 6, 0.0)
	emit(root, "hut")
	var fl := _flame_node(0.2, 0.5, Vector3(0, 0.1, hw - 0.1))
	fl.visible = false
	root.add_child(fl)
	root.add_child(_fire_light(Vector3(0, 0.5, hw + 0.4), 5.0))
	root.get_node("light").visible = false
	var sm := smoke(0.7, 2.7)
	sm.emitting = false
	root.add_child(sm)
	return root

## Глиняная печь-очаг: приземистый купол на каменном основании, устье и дымовой глазок.
## Нагревается быстро, не боится дождя.
func clay_oven() -> Node3D:
	rng.seed = 721
	var root := Node3D.new()
	for k in 12:
		var a := TAU * k / 12.0 + rng.randf_range(-0.05, 0.05)
		stone(Vector3(cos(a) * 0.68, -0.06, sin(a) * 0.68), Vector3(0.18, 0.14, 0.15), a + PI * 0.5)
	# купол: обмазка глиной, в три слоя разного оттенка
	lathe("paint", Vector3(0, 0.1, 0), [Vector2(0.0, 0.0), Vector2(0.66, 0.0), Vector2(0.7, 0.16), Vector2(0.62, 0.38), Vector2(0.46, 0.58), Vector2(0.24, 0.72), Vector2(0.08, 0.77), Vector2(0.0, 0.78)], C_CLAYD, 16)
	lathe("paint", Vector3(0, 0.74, 0), [Vector2(0.09, 0.0), Vector2(0.11, 0.05), Vector2(0.09, 0.12), Vector2(0.06, 0.13)], C_CLAYD * 0.85, 10)
	for k in 3:
		lathe("paint", Vector3(0, 0.2 + k * 0.17, 0), [Vector2(0.7 - k * 0.1, 0.0), Vector2(0.72 - k * 0.1, 0.012), Vector2(0.7 - k * 0.1, 0.024)], C_CLAYD * (0.78 + 0.04 * k), 16)
	# устье
	box("paint", Transform3D(Basis(), Vector3(0, 0.38, 0.62)), Vector3(0.42, 0.34, 0.1), C_DARK)
	logp(Vector3(-0.25, 0.2, 0.64), Vector3(0.25, 0.2, 0.64), 0.04, 0.04, C_CLAYD * 0.75, "paint", true, 8, 0.0)
	logp(Vector3(-0.25, 0.2, 0.64), Vector3(-0.25, 0.58, 0.62), 0.04, 0.04, C_CLAYD * 0.75, "paint", true, 8, 0.0)
	logp(Vector3(0.25, 0.2, 0.64), Vector3(0.25, 0.58, 0.62), 0.04, 0.04, C_CLAYD * 0.75, "paint", true, 8, 0.0)
	logp(Vector3(-0.25, 0.58, 0.62), Vector3(0.25, 0.58, 0.62), 0.04, 0.04, C_CLAYD * 0.75, "paint", true, 8, 0.0)
	# перед устьем — каменная приступка и лопата-кочерга
	box("wood", Transform3D(Basis(), Vector3(0, 0.12, 1.0)), Vector3(0.7, 0.05, 0.4), C_PLANK)
	logp(Vector3(0.45, 0.0, 1.05), Vector3(0.62, 0.9, 0.7), 0.014, 0.012, C_LOG, "bark")
	emit(root, "oven")
	var fl := _flame_node(0.18, 0.4, Vector3(0, 0.2, 0.45))
	fl.visible = false
	root.add_child(fl)
	root.add_child(_fire_light(Vector3(0, 0.45, 0.9), 6.0))
	root.get_node("light").visible = false
	var sm := smoke(0.5, 0.95)
	sm.emitting = false
	root.add_child(sm)
	return root

## Погреб: земляной холмик, укрытый дёрном, дощатый люк с кольцом и две ступени.
func cellar() -> Node3D:
	rng.seed = 731
	var root := Node3D.new()
	lathe("moss", Vector3(0, 0, 0), [Vector2(0.0, 0.34), Vector2(0.45, 0.31), Vector2(0.9, 0.2), Vector2(1.15, 0.0)], C_MOSS, 18)
	for k in 8:
		var a := TAU * k / 8.0
		stone(Vector3(cos(a) * 1.1, 0.0, sin(a) * 1.1) * 0.95, Vector3(0.13, 0.08, 0.1), a)
	# люк в рамке из жердей
	for k in 4:
		box("wood", Transform3D(Basis(), Vector3(-0.33 + k * 0.22, 0.37, 0.15)), Vector3(0.2, 0.05, 0.85), C_PLANK * (0.9 + 0.06 * (k % 2)))
	for sx: float in [-0.46, 0.46]:
		logp(Vector3(sx, 0.34, -0.3), Vector3(sx, 0.34, 0.6), 0.04, 0.04, C_LOG, "bark", true, 6, 0.0)
	logp(Vector3(-0.46, 0.34, 0.6), Vector3(0.46, 0.34, 0.6), 0.04, 0.04, C_LOG, "bark", true, 6, 0.0)
	logp(Vector3(-0.46, 0.34, -0.3), Vector3(0.46, 0.34, -0.3), 0.04, 0.04, C_LOG, "bark", true, 6, 0.0)
	lathe("paint", Vector3(0, 0.4, 0.5), [Vector2(0.06, 0.0), Vector2(0.065, 0.01), Vector2(0.06, 0.02), Vector2(0.045, 0.02)], C_IRON, 10)
	# вытяжная труба из бересты
	logp(Vector3(-0.7, 0.2, -0.45), Vector3(-0.7, 0.62, -0.45), 0.05, 0.05, Color(0.9, 0.86, 0.76), "paint", true, 8, 0.0)
	for k in 2:
		box("wood", Transform3D(Basis(), Vector3(0, 0.1 + k * 0.1, 1.05 + k * 0.17)), Vector3(0.7, 0.07, 0.22), C_PLANK * 0.9)
	emit(root, "cellar")
	return root

## Жердевая изгородь, звено 3 м: три кола и три наклонные жерди с обвязкой.
func fence() -> Node3D:
	rng.seed = 741
	var root := Node3D.new()
	for k in 3:
		var x := -1.4 + k * 1.4
		logp(Vector3(x, -0.15, 0), Vector3(x + rng.randf_range(-0.02, 0.02), 1.15, 0), 0.05, 0.042, C_LOG, "bark", true, 8, 0.05)
	for r in 3:
		var y := 0.35 + r * 0.33
		logp(Vector3(-1.5, y - 0.04, 0.06 * (1 if r % 2 == 0 else -1)), Vector3(1.5, y + 0.05, -0.06 * (1 if r % 2 == 0 else -1)), 0.03, 0.025, C_LOG, "bark", true, 7, 0.04)
		for k in 3:
			lashing(Vector3(-1.4 + k * 1.4, y + 0.005, 0.0), Vector3(0, 0, 1), 0.052)
	emit(root, "fence")
	return root

## Колодец-журавль: сруб из двух венцов, стойка, длинное коромысло, ведро на жерди.
func well() -> Node3D:
	rng.seed = 751
	var root := Node3D.new()
	for c in 3:
		var y := 0.08 + c * 0.2
		var s := 0.52 - 0.0
		logp(Vector3(-s - 0.1, y, -s), Vector3(s + 0.1, y, -s), 0.1, 0.1, C_LOG, "bark", true, 8, 0.04)
		logp(Vector3(-s - 0.1, y, s), Vector3(s + 0.1, y, s), 0.1, 0.1, C_LOG, "bark", true, 8, 0.04)
		logp(Vector3(-s, y + 0.1, -s - 0.1), Vector3(-s, y + 0.1, s + 0.1), 0.1, 0.1, C_LOG, "bark", true, 8, 0.04)
		logp(Vector3(s, y + 0.1, -s - 0.1), Vector3(s, y + 0.1, s + 0.1), 0.1, 0.1, C_LOG, "bark", true, 8, 0.04)
	lathe("paint", Vector3(0, 0.55, 0), [Vector2(0.0, 0.0), Vector2(0.45, 0.0)], Color(0.1, 0.18, 0.22), 14)
	# камни у основания
	for k in 8:
		var a := TAU * k / 8.0
		stone(Vector3(cos(a) * 0.95, -0.05, sin(a) * 0.95), Vector3(0.14, 0.1, 0.12), a)
	# журавль
	logp(Vector3(0.95, -0.1, 0), Vector3(0.95, 2.2, 0), 0.07, 0.06, C_LOG, "bark")
	logp(Vector3(0.95, 2.1, 0), Vector3(-0.2, 2.55, 0), 0.05, 0.03, C_LOG, "bark")
	logp(Vector3(0.95, 2.1, 0), Vector3(1.55, 1.95, 0), 0.06, 0.07, C_LOG, "bark")
	stone(Vector3(1.55, 1.82, 0), Vector3(0.12, 0.1, 0.11), 0.4)
	lashing(Vector3(0.95, 2.12, 0), Vector3(0, 0, 1), 0.07)
	logp(Vector3(-0.2, 2.5, 0), Vector3(-0.2, 1.35, 0), 0.007, 0.007, C_FIBER, "paint", false, 4, 0.0)
	lathe("wood", Vector3(-0.2, 1.1, 0), [Vector2(0.0, 0.0), Vector2(0.1, 0.0), Vector2(0.12, 0.14), Vector2(0.11, 0.25), Vector2(0.0, 0.25)], C_WOOD_B, 12)
	emit(root, "well")
	return root

const C_WOOD_B := Color(0.55, 0.4, 0.25)

## Силок: согнутый молодой ствол, петля из лыка на ножке и колышки; в «caught» — добыча.
func snare() -> Node3D:
	rng.seed = 761
	var root := Node3D.new()
	logp(Vector3(-0.5, -0.02, -0.4), Vector3(-0.5, 0.9, -0.38), 0.025, 0.012, C_LOG, "bark")
	logp(Vector3(-0.5, 0.9, -0.38), Vector3(-0.2, 1.05, 0.0), 0.012, 0.007, C_LOG, "bark", false, 6, 0.0)
	logp(Vector3(-0.2, 1.05, 0.0), Vector3(0.0, 0.7, 0.2), 0.007, 0.004, C_FIBER, "paint", false, 4, 0.0)
	for k in 12:
		var a := TAU * k / 12.0
		var b := TAU * (k + 1) / 12.0
		logp(Vector3(0.0, 0.3 + cos(a) * 0.22, 0.2 + sin(a) * 0.04), Vector3(0.0, 0.3 + cos(b) * 0.22, 0.2 + sin(b) * 0.04), 0.006, 0.006, C_FIBER, "paint", false, 4, 0.0)
	for sx: float in [-0.3, 0.3]:
		logp(Vector3(sx, -0.05, 0.2), Vector3(sx + sx * 0.05, 0.55, 0.2), 0.02, 0.014, C_LOG, "bark")
	logp(Vector3(-0.3, 0.52, 0.2), Vector3(0.3, 0.52, 0.2), 0.012, 0.012, C_LOG, "bark", false, 5, 0.0)
	emit(root, "snare")
	# добыча: заяц, висящий в петле (виден только когда сработал)
	var hare := Node3D.new()
	hare.name = "caught"
	root.add_child(hare)
	preload("res://scripts/animal_model.gd").build(hare, "hare", 0.8, true, false)
	hare.position = Vector3(0, 0.0, 0.3)
	hare.rotation.y = 1.1
	hare.visible = false
	return root

## Кулёма: два колышка-направляющих, тяжёлое бревно на хлипкой подпорке и наживка на спусковой палочке;
## в «caught» — добыча под бревном (видна, когда сработала).
func deadfall() -> Node3D:
	rng.seed = 773
	var root := Node3D.new()
	# лежащая нижняя колода и две стойки-направляющие
	logp(Vector3(-0.85, 0.09, -0.2), Vector3(0.85, 0.09, -0.2), 0.09, 0.09, C_LOG, "bark")
	for sx: float in [-0.85, 0.85]:
		logp(Vector3(sx, -0.05, 0.28), Vector3(sx, 0.95, 0.28), 0.035, 0.028, C_LOG, "bark")
	# тяжёлое верхнее бревно: левый конец на земле, правый приподнят на подпорке
	logp(Vector3(-0.8, 0.12, 0.28), Vector3(0.8, 0.66, 0.28), 0.1, 0.09, C_LOG, "bark")
	logp(Vector3(0.55, 0.0, 0.28), Vector3(0.5, 0.56, 0.28), 0.018, 0.014, C_WOOD_B, "bark", false, 5, 0.0)
	# спусковая палочка с наживой и обвязка из лыка
	logp(Vector3(0.5, 0.1, 0.28), Vector3(0.0, 0.12, 0.28), 0.012, 0.01, C_WOOD_B, "bark", false, 5, 0.0)
	lashing(Vector3(0.5, 0.45, 0.28), Vector3(0, 0, 1), 0.04)
	emit(root, "deadfall")
	var prey := Node3D.new()
	prey.name = "caught"
	root.add_child(prey)
	preload("res://scripts/animal_model.gd").build(prey, "hare", 0.8, true, false)
	prey.position = Vector3(-0.15, 0.0, 0.0)
	prey.rotation.y = 1.5
	prey.visible = false
	return root

# ---------- огород (garden.gd) ----------

const C_SOIL := Color(0.45, 0.32, 0.22)
const C_SOIL_D := Color(0.3, 0.21, 0.14)
const GB_POS := [Vector2(-0.6, -0.2), Vector2(0.0, -0.22), Vector2(0.6, -0.18), Vector2(-0.58, 0.2), Vector2(0.02, 0.22), Vector2(0.6, 0.19)]
const GB_Y := 0.14   # верх земли на грядке

## Грядка 2×1 м: рамка из жердей, взрыхлённая земля с бороздками. Узел «plants» — растения (меш подменяет garden.gd),
## «wet» — тёмная влажная земля (виден после полива и дождя).
func garden_bed() -> Node3D:
	rng.seed = 781
	var root := Node3D.new()
	var hx := 1.0
	var hz := 0.5
	for sz: float in [-hz, hz]:
		logp(Vector3(-hx - 0.06, 0.07, sz), Vector3(hx + 0.06, 0.08, sz), 0.055, 0.05, C_LOG, "bark", true, 7, 0.05)
	for sx: float in [-hx, hx]:
		logp(Vector3(sx, 0.07, -hz), Vector3(sx, 0.07, hz), 0.05, 0.05, C_LOG, "bark", true, 7, 0.05)
	for sx2: float in [-hx, hx]:
		for sz2: float in [-hz, hz]:
			logp(Vector3(sx2, -0.05, sz2), Vector3(sx2, 0.2, sz2), 0.028, 0.022, C_PLANK * 0.85, "paint", true, 6, 0.0)
	box("paint", Transform3D(Basis(), Vector3(0, GB_Y * 0.5, 0)), Vector3(hx * 2.0 - 0.1, GB_Y, hz * 2.0 - 0.1), C_SOIL)
	for k in 3:
		var x := -0.62 + k * 0.62
		box("paint", Transform3D(Basis(), Vector3(x, GB_Y + 0.012, 0)), Vector3(0.1, 0.03, hz * 2.0 - 0.2), C_SOIL * 1.12)
	for k2 in 7:
		stone(Vector3(rng.randf_range(-0.8, 0.8), GB_Y, rng.randf_range(-0.32, 0.32)), Vector3(0.035, 0.02, 0.03), rng.randf() * 3.0)
	emit(root, "bed")
	box("paint", Transform3D(Basis(), Vector3(0, GB_Y + 0.003, 0)), Vector3(hx * 2.0 - 0.14, 0.012, hz * 2.0 - 0.14), C_SOIL_D)
	var wet := emit(root, "wet", false)
	wet.visible = false
	var pl := MeshInstance3D.new()
	pl.name = "plants"
	pl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pl)
	return root

## Двусторонний треугольник (лист).
func _tri2(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	tri("paint", a, b, c, col)
	tri("paint", a, c, b, col)

## Лист: основание b, направление d (вверх и наружу), длина, ширина, провис кончика.
func _leaf(b: Vector3, d: Vector3, ln: float, w: float, col: Color, droop: float = 0.3) -> void:
	var dn := d.normalized()
	var side := Vector3(-dn.z, 0.0, dn.x)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized() * w
	var mid := b + dn * ln * 0.5
	var tip := b + dn * ln + Vector3(0, -droop * ln, 0)
	_tri2(b - side * 0.35, b + side * 0.35, mid + side, col)
	_tri2(b - side * 0.35, mid + side, mid - side, col * 0.94)
	_tri2(mid - side, mid + side, tip, col * 1.06)

func _rosette(p: Vector3, count: int, ln: float, w: float, col: Color, up: float, droop: float) -> void:
	var a0 := rng.randf() * TAU
	for k in count:
		var a := a0 + TAU * k / count + rng.randf_range(-0.2, 0.2)
		var shade := rng.randf_range(0.9, 1.1)
		_leaf(p, Vector3(cos(a), up, sin(a)), ln * rng.randf_range(0.85, 1.1), w, Color(col.r * shade, col.g * shade, col.b * shade), droop)

## Меш растений на грядке: crop — культура, stage — 1 росток, 2 зелень, 3 спелость, 4 погибло; n — сколько кустов живо (1..6).
func plant_mesh(crop: String, stage: int, n: int) -> ArrayMesh:
	rng.seed = (crop + str(stage)).hash()
	_st = {}
	for i in clampi(n, 0, GB_POS.size()):
		var q: Vector2 = GB_POS[i]
		var p := Vector3(q.x + rng.randf_range(-0.03, 0.03), GB_Y, q.y + rng.randf_range(-0.03, 0.03))
		_plant(crop, stage, p)
	if _st.is_empty():
		return null
	var tmp := Node3D.new()
	var mi := emit(tmp, "p", false)
	var m: ArrayMesh = mi.mesh
	tmp.free()
	return m

func _plant(crop: String, stage: int, p: Vector3) -> void:
	if stage == 4:
		# погибло: бурые поникшие листья
		for k in 4:
			var a := rng.randf() * TAU
			_leaf(p, Vector3(cos(a), 0.15, sin(a)), 0.14, 0.03, Color(0.4, 0.3, 0.17), 0.1)
		return
	if stage == 1:
		for k in 3:
			var a2 := rng.randf() * TAU
			_leaf(p, Vector3(cos(a2) * 0.5, 1.0, sin(a2) * 0.5), 0.07, 0.016, Color(0.5, 0.74, 0.32), 0.25)
		return
	var ripe := stage == 3
	match crop:
		"radish":
			_rosette(p, 5, 0.2, 0.055, Color(0.3, 0.52, 0.22), 1.1, 0.35)
			if ripe:
				lathe("paint", p + Vector3(0, -0.02, 0), [Vector2(0.0, 0.0), Vector2(0.035, 0.03), Vector2(0.04, 0.055), Vector2(0.025, 0.08), Vector2(0.0, 0.085)], Color(0.8, 0.14, 0.2), 8)
		"turnip":
			_rosette(p, 6, 0.24, 0.05, Color(0.34, 0.5, 0.25), 1.2, 0.35)
			if ripe:
				lathe("paint", p + Vector3(0, -0.03, 0), [Vector2(0.0, 0.0), Vector2(0.06, 0.03), Vector2(0.075, 0.07), Vector2(0.05, 0.1), Vector2(0.0, 0.105)], Color(0.86, 0.82, 0.86), 9)
				lathe("paint", p + Vector3(0, 0.03, 0), [Vector2(0.074, 0.0), Vector2(0.07, 0.02), Vector2(0.05, 0.045), Vector2(0.0, 0.05)], Color(0.52, 0.3, 0.5), 9)
		"carrot":
			_rosette(p, 7, 0.3, 0.022, Color(0.3, 0.56, 0.25), 2.2, 0.3)
			if ripe:
				lathe("paint", p + Vector3(0, -0.01, 0), [Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.036, 0.03), Vector2(0.0, 0.035)], Color(0.92, 0.5, 0.1), 8)
		"onion":
			_rosette(p, 6, 0.32, 0.02, Color(0.5, 0.64, 0.28) if not ripe else Color(0.66, 0.66, 0.3), 5.0, 0.18)
			if ripe:
				lathe("paint", p + Vector3(0, -0.02, 0), [Vector2(0.0, 0.0), Vector2(0.04, 0.02), Vector2(0.055, 0.05), Vector2(0.03, 0.08), Vector2(0.0, 0.09)], Color(0.82, 0.6, 0.26), 9)
		"cabbage":
			_rosette(p, 7, 0.22, 0.11, Color(0.4, 0.58, 0.42), 0.45, 0.2)
			if ripe:
				lathe("paint", p + Vector3(0, 0.0, 0), [Vector2(0.0, 0.0), Vector2(0.1, 0.03), Vector2(0.14, 0.1), Vector2(0.11, 0.19), Vector2(0.0, 0.22)], Color(0.55, 0.72, 0.48), 10)
		"pea":
			logp(p + Vector3(0.05, 0, 0), p + Vector3(0.05, 0.5, 0.02), 0.012, 0.01, C_LOG, "bark", true, 5, 0.0)
			logp(p + Vector3(-0.05, 0, 0), p + Vector3(-0.05, 0.5, -0.02), 0.012, 0.01, C_LOG, "bark", true, 5, 0.0)
			for k in 6:
				var y := 0.08 + k * 0.07
				var sx := 1.0 if k % 2 == 0 else -1.0
				_leaf(p + Vector3(0, y, 0), Vector3(sx, 0.5, rng.randf_range(-0.4, 0.4)), 0.12, 0.04, Color(0.34, 0.56, 0.26) if not ripe else Color(0.5, 0.6, 0.28), 0.3)
			if ripe:
				for k2 in 4:
					var yy := 0.14 + k2 * 0.09
					var sx2 := 1.0 if k2 % 2 == 0 else -1.0
					logp(p + Vector3(sx2 * 0.05, yy, 0.0), p + Vector3(sx2 * 0.1, yy - 0.07, 0.01), 0.014, 0.01, Color(0.46, 0.7, 0.26), "paint", true, 5, 0.0)
