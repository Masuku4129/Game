extends SceneTree
## Болезни и лечение (scripts/health.gd): простуда, обморожение, переохлаждение, перегрев, отравление,
## раны и заражение, ожог, недосып; лечение травами и отварами, повязкой; значки HUD, справочник,
## сохранение (в т.ч. старое без раздела и мусорные значения), творческий режим, смерть от болезни, сон.
##   godot --headless --path . --script res://tests/health_test.gd
var fails := 0
var checks := 0
var main: Node3D
var ail: Node

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _c(ok: bool, m: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _calm() -> void:
	## Спокойная погода и сухой, одетый по-осеннему герой на открытом месте.
	var w = main.weather
	w.temp = 8.0
	w.wind = 0.3
	w.wet = 0.0
	w.precip = 0.0
	main.hero.soaked = 0.0
	main.warmth = 0.7
	main.worn = {}
	main.injuries.clear()
	main.bleed = 0.0
	main.health = 1.0
	main.hunger = 0.9
	main.thirst = 0.9
	main.stamina = 1.0
	ail.reset()

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	ail = main.ail
	_c(ail != null and ail.get_script().resource_path.ends_with("health.gd"), "main.ail создан")
	var IT = preload("res://scripts/items.gd")
	for id in ["plantain", "chamomile", "hypericum", "chamomile_tea", "hypericum_tea"]:
		_c(IT.DEF.has(id), "предмет " + id)
		_c(IT.DEF[id].has("cure"), id + ": есть лечебное действие")
	_c(IT.DEF["chamomile_tea"]["craft"].has("chamomile") and IT.DEF["chamomile_tea"]["need"].has("mug"), "отвар ромашки варится в кружке")
	_t_state_free()
	_t_chill()
	_t_frost()
	_t_hypo_heat()
	_t_poison()
	_t_wounds()
	_t_burn_herbs()
	_t_fatigue_sleep()
	_t_death()
	_t_save()
	_t_chips_guide()
	_t_creative()
	_t_gather()
	await _t_inventory_use()
	await _t_loop_frames()
	print("health_test: проверок ", checks, ", провалов ", fails)
	quit(1 if fails > 0 else 0)

func _t_state_free() -> void:
	_calm()
	for i in 200:
		ail._step(5.0, -1.0)
	_c(not ail.any_active() and ail.move_k() >= 0.99, "в покое и сухим здоров")
	_c(ail.chips().is_empty(), "здоровому нет значков болезней")

func _t_chill() -> void:
	_calm()
	# промок на холоде, без огня: сначала «Знобит», потом простуда
	main.weather.temp = 3.0
	main.hero.soaked = 0.95
	var got_warn := false
	var sick_at := -1
	for i in 600:
		main.hero.soaked = 0.95
		ail._step(5.0, -1.0)
		if ail.chill_x >= 0.6 and ail.cold_t <= 0.0:
			got_warn = true
		if ail.cold_t > 0.0:
			sick_at = i
			break
	_c(got_warn, "простуде предшествует предупреждение «Знобит»")
	_c(sick_at >= 0, "после долгого холода в мокром можно простыть")
	_c(ail.is_sick() and ail.sick_sev() > 0.3, "простуда: тяжесть")
	var mk: float = ail.move_k()
	_c(mk < 1.0 and mk > 0.85, "простуда чуть замедляет, но не калечит (%.2f)" % mk)
	# тепло и сухость: идёт на убыль быстрее
	var t0: float = ail.cold_t
	_calm_keep_sick()
	for i in 20:
		ail._step(5.0, -1.0)
	var dry: float = t0 - ail.cold_t
	_c(dry >= 90.0, "простуда проходит со временем (%.0f)" % dry)
	# отвар и сон
	ail.cold_t = ail.COLD_LEN
	main.inv = {"chamomile_tea": 1}
	ail.cure("tea_chamomile")
	_c(ail.cold_t <= ail.COLD_LEN * 0.5 + 0.1, "ромашковый отвар вдвое сокращает простуду")
	ail.cold_t = ail.COLD_LEN
	ail.on_sleep(8.0, 1.0)
	_c(ail.cold_t < ail.COLD_LEN * 0.55, "сон в тёплой избе лечит простуду (%.0f)" % ail.cold_t)
	# у огня и в укрытии простуда не начинается
	_calm()
	main.weather.temp = 3.0
	main.survival.fire = 0.3
	main.survival.sheltered = true
	for i in 300:
		main.hero.soaked = 0.95
		ail._step(5.0, -1.0)
	_c(ail.chill_x == 0.0 and ail.cold_t <= 0.0, "у огня в укрытии не простудиться")
	main.survival.fire = 0.0
	main.survival.sheltered = false

func _calm_keep_sick() -> void:
	var t: float = ail.cold_t
	_calm()
	ail.cold_t = t

func _t_frost() -> void:
	_calm()
	main.weather.temp = -24.0
	main.weather.wind = 0.6
	main.warmth = 0.6
	for i in 60:
		main.warmth = 0.6
		ail._step(5.0, -1.0)
	_c(ail.frost_x > 0.5, "мороз без одежды: обморожение растёт (%.2f)" % ail.frost_x)
	_c(ail.move_k() < 0.93, "обморожение снижает скорость (%.2f)" % ail.move_k())
	_c(ail.dexterity() < 0.9, "и ловкость")
	var found := false
	for ch: Array in ail.chips():
		if ch[2] == "frost":
			found = true
	_c(found, "значок обморожения")
	# полностью одетый — не обмораживается
	_calm()
	main.weather.temp = -24.0
	main.weather.wind = 0.6
	main.worn = {"head": "fur_hat", "body": "fur_coat", "hands": "fur_mittens", "feet": "fur_boots", "legs": "fur_pants"}
	for i in 120:
		main.warmth = 0.6
		ail._step(5.0, -1.0)
	_c(ail.frost_x < 0.05, "в мехе и рукавицах мороз не страшен (%.2f)" % ail.frost_x)
	# у огня проходит
	_calm()
	ail.frost_x = 0.9
	main.weather.temp = -24.0
	main.survival.fire = 0.3
	for i in 60:
		ail._step(5.0, -1.0)
	_c(ail.frost_x < 0.5, "у огня обморожение отступает (%.2f)" % ail.frost_x)
	main.survival.fire = 0.0
	# при ясной мягкой погоде — нет
	_calm()
	for i in 100:
		ail._step(5.0, -1.0)
	_c(ail.frost_x == 0.0, "тепло: обморожения нет")

func _t_hypo_heat() -> void:
	_calm()
	for i in 80:
		main.warmth = 0.05
		ail._step(5.0, -1.0)
	_c(ail.hypo_on(), "переохлаждение при пустом «Тепле» (%.2f)" % ail.hypo_x)
	_c(ail.death_cause() == "hypothermia", "подпись смерти: переохлаждение")
	main.warmth = 0.8
	for i in 200:
		ail._step(5.0, -1.0)
	_c(ail.hypo_x < 0.1, "согрелся — прошло")
	# перегрев
	_calm()
	main.weather.temp = 31.0
	main.worn = {"body": "fur_coat"}
	for i in 140:
		ail._step(5.0, -1.0)
	_c(ail.heat_x > 0.4, "жара в меховой парке: перегрев (%.2f)" % ail.heat_x)
	var th: float = main.thirst
	_c(th < 0.9, "перегрев иссушает")
	main.hero.depth = 0.8
	for i in 100:
		ail._step(5.0, -1.0)
	main.hero.depth = 0.0
	_c(ail.heat_x < 0.2, "в воде остыл")
	_calm()
	main.weather.temp = 12.0
	for i in 100:
		ail._step(5.0, -1.0)
	_c(ail.heat_x == 0.0, "умеренно: перегрева нет")

func _t_poison() -> void:
	_calm()
	main.health = 0.6
	ail.on_poisoned(0.6)
	_c(ail.poison_t > 0.0 and ail.poison >= 0.6, "отравление запущено")
	var h0: float = main.health
	for i in 60:
		ail._step(5.0, -1.0)
	_c(main.health < h0, "отравление слабит")
	ail.on_drink()
	var before: float = ail.poison_t
	ail.cure("tea_chamomile")
	_c(ail.poison_t < before * 0.5, "отвар ромашки гасит отравление")
	# отравление само не убивает
	_calm()
	main.health = 0.12
	ail.on_poisoned(1.0, true)
	for i in 800:
		ail._step(5.0, -1.0)
	_c(main.health >= ail.POISON_FLOOR - 0.001, "отравление одно не убивает (%.2f)" % main.health)
	# связка с «несвежим»: отрицательное здоровье у еды
	_calm()
	main.inv = {"fish_raw": 1}
	var inv = main.inventory
	inv.sel = "fish_raw"
	main.preserve.sync()
	inv._use()
	_c(ail.poison_t > 0.0 and ail.poison >= 0.15, "сырая рыба: отравление через inventory (%.2f)" % ail.poison)

func _t_wounds() -> void:
	# грязная рана без повязки загнаивается, с повязкой — нет
	var inf_cnt := 0
	for trial in 3:
		_calm()
		main.injuries["рана: рука"] = 200.0
		ail.on_hurt("рука", "wolf")
		for i in 600:
			main.injuries["рана: рука"] = 200.0
			ail._step(5.0, -1.0)
			if ail.infect > 0.0:
				inf_cnt += 1
				break
	_c(inf_cnt == 3, "рана без повязки загнаивается (%d/3)" % inf_cnt)
	_calm()
	main.injuries["рана: рука"] = 200.0
	ail.on_hurt("рука", "wolf")
	ail.on_dressed()
	for i in 600:
		main.injuries["рана: рука"] = 200.0
		ail._step(5.0, -1.0)
	_c(ail.infect == 0.0, "перевязанная рана не загнаивается")
	# bandage через main (повязка в коробе)
	_calm()
	main.injuries["рана: нога"] = 100.0
	ail.on_hurt("нога", "boar")
	main.inv = {"bandage": 1}
	main.bandage()
	_c(float(ail.wage.get("рана: нога", 0.0)) < 0.0, "main.bandage() перевязывает рану для болезней")
	# заражение: растёт, ранит, лечится зверобоем, смерть при запущенном
	_calm()
	ail.infect = 0.5
	main.injuries["рана: рука"] = 200.0
	ail.wage["рана: рука"] = 700.0
	var h0: float = main.health
	for i in 40:
		main.injuries["рана: рука"] = 200.0
		ail.wage["рана: рука"] = 700.0
		ail._step(5.0, -1.0)
	_c(ail.infect > 0.5 and main.health < h0, "нелеченое заражение растёт и бьёт по здоровью")
	ail.cure("tea_hypericum")
	_c(ail.infect < 0.3, "зверобойный отвар сбивает заражение (%.2f)" % ail.infect)
	_c(float(ail.wage["рана: рука"]) < 0.0, "и обрабатывает рану")
	# рана зажила — болезнь отступает
	main.injuries.clear()
	for i in 400:
		ail._step(5.0, -1.0)
	_c(ail.infect == 0.0, "рана зажила: воспаление спало")
	_calm()
	_c(ail.wage.is_empty(), "зажившие раны забыты")

func _t_burn_herbs() -> void:
	_calm()
	main.injuries["ожог"] = 30.0
	var ids := []
	for ch: Array in ail.chips():
		ids.append(ch[2])
	_c("burn" in ids, "ожог — значок")
	_c(ail.can_use("plantain") == "", "подорожник к ожогу — можно")
	ail.cure("plantain")
	_c(float(main.injuries["ожог"]) <= 6.0, "подорожник унимает ожог")
	_calm()
	_c(ail.can_use("plantain") != "", "здоровому подорожник не тратится")
	_c(ail.can_use("chamomile") != "" and ail.can_use("hypericum") != "", "и ромашка, и зверобой")
	ail.cold_t = 600.0
	_c(ail.can_use("chamomile") == "", "больному ромашка нужна")
	ail.cure("chamomile")
	_c(ail.cold_t < 600.0, "ромашка сырой помогает слабо")
	_calm()
	main.injuries["рана: рука"] = 50.0
	_c(ail.can_use("hypericum") == "", "зверобой для раны")

func _t_fatigue_sleep() -> void:
	_calm()
	ail.awake_h = 30.0
	_c(ail.fatigue() > 0.5 and ail.move_k() < 0.97, "недосып замедляет")
	var found := false
	for ch: Array in ail.chips():
		if ch[2] == "drowsy":
			found = true
	_c(found, "значок недосыпа")
	main.stamina = 0.5
	ail.on_sleep(8.0, 0.8)
	_c(ail.awake_h < 18.0, "сон снимает недосып (%.1f)" % ail.awake_h)
	# перемотка сна без окружающей погоды: экстремум не ломает
	main.weather.temp = -24.0
	ail.on_sleep(8.0, 0.4)
	_c(ail.frost_x <= 0.0 + 1.0, "сон при морозе не падает")

func _t_death() -> void:
	_calm()
	ail.infect = 0.9
	main.health = 0.0
	main._die("")
	_c(main.dead_lbl.text.contains("заражение"), "подпись смерти от заражения: " + main.dead_lbl.text.replace("\n", " / "))
	main.hero.state = "walk"
	_calm()
	main.health = 0.0
	ail.poison = 0.8
	ail.poison_t = 500.0
	main._die("")
	_c(main.dead_lbl.text.contains("отравление"), "подпись смерти от отравления")
	main.hero.state = "walk"
	_calm()
	main._die("wolf")
	_c(main.dead_lbl.text.contains("волки"), "смерть от зверя не затронута")
	main.hero.state = "walk"
	# умерший: болезни не тикают, респавн чистит
	ail.infect = 0.9
	ail.cold_t = 500.0
	main.hero.state = "dead"
	var before: float = ail.infect
	ail.tick(1.0)
	_c(ail.infect == before, "мёртвый герой не болеет дальше")
	main._respawn()
	_c(not ail.any_active() and ail.awake_h == 0.0, "после возрождения здоров")
	main.hero.state = "walk"

func _t_save() -> void:
	_calm()
	ail.cold_t = 777.0
	ail.frost_x = 0.4
	ail.infect = 0.3
	ail.poison_t = 400.0
	ail.poison = 0.5
	ail.awake_h = 12.5
	main.injuries["рана: рука"] = 50.0
	ail.wage["рана: рука"] = 33.0
	var d: Dictionary = ail.to_save()
	var js: Variant = JSON.parse_string(JSON.stringify(d))
	ail.reset()
	ail.from_save(js)
	_c(absf(ail.cold_t - 777.0) < 0.1 and absf(ail.frost_x - 0.4) < 0.01 and absf(ail.infect - 0.3) < 0.01, "сохранение: значения")
	_c(absf(ail.poison_t - 400.0) < 0.1 and absf(ail.awake_h - 12.5) < 0.01 and absf(float(ail.wage["рана: рука"]) - 33.0) < 0.1, "сохранение: яд, бодрствование, раны")
	# старое сохранение без раздела — здоров
	ail.from_save({})
	_c(not ail.any_active() and ail.wage.is_empty(), "пустой раздел: здоров")
	# мусор
	ail.from_save({"cold_t": 1e9, "frost": -4, "infect": 7, "poison": 5.0, "poison_t": 0, "awake_h": 1e6, "wage": "x", "wdirty": 3})
	_c(ail.cold_t <= ail.COLD_LEN and ail.frost_x == 0.0 and ail.infect <= 1.0 and ail.poison == 0.0 and ail.awake_h <= 72.0, "мусорные значения зажаты")
	# болезнь при загрузке: шаг не падает, раны синхронизируются
	ail.from_save({"wage": {"рана: голова": 5.0}, "infect": 0.4})
	main.injuries.clear()
	ail._step(1.0, -1.0)
	_c(not ail.wage.has("рана: голова"), "рана из сохранения без injuries забыта")
	# полный круг через saver main
	ail.cold_t = 321.0
	var snap: Dictionary = main.saver.snapshot()
	_c(snap.has("health") and absf(float(snap["health"]["cold_t"]) - 321.0) < 0.1, "раздел «health» в save.json")
	ail.reset()
	ail.from_save(snap["health"])
	_c(absf(ail.cold_t - 321.0) < 0.1, "загрузка раздела")

func _t_chips_guide() -> void:
	var hud_src := FileAccess.get_file_as_string("res://scripts/hud_rings.gd")
	var ids := ["sick", "frost", "hypo", "heat", "poison", "infect", "burn", "drowsy"]
	for id in ids:
		_c(hud_src.contains('"%s"' % id), "значок в кружке HUD: " + id)
	_calm()
	ail.cold_t = 900.0
	ail.frost_x = 0.5
	ail.hypo_x = 0.6
	ail.heat_x = 0.5
	ail.poison_t = 100.0
	ail.poison = 0.5
	ail.infect = 0.4
	main.injuries["ожог"] = 20.0
	ail.awake_h = 33.0
	var cs: Array = ail.chips()
	_c(cs.size() == 8, "все 8 значков одновременно (%d)" % cs.size())
	var seen := {}
	for ch: Array in cs:
		_c(ch.size() == 4 and ch[2] in ids and float(ch[3]) >= 0.0 and float(ch[3]) <= 1.0, "значок %s корректен" % ch[0])
		_c(not seen.has(ch[2]), "id не повторяются: " + String(ch[2]))
		seen[ch[2]] = true
	# в survival нет дубля «Мёрзнете» при переохлаждении
	main.warmth = 0.1
	main.survival._chips()
	var cold_dup := 0
	for ch: Array in main.survival.chips:
		if ch[2] == "cold":
			cold_dup += 1
	_c(cold_dup == 0, "«Мёрзнете» не дублирует «Переохлаждение»")
	var hp := 0
	for ch: Array in main.survival.chips:
		if ch[2] == "hypo":
			hp += 1
	_c(hp == 1, "переохлаждение в общем списке")
	_calm()
	var GD = preload("res://scripts/guide_data.gd")
	_c(GD.HOWTO.has("h_health") and GD.HOWTO["h_health"][0] == "Болезни и лечение", "справочник: «Болезни и лечение»")
	_c(GD.HOWTO.has("h_herbs") and GD.HOWTO["h_herbs"][0] == "Лекарственные травы", "справочник: «Лекарственные травы»")
	for id in ["plantain", "chamomile", "hypericum"]:
		_c(GD.SRC.has(id) and GD.USE.has(id), "справочник: " + id)
	var ICONS = preload("res://scripts/icons.gd")
	for id in ["plantain", "chamomile", "hypericum", "chamomile_tea", "hypericum_tea", "h_health", "h_herbs"]:
		_c(ICONS.tex(id) != null, "значок " + id)

func _t_creative() -> void:
	_calm()
	ail.cold_t = 500.0
	ail.infect = 0.5
	main.creative_mode = true
	ail.tick(1.0)
	_c(not ail.any_active(), "творческий режим: болезни сняты")
	_c(ail.chips().is_empty() and ail.move_k() == 1.0, "творческий: нет значков и штрафов")
	ail.on_poisoned(1.0)
	ail.on_hurt("рука", "wolf")
	_c(ail.poison_t == 0.0 and ail.wage.is_empty(), "творческий: яд и раны не копятся")
	main.weather.temp = -24.0
	for i in 40:
		ail.tick(5.0)
	_c(ail.frost_x == 0.0, "творческий: мороз не берёт")
	main.creative_mode = false

func _t_gather() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var got := {}
	for i in 600:
		var r: String = ail.gather_bonus(rng)
		_c(r == "" or r in ["plantain", "chamomile", "hypericum"], "сбор: допустимый id")
		got[r] = true
	if main.weather.season_index() == 1:
		_c(got.size() == 1 and got.has(""), "зимой лекарственных трав нет")
	else:
		_c(got.size() >= 2, "в тёплый сезон попадаются травы (%s)" % str(got.keys()))

func _t_inventory_use() -> void:
	_calm()
	var inv = main.inventory
	main.injuries["ожог"] = 30.0
	main.inv = {"plantain": 2}
	inv.sel = "plantain"
	inv._use()
	await process_frame
	_c(float(main.injuries.get("ожог", 0.0)) <= 6.0 and int(main.inv.get("plantain", 0)) == 1, "inventory: подорожник применён и потрачен")
	_calm()
	inv.sel = "plantain"
	inv._use()
	_c(int(main.inv.get("plantain", 0)) == 1, "inventory: здоровому подорожник не тратится")
	_calm()
	ail.cold_t = 1000.0
	main.inv = {"chamomile_tea": 1}
	inv.sel = "chamomile_tea"
	inv._use()
	_c(ail.cold_t <= 520.0 and int(main.inv.get("chamomile_tea", 0)) == 0, "inventory: отвар выпит, простуда сокращена (%.0f)" % ail.cold_t)
	# повязка/мазь через inventory._cure("wound")
	_calm()
	main.injuries["рана: рука"] = 50.0
	ail.wage["рана: рука"] = 100.0
	main.inv = {"poultice": 1}
	inv.sel = "poultice"
	inv._use()
	_c(float(ail.wage.get("рана: рука", 0.0)) < 0.0, "inventory: припарка обрабатывает рану")
	# старые лечения не сломаны
	_calm()
	main.injuries["перелом ноги"] = 96.0
	main.inv = {"splint": 1}
	inv.sel = "splint"
	inv._use()
	_c(float(main.injuries.get("перелом ноги", 99.0)) <= 36.0, "inventory: шина работает по-прежнему")
	_calm()

func _t_loop_frames() -> void:
	# живой цикл: survival → ail без ошибок, значки доходят до HUD
	_calm()
	ail.cold_t = 800.0
	ail.infect = 0.2
	main.injuries["рана: рука"] = 60.0
	for i in 40:
		await process_frame
	var ids := []
	for ch: Array in main.survival.chips:
		ids.append(ch[2])
	_c("sick" in ids, "значок простуды в списке survival (%s)" % str(ids))
	_c(main.hud.rings.states.size() > 0, "HUD получил состояния")
	_calm()
