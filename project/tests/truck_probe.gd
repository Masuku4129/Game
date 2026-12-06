extends SceneTree
## Пробный прогон физики: печатает ход разгона и посадку подвески.
var t: Truck
var frame := 0
var mode := "asphalt"
var log_t := 0.0
func _initialize() -> void:
	t = Truck.new()
	root.add_child(t)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		mode = args[0]
	if mode == "asphalt":
		t.place(0.0, -100.0, 0.0)
	else:
		t.place(150.0, Terrain.zc(150.0), -PI / 2.0)
	t.enabled = true
func _process(dt: float) -> bool:
	frame += 1
	var tm := frame / 60.0
	if tm < 2.0:
		t.in_gas = 0.0
	elif tm < 2.1 and t.gi < 2:
		t.shift_up()
	if mode != "asphalt" and tm > 2.5 and t.gi < (4 if mode == "mud4" else 3) and t._shift_t < 0.0 and t.rpm > 1900.0:
		t.shift_up()
	if mode != "asphalt":
		var pos := t.global_position
		var ax := pos.x + 14.0
		var tgt := Vector3(ax, 0, Terrain.zc(ax))
		var hd := -t.global_transform.basis.z
		var to := (tgt - Vector3(pos.x, 0, pos.z)).normalized()
		var ang := hd.signed_angle_to(to, Vector3.UP)   # + = влево
		t.in_steer = clampf(-ang * 2.2, -1.0, 1.0)
	if tm >= 2.0:
		t.in_gas = 1.0
		# автомат-бот: повышает при rpm>2050 и скорости, понижает при rpm<1000
		if mode == "asphalt" and t.gi < 7 and t.rpm > 2100.0 and t._shift_t < 0.0:
			t.shift_up()
	if frame % 30 == 0 and (tm < 4.0 or frame % 120 == 0):
		print(t.dbg, "t=%.1f v=%.2f rpm=%.0f g=%s y=%.2f ext0=%.3f ext4=%.3f up=%.3f gr=%d slip=%.2f pos=(%.0f,%.0f) lat=%.2f" % [tm, t.speed, t.rpm, t.gear_name(), t.global_position.y, t.ext[0], t.ext[4], t.global_transform.basis.y.y, t.grounded, t._slip[4], t.global_position.x, t.global_position.z, Terrain.lat(t.global_position.x, t.global_position.z)])
	return tm > (45.0 if mode == "asphalt" else 90.0)
