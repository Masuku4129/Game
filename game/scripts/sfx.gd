extends Node
## Звуки из записей (Oculus Audio Pack 01, CC BY 4.0, см. sounds/CREDITS.txt):
## дневной лес, ночной лес, ветер, дождь, река (3D у ближайшей воды), плеск при плавании,
## шаги по траве, земле и снегу, птицы, шорох кустов. Волчий вой синтезируется,
## как и шорох листвы на ветру, стук дождя по листьям и капель с крон после дождя.
## Шины: Master → SFX (разовые, звери, шаги через «Steps») и Ambient (фон мира); на обеих —
## фильтр «приглушения» (изба, под водой), на SFX — бюджетная реверберация в густом лесу.
## Голоса: пул 3D (14) и 2D (8) с приоритетами и вытеснением, без роста числа узлов.
## Редкие и тяжёлые звуки (сверчки, сова, лягушки, огонь, голоса и шаги зверей, шаги по доскам,
## льду, камню, листве, воде) синтезируются лениво — см. sfx_synth.gd.

var main: Node3D
var rng := RandomNumberGenerator.new()
var loops := {}
var steps := {}
var birds: Array = []
var bushes: Array = []
var land_s: AudioStream
var howl: AudioStreamWAV
var river3d: AudioStreamPlayer3D
var _one: Array = []      # пул 3D-голосов
var _two: Array = []      # пул 2D-голосов
var _prio := {}           # плеер → [приоритет, момент старта]
var _lazy := {}
var fire3d: AudioStreamPlayer3D
const SYN = preload("res://scripts/sfx_synth.gd")
const N3D := 14
const N2D := 8
## Приоритеты (выше — важнее): тяжёлые события не вытесняются мелочью.
const PRIO := {"thunder_near": 4, "thunder_far": 3, "crack": 3, "thud": 3, "icecrack": 3, "splash": 2, "chop": 2, "thunk": 2, "slap": 2,
	"whoosh": 2, "pole": 2, "squelch": 1, "gnaw": 1, "cut": 1}
var muffle := 0.0         # 0 — чисто, 1 — глухо (изба, под водой): сглаженная цель
var _muffle_goal := 0.0
var _muffle_cut := 20500.0
var _verb_on := false
var _ambient_scale := 1.0
var _an_t := 0.0
var _an_state := {}       # id зверя → [состояние, след. голос, накоплено пути, x, z]
var _owl_t := 20.0
var _frog_t := 3.0
var _scan_t := 0.0
var _river_best := Vector3.INF
var _fire_t := 0.0
var _in_cabin := false
var _under_water := false
var stats := {"drop": 0, "steal": 0, "play": 0}
## Синтезированные звуки бобров и падающих деревьев.
var synth := {}
var _bird_t := 4.0
var _howl_t := 60.0
var _bush_t := 0.0
var _drip_t := 1.0
var _bog_t := 2.0
var drip_s: Array = []

func _ogg(n: String, loop: bool = false) -> AudioStream:
	var s: AudioStreamOggVorbis = load("res://sounds/%s.ogg" % n)
	s = s.duplicate()
	s.loop = loop
	return s

func _ready() -> void:
	rng.seed = 99
	_make_buses()  # core: шина шагов
	for n in ["forest", "night", "rain", "swim"]:
		loops[n] = _player(_ogg(n, true))
	loops["wind"] = _player(_wind())   # синтез: стационарный шум без «прилива»; порывы — огибающая громкости (_wind_step)
	river3d = AudioStreamPlayer3D.new()
	river3d.stream = _ogg("river", true)
	river3d.unit_size = 10.0
	river3d.max_distance = 60.0
	river3d.volume_db = -60.0
	river3d.bus = &"Ambient"
	add_child(river3d)
	river3d.play()
	for k in ["grasswalk", "grassrun", "dirtwalk", "snowwalk", "snowrun"]:
		var arr: Array = []
		for i in 5:
			arr.append(_ogg("step_%s%d" % [k, i + 1]))
		steps[k] = arr
	for i in 3:
		birds.append(_ogg("bird%d" % (i + 1)))
	for i in 2:
		bushes.append(_ogg("bush%d" % (i + 1)))
	land_s = _ogg("land")
	# дождь по листве и шорох крон — синтез, бесшовные петли
	loops["patter"] = _player(_patter())
	loops["rustle"] = _player(_rustle())
	for i in 3:
		drip_s.append(_drip(i))
	howl = _howl()
	synth = {"crack": _crack(), "thud": _thud(), "slap": _slap(), "gnaw": _gnaw(), "splash": _splash()}
	# --- tools: удар топора, нож по коре/прутьям, свист копья, копьё вонзилось
	synth["chop"] = _knock(0.22, 190.0, 0.5, 21)
	synth["thunk"] = _knock(0.3, 120.0, 0.25, 22)
	synth["cut"] = _scrape()
	synth["whoosh"] = _whoosh()
	synth["icecrack"] = _icecrack()
	synth["squelch"] = _squelch()
	synth["pole"] = _pole()
	for i in 3:
		synth["bubble%d" % i] = _bubble(60 + i)
	for i in N3D:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 10.0
		p.max_distance = 140.0
		p.bus = &"SFX"
		add_child(p)
		_one.append(p)
		_prio[p] = [0, 0.0]
	for i in N2D:
		var q := AudioStreamPlayer.new()
		q.bus = &"SFX"
		add_child(q)
		_two.append(q)
		_prio[q] = [0, 0.0]
	apply_volumes()

func _player(s: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = -80.0
	p.bus = &"Ambient"
	add_child(p)
	p.play()
	return p

## Вой: синус с плавным подъёмом высоты, обертонами и вибрато.
func _howl() -> AudioStreamWAV:
	var rate := 22050
	var n := int(3.4 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var ph := 0.0
	for i in n:
		var t := float(i) / n
		var f := 330.0 + sin(PI * minf(t * 1.5, 1.0)) * 240.0 - t * 90.0 + sin(t * 75.0) * 7.0
		ph += TAU * f / rate
		var env := smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.65, 1.0, t))
		var v := (sin(ph) * 0.65 + sin(ph * 2.0) * 0.22 + sin(ph * 3.0) * 0.08) * env * 0.45
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = b
	return w

