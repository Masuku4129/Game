extends SceneTree
## Трясина: выбраться можно всегда. С жердью — за несколько нажатий, без неё — руками (дольше и тяжелее), без тупика.
##   godot --headless --path . --script res://tests/bog_escape_test.gd
var fails := 0
func _initialize() -> void:
	call_deferred("_run")
func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
func _presses(m: Node3D, pole: bool) -> int:
	var h = m.hero
	m.inv = {"bog_pole": 1} if pole else {}
	h.swamp_sink = 1.3
	h.swamp_escape_progress = 0.0
	var n := 0
	while h.swamp_sink > 0.72 and n < 200:
		m.stamina = 1.0
		h.do_action()
		n += 1
	return n
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var h = m.hero
	h.swamp_sink = 1.3
	m.inv = {}
	_c(h.action_label() == "Выбираться руками", "без жерди кнопка «Выбираться руками», а не тупик (%s)" % h.action_label())
	m.inv = {"bog_pole": 1}
	_c(h.action_label() == "Упереться жердью", "с жердью — «Упереться жердью»")
	var with_pole := _presses(m, true)
	var by_hand := _presses(m, false)
	print("нажатий: с жердью %d, руками %d" % [with_pole, by_hand])
	_c(with_pole <= 8, "с жердью выбираются быстро (%d)" % with_pole)
	_c(by_hand < 200 and by_hand >= with_pole * 2, "руками можно, но заметно дольше (%d)" % by_hand)
	m.stamina = 0.0
	h.swamp_sink = 1.3
	m.inv = {}
	var before: float = h.swamp_sink
	h.do_action()
	_c(h.swamp_sink == before, "без сил руками не выбраться — отдых нужен")
	quit(1 if fails > 0 else 0)
