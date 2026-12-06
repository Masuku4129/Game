extends RefCounted
## Менеджер чанков мира 10×10 км (gen_ver >= 4): что загружено вокруг героя, очередь загрузки с бюджетом
## времени на кадр, выгрузка с гистерезисом, разрежённое хранилище изменений мира по чанкам.
##
## Менеджер не знает, ЧТО лежит в чанке: загрузчик задаётся вызывающим.
##   loader:   Callable(key: Vector2i) -> Array[Callable]  — этапы загрузки; этап получает оставшийся бюджет кадра
##             (мкс) и возвращает false, если не закончил (тогда будет вызван в следующем кадре; см. world_chunk.*_step);
##   on_ready: Callable(key)   — все этапы выполнены;
##   unloader: Callable(key)   — освободить узлы/записи чанка (вызывается и для не дозагруженного чанка).
## Изменения мира (срубленные деревья, подобранное, постройки) хранятся в state[«cx,cz»][имя] — только непустое,
## ровно это попадает в сохранение (to_save), поэтому размер сейва растёт от действий игрока, а не от площади мира.
## Floating origin не используется (см. docs/WORLD_10KM_DESIGN.md §3): float32 на ±5 км даёт 0,5 мм.

const CH := 128.0
const HALF := 5000.0
const LOAD_R := 176.0
const UNLOAD_R := 240.0
const SLICE_USEC := 2500
const MAX_QUEUE_SORT := 64
## Этап вернул WAIT — он ждёт фоновую задачу (поток): менеджер не крутит его впустую, а переходит к следующему чанку.
const WAIT := -1
const VIEW_R := 150.0            # дальность прорисовки (камера far): чанк ближе этого, но не загруженный, — дыра
const LOOK_T := 9.0              # горизонт упреждения по скорости, с
const MAX_AHEAD := 300.0         # длина упреждающего «хвоста» впереди по курсу, м
const MIN_SPEED := 1.5           # медленнее — считаем, что стоим (радиус круглый, как раньше)
const PATH_STEP := 48.0         # шаг выборки пути при расчёте расстояний, м
const MAX_VISIT := 12            # сколько чанков из головы очереди просматривается за кадр

var loader: Callable
var on_ready: Callable
var unloader: Callable
var unloader_slice: Callable   # Callable(key, budget_us) -> bool: выгрузка порциями (иначе — unloader одним вызовом)
var unloader_begin: Callable   # Callable(key): мгновенная часть выгрузки (убрать из словарей, остановить фоновую задачу)
var pre_pump: Callable         # Callable(order: Array): опрос потоков и отправка задач (по порядку очереди)
var ready := {}              # Vector2i -> true (все этапы выполнены)
var loading := {}            # Vector2i -> {"stages": Array, "i": int}
var queue: Array = []        # Vector2i в порядке загрузки
var unloading: Array = []    # ключи, чьи узлы ещё освобождаются порциями
var state := {}              # "cx,cz" -> {имя: Dictionary}
var half := HALF
var load_r := LOAD_R
var unload_r := UNLOAD_R
var vel := Vector2.ZERO      # скорость героя/машины в плоскости (x, z), м/с — задаёт вытянутую вперёд зону загрузки
var pos := Vector3.ZERO      # позиция последнего update
var stats := {"loads": 0, "unloads": 0, "peak_pump_us": 0, "stages": 0, "peak_ready": 0}

static func key_str(k: Vector2i) -> String:
	return "%d,%d" % [k.x, k.y]

static func key_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CH), floori(p.z / CH))

## Расстояние от точки до рамки чанка (0 внутри).
static func dist_to(k: Vector2i, x: float, z: float) -> float:
	var dx := maxf(maxf(float(k.x) * CH - x, x - float(k.x + 1) * CH), 0.0)
	var dz := maxf(maxf(float(k.y) * CH - z, z - float(k.y + 1) * CH), 0.0)
	return sqrt(dx * dx + dz * dz)

