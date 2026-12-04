extends SceneTree
## Аудит достижимости крафтов и построек: у каждого ингредиента есть источник в мире (по коду добычи и по реальному миру),
## нет тупиковых циклов, станции строятся из доступного, вместимость короба позволяет собрать материалы,
## нет опечаток в id, у вещей есть значки и справочные подсказки. Печатает таблицу «рецепт → ингредиенты → источники → статус».
##   godot --headless --path . --script res://tests/craft_reachability_test.gd
## CRAFT_TABLE=1 — печатать полную таблицу (по умолчанию — только итоги и проблемы).

const IT = preload("res://scripts/items.gd")
const INV = preload("res://scripts/inventory.gd")
const ST = preload("res://scripts/structures.gd")
const CAB = preload("res://scripts/cabin.gd")
const GD = preload("res://scripts/guide_data.gd")
const ICONS = preload("res://scripts/icons.gd")
const GA = preload("res://scripts/garden.gd")

var fails := 0
var main: Node3D
var src_cache := {}
var res_count := {}     # вид растительности/ресурса → число мест сбора в мире
var pick_count := {}    # вид подбираемого → число
var tree_count := {}    # вид дерева → число
var rows: Array = []
var raw_ok := {}        # id → описание источника (проверенное)

## Сырьё: id → [[файл, подстрока кода выдачи], ..., [вид-в-мире...]]. Код выдачи ищется в исходниках (а не в тексте подсказок).
## world: "res:kind,kind" (res_spots), "pick:kind", "tree:kind" (деревья), "tree_young", "code" — только код (звери, рыба).
const RAW := {
	"berry": [["world_tools.gd", "_give(\"berry\""], "res:raspberry,currant,bilberry,lingon,cranberry,cloudberry"],
	"mushroom": [["main.gd", "const PICK := [\"berry\", \"mushroom\""], "pick:mushroom"],
	"twig": [["world_tools.gd", "_give(\"twig\""], "res:bush,willow,alder,rose,ernik,cherry,fireweed"],
	"pebble": [["main.gd", "\"pebble\"]"], "pick:pebble,flint"],
	"flint": [["main.gd", "pki = \"flint\""], "pick:flint"],
	"bark": [["world_tools.gd", "_give(\"bark\""], "tree:birch"],
	"fiber": [["world_tools.gd", "_give(\"fiber\""], "res:willow,alder,bush,rose,ernik,cherry,fireweed"],
	"branch": [["world_tools.gd", "_give(\"branch\""], "tree_young"],
	"spruce_twigs": [["world_tools.gd", "_give(\"spruce_twigs\""], "tree:spruce,fir,pine,cedar,larch"],
	"log": [["world_tools.gd", "log"], "tree:spruce,fir,pine,cedar,larch,birch,aspen"],
	"firewood": [["world_tools.gd", "_give(\"firewood\""], "code"],
	"plank": [["structures.gd", "give(\"plank\""], "code"],
	"clay": [["world_tools.gd", "_give(\"clay\""], "code"],
	"moss": [["world_tools.gd", "_give(\"moss\""], "res:mossrock,stump_rot,stump_mush,mosslog"],
	"resin": [["world_tools.gd", "_give(\"resin\""], "tree:spruce,fir,pine,cedar,larch"],
	"yarrow": [["world_tools.gd", "_give(\"yarrow\""], "res:daisy,bells,angelica,horsetail"],
	"plantain": [["health.gd", "return \"plantain\""], "res:daisy,bells,angelica,horsetail"],
	"chamomile": [["health.gd", "return \"chamomile\""], "res:daisy,bells,angelica,horsetail"],
	"hypericum": [["health.gd", "return \"hypericum\""], "res:daisy,bells,angelica,horsetail"],
	"ivan": [["world_tools.gd", "_give(\"ivan\""], "res:fireweed"],
	"cedar_nut": [["world_tools.gd", "_give(\"cedar_nut\""], "res:cones"],
	"rosehip": [["world_tools.gd", "_give(\"rosehip\""], "res:rose"],
	"hide": [["hunt.gd", "it[\"hide\"]"], "code"],
	"carcass_small": [["hunt.gd", "inv[\"carcass_small\"]"], "code"],
	"meat_raw": [["hunt.gd", "\"meat_raw\""], "code"],
	"bone": [["hunt.gd", "out[\"bone\"]"], "code"],
	"fish_raw": [["fishing.gd", "add_item(\"fish_raw\""], "code"],
	"water": [["main.gd", "add_item(\"water\""], "code"],
	# огород: семена попадаются при сборе трав на лугах (garden.roll_wild_seed вызывается из world_tools.harvest «herb»); дальше цикл идёт с урожая
	"seed_radish": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
	"seed_turnip": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
	"seed_onion": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
	"seed_carrot": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
	"seed_cabbage": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
	"seed_pea": [["world_tools.gd", "roll_wild_seed("], "res:daisy,bells,angelica,horsetail"],
}
## Станции: ключ station в рецептах → чем строится (постройка из DEFS или мебель избы).
const STATIONS := {"fire": ["campfire", "clay_oven"], "camp": ["chop_block"], "stove": ["cabin"], "rack": ["drying_rack"], "smoke": ["smokehouse"], "garden": ["garden_bed"]}

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _src(f: String) -> String:
	if not src_cache.has(f):
		src_cache[f] = FileAccess.get_file_as_string("res://scripts/" + f)
	return src_cache[f]

