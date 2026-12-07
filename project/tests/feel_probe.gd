extends SceneTree
## Ощущения КамАЗа: радиус поворота, крен/дифферент, запас хода руля
var t: Truck
var tm := 0.0
var phase := 0
var log := []
func _initialize() -> void:
	t = Truck.new()
	root.add_child(t)
	t.place(0.0, -100.0, 0.0)
	t.freeze = false
	t.enabled = true
func _physics_process(dt: float) -> bool:
	tm += dt
	var v := t.linear_velocity.length()
	var e := t.global_transform.basis.get_euler()
	if tm < 0.5:
		return false
	if tm < 2.0 and t.gi < 2:
		t.shift_up()
	t.in_gas = 0.0
	if phase == 0:        # разгон до 15 км/ч, потом полный руль
		t.in_gas = 0.6 if v < 4.2 else 0.12
		if tm > 12.0:
			phase = 1
			log.append("v0=%.1f" % v)
			tm = 0.6
	elif phase == 1:
		t.in_gas = 0.35 if v < 4.2 else 0.1
		t.in_steer = 1.0
		if tm > 9.0:
			var w := absf(t.angular_velocity.y)
			log.append("полный руль 15 км/ч: v=%.1f yawrate=%.3f R=%.1f м roll=%.1f° (скорость руля)" % [v, w, v / maxf(w, 0.001), rad_to_deg(e.z)])
			phase = 2
			t.in_steer = 0.0
			tm = 0.6
	elif phase == 2:       # разгон по прямой до 40 км/ч на 3-й
		if t.gi < 4 and t.rpm > 1900.0 and t._shift_t < 0.0:
			t.shift_up()
		t.in_gas = 1.0
		if v > 11.0 or tm > 40.0:
			log.append("40 км/ч: t=%.1f c, gear=%d" % [tm, t.gi])
			phase = 3
			tm = 0.6
	elif phase == 3:       # руль 50% на 40 км/ч — крен
		t.in_gas = 0.3 if v < 11.0 else 0.15
		t.in_steer = 0.5
		var r := rad_to_deg(e.z)
		if tm > 5.0:
			log.append("руль 0.5 на ~%.0f км/ч: roll=%.1f° ay=%.1f м/с² yawrate=%.2f" % [v * 3.6, r, absf(t._a_lat), absf(t.angular_velocity.y)])
			phase = 4
			t.in_steer = 0.0
			tm = 0.6
	elif phase == 4:       # торможение с 40 км/ч — дифферент
		t.in_brake = 1.0
		if tm > 0.0:
			log.append("торможение: pitch=%.2f° t=%.1f v=%.1f" % [rad_to_deg(e.x), tm, v]) if int(tm * 10) % 5 == 0 and tm < 3.0 else null
		if v < 0.3 or tm > 8.0:
			log.append("остановка за %.1f c" % tm)
			for l in log:
				print("FEEL ", l)
			quit()
	return false
