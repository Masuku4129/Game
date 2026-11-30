extends RefCounted
## --- core: «тепловой регулятор» без датчика температуры (используется settings.gd). ---
## Модель: накопитель тепла heat (0..100), dH/dt = gain*нагрузка - k*H.
##   gain зависит от пресета (Экономия/Баланс/Качество), от предела кадров и от «давления» —
##   насколько frame time упирается в цель. k — остывание: в игре медленное, в паузе/меню
##   быстрое, в простое (нет ввода) среднее. Это грубая модель теплоёмкости корпуса, не датчик:
##   она не знает о чехле, солнце и зарядке, зато стабильна и предсказуема.
## Уровень 0..3 по порогам с гистерезисом; параметры между уровнями ПЛАВНО интерполируются
## (blend скользит к уровню со скоростью до 1 уровня за 45 с), поэтому картинка не рывком.
## Снижаются только ресурсоёмкие настройки (разрешение, дальность теней, число зверей с
## покадровой анимацией, плотность осадков, дальность мелкой растительности/радиус травы);
## состав мира (объекты, звери, постройки) не меняется.

const GAIN := [0.008, 0.025, 0.06]       # ед/с по пресетам: Экономия, Баланс, Качество
const COOL_PLAY := 0.0005                # 1/с, постоянная времени ~33 мин
const COOL_IDLE := 0.002                 # нет ввода дольше IDLE_AFTER
const COOL_REST := 0.004                 # пауза / лист настроек / инвентарь (~4 мин)
const IDLE_AFTER := 15.0
const UP := [30.0, 60.0, 85.0]           # пороги входа в уровни 1..3
const HYST := 8.0                        # возврат на уровень ниже при heat < порог - HYST
const BLEND_RATE_DOWN := 1.0 / 45.0      # уровней в секунду при росте нагрузки
const BLEND_RATE_UP := 1.0 / 30.0        # при возврате (быстрее: качество возвращаем охотнее)
## Множители по уровням 0..3: разрешение, дальность теней, звери с анимацией, осадки, дальность мелочи.
const K_SCALE := [1.0, 0.93, 0.85, 0.77]
const K_SHADOW := [1.0, 0.85, 0.70, 0.55]
const K_ANIM := [1.0, 0.85, 0.65, 0.5]
const K_PRECIP := [1.0, 0.85, 0.70, 0.55]
const K_VEG := [1.0, 0.95, 0.9, 0.85]

var heat := 0.0
var level := 0              # целевой уровень 0..3
var blend := 0.0            # плавный уровень 0..3 (то, что реально применяется)

## Один шаг. rest — пауза/меню/инвентарь; pressure 0..1 — давление frame time.
func tick(dt: float, preset: int, fps: int, rest: bool, pressure: float, input_age: float) -> void:
	dt = minf(dt, 0.5)
	var cool := COOL_PLAY
	var gain := 0.0
	if rest:
		cool = COOL_REST
	elif input_age > IDLE_AFTER:
		cool = COOL_IDLE
	else:
		var fk := clampf(float(fps) / 60.0, 0.5, 2.0)
		gain = float(GAIN[clampi(preset, 0, GAIN.size() - 1)]) * fk * (1.0 + 0.6 * clampf(pressure, 0.0, 1.0))
	heat = clampf(heat + (gain - cool * heat) * dt, 0.0, 100.0)
	while level < 3 and heat >= float(UP[level]):
		level += 1
	while level > 0 and heat < float(UP[level - 1]) - HYST:
		level -= 1
	var rate := BLEND_RATE_DOWN if float(level) > blend else BLEND_RATE_UP
	blend = move_toward(blend, float(level), rate * dt)

static func _lerp_tab(tab: Array, b: float) -> float:
	var i := clampi(int(floor(b)), 0, tab.size() - 2)
	return lerpf(float(tab[i]), float(tab[i + 1]), clampf(b - float(i), 0.0, 1.0))

func k_scale() -> float:
	return _lerp_tab(K_SCALE, blend)

func k_shadow() -> float:
	return _lerp_tab(K_SHADOW, blend)

func k_anim() -> float:
	return _lerp_tab(K_ANIM, blend)

func k_precip() -> float:
	return _lerp_tab(K_PRECIP, blend)

func k_veg() -> float:
	return _lerp_tab(K_VEG, blend)

## Радиус травы: на уровне 3 (blend >= 2.5, возврат ниже 2.3) на клетку меньше, но не меньше 1.
func grass_drop(was_dropped: bool) -> bool:
	return blend >= 2.5 or (was_dropped and blend > 2.3)