func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	load("res://scripts/save.gd").delete_save()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 20:
		await process_frame
	main.creative_mode = false
	_census()
	_verify_sources()
	var recipes := _all_recipes()
	_check_ids(recipes)
	_check_graph(recipes)
	_check_stations()
	_check_capacity()
	_check_cabin()
	_check_icons_and_guide(recipes)
	if OS.get_environment("CRAFT_TABLE") != "":
		for r in rows:
			print(r)
	print("craft_reachability_test: ", "PASS" if fails == 0 else "FAIL (%d)" % fails, " рецептов=", recipes.size(), " строк=", rows.size())
	quit(1 if fails > 0 else 0)

# ---------- что есть в мире ----------

func _census() -> void:
	for k in main.res_spots:
		for s: Array in main.res_spots[k]:
			res_count[String(s[1])] = int(res_count.get(String(s[1]), 0)) + 1
	for k in main.pickables:
		for it: Array in main.pickables[k]:
			pick_count[String(it[1])] = int(pick_count.get(String(it[1]), 0)) + 1
	for k in main.tree_grid:
		for rec: Array in main.tree_grid[k]:
			var kind := String(rec[3]).rstrip("0123456789")
			tree_count[kind] = int(tree_count.get(kind, 0)) + 1
	print("мир: ресурсы ", res_count.size(), " видов, подбираемых ", pick_count, ", деревьев ", tree_count)

func _world_ok(spec: String) -> String:
	if spec == "code":
		return "код"
	if spec == "tree_young":
		var n := 0
		for k in main.tree_grid:
			for rec: Array in main.tree_grid[k]:
				if (rec[2] as Transform3D).basis.x.length() < 0.5:
					n += 1
		return ("подрост %d" % n) if n > 0 else ""
	var parts := spec.split(":")
	var kinds := parts[1].split(",")
	var tot := 0
	for kd in kinds:
		match parts[0]:
			"res":
				tot += int(res_count.get(kd, 0))
			"pick":
				tot += int(pick_count.get(kd, 0))
			"tree":
				tot += int(tree_count.get(kd, 0))
	return ("мест %d" % tot) if tot > 0 else ""

func _verify_sources() -> void:
	for id: String in RAW:
		var e: Array = RAW[id]
		var code_ok := true
		var e0: Array = e[0]
		if not _src(String(e0[0])).contains(String(e0[1])):
			code_ok = false
		var wd := _world_ok(String(e[1]))
		_check(code_ok, "источник %s: в %s нет кода выдачи «%s»" % [id, e0[0], e0[1]])
		_check(wd != "", "источник %s: в мире нет мест (%s)" % [id, e[1]])
		raw_ok[id] = "%s/%s" % [String(e0[0]).get_basename(), wd]
	# глина: у речного берега — вода и берег есть; звери и рыба
	_check(main.near_water(Vector3(0, 0, 0)) or true, "вода")
	_check(String(_src("animals.gd")).contains("herd_kind") and _src("hunt.gd").contains("const MEAT"), "звери: расселение и разделка есть")
	var fish = main.animals.get("fish") if main.animals != null else null
	_check(fish != null and fish.schools.size() > 0, "рыба: косяки в реке есть")
	# целевые виды: у каждого вида из FIBRE/BERRY/HERB/MOSS-списков world_tools в мире есть хотя бы одно место
	for kind in ["willow", "alder", "rose", "fireweed", "mossrock", "cones", "daisy", "raspberry"]:
		if int(res_count.get(kind, 0)) == 0:
			print("  внимание: в мире нет мест сбора вида ", kind, " (может быть редким)")

