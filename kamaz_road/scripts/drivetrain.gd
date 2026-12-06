class_name Drivetrain
extends RefCounted
## Двигатель КамАЗ-740 + 9-ступенчатая КПП с автоматическим управлением сцеплением.
##
## Почему так: в старом проекте 1-я→2-я передачи отличались в 2,2 раза и переключались за один кадр без сцепления,
## поэтому обороты «падали» на 40–50% мгновенно (2323→1150 об/мин) — это и звучало как разгазовка на ходу.
## Здесь: шаг между передачами ≈ 1,36 (обороты при переключении падают ~26%), а само переключение —
## настоящая последовательность: подача топлива режется, сцепление размыкается, двигатель плавно
## (с инерцией) выходит на обороты новой передачи, сцепление смыкается по S-кривой.

const R_WHEEL := 0.597
const ETA := 0.85
const RPM_IDLE := 700.0
const RPM_MAX := 2600.0
const RPM_GOV := 2450.0                      # регулятор ТНВД начинает резать подачу
## полное передаточное число (КПП × раздатка × главная пара), 1…9
const RATIOS := [88.0, 64.8, 47.7, 35.1, 25.9, 19.0, 14.0, 10.3, 7.6]
const REVERSE_RATIO := 64.8
const TORQUE := [[700.0, 430.0], [1000.0, 600.0], [1300.0, 667.0], [1700.0, 667.0], [2000.0, 600.0], [2300.0, 500.0], [2500.0, 330.0], [2600.0, 0.0]]

# длительности фаз переключения, с
const T_OPEN := 0.14
const T_SYNC := 0.30
const T_CLOSE := 0.30
const MIN_DWELL := 0.5                       # не переключаться чаще
const RPM_FALL := 2200.0                     # свободное падение оборотов при сброшенном газе, об/мин/с
const RPM_RISE := 4500.0                     # набор оборотов (двигатель + «перегазовка» на понижающей)
const RPM_TIE := 5000.0                      # следование оборотов за колёсами при замкнутом сцеплении

var gear := 2                                # 1…9
var rpm := RPM_IDLE
var clutch := 1.0                            # 0 — разомкнуто, 1 — замкнуто (доля передаваемого момента)
var phase := 0                               # 0 — едем, 1 — размыкание, 2 — синхронизация, 3 — смыкание
var shift_count := 0
var _t := 0.0
var _to_gear := 2
var _dwell := 0.0
var _launch := 1.0                           # плавное «схватывание» при трогании
var last_thr := 0.0                          # реально поданный газ (после регулятора и отсечки при переключении)

static func torque(r: float) -> float:
	if r <= TORQUE[0][0]:
		return TORQUE[0][1]
	for i in range(1, TORQUE.size()):
		if r <= TORQUE[i][0]:
			var a: Array = TORQUE[i - 1]
			var b: Array = TORQUE[i]
			return lerpf(a[1], b[1], (r - a[0]) / (b[0] - a[0]))
	return 0.0

static func rpm_at(speed: float, ratio: float) -> float:
	return absf(speed) / R_WHEEL * ratio * 60.0 / TAU

static func ratio_of(g: int) -> float:
	return RATIOS[clampi(g, 1, 9) - 1]

## Сила тяги на ободе колёс в данной передаче и на данных оборотах при полном газе (для оценок автомата).
static func pull(g: int, r: float) -> float:
	return torque(r) * ratio_of(g) * ETA / R_WHEEL

func reset(g: int = 2) -> void:
	gear = g
	_to_gear = g
	phase = 0
	clutch = 1.0
	rpm = RPM_IDLE
	_dwell = MIN_DWELL
	_launch = 1.0
	shift_count = 0

