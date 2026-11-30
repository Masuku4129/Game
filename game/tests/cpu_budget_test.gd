extends SceneTree
## CPU-бюджет скриптов (не графика): мкс/вызов ключевых подсистем в типовой сцене + утечки.
## 1) Эквивалентность оптимизаций (zone() с ленивой height(), _can_step с кэшем констант вида) —
##    результат идентичен прежней реализации на тысячах точек, и новая быстрее (относительный порог).
## 2) Бюджеты подсистем: прямой вызов _process/тика N раз в сцене, лучший из 3 прогонов,
##    пределы ×2.5–3 от замеров (запас против флака на общей машине).
## 3) Долгий прогон ускоренного времени: OBJECT_COUNT / NODE_COUNT / ORPHAN / MEMORY не растут.
##   godot --headless --script res://tests/cpu_budget_test.gd      (CPU_LONG=1 — прогон дольше)
var main: Node3D
var fails := 0

func _initialize() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	print(("PASS " if ok else "FAIL ") + msg)
	if not ok:
		fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## Прежняя zone(): height() считалась всегда.
func _zone_old(x: float, z: float) -> int:
	var jx: float = x + main.n_detail.get_noise_2d(x * 0.7, z * 0.7) * 9.0
	var jz: float = z + main.n_detail.get_noise_2d(z * 0.7 + 50.0, x * 0.7) * 9.0
	var v: float = main.n_zone.get_noise_2d(jx, jz)
	var y: float = main.height(x, z)
	if v < -0.86:
		return 1
	if v < -0.5 and y < main.WATER_Y + 4.5:
		return 2
	if v > 0.2 and v < 0.3:
		return 4
	return 0

## Прежний _can_step (до кэша констант вида): эталон для сравнения.
func _can_step_old(a: Node3D, p: Vector3, flying: bool, from_pos: Vector3) -> bool:
	var m = a.main
	var reference: Vector3 = from_pos
	var kind: String = a.kind
	var sw: bool = a.swimmer()
	if m.blocked(p.x, p.z, a._obstacle_radius()):
		return false
	var base_y: float = m.grid_height(p.x, p.z)
	var water_depth := maxf(0.0, m.water_level(p.x, p.z) - base_y)
	var current_depth := maxf(0.0, m.water_level(reference.x, reference.z) - m.grid_height(reference.x, reference.z))
	if not sw:
		var water_limit := 0.16 if kind in ["squirrel", "hare", "capercaillie"] else (0.28 if kind in ["fox", "lynx", "muskdeer", "wolverine"] else 0.38)
		if water_depth > water_limit and water_depth > current_depth + 0.025:
			return false
	var bog_here: float = m.swamp_depth_at(p.x, p.z)
	var bog_current: float = m.swamp_depth_at(reference.x, reference.z)
	var bog_limit := float(a.BOG_LIMIT.get(kind, 0.65))
	if bog_here > bog_limit and bog_here > bog_current + 0.02:
		return false
	var solid_y: float = m.solid_top(p.x, p.z)
	var step_limit := 0.58 if kind in ["hare", "squirrel", "fox"] else (0.78 if kind in ["roe", "deer", "muskdeer", "lynx"] else 0.68)
	var gy: float = maxf(base_y, solid_y)
	var g0: float = maxf(m.grid_height(reference.x, reference.z), m.solid_top(reference.x, reference.z))
	if gy < m.WATER_Y - 0.3 and not sw and not flying:
		return false
	if sw and kind != "beaver" and not flying and a.swim_k < 0.2 and not a.cross and not (a.state in ["flee", "chase", "charge"]):
		if m.water_level(p.x, p.z) - gy > 0.6:
			return false
	if not flying:
		var drop_limit := step_limit * (1.35 if kind in ["hare", "squirrel", "fox"] else 1.15)
		if (g0 - gy) > drop_limit and g0 > m.WATER_Y:
			return false
	if (gy - g0) > step_limit and gy > m.WATER_Y and not flying:
		return false
	return true

func _best_of(n_rep: int, f: Callable) -> float:
	var best := 1.0e18
	for r in n_rep:
		var t0 := Time.get_ticks_usec()
		f.call()
		best = minf(best, float(Time.get_ticks_usec() - t0))
	return best

func _run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	main = scene
	var w := 0
	while not main.boot_done and w < 4000:
		await process_frame
		w += 1
	await _frames(120)
	_t_equiv()
	await _t_subsystems()
	await _t_leaks()
	print("CPU_BUDGET fails=", fails)
	quit(1 if fails > 0 else 0)

