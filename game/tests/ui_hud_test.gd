extends SceneTree
## Headless-тест кружков HUD: при 1280×720, 1920×864 и 2400×1080 (с вырезом) все кружки внутри
## экрана и безопасной зоны, не заходят на джойстик (слева внизу) и на кнопки справа внизу,
## кружки не налезают друг на друга, подписи по касанию показываются и гаснут через 2 секунды.
##   godot --headless --script res://tests/ui_hud_test.gd

const HUD = preload("res://scripts/hud.gd")
var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _states() -> Array:
	var out: Array = []
	var ids := ["creative", "raft", "wet", "cold", "warm", "shelter", "bleed", "fracture", "limp", "heavy", "swamp", "thin_ice", "sick", "frost", "poison", "infect"]
	for i in ids.size():
		out.append(["Состояние %d" % i, Color(0.5, 0.6, 0.7), ids[i], 0.5 if i % 2 == 0 else -1.0])
	return out

func _run() -> void:
	var cases := [
		[Vector2(1280, 720), Vector4(0, 0, 0, 0)],
		[Vector2(1920, 864), Vector4(0, 0, 0, 0)],
		[Vector2(2400, 1080), Vector4(110, 40, 80, 30)],
		[Vector2(1920, 864), Vector4(120, 30, 120, 30)],
	]
	for cs in cases:
		var sz: Vector2 = cs[0]
		var ins: Vector4 = cs[1]
		var host := Control.new()
		host.size = sz
		root.add_child(host)
		var hud: Control = HUD.new()
		hud.safe_test = ins if ins.x >= 0 else Vector4(-1, -1, -1, -1)
		if ins == Vector4(0, 0, 0, 0):
			hud.safe_test = Vector4(0, 0, 0, 0)
		host.add_child(hud)
		hud.size = sz
		hud.set_chips(_states().map(func(s: Array) -> Array: return s))
		hud.set_state([0.1, 0.5, 0.9, 0.15, 1.0], "Зима, день 3 · 12:00 · -5°C · снег", "")
		hud.place_rings()
		var rg: Control = hud.rings
		var tag := "%dx%d ins=%s" % [int(sz.x), int(sz.y), str(ins)]
		var screen := Rect2(Vector2.ZERO, sz)
		var safe := Rect2(ins.x, ins.y, sz.x - ins.x - ins.z, sz.y - ins.y - ins.w)
		var joy := Rect2(40, sz.y - 400, 360, 360)
		var right := Rect2(sz.x - 900, sz.y - 500, 900, 500)
		var cs2: Array = rg.circles()
		_check(cs2.size() == 5 + hud.rings.states.size(), "число кружков " + tag)
		var boxes: Array = []
		for c: Array in cs2:
			var cc: Vector2 = c[0] + rg.position
			var r: float = c[1]
			var bx := Rect2(cc - Vector2(r, r), Vector2(r, r) * 2.0)
			_check(screen.encloses(bx), "кружок вне экрана " + tag + " " + str(bx))
			_check(safe.encloses(bx), "кружок в вырезе " + tag + " " + str(bx))
			_check(not bx.intersects(joy), "кружок на джойстике " + tag)
			_check(not bx.intersects(right), "кружок на кнопках справа " + tag)
			for o: Rect2 in boxes:
				_check(not o.intersects(bx.grow(-1.0)), "кружки перекрываются " + tag)
			boxes.append(bx)
		var rb := Rect2(rg.position, rg.size)
		_check(rb.size.y < sz.y * 0.35, "ряды занимают слишком много " + tag)
		_check(rb.size.x <= 330.0, "ряды шире ожидаемого " + tag)
		# подпись по касанию
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = cs2[0][0]
		rg._gui_input(ev)
		_check(rg._pop_i == 0 and rg.caption_of(0).begins_with("Здоровье: 10%"), "подпись «Здоровье» " + tag)
		rg._process(2.1)
		_check(rg._pop_i == -1, "подпись гаснет за 2 с " + tag)
		_check(rg.caption_of(5 + 0) == "Состояние 0: 50%", "подпись состояния с процентом " + tag)
		host.queue_free()
	await _actions_layout()
	print("ui_hud_test: провалов ", fails)
	quit(1 if fails > 0 else 0)

