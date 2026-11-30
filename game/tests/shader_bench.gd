extends SceneTree
## Микробенчмарк фрагментных шейдеров: «старый» (из каталога OLD_DIR, например git show HEAD:...) против нового.
## Экран целиком закрыт одним листом с материалом; меряется медиана кадра программного GL (llvmpipe). Это ALU/выборки на пиксель
## в относительных единицах: на Adreno абсолютные цифры другие, порядок и пропорции — ориентир.
##   mkdir -p /tmp/gfx/old/paint; for f in paint/ground paint/leafcard ...; do git show HEAD:game/shaders/$f.gdshader > /tmp/gfx/old/$f.gdshader; done
##   OLD_DIR=/tmp/gfx/old xvfb-run -a godot --rendering-driver opengl3 --resolution 1280x720 --script res://tests/shader_bench.gd
## BENCH_ONLY=ground,sky — только перечисленные; BENCH_FRAMES — кадров на замер (по умолчанию 25).

var old_dir := "/tmp/gfx/old"
var frames := 25
var cam: Camera3D
var holder: Node3D
var we: WorldEnvironment

func _initialize() -> void:
	call_deferred("_run")

func _tex_noise(n: int, cover: float, alpha_only: bool = false) -> ImageTexture:
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for y in n:
		for x in n:
			var v := rng.randf()
			var a := 1.0 if rng.randf() < cover else 0.0
			img.set_pixel(x, y, Color(0.5 + 0.5 * v, 0.5 + 0.3 * v, 0.4, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _flat_tex(n: int, c: Color) -> ImageTexture:
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)

func _shader(path_new: String, old: bool) -> Shader:
	var sh := Shader.new()
	if old:
		sh.code = FileAccess.get_file_as_string(old_dir + "/" + path_new.trim_prefix("res://shaders/"))
	else:
		sh.code = FileAccess.get_file_as_string(path_new)
	return sh

func _card_mesh(size: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var nrm := PackedVector3Array()
	for c in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
		v.append(Vector3.ZERO)
		uv.append(Vector2(c[0], c[1]))
		uv2.append(Vector2(size, 0.0))
		col.append(Color(0.5, 0, 0, 1))
		nrm.append(Vector3(0, 1, 0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_NORMAL] = nrm
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _median(mat: Material, mesh: Mesh, xf: Transform3D) -> float:
	for c in holder.get_children():
		c.queue_free()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	holder.add_child(mi)
	for i in 8:
		await process_frame
	var ts: Array = []
	var last := Time.get_ticks_usec()
	for i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		ts.append(float(now - last) / 1000.0)
		last = now
	ts.sort()
	return ts[ts.size() / 2]

func _case(name: String, path: String, setup: Callable, mesh: Mesh, xf: Transform3D) -> void:
	var only := OS.get_environment("BENCH_ONLY").split(",", false)
	if not only.is_empty() and not (name in only):
		return
	var res := {}
	# порядок old,new,old,new: дрейф нагрузки машины не должен приписываться шейдеру
	for rep in 2:
		for old in [true, false]:
			var m := ShaderMaterial.new()
			m.shader = _shader(path, old)
			setup.call(m)
			var t: float = await _median(m, mesh, xf)
			var k := "old" if old else "new"
			res[k] = minf(res.get(k, 1e9), t)
	print("BENCH %-12s old=%.1f ms  new=%.1f ms  (%+.0f%%)" % [name, res["old"], res["new"], (res["new"] / res["old"] - 1.0) * 100.0])

func _run() -> void:
	if OS.get_environment("OLD_DIR") != "":
		old_dir = OS.get_environment("OLD_DIR")
	if OS.get_environment("BENCH_FRAMES") != "":
		frames = int(OS.get_environment("BENCH_FRAMES"))
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.0
	root.add_child(cam)
	cam.position = Vector3(0, 0, 5)
	cam.current = true
	holder = Node3D.new()
	root.add_child(holder)
	we = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.fog_enabled = true
	env.fog_density = 0.0
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var wall := QuadMesh.new()
	wall.size = Vector2(6, 6)
	var floor_xf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO)
	var wall_xf := Transform3D(Basis(), Vector3.ZERO)
	var field := _flat_tex(385, Color(0.6, 0.0, 0.0, 1.0))
	var black := _flat_tex(385, Color(0, 0, 0, 0))
	var brush := _tex_noise(64, 0.55)
	# наклон камеры для земли: ортогональная сверху
	var ground_setup := func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("field_tex", field)
		m.set_shader_parameter("hmap_tex", black)
		m.set_shader_parameter("zone_tex", black)
	var ground_zone := func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("field_tex", field)
		m.set_shader_parameter("hmap_tex", black)
		m.set_shader_parameter("zone_tex", _flat_tex(385, Color(0, 1, 0, 0)))   # болото везде: худший случай для ветки
		m.set_shader_parameter("wet", 0.5)
	# для земли камера смотрит сверху
	cam.position = Vector3(0, 5, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	cam.size = 24.0
	var big_floor := QuadMesh.new()
	big_floor.size = Vector2(40, 40)
	await _case("ground", "res://shaders/paint/ground.gdshader", ground_setup, big_floor, floor_xf)
	await _case("ground_bog", "res://shaders/paint/ground.gdshader", ground_zone, big_floor, floor_xf)
	await _case("water", "res://shaders/paint/water.gdshader", func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("hmap", black), big_floor, floor_xf)
	await _case("mist", "res://shaders/paint/mist.gdshader", func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("hmap", black)
		m.set_shader_parameter("mist", 0.8)
		m.set_shader_parameter("water_y", -2.0)
		m.set_shader_parameter("center", Vector3(0, 0, 0)), big_floor, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 2.0, 0)))
	# вертикальные листы перед камерой
	cam.position = Vector3(0, 0, 5)
	cam.rotation_degrees = Vector3.ZERO
	cam.size = 4.0
	await _case("leafcard", "res://shaders/paint/leafcard.gdshader", func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("brush", brush), _card_mesh(2.2), wall_xf)
	await _case("grasscard", "res://shaders/paint/grasscard.gdshader", func(m: ShaderMaterial) -> void:
		m.set_shader_parameter("strokes_tex", brush)
		m.set_shader_parameter("field_tex", field)
		m.set_shader_parameter("hero_pos", Vector3(10, 0, 0)), wall, wall_xf)
	await _case("foliage", "res://shaders/paint/foliage.gdshader", func(m: ShaderMaterial) -> void:
		pass, wall, wall_xf)
	# небо: камера вверх, фон — небо
	var sky_mat_new := ShaderMaterial.new()
	var only := OS.get_environment("BENCH_ONLY").split(",", false)
	if only.is_empty() or "sky" in only or "sky_night" in only:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 75.0
		cam.position = Vector3.ZERO
		cam.rotation_degrees = Vector3(40, 0, 0)
		for night in [false, true]:
			var res := {}
			for rep in 2:
				for old in [true, false]:
					var m := ShaderMaterial.new()
					m.shader = _shader("res://shaders/sky.gdshader", old)
					m.set_shader_parameter("sun_k", 0.0 if night else 1.0)
					m.set_shader_parameter("star_k", 1.0 if night else 0.0)
					m.set_shader_parameter("moon_k", 1.0 if night else 0.0)
					m.set_shader_parameter("sun_dir", Vector3(0.3, 0.8, 0.5).normalized())
					m.set_shader_parameter("moon_dir", Vector3(-0.3, 0.7, -0.4).normalized())
					var sk := Sky.new()
					sk.sky_material = m
					sk.radiance_size = Sky.RADIANCE_SIZE_64
					if not old:
						sk.process_mode = Sky.PROCESS_MODE_REALTIME
					var e2 := Environment.new()
					e2.background_mode = Environment.BG_SKY
					e2.sky = sk
					e2.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
					we.environment = e2
					for c in holder.get_children():
						c.queue_free()
					for i in 8:
						await process_frame
					var ts: Array = []
					var last := Time.get_ticks_usec()
					for i in frames:
						await process_frame
						if night and not old:
							m.set_shader_parameter("star_t", float(i) * 0.016)
						var now := Time.get_ticks_usec()
						ts.append(float(now - last) / 1000.0)
						last = now
					ts.sort()
					var k := "old" if old else "new"
					res[k] = minf(res.get(k, 1e9), ts[ts.size() / 2])
			print("BENCH %-12s old=%.1f ms  new=%.1f ms  (%+.0f%%)" % ["sky_night" if night else "sky_day", res["old"], res["new"], (res["new"] / res["old"] - 1.0) * 100.0])
	quit(0)