func _t_equiv() -> void:
	var hp: Vector3 = main.hero.position
	var rg := RandomNumberGenerator.new()
	rg.seed = 5
	var pts: Array[Vector2] = []
	for i in 3000:
		pts.append(Vector2(hp.x + rg.randf_range(-200, 200), hp.z + rg.randf_range(-200, 200)))
	var diff := 0
	for q in pts:
		if main.zone(q.x, q.y) != _zone_old(q.x, q.y):
			diff += 1
	_check(diff == 0, "zone(): ленивая height() даёт те же зоны на 3000 точках (расхождений %d)" % diff)
	var t_new := _best_of(3, func(): for q in pts: main.zone(q.x, q.y))
	var t_old := _best_of(3, func(): for q in pts: _zone_old(q.x, q.y))
	print("CPU zone: новая %.2f мкс, прежняя %.2f мкс" % [t_new / pts.size(), t_old / pts.size()])
	_check(t_new < t_old * 0.75, "zone(): быстрее прежней минимум на 25 %")
	# _can_step: на живых зверях, по отрезкам от их позиции
	var cnt := 0
	var bad := 0
	for a in main.animals.list:
		if cnt >= 400:
			break
		for k in 12:
			var p: Vector3 = a.position + Vector3(rg.randf_range(-3, 3), 0, rg.randf_range(-3, 3))
			a._rc_pos = Vector3.INF
			var n_res: bool = a._can_step(p, false, a.position)
			var o_res := _can_step_old(a, p, false, a.position)
			cnt += 1
			if n_res != o_res:
				bad += 1
	_check(cnt > 100 and bad == 0, "_can_step(): совпадает с прежним на %d пробах (расхождений %d)" % [cnt, bad])
	var sample: Array = []
	for a in main.animals.list:
		if sample.size() < 20 and a.kind != "bird":
			sample.append(a)
	var probes: Array = []
	for a in sample:
		for k in 10:
			probes.append([a, a.position + Vector3(rg.randf_range(-3, 3), 0, rg.randf_range(-3, 3))])
	var tn := _best_of(3, func(): for e in probes: e[0]._can_step(e[1], false, e[0].position))
	var to := _best_of(3, func(): for e in probes: _can_step_old(e[0], e[1], false, e[0].position))
	print("CPU _can_step: новая %.2f мкс, прежняя %.2f мкс (без кэша предыдущей пробы)" % [tn / probes.size(), to / probes.size()])
	_check(tn < to * 1.25, "_can_step(): не медленнее прежней (эталон уже использует быструю zone)")

## Прямой вызов одного кадра подсистемы (мкс), лучший из 3 прогонов по n вызовов.
func _per_call(f: Callable, n: int) -> float:
	var best := 1.0e18
	for r in 3:
		var t0 := Time.get_ticks_usec()
		for i in n:
			f.call()
		best = minf(best, float(Time.get_ticks_usec() - t0) / n)
	return best

func _t_subsystems() -> void:
	var hp: Vector3 = main.rig.position
	var d := 1.0 / 60.0
	# бюджет, мкс на вызов (замер на медленной общей машине × ~3; телефон считается отдельно по чек-листу)
	var rows := [
		["animals._tick_animals", func(): main.animals._tick_animals(d, hp), 9000.0],
		["sfx._process", func(): main.sfx._process(d), 1200.0],
		["fish._process", func(): main.animals.fish._process(d), 1200.0],
		["weather.update_visual", func(): main.weather.update_visual(hp), 800.0],
		["weather.step", func(): main.weather.step(d / 75.0), 800.0],
		["hud._process", func(): main.hud._process(d), 1500.0],
		["footprints._process", func(): main.feet._process(d), 1000.0],
		["beavers._process", func(): main.beavers._process(d), 1500.0],
		["hunt._process", func(): main.hunt._process(d), 1000.0],
		["main._process", func(): main._process(d), 3000.0],
	]
	for r in rows:
		var f: Callable = r[1]
		var us := _per_call(f, 200)
		print("CPU %-26s %.0f мкс/кадр (бюджет %.0f)" % [r[0], us, r[2]])
		_check(us <= float(r[2]), "%s укладывается в бюджет" % r[0])
		await process_frame

## Перепись узлов по «родитель(скрипт) / класс» — чтобы при росте сразу видеть, кто плодит узлы.
func _census() -> Dictionary:
	var out := {}
	var stack: Array = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var par := n.get_parent()
		var ps := ""
		if par != null and par.get_script() != null:
			ps = String(par.get_script().resource_path.get_file())
		var k := "%s > %s" % [ps if ps != "" else par.get_class() if par != null else "-", n.get_class()]
		out[k] = int(out.get(k, 0)) + 1
		for c in n.get_children():
			stack.append(c)
	return out

func _t_leaks() -> void:
	var long_run := OS.get_environment("CPU_LONG") != ""
	var frames_n := 3600 if long_run else 1500
	Engine.time_scale = 6.0
	Engine.max_fps = 0
	var samples: Array = []
	var census0 := {}
	var warm := 400
	for i in frames_n:
		if main.joy != null:
			var a := Time.get_ticks_msec() * 0.0004
			main.joy.value = Vector2(cos(a), sin(a)) * 0.8
		await process_frame
		if i == warm:
			census0 = _census()
		if i == warm or i == frames_n - 1 or (i > warm and i % ((frames_n - warm) / 4) == 0):
			samples.append([i, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)])
	Engine.time_scale = 1.0
	var census1 := _census()
	for k in census1:
		var dn: int = int(census1[k]) - int(census0.get(k, 0))
		if dn > 3:
			print("CPU_LEAK_DIFF ", k, " +", dn)
	for s in samples:
		print("CPU_LEAK frame=%d objects=%d nodes=%d orphans=%d mem=%.1fMB resources=%d" % s)
	var a0: Array = samples[0]
	var a1: Array = samples[samples.size() - 1]
	var g_obj: float = float(a1[1]) / maxf(float(a0[1]), 1.0)
	var g_nodes: float = float(a1[2]) / maxf(float(a0[2]), 1.0)
	_check(g_obj < 1.05, "OBJECT_COUNT не растёт за прогон (x%.3f)" % g_obj)
	_check(g_nodes < 1.05, "NODE_COUNT не растёт за прогон (x%.3f)" % g_nodes)
	_check(float(a1[3]) <= float(a0[3]) + 20.0, "сироты-узлы не копятся (%d → %d)" % [a0[3], a1[3]])
	_check(float(a1[4]) < float(a0[4]) * 1.10 + 8.0, "MEMORY_STATIC не растёт (%.1f → %.1f МБ)" % [a0[4], a1[4]])