## Кнопки действий (кнопка «Действие», круглая кнопка орудия, «Метнуть», «Воткнуть», пояс, «Присесть», рюкзак):
## при любых 2-4 одновременно видимых и при всех сразу — без перекрытий, внутри экрана. Подписи — самые длинные.
func _actions_layout() -> void:
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nvar act_btn: Button\nvar hero\nvar combat\nvar inventory\n"
	gs.reload()
	for sz: Vector2 in [Vector2(1920, 864), Vector2(2316, 1080), Vector2(2340, 1080)]:
		var host := Control.new()
		host.size = sz
		root.add_child(host)
		var fm: Node3D = Node3D.new()
		fm.set_script(gs)
		var ab := Button.new()
		ab.text = "Сложить связку на стройку"
		ab.anchor_left = 1.0
		ab.anchor_right = 1.0
		ab.anchor_top = 1.0
		ab.anchor_bottom = 1.0
		ab.offset_left = -330.0   # как в main.gd; hud.setup задаёт раскладку сам
		ab.offset_right = -60.0
		ab.offset_top = -230.0
		ab.offset_bottom = -90.0
		var hud: Control = HUD.new()
		hud.safe_test = Vector4(0, 0, 0, 0)
		host.add_child(hud)
		hud.size = sz
		hud.add_child(ab)
		fm.act_btn = ab
		hud.setup(fm)
		hud.set_anchors_preset(Control.PRESET_FULL_RECT)
		await process_frame
		var build := Control.new()   # «Стройка» (camp_ui) — та же раскладка, что у настоящей кнопки
		build.anchor_left = 1.0
		build.anchor_right = 1.0
		build.anchor_top = 1.0
		build.anchor_bottom = 1.0
		var br: Rect2 = load("res://scripts/camp_ui.gd").BUILD_BTN_RECT
		build.offset_left = br.position.x
		build.offset_right = br.end.x
		build.offset_top = br.position.y
		build.offset_bottom = br.end.y
		hud.add_child(build)
		var named := {"Стройка": build, "Лыжи": hud.ski_btn, "Действие": ab, "Орудие": hud.use_btn, "Метнуть": hud.throw_btn, "Воткнуть": hud.stick_btn,
			"Рука": hud.hand_btn, "Присесть": hud.crouch_btn, "Рюкзак": hud.bag_btn}
		for id: String in hud.belt_btns:
			named["Пояс " + id] = hud.belt_btns[id]
		var screen := Rect2(Vector2.ZERO, sz)
		var names: Array = named.keys()
		for n: String in names:
			var c: Control = named[n]
			c.visible = true
		# безопасная зона: вырез 40 px по бокам, 24 сверху, 16 снизу — кнопки не должны в него заходить
		var safe := Rect2(Vector2(40, 24), sz - Vector2(80, 40))
		await process_frame
		var tag := "%dx%d" % [int(sz.x), int(sz.y)]
		if OS.get_environment("HUD_DEBUG") != "":
			for n: String in names:
				print(n, " ", (named[n] as Control).get_global_rect())
		for i in names.size():
			var a: Control = named[names[i]]
			if names[i] != "Присесть":   # слева внизу, у джойстика — своя зона
				_check(safe.encloses(a.get_global_rect()), "кнопка в вырезе экрана %s %s %s" % [names[i], tag, str(a.get_global_rect())])
			_check(screen.encloses(a.get_global_rect()), "кнопка вне экрана %s %s %s" % [names[i], tag, str(a.get_global_rect())])
			for j in range(i + 1, names.size()):
				var b: Control = named[names[j]]
				_check(not a.get_global_rect().intersects(b.get_global_rect()), "кнопки перекрываются %s: %s %s и %s %s" % [tag, names[i], str(a.get_global_rect()), names[j], str(b.get_global_rect())])
		# подпись «Действие» не вылезает за кнопку
		hud._fit_act_force()
		var f: Font = ab.get_theme_font("font")
		var fs := ab.get_theme_font_size("font_size")
		var tw := f.get_string_size(ab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_check(tw <= ab.size.x - 40.0 or ab.autowrap_mode != TextServer.AUTOWRAP_OFF, "подпись «Действие» не помещается %s" % tag)
		host.queue_free()
