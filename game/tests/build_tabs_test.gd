extends SceneTree
## Каждая постройка из ORDER (кроме снятых с меню) есть на одной из вкладок меню построек — иначе её нельзя поставить.
func _initialize() -> void:
	var UI = preload("res://scripts/camp_ui.gd")
	var ST = preload("res://scripts/structures.gd")
	var on_tabs := {}
	for t in UI.BUILD_TABS:
		for k in t[1]:
			on_tabs[k] = true
	var skip := {"cabin": true, "cellar": true}   # избы больше нет (концепт «метеостанция»); погреб внутри избы
	var fails := 0
	for k in ST.ORDER:
		if not on_tabs.has(k) and not skip.get(k, false):
			fails += 1
			print("ПРОВАЛ: постройки «%s» нет в меню" % k)
	for k in on_tabs:
		if not ST.DEFS.has(k):
			fails += 1
			print("ПРОВАЛ: на вкладке неизвестная постройка «%s»" % k)
	print("итого провалов: ", fails)
	quit()
