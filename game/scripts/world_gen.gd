extends RefCounted
## Фоновая генерация чанков для потокового мира (WorkerThreadPool). Всё тяжёлое и чистое — высоты и поля рельефа, массивы
## мешей, карты-окна, поле снега/грязи, расстановка растительности и готовые буферы MultiMesh — считается в рабочих потоках;
## главный поток только создаёт узлы и регистрирует записи небольшими порциями (см. world_scene / world_veg).
##
## Порядок задач определяется очередью менеджера чанков (world_stream.queue): в потоки отдаётся не больше max_inflight задач
## одновременно, поэтому приоритет (чанки впереди по курсу) можно менять до самой отправки, а лишнее не считается.
## Состояния записи: 0 — ждёт, 1 — считается рельеф (A), 2 — A готово, 3 — считается растительность (B), 4 — B готово.
##
## Потокобезопасность: задачи читают только неизменяемые после запуска мира данные (шумы, дорога, локации, таблицы) и пишут
## в собственный словарь записи; main-поток читает запись лишь после wait_for_task_completion.

const WC = preload("res://scripts/world_chunk.gd")

var main: Node3D
var veg: RefCounted                 # world_veg: правила, число вариантов, таблицы треугольников
var field_sink: Object = null       # footprints: field_chunk_bytes(k, tile), если уже создан
var jobs := {}                      # Vector2i -> запись
var running := 0
var max_inflight := 2
var sync_mode := OS.get_environment("WORLD_SYNC") != ""   # отладка: считать на главном потоке (для поиска гонок)
var stats := {"a_ms": 0.0, "b_ms": 0.0, "a_n": 0, "b_n": 0}

func request(k: Vector2i) -> Dictionary:
	if jobs.has(k):
		(jobs[k] as Dictionary)["cancel"] = false     # чанк снова нужен, пока считался: результат пригодится
		return jobs[k]
	var j := {"k": k, "state": 0, "cancel": false, "ta": -1, "tb": -1}
	jobs[k] = j
	return j

func cancel(k: Vector2i) -> void:
	if not jobs.has(k):
		return
	var j: Dictionary = jobs[k]
	var st: int = j["state"]
	if st == 1 or st == 3:
		j["cancel"] = true            # задача уже идёт: дождёмся и выбросим результат
	else:
		jobs.erase(k)

func state_of(k: Vector2i) -> int:
	return int((jobs[k] as Dictionary)["state"]) if jobs.has(k) else -1

## Сколько задач сейчас в потоках или ждёт отправки.
func backlog() -> int:
	return jobs.size()

## Опрос завершения и отправка следующих задач по порядку order (ключи чанков, самый срочный первым). Вызывать каждый кадр.
func pump(order: Array) -> void:
	for k in jobs.keys():
		var j: Dictionary = jobs[k]
		var st: int = j["state"]
		if st == 1 and WorkerThreadPool.is_task_completed(int(j["ta"])):
			WorkerThreadPool.wait_for_task_completion(int(j["ta"]))
			running -= 1
			j["state"] = 2
		elif st == 3 and WorkerThreadPool.is_task_completed(int(j["tb"])):
			WorkerThreadPool.wait_for_task_completion(int(j["tb"]))
			running -= 1
			j["state"] = 4
		if bool(j["cancel"]) and (int(j["state"]) == 2 or int(j["state"]) == 4):
			jobs.erase(k)
	if running >= max_inflight:
		return
	var n := 0
	for k in order:
		if not jobs.has(k):
			continue
		var j: Dictionary = jobs[k]
		var st: int = j["state"]
		if st == 0:
			if sync_mode:
				_task_a(j)
				j["state"] = 2
				continue
			j["state"] = 1
			j["ta"] = WorkerThreadPool.add_task(_task_a.bind(j), false, "chunk_a")
			running += 1
		elif st == 2:
			if sync_mode:
				_task_b(j)
				j["state"] = 4
				continue
			j["state"] = 3
			j["tb"] = WorkerThreadPool.add_task(_task_b.bind(j), false, "chunk_b")
			running += 1
		else:
			continue
		if running >= max_inflight:
			return
		n += 1

## Освобождает запись (все результаты уже забраны).
func done(k: Vector2i) -> void:
	jobs.erase(k)

# ---------- задачи (рабочие потоки) ----------
func _task_a(j: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var k: Vector2i = j["k"]
	var tj := WC.tile_begin(main, k.x, k.y)
	while not WC.tile_step(tj, 1 << 40):
		pass
	var tile: Dictionary = tj["tile"]
	j["tile"] = tile
	j["terrain"] = WC.terrain_arrays(tile)
	j["win"] = WC.window_blocks(tile)
	var fs: Object = field_sink
	if fs != null:
		j["field"] = fs.field_chunk_bytes(k, tile)
	j["a_us"] = Time.get_ticks_usec() - t0

func _task_b(j: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var k: Vector2i = j["k"]
	var vj := WC.veg_begin(main, k.x, k.y, veg.rules, veg.counts, j["tile"])
	while not WC.veg_step(vj, 1 << 40):
		pass
	var vc: Dictionary = vj["out"]
	j["trees"] = vc["trees"]
	j["pieces"] = WC.veg_pieces(vc, veg.rules, veg.tris, veg.lods, veg.no_chunks, main.TREE_CHUNK_M, main.CHUNK_TRIS_MIN)
	j["b_us"] = Time.get_ticks_usec() - t0
