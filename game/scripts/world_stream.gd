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

var loader: Callable
var on_ready: Callable
var unloader: Callable
var ready := {}              # Vector2i -> true (все этапы выполнены)
var loading := {}            # Vector2i -> {"stages": Array, "i": int}
var queue: Array = []        # Vector2i в порядке загрузки
var state := {}              # "cx,cz" -> {имя: Dictionary}
var half := HALF
var load_r := LOAD_R
var unload_r := UNLOAD_R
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

## Пересчёт желаемого набора по позиции героя: ставит недостающее в очередь, выгружает далёкое.
func update(p: Vector3) -> void:
	var r := load_r
	var x0 := floori((p.x - r) / CH)
	var x1 := floori((p.x + r) / CH)
	var z0 := floori((p.z - r) / CH)
	var z1 := floori((p.z + r) / CH)
	var want: Array = []
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var k := Vector2i(cx, cz)
			if not in_world(k) or ready.has(k) or loading.has(k):
				continue
			if dist_to(k, p.x, p.z) < r:
				want.append(k)
	for k: Vector2i in want:
		loading[k] = {"stages": [], "i": -1}
		queue.append(k)
	# ближайшие — первыми
	queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return dist_to(a, p.x, p.z) < dist_to(b, p.x, p.z))
	# выгрузка с гистерезисом
	for k: Vector2i in ready.keys():
		if dist_to(k, p.x, p.z) > unload_r:
			_unload(k)
	for k: Vector2i in loading.keys():
		if dist_to(k, p.x, p.z) > unload_r:
			queue.erase(k)
			_unload(k)

func _unload(k: Vector2i) -> void:
	ready.erase(k)
	loading.erase(k)
	queue.erase(k)
	if unloader.is_valid():
		unloader.call(k)
	stats["unloads"] += 1

## Выполняет этапы загрузки в пределах бюджета (мкс). Возвращает потраченное время.
func pump(budget_us: int = SLICE_USEC) -> int:
	var t0 := Time.get_ticks_usec()
	while not queue.is_empty():
		var k: Vector2i = queue[0]
		var job: Dictionary = loading[k]
		if int(job["i"]) < 0:
			job["stages"] = loader.call(k) if loader.is_valid() else []
			job["i"] = 0
		var stages: Array = job["stages"]
		var done := true
		while int(job["i"]) < stages.size():
			var left := maxi(budget_us - (Time.get_ticks_usec() - t0), 200)
			var res: Variant = (stages[int(job["i"])] as Callable).call(left)
			stats["stages"] += 1
			if res is bool and not res:
				done = false
				break
			job["i"] = int(job["i"]) + 1
			if Time.get_ticks_usec() - t0 >= budget_us:
				done = int(job["i"]) >= stages.size()
				break
		if done:
			queue.pop_front()
			loading.erase(k)
			ready[k] = true
			stats["loads"] += 1
			stats["peak_ready"] = maxi(int(stats["peak_ready"]), ready.size())
			if on_ready.is_valid():
				on_ready.call(k)
		if Time.get_ticks_usec() - t0 >= budget_us:
			break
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
