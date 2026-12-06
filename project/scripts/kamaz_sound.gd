extends Node
## Звук КамАЗ-740 (V8 дизель, 4 такта, 700–2600 об/мин): запуск, работа, остановка, трансмиссия, снег, кузов, буксование, тормоза, двери.
## Двигатель — из ЗАПИСЕЙ пользователя (assets/audio/kamaz_idle.ogg, kamaz_load.ogg), пересобранных по оборотам методом PSOLA
## (tools/kamaz_engine_psola.py), а не растянутых питчем; остальные слои (трансмиссия, снег, кузов, двери) — синтез. Пакет assets/audio/kamaz.ksnd (tools/kamaz_sound_gen.py):
##  • 5 диапазонов оборотов (700/1000/1400/1950/2550) × 2 режима («под газом» и «сброс газа/торможение двигателем»);
##    каждая петля — целое число рабочих циклов (2 оборота = 8 вспышек), поэтому стык бесшовный, а частота зажигания
##    точна: f = rpm/60·4 (700 об/мин → 46,7 Гц, 2000 → 133 Гц);
##  • между соседними диапазонами — равномощное смешивание по логарифму оборотов, питч внутри диапазона ≤ ±20 %
##    (нет «мультяшности» растяжения 0,85–1,75);
##  • вся нагрузка на CPU — смешение готовых петель движком Godot; в GDScript за кадр только арифметика громкостей (≈0,05 мс).
## Вход — состояние машины (vehicle.gd или словарь с теми же ключами): driving, fuel, rpm, speed, gear, reverse, snow_k, stuck,
## _in_gas, _in_brake, _slip[], _a_long, _a_lat, vy, pitch_v, roll_v, _door[].
## Громкость — только шинами: проигрыватели идут в шину «Kamaz» (→ «SFX»), громкость SFX задаёт settings/sfx.gd.
## Шина «Kamaz» содержит ФНЧ: в кабине (двери закрыты) звук приглушён, с открытой дверью/снаружи — яркий.

const PACK := "res://assets/audio/kamaz.ksnd"
const BUS := &"Kamaz"
const BANDS := [700.0, 1000.0, 1400.0, 1950.0, 2550.0]
const RPM_IDLE := 700.0
const CRANK_T := 1.45          # длительность стартёра, с (синхронно с семплом starter)
const CUT_CAB := 3400.0        # ФНЧ в кабине при закрытых дверях
const CUT_OPEN := 15000.0      # снаружи / дверь открыта
const ONESHOTS := 6

# кэш распакованного ассета: общий для всех экземпляров (тесты создают машину несколько раз)
static var _pack: Dictionary = {}

var _loops: Dictionary = {}    # имя → AudioStreamPlayer (петли)
var _shots: Array = []         # пул проигрывателей разовых звуков
var _vol: Dictionary = {}      # имя → сглаженная линейная громкость
var _lpf: AudioEffectLowPassFilter
var ready_ok := false

# состояние двигателя: 0 — заглушен, 1 — стартёр, 2 — работает, 3 — глохнет
var eng_state := 0
var _t := 0.0                  # время в текущем состоянии
var rpm_s := 0.0               # «звучащие» обороты (сглаженные; в запуске/остановке — свои)
var _gas_s := 0.0
var _first := true
var _idle_t := 0.0             # сколько не вызывали update (сторож)
var _clock := 0.0
var _prev_gear := 1
var _prev_rev := false
var _prev_door := [0.0, 0.0]
var _prev_brake := 0.0
var _prev_vy := 0.0
var _prev_pv := 0.0
var _prev_rv := 0.0
var _cool_thump := 0.0
var _cool_air := 0.0
var _rough := 0.0              # сглаженная «тряска» кузова
var _bus_try := 0.0
var cab_cut := CUT_CAB         # целевой срез ФНЧ (виден тестам)
var last_thump := 0.0          # последний замеренный удар (для настройки порога)
var stats := {"thumps": 0, "doors": 0, "shifts": 0, "air": 0}

