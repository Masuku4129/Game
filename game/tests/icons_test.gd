extends SceneTree
## Headless-тест значков: у каждой вещи (items.gd) и постройки (structures.gd DEFS) есть файл
## icons/<id>.png / b_<id>.png, он читается, не пустой (непрозрачных пикселей >= 5%),
## у разных id нет одинаковых файлов (по хэшу), у каждого PNG есть .import, пресет экспорта не исключает icons.
##   godot --headless --script res://tests/icons_test.gd

const IT = preload("res://scripts/items.gd")
const ST = preload("res://scripts/structures.gd")
const MIN_OPAQUE := 0.05

var fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _run() -> void:
	var ids: Array = []
	for k: String in IT.DEF:
		ids.append(k)
	for k: String in ST.DEFS:
		ids.append("b_" + k)
	for k: String in ST.ORDER:
		_check(ST.DEFS.has(k), "ORDER без DEFS: " + k)
	var seen := {}
	for id: String in ids:
		var path := "res://icons/%s.png" % id
		if not FileAccess.file_exists(path):
			_check(false, "нет файла " + path)
			continue
		_check(FileAccess.file_exists(path + ".import"), "нет .import для " + path)
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img == null or img.is_empty():
			_check(false, "не читается " + path)
			continue
		img.convert(Image.FORMAT_RGBA8)
		var data := img.get_data()
		var op := 0
		for i in range(3, data.size(), 4):
			if data[i] > 16:
				op += 1
		var frac := float(op) / float(img.get_width() * img.get_height())
		_check(frac >= MIN_OPAQUE, "значок почти пуст %s: %.1f%%" % [id, frac * 100.0])
		var key := data.hex_encode().md5_text()
		_check(not seen.has(key), "одинаковые значки: %s и %s" % [id, seen.get(key, "")])
		seen[key] = id
	# все PNG в icons имеют .import
	for f in DirAccess.get_files_at("res://icons"):
		if f.ends_with(".png"):
			_check(FileAccess.file_exists("res://icons/" + f + ".import"), "PNG без .import: " + f)
	# экспортный пресет не исключает icons
	var cfg := FileAccess.get_file_as_string("res://export_presets.cfg")
	for line in cfg.split("\n"):
		if line.begins_with("exclude_filter=") and line.find("icons") >= 0:
			_check(false, "пресет исключает icons: " + line)
		if line.begins_with("export_filter=") and line.find("all_resources") < 0:
			_check(false, "пресет не all_resources: " + line)
	print("icons_test: %d значков, провалов %d" % [ids.size(), fails])
	quit(1 if fails > 0 else 0)