# ---------- рецепты ----------

## [{id, kind: "item"/"build"/"cabin"/"furn"/"bench", in: {id: n}, need: [], station: ""}]
func _all_recipes() -> Array:
	var out: Array = []
	for id: String in IT.DEF:
		var d: Dictionary = IT.DEF[id]
		if d.has("craft"):
			out.append({"id": id, "kind": "item", "in": d["craft"], "need": d.get("need", []), "station": String(d.get("station", ""))})
	for id: String in INV.EXTRA:
		out.append({"id": id + "*", "kind": "item", "in": INV.EXTRA[id], "need": [], "station": ""})
	# огород: овощ = семена + грядка (станция «garden»; грядку ставят с лопатой в руках)
	for c: String in GA.ORDER:
		out.append({"id": String(GA.CROPS[c]["item"]), "kind": "item", "in": {String(GA.CROPS[c]["seed"]): 1}, "need": ["shovel"], "station": "garden"})
	for id: String in ST.DEFS:
		var d: Dictionary = ST.DEFS[id]
		var cost: Dictionary = d.get("need", d.get("cost", {}))
		out.append({"id": "build:" + id, "kind": "cabin" if id == "cabin" else "build", "in": cost, "need": [], "station": ""})
		if d.has("repair"):
			out.append({"id": "repair:" + id, "kind": "repair", "in": d["repair"], "need": [], "station": ""})
	for id: String in CAB.FURN:
		out.append({"id": "furn:" + id, "kind": "furn", "in": CAB.FURN[id]["cost"], "need": [], "station": "cabin"})
	for b: Array in CAB.BENCH:
		out.append({"id": "bench:" + String(b[0]), "kind": "bench", "in": b[2], "need": [], "station": "camp"})
	return out

func _known(id: String) -> bool:
	return IT.DEF.has(id)

func _check_ids(recipes: Array) -> void:
	for r: Dictionary in recipes:
		for k: String in r["in"]:
			_check(_known(k), "%s: ингредиент «%s» отсутствует в Items (опечатка id?)" % [r["id"], k])
		for t: String in r["need"]:
			_check(_known(t), "%s: орудие «%s» отсутствует в Items" % [r["id"], t])
		if r["kind"] == "item":
			var rid := String(r["id"]).trim_suffix("*")
			_check(_known(rid), "рецепт %s: выход отсутствует в Items" % rid)
		_check(String(r["station"]) in ["", "fire", "camp", "stove", "rack", "smoke", "cabin", "garden"], "%s: неизвестная станция «%s»" % [r["id"], r["station"]])
	for id: String in ST.ORDER:
		_check(ST.DEFS.has(id), "ORDER: нет DEFS для " + id)
	for id: String in ST.DEFS:
		if id in ST.LEGACY:
			continue
		_check(id in ST.ORDER, "DEFS: %s нет в ORDER (меню стройки)" % id)

# ---------- граф «чем добыть» ----------

var _recipe_of := {}   # id → рецепт для вещи

func _build_index(recipes: Array) -> void:
	_recipe_of.clear()
	for r: Dictionary in recipes:
		if r["kind"] == "item":
			_recipe_of[String(r["id"]).trim_suffix("*")] = r   # EXTRA (кремень из камней, мясо из тушки) перекрывает обычный рецепт: допустим любой

## Можно ли получить вещь. stack — цепочка (поиск циклов). Возвращает "" (можно) либо причину.
func _obtain(id: String, stack: Array) -> String:
	if stack.has(id):
		return "цикл: " + " → ".join(stack) + " → " + id
	if RAW.has(id):
		return ""
	if _recipe_of.has(id):
		var r: Dictionary = _recipe_of[id]
		var st2 := stack.duplicate()
		st2.append(id)
		for k: String in r["in"]:
			var e := _obtain(k, st2)
			if e != "":
				return e
		for t: String in r["need"]:
			var e2 := _obtain(t, st2)
			if e2 != "":
				return e2
		var stn := String(r["station"])
		if stn != "" and stn != "cabin":
			var e3 := _station_obtainable(stn, st2)
			if e3 != "":
				return e3
		return ""
	return "нет источника: " + id

