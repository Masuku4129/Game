extends SceneTree
## Лыжи: надеть/снять, скорость по снегу с лыжами и без, голая земля и лёд, запреты (плот, вода, лазание),
## вид на ногах и на спине, сохранение и миграция старого слота, кнопка HUD.
##   godot --headless --path . --script res://tests/ski_test.gd
var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var hero = main.hero
	var IT = preload("res://scripts/items.gd")
	_c(IT.DEF.has("skis") and not IT.DEF["skis"].has("wear") and IT.DEF["skis"].get("ski", false), "skis: предмет-инструмент, не слот")
	_c(IT.DEF["skis"].has("craft"), "skis: рецепт цел")
	# --- надеть / снять ---
	main.inv = {}
	hero.toggle_skis()
	_c(not main.skis_on, "без лыж в коробе надеть нельзя")
	main.inv = {"skis": 1}
	hero.land_t = 0.0
	hero.toggle_skis()
	_c(main.skis_on and hero.on_skis(), "надеты кнопкой")
	await process_frame
	await process_frame
	var ski_meshes := _ski_count(hero)
	_c(ski_meshes >= 4, "лыжи на ногах видны (%d)" % ski_meshes)
	hero.toggle_skis()
	_c(not main.skis_on, "сняты кнопкой")
	await process_frame
	await process_frame
	_c(_ski_count(hero) == 0 and _back_skis(hero) > 0, "сняты: на спине есть, на ногах нет")
	# --- скорость: снег, земля, лёд ---
	main.skis_on = false
	main.weather.snow = 1.0
	main.feet.snow_m = 0.85
	hero.on_ice = false
	var sd: float = main.feet.snow_depth(hero.position.x, hero.position.z)
	_c(sd > 0.15, "в мире есть снежный покров (%.2f)" % sd)
	for i in 3:
		await process_frame
	main.weather.snow = 1.0
	main.feet.snow_m = 0.85
	hero._update_sink(0.1)
	var slow_no: float = hero._sink_slow()
	var sink_no: float = hero.sink
	main.skis_on = true
	hero._update_sink(0.1)
	var slow_ski: float = hero._sink_slow()
	_c(slow_ski > slow_no * 1.15, "на снегу с лыжами быстрее: %.2f против %.2f" % [slow_ski, slow_no])
	_c(hero.sink < sink_no, "на лыжах вязнешь меньше")
	_c(hero.ski_speed() > 1.05 or main.forest_density(hero.position.x, hero.position.z) > 0.45, "ski_speed на снегу > 1 (%.2f)" % hero.ski_speed())
	var fd: float = main.forest_density(hero.position.x, hero.position.z)
	main.weather.snow = 0.0
	main.feet.snow_m = 0.0
	var bare: float = hero.ski_speed()
	_c(bare < 0.7, "без снега на лыжах медленно: %.2f" % bare)
	hero.on_ice = true
	_c(hero.ski_speed() < bare * 0.7, "на льду ещё хуже")
	hero.on_ice = false
	hero.moving = true
	_c(hero.ski_drain() > 0.0, "на голой земле лыжи тратят силы")
	hero.moving = false
	main.skis_on = false
	_c(is_equal_approx(hero.ski_speed(), 1.0), "без лыж множитель 1")
	# --- запреты ---
	hero.on_raft = true
	_c(hero._ski_block_reason() != "", "на плоту не надеть")
	main.skis_on = true
	hero._ski_tick(0.1)
	_c(not main.skis_on, "на плоту сами снимаются")
	hero.on_raft = false
	main.skis_on = true
	hero.depth = 0.8
	hero._ski_tick(0.1)
	_c(not main.skis_on, "в воде сами снимаются")
	hero.depth = 0.0
	hero.depth = 0.0
	main.skis_on = true
	main.inv = {}
	hero._ski_tick(0.1)
	_c(not main.skis_on, "потеряли лыжи — сняты")
	# --- сохранение ---
	main.inv = {"skis": 1}
	main.skis_on = true
	var d: Dictionary = main.to_save()
	_c(bool(d.get("skis_on", false)), "skis_on в сохранении")
	main.skis_on = false
	main.from_save(d)
	_c(main.skis_on, "skis_on загружен")
	var old: Dictionary = d.duplicate(true)
	old.erase("skis_on")
	old["worn"] = {"snow": "skis"}
	main.skis_on = false
	main.from_save(old)
	_c(main.skis_on and not main.worn.has("snow"), "старый слот «По снегу: лыжи» мигрирован")
	# --- HUD ---
	main.skis_on = false
	await create_timer(0.4).timeout
	var hud = main.hud
	_c(hud.ski_btn != null and hud.ski_btn.visible, "кнопка лыж видна с лыжами в коробе")
	_c(hud.ski_btn.caption == "Надеть лыжи", "подпись «Надеть лыжи»")
	hero.toggle_skis()
	await create_timer(0.4).timeout
	_c(hud.ski_btn.caption == "Снять лыжи", "подпись «Снять лыжи»")
	# кнопка не пересекается с остальными
	var r: Rect2 = Rect2(hud.ski_btn.get_global_rect())
	for b: Control in [main.act_btn, hud.use_btn, hud.throw_btn, hud.stick_btn, hud.bag_btn]:
		_c(not r.intersects(Rect2(b.get_global_rect())), "кнопка лыж не перекрывает " + b.name)
	print("ski_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)

func _ski_count(hero: Node) -> int:
	return hero.gear._ski_nodes.size() if hero.gear != null else 0

func _back_skis(hero: Node) -> int:
	var n := 0
	if hero.m_sk == null:
		return 0
	for c in hero.m_sk.get_children():
		if c is BoneAttachment3D and c.has_meta("ski_back") and not c.is_queued_for_deletion():
			n += 1
	return n
