extends Node3D
## КамАЗ-5350 на старте: сесть/выйти, вести (стик: вправо-влево — руль, вверх/вниз — газ/тормоз), бензин ограничен.
## Модель — vehicle_geo.gd. Герой на время поездки скрыт и «прикреплён» к машине (камера едет следом).
const GEO = preload("res://scripts/vehicle_geo.gd")
const FUEL_MAX := 60.0          # «какое-то время» ходу: ~6 минут на полном газу
const MAX_SPEED := 14.0         # м/с по снегу (≈50 км/ч)
const REVERSE := 4.0
const TURN_RATE := 1.1          # рад/с на малой скорости
const BOARD_R := 4.2

var main: Node3D
var car: Node3D
var driving := false
var fuel := FUEL_MAX
var speed := 0.0
var yaw := 0.0
var lights_on := false
var broken := true          # в начале игры КамАЗ неисправен; починить — отдельная ветка заданий
var missing: Array = ["аккумулятор", "топливный насос"]   # что нужно найти и поставить
var _stuck_said := false
var snow_k := 0.0           # сопротивление снега под колёсами 0..1 (для диагностики и тестов)
var _wheel_ang := 0.0
var _steer := 0.0

func setup(m: Node3D, at: Vector3, face: float) -> void:
	main = m
	car = GEO.build()
	add_child(car)
	position = Vector3(at.x, main.ground_at(at.x, at.z), at.z)
	yaw = face
	rotation.y = yaw
	_settle()

## Подставить машину на рельеф: высота под центром, крен и тангаж по уклону под осями.
func _settle() -> void:
	var f := Vector3(sin(yaw), 0.0, cos(yaw))        # «вперёд» кабины — это −Z модели
	var fwd := -f
	var p := position
	var hf: float = main.ground_at(p.x + fwd.x * 2.6, p.z + fwd.z * 2.6)
	var hb: float = main.ground_at(p.x - fwd.x * 2.8, p.z - fwd.z * 2.8)
	var hl: float = main.ground_at(p.x - fwd.z * 1.1, p.z + fwd.x * 1.1)
	var hr: float = main.ground_at(p.x + fwd.z * 1.1, p.z - fwd.x * 1.1)
	position.y = lerpf(position.y, (hf + hb + hl + hr) * 0.25, 0.35)
	rotation = Vector3(atan2(hf - hb, 5.4), yaw, atan2(hl - hr, 2.2) * -1.0)

func repair(part: String) -> void:
	missing.erase(part)
	if missing.is_empty():
		broken = false
		main._say("КамАЗ исправен: двигатель завёлся")

func action_label() -> String:
	if driving:
		return "Выйти из машины"
	if main.hero != null and not main.hero.on_raft and main.hero.position.distance_to(position) < BOARD_R:
		return "Осмотреть КамАЗ" if broken else "Сесть в машину"
	return ""

func do_action() -> void:
	if driving:
		_leave()
	else:
		_board()

func _board() -> void:
	if broken:
		main._say("Двигатель не заводится. Нужно: %s. В кунге можно укрыться от ветра." % ", ".join(missing))
		return
	if fuel <= 0.0:
		main._say("В баке пусто: машина не едет, но в кунге можно укрыться")
	driving = true
	var h = main.hero
	h.visible = false
	h.vel = Vector3.ZERO
	main._say("Вы за рулём КамАЗа. Стик: руль и газ. Бензин: %d%%" % int(fuel / FUEL_MAX * 100.0))

func _leave() -> void:
	driving = false
	speed = 0.0
	var h = main.hero
	var side := Vector3(cos(yaw), 0.0, -sin(yaw)) * -3.0   # выходим с левой стороны (место водителя)
	var q: Vector3 = position + side
	q.y = main.ground_at(q.x, q.z)
	h.position = q
	h.visible = true
	main._say("Вы вышли из машины")

func toggle_lights() -> void:
	lights_on = not lights_on
	for n in ["light_l", "light_r"]:
		var l := car.get_node_or_null(n) as SpotLight3D
		if l != null:
			l.light_energy = 6.0 if lights_on else 0.0

## Вызывается из hero._process_main, пока driving.
func hero_tick(delta: float) -> void:
	var h = main.hero
	var mv: Vector2 = h.move_vec
	var gas := -mv.y if absf(mv.y) > 0.15 else 0.0
	var steer := mv.x if absf(mv.x) > 0.12 else 0.0
	var has_fuel := fuel > 0.0
	# снег под машиной: глубже — тяжелее ход, ниже потолок скорости, дольше разгон, колёса буксуют; глубже 0,7 м можно сесть на днище
	var sd: float = float(main.feet.snow_depth(position.x, position.z)) if main.feet != null else 0.0
	snow_k = clampf(sd / 0.7, 0.0, 1.0)
	var vmax := MAX_SPEED * (1.0 - snow_k * 0.65)
	var accel := 5.0 * (1.0 - snow_k * 0.55)
	if gas > 0.0 and has_fuel:
		speed = minf(vmax, speed + gas * accel * delta)
		fuel = maxf(0.0, fuel - (0.35 + absf(speed) * 0.012) * gas * delta)
	elif gas < 0.0:
		speed = maxf(-REVERSE, speed + gas * 8.0 * delta) if speed <= 0.2 else maxf(0.0, speed + gas * 9.0 * delta)
		if has_fuel and speed < 0.0:
			fuel = maxf(0.0, fuel - 0.1 * delta)
	else:
		speed = move_toward(speed, 0.0, (2.2 + snow_k * 3.5) * delta)   # накат; в глубоком снегу гасится быстро
	_steer = lerpf(_steer, steer, 1.0 - exp(-6.0 * delta))
	# в снегу передние колёса скользят: машина хуже слушается руля
	var turn := _steer * TURN_RATE * (1.0 - snow_k * 0.4) * clampf(absf(speed) / 4.0, 0.0, 1.0) * (1.0 if speed >= 0.0 else -1.0)
	if snow_k > 0.9 and absf(speed) < 1.5 and gas > 0.0:
		if not _stuck_said:
			_stuck_said = true
			main._say("КамАЗ сел на днище в глубоком снегу. Нужна лопата или разгон назад.")
	yaw -= turn * delta
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var np := position + fwd * speed * delta
	var half: float = main.world_half() - 12.0
	var gh: float = main.ground_at(np.x, np.z)
	var slope: float = 1.0 - main.ground_normal(np.x, np.z).y
	if absf(np.x) > half or absf(np.z) > half or gh < main.WATER_Y + 0.1 or slope > 0.42 or main.blocked(np.x, np.z, 1.3, position.y):
		speed = -speed * 0.2   # упёрлись: отскок
	else:
		position.x = np.x
		position.z = np.z
	_settle()
	# колёса крутятся, передние поворачиваются
	_wheel_ang += speed * delta / 0.62
	for w in car.get_children():
		if String(w.name).begins_with("wheel_"):
			w.rotation.x = _wheel_ang
			if String(w.name).ends_with("0"):
				w.rotation.y = -_steer * 0.45
	h.position = position + Vector3(0, 1.4, 0)
	h.visible = false
	h.vel = Vector3.ZERO