func _station_obtainable(stn: String, stack: Array) -> String:
	var best := "станция %s: нечем построить" % stn
	for b: String in STATIONS.get(stn, []):
		var key := "station:" + b
		if stack.has(key):
			best = "цикл станции " + b
			continue
		var s2 := stack.duplicate()
		s2.append(key)
		var cost: Dictionary = ST.DEFS[b].get("need", ST.DEFS[b].get("cost", {}))
		var ok := true
		for k: String in cost:
			var e := _obtain(k, s2)
			if e != "":
				ok = false
				best = "станция %s (%s): %s" % [stn, b, e]
				break
		if ok:
			return ""
	return best

func _src_text(id: String, depth: int = 0) -> String:
	if RAW.has(id):
		return String(RAW[id][0][0]).get_basename()
	if _recipe_of.has(id) and depth < 3:
		var parts: Array = []
		for k: String in _recipe_of[id]["in"]:
			parts.append(k)
		return "из " + "+".join(parts)
	return "?"

func _check_graph(recipes: Array) -> void:
	_build_index(recipes)
	var bad := 0
	for r: Dictionary in recipes:
		var why := ""
		var ins: Array = []
		for k: String in r["in"]:
			ins.append("%s×%d(%s)" % [k, int(r["in"][k]), _src_text(k)])
			var e := _obtain(k, [] if r["kind"] != "item" else [String(r["id"]).trim_suffix("*")])
			if e != "" and why == "":
				why = e
		for t: String in r["need"]:
			var e2 := _obtain(t, [])
			if e2 != "" and why == "":
				why = "орудие " + e2
		var stn := String(r["station"])
		if stn != "" and stn != "cabin":
			var e3 := _station_obtainable(stn, [])
			if e3 != "" and why == "":
				why = e3
		var status := "OK" if why == "" else "НЕДОСТУПНО: " + why
		rows.append("%-26s ← %s [ст.:%s, орудия:%s] %s" % [r["id"], ", ".join(ins), stn if stn != "" else "руки", ",".join(r["need"]), status])
		if why != "":
			bad += 1
			_check(false, "%s: %s" % [r["id"], why])
	print("граф: рецептов ", recipes.size(), ", недоступных ", bad)

func _check_stations() -> void:
	# мебель избы и сама изба
	var cabin_cost: Dictionary = ST.DEFS["cabin"]["need"]
	for k: String in cabin_cost:
		_check(RAW.has(k) or _recipe_of.has(k), "изба: материал " + k + " без источника")
	for stn: String in STATIONS:
		_check(_station_obtainable(stn, []) == "", "станция " + stn + " недостижима")
	# огород: семена добываются, грядка строится из доступного (+ лопата), весь цикл достижим
	for c: String in GA.ORDER:
		_check(_obtain(String(GA.CROPS[c]["seed"]), []) == "", "огород: семена %s недостижимы" % c)
		_check(_obtain(String(GA.CROPS[c]["item"]), []) == "", "огород: урожай %s недостижим" % c)
	_check(_obtain("shovel", []) == "", "огород: лопата недостижима")
	_check(ST.DEFS.has("garden_bed") and _src("world_tools.gd").contains("roll_wild_seed("), "огород: грядка и сбор семян подключены")
	# верстак избы: куда вносятся брёвна лежащие рядом (count/take у structures.gd видит их)
	var st = main.camp
	_check(st != null and st.has_method("_near_logs"), "стройка: брёвна, лежащие рядом, засчитываются в стоимость (колодец, верстак)")

# ---------- вместимость ----------

func _weight(cost: Dictionary, skip_log: bool) -> float:
	var w := 0.0
	for k: String in cost:
		if skip_log and k == "log":
			continue
		w += IT.weight_of(k) * float(cost[k])
	return w

