extends RefCounted
## Значки и миниатюры, заранее отрисованные из игровых моделей (студия: STUDIO=icons,
## scripts/studio_icons.gd) и сохранённые в res://icons/<id>.png. Предметы — по id из items.gd,
## постройки — "b_<тип>", мебель — "f_<вид>", звери — "a_<вид>", страницы «Как…» — "h_<тема>".
## Нет файла — null (тогда рисуется старый значок кистью).

static var _cache := {}

static func tex(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var path := "res://icons/%s.png" % id
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_cache[id] = t
	return t

## Подпись действия -> id значка (кнопка «Действие» и круглая кнопка орудия): по ключевым словам, первое совпадение.
const ACTION_KEYS := [
	["урожай", "carrot"], ["Посеять", "seed_turnip"], ["Полить", "water"], ["Грядка", "b_garden_bed"], ["погибшее", "b_garden_bed"],
	["Прорубь", "axe"], ["Расчистить", "axe"], ["Лёд тонк", "axe"], ["в проруби", "fishing_rod"],
	["Выбираться", "bog_pole"], ["плот", "raft"], ["жерд", "bog_pole"], ["удочк", "fishing_rod"], ["Удить", "fishing_rod"], ["Подсечь", "fishing_rod"],
	["сеть", "fish_net"], ["рыб", "fish_raw"], ["ягод", "berry"], ["трав", "yarrow"], ["шишк", "cedar_nut"],
	["лыка", "fiber"], ["мох", "moss"], ["мха", "moss"], ["глин", "clay"], ["бересту", "bark"], ["смол", "resin"],
	["мухомор", "amanita"], ["гриб", "mushroom"], ["хворост", "twig"], ["камень", "pebble"], ["кремень", "flint"],
	["Перевяз", "bandage"], ["Пить", "water"], ["Топить", "water"], ["брёвн", "log"], ["бревн", "log"], ["связк", "log"],
	["Колоть", "firewood"], ["Рубить", "axe"], ["Срубить", "axe"], ["тушк", "carcass_small"], ["Подобрать", "carcass_small"],
	["Забрать", "meat_raw"], ["лыжи", "skis"], ["Сесть", "crouch"], ["Встать", "crouch"],
]

## id значка для подписи действия ("" — для неё значка нет: «Прервать» и т.п.).
static func action_id(label: String) -> String:
	for e: Array in ACTION_KEYS:
		if label.contains(String(e[0])):
			return String(e[1])
	return ""