func in_world(k: Vector2i) -> bool:
	return float(k.x) * CH >= -half and float(k.x + 1) * CH <= half and float(k.y) * CH >= -half and float(k.y + 1) * CH <= half

## Длина упреждающего хвоста (м) и единичный курс при текущей скорости.
func ahead_len() -> float:
	var sp := vel.length()
	return minf(sp * LOOK_T, MAX_AHEAD) if sp >= MIN_SPEED else 0.0

## Метрики чанка относительно пути «сейчас → через LOOK_T с» (отрезок p → p + курс·ahead):
## x — расстояние от рамки чанка до ближайшей точки пути (решает, грузить/выгружать);
## y — срочность: длина пути (м) до момента, когда чанк окажется в зоне прорисовки VIEW_R. Чанк, уже попавший в кадр, —
## впереди всех (ближние первыми); чанки вне пути (по бокам и сзади) — после всех, нужных по курсу, дальние позже.
func _path_metrics(k: Vector2i, p: Vector3, dir: Vector2, ahead: float) -> Vector2:
	var d0 := dist_to(k, p.x, p.z)
	var dmin := d0
	var urg := 0.001 * d0 if d0 < VIEW_R else 1e9
	var s := PATH_STEP
	while s <= ahead + 0.01:
		var d := dist_to(k, p.x + dir.x * s, p.z + dir.y * s)
		dmin = minf(dmin, d)
		if urg > 1e8 and d < VIEW_R:
			urg = s
		s += PATH_STEP
	if urg > 1e8:
		urg = ahead + 400.0 + 4.0 * (dmin - VIEW_R)
	return Vector2(dmin, urg)

## Пересчёт желаемого набора по позиции героя и его скорости v: ставит недостающее в очередь (впереди по курсу — раньше и дальше,
## чем сзади), выгружает далёкое. Без скорости зона — круг радиуса load_r, как раньше.
func update(p: Vector3, v: Vector2 = Vector2.ZERO) -> void:
	pos = p
	vel = v
	var ahead := ahead_len()
	var dir := v.normalized() if ahead > 0.0 else Vector2.ZERO
	var r := load_r
	var qx := p.x + dir.x * ahead
	var qz := p.z + dir.y * ahead
	var x0 := floori((minf(p.x, qx) - r) / CH)
	var x1 := floori((maxf(p.x, qx) + r) / CH)
	var z0 := floori((minf(p.z, qz) - r) / CH)
	var z1 := floori((maxf(p.z, qz) + r) / CH)
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var k := Vector2i(cx, cz)
			if not in_world(k) or ready.has(k) or loading.has(k):
				continue
			if _path_metrics(k, p, dir, ahead).x < r:
				if unloading.has(k):
					_finish_unload(k)      # чанк возвращается раньше, чем освободился: дочищаем прежний
				loading[k] = {"stages": [], "i": -1}
				queue.append(k)
	# срочность: сначала то, что вот-вот появится в кадре, ближе — раньше
	var urg := {}
	for k: Vector2i in queue:
		urg[k] = (_path_metrics(k, p, dir, ahead) as Vector2).y
	queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return float(urg[a]) < float(urg[b]))
	# выгрузка с гистерезисом (по тому же пути, что и загрузка: чанки впереди не выгружаются сразу после загрузки)
	for k: Vector2i in ready.keys():
		if _path_metrics(k, p, dir, ahead).x > unload_r:
			_unload(k)
	for k: Vector2i in loading.keys():
		if _path_metrics(k, p, dir, ahead).x > unload_r:
			queue.erase(k)
			_unload(k)

func _unload(k: Vector2i) -> void:
	ready.erase(k)
	loading.erase(k)
	queue.erase(k)
	stats["unloads"] += 1
	if unloader_slice.is_valid():
		if unloader_begin.is_valid():
			unloader_begin.call(k)
		unloading.append(k)
	elif unloader.is_valid():
		unloader.call(k)

