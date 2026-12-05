extends SceneTree
## Headless-тест меню стройки: все карточки и кнопки лежат внутри экрана и безопасной зоны,
## карточки одного размера, полоса не выше 38% экрана (вместе с вкладками), подписи не обрезаются.
##   godot --headless --script res://tests/ui_build_test.gd

const UI = preload("res://scripts/ui_palette.gd")
const CAMP_UI = preload("res://scripts/camp_ui.gd")
const STR = preload("res://scripts/structures.gd")

class StubBuild:
	var active := true
	var kind := ""
	var valid := true
	var reason := ""
	var ghost = null
	var gpos := Vector3.ZERO

class StubCabin:
	var inside := false
	var placing := false
	var p_valid := true
	var p_kind := ""

class StubCamp extends Node:
	var ORDER: Array = []
	var DEFS: Dictionary = {}
	var build := StubBuild.new()
	var cabin_ctl := StubCabin.new()
	func count(_id: String) -> int:
		return 3
	func avail(_id: String) -> int:
		return 3
	func has_shovel() -> bool:
		return false

var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", msg)

func _inside(r: Rect2, outer: Rect2) -> bool:
	return r.position.x >= outer.position.x - 0.5 and r.position.y >= outer.position.y - 0.5 \
		and r.end.x <= outer.end.x + 1.5 and r.end.y <= outer.end.y + 0.5

func _run() -> void:
	var camp := StubCamp.new()
	camp.ORDER = STR.ORDER.duplicate()
	camp.DEFS = STR.DEFS.duplicate(true)
	# восьмая и девятая карточки: очень длинные название и состав (проверка переноса)
	camp.ORDER.append("long_one")
	camp.DEFS["long_one"] = {"name": "Очень длинная постройка", "cost": {"log": 24, "moss": 10, "clay": 8, "plank": 10, "pebble": 12, "branch": 5}}
	camp.ORDER.append("short_one")
	camp.DEFS["short_one"] = {"name": "Яма", "cost": {}}
	root.add_child(camp)
	var sizes := [Vector2(1280, 720), Vector2(2340, 1080), Vector2(1920, 1080), Vector2(800, 480), Vector2(1920, 864), Vector2(2400, 1080)]
	var cutouts := [Vector4(0, 0, 0, 0), Vector4(120, 0, 90, 20)]
	for sz: Vector2 in sizes:
		for ins: Vector4 in cutouts:
			await _test_size(camp, sz, ins)
	await _test_buttons()
	print("UI_BUILD_TEST fails=", fails)
	quit(1 if fails > 0 else 0)

