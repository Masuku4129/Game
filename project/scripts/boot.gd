extends Control
## Лёгкая стартовая сцена: если она видна, движок и видеодрайвер работают. Дальше игра грузится по кнопке.
func _ready() -> void:
	var prev := ""
	if FileAccess.file_exists("user://trace.txt"):
		prev = FileAccess.get_file_as_string("user://trace.txt").strip_edges()
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.12, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(560, 160)
	box.custom_minimum_size = Vector2(800, 0)
	box.add_theme_constant_override("separation", 24)
	add_child(box)
	var l := Label.new()
	l.text = "КОЛЕЯ — движок запущен"
	l.add_theme_font_size_override("font_size", 56)
	box.add_child(l)
	if prev != "":
		var ls := prev.split("\n")
		var p := Label.new()
		p.text = "Прошлый запуск игры дошёл до: %s" % ls[ls.size() - 1]
		p.add_theme_font_size_override("font_size", 30)
		box.add_child(p)
	var b := Button.new()
	b.text = "СТАРТ"
	b.custom_minimum_size = Vector2(500, 140)
	b.add_theme_font_size_override("font_size", 56)
	b.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	box.add_child(b)