func _finish_unload(k: Vector2i) -> void:
	while unloading.has(k) and not (unloader_slice.call(k, 1 << 40) as bool):
		pass
	unloading.erase(k)

## Выполняет этапы загрузки в пределах бюджета (мкс). Возвращает потраченное время.
## Этап возвращает true — готов; false — не закончил (бюджет), будет вызван в следующем кадре; WAIT — ждёт поток,
## менеджер идёт к следующему чанку очереди (так что одни чанки считаются в потоках, пока другие собираются в сцене).
func pump(budget_us: int = SLICE_USEC) -> int:
	var t0 := Time.get_ticks_usec()
	if pre_pump.is_valid():
		pre_pump.call(queue)
	var qi := 0
	var visited := 0
	var spent := false
	while qi < queue.size() and visited < MAX_VISIT and not spent:
		var k: Vector2i = queue[qi]
		var job: Dictionary = loading[k]
		if int(job["i"]) < 0:
			job["stages"] = loader.call(k) if loader.is_valid() else []
			job["i"] = 0
		visited += 1
		var stages: Array = job["stages"]
		while int(job["i"]) < stages.size():
			var left := maxi(budget_us - (Time.get_ticks_usec() - t0), 200)
			var res: Variant = (stages[int(job["i"])] as Callable).call(left)
			stats["stages"] += 1
			if res is bool and not res:
				spent = true       # этап не закончил: бюджет кадра выбран
				break
			if res is int and int(res) == WAIT:
				break              # ждём поток: к следующему чанку
			job["i"] = int(job["i"]) + 1
			if Time.get_ticks_usec() - t0 >= budget_us:
				spent = true
				break
		if int(job["i"]) >= stages.size():
			queue.remove_at(qi)
			loading.erase(k)
			ready[k] = true
			stats["loads"] += 1
			stats["peak_ready"] = maxi(int(stats["peak_ready"]), ready.size())
			if on_ready.is_valid():
				on_ready.call(k)
		else:
			qi += 1
	# выгрузка порциями: хотя бы 0,5 мс за кадр, чтобы очередь не застаивалась
	if not unloading.is_empty():
		var ub := maxi(budget_us - (Time.get_ticks_usec() - t0), 500)
		var u0 := Time.get_ticks_usec()
		while not unloading.is_empty() and Time.get_ticks_usec() - u0 < ub:
			var uk: Vector2i = unloading[0]
			var left2 := maxi(ub - (Time.get_ticks_usec() - u0), 150)
			if unloader_slice.call(uk, left2) as bool:
				unloading.pop_front()
	if pre_pump.is_valid():
		pre_pump.call(queue)     # освободившиеся потоки сразу получают следующие задачи
	var used := Time.get_ticks_usec() - t0
	stats["peak_pump_us"] = maxi(int(stats["peak_pump_us"]), used)
	return used

## --- изменения мира по чанкам (то, что вызывает world_tools._hide_tree) ---
func read_state(p: Vector3, name: String) -> Dictionary:
	var ks := key_str(key_of(p))
	if state.has(ks) and (state[ks] as Dictionary).has(name):
		return (state[ks][name] as Dictionary).duplicate()
	return {}

func write_state(p: Vector3, name: String, d: Dictionary) -> void:
	var ks := key_str(key_of(p))
	if d.is_empty():
		if state.has(ks):
			(state[ks] as Dictionary).erase(name)
			if (state[ks] as Dictionary).is_empty():
				state.erase(ks)
		return
	if not state.has(ks):
		state[ks] = {}
	state[ks][name] = d.duplicate()

func to_save() -> Dictionary:
	return {"v": 1, "c": state.duplicate(true)}

func from_save(d: Dictionary) -> void:
	state = (d.get("c", {}) as Dictionary).duplicate(true)
