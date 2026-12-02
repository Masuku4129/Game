extends SceneTree
## Снимки цоколя избы на ровном месте и на склоне (без игры, на плоскости с наклоном).
##   SHOT_DIR=/tmp/cab SLOPES=0,9,15 xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/cabin_plinth_shot.gd
## Склон направлен вдоль +Z (к крыльцу) и вбок (+X): так нижняя сторона то у крыльца, то сбоку.
## Печатает зазор между землёй и низом цоколя/бревна по углам (min_clear должен быть > 0).

const GEO = preload("res://scripts/build_geo.gd")
var out := "/tmp/cab"

func _initialize() -> void:
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var d := OS.get_environment("SHOT_DIR")
	if d != "":
		out = d
	DirAccess.make_dir_recursive_absolute(out)
	var slopes := OS.get_environment("SLOPES").split(",", false)
	if slopes.is_empty():
		slopes = PackedStringArray(["0", "9", "15"])
	var pv = load("res://scripts/pveg.gd").new()
	var geo = GEO.new(pv)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.65, 0.75)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.75)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.current = true
	var hx := GEO.CW * 0.5
	var hz := GEO.CD * 0.5
	var corners := [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(-hx, hz), Vector2(hx, hz), Vector2(0, -hz), Vector2(-hx, 0), Vector2(hx, 0)]
	for sl in slopes:
		for dir_name in ["fwd", "side"]:
			var t := tan(deg_to_rad(float(sl)))
			var g := Vector2(0, t) if dir_name == "fwd" else Vector2(t, 0)     # градиент высоты по (x, z)
			var hs: Array = []
			for c: Vector2 in corners:
				hs.append(g.dot(c))
			var py: float = (hs.max() as float) - 0.1       # как build_mode._ground(): верх земли под углами - 0.1
			var gh: Array = []
			for h: float in hs:
				gh.append(h - py)
			var holder := Node3D.new()
			root.add_child(holder)
			var gm := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = Vector2(40, 40)
			gm.mesh = pm
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.85, 0.88, 0.92)    # снег
			gm.material_override = mat
			var nrm := Vector3(-g.x, 1.0, -g.y).normalized()
			gm.basis = Basis(Quaternion(Vector3.UP, nrm))
			gm.position = Vector3(0, -py, 0)
			holder.add_child(gm)
			var cab: Node3D = geo.cabin(GEO.NC, 1.0, gh)
			holder.add_child(cab)
			# зазор: у каждого угла низ камня цоколя vs земля — считаем по мешу plinth
			var gap := _gap(cab, g, py)
			print("PLINTH_GAP slope=", sl, " dir=", dir_name, " min_clear=", snappedf(gap, 0.01), " (>0 — камень ниже земли, <0 — парит)")
			for side in ["front", "back", "left", "right"]:
				var a := {"front": 0.0, "right": PI * 0.5, "back": PI, "left": -PI * 0.5}[side] as float
				var tgt := Vector3(0, 1.0, 0)
				cam.position = tgt + Vector3(sin(a), 0.0, cos(a)) * 11.0 + Vector3(0, 1.8, 0)
				cam.look_at(tgt, Vector3.UP)
				await _frames(4)
				root.get_viewport().get_texture().get_image().save_png("%s/cab_%s_%s_%s.png" % [out, sl, dir_name, side])
			holder.queue_free()
			await _frames(2)
	quit(0)

## Наименьший запас: (верх земли под точкой) - (низ камня), по вершинам мешей pads/plinth. Больше 0 — камень уходит под землю.
func _gap(cab: Node3D, g: Vector2, py: float) -> float:
	var worst := 1e9
	for nm in ["plinth", "pads"]:
		var mi := cab.get_node_or_null(nm) as MeshInstance3D
		if mi == null:
			continue
		var arr := mi.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		# низ камня на каждой позиции: минимум y в окрестности 0.25 м
		var cells := {}
		for v in vs:
			var k := Vector2i(roundi(v.x / 0.25), roundi(v.z / 0.25))
			cells[k] = minf(cells.get(k, 1e9), v.y)
		for k: Vector2i in cells:
			var ground := g.dot(Vector2(k.x * 0.25, k.y * 0.25)) - py
			worst = minf(worst, ground - float(cells[k]))
	return worst
