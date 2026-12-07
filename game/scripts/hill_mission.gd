extends Node
## «Холм»: задание «Займите позицию», голос рации, поваленные брёвна на колее, финиш на поляне.
var main: Node3D
var label: Label
var big: Label
var radio: AudioStreamPlayer
var t := 0.0
var spoke := false
var done := false
const FINISH_R := 35.0
const TASK := "Займите позицию"

func setup(m: Node3D) -> void:
	main = m
	_build_logs()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	label = Label.new()
	label.anchor_right = 1.0
	label.position = Vector2(0, 8)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color(1, 0.93, 0.6))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	big = Label.new()
	big.anchor_right = 1.0
	big.anchor_bottom = 0.45
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big.add_theme_font_size_override("font_size", 44)
	big.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	big.add_theme_constant_override("outline_size", 10)
	big.text = "ЗАДАНИЕ\n" + TASK
	layer.add_child(big)
	radio = AudioStreamPlayer.new()
	radio.volume_db = 2.0
	add_child(radio)

func _build_logs() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.17, 0.11)
	mat.roughness = 0.95
	for lg in main.road.hill_logs:
		var x: float = lg[0]
		var z: float = lg[1]
		var ang: float = lg[2]
		var ln: float = lg[3]
		var r: float = lg[4]
		var ax := Vector3(sin(ang), 0.0, cos(ang))
		var y: float = main.height(x, z) + r * 0.6
		var c := Vector3(x, y, z)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = r * 0.85
		cm.bottom_radius = r
		cm.height = ln
		cm.radial_segments = 8
		cm.rings = 1
		mi.mesh = cm
		mi.material_override = mat
		mi.position = c
		mi.basis = _rot_to(ax)
		main.add_child(mi)
		main._add_solid([1, c - ax * ln * 0.5, c + ax * ln * 0.5, r, 0.0])

func _rot_to(ax: Vector3) -> Basis:
	# ось цилиндра (Y) -> ax
	var up := Vector3.UP
	var cr := up.cross(ax)
	if cr.length() < 0.001:
		return Basis.IDENTITY
	return Basis(cr.normalized(), acos(clampf(up.dot(ax), -1.0, 1.0)))

func on_board() -> void:
	if spoke:
		return
	spoke = true
	_play("res://sounds/radio_a.ogg")
	main._say("Рация: займите позицию на вершине холма")

func _play(p: String) -> void:
	var s = load(p)
	if s != null:
		radio.stream = s
		radio.play()

func _process(dt: float) -> void:
	if main == null or main.hero == null:
		return
	t += dt
	if big != null:
		big.modulate.a = clampf(1.0 - (t - 6.0) / 1.5, 0.0, 1.0)
		if t > 8.0:
			big.visible = false
	var p: Vector3 = main.hero.position
	if main.vehicle != null and main.vehicle.driving:
		p = main.vehicle.position
	var tp := Road.HILL_TOP
	var d := Vector2(p.x - tp.x, p.z - tp.y).length()
	if done:
		label.text = "Позиция занята"
		return
	label.text = "Задание: %s — до поляны %d м" % [TASK.to_lower(), int(d)]
	if d < FINISH_R:
		done = true
		_play("res://sounds/radio_b.ogg")
		main._say("Позиция занята!")
