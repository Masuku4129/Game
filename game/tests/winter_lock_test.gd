extends SceneTree
## Концепт «метеостанция»: вечная зима, камера строго 45°, избу построить нельзя.
var fails := 0
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 6000:
		await process_frame
		w += 1
	var wt = m.weather
	wt.winter_lock = true
	for d in [1, 30, 70, 140, 300]:
		m.day_count = d
		_ok(wt.season_index() == 1, "день %d: сезон зима, а не %d" % [d, wt.season_index()])
	var UI = preload("res://scripts/camp_ui.gd")
	for t in UI.BUILD_TABS:
		_ok(not ("cabin" in t[1]), "избы нет в меню построек")
	_ok(m.hero != null, "герой есть")
	print("итого провалов: ", fails)
	quit()