## Создание проигрывателей. parent — узел машины (звук не 3D: кабина едет вместе с игроком).
func setup(parent: Node) -> void:
	if _pack.is_empty():
		_pack = load_pack(PACK)
	_ensure_bus()
	parent.add_child(self)
	for n in _pack.keys():
		var s: AudioStreamWAV = _pack[n]
		if s.loop_mode == AudioStreamWAV.LOOP_FORWARD:
			var p := AudioStreamPlayer.new()
			p.stream = s
			p.bus = BUS
			p.volume_db = -80.0
			add_child(p)
			_loops[n] = p
	for _i in ONESHOTS:
		var q := AudioStreamPlayer.new()
		q.bus = BUS
		add_child(q)
		_shots.append(q)
	ready_ok = not _loops.is_empty()

## Звучит ли двигатель: стартёр или любая петля оборотов играет (для тестов и отладки).
func audible() -> bool:
	for n in _loops:
		if String(n).begins_with("eng_") and (_loops[n] as AudioStreamPlayer).playing:
			return true
	for q in _shots:
		if q.playing and q.stream == _pack.get("starter"):
			return true
	return false

## Чтение ассета KSND в словарь имя → AudioStreamWAV (16 бит, моно, петля — на весь семпл).
static func load_pack(path: String) -> Dictionary:
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("kamaz_sound: нет файла " + path)
		return out
	var d := f.get_buffer(f.get_length())
	f.close()
	if d.size() < 6 or d.slice(0, 4).get_string_from_ascii() != "KSND":
		push_warning("kamaz_sound: неверный формат " + path)
		return out
	var n := d.decode_u16(4)
	var o := 6
	for _i in n:
		var ln := d[o]
		o += 1
		var nm := d.slice(o, o + ln).get_string_from_ascii()
		o += ln
		var rate := d.decode_u32(o)
		var cnt := d.decode_u32(o + 4)
		var lp := d[o + 8] != 0
		o += 9
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = int(rate)
		w.stereo = false
		w.data = d.slice(o, o + int(cnt) * 2)
		o += int(cnt) * 2
		if lp:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(cnt)
		out[nm] = w
	return out

## Шина «Kamaz»: отправляется в SFX (громкость — настройками игры), внутри ФНЧ приглушения кабины.
func _ensure_bus() -> void:
	var bi := AudioServer.get_bus_index(BUS)
	if bi < 0:
		AudioServer.add_bus()
		bi = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bi, BUS)
		var f := AudioEffectLowPassFilter.new()
		f.cutoff_hz = CUT_OPEN
		f.resonance = 0.6
		AudioServer.add_bus_effect(bi, f)
	_lpf = AudioServer.get_bus_effect(bi, 0) as AudioEffectLowPassFilter
	var snd := &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	if AudioServer.get_bus_send(bi) != snd:
		AudioServer.set_bus_send(bi, snd)

func _process(delta: float) -> void:
	_clock += delta
	_idle_t += delta
	# сторож: если машина перестала звать update (например, хозяин ушёл в кунг) — тишина, без зависших петель
	if _idle_t > 0.4 and ready_ok:
		silence()
	_bus_try -= delta
	if _bus_try <= 0.0:
		_bus_try = 1.0
		_ensure_bus()

func silence() -> void:
	for n in _loops:
		var p: AudioStreamPlayer = _loops[n]
		if p.playing:
			p.stop()
		_vol[n] = 0.0
	eng_state = 0
	_first = true

# --------------------------------------------------------------------------- служебные
static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Громкость петли: сглаживание (атака/спад), старт/стоп проигрывателя без щелчков, питч.
func _loop(name_s: String, target: float, pitch: float, delta: float, rate: float = 14.0) -> void:
	var p: AudioStreamPlayer = _loops.get(name_s)
	if p == null:
		return
	var v: float = _vol.get(name_s, 0.0)
	v = lerpf(v, target, 1.0 - exp(-rate * delta))
	_vol[name_s] = v
	if v < 0.003 and target < 0.003:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play(randf() * 0.9)
	p.volume_db = linear_to_db(v)
	p.pitch_scale = clampf(pitch, 0.03, 4.0)

