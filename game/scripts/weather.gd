extends Node
## Календарь, сезоны и погода. Считает температуру, облачность, осадки, туман, ветер,
## снежный покров, мокрость, осеннюю листву, цветение, туман в низинах, лёд на реке;
## рисует дождь и снег вокруг камеры (остальные эффекты — atmo.gd).

const DAYS_PER_SEASON := 12
const SEASONS := ["Осень", "Зима", "Весна", "Лето"]

var main: Node3D
var rng := RandomNumberGenerator.new()

# текущее состояние
var kind := "Ясно"
var next_change := 14.0  # игровых часов до смены
var cloud := 0.1
var precip := 0.0
var fogv := 0.0
var wind := 0.5
var gust := 0.0
var gust_target := 0.0
var gust_timer := 0.0
var wind_angle := 0.0
var wind_angle_target := 0.0
var temp := 8.0
var snow := 0.0
var wet := 0.0
var autumn := 0.0
var leaf_drop := 0.0
var ice := 0.0
## туман в низинах и над рекой: на рассвете, после дождя, в туманную погоду
var mist := 0.0
## роса 0..1 (утро после ясной тихой ночи без заморозка) и иней 0..1 (заморозок, ясно); считаются из состояния погоды и времени суток (atmo_targets)
var dew_k := 0.0
var frost_k := 0.0
## густота тумана у воды и в низинах 0..1 (то же, что mist: имя для справочника и тестов)
var fog_k: float:
	get:
		return mist
## цветение черёмухи (поздняя весна)
var blossom := 0.0
var spring := 0.0   # свежая молодая листва: конец весны — начало лета
## весеннее половодье 0..1: талая вода поднимает реки (main.set_flood, до 0,35 м)
var flood := 0.0
var t_cloud := 0.1
var t_precip := 0.0
var t_fog := 0.0
var t_wind := 0.5
var _hours_acc := 0.0
var _gust_clock := 0.0

## ночной заморозок (events.gd): −°C к температуре, 0..1
var frost := 0.0
## дым пожара у героя 0..1 (wildfire.gd): мутит воздух, сыплет пепел
var smoke := 0.0
var fire: Node        # wildfire.gd — лесной пожар
var storm: Node       # storm.gd — молнии и гром
var events: Node      # events.gd — события дня

var rain: GPUParticles3D
var flakes: GPUParticles3D
var atmo

func _ready() -> void:
	rng.seed = int(main.map_seed) + 2026
	if autumn_lock:
		winter_lock = false
		snow = 0.0
		ice = 0.0
		cloud = 0.9; t_cloud = 0.9
		precip = 0.7; t_precip = 0.7
		wet = 0.95
		temp = 5.0
		autumn = 1.0
		leaf_drop = 0.12
	if winter_lock:
		snow = 0.6     # метеостанция: игра начинается в разгар зимы — снег уже лежит, вода скована льдом
		ice = 0.95
	rain = _make_particles(true)
	flakes = _make_particles(false)
	atmo = preload("res://scripts/atmo.gd").new()
	atmo.main = main
	atmo.weather = self
	add_child(atmo)
	fire = preload("res://scripts/wildfire.gd").new()
	fire.main = main
	fire.weather = self
	add_child(fire)
	storm = preload("res://scripts/storm.gd").new()
	storm.main = main
	storm.weather = self
	storm.fire = fire
	add_child(storm)
	events = preload("res://scripts/events.gd").new()
	events.main = main
	events.weather = self
	add_child(events)

