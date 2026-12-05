extends RefCounted
## Синтез звуков мира (без файлов): шаги по поверхностям, голоса и шаги зверей, ночные сверчки,
## ухание совы, лягушки, треск огня, дождь по крыше, действия. Всё собирается лениво
## (Sfx.get_s) — на старте игры ничего лишнего не считается. Короткие звуки 11–16 кГц моно,
## у каждого плавные края (нет щелчков), пик нормирован (нет клиппинга).

const R_LO := 11025
const R_HI := 16000

## Собрать WAV из float-массива: нормировка пика, плавные края (6 мс), без щелчков.
static func mk(v: PackedFloat32Array, rate: int, peak: float = 0.8) -> AudioStreamWAV:
	var n := v.size()
	var mx := 0.0001
	for i in n:
		mx = maxf(mx, absf(v[i]))
	var g := peak / mx
	var fade := mini(int(rate * 0.006), n / 4)
	var b := PackedByteArray()
	b.resize(n * 2)
	for i in n:
		var e := 1.0
		if i < fade:
			e = float(i) / fade
		elif i > n - fade:
			e = float(n - i) / fade
		b.encode_s16(i * 2, int(clampf(v[i] * g * e, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = b
	return w

## Бесшовная петля: хвост подмешивается в начало (кроссфейд 12 % длины).
static func loop(v: PackedFloat32Array, rate: int, peak: float = 0.7) -> AudioStreamWAV:
	var x := int(v.size() * 0.12)
	var n := v.size() - x
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		o[i] = v[i]
	for i in x:
		var k := float(i) / x
		o[i] = v[i] * k + v[n + i] * (1.0 - k)
	var mx := 0.0001
	for i in n:
		mx = maxf(mx, absf(o[i]))
	var b := PackedByteArray()
	b.resize(n * 2)
	for i in n:
		b.encode_s16(i * 2, int(clampf(o[i] * peak / mx, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = b
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w

## Удар/шаг: тон с затуханием + фильтрованный шум. tone=0 — только шум; click — щелчок в начале.
static func tap(len_s: float, tone: float, t_dec: float, noise: float, n_lp: float, n_dec: float, click: float, seed_v: int, rate: int = R_LO) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var n := int(len_s * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		ph += TAU * tone * (1.0 - 0.25 * t / len_s) / rate
		var s := sin(ph) * exp(-t * t_dec) if tone > 0.0 else 0.0
		lp += (r.randf_range(-1.0, 1.0) - lp) * n_lp
		s += lp * noise * exp(-t * n_dec)
		if i < 40:
			s += r.randf_range(-1.0, 1.0) * click * (1.0 - float(i) / 40.0)
		v[i] = s
	return mk(v, rate, 0.75)

## Голос/дыхание: пилообразный тон f0→f1 с обертонами, шум, амплитудная дрожь am, огибающая атака/спад.
static func vocal(len_s: float, f0: float, f1: float, harm: float, noise: float, am: float, lp_k: float, seed_v: int, att: float = 0.12, rate: int = R_LO) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var n := int(len_s * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var ph := 0.0
	var lp := 0.0
	var ln := 0.0
	for i in n:
		var t := float(i) / n
		var f := lerpf(f0, f1, t) * (1.0 + 0.012 * sin(t * 55.0))
		ph += TAU * f / rate
		var s := sin(ph) + harm * (sin(ph * 2.0) * 0.6 + sin(ph * 3.0) * 0.4 + sin(ph * 5.0) * 0.2)
		ln += (r.randf_range(-1.0, 1.0) - ln) * 0.4
		s = s * (1.0 - noise) + ln * noise * 2.0
		var env := smoothstep(0.0, att, t) * (1.0 - smoothstep(0.55, 1.0, t))
		var a := 1.0 - 0.5 * am + 0.5 * am * sin(t * len_s * TAU * 24.0)
		lp += (s * env * a - lp) * lp_k
		v[i] = lp
	return mk(v, rate, 0.7)

## Дыхание/шорох крыльев: шум с медленной огибающей и дрожью.
static func breath(len_s: float, lp_k: float, am_hz: float, seed_v: int) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var n := int(len_s * R_LO)
	var v := PackedFloat32Array()
	v.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / n
		lp += (r.randf_range(-1.0, 1.0) - lp) * lp_k
		var env := sin(PI * t)
		v[i] = lp * env * (0.6 + 0.4 * sin(t * len_s * TAU * am_hz))
	return mk(v, R_LO, 0.6)

## Лисий тявк / писк: короткий тон с подъёмом и опусканием высоты.
static func yip(len_s: float, f0: float, f1: float, seed_v: int) -> AudioStreamWAV:
	var n := int(len_s * R_HI)
	var v := PackedFloat32Array()
	v.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / n
		var f := f0 + (f1 - f0) * sin(PI * t) + sin(t * 40.0 + seed_v) * 30.0
		ph += TAU * f / R_HI
		v[i] = (sin(ph) + 0.4 * sin(ph * 2.0) + 0.2 * sin(ph * 3.0)) * sin(PI * t)
	return mk(v, R_HI, 0.6)

## Сверчки: два «сверчка» разной высоты, пачки из трёх-четырёх трелей. Петля 4 с.
static func crickets() -> AudioStreamWAV:
	var rate := R_LO
	var n := int(4.0 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var pa := 0.0
	var pb := 0.0
	for i in n:
		var t := float(i) / rate
		pa += TAU * 3900.0 / rate
		pb += TAU * 4350.0 / rate
		var ga := fposmod(t, 0.62) / 0.62
		var gb := fposmod(t + 0.27, 0.9) / 0.9
		var ea := (1.0 if ga < 0.55 else 0.0) * (0.5 + 0.5 * sin(t * TAU * 32.0))
		var eb := (1.0 if gb < 0.4 else 0.0) * (0.5 + 0.5 * sin(t * TAU * 28.0))
		v[i] = sin(pa) * ea * 0.5 + sin(pb) * eb * 0.35
	return loop(v, rate, 0.5)

## Уханье совы: три коротких «у» и протяжное.
static func owl() -> AudioStreamWAV:
	var rate := R_LO
	var n := int(1.9 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var segs := [[0.05, 0.28, 400.0], [0.45, 0.68, 390.0], [0.85, 1.7, 370.0]]
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		var s := 0.0
		for sg: Array in segs:
			if t >= float(sg[0]) and t < float(sg[1]):
				var u := (t - float(sg[0])) / (float(sg[1]) - float(sg[0]))
				ph += TAU * (float(sg[2]) * (1.0 - 0.08 * u) + sin(t * 30.0) * 3.0) / rate
				s = (sin(ph) + 0.18 * sin(ph * 2.0)) * sin(PI * u) * 0.9
		v[i] = s
	return mk(v, rate, 0.55)

## Кваканье: пульсирующий низкий тон. Три вариации.
static func frog(i_v: int) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 300 + i_v
	var rate := R_LO
	var len_s := 0.28 + 0.1 * i_v
	var n := int(len_s * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var ph := 0.0
	var f := 240.0 + 70.0 * i_v
	var lp := 0.0
	for i in n:
		var t := float(i) / n
		ph += TAU * (f + 40.0 * sin(t * 9.0)) / rate
		var pulse := 0.5 + 0.5 * sin(t * len_s * TAU * (34.0 + 4.0 * i_v))
		lp += (sin(ph) + 0.5 * sin(ph * 2.0) + r.randf_range(-0.2, 0.2) - lp) * 0.35
		v[i] = lp * pulse * sin(PI * t)
	return mk(v, rate, 0.55)

## Треск огня: тихий гул и редкие щелчки. Петля 3 с.
static func fire() -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 901
	var rate := R_LO
	var n := int(3.0 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var pop := 0.0
	var pf := 0.0
	for i in n:
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.05
		lp2 += (nz - lp2) * 0.5
		if r.randf() < 0.0016:
			pop = r.randf_range(0.4, 1.0)
			pf = r.randf_range(0.2, 0.7)
		var c := (nz - lp2) * pop
		pop *= 0.9 - pf * 0.1
		v[i] = lp * 0.9 + c * 0.7 + lp2 * 0.08
	return loop(v, rate, 0.6)

## Дождь по крыше избы: частый глухой стук. Петля 3 с.
static func roof_rain() -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 902
	var rate := R_LO
	var n := int(3.0 * rate)
	var v := PackedFloat32Array()
	v.resize(n)
	var lp := 0.0
	var hit := 0.0
	var hum := 0.0
	for i in n:
		var nz := r.randf_range(-1.0, 1.0)
		hum += (nz - hum) * 0.03
		if r.randf() < 0.03:
			hit = r.randf_range(0.3, 1.0)
		lp += (nz * hit - lp) * 0.4
		hit *= 0.82
		v[i] = lp * 0.6 + hum * 1.2
	return loop(v, rate, 0.6)

## Глоток воды.
static func gulp() -> AudioStreamWAV:
	var n := int(0.7 * R_LO)
	var v := PackedFloat32Array()
	v.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / R_LO
		var k := 0.0
		for g in [0.08, 0.36]:
			var u := t - float(g)
			if u > 0.0 and u < 0.2:
				var f := 180.0 + u * 900.0
				ph += TAU * f / R_LO
				k += sin(ph) * exp(-u * 18.0)
		v[i] = k
	return mk(v, R_LO, 0.5)

## Хруст еды: три коротких шумовых щелчка.
static func crunch() -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 903
	var n := int(0.55 * R_LO)
	var v := PackedFloat32Array()
	v.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / R_LO
		var e := 0.0
		for g in [0.02, 0.2, 0.36]:
			var u := t - float(g)
			if u > 0.0:
				e += exp(-u * 35.0)
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.45
		v[i] = lp * e
	return mk(v, R_LO, 0.6)

## Подбор вещи с земли: короткий шорох.
static func pickup() -> AudioStreamWAV:
	return breath(0.22, 0.25, 9.0, 904)

## Таблица ленивых звуков: имя → построитель.
static func build(name_s: String) -> AudioStream:
	match name_s:
		"crickets": return crickets()
		"owl": return owl()
		"frog0": return frog(0)
		"frog1": return frog(1)
		"frog2": return frog(2)
		"fire": return fire()
		"roofrain": return roof_rain()
		"gulp": return gulp()
		"crunch": return crunch()
		"pickup": return pickup()
		# шаги по поверхностям
		"st_wood0": return tap(0.16, 150.0, 38.0, 0.35, 0.3, 60.0, 0.5, 1)
		"st_wood1": return tap(0.16, 175.0, 40.0, 0.35, 0.3, 60.0, 0.5, 2)
		"st_wood2": return tap(0.16, 135.0, 36.0, 0.4, 0.3, 55.0, 0.5, 3)
		"st_ice0": return tap(0.14, 2300.0, 70.0, 0.5, 0.7, 55.0, 0.8, 4, R_HI)
		"st_ice1": return tap(0.14, 1900.0, 65.0, 0.5, 0.7, 50.0, 0.8, 5, R_HI)
		"st_stone0": return tap(0.1, 820.0, 90.0, 0.5, 0.6, 70.0, 0.9, 6, R_HI)
		"st_stone1": return tap(0.1, 700.0, 85.0, 0.5, 0.6, 70.0, 0.9, 7, R_HI)
		"st_leaf0": return tap(0.22, 0.0, 1.0, 1.0, 0.7, 14.0, 0.2, 8)
		"st_leaf1": return tap(0.25, 0.0, 1.0, 1.0, 0.65, 11.0, 0.2, 9)
		"st_water0": return breath(0.3, 0.3, 14.0, 10)
		"st_water1": return breath(0.35, 0.22, 11.0, 11)
		# шаги зверей: копыто, лапа, тяжёлый зверь, лёгкая мелочь
		"an_hoof0": return tap(0.09, 520.0, 90.0, 0.6, 0.6, 80.0, 0.8, 12)
		"an_hoof1": return tap(0.09, 450.0, 90.0, 0.6, 0.6, 80.0, 0.8, 13)
		"an_paw0": return tap(0.12, 110.0, 50.0, 0.5, 0.2, 45.0, 0.2, 14)
		"an_paw1": return tap(0.12, 95.0, 50.0, 0.5, 0.2, 45.0, 0.2, 15)
		"an_heavy0": return tap(0.22, 70.0, 22.0, 0.5, 0.12, 25.0, 0.2, 16)
		"an_heavy1": return tap(0.22, 62.0, 22.0, 0.5, 0.12, 25.0, 0.2, 17)
		"an_light": return tap(0.05, 0.0, 1.0, 0.6, 0.4, 70.0, 0.1, 18)
		# голоса
		"v_wolf": return vocal(0.95, 80.0, 55.0, 1.0, 0.35, 0.8, 0.3, 21)
		"v_bear": return vocal(1.4, 62.0, 45.0, 1.2, 0.45, 0.9, 0.25, 22)
		"v_tiger": return vocal(1.1, 90.0, 60.0, 1.2, 0.4, 0.7, 0.3, 23)
		"v_boar": return vocal(0.4, 120.0, 85.0, 0.9, 0.3, 0.3, 0.35, 24, 0.08)
		"v_bark": return vocal(0.22, 520.0, 380.0, 1.0, 0.45, 0.0, 0.5, 25, 0.04, R_HI)
		"v_call": return vocal(0.9, 170.0, 120.0, 0.8, 0.15, 0.2, 0.3, 26, 0.2)
		"v_fox": return yip(0.32, 900.0, 1250.0, 27)
		"v_lynx": return vocal(0.7, 150.0, 110.0, 1.0, 0.3, 0.5, 0.35, 28)
		"v_chirp": return yip(0.12, 2600.0, 3100.0, 29)
		"b_breath": return breath(0.8, 0.12, 5.0, 30)
		"b_flap": return breath(0.5, 0.5, 14.0, 31)
	return null