func _ss(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Один шаг. speed — скорость вдоль хода (м/с, всегда ≥0 для расчёта оборотов), thr_in — газ 0…1,
## f_res — оценка сопротивления движению, Н (качение + уклон + воздух), brake — педаль 0…1.
## Возвращает силу тяги на ободе, Н (≥0), вперёд/назад направляет вызывающий.
func step(dt: float, speed: float, thr_in: float, f_res: float, brake: float, reverse: bool) -> float:
	var v := absf(speed)
	var ratio: float = REVERSE_RATIO if reverse else ratio_of(gear)
	_dwell += dt
	# ---------------- выбор передачи (только когда едем нормально)
	if phase == 0 and not reverse:
		_auto_select(v, thr_in, f_res, brake)
	elif reverse:
		gear = 1 if gear > 1 and v < 0.3 else gear
	# ---------------- фазы переключения
	var thr := thr_in
	match phase:
		1:
			_t += dt
			clutch = 1.0 - _ss(_t / T_OPEN)
			thr = 0.0
			if _t >= T_OPEN:
				gear = _to_gear
				shift_count += 1
				phase = 2
				_t = 0.0
		2:
			_t += dt
			clutch = 0.0
			thr = 0.0
			if _t >= T_SYNC:
				phase = 3
				_t = 0.0
		3:
			_t += dt
			clutch = _ss(_t / T_CLOSE)
			if _t >= T_CLOSE:
				phase = 0
				clutch = 1.0
				_dwell = 0.0
	ratio = REVERSE_RATIO if reverse else ratio_of(gear)
	var rpm_w := rpm_at(v, ratio)
	# ---------------- обороты двигателя
	if phase == 0 or phase == 3:
		# сцепление замкнуто (или смыкается): двигатель привязан к колёсам; при трогании — пробуксовка сцепления
		var tgt := rpm_w
		if v < 1.2 or rpm_w < 1000.0:
			# трогание: сцепление скользит, двигатель держится выше холостых, пока колёса не раскрутятся
			var slip_rpm := RPM_IDLE + (1250.0 - RPM_IDLE) * thr
			tgt = maxf(rpm_w, slip_rpm)
			if thr > 0.05:
				_launch = minf(1.0, _launch + dt * 1.6)
			elif v < 0.1:
				_launch = 0.0
		else:
			_launch = 1.0
		var rate := RPM_TIE if phase == 0 else 3500.0
		rpm = move_toward(rpm, tgt, rate * dt)
		if phase == 3:
			# смыкающееся сцепление: обороты уже должны быть почти равны колёсным
			rpm = move_toward(rpm, rpm_w, 6000.0 * dt * _ss(_t / T_CLOSE))
	else:
		# сцепление разомкнуто: двигатель свободен. Падает за счёт трения / «перегазовки» на понижающей
		var tgt2 := maxf(rpm_w, RPM_IDLE) if phase == 2 else rpm
		if phase == 1:
			tgt2 = maxf(RPM_IDLE, rpm - 400.0)
		var rt: float = RPM_RISE if tgt2 > rpm else RPM_FALL
		rpm = move_toward(rpm, tgt2, rt * dt)
	rpm = clampf(rpm, RPM_IDLE, RPM_MAX)
	# ---------------- регулятор и тяга
	var gov := 1.0
	if rpm > RPM_GOV:
		gov = clampf((RPM_MAX - rpm) / (RPM_MAX - RPM_GOV), 0.0, 1.0)
	last_thr = thr * gov
	var launch_k := _ss(_launch) if (v < 1.2 and phase == 0) else 1.0
	var c := pow(clutch, 1.5) * launch_k
	var f := torque(rpm) * last_thr * ratio * ETA / R_WHEEL * c
	return maxf(f, 0.0)

## Торможение двигателем (сила против хода, Н) при сброшенном газе.
func engine_brake(speed: float, thr: float, reverse: bool) -> float:
	if thr > 0.05 or phase != 0:
		return 0.0
	var ratio: float = REVERSE_RATIO if reverse else ratio_of(gear)
	return 0.06 * torque(rpm) * ratio * ETA / R_WHEEL * clampf(rpm_at(speed, ratio) / 1500.0, 0.0, 1.0)

func _auto_select(v: float, thr: float, f_res: float, brake: float) -> void:
	# --- стоим / трогаемся: стартовая передача по нагрузке (с гистерезисом), дальше до 2 м/с не переключаем
	if v < 0.35:
		var need_low := pull(2, 1300.0) < (2.2 if gear == 2 else 3.2) * f_res
		gear = 1 if need_low else 2
		return
	if v < (2.0 if gear == 2 else 1.2) and gear <= 2:
		return
	if _dwell < MIN_DWELL:
		return
	var ratio := ratio_of(gear)
	var rpm_w := rpm_at(v, ratio)
	var up_rpm := 1450.0 + 700.0 * thr            # при полном газе тянем до ≈2150
	var dn_rpm := 1050.0 + 250.0 * thr
	# вверх: только если на следующей передаче хватит тяги с запасом (иначе в грязи автомат «мечется»)
	if gear < 9 and rpm_w > up_rpm and brake < 0.2:
		var r_next := rpm_at(v, ratio_of(gear + 1))
		# после переключения обороты не должны сразу попасть под порог понижения (иначе 3↔4 «метание» в грязи)
		if pull(gear + 1, r_next) > 1.35 * f_res and r_next > dn_rpm + 330.0:
			_begin_shift(gear + 1)
			return
	# вниз: обороты упали / педаль в пол, а тяги не хватает
	if gear > 1:
		var kick := thr > 0.7 and rpm_w < 1250.0
		var lug := rpm_w < dn_rpm
		if kick or lug or (brake > 0.4 and rpm_w < 1250.0):
			_begin_shift(gear - 1)

func _begin_shift(to: int) -> void:
	_to_gear = clampi(to, 1, 9)
	phase = 1
	_t = 0.0