func _make_particles(is_rain: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 1, 16)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 3.0 if is_rain else 25.0
	pm.initial_velocity_min = 16.0 if is_rain else 0.6
	pm.initial_velocity_max = 20.0 if is_rain else 1.4
	pm.gravity = Vector3(0.8, -12.0, 0.3) if is_rain else Vector3(0.4, -1.3, 0.2)
	p.process_material = pm
	var q: PrimitiveMesh
	if is_rain:
		# струйка: вытянута по скорости (с ветром косит), к концам прозрачнее
		var qm := QuadMesh.new()
		qm.size = Vector2(0.03, 0.8)
		q = qm
		pm.scale_min = 0.7
		pm.scale_max = 1.2
	else:
		var sm := SphereMesh.new()
		sm.radius = 0.018
		sm.height = 0.036
		sm.radial_segments = 4
		sm.rings = 2
		q = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.78, 0.83, 0.88, 0.32) if is_rain else Color(0.97, 0.98, 1.0, 0.9)
	if is_rain:
		var gt := GradientTexture2D.new()
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 0))
		gr.set_color(1, Color(1, 1, 1, 0))
		gr.add_point(0.35, Color(1, 1, 1, 1))
		gr.add_point(0.8, Color(1, 1, 1, 0.8))
		gt.gradient = gr
		gt.fill_from = Vector2(0, 0)
		gt.fill_to = Vector2(0, 1)
		gt.width = 4
		gt.height = 64
		m.albedo_texture = gt
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	m.vertex_color_use_as_albedo = false
	q.material = m
	p.draw_pass_1 = q
	p.amount = 3000 if is_rain else 3500
	p.lifetime = 1.4 if is_rain else 9.0
	p.preprocess = 2.0 if is_rain else 9.0
	p.visibility_aabb = AABB(Vector3(-30, -40, -30), Vector3(60, 60, 60))
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

## Положение в году 0..1 (0 = начало осени).
## Концепт «метеостанция»: действие идёт только зимой. Тесты старого цикла сезонов выключают замок.
var winter_lock := DisplayServer.get_name() != "headless"   # в headless-тестах цикл сезонов работает как раньше; winter_lock_test включает замок явно
const WINTER_POS := 0.40   # середина зимы
var autumn_lock := false    # «Холм» (gen_ver 6): вечная дождливая осень, снега нет
const AUTUMN_POS := 0.15    # середина осени: листва в цвету, лёгкий листопад

func year_pos() -> float:
	if autumn_lock:
		return AUTUMN_POS
	if winter_lock:
		return WINTER_POS
	var d: float = float(main.day_count - 1) + main.t_hours / 24.0
	return fposmod(d / (DAYS_PER_SEASON * 4.0), 1.0)

func season_index() -> int:
	return int(year_pos() * 4.0) % 4

func season_name() -> String:
	return SEASONS[season_index()]

## Средняя суточная температура по году (опорные точки каждые пол-сезона).
func base_temp(y: float) -> float:
	var pts := [8.0, 1.0, -8.0, -24.0, -14.0, 2.0, 15.0, 20.0, 8.0]
	var f := y * 8.0
	var i := int(f)
	return lerpf(pts[i], pts[i + 1], f - i)

func _pick_weather() -> void:
	if autumn_lock:
		# постоянный дождь: меняются только сила ливня, облачность и ветер
		t_cloud = rng.randf_range(0.82, 1.0)
		t_precip = rng.randf_range(0.5, 0.9)
		t_fog = rng.randf_range(0.1, 0.3)
		t_wind = rng.randf_range(0.4, 0.9)
		next_change = rng.randf_range(3.0, 9.0)
		return
	var s := season_index()
	# вероятности: ясно, облачно, осадки, туман, буря
	var w: Array = [[0.25, 0.3, 0.3, 0.1, 0.05], [0.2, 0.25, 0.4, 0.05, 0.1], [0.3, 0.3, 0.25, 0.1, 0.05], [0.45, 0.25, 0.15, 0.05, 0.1]][s]
	var r := rng.randf()
	var k := 0
	while k < 4 and r > w[k]:
		r -= w[k]
		k += 1
	match k:
		0:
			t_cloud = rng.randf_range(0.0, 0.2); t_precip = 0.0; t_fog = 0.0; t_wind = rng.randf_range(0.3, 0.7)
		1:
			t_cloud = rng.randf_range(0.5, 0.8); t_precip = 0.0; t_fog = 0.0; t_wind = rng.randf_range(0.5, 1.0)
		2:
			t_cloud = 0.85; t_precip = rng.randf_range(0.4, 0.8); t_fog = 0.1; t_wind = rng.randf_range(0.6, 1.1)
		3:
			t_cloud = 0.6; t_precip = 0.0; t_fog = rng.randf_range(0.6, 1.0); t_wind = 0.15
		4:
			t_cloud = 1.0; t_precip = 1.0; t_fog = 0.25; t_wind = rng.randf_range(1.6, 2.2)
	next_change = rng.randf_range(3.0, 9.0)