func _wav(b: PackedByteArray, rate: int) -> AudioStreamWAV:
	# плавные края 5 мс: без щелчка на старте и обрыве
	var cnt := b.size() / 2
	var fade := mini(int(rate * 0.005), cnt / 4)
	for i in fade:
		var k := float(i) / fade
		b.encode_s16(i * 2, int(b.decode_s16(i * 2) * k))
		var j := (cnt - 1 - i) * 2
		b.encode_s16(j, int(b.decode_s16(j) * k))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = b
	return w

## Треск ломающегося ствола: редкие щелчки учащаются, скрип волокон, в конце — громкий излом.
func _crack() -> AudioStreamWAV:
	var rate := 22050
	var n := int(1.9 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var click := 0.0
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / n
		# щелчки: вероятность растёт к концу
		if r.randf() < 0.0008 + t * t * 0.006:
			click = r.randf_range(0.4, 1.0)
		var snap := 0.0
		if t > 0.78 and t < 0.86:
			snap = (1.0 - (t - 0.78) / 0.08) * r.randf_range(-1.0, 1.0)
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.35
		var c := click * nz
		click *= 0.93
		# скрип: низкий пилообразный тон с дрожью
		ph += TAU * (70.0 + sin(t * 40.0) * 12.0 + r.randf() * 8.0) / rate
		var creak := (fmod(ph, TAU) / TAU - 0.5) * smoothstep(0.1, 0.5, t) * (1.0 - smoothstep(0.75, 0.8, t)) * 0.25
		var v := c * 0.8 + creak * (0.5 + 0.5 * absf(lp)) + snap * 0.9 + lp * 0.05 * (1.0 - t)
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(b, rate)

## Удар ствола о землю: глухой низкий удар и шорох кроны.
func _thud() -> AudioStreamWAV:
	var rate := 22050
	var n := int(1.4 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 6
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.04
		lp2 += (nz - lp2) * 0.5
		var boom := (sin(TAU * 48.0 * t) * 0.6 + lp * 3.0) * exp(-t * 6.0)
		var rustle := (nz - lp2) * 0.25 * exp(-t * 2.5) * smoothstep(0.0, 0.05, t)
		b.encode_s16(i * 2, int(clampf(boom + rustle, -1.0, 1.0) * 30000.0))
	return _wav(b, rate)

## Шлепок хвостом по воде.
func _slap() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.6 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 7
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.2
		var v := nz * exp(-t * 60.0) * 0.9 + lp * exp(-t * 7.0) * 0.8 + sin(TAU * 110.0 * t) * exp(-t * 30.0) * 0.4
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(b, rate)

## Всплеск: рыба выпрыгнула или медведь ударил лапой по воде — шипящий шлепок с капелью.
func _splash() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.5 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.35
		hp = nz - lp
		var drip := sin(TAU * (900.0 + 600.0 * exp(-t * 20.0)) * t) * exp(-t * 25.0) * 0.25
		var v := lp * exp(-t * 14.0) * 0.9 + hp * exp(-t * 9.0) * 0.35 + drip
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Лёд трещит: быстрый звенящий «пинг» вниз по тону и россыпь сухих щелчков.
func _icecrack() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.9 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 31
	var ph := 0.0
	var click := 0.0
	for i in n:
		var t := float(i) / rate
		var f := 220.0 + 2600.0 * exp(-t * 9.0)
		ph += TAU * f / rate
		if r.randf() < 0.004 * exp(-t * 3.0):
			click = r.randf_range(0.5, 1.0)
		click *= 0.93
		var v := sin(ph) * exp(-t * 6.5) * 0.45 + sin(ph * 1.51) * exp(-t * 9.0) * 0.2 + click * r.randf_range(-1.0, 1.0) * 0.6
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Пузырь газа в топи: короткое «блуп» с поднимающимся тоном.
func _bubble(seed_v: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.28 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var ph := 0.0
	var f0 := r.randf_range(160.0, 320.0)
	for i in n:
		var t := float(i) / rate
		ph += TAU * (f0 + 900.0 * t) / rate
		var v := sin(ph) * exp(-t * 17.0) * 0.55 + r.randf_range(-1.0, 1.0) * exp(-t * 60.0) * 0.12
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 24000.0))
	return _wav(b, rate)

## Чавканье торфа под ногой: низкий шум с проседанием.
func _squelch() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.45 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 77
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * (0.08 + 0.1 * exp(-t * 6.0))
		var v := lp * (sin(t * TAU * 11.0) * 0.5 + 0.7) * exp(-t * 6.0) * 1.8 + sin(TAU * (90.0 - 40.0 * t) * t) * exp(-t * 10.0) * 0.3
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Шест о дно и плеск воды о брёвна плота.
func _pole() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.6 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 52
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.2
		var thump := sin(TAU * 130.0 * t) * exp(-t * 22.0) * 0.6
		var wash := lp * (smoothstep(0.05, 0.2, t)) * exp(-t * 5.0) * 0.5
		b.encode_s16(i * 2, int(clampf(thump + wash, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Грызёт: короткие сухие поскрёбывания.
func _gnaw() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.7 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 8
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.6
		var burst := maxf(0.0, sin(t * TAU * 9.0)) * (0.6 + 0.4 * sin(t * 170.0))
		var v := (nz - lp) * burst * 0.5
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(b, rate)

# --- tools ---
## Удар по дереву: щелчок, глухой тон и короткий отзвук волокон.
func _knock(len_s: float, tone: float, click: float, seed_v: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(len_s * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.25
		var v := nz * exp(-t * 90.0) * click + sin(TAU * tone * t) * exp(-t * 28.0) * 0.6 + sin(TAU * tone * 2.7 * t) * exp(-t * 45.0) * 0.25 + lp * exp(-t * 18.0) * 0.5
		b.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 28000.0))
	return _wav(b, rate)

## Нож по коре и прутьям: два-три сухих скребка.
func _scrape() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.5 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 23
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.5
		var env := maxf(0.0, sin(t * TAU * 5.0)) * exp(-t * 3.0)
		b.encode_s16(i * 2, int(clampf((nz - lp) * env * 0.7, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Свист летящего копья: полосовой шум с нарастанием и спадом.
func _whoosh() -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.45 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 24
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / n
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.3
		lp2 += (lp - lp2) * 0.3
		var env := sin(PI * t) * sin(PI * t)
		b.encode_s16(i * 2, int(clampf((lp - lp2) * env * 1.6, -1.0, 1.0) * 26000.0))
	return _wav(b, rate)

## Бесшовная петля: хвост плавно накладывается на начало.
func _loop_wav(v: PackedFloat32Array, rate: int, gain: float) -> AudioStreamWAV:
	var n := v.size()
	var xf := int(rate * 0.25)
	var m := n - xf
	var b := PackedByteArray()
	b.resize(m * 2)
	for i in m:
		var x := v[i]
		if i < xf:
			var t := float(i) / xf
			x = v[i] * t + v[m + i] * (1.0 - t)
		b.encode_s16(i * 2, int(clampf(x * gain, -1.0, 1.0) * 30000.0))
	var w := _wav(b, rate)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = m
	return w

## Дождь по листьям: частые мелкие щелчки капель разной высоты поверх мягкого шипения.
func _patter() -> AudioStreamWAV:
	var rate := 22050
	var n := int(2.75 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var lp := 0.0
	var hp := 0.0
	var prev := 0.0
	var drops: Array = []
	for i in n:
		if r.randf() < 0.01:
			# капля: короткий затухающий тон 1,5–5 кГц с шумовой атакой
			drops.append([r.randf_range(1500.0, 5000.0), r.randf_range(0.15, 0.6), 0.0])
		var x := 0.0
		var k := 0
		while k < drops.size():
			var d: Array = drops[k]
			var t: float = d[2]
			x += sin(TAU * float(d[0]) * t) * float(d[1]) * exp(-t * 180.0)
			d[2] = t + 1.0 / rate
			if t > 0.02:
				drops.remove_at(k)
			else:
				k += 1
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.5
		hp = lp - prev
		prev = lp
		v[i] = x * 0.5 + hp * 0.25
	return _loop_wav(v, rate, 0.9)

## Ветер: стационарный шум (без амплитудной модуляции — она слышалась «приливом»), тембр чуть плывёт.
## Огибающую (порывы, тишина между ними) задаёт _wind_step. Равномощное сшивание петли, нормировка по скользящему RMS.
func _wind() -> AudioStreamWAV:
	var rate := 16000
	var xf := int(rate * 0.5)
	var m := int(5.0 * rate)
	var n := m + xf
	var r := RandomNumberGenerator.new()
	r.seed = 77
	var v := PackedFloat32Array()
	v.resize(n)
	var a := 0.0
	var b := 0.0
	var c := 0.0
	var ms := 0.01
	for i in n:
		var t := float(i) / rate
		var k := 0.05 + 0.02 * sin(t * 1.7 + 0.6) + 0.015 * sin(t * 2.9 + 2.0)   # граница тембра ≈ 100–200 Гц
		var nz := r.randf_range(-1.0, 1.0)
		a += (nz - a) * k
		b += (a - b) * k
		c += (b - c) * 0.35   # убирает «шипение», оставляет гул
		var x := b * 0.8 + (a - b) * 0.5 + c * 0.0
		ms += (x * x - ms) * 0.0004
		v[i] = x / sqrt(ms + 1e-6) * 0.22
	var bytes := PackedByteArray()
	bytes.resize(m * 2)
	for i in m:
		var x := v[i]
		if i < xf:
			var q := float(i) / xf
			x = v[i] * sqrt(q) + v[m + i] * sqrt(1.0 - q)
		bytes.encode_s16(i * 2, int(clampf(x, -1.0, 1.0) * 30000.0))
	var w := _wav(bytes, rate)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = m
	return w

# --- порывы ветра: фаза 0 пауза, 1 нарастание, 2 удержание, 3 спад; все длительности случайные (периода нет) ---
var _wrng := RandomNumberGenerator.new()
var _wg_phase := 0
var _wg_t := 4.0
var _wg_dur := 0.0
var _wg_amp := 0.0
var _wg_hold := 0.0
var _wg_down := 0.0
var _wg_cur := 0.0     # текущая форма порыва 0..1
var _wind_ridge := 0.0
var _wind_ridge_t := 0.0

## Шаг огибающей порывов. Чем сильнее ветер, тем короче паузы; в штиль паузы длинные, а уровень (wind_level) ≈ 0.
func _wind_step(dt: float, wind: float) -> void:
	var w01 := clampf((wind - 0.2) / 1.0, 0.0, 1.0)
	_wg_t -= dt
	match _wg_phase:
		0:
			_wg_cur = maxf(0.0, _wg_cur - dt * 0.6)
			if _wg_t <= 0.0:
				_wg_phase = 1
				_wg_amp = _wrng.randf_range(0.55, 1.0)
				_wg_dur = _wrng.randf_range(0.7, 2.2)
				_wg_hold = _wrng.randf_range(0.2, 2.2) * (0.6 + w01)
				_wg_down = _wrng.randf_range(1.5, 4.5)
				_wg_t = _wg_dur
		1:
			_wg_cur = _wg_amp * smoothstep(0.0, 1.0, 1.0 - _wg_t / _wg_dur)
			if _wg_t <= 0.0:
				_wg_phase = 2
				_wg_t = _wg_hold
		2:
			if _wg_t <= 0.0:
				_wg_phase = 3
				_wg_t = _wg_down
		3:
			_wg_cur = _wg_amp * smoothstep(0.0, 1.0, _wg_t / _wg_down)
			if _wg_t <= 0.0:
				_wg_phase = 0
				_wg_cur = 0.0
				_wg_t = _wrng.randf_range(2.5, 9.0) * (1.6 - w01)

## Громкость ветра: тихая «подложка» только при сильном ветре и порывы; в штиль ≈ 0.
static func wind_level(wind: float, gust: float, expo: float) -> float:
	var bed := 0.02 * smoothstep(0.15, 0.8, wind) + 0.10 * smoothstep(1.2, 2.2, wind)
	var ga := 0.34 * smoothstep(0.25, 1.1, wind)
	return (bed + gust * ga) * expo

## Укрытие: лес и изба глушат, открытое место и гребень (выше окрестностей) громче.
func _wind_expo(fk: float, ins: float) -> float:
	return (1.0 - 0.6 * fk) * (1.0 + 0.4 * _wind_ridge) * (1.0 - ins * 0.7)

## Гребень: высота героя над средней высотой точек в 25 м — раз в секунду, 4 выборки.
func _wind_scan(hp: Vector3, delta: float) -> void:
	_wind_ridge_t -= delta
	if _wind_ridge_t > 0.0:
		return
	_wind_ridge_t = 1.0
	var acc := 0.0
	for k in 4:
		var a := TAU * k / 4.0
		acc += main.height(hp.x + cos(a) * 25.0, hp.z + sin(a) * 25.0)
	_wind_ridge = clampf((hp.y - acc * 0.25) / 6.0, 0.0, 1.0)

## Шорох листвы: полосовой шум с медленными порывами.
func _rustle() -> AudioStreamWAV:
	var rate := 22050
	var n := int(4.25 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = 12
	var a := 0.0
	var b := 0.0
	var env := 0.5
	var target := 0.5
	for i in n:
		if i % 2205 == 0:
			target = r.randf_range(0.2, 1.0)
		env += (target - env) * 0.0006
		var nz := r.randf_range(-1.0, 1.0)
		a += (nz - a) * 0.45
		b += (a - b) * 0.12
		# мелкие «трески» листьев
		var crk := (r.randf_range(-1.0, 1.0) if r.randf() < 0.004 else 0.0) * env
		v[i] = (a - b) * env * 0.9 + crk * 0.5
	return _loop_wav(v, rate, 1.0)

## Капля с кроны: короткий «плик» с падающей высотой.
func _drip(seed_v: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(0.12 * rate)
	var b := PackedByteArray()
	b.resize(n * 2)
	var f0 := 1400.0 + seed_v * 380.0
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		ph += TAU * f0 * (1.0 + exp(-t * 60.0) * 0.8) / rate
		var x := sin(ph) * exp(-t * 45.0) * 0.6
		b.encode_s16(i * 2, int(clampf(x, -1.0, 1.0) * 30000.0))
	return _wav(b, rate)

## Ленивый синтезированный звук по имени (sfx_synth.gd), с кэшем.
func get_s(n: String) -> AudioStream:
	if synth.has(n):
		return synth[n]
	_mx.lock()
	var have: bool = _lazy.has(n)
	_mx.unlock()
	if not have:
		var st: AudioStream = SYN.build(n)
		_mx.lock()
		_lazy[n] = st
		_mx.unlock()
	_mx.lock()
	var r: AudioStream = _lazy[n]
	_mx.unlock()
	return r

var _mx := Mutex.new()
var _pre_th: Thread
const PREWARM := ["thunder_near", "thunder_far", "crickets", "owl", "frog0", "frog1", "frog2", "fire", "roofrain", "gulp", "crunch", "pickup",
	"st_wood0", "st_wood1", "st_wood2", "st_ice0", "st_ice1", "st_stone0", "st_stone1", "st_leaf0", "st_leaf1", "st_water0", "st_water1",
	"an_hoof0", "an_hoof1", "an_paw0", "an_paw1", "an_heavy0", "an_heavy1", "an_light",
	"v_wolf", "v_bear", "v_tiger", "v_boar", "v_bark", "v_call", "v_fox", "v_lynx", "v_chirp", "b_breath", "b_flap"]

## Фоновая синтезация звуков заранее: иначе первый гром или падение дерева синтезируются в кадре и дают фриз.
func prewarm_async() -> void:
	if _pre_th != null:
		return
	_pre_th = Thread.new()
	_pre_th.start(func() -> void:
		for n in PREWARM:
			_mx.lock()
			var have: bool = _lazy.has(n) or synth.has(n)
			_mx.unlock()
			if have:
				continue
			var st: AudioStream = SYN.build(n)
			if st != null:
				_mx.lock()
				_lazy[n] = st
				_mx.unlock()
	)

func _exit_tree() -> void:
	if _pre_th != null and _pre_th.is_started():
		_pre_th.wait_to_finish()

## Звук в точке мира (бобры, деревья, звери, действия).
func play_at(name_s: String, p: Vector3, db: float, pitch: float = 1.0) -> void:
	var s: AudioStream = get_s(name_s)
	if s != null:
		_play3d(s, p, db, pitch, int(PRIO.get(name_s, 1)))

## Взять голос из пула: свободный, иначе вытеснить самый тихий-старый с приоритетом не выше.
func _take(pool: Array, prio: int) -> Node:
	var best: Node = null
	var bs := 1e18
	var now := Time.get_ticks_msec() * 0.001
	for pl: Node in pool:
		if not pl.playing:
			return pl
		var e: Array = _prio[pl]
		if int(e[0]) > prio:
			continue
		var sc := float(e[0]) * 1000.0 + (now - float(e[1])) * -1.0 + float(pl.volume_db) * 0.01
		if sc < bs:
			bs = sc
			best = pl
	if best != null:
		stats["steal"] += 1
	return best

func _play3d(s: AudioStream, p: Vector3, db: float, pitch: float = 1.0, prio: int = 1) -> void:
	if s == null:
		return
	var far_d := 260.0 if (s == howl or prio >= 3) else 140.0
	if main != null and main.hero != null and (p - main.hero.position).length() > far_d + 20.0:
		stats["drop"] += 1
		return
	# вой не накладывается сам на себя; повтор того же звука в тот же миг и место — одно
	var now := Time.get_ticks_msec() * 0.001
	for pl: AudioStreamPlayer3D in _one:
		if pl.playing and pl.stream == s:
			if s == howl or (now - float(_prio[pl][1]) < 0.06 and pl.global_position.distance_to(p) < 1.5):
				stats["drop"] += 1
				return
	var v: AudioStreamPlayer3D = _take(_one, prio)
	if v == null:
		stats["drop"] += 1
		return
	v.stream = s
	v.global_position = p
	v.max_distance = far_d
	v.volume_db = db + SFX_DB  # core: общий баланс
	v.pitch_scale = pitch
	_prio[v] = [prio, now]
	v.play()
	stats["play"] += 1

func _play(s: AudioStream, db: float, pitch: float, bus: StringName = &"SFX", prio: int = 1) -> void:
	var v: AudioStreamPlayer = _take(_two, prio)
	if v == null:
		stats["drop"] += 1
		return
	v.stream = s
	v.volume_db = db + SFX_DB  # core: общий баланс
	v.pitch_scale = pitch
	v.bus = bus if AudioServer.get_bus_index(bus) >= 0 else &"Master"
	_prio[v] = [prio, Time.get_ticks_msec() * 0.001]
	v.play()
	stats["play"] += 1

## Шаг героя (зовётся из походки). Вплавь шагов нет — только плеск гребка.
## --- core: шаги тише и мягче: своя шина «Steps» с фильтром высоких (глухой мягкий шаг),
## звук — через шаг при ходьбе, без повтора одного и того же сэмпла; поверхность: снег,
## тропа/земля, грязь (ниже тон), дощатый пол избы (выше и суше), трава ---
var _step_n := 0
var _step_last := -1
## Поверхность под ногами героя: "wood" (изба, плот, мостки), "ice", "snow", "mud", "leaf", "dirt", "grass", "stone", "water".
func surface_at(hp: Vector3) -> String:
	var w = main.weather
	var hero = main.hero
	var cab: Variant = main.camp.cabin_ctl if main.get("camp") != null else null
	if (cab != null and bool(cab.inside)) or hero.on_raft:
		return "wood"
	if float(hero.depth) > 0.12 and not hero.on_ice:
		return "water"
	if hero.on_ice:
		return "ice"
	if main.feet != null and float(main.feet.snow_depth(hp.x, hp.z)) > 0.05 or float(w.snow) > 0.4:
		return "snow"
	if main.feet != null and float(main.feet.mud_depth(hp.x, hp.z)) > 0.05:
		return "mud"
	var fd: float = main.forest_density(hp.x, hp.z)
	if float(w.leaf_drop) > 0.25 and fd > 0.35 and float(w.temp) > 0.0:
		return "leaf"
	if (main.feet != null and float(main.feet.path_k) > 0.4) or fd > 0.55 or main.height(hp.x, hp.z) < main.WATER_Y + 0.8:
		return "dirt"
	if hp.y > main.height(hp.x, hp.z) + 0.3 or main.height(hp.x, hp.z) > 18.0 and fd < 0.2:
		return "stone"
	return "grass"

func step(swimming: bool, strength: float) -> void:
	if swimming:
		return
	var run := strength > 1.2
	_step_n += 1
	if not run and _step_n % 2 == 1:
		return
	var hp: Vector3 = main.hero.position
	if float(main.hero.swamp_depth) > 0.3 and not main.hero.on_raft:
		_play(synth["squelch"], -13.0 + float(main.hero.swamp_depth) * 3.0, rng.randf_range(0.85, 1.15))
		return
	var kind := surface_at(hp)
	var pitch := 1.0
	var db := STEP_DB
	var smp: AudioStream = null
	match kind:
		"wood":
			smp = get_s("st_wood%d" % (rng.randi() % 3))
			db += 14.0
		"ice":
			smp = get_s("st_ice%d" % (rng.randi() % 2))
			db += 12.0
		"stone":
			smp = get_s("st_stone%d" % (rng.randi() % 2))
			db += 13.0
		"water":
			smp = get_s("st_water%d" % (rng.randi() % 2))
			db += 15.0
		"leaf":
			smp = get_s("st_leaf%d" % (rng.randi() % 2))
			db += 9.0
		"snow":
			db -= 1.0
		"mud":
			kind = "dirt"
			pitch = 0.8
	if main.hero.on_skis():   # лыжи: шорох и скрип доски, ниже тоном
		pitch *= 0.7
		db += 2.0
	if smp == null:
		var key := kind + ("run" if run and kind != "dirt" else "walk")
		var arr: Array = steps[key]
		var i := rng.randi() % arr.size()
		if i == _step_last:
			i = (i + 1) % arr.size()
		_step_last = i
		smp = arr[i]
	_play(smp, db + (3.0 if run else 0.0) + rng.randf_range(-1.5, 0.5), pitch * rng.randf_range(0.92, 1.06), &"Steps", 0)

const STEP_DB := -21.0   # было −8 дБ
const SFX_DB := -4.0     # общий сдвиг разовых звуков (баланс с фоном)

## Шины: SFX и Ambient (оба — фильтр приглушения), Steps (мягче) внутри SFX. Реверберация — на SFX.
func _add_bus(n: StringName, send: StringName) -> int:
	var i := AudioServer.get_bus_index(n)
	if i >= 0:
		return i
	AudioServer.add_bus()
	i = AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, n)
	AudioServer.set_bus_send(i, send)
	return i

func _make_buses() -> void:
	if AudioServer.get_bus_index(&"Ambient") >= 0:
		return
	var m := 0
	# ограничитель на мастере: суммарный пик не клиппует
	var lim := AudioEffectLimiter.new()
	lim.ceiling_db = -1.0
	lim.threshold_db = -6.0
	AudioServer.add_bus_effect(m, lim)
	var sfx_i := _add_bus(&"SFX", &"Master")
	var amb_i := _add_bus(&"Ambient", &"Master")
	for bi in [sfx_i, amb_i]:
		var f := AudioEffectLowPassFilter.new()
		f.cutoff_hz = 20500.0
		AudioServer.add_bus_effect(bi, f, 0)
	var rv := AudioEffectReverb.new()
	rv.room_size = 0.4
	rv.damping = 0.7
	rv.wet = 0.1
	rv.dry = 1.0
	AudioServer.add_bus_effect(sfx_i, rv, 1)
	AudioServer.set_bus_effect_enabled(sfx_i, 1, false)
	var st := _add_bus(&"Steps", &"SFX")
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 2200.0
	lp.resonance = 0.4
	AudioServer.add_bus_effect(st, lp)

## Громкость шин из настроек (0..1): эффекты и фон мира.
func apply_volumes() -> void:
	var st: Variant = main.get("settings") if main != null else null
	var sv := 1.0
	var av := 1.0
	if st != null:
		sv = float(st.get("sfx_volume"))
		av = float(st.get("amb_volume"))
	set_bus_linear(&"SFX", sv)
	set_bus_linear(&"Ambient", av)

func set_bus_linear(n: StringName, v: float) -> void:
	var i := AudioServer.get_bus_index(n)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))

# --- /core ---

func landed(impact: float) -> void:
	_play(land_s, linear_to_db(clampf(impact / 6.0, 0.2, 1.0)) - 4.0, rng.randf_range(0.9, 1.05))

func _vol(name_s: String, lin_v: float, delta: float, k: float = 1.2) -> void:
	if not loops.has(name_s):
		if lin_v < 0.02:
			return
		loops[name_s] = _player(get_s(name_s))   # ленивый запуск: синтез только когда нужен
	var p: AudioStreamPlayer = loops[name_s]
	var target := linear_to_db(maxf(lin_v, 0.0001))
	p.volume_db = lerpf(p.volume_db, target, minf(1.0, delta * k))

const AN_HOOF := ["roe", "muskdeer", "deer", "boar"]
const AN_HEAVY := ["bear", "moose", "tiger"]
const AN_PAW := ["wolf", "fox", "lynx", "wolverine"]
## Голос по виду для тревожных состояний: [при нападении/погоне, при бегстве/настороженности].
const AN_VOICE := {"wolf": ["v_wolf", ""], "bear": ["v_bear", ""], "tiger": ["v_tiger", ""], "boar": ["v_boar", "v_boar"], "lynx": ["v_lynx", ""],
	"wolverine": ["v_lynx", ""], "roe": ["", "v_bark"], "muskdeer": ["", "v_bark"], "deer": ["v_call", "v_call"], "moose": ["v_call", ""],
	"fox": ["", "v_fox"], "squirrel": ["", "v_chirp"], "capercaillie": ["", "b_flap"]}
const AN_ATTACK := ["charge", "chase", "stalk"]
const AN_ALARM := ["flee", "retreat", "watch", "to_tree", "tree"]

## Звуки зверей рядом: шаги по ходу движения (копыта/лапы/тяжёлый), голос при смене состояния,
## дыхание в погоне, редкие голоса в покое. Не больше 5 ближайших, 4 раза в секунду.
func _animals_tick(hp: Vector3, day: float, snow: float) -> void:
	var an = main.get("animals")
	if an == null:
		return
	var near: Array = []
	for a in an.list:
		if not is_instance_valid(a) or bool(a.dead) or bool(a.far):
			continue
		var dx: float = a.position.x - hp.x
		var dz: float = a.position.z - hp.z
		var d2 := dx * dx + dz * dz
		if d2 < 1600.0:
			near.append([d2, a])
	near.sort_custom(func(x, y): return x[0] < y[0])
	var live := {}
	var idle_ok := rng.randf() < 0.03
	for i in mini(near.size(), 5):
		var a: Node3D = near[i][1]
		var id := a.get_instance_id()
		live[id] = true
		var st: Array = _an_state.get(id, [])
		var k: String = a.kind
		var sname := String(a.state)
		if st.is_empty():
			_an_state[id] = [sname, 0.0, 0.0, a.position.x, a.position.z]
			continue
		var moved := Vector2(a.position.x - float(st[3]), a.position.z - float(st[4])).length()
		st[3] = a.position.x
		st[4] = a.position.z
		st[1] = float(st[1]) - 0.25
		if moved < 4.0:
			st[2] = float(st[2]) + moved
		var L: float = float(a.parts.get("L", 1.0)) if a.get("parts") != null else 1.0
		var stride := clampf(L * 0.55, 0.35, 1.5)
		var pos: Vector3 = a.position
		if float(st[2]) >= stride and a.position.y > main.WATER_Y - 0.05:
			st[2] = fmod(float(st[2]), stride)
			var nm := "an_light"
			var db := -16.0
			if k in AN_HOOF:
				nm = "an_hoof%d" % (rng.randi() % 2)
				db = -8.0
			elif k in AN_HEAVY:
				nm = "an_heavy%d" % (rng.randi() % 2)
				db = -4.0
			elif k in AN_PAW:
				nm = "an_paw%d" % (rng.randi() % 2)
				db = -12.0
			var pk := 1.0
			if snow > 0.4:
				db -= 4.0
				pk = 0.85
			play_at(nm, pos, db + 6.0, pk * rng.randf_range(0.9, 1.1))
		# голос при смене состояния
		if sname != String(st[0]):
			st[0] = sname
			if float(st[1]) <= 0.0 and AN_VOICE.has(k):
				var v: String = AN_VOICE[k][0 if sname in AN_ATTACK else 1]
				if (sname in AN_ATTACK or sname in AN_ALARM) and v != "":
					play_at(v, pos + Vector3(0, 0.8, 0), 4.0, rng.randf_range(0.92, 1.08))
					st[1] = rng.randf_range(6.0, 12.0)
		# дыхание зверя, который гонится или удирает рядом
		if (sname in AN_ATTACK or sname == "flee") and near[i][0] < 144.0 and not (k in ["hare", "squirrel", "capercaillie", "fox"]) and rng.randf() < 0.3:
			play_at("b_breath", pos + Vector3(0, 0.7, 0), -10.0, rng.randf_range(0.8, 1.1))
		elif idle_ok and i == 0 and AN_VOICE.has(k) and sname in ["graze", "wander", "feed", "rest"] and float(st[1]) <= 0.0:
			var iv := ""
			if k == "fox" and day < 0.6:
				iv = "v_fox"
			elif k == "squirrel" and day > 0.6:
				iv = "v_chirp"
			elif k in ["deer", "moose"] and rng.randf() < 0.4:
				iv = "v_call"
			if iv != "":
				play_at(iv, pos + Vector3(0, 0.8, 0), -2.0, rng.randf_range(0.92, 1.08))
				st[1] = rng.randf_range(15.0, 40.0)
	if _an_state.size() > 64:
		for id in _an_state.keys():
			if not live.has(id):
				_an_state.erase(id)

## Ближайший горящий костёр/печь: [позиция, громкость-базовая] или пусто.
func _nearest_fire(hp: Vector3) -> Array:
	var camp = main.get("camp")
	if camp == null:
		return []
	var best := 22.0
	var bp := Vector3.INF
	for o: Dictionary in camp.list:
		var t := String(o["type"])
		var lit := false
		if t in camp.FIRE_TYPES:
			lit = bool(o.get("lit", false))
		elif t == "cabin":
			lit = bool(o.get("stove_lit", false))
		if not lit:
			continue
		var d := Vector2(float(o["pos"].x) - hp.x, float(o["pos"].z) - hp.z).length()
		if d < best:
			best = d
			bp = o["pos"]
	return [] if bp == Vector3.INF else [bp, best]

## Приглушение шин (SFX и Ambient): плавно, эффект отключён, пока звук чистый.
func _apply_muffle(delta: float) -> void:
	muffle = lerpf(muffle, _muffle_goal, minf(1.0, delta * 5.0))
	if absf(muffle - _muffle_cut_k) < 0.004:
		return
	_muffle_cut_k = muffle
	var cut := 20500.0 * pow(550.0 / 20500.0, muffle)
	for n in [&"SFX", &"Ambient"]:
		var bi := AudioServer.get_bus_index(n)
		if bi < 0:
			continue
		var f := AudioServer.get_bus_effect(bi, 0) as AudioEffectLowPassFilter
		if f != null:
			f.cutoff_hz = cut
		AudioServer.set_bus_effect_enabled(bi, 0, muffle > 0.01)
var _muffle_cut_k := -1.0

func _process(delta: float) -> void:
	if main == null or main.hero == null:
		return
	var w = main.weather
	var h: float = main.t_hours
	var day := smoothstep(4.5, 6.5, h) * (1.0 - smoothstep(20.5, 22.0, h))
	var hero = main.hero
	var hp: Vector3 = hero.position
	var precip := float(w.precip) * (1.0 - float(w.snow))
	var winter := clampf(float(w.snow) * 1.5, 0.0, 1.0)
	# изба: приглушённый мир, дождь по крыше; под водой — глухо
	var cab: Variant = main.camp.cabin_ctl if main.get("camp") != null else null
	_in_cabin = cab != null and bool(cab.inside)
	var cam := get_viewport().get_camera_3d()
	_under_water = cam != null and cam.global_position.y < main.WATER_Y - 0.05 and main.height(cam.global_position.x, cam.global_position.z) < main.WATER_Y
	_muffle_goal = 1.0 if _under_water else (0.55 if _in_cabin else 0.0)
	_apply_muffle(delta)
	var ins := 1.0 if _in_cabin else 0.0
	var fk0 := smoothstep(0.25, 0.75, main.forest_density(hp.x, hp.z))
	# зимой лес почти молчит: остаётся ветер
	_vol("forest", day * (1.0 - precip * 0.7) * (1.0 - winter * 0.8) * 0.55 * (1.0 - ins * 0.5), delta)
	var warm := clampf((float(w.temp) - 4.0) / 8.0, 0.0, 1.0)
	_vol("night", (1.0 - day) * warm * (1.0 - precip * 0.6) * 0.6 * (1.0 - ins * 0.5), delta)
	_wind_scan(hp, delta)
	_wind_step(delta, float(w.wind))
	_vol("wind", wind_level(float(w.wind), _wg_cur, _wind_expo(fk0, ins)), delta, 6.0)
	_vol("rain", precip * 0.85 * (1.0 - ins * 0.5), delta)
	# сверчки: тёплой ночью и в сумерки, не в дождь
	var dusk := 1.0 - absf(day - 0.5) * 2.0
	_vol("crickets", maxf(1.0 - day, dusk * 0.5) * clampf((float(w.temp) - 8.0) / 6.0, 0.0, 1.0) * (1.0 - precip) * (1.0 - winter) * 0.16 * (1.0 - ins * 0.6), delta)
	# дождь по крыше избы
	_vol("roofrain", precip * ins * 0.6, delta)
	# листва: в дождь стучит по листьям, на ветру шумит; в лесу громче, без листвы тише
	var fk := fk0   # perf: та же точка и тот же кадр — второй forest_density() был дублем
	var leafy := 1.0 - float(w.leaf_drop) * 0.7
	var warm_rain := precip if float(w.temp) >= 0.5 else 0.0
	_vol("patter", warm_rain * (0.25 + fk * 0.55) * leafy * (1.0 - ins * 0.9), delta)
	_vol("rustle", (smoothstep(0.35, 1.8, float(w.wind)) * 0.45 + warm_rain * 0.2) * (0.3 + fk * 0.7) * leafy * (1.0 - winter * 0.6) * (1.0 - ins * 0.8), delta)
	var swim: float = hero.swimb
	var moving: bool = hero.run_mag > 0.15
	_vol("swim", swim * (0.75 if moving else 0.3), delta)
	# реверберация SFX — в густом лесу (дёшево: один эффект, включается по порогу)
	var verb := fk > 0.6 and not _in_cabin and not _under_water
	if verb != _verb_on:
		_verb_on = verb
		var sbi := AudioServer.get_bus_index(&"SFX")
		if sbi >= 0:
			AudioServer.set_bus_effect_enabled(sbi, 1, verb)
	# река: источник звука — ближайшая точка воды (поиск 4 раза в секунду, не каждый кадр)
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.25
		_river_best = Vector3.INF
		var bd := 1e9
		for k in 12:
			var a := TAU * k / 12.0
			for rr: float in [5.0, 14.0, 28.0]:
				var x: float = hp.x + cos(a) * rr
				var z: float = hp.z + sin(a) * rr
				if main.height(x, z) < main.WATER_Y - 0.1 and rr < bd:
					bd = rr
					_river_best = Vector3(x, main.WATER_Y, z)
		_river_d = bd
	var best := _river_best
	var frozen := float(w.ice) > 0.85
	if best != Vector3.INF and not frozen:
		river3d.global_position = river3d.global_position.lerp(best, minf(1.0, delta * 2.0)) if river3d.volume_db > -40.0 else best
		river3d.volume_db = lerpf(river3d.volume_db, -4.0 * ins, minf(1.0, delta))
	else:
		river3d.volume_db = lerpf(river3d.volume_db, -60.0, minf(1.0, delta))
	# огонь: тихий треск в точке костра/печи
	_fire_t -= delta
	if _fire_t <= 0.0:
		_fire_t = 0.3
		_fire_goal = _nearest_fire(hp)
	if not _fire_goal.is_empty():
		if fire3d == null:
			fire3d = AudioStreamPlayer3D.new()
			fire3d.stream = get_s("fire")
			fire3d.unit_size = 3.0
			fire3d.max_distance = 22.0
			fire3d.volume_db = -60.0
			fire3d.bus = &"Ambient"
			add_child(fire3d)
			fire3d.play()
		fire3d.global_position = (_fire_goal[0] as Vector3) + Vector3(0, 0.5, 0)
		fire3d.volume_db = lerpf(fire3d.volume_db, -7.0, minf(1.0, delta * 3.0))
	elif fire3d != null:
		fire3d.volume_db = lerpf(fire3d.volume_db, -60.0, minf(1.0, delta * 3.0))
	# топь: пузыри газа вокруг и чавканье, когда вязнешь (чем глубже, тем чаще)
	_bog_t -= delta
	if _bog_t <= 0.0:
		var bd2: float = hero.swamp_depth
		_bog_t = rng.randf_range(1.2, 3.5) / maxf(0.3, bd2 * 2.0 + 0.3)
		if bd2 > 0.25:
			var a2 := rng.randf() * TAU
			_play3d(synth["bubble%d" % (rng.randi() % 3)], hp + Vector3(cos(a2) * rng.randf_range(1.0, 5.0), 0.1, sin(a2) * rng.randf_range(1.0, 5.0)), -10.0 + bd2 * 3.0, rng.randf_range(0.8, 1.3), 0)
			if hero.swamp_sink > 0.5 and rng.randf() < 0.6:
				_play3d(synth["squelch"], hp, -9.0, rng.randf_range(0.8, 1.1))
	# лягушки: тёплые сумерки и ночь у воды и в болоте
	_frog_t -= delta
	if _frog_t <= 0.0:
		_frog_t = rng.randf_range(1.5, 5.0)
		var wet_spot := _river_best != Vector3.INF and _river_d < 22.0
		if (wet_spot or float(main.swamp_air) > 0.2) and day < 0.7 and float(w.temp) > 8.0 and precip < 0.7 and not _in_cabin:
			var c := _river_best if wet_spot else hp
			var a3 := rng.randf() * TAU
			var fp := c + Vector3(cos(a3), 0.1, sin(a3)) * rng.randf_range(3.0, 14.0)
			play_at("frog%d" % (rng.randi() % 3), fp, -9.0, rng.randf_range(0.85, 1.2))
			if rng.randf() < 0.4:
				play_at("frog%d" % (rng.randi() % 3), fp + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4)), -12.0, rng.randf_range(0.8, 1.1))
	# сова: ночью в лесу, до глубоких холодов
	_owl_t -= delta
	if _owl_t <= 0.0:
		_owl_t = rng.randf_range(25.0, 70.0)
		if day < 0.25 and fk > 0.3 and float(w.temp) > -15.0 and precip < 0.5 and not _in_cabin:
			var a4 := rng.randf() * TAU
			play_at("owl", hp + Vector3(cos(a4) * rng.randf_range(20.0, 50.0), 7.0, sin(a4) * rng.randf_range(20.0, 50.0)), -3.0, rng.randf_range(0.92, 1.08))
	# отдельные птичьи трели днём, не в дождь и не зимой
	_bird_t -= delta
	if _bird_t <= 0.0:
		_bird_t = rng.randf_range(4.0, 11.0)
		if day > 0.5 and precip < 0.3 and winter < 0.5:
			var a := rng.randf() * TAU
			var p := hp + Vector3(cos(a) * rng.randf_range(10.0, 30.0), rng.randf_range(5.0, 10.0), sin(a) * rng.randf_range(10.0, 30.0))
			_play3d(birds[rng.randi() % birds.size()], p, -2.0, rng.randf_range(0.95, 1.05), 0)
	# шорох, когда идёшь сквозь кусты и подлесок
	_bush_t -= delta
	if _bush_t <= 0.0 and moving and swim < 0.3 and main.forest_density(hp.x, hp.z) > 0.6 and rng.randf() < 0.3:
		_bush_t = rng.randf_range(2.5, 5.0)
		_play(bushes[rng.randi() % bushes.size()], -14.0, rng.randf_range(0.9, 1.1), &"SFX", 0)
	# капель с крон после дождя
	_drip_t -= delta
	if _drip_t <= 0.0:
		_drip_t = rng.randf_range(0.3, 1.4)
		var wetk := float(w.wet) * fk * (1.0 - precip * 0.7)
		if wetk > 0.2 and rng.randf() < wetk and float(w.temp) >= 0.5:
			var a := rng.randf() * TAU
			_play3d(drip_s[rng.randi() % drip_s.size()], hp + Vector3(cos(a) * rng.randf_range(1.0, 6.0), 0.3, sin(a) * rng.randf_range(1.0, 6.0)), -16.0, rng.randf_range(0.85, 1.2), 0)
	# сильный мороз: редкий далёкий треск промёрзшего дерева
	_frost_t -= delta
	if _frost_t <= 0.0:
		_frost_t = rng.randf_range(40.0, 100.0)
		if float(w.temp) < -12.0 and precip < 0.3:
			var a5 := rng.randf() * TAU
			play_at("crack", hp + Vector3(cos(a5) * rng.randf_range(35.0, 70.0), 2.0, sin(a5) * rng.randf_range(35.0, 70.0)), -18.0, rng.randf_range(1.1, 1.4))
	# волки воют по ночам вдали (редко; основное — событие «howl» в events.gd, повторы не накладываются)
	_howl_t -= delta
	if _howl_t <= 0.0:
		_howl_t = rng.randf_range(150.0, 360.0)
		if day < 0.3 and not _in_cabin:
			var a := rng.randf() * TAU
			_play3d(howl, hp + Vector3(cos(a) * 110.0, 5.0, sin(a) * 110.0), 4.0, rng.randf_range(0.9, 1.1), 3)
	# звери рядом (4 раза в секунду)
	_an_t -= delta
	if _an_t <= 0.0:
		_an_t = 0.25
		_animals_tick(hp, day, float(w.snow))
var _river_d := 99.0
var _fire_goal: Array = []
var _frost_t := 30.0
