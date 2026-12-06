class_name Terrain
extends RefCounted
## Единственный источник правды о рельефе «Колеи»: физика (колёса) и сетки (земля, шоссе, грунтовка) считают высоту одной функцией H(x, z).
## Мир: шоссе вдоль оси Z (центр x=0), старт у правой обочины (z≈0), перекрёсток на z=JZ, дальше грунтовка на восток (+X) к КП.
const JZ := -500.0            # перекрёсток
const TX0 := 8.0              # начало грунтовки (край шоссе)
const TX1 := 806.0            # КП: центр ворот
const ROAD_HALF := 6.0        # полуширина асфальта
const Z_MIN := -760.0
const Z_MAX := 90.0
const X_MIN := -90.0
const X_MAX := 900.0

enum Surf { ASPHALT, GRAVEL, GRASS, DIRT, MUD, PUDDLE }
# сцепление (µ), сопротивление качению, «звучность» поверхности для шума шин
const MU := {Surf.ASPHALT: 0.88, Surf.GRAVEL: 0.78, Surf.GRASS: 0.58, Surf.DIRT: 0.66, Surf.MUD: 0.42, Surf.PUDDLE: 0.30}
const RR := {Surf.ASPHALT: 0.012, Surf.GRAVEL: 0.03, Surf.GRASS: 0.07, Surf.DIRT: 0.055, Surf.MUD: 0.11, Surf.PUDDLE: 0.16}

# лужи на грунтовке: x, смещение от оси (d), радиус, глубина
const PUDDLES := [
	[96.0, -1.0, 4.5, 0.16], [141.0, 1.0, 3.5, 0.13], [205.0, -0.9, 5.5, 0.19], [262.0, 0.9, 4.0, 0.15],
	[318.0, -1.0, 6.0, 0.20], [371.0, 0.8, 4.5, 0.16], [433.0, -1.1, 5.0, 0.18], [489.0, 1.0, 6.5, 0.22],
	[547.0, -0.9, 4.0, 0.14], [603.0, 1.0, 5.5, 0.19], [664.0, -1.0, 4.5, 0.16], [725.0, 0.9, 5.0, 0.17],
]

static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Ось грунтовки: z как функция x
static func zc(x: float) -> float:
	var t := _ss(TX0, TX0 + 70.0, x)
	return JZ + t * (20.0 * sin((x - TX0) / 130.0) + 7.0 * sin((x - TX0) / 50.0 + 1.3))

static func zc_slope(x: float) -> float:
	return (zc(x + 0.5) - zc(x - 0.5))

## Боковое смещение от оси грунтовки (м, + к югу/+Z)
static func lat(x: float, z: float) -> float:
	var s := zc_slope(x)
	return (z - zc(x)) / sqrt(1.0 + s * s)

static func base(x: float, z: float) -> float:
	var b := 2.0 * sin(x * 0.021 + 1.0) * sin(z * 0.017 + 0.7) + 0.9 * sin(x * 0.043 + z * 0.029 + 2.0) + 0.35 * sin(x * 0.09 - z * 0.07)
	return b * _ss(11.0, 40.0, absf(x))

## Профиль обочины и кювета шоссе по |x|; jw — заполнение кювета у перекрёстка (там проезд)
static func ditch(a: float, jw: float) -> float:
	var y := 0.0
	if a > 9.5:
		var k := (1.0 - _ss(9.5, 11.2, a)) * 0.0
		y = -0.62 * _ss(9.6, 11.3, a) * (1.0 - _ss(12.6, 15.2, a))
		y += k
	return y * (1.0 - jw)

static func junction_w(x: float, z: float) -> float:
	var dz := (z - JZ) / 11.0
	return exp(-dz * dz) * (1.0 - _ss(10.0, 24.0, absf(x)))

static func rut_depth(x: float) -> float:
	return 0.12 * (0.65 + 0.35 * sin(x / 37.0 + 0.6))

static func H(x: float, z: float) -> float:
	var jw := junction_w(x, z)
	var y := base(x, z) + ditch(absf(x), jw)
	if x > TX0 - 6.0 and x < TX1 + 30.0:
		var d := lat(x, z)
		var ad := absf(d)
		if ad < 6.0:
			var w := (1.0 - _ss(4.4, 6.0, ad)) * _ss(TX0 + 4.0, TX0 + 34.0, x)
			var r := rut_depth(x)
			# две колеи по ±0.93 м (колея КамАЗа) и невысокий «горб» между ними
			var e1 := (ad - 0.95) / 0.34
			y += w * (-r * exp(-e1 * e1) + 0.035 * exp(-(d * d) / 0.5))
			for p in PUDDLES:
				var dx: float = x - p[0]
				if absf(dx) < p[2] * 1.5:
					var dd: float = d - p[1]
					var q: float = (dx * dx / (p[2] * p[2]) + dd * dd / 2.2)
					if q < 4.0:
						y -= w * p[3] * exp(-q)
	return y

static func normal(x: float, z: float) -> Vector3:
	var e := 0.35
	var hx := H(x + e, z) - H(x - e, z)
	var hz := H(x, z + e) - H(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()

## Тип поверхности под точкой
static func surface(x: float, z: float) -> int:
	var ax := absf(x)
	if ax < ROAD_HALF and z > Z_MIN and z < Z_MAX:
		return Surf.ASPHALT
	if x > TX0 - 6.0 and x < TX1 + 20.0:
		var d := lat(x, z)
		var ad := absf(d)
		if ad < 3.4 and x > TX0 + 2.0:
			for p in PUDDLES:
				if absf(x - p[0]) < p[2] * 0.8:
					var dd: float = d - p[1]
					if (x - p[0]) * (x - p[0]) / (p[2] * p[2]) + dd * dd / 2.2 < 0.55:
						return Surf.PUDDLE
			if ad < 2.6:
				return Surf.MUD if _ss(TX0 + 30.0, TX0 + 60.0, x) > 0.5 else Surf.DIRT
			return Surf.DIRT
		if ad < 4.6 and x > TX0 + 2.0:
			return Surf.DIRT
	if ax < 9.6:
		return Surf.GRAVEL
	return Surf.GRASS

static func puddle_at(x: float, z: float) -> float:
	## 0..1 глубина лужи под точкой (для визуала и сопротивления)
	return 1.0 if surface(x, z) == Surf.PUDDLE else 0.0