func _kind_name() -> String:
	var cold := temp < 0.5
	if precip > 0.75 and wind > 1.4:
		return "Метель" if cold else "Гроза"
	if precip > 0.15:
		return "Снег" if cold else "Дождь"
	if fogv > 0.4:
		return "Туман"
	if cloud > 0.45:
		return "Облачно"
	return "Ясно"

## Перемотка: прожить hours игровых часов шагами по полчаса.
func fast_forward(hours: float) -> void:
	var left := hours
	while left > 0.0:
		var dh := minf(0.5, left)
		main.t_hours += dh
		if main.t_hours >= 24.0:
			main.t_hours -= 24.0
			main.day_count += 1
		step(dh)
		left -= dh

## dh — прошедшие игровые часы.
func step(dh: float) -> void:
	next_change -= dh
	if next_change <= 0.0:
		_pick_weather()
	var k := 1.0 - exp(-dh * 1.2)  # плавный переход за ~1 игровой час
	cloud = lerpf(cloud, t_cloud, k)
	precip = lerpf(precip, t_precip, k)
	fogv = lerpf(fogv, t_fog, k)
	wind = lerpf(wind, t_wind, k)
	# Ветер меняется порывами, а не только постоянной величиной.
	gust_timer -= dh
	if gust_timer <= 0.0:
		gust_timer = rng.randf_range(0.18, 0.9) if t_wind > 1.4 else rng.randf_range(0.6, 2.4)
		gust_target = rng.randf_range(0.0, 0.45) if t_wind < 1.4 else rng.randf_range(0.25, 1.0)
		wind_angle_target = rng.randf_range(-PI, PI)
	wind_angle = lerp_angle(wind_angle, wind_angle_target, clampf(dh * (0.25 + gust * 0.25), 0.0, 1.0))
	gust = lerpf(gust, gust_target, clampf(dh * (1.2 if gust_target > gust else 0.45), 0.0, 1.0))
	wind = clampf(wind + gust * (0.25 if t_wind < 1.4 else 0.5), 0.0, 2.8)
	var y := year_pos()
	var daily: float = (main.day_factor - 0.5) * 9.0 * (1.0 - cloud * 0.5)
	temp = base_temp(y) + daily - precip * 2.0 - frost * 6.0
	if autumn_lock:
		temp = 5.0 + daily * 0.35 - precip * 1.0
	var cold := temp < 0.5
	# снег копится в снегопад, тает в тепло
	if cold and precip > 0.1:
		snow = minf(1.0, snow + precip * dh * (0.09 + wind * 0.012))
	elif temp > 1.0:
		snow = maxf(0.0, snow - (temp * 0.004 + precip * 0.02 + wind * 0.003) * dh)
	# в зимний мороз покров держится и понемногу растёт (позёмка, иней)
	if season_index() == 1 and temp < -2.0:
		snow = minf(maxf(snow, 0.35), snow + dh * 0.015) if snow < 0.95 else snow
	# Поверхностная влага: дождь насыщает почву, солнце и ветер испаряют воду,
	# а влажная земля при отрицательной температуре постепенно покрывается коркой.
	var liquid_precip := precip if temp >= 0.5 else precip * 0.18
	var evaporation: float = (0.025 + main.day_factor * 0.045 + wind * 0.035) * clampf((temp + 5.0) / 18.0, 0.05, 1.0)
	wet = clampf(wet + liquid_precip * dh * (0.78 + (1.0 - wet) * 0.32) - evaporation * dh, 0.0, 1.0)
	if temp < -1.5:
		ice = minf(1.0, ice + dh * (0.004 + wet * 0.012) * clampf(-temp / 4.0, 0.35, 3.5))
	elif temp > 0.0:
		ice = maxf(0.0, ice - dh * (0.008 + temp * 0.006) * (1.0 + wind * 0.15))
	if temp > 0.5 and precip > 0.15:
		snow = maxf(0.0, snow - precip * dh * 0.025)

	# листва: желтеет в первой половине осени, опадает во второй, распускается в конце весны
	var s := y * 4.0
	if s < 1.0:
		autumn = smoothstep(0.05, 0.55, s)
		leaf_drop = smoothstep(0.5, 0.95, s)
	elif s < 2.0:
		autumn = 1.0
		leaf_drop = 1.0
	elif s < 3.0:
		autumn = 0.0
		leaf_drop = 1.0 - smoothstep(2.45, 2.9, s)
	else:
		autumn = smoothstep(3.85, 4.0, s) * 0.2
		leaf_drop = 0.0
	# цветение черёмухи: когда листва уже распустилась, к концу весны
	# половодье: таяние снега в начале весны, спад к лету; ливни его подкрепляют
	flood = smoothstep(2.0, 2.35, s) * (1.0 - smoothstep(2.55, 3.0, s)) * (0.75 + 0.25 * clampf(wet, 0.0, 1.0)) if s >= 2.0 and s < 3.0 else 0.0
	spring = smoothstep(2.5, 2.95, s) * (1.0 - smoothstep(3.05, 3.5, s)) if s >= 2.0 and s < 3.6 else 0.0
	blossom = smoothstep(2.6, 2.7, s) * (1.0 - smoothstep(2.78, 2.88, s)) if s < 3.2 else 0.0
	# туман, роса и иней: цели из состояния погоды и времени суток, к ним плавно (за кадр — доли процента)
	var tg := atmo_targets(main.t_hours, temp, wet, cloud, wind, precip, snow, ice, fogv, base_temp(y))
	mist = lerpf(mist, tg.x, k)
	dew_k = lerpf(dew_k, tg.y, 1.0 - exp(-dh * 2.2))
	frost_k = lerpf(frost_k, tg.z, 1.0 - exp(-dh * (0.9 if tg.z > frost_k else 1.8)))   # иней растёт медленно, тает быстрее
	kind = _kind_name()
	if events != null:
		events.advance(dh)
	if fire != null:
		fire.advance(dh)

