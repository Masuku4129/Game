extends SceneTree
## Миграция сохранения: старый формат (version 1) с неизвестными вещами не ломает загрузку.
var fails := 0
func _initialize() -> void:
	var SV = load("res://scripts/save.gd")
	var old := {"version": 1, "main": {"inv": {"twig": 3, "ghost_item": 5}, "worn": {"head": "fur_hat", "body": "ghost_coat"}, "belt": ["knife", "ghost"], "held": "ghost"},
		"camp": {"list": [{"type": "cache", "store": {"berry": 2, "ghost_item": 1}}]}}
	var n: Dictionary = SV.migrate(old)
	_c(int(n["version"]) == SV.VERSION, "версия поднята")
	_c(n["main"]["inv"] == {"twig": 3}, "неизвестная вещь убрана из короба")
	_c(n["main"]["worn"] == {"head": "fur_hat"}, "неизвестная одежда снята")
	_c(n["main"]["belt"] == ["knife"], "пояс очищен")
	_c(n["main"]["held"] == "", "рука очищена")
	_c(n["camp"]["list"][0]["store"] == {"berry": 2}, "хранилище очищено")
	var again: Dictionary = SV.migrate(n.duplicate(true))
	_c(again == n, "идемпотентна")
	_c(SV.migrate({}).has("version"), "пустое не падает")
	print("save_migrate_test: ", "PASS" if fails == 0 else "FAIL")
	quit(fails)
func _c(ok: bool, m: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", m)