func _shot(name_s: String, lin: float, pitch: float = 1.0) -> void:
	var s: AudioStream = _pack.get(name_s)
	if s == null or lin < 0.003 or _shots.is_empty():
		return
	var pick: AudioStreamPlayer = null
	for q in _shots:
		if not q.playing:
			pick = q
			break
	if pick == null:
		pick = _shots[0]       # все заняты: вытесняем самый давний (порядок пула — по запуску)
	_shots.erase(pick)
	_shots.append(pick)
	pick.stream = s
	pick.volume_db = linear_to_db(lin)
	pick.pitch_scale = pitch
	pick.play()

# --------------------------------------------------------------------------- главный цикл
## state — vehicle.gd (или словарь с теми же ключами). Вызывать каждый кадр.
func update(state, delta: float) -> void:
	if not ready_ok:
		return
	_idle_t = 0.0
	delta = clampf(delta, 0.0001, 0.1)
	var driving: bool = state.driving
	var fuel: float = state.fuel
	var wants := driving and fuel > 0.0
	var spd: float = absf(state.speed)
	var gas: float = clampf(state._in_gas, 0.0, 1.0)
	var brake: float = clampf(state._in_brake, 0.0, 1.0)
	var rpm_real: float = state.rpm
	var gear: int = state.gear
	var rev: bool = state.reverse

	# ---------- машина состояний двигателя
	if _first:
		_first = false
		eng_state = 2 if wants else 0
		rpm_s = rpm_real if wants else 0.0
		_prev_gear = gear
		_prev_rev = rev
		_prev_door = [float(state._door[0]), float(state._door[1])]
		_prev_vy = state.vy
		_prev_pv = state.pitch_v
		_prev_rv = state.roll_v
		_prev_brake = brake
	_t += delta
	if wants and (eng_state == 0 or eng_state == 3):
		eng_state = 1          # стартёр
		_t = 0.0
		rpm_s = 0.0
		_shot("starter", 0.85)
	elif not wants and (eng_state == 1 or eng_state == 2):
		eng_state = 3          # глохнет / выключили
		_t = 0.0
		if driving == false:
			_air(0.8)          # стояночный тормоз: сброс воздуха
	var run_k := 0.0           # общий множитель громкости двигателя
	var rpm_t := rpm_real
	match eng_state:
		1:
			# прокрутка: 90 → 220 об/мин с неровной компрессией, к концу первые вспышки и схватывание
			var cr := _t
			rpm_t = lerpf(90.0, 230.0, _ss(0.0, 1.2, cr))
			run_k = 0.55 * _ss(0.55, 1.25, cr)
			if cr > CRANK_T - 0.15:
				rpm_t = lerpf(230.0, 980.0, _ss(CRANK_T - 0.15, CRANK_T + 0.25, cr))
				run_k = lerpf(0.55, 1.0, _ss(CRANK_T - 0.15, CRANK_T + 0.15, cr))
			if cr >= CRANK_T + 0.25:
				eng_state = 2
				_t = 0.0
			rpm_s = lerpf(rpm_s, rpm_t, 1.0 - exp(-9.0 * delta))
		2:
			run_k = 1.0
			# после схватывания короткий заброс оборотов (регулятор ТНВД), затем обычное следование за rpm машины
			var over := 90.0 * exp(-_t * 3.0) if _t < 1.2 else 0.0
			rpm_t = rpm_real + over
			rpm_s = lerpf(rpm_s, rpm_t, 1.0 - exp(-7.0 * delta))
		3:
			# выбег: обороты падают, несколько последних вспышек неровные, затем тишина
			rpm_s = maxf(rpm_s - (rpm_s * 2.4 + 120.0) * delta, 0.0)
			run_k = _ss(60.0, 420.0, rpm_s)
			if rpm_s <= 60.0:
				eng_state = 0
				_t = 0.0
		_:
			run_k = 0.0
			rpm_s = 0.0

	_gas_s = lerpf(_gas_s, gas, 1.0 - exp(-(30.0 if gas > _gas_s else 6.0) * delta))   # нажатие — мгновенно, отпускание — плавно
	# ---------- двигатель: смешивание диапазонов оборотов × режим газа
	var r := clampf(rpm_s, 40.0, 2650.0)
	var idle_k := clampf((1500.0 - r) / 800.0, 0.0, 1.0)
	# сброс газа на ходу (двигатель крутят колёса) → «off»-петли; холостой — под газом, но тихий
	var coast := clampf((r - (RPM_IDLE + 90.0)) / 320.0, 0.0, 1.0) * (1.0 - _gas_s) if eng_state == 2 else 0.0
	var labor := 1.0 + (0.25 if bool(state.stuck) else 0.0)
	var load_vol := (0.72 + 0.28 * _gas_s) * labor
	var w_on := cos(coast * PI * 0.5)
	var w_off := sin(coast * PI * 0.5)
	# «плавание» оборотов (регулятор): живой, не механический холостой
	var wob := 1.0                     # без «плавания» питча: стабильный период зажигания — иначе слышно «троение»
	var lo := 0
	var tb := 0.0
	if r >= BANDS[BANDS.size() - 1]:
		lo = BANDS.size() - 2
		tb = 1.0
	elif r > BANDS[0]:
		while r >= BANDS[lo + 1]:
			lo += 1
		tb = log(r / BANDS[lo]) / log(BANDS[lo + 1] / BANDS[lo])
	var wl := cos(tb * PI * 0.5) if r > BANDS[0] else 1.0
	var wh := sin(tb * PI * 0.5) if r > BANDS[0] else 0.0
	for bi in BANDS.size():
		var bw := 0.0
		if bi == lo:
			bw = wl
		elif bi == lo + 1:
			bw = wh
		var b := int(BANDS[bi])
		var pitch: float = r / float(BANDS[bi]) * wob
		_loop("eng_%d_on" % b, bw * w_on * run_k * load_vol, pitch, delta, 22.0)
		_loop("eng_%d_off" % b, bw * w_off * run_k * 0.9, pitch, delta, 22.0)

	# ---------- трансмиссия: гул шестерён входного вала (∝ rpm) и гул/вой выходных (∝ скорости)
	var moving := _ss(0.15, 1.2, spd)
	_loop("gear_in", 0.015 * run_k * _ss(300.0, 1200.0, r) * (0.55 + 0.45 * _gas_s) * (0.4 + 0.6 * clampf(r / 2000.0, 0.0, 1.0)), r / 1500.0, delta, 8.0)
	# 1-я, пониженный ряд (3) и задний ход — низкий «гул» прямозубых шестерён; 2-я — высокий «вой». Опорная скорость — по передаточному числу.
	var g1 := 1.0 if (gear == 1 or gear == 3 or rev) else 0.0
	var g2 := 1.0 - g1
	var ref1 := 1.8 if rev else (1.5 if gear == 3 else 3.0)
	var drive_k := (0.45 + 0.55 * _gas_s) * (1.0 if rev else 0.9)
	_loop("whine1", g1 * moving * drive_k * (0.09 if rev else 0.06) * run_k, spd / ref1, delta, 7.0)
	_loop("whine2", g2 * moving * drive_k * 0.0 * run_k, spd / 6.0, delta, 7.0)

	# ---------- колёса: хруст снега, буксование
	var slip := 0.0
	for i in 6:
		slip = maxf(slip, float(state._slip[i]))
	var slipping := _ss(0.9, 1.6, slip) * _ss(0.15, 0.5, gas) * run_k
	var snow := 0.22 + 0.5 * clampf(state.snow_k, 0.0, 1.0)      # здесь snow_k — влажность/грязь поверхности
	var crunch := moving * clampf(spd / 3.0, 0.15, 1.0) * snow * 0.5
	_loop("crunch", crunch + slipping * 0.15, clampf(0.55 + spd / 8.0, 0.55, 1.6), delta, 6.0)
	_loop("slip", slipping * (0.44 if bool(state.stuck) else 0.34), 0.85 + 0.35 * clampf(rpm_s / 2400.0, 0.0, 1.0) + 0.12 * slipping, delta, 9.0)

	# ---------- кузов/кунг: шорох и скрип от скорости, ускорений и тряски; лёгкая вибрация на холостом
	var vy: float = state.vy
	var pv: float = state.pitch_v
	var rv: float = state.roll_v
	var rough_in := absf(vy) * 0.8 + absf(pv) * 2.0 + absf(rv) * 2.0 + absf(float(state._a_lat)) * 0.10 + absf(float(state._a_long)) * 0.08
	_rough = lerpf(_rough, rough_in, 1.0 - exp(-3.0 * delta))
	var body := moving * clampf(spd / 5.0, 0.2, 1.0) * (0.14 + 0.62 * clampf(_rough / 1.6, 0.0, 1.0)) * 0.55
	body += 0.05 * run_k * (1.0 - moving) * idle_k + 0.04 * run_k * moving
	_loop("body", body, 0.9 + 0.25 * clampf(spd / 6.0, 0.0, 1.0), delta, 4.0)

	# ---------- ветер в окнах (в кабине; сильнее при открытой двери)
	var door_open := maxf(float(state._door[0]), float(state._door[1]))
	var in_cab := driving
	var wind := 0.0
	if in_cab or spd > 0.5:
		wind = (0.04 + 0.5 * pow(clampf(spd / 9.0, 0.0, 1.0), 1.4)) * (1.0 + door_open * 1.2)
	_loop("wind", wind * 0.4, 0.9 + 0.25 * clampf(spd / 9.0, 0.0, 1.0), delta, 3.0)

	# ---------- тормоза: скрип колодок на малой скорости при торможении
	var brk := _ss(0.25, 0.7, brake) * _ss(0.4, 1.2, spd) * (1.0 - _ss(3.5, 7.0, spd)) * 0.05
	if not driving:
		brk = 0.0
	_loop("brake", brk, 0.78 + 0.45 * clampf(spd / 4.0, 0.0, 1.0), delta, 10.0)
	# пневмотормоз: «пш-ш» при отпускании тормоза у стоящей машины
	_cool_air -= delta
	if _prev_brake > 0.5 and brake < 0.1 and spd < 1.0 and driving:
		_air(0.55)
	_prev_brake = brake

	# ---------- разовые: передача, двери, удары подвески
	if driving and (gear != _prev_gear or rev != _prev_rev):
		_shot("shift", 0.7, 0.92 + randf() * 0.16)
		stats.shifts += 1
	_prev_gear = gear
	_prev_rev = rev
	for i in 2:
		var d: float = float(state._door[i])
		var pd: float = _prev_door[i]
		if pd < 0.03 and d >= 0.03:
			_shot("door_open", 0.55, 0.95 + randf() * 0.1)
			stats.doors += 1
		elif pd >= 0.04 and d < 0.04 and d < pd:
			_shot("door_slam", 0.8 if driving else 1.0, 0.92 + randf() * 0.14)
			stats.doors += 1
		_prev_door[i] = d
	_cool_thump -= delta
	var acc := (absf(vy - _prev_vy) + 1.2 * absf(pv - _prev_pv) + 1.2 * absf(rv - _prev_rv)) / delta
	_prev_vy = vy
	_prev_pv = pv
	_prev_rv = rv
	if driving and spd > 0.6:
		last_thump = maxf(last_thump, acc)
		if acc > 6.5 and _cool_thump <= 0.0:
			var k := clampf((acc - 6.5) / 26.0, 0.0, 1.0)
			_shot("thump%d" % (randi() % 4), 0.35 + 0.65 * k, 0.9 + randf() * 0.2 - 0.12 * k)
			_cool_thump = 0.22
			stats.thumps += 1

	# ---------- шина: срез ФНЧ — кабина глухая, при открытой двери/снаружи — яркий звук
	var cut := CUT_OPEN
	if driving:
		cut = lerpf(CUT_CAB, CUT_OPEN * 0.6, clampf(door_open, 0.0, 1.0))
	cab_cut = lerpf(cab_cut, cut, 1.0 - exp(-5.0 * delta))
	if _lpf != null:
		_lpf.cutoff_hz = cab_cut

func _air(lin: float) -> void:
	if _cool_air > 0.0:
		return
	_cool_air = 1.5
	_shot("air", lin)
	stats.air += 1