## Время суток для тумана: копится ночью, пик на рассвете, к 10–11 ч рассеивается, вечером лёгкая дымка.
static func fog_tod(h: float) -> float:
	if h < 5.5:
		return lerpf(0.4, 1.0, smoothstep(1.0, 5.5, h))
	if h < 7.5:
		return 1.0
	if h < 10.8:
		return 1.0 - smoothstep(7.5, 10.8, h)
	if h < 18.5:
		return 0.0
	return 0.4 * smoothstep(18.5, 22.0, h)

## Туман, роса, иней: цели (Vector3: fog, dew, frost, каждая 0..1) по часу суток h, температуре, мокрости почвы
## (дождь вчера), облачности, ветру, осадкам, снегу, льду, туманной погоде и средней суточной температуре base.
## Физика: радиационный туман — ясная тихая ночь, воздух холоднее воды (вода держит тепло), влажно; ветер перемешивает
## воздух и разгоняет туман, дождь и гроза его сбивают; солнце рассеивает к 10–11 ч. Роса — та же ночь, но выше нуля;
## ниже нуля вместо росы выпадает иней, который днём тает, а в крепкий мороз держится.
static func atmo_targets(h: float, temp: float, wet_v: float, cloud_v: float, wind_v: float, precip_v: float, snow_v: float, ice_v: float, fog_w: float, base: float) -> Vector3:
	var tod := fog_tod(h)
	var clear := 1.0 - smoothstep(0.25, 0.85, cloud_v) * 0.7
	var calm := 1.0 - smoothstep(0.35, 1.2, wind_v)
	var water_t := clampf(base * 0.5 + 4.0, 0.5, 14.0)
	var contrast := clampf((water_t - temp) / 9.0, 0.0, 1.0) * (1.0 - ice_v * 0.6)
	var moist := clampf(0.2 + 0.4 * wet_v + 0.45 * contrast, 0.0, 1.0)
	var rad := tod * clear * calm * moist * (1.0 - smoothstep(0.1, 0.5, precip_v))
	var f := fog_w * 0.9 * (1.0 - 0.7 * smoothstep(1.2, 1.8, wind_v)) + rad + wet_v * (1.0 - precip_v) * 0.3 * calm * (0.3 + 0.7 * tod) + precip_v * 0.15
	f *= lerpf(0.4, 1.0, smoothstep(-12.0, -4.0, temp))
	# роса
	var hh := h if h >= 12.0 else h + 24.0
	var dtod := smoothstep(22.0, 28.0, hh) * (1.0 - smoothstep(32.0, 35.5, hh))
	var dew := dtod * (1.0 - smoothstep(0.35, 0.85, cloud_v) * 0.75) * (1.0 - smoothstep(0.5, 1.3, wind_v)) * smoothstep(0.0, 3.0, temp)
	dew *= clampf(0.4 + 0.8 * wet_v + 0.2 * contrast + 0.3 * fog_w, 0.0, 1.0) * (1.0 - smoothstep(0.1, 0.35, precip_v)) * (1.0 - snow_v)
	# иней
	var persist := clampf((-6.0 - temp) / 10.0, 0.0, 1.0) * 0.6
	var ftod: float
	if h < 8.0:
		ftod = 1.0
	elif h < 13.0:
		ftod = lerpf(1.0, persist, smoothstep(8.0, 13.0, h))
	elif h < 18.0:
		ftod = persist
	else:
		ftod = lerpf(persist, 1.0, smoothstep(18.0, 24.0, h))
	var frz := smoothstep(0.0, 1.0, clampf((-0.3 - temp) / 3.0, 0.0, 1.0))
	var fr := frz * ftod * (1.0 - smoothstep(0.35, 0.9, cloud_v) * 0.8) * (1.0 - smoothstep(0.9, 1.8, wind_v) * 0.8)
	fr *= (0.55 + 0.45 * clampf(wet_v * 1.5 + fog_w * 0.8, 0.0, 1.0)) * (1.0 - smoothstep(0.1, 0.4, precip_v)) * (1.0 - snow_v * 0.4)
	return Vector3(clampf(f, 0.0, 1.0), clampf(dew, 0.0, 1.0), clampf(fr, 0.0, 1.0))

