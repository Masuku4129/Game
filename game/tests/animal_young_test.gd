extends SceneTree
## Выводки зверей (headless): godot --headless --script res://tests/animal_young_test.gd
## Детёныши весной и летом, не зимой; не более YOUNG_CAP; мельче матери; идут за ней; не нападают;
## сохранение и загрузка; к зиме вырастают.

var fails := 0
var main: Node3D

func ok(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		fails += 1
		print("FAIL ", msg)

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var f := FileAccess.open("user://pending_world_seed.txt", FileAccess.WRITE)
	f.store_string("1012970336")
	f.close()
	call_deferred("_run")

func _moms(kind: String, n: int, tag: String) -> Array:
	var out := []
	var base: Vector3 = main.hero.position + Vector3(40, 0, 40)
	for i in n:
		out.append(main.animals._spawn(kind, base + Vector3(i * 4, 0, 0), 1.0, 777, "chunk:%s:herd:%d" % [tag, i]))
	return out

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 8000:
		await process_frame
		w += 1
	ok(main.boot_done, "мир загружен")
	var an = main.animals
	var base_young: int = an.young_count()

	# зима: выводков нет
	main.day_count = 15
	var m0 := _moms("roe", 6, "win")
	for i in 4:
		an._chunk_young("win%d" % i, 1000 + i, m0)
	ok(an.young_count() == base_young, "зимой детёнышей нет")

	# весна: выводки есть, у косули и кабана — узор выводка
	main.day_count = 30
	var moms := _moms("roe", 8, "sp")
	for i in 5:
		an._chunk_young("sp%d" % i, 2000 + i * 31, moms)
	var yn: int = an.young_count() - base_young
	ok(yn >= 1, "весной есть детёныши (%d)" % yn)
	ok(an.young_count() <= an.YOUNG_CAP, "не более %d детёнышей в мире (%d)" % [an.YOUNG_CAP, an.young_count()])
	var y = null
	for a in an.list:
		if a.young and a.kind == "roe":
			y = a
			break
	ok(y != null, "есть детёныш косули")
	if y != null:
		ok(y.mother != null and y.mother.kind == "roe", "у детёныша есть мать")
		ok(y.scale_k < y.mother.scale_k * 0.7, "детёныш мельче матери (%.2f < %.2f)" % [y.scale_k, y.mother.scale_k])
		ok(not y.male and not y.mother.male, "мать — самка")
		ok(y.group == y.mother.group, "детёныш в группе матери")
		var mats := 0
		for mi in y.find_children("*", "MeshInstance3D", true, false):
			if (mi as MeshInstance3D).material_override != null:
				mats += 1
		ok(mats > 0, "окраска выводка применена (пятна)")
		ok(y.hp_left == 1, "детёныш слабее (1 ед. здоровья)")
		# следует за матерью
		var near_n := 0
		for i in 16:
			y._new_wander()
			if y.target.distance_to(y.mother.position) < 6.0:
				near_n += 1
		ok(near_n >= 11, "цель детёныша рядом с матерью (%d из 16)" % near_n)

	# предельное число: много самок — не больше предела
	var wolves := _moms("wolf", 10, "capw")
	var boars := _moms("boar", 10, "capb")
	for i in 10:
		an._chunk_young("cap%d" % i, 3000 + i * 17, wolves + boars)
	ok(an.young_count() <= an.YOUNG_CAP, "предел держится при множестве самок (%d)" % an.young_count())

	# хищный детёныш не охотится и не бросается на человека
	var pw = null
	var wm: Node3D = _moms("wolf", 1, "pup")[0]
	pw = an._spawn("wolf", wm.position + Vector3(2, 0, 0), 0.4, 777, "chunk:pup:young:0")
	pw.make_young(wm, 0.0)
	if pw != null:
		pw.prey = null
		pw.state = "wander"
		pw._hunt_choice(1.0, 100.0, true)
		ok(pw.prey == null and pw.state == "wander", "детёныш хищника не охотится")

	# сохранение: детёныш и мать
	var sv: Dictionary = an.to_save()
	var saved_young := 0
	var with_mother := 0
	for e: Dictionary in sv["list"]:
		if e.get("young", false):
			saved_young += 1
			if e.has("mother"):
				with_mother += 1
	ok(saved_young == an.young_count(), "в сохранение попали все детёныши (%d)" % saved_young)
	ok(with_mother == saved_young, "у каждого сохранён id матери")
	var json_back = JSON.parse_string(JSON.stringify(sv))
	ok(json_back != null and (json_back["list"] as Array).size() == (sv["list"] as Array).size(), "сохранение переживает JSON")

	# загрузка: убираем детёнышей одного участка и восстанавливаем из сохранённого
	var key_to := ""
	var before_n := 0
	for a in an.list:
		if a.young and String(a.world_id).begins_with("chunk:sp"):
			key_to = String(a.world_id).split(":")[1]
			break
	if key_to != "":
		var gone := []
		for a in an.list:
			if a.young and String(a.world_id).begins_with("chunk:%s:" % key_to):
				gone.append(a)
		before_n = gone.size()
		for a in gone:
			an.list.erase(a)
			if an.groups.has(a.group):
				(an.groups[a.group] as Array).erase(a)
			a.queue_free()
		an.pending_saved_animals.clear()
		for e: Dictionary in json_back["list"]:
			an.pending_saved_animals[String(e["id"])] = e
		an._restore_pending_chunk_animals(key_to)
		var back := 0
		var linked := 0
		for a in an.list:
			if a.young and String(a.world_id).begins_with("chunk:%s:" % key_to):
				back += 1
				if a.mother != null and is_instance_valid(a.mother):
					linked += 1
		ok(back == before_n and back > 0, "детёныши восстановлены после загрузки (%d из %d)" % [back, before_n])
		ok(linked == back, "связь с матерью восстановлена")

	# к зиме вырастают
	if pw != null:
		var sk0: float = pw.scale_k
		pw.mature()
		ok(not pw.young and pw.scale_k > sk0 * 1.5, "к зиме детёныш вырастает (%.2f -> %.2f)" % [sk0, pw.scale_k])
	print("ANIMAL_YOUNG_TEST fails=", fails)
	quit(1 if fails > 0 else 0)