func _test_size(camp: Node, sz: Vector2, ins: Vector4) -> void:
	var tag := "%dx%d cut=%s" % [int(sz.x), int(sz.y), str(ins)]
	var host := Control.new()
	host.position = Vector2.ZERO
	host.size = sz
	root.add_child(host)
	var ui: Control = CAMP_UI.new()
	ui.camp = camp
	ui.safe_override = ins
	host.add_child(ui)
	await process_frame
	ui.size = sz
	ui._fill_build_cards()
	ui.bar.visible = true
	ui.ctl_box.visible = true
	ui.layout()
	await process_frame
	await process_frame
	var screen := Rect2(Vector2.ZERO, sz)
	var sr: Rect2 = ui.safe_rect()
	_check(_inside(sr, screen), tag + ": safe_rect вне экрана")
	var bar_r: Rect2 = ui.bar.get_global_rect()
	_check(_inside(bar_r, sr), "%s: полоса %s вне безопасной зоны %s" % [tag, str(bar_r), str(sr)])
	_check(bar_r.size.y <= sz.y * 0.38 + 0.5, "%s: полоса выше 38%% экрана (%d из %d)" % [tag, int(bar_r.size.y), int(sz.y)])
	var sc_r: Rect2 = ui.cscroll.get_global_rect()
	_check(_inside(sc_r, bar_r), tag + ": прокрутка вне полосы")
	var total := 0
	for ti in ui.BUILD_TABS.size():
		ui.build_tab = ti
		ui._fill_build_cards()
		ui.layout()
		await process_frame
		bar_r = ui.bar.get_global_rect()
		_check(_inside(bar_r, sr), "%s вкладка %d: полоса %s вне безопасной зоны" % [tag, ti, str(bar_r)])
		var n: int = ui.cards.get_child_count()
		total += n
		_check(n >= 1, "%s вкладка %d: пустая" % [tag, ti])
		var cw := -1.0
		var ch := -1.0
		for i in n:
			var c: Control = ui.cards.get_child(i)
			if cw < 0.0:
				cw = c.size.x
				ch = c.size.y
			_check(is_equal_approx(c.size.x, cw) and is_equal_approx(c.size.y, ch), "%s: карточка %d другого размера %s" % [tag, i, str(c.size)])
			# подвести карточку в видимую область и проверить, что она целиком в окне прокрутки и на экране
			ui.cscroll.scroll_horizontal = int(maxf(c.position.x - (ui.cscroll.size.x - c.size.x) * 0.5, 0.0))
			await process_frame
			var cr: Rect2 = c.get_global_rect()
			_check(_inside(cr, ui.cscroll.get_global_rect()) and _inside(cr, screen), "%s: карточка %d вне экрана/окна %s" % [tag, i, str(cr)])
			c.queue_redraw()
			await process_frame
			c.paint(false)
			_check(not c.overflow, "%s: в карточке %d (%s) текст не помещается (size %s k %s lines %s)" % [tag, i, c.title, str(c.size), str(c.k), str(c.lines) + " y=" + str(c.last_y)])
	_check(total >= 9, "%s: карточек во всех вкладках %d (< 9)" % [tag, total])
	ui.build_tab = 0
	ui._fill_build_cards()
	ui.layout()
	await process_frame
	# проверка самого теста: заведомо длинный текст обязан дать overflow
	var probe: Control = ui.cards.get_child(0)
	var old_title: String = probe.title
	probe.title = "Неразрывноеслишкомдлинноеназваниекарточкикоторогонехватит"
	probe.paint(false)
	_check(probe.overflow, tag + ": самопроверка overflow не сработала")
	probe.title = old_title
	# кнопки режима расстановки
	var btns: Array = [ui.btn_place, ui.btn_cancel, ui.btn_rot_l, ui.btn_rot_r]
	for b: Control in btns:
		var r: Rect2 = b.get_global_rect()
		_check(_inside(r, sr), "%s: кнопка %s вне безопасной зоны %s" % [tag, str(r), str(sr)])
		_check(not r.intersects(bar_r), "%s: кнопка %s пересекает полосу" % [tag, str(r)])
	for i in btns.size():
		for j in range(i + 1, btns.size()):
			_check(not (btns[i] as Control).get_global_rect().intersects((btns[j] as Control).get_global_rect()), "%s: кнопки %d и %d пересекаются" % [tag, i, j])
	# кнопки не должны занимать центр экрана, где призрак
	var centre := Rect2(sz * Vector2(0.4, 0.3), sz * Vector2(0.2, 0.3))
	for b: Control in btns:
		_check(not b.get_global_rect().intersects(centre), "%s: кнопка %s поверх центра (призрак)" % [tag, str(b.get_global_rect())])
	host.queue_free()
	await process_frame

## Подписи кнопок действий не обрезаются: шрифт уменьшается, затем перенос по словам.
func _test_buttons() -> void:
	var f := ThemeDB.fallback_font
	for t in ["Собрать: каменная плита", "Тесать доски (бревно → 3)", "Собрать: ягоды", "Подбросить дров"]:
		for spec in [[Vector2(270, 140), 34, 22], [Vector2(370, 76), 28, 19]]:
			var b := Button.new()
			b.custom_minimum_size = spec[0]
			b.size = spec[0]
			b.text = t
			root.add_child(b)
			var avail: float = b.size.x - 40.0
			UI.fit_button(b, spec[1], spec[2], avail)
			var fs: int = b.get_theme_font_size("font_size")
			var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var ok := w <= avail
			if not ok:
				# метрики шрифта в headless не те, что на экране: строки оцениваем по ширине, высоту — от кегля
				var lines_n := ceili(w / avail) + 1
				ok = b.autowrap_mode != TextServer.AUTOWRAP_OFF and lines_n * fs * 1.35 <= b.size.y - 12.0
			_check(ok, "кнопка %s '%s': подпись обрезается (fs=%d, w=%d)" % [str(spec[0]), t, fs, int(w)])
			b.queue_free()
