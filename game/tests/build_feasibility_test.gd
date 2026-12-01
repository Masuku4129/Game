extends SceneTree
## Все постройки выживания: каждый материал добываем (источник или рецепт), единица влезает в короб,
## и полная стройка реально проходит через площадку несколькими ходками (с лимитом веса короба).
##   godot --headless --path . --script res://tests/build_feasibility_test.gd
var fails := 0
func _initialize() -> void:
	call_deferred("_run")
func _c(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
func _sources() -> Dictionary:
	var got := {}
	var re := RegEx.new()
	re.compile("(?:_give|give|add_item|_record_resource|_grant|give_item|drop_item)\\(\\s*\"(\\w+)\"")
	var re2 := RegEx.new()
	re2.compile("inv\\[\"(\\w+)\"\\]\\s*=\\s*[^=]*\\+")
	var d := DirAccess.open("res://scripts")
	for f: String in d.get_files():
		if not f.ends_with(".gd"):
			continue
		var t := FileAccess.get_file_as_string("res://scripts/" + f)
		for r in re.search_all(t):
			got[r.get_string(1)] = f
		for r in re2.search_all(t):
			got[r.get_string(1)] = f
	for k: String in ["berry", "twig", "flint", "pebble", "mushroom"]:
		got[k] = "pickables"
	return got
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	var camp = m.camp
	var IT = preload("res://scripts/items.gd")
	m.creative_mode = false
	var src := _sources()
	var cap: float = m.inventory.capacity()
	print("ёмкость короба: %.1f кг" % cap)
	for t: String in camp.DEFS:
		if t == "snow_shelter":
			continue
		var d: Dictionary = camp.DEFS[t]
		var need: Dictionary = d["need"] if t == "cabin" else d.get("cost", {})
		var kg := 0.0
		var line := ""
		for id: String in need:
			var wt := float(IT.DEF.get(id, {}).get("w", 0.3))
			var craftable: bool = IT.DEF.has(id) and (IT.DEF[id] as Dictionary).has("craft")
			_c(IT.DEF.has(id) or id in ["twig", "pebble", "flint", "firewood", "spruce_twigs", "log"], "%s: материал «%s» не описан в items" % [t, id])
			_c(id == "log" or craftable or src.has(id), "%s: материал «%s» нечем добыть (нет источника и рецепта)" % [t, id])
			if id != "log":
				_c(wt <= cap, "%s: единица «%s» (%.1f кг) не влезает в короб" % [t, id, wt])
				kg += wt * float(need[id])
			line += " %s×%d(%.1f)" % [id, int(need[id]), wt]
		print("%-13s вес без брёвен %.1f кг, ходок ≈ %d:%s" % [t, kg, int(ceil(kg / (cap * 0.8))), line])
	# сквозная симуляция: площадка → ходки с лимитом → «Строить» (все постройки площадочного типа и изба)
	for t: String in camp.SITE_TYPES + ["cabin"]:
		var need2: Dictionary = camp.DEFS[t]["need"] if t == "cabin" else camp.DEFS[t]["cost"]
		var s: Dictionary = camp.place(t, m.hero.position + Vector3(10 + float(camp.SITE_TYPES.find(t)) * 6.0, 0, 8), 0.0, {"stage": "site", "have": {}})
		m.inv = {}
		var trips := 0
		var guard := 0
		while not camp.site_ready(s) and guard < 80:
			guard += 1
			m.inv = {}
			# в короб кладём недостающее, пока влезает
			for id2: String in need2:
				if id2 == "log":
					continue
				var miss: int = int(need2[id2]) - int((s["have"] as Dictionary).get(id2, 0))
				while miss > 0 and m.inventory.can_add(id2):
					m.inventory.add_item(id2, 1)
					miss -= 1
			for id3: String in need2:
				camp.deposit_res(s, id3)
			if need2.has("log"):
				var ml: int = int(need2["log"]) - int((s["have"] as Dictionary).get("log", 0))
				if ml > 0:
					camp.deposit_item(s, "log", ml)
			trips += 1
		_c(camp.site_ready(s), "%s: стройка не набирается ходками (%d)" % [t, trips])
		# меню стройки открывается и показывает все строки (падение панели оставляло её пустой)
		camp.ui.open_site(s)
		await process_frame
		await process_frame
		var shown := 0
		for ch in camp.ui.rows_box.get_children():
			if not ch.is_queued_for_deletion():
				shown += 1
		var want_rows: int = (camp.ui._fn.call()["rows"] as Array).size()
		_c(shown == want_rows and shown >= need2.size() + 2, "%s: меню стройки пустое/неполное (%d из %d строк)" % [t, shown, want_rows])
		camp.ui.close_panel()
		print("  %-13s набрана за %d ходок(и)" % [t, trips])
		camp.start_building(s)
		_c(not camp.small_site(s) and String(s.get("stage", "")) != "site", "%s: «Строить» не сработало" % t)
	quit(1 if fails > 0 else 0)