## Сила грозы 0..1: тёплая буря (плотные тучи и сильный ветер); с неё начинаются молнии (storm.gd).
func storm_k() -> float:
	if temp < 0.5:
		return 0.0
	return clampf((cloud - 0.8) * 5.0, 0.0, 1.0) * clampf((wind - 1.0) / 0.6, 0.0, 1.0)

var precip_k := 1.0   # плотность осадков (настройка качества: 0.5 / 1.0)
var _vis_t := 0.0
func update_visual(cam_target: Vector3) -> void:
	var pos := cam_target + Vector3(0, 16.0, 0)
	rain.global_position = pos
	flakes.global_position = pos
	# материал и параметры частиц меняются медленно: 10 Гц вместо каждого кадра (каждая запись — загрузка uniform в GPU)
	_vis_t -= get_process_delta_time()
	if _vis_t > 0.0:
		atmo.update(cam_target)
		return
	_vis_t = 0.1
	var cold := temp < 0.5
	var amt := clampf(precip * 1.15, 0.0, 1.0)
	# ночью струи едва видны, днём — серебристые
	var rm: StandardMaterial3D = (rain.draw_pass_1 as QuadMesh).material
	var lv: float = 0.25 + float(main.day_factor) * 0.75
	rm.albedo_color = Color(0.8 * lv, 0.85 * lv, 0.9 * lv, 0.3 + amt * 0.2)
	rain.emitting = amt > 0.05 and not cold
	flakes.emitting = amt > 0.05 and cold
	rain.amount_ratio = amt * precip_k
	flakes.amount_ratio = amt * precip_k
	var drift := Vector3(cos(wind_angle), 0.0, sin(wind_angle))
	var pm: ParticleProcessMaterial = flakes.process_material
	pm.gravity = drift * wind * (1.2 + gust * 0.8) + Vector3(0, -1.3, 0)
	var pr: ParticleProcessMaterial = rain.process_material
	pr.gravity = drift * wind * (2.5 + gust * 1.5) + Vector3(0, -12.0, 0)
	atmo.update(cam_target)

