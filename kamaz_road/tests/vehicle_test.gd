extends SceneTree
## Физика КамАЗа на заглушке мира: асфальт → грязь с колеёй → подъём. Без кадров: прямой вызов step(1/60).
const VEH = preload("res://scripts/vehicle.gd")
var fails := 0
class StubWorld:
	var ruts := {}
	var mud_from := 120.0     # z < -mud_from — грязь
	var slope_from := 400.0   # z < -slope_from — подъём 8%
	func ground_h(x: float, z: float) -> float:
		var h := 0.0
		if -z > slope_from: h = (-z - slope_from) * 0.08
		return h - rut_at(x, z)
	func ground_n(x: float, z: float) -> Vector3:
		if -z > slope_from: return Vector3(0, 1, -0.08).normalized()   # уклон вверх по -Z
		return Vector3.UP
	func mud_at(_x: float, z: float) -> float:
		return 1.0 if -z > mud_from else 0.0
	func _k(x: float, z: float) -> Vector2i:
		return Vector2i(int(floor(x / 0.1)), int(floor(z / 0.1)))
	func rut_at(x: float, z: float) -> float:
		return ruts.get(_k(x, z), 0.0)
	func stamp_rut(x: float, z: float, r: float, d: float, _dt: float) -> void:
		for dx in range(-3, 4):
			for dz in range(-3, 4):
				var k := _k(x + dx * 0.1, z + dz * 0.1)
				var f := cos(clampf(Vector2(dx, dz).length() * 0.1 / r, 0, 1) * PI * 0.5)
				ruts[k] = maxf(ruts.get(k, 0.0), d * f)
func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", m)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var w := StubWorld.new()
	var v := Node3D.new()
	v.set_script(VEH)
	root.add_child(v)
	v.setup(w, Vector3(0, 0, 0), 0.0)
	v.driving = true
	print("покой: yc=%.3f pitch=%.2f° roll=%.2f° нагрузки %s" % [v.yc, rad_to_deg(v.pitch), rad_to_deg(v.roll), str(Array(v._fz).map(func(a): return int(a)))])
	_ok(absf(rad_to_deg(v.pitch)) < 1.0 and absf(rad_to_deg(v.roll)) < 0.5, "на ровном месте кузов не перекошен")
	var prev_rpm: float = v.rpm; var worst := 0.0; var t := 0.0
	var marks := {}; var maxp := 0.0; var maxr := 0.0; var gears := []
	var lastg: int = v.gear
	for i in 60 * 140:
		t += 1.0 / 60.0
		v.set_input(1.0, 0.0, 0.0)
		v.step(1.0 / 60.0)
		worst = maxf(worst, absf(v.rpm - prev_rpm)); prev_rpm = v.rpm
		maxp = maxf(maxp, absf(v.pitch)); 
		if v.gear != lastg:
			gears.append("%d→%d@%.0fм/%.0fкмч" % [lastg, v.gear, -v.position.z, v.speed * 3.6]); lastg = v.gear
		for m in [100, 200, 300, 450, 600]:
			if -v.position.z > m and not marks.has(m):
				marks[m] = "t=%.1fс v=%.1f км/ч g=%d rpm=%d" % [t, v.speed * 3.6, v.gear, v.rpm]
		if -v.position.z > 650: break
	print("отметки: ", marks)
	print("переключения: ", gears)
	print("макс. скачок оборотов за кадр: %d об/мин; макс. тангаж %.1f°; колея: %d ячеек" % [worst, rad_to_deg(maxp), w.ruts.size()])
	_ok(worst < 120.0, "обороты не прыгают (было ~1170/кадр)")
	_ok(-v.position.z > 600.0, "доехал по асфальту, грязи и подъёму до 600 м (t=%.0f с)" % t)
	# торможение и остановка
	for i in 60 * 30:
		v.set_input(0.0, 1.0, 0.0); v.step(1.0 / 60.0)
	_ok(absf(v.speed) < 0.05, "тормозит до остановки (v=%.2f)" % v.speed)
	# поворот
	var v2 := Node3D.new(); v2.set_script(VEH); root.add_child(v2); v2.setup(StubWorld.new(), Vector3(50, 0, 50), 0.0); v2.driving = true
	for i in 60 * 6: v2.set_input(0.5, 0.0, -1.0); v2.step(1.0 / 60.0)
	var yaw0: float = v2.yaw
	print("поворот налево: yaw=%.1f° v=%.1f км/ч крен=%.1f°" % [rad_to_deg(v2.yaw), v2.speed * 3.6, rad_to_deg(v2.roll)])
	_ok(v2.yaw > 0.5, "руль влево поворачивает налево")
	_ok(v2.roll < 0.0, "в левом повороте кузов кренится наружу (вправо вниз)")
	print("ИТОГ: ", "ВСЁ ОК" if fails == 0 else "ПРОВАЛОВ: %d" % fails)
	quit(1 if fails > 0 else 0)
