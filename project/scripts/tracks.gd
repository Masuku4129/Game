class_name Tracks
extends Node3D
## Следы колёс на грязи и грунте: каждое колесо оставляет отпечатки протектора (ёлочка) каждые ~0.4 м.
## Кольцевой буфер в одном MultiMesh — стоимость не растёт со временем; старые следы затираются новыми (~1000 м пути).
const N := 3600
const STEP := 0.42
var mm: MultiMesh
var _i := 0
var _n := 0
var _last := [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]

func _ready() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(0.46, 0.66)
	q.orientation = PlaneMesh.FACE_Y
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = N
	mm.visible_instance_count = 0
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tread()
	m.albedo_color = Color(0.035, 0.025, 0.017, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.9
	m.metallic_specular = 0.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 120.0
	add_child(mi)

static func _tread() -> ImageTexture:
	var w := 32
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := float(x) / (w - 1)
			var side := absf(u - 0.5) * 2.0
			var edge := clampf((1.0 - side) * 5.0, 0.0, 1.0)          # мягкие боковые края
			var chev := fposmod(float(y) / 8.0 + side * 0.9, 1.0)
			var lug := 1.0 if chev < 0.55 else 0.35              # ёлочка: выступы протектора
			var a := edge * lug * 0.97
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func update(truck: Truck) -> void:
	if truck.speed < 0.15 and truck.speed > -0.15:
		return
	for i in 6:
		var w: Array = Truck.WHEELS[i]
		var p: Vector3 = truck.global_transform * Vector3(w[0], 0.0, w[1])
		var s := Terrain.surface(p.x, p.z)
		if s != Terrain.Surf.MUD and s != Terrain.Surf.DIRT and s != Terrain.Surf.PUDDLE:
			_last[i] = Vector3.INF
			continue
		p.y = Terrain.H(p.x, p.z)
		var l: Vector3 = _last[i]
		if l.x == INF or l.distance_to(p) >= STEP:
			var dir := p - l if l.x != INF else -truck.global_transform.basis.z
			dir.y = 0.0
			if dir.length() < 0.01:
				dir = -truck.global_transform.basis.z
			dir = dir.normalized()
			if truck.speed < 0.0 and l.x == INF:
				dir = -dir
			var n := Terrain.normal(p.x, p.z)
			var zx := dir - n * dir.dot(n)
			zx = zx.normalized()
			var xx := n.cross(zx).normalized()
			var b := Basis(xx, n, zx)
			mm.set_instance_transform(_i, Transform3D(b, p + n * 0.045))
			_last[i] = p
			_i = (_i + 1) % N
			_n = mini(_n + 1, N)
			mm.visible_instance_count = _n