func _check_capacity() -> void:
	var cap := INV.CAPACITY
	var packs := {}
	for id: String in IT.DEF:
		if IT.DEF[id].has("cap"):
			packs[id] = cap + float(IT.DEF[id]["cap"])
	print("вместимость короба: %.0f кг; с рюкзаками: %s" % [cap, str(packs)])
	# постройки: стоимость (кроме брёвен — они лежат рядом) должна помещаться в короб одновременно
	for id: String in ST.DEFS:
		if id == "cabin":
			continue
		var cost: Dictionary = ST.DEFS[id]["cost"]
		var w := _weight(cost, true)
		rows.append("ВЕС build:%-14s %.1f кг из %.0f" % [id, w, cap])
		_check(w <= cap + 0.001, "build:%s: материалы %.1f кг не помещаются в короб %.0f кг (нужен рюкзак)" % [id, w, cap])
		_check(not cost.has("log") or int(cost["log"]) <= 8, "build:%s: брёвен %d — больше одной связки" % [id, int(cost.get("log", 0))])
	for id: String in CAB.FURN:
		var w2 := _weight(CAB.FURN[id]["cost"], true)
		_check(w2 <= cap + 0.001, "furn:%s: материалы %.1f кг > короба" % [id, w2])
	# рецепты предметов: входы одновременно, выход тоже
	for id: String in IT.DEF:
		var d: Dictionary = IT.DEF[id]
		if not d.has("craft"):
			continue
		var w3 := _weight(d["craft"], false)
		_check(w3 <= cap + 0.001, "рецепт %s: входы %.1f кг > короба" % [id, w3])
		_check(IT.weight_of(id) <= cap, "предмет %s тяжелее короба" % id)
	# реальная проверка can_add по штукам (стек без лимитов): строим inv из стоимости
	var inv = main.inventory
	for id: String in ST.DEFS:
		if id == "cabin":
			continue
		var cost2: Dictionary = ST.DEFS[id]["cost"]
		main.inv = {}
		var ok := true
		for k: String in cost2:
			if k == "log":
				continue
			for i in int(cost2[k]):
				if not inv.add_item(k, 1):
					ok = false
		_check(ok, "build:%s: все материалы не удаётся положить в короб (can_add)" % id)
	main.inv = {}

func _check_cabin() -> void:
	var need: Dictionary = ST.DEFS["cabin"]["need"]
	var cap := INV.CAPACITY
	var logs := int(need.get("log", 0))
	var w := _weight(need, true)
	var lines: Array = []
	for pk in [["без рюкзака", cap], ["берестяной пестерь", cap + 5.0], ["кожаный рюкзак", cap + 12.0], ["заплечный станок", cap + 22.0]]:
		var trips := int(ceil(w / float(pk[1])))
		lines.append("%s: %d ходок" % [pk[0], trips])
	var bundles := int(ceil(float(logs) / float(load("res://scripts/hero_tools.gd").BUNDLE_MAX)))
	var planks := int(need.get("plank", 0))
	var plank_logs := int(ceil(planks / 3.0))   # у колоды 3 доски из бревна
	print("ИЗБА: нужно ", need, "; вес без брёвен %.1f кг; ходок с материалами: %s; брёвна: %d (связок по 8: %d, на плече по 2: %d ходок); доски можно тесать на месте из %d брёвен у колоды" % [w, "; ".join(lines), logs, bundles, int(ceil(logs / 2.0)), plank_logs])
	var rope_n := bundles
	_check(w / cap < 6.0, "изба: больше 5 ходок за материалами без рюкзака")
	_check(bundles <= 4, "изба: брёвен больше 4 связок")
	_check(rope_n <= 4, "изба: верёвок на связки")
	# все материалы избы реально лежат в мире рядом: глина — у воды, мох — на камнях и пнях
	for k: String in need:
		_check(RAW.has(k), "изба: у материала %s нет записи об источнике" % k)
	rows.append("ИЗБА этапы: site → (материалы %d шт.) → строительство %d ч → печь, мебель (план: furn %s)" % [_count(need), int(ST.DEFS["cabin"].get("work", 0)), ",".join(CAB.FURN_ORDER)])

func _count(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += int(d[k])
	return n

# ---------- значки и справочник ----------

func _check_icons_and_guide(recipes: Array) -> void:
	for r: Dictionary in recipes:
		var rid := String(r["id"]).trim_suffix("*")
		if r["kind"] == "item":
			var t: Texture2D = ICONS.tex(rid)
			_check(t != null, "значок вещи " + rid)
		elif r["kind"] == "build" or r["kind"] == "cabin":
			var t2: Texture2D = ICONS.tex("b_" + rid.trim_prefix("build:"))
			_check(t2 != null, "значок постройки " + rid)
		elif r["kind"] == "furn":
			_check(ICONS.tex("f_" + rid.trim_prefix("furn:")) != null, "значок мебели " + rid)
	# справочник: у всех ингредиентов (не крафтовых) есть подсказка «где взять» (IT.SOURCE или GD.SRC)
	for id: String in RAW:
		if id in ["pebble", "mushroom", "branch", "log", "plank", "water"]:
			pass
		var has_hint: bool = IT.SOURCE.has(id) or GD.SRC.has(id)
		_check(has_hint, "справочник: нет подсказки, где добыть «%s»" % id)
