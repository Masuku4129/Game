extends SceneTree
## Снимки интерфейса стройки без телефона (xvfb + программный OpenGL):
##   SHOT_DIR=/tmp/ui SHOT_TAG=a xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 \
##     --resolution 2340x1080 --script res://tests/ui_build_shot.gd
## UI_SAFE="лево,верх,право,низ" — имитация выреза (в пикселях интерфейса).
## Снимки: build_list (карточки, ничего не выбрано), build_ok (призрак можно ставить),
## build_bad (нельзя), build_cabin (изба), actions (подписи кнопок действий).

var main: Node3D
var out_dir := "/tmp/ui"
var tag := ""

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(8)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s%s.png" % [out_dir, name, tag])
	print("SHOT ", name, tag, " ", img.get_size())

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out_dir = d
	tag = OS.get_environment("SHOT_TAG")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(30)
	_to_clearing()
	var ui = main.camp.ui
	var sf := OS.get_environment("UI_SAFE")
	if sf != "" and "safe_override" in ui:
		var p := sf.split(",")
		ui.set("safe_override", Vector4(float(p[0]), float(p[1]), float(p[2]), float(p[3])))
	main.inv.merge({"pebble": 8, "twig": 4, "branch": 6, "spruce_twigs": 8, "plank": 2, "log": 10, "moss": 3}, true)
	ui._camp_pressed()
	await _frames(20)
	print("UIDBG size=", ui.size, " safe=", ui.safe_rect(), " bar=", ui.bar.position, ui.bar.size, " vis=", root.get_visible_rect())
	await _shot("build_list")
	main.camp.build.select("campfire")
	await _frames(20)
	await _shot("build_ok")
	main.camp.build.select("snow_shelter")   # нет лопаты и снега
	await _frames(20)
	await _shot("build_bad")
	main.camp.build.select("cabin")
	await _frames(20)
	await _shot("build_cabin")
	ui._cancel()
	ui._cancel()
	await _frames(10)
	ui._t = 100.0
	for i in 12:
		main.act_btn.visible = true
		main.act_btn.text = "Собрать: каменная плита"
		for j in 3:
			var b: Button = ui.ctx_btns[j]
			b.visible = true
			ui.set_ctx_text(j, ["Тесать доски (бревно → 3)", "Ремесло: утварь", "Подбросить дров"][j])
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/actions%s.png" % [out_dir, tag])
	print("SHOT actions", tag, " ", img.get_size())
	quit(0)

## Ровная поляна без деревьев рядом: призрак постройки хорошо виден.
func _to_clearing() -> void:
	var near: Vector3 = main.hero.position
	for r in range(6, 80, 4):
		for k in 16:
			var a := TAU * k / 16.0
			var p := near + Vector3(cos(a), 0, sin(a)) * r
			if main.ground_normal(p.x, p.z).y > 0.97 and main.height(p.x, p.z) > main.WATER_Y + 1.0 and not main.blocked(p.x, p.z, 6.0):
				p.y = main.ground_at(p.x, p.z)
				main.hero.position = p
				main.rig.position = p
				main.rig.distance = 9.0
				return
