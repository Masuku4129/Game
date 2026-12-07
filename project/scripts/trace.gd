class_name Trace
extends RefCounted
## Диагностика запуска на телефоне: этапы пишутся в user://trace.txt сразу на диск.
## Если прошлый запуск оборвался, main покажет на экране, на каком этапе, и хвост лога движка.
const F := "user://trace.txt"

static func reset() -> String:
	var prev := ""
	if FileAccess.file_exists(F):
		prev = FileAccess.get_file_as_string(F)
	var f := FileAccess.open(F, FileAccess.WRITE)
	if f:
		f.close()
	return prev

static func mark(s: String) -> void:
	var f := FileAccess.open(F, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(F, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("%d %s" % [Time.get_ticks_msec(), s])
	f.flush()
	f.close()

## Хвост самого свежего лога движка, оставшегося от прошлого запуска
static func prev_log_tail(n := 14) -> String:
	var d := DirAccess.open("user://logs")
	if d == null:
		return "(логов нет)"
	var names: Array = []
	for fn in d.get_files():
		names.append(fn)
	names.sort()
	if names.size() < 2:
		return "(лог прошлого запуска не найден)"
	var p: String = "user://logs/" + str(names[names.size() - 2])
	var lines := FileAccess.get_file_as_string(p).split("\n")
	var out := PackedStringArray()
	for i in range(maxi(0, lines.size() - n), lines.size()):
		out.append(lines[i].left(110))
	return "\n".join(out)

## Уровень «безопасного режима»: растёт после каждого запуска, не дошедшего до езды (хранится в user://safe.txt)
static func safe_level(prev: String) -> int:
	var lv := 0
	if FileAccess.file_exists("user://safe.txt"):
		lv = int(FileAccess.get_file_as_string("user://safe.txt"))
	if prev.strip_edges() == "" or prev.contains("drive"):
		lv = 0
	else:
		lv = mini(lv + 1, 2)
	var f := FileAccess.open("user://safe.txt", FileAccess.WRITE)
	if f:
		f.store_string(str(lv))
		f.close()
	return lv
