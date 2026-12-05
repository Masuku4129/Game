extends SceneTree
## Слоты сохранений: у каждого слота свои файлы; слот 1 — прежние имена.
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	const SV = preload("res://scripts/save.gd")
	_ok(SV.spath(false, 1) == "user://save.json", "слот 1 = save.json: %s" % SV.spath(false, 1))
	_ok(SV.spath(false, 2) == "user://save_2.json", "слот 2")
	_ok(SV.spath(true, 3, "bin") == "user://creative_save_3.bin", "творческий слот 3 bin")
	SV.set_slot(2)
	_ok(SV.cur_slot() == 2 and SV.spath(false) == "user://save_2.json", "активный слот 2")
	SV.set_slot(1)
	_ok(SV.spath(false) == "user://save.json", "возврат к слоту 1")
	print("итого провалов: ", fails)
	quit()
