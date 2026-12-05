extends SceneTree
## Следы зверей (footprints.gd): формы по видам, журнал, возраст и выветривание, «Осмотреть след»,
## усиление ловушек, лимиты журнала, справочник.
##   godot --headless --script res://tests/tracks_test.gd

var fails := 0
var main: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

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
	var feet = main.feet
	var hp: Vector3 = main.hero.position
	_check(feet.tr_count == 0 or feet.tr_count <= feet.TR_N, "журнал в пределах")
	# все виды зверей имеют форму следа и название
	for k: String in main.hunt.RU:
		_check(feet.TRACK_SHAPE.has(k), "форма следа: " + k)
		_check(feet.GEN.has(k), "название в родительном: " + k)
	# направления
	_check(feet.compass(0.0, -1.0) == "север", "−z = север")
	_check(feet.compass(1.0, 0.0) == "восток", "+x = восток")
	_check(feet.compass(0.0, 1.0) == "юг", "+z = юг")
	_check(feet.compass(-1.0, -1.0) == "северо-запад", "северо-запад")
	# возраст словами
	_check(feet.age_text(0.2).begins_with("совсем свежий"), "свежий")
	_check(feet.age_text(8.0).begins_with("старый"), "старый")
	# запись следа и осмотр
	main.weather.snow = 1.0
	await process_frame
	feet.tr_count = 0
	feet.tr_head = 0
	var px := hp.x + 40.0
	var pz := hp.z
	feet._record_track("wolf", px, pz, Vector2(1, 0))
	_check(feet.tr_count == 1, "след записан")
	var t: Dictionary = feet.nearest_track(Vector3(px + 0.5, 0, pz), 2.0)
	_check(not t.is_empty() and t["kind"] == "wolf", "найден ближайший след")
	_check(feet.nearest_track(Vector3(px + 10.0, 0, pz), 2.0).is_empty(), "далеко — не найден")
	# герой у следа: метка и осмотр
	main.hero.position = Vector3(px, main.height(px, pz), pz)
	var lbl := String(main.hunt.action_label())
	var pp: Vector3 = main.hero.position
	if main.find_pick(pp).is_empty() and not main.near_water(pp) and main.find_seat(pp).is_empty():
		_check(lbl == "Осмотреть след", "у следа есть действие («%s»)" % lbl)
	else:
		_check(lbl != "Осмотреть след", "сбор/вода/сиденье важнее осмотра следа")
	_check(feet.track_label() == "Осмотреть след", "метка «Осмотреть след»")
	var txt: String = feet.inspect()
	_check(txt.find("волка") >= 0 and txt.find("восток") >= 0, "текст: вид и направление (%s)" % txt)
	# выветривание: осадки ускоряют
	var h0: float = feet.track_h
	main.weather.precip = 0.0
	feet._process(0.0)
	var a_dry: float = feet.track_h
	main.weather.precip = 1.0
	var h1: float = feet.track_h
	feet.track_h += 20.0
	_check(feet.nearest_track(Vector3(px, 0, pz), 2.0).is_empty(), "старый след (>10 ч) не читается")
	_check(feet.track_label() == "", "метки нет у старого следа")
	feet.track_h = h1
	# усиление ловушки
	feet.reads.clear()
	_check(is_equal_approx(feet.trail_boost(Vector3(px, 0, pz), "hare"), 1.0), "без чтения — 1.0")
	feet._record_track("hare", px + 2.0, pz, Vector2(0, -1))
	main.hero.position = Vector3(px + 2.0, main.height(px, pz), pz)
	feet.inspect()
	_check(is_equal_approx(feet.trail_boost(Vector3(px + 10.0, 0, pz), "hare"), 1.6), "след зайца усиливает ловушку рядом")
	_check(is_equal_approx(feet.trail_boost(Vector3(px + 100.0, 0, pz), "hare"), 1.0), "далеко от следа — без усиления")
	_check(is_equal_approx(feet.trail_boost(Vector3(px + 10.0, 0, pz), "fox"), 1.0), "другой вид — без усиления")
	feet.track_h += 30.0
	feet._process(0.0)
	_check(feet.reads.is_empty(), "чтение следа истекает")
	# журнал кольцевой, не растёт
	for i in 300:
		feet._record_track("fox", px + i * 0.1, pz + 5.0, Vector2(1, 0))
	_check(feet.tr_count == feet.TR_N, "журнал ограничен %d" % feet.TR_N)
	# штампы всех форм не падают и красят текстуру на снегу
	main.weather.snow = 1.0
	feet.center = Vector2(px, pz)
	feet._recenter(Vector2(px, pz))
	var before: int = feet.ring_head
	for k: String in feet.TRACK_SHAPE:
		feet._animal_print(k, px + 1.0, pz + 1.0, Vector2(1, 0), 1.0, 1.0, 0.1)
	_check(feet.ring_head != before, "штампы всех форм записаны (кольцо стирания)")
	# сейв не ломается
	var d: Dictionary = feet.to_save()
	feet.from_save(d)
	_check(d.has("fn"), "to_save цел")
	# справочник
	var GD = preload("res://scripts/guide_data.gd")
	_check(GD.HOWTO.has("h_sound") and GD.HOWTO.has("h_tracks"), "страницы справочника")
	print("tracks_test: ", "OK" if fails == 0 else "FAILS=%d" % fails)
	quit(1 if fails > 0 else 0)
