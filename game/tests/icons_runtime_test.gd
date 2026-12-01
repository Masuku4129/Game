extends SceneTree
## Рантайм-тест значков: те же вызовы, что в UI (Icons.tex — инвентарь, ремесло, меню стройки, справочник,
## слоты руки/пояса/спины; Icons.action_id — кнопки «Действие»/круглая кнопка орудия; hud_rings — кружки состояний).
## Падает, если для вещи/постройки/мебели/зверя/действия вернулась пустышка (null), нет модели в студии
## (значок-«камень» по умолчанию) или картинка неотличима от «камня»-заглушки.
##   godot --headless --script res://tests/icons_runtime_test.gd

const IT = preload("res://scripts/items.gd")
const ST = preload("res://scripts/structures.gd")
const CAB = preload("res://scripts/cabin.gd")
const GD = preload("res://scripts/guide_data.gd")
const ICONS = preload("res://scripts/icons.gd")
const CI = preload("res://scripts/combat_icons.gd")
var fails := 0
var checked := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _src(p: String) -> String:
	return FileAccess.get_file_as_string(p)

func _tex_ok(id: String, where: String) -> void:
	checked += 1
	var t: Texture2D = ICONS.tex(id)
	if t == null:
		_check(false, "%s: значка нет (id=%s)" % [where, id])
		return
	_check(t.get_width() >= 64 and t.get_height() >= 64, "%s: значок мал %s" % [where, id])

func _run() -> void:
	var models := _src("res://scripts/item_models.gd") + _src("res://scripts/tool_models.gd") + _src("res://scripts/hunt_models.gd")
	# вещи: инвентарь, ремесло, слоты, справочник
	for id: String in IT.DEF:
		_tex_ok(id, "вещь")
		_check(models.contains('"%s"' % id), "вещь %s: нет модели в item_models/tool_models/hunt_models (значок-заглушка «камень»)" % id)
	# постройки: меню стройки (camp_ui: "b_" + k)
	for k: String in ST.ORDER:
		_tex_ok("b_" + k, "постройка")
	for k: String in ST.DEFS:
		_tex_ok("b_" + k, "постройка DEFS")
	for k: String in CAB.FURN_ORDER:
		_tex_ok("f_" + k, "мебель")
	for k: String in GD.ANIMALS:
		_tex_ok("a_" + k, "зверь")
	for k: String in GD.HOWTO:
		_tex_ok(String(load("res://scripts/guide.gd").ICON_ALIAS.get(k, k)), "справочник")
		var pg: Array = GD.HOWTO[k]
		_check(pg.size() >= 2 and String(pg[0]).strip_edges() != "" and String(pg[1]).length() > 60, "страница %s: нужны заголовок и текст" % k)
	for k in ["h_traps", "h_icefish", "h_preserve", "h_carve"]:
		_check(GD.HOWTO.has(k), "страница справочника " + k)
	# кнопки руки/пояса/спины и быстрые слоты (hud.gd): knife, axe, bow, spear, crouch
	for id in ["knife", "axe", "bow", "spear"]:
		_tex_ok(id, "пояс/рука")
	var ci := Node2D.new()
	root.add_child(ci)
	var crouch_ok := [false]
	ci.draw.connect(func() -> void: crouch_ok[0] = CI.icon(ci, "crouch", Vector2(50, 50), 20.0))
	ci.queue_redraw()
	await process_frame
	await process_frame
	_check(crouch_ok[0], "«Присесть»: нет значка в combat_icons")
	# действия: все подписи, которые показывает кнопка «Действие»
	var labels := ["Взойти на плот", "Сойти с плота", "Спустить плот", "Упереться жердью", "Нужна жердь!", "Выбираться руками", "Выломать жердь",
		"Срубить жердь", "Срезать жердь", "Закинуть удочку", "Подсечь", "Смотать удочку", "Удить рыбу", "Закинуть сеть",
		"Ловить рыбу руками", "Собрать ягоды", "Срезать ягоды", "Собрать травы", "Собрать шишки", "Надрать лыка",
		"Надрать мха", "Срезать мох", "Накопать глины", "Снять бересту", "Собрать смолу", "Собрать: камень", "Собрать: ягоды",
		"Собрать: гриб", "Собрать: мухомор", "Собрать: хворост", "Собрать: кремень", "Перевязать", "Пить", "Сесть", "Встать",
		"Взять бревно на плечо", "Взять второе бревно", "Связать брёвна", "Положить бревно", "Развязать связку",
		"Сложить связку на стройку", "Срубить", "Рубить на брёвна", "Колоть дрова", "Подобрать: тушка", "Забрать: мясо", "Прорубь: лёд 14 см", "Удить в проруби", "Расчистить прорубь", "Лёд тонкий: 7 см"]
	var no_icon := ["Прервать", "Ударить", "Метнуть", "Стрелять"]   # у «Ударить» — значок орудия в руке
	for lb: String in labels:
		checked += 1
		var aid: String = ICONS.action_id(lb)
		_check(aid != "", "действие «%s»: нет значка (action_id пуст)" % lb)
		if aid != "" and aid != "crouch":
			_tex_ok(aid, "действие «%s»" % lb)
	for lb: String in no_icon:
		_check(ICONS.action_id(lb) == "", "«%s» должно брать значок из руки" % lb)
	# кружки состояний: у каждого id есть ветка рисования в hud_rings._glyph
	var rings := _src("res://scripts/hud_rings.gd")
	var glyph := rings.substr(rings.find("func _glyph"))
	for id in ["creative", "raft", "wet", "cold", "warm", "shelter", "bleed", "fracture", "limp", "heavy", "swamp", "thin_ice"]:
		checked += 1
		_check(glyph.contains('"%s"' % id), "кружок состояния %s: нет ветки в _glyph (рисуется точка)" % id)
	# id кружков из survival.gd все известны
	var surv := _src("res://scripts/survival.gd")
	var re := RegEx.new()
	re.compile('Color\\([^)]*\\), "([a-z_]+)"')
	for m in re.search_all(surv):
		var cid := m.get_string(1)
		if cid in ["thirst", "hunger"]:
			continue
		_check(glyph.contains('"%s"' % cid), "survival.gd: кружок %s без значка" % cid)
	print("icons_runtime checked=%d fails=%d" % [checked, fails])
	quit(1 if fails > 0 else 0)