## Раздать параметры шейдерам.
var _last_shader_weather := PackedFloat32Array()

func apply(mats_a: Array, mats_b: Array, terrain: ShaderMaterial, blade: ShaderMaterial, water: ShaderMaterial) -> void:
	# Погодные значения интерполируются каждый тик, но микроскопические изменения
	# не требуют повторной отправки параметров сотням материалов.
	var freeze_now := clampf(-temp * 0.5, 0.0, 1.0)
	var rain_now := precip if temp >= 0.5 else 0.0
	var dry_now := clampf(autumn * 0.8 + (1.0 - smoothstep(0.0, 0.4, temp)) * 0.3, 0.0, 1.0)
	var values := PackedFloat32Array([snow, wet, autumn, leaf_drop, wind, blossom, freeze_now, rain_now, dry_now, ice, gust, flood, spring])
	var changed := _last_shader_weather.size() != values.size()
	if not changed:
		for i in values.size():
			if absf(values[i] - _last_shader_weather[i]) >= 0.003:
				changed = true
				break
	if not changed:
		return
	_last_shader_weather = values
	for m in mats_a:
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("wet", wet)
		m.set_shader_parameter("autumn", autumn)
		m.set_shader_parameter("leaf_drop", leaf_drop)
		m.set_shader_parameter("wind", wind)
		m.set_shader_parameter("blossom", blossom)
		m.set_shader_parameter("spring", spring)
	for m in mats_b:
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("wet", wet)
		m.set_shader_parameter("autumn", autumn)
		m.set_shader_parameter("leaf_drop", leaf_drop)
		m.set_shader_parameter("wind", wind)
		m.set_shader_parameter("blossom", blossom)
		m.set_shader_parameter("spring", spring)
	terrain.set_shader_parameter("snow", snow)
	terrain.set_shader_parameter("wet", wet)
	terrain.set_shader_parameter("snow_m", snow * 0.42)
	terrain.set_shader_parameter("ramp_soft", snow * 0.85)   # на снегу свет ложится плавно: сугробы объёмные, без «граней»
	terrain.set_shader_parameter("mud_m", wet * 0.24)
	terrain.set_shader_parameter("freeze", freeze_now)
	terrain.set_shader_parameter("rain", rain_now)
	blade.set_shader_parameter("snow", snow)
	blade.set_shader_parameter("dry", dry_now)
	blade.set_shader_parameter("wind", wind)
	water.set_shader_parameter("ice", ice)
	main.set_flood(flood)
	water.set_shader_parameter("rain", rain_now)

# --- core: сохранение (save.gd, раздел «weather») ---
const _SAVE_KEYS := ["next_change", "cloud", "precip", "fogv", "wind", "gust", "gust_target", "gust_timer", "wind_angle", "wind_angle_target", "temp", "snow", "wet", "autumn", "leaf_drop", "ice", "mist", "dew_k", "frost_k", "blossom", "t_cloud", "t_precip", "t_fog", "t_wind", "_hours_acc", "flood"]

func to_save() -> Dictionary:
	var d := {"kind": kind, "rng_state": rng.state}
	for k: String in _SAVE_KEYS:
		d[k] = float(get(k))
	return d

func from_save(d: Dictionary) -> void:
	kind = String(d.get("kind", kind))
	if d.has("rng_state"):
		rng.state = int(d["rng_state"])
	for k: String in _SAVE_KEYS:
		if d.has(k):
			set(k, float(d[k]))
# --- /core ---
