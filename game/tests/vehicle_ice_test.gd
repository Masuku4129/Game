extends SceneTree
## Лёд не держит КамАЗ: над водой глубже 0,25 м при ледяном покрове он проламывается; печка кабины греет; откапывание сдвигает назад.
var fails := 0
func _ok(c: bool, t: String) -> void:
	if not c:
		fails += 1
		print("ПРОВАЛ: ", t)
func _initialize() -> void:
	var m: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(m)
	for _i in 900:
		await process_frame
		if m.vehicle != null and m.get("boot_done") == true:
			break
	var v = m.vehicle
	v.broken = false
	v.driving = true
	m.weather.ice = 1.0
	v.speed = 3.0
	for i in 6:
		v._wd[i] = 0.6
	for i in 140:
		v._ice_tick(0.016)
	_ok(v._ice_br_t > 0.0, "лёд проломился под КамАЗом: %.1f" % v._ice_br_t)
	_ok(v.extra_sink >= 0.25, "колёса провалились: %.2f" % v.extra_sink)
	v.driving = true
	v.heater = true
	_ok(v.warm_bonus() >= 0.5, "печка кабины греет: %.2f" % v.warm_bonus())
	var p0: Vector3 = v.position
	v._unstick_nudge()
	_ok(v.position.distance_to(p0) > 0.9, "после откапывания машина сдвинута назад: %.1f м" % v.position.distance_to(p0))
	print("итого провалов: ", fails)
	quit(fails)
