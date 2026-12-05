extends Node
## Порча еды. У сырого мяса, тушек, рыбы и готовки есть срок годности (в игровых часах; сутки = 24 ч = 30 мин реального
## времени). В мороз еда лежит втрое дольше, в жару вдвое меньше; в погребе порча в 4 раза медленнее. Вяление,
## копчение и пеммикан порчу останавливают (в списке PERISH их нет). Просроченное превращается в «Тухлятину»
## (ядовита, но годится как приманка для хищника).
## Возраст хранится на каждую штуку: ages[id] — массив часов, самый старый первым. Короб — main.inv (счёт id → число),
## поэтому возраст сверяется со счётом (sync): убыль списывается с самых старых, прибыль — свежие.
## Хранилища построек (s["store"], s["ages"]) учитываются через step_store(); перенос короб ↔ хранилище передаёт возраст.
## Сохраняется в разделе «preserve» (main.saver). Тест: tests/preserve_test.gd.

const IT = preload("res://scripts/items.gd")

## Срок годности при «норме» (0 °C ≈ ×0,7), часы.
const PERISH := {"carcass_small": 20.0, "meat_raw": 30.0, "fish_raw": 18.0, "meat_cooked": 54.0, "fish_cooked": 36.0,
	# овощи с грядки (garden.gd): в рюкзаке днём-двумя дольше мяса, в погребе (×0,25) — месяцами
	"radish": 110.0, "turnip": 240.0, "carrot": 260.0, "onion": 360.0, "cabbage": 280.0, "peas": 200.0}
const VEG := ["radish", "turnip", "carrot", "onion", "cabbage", "peas"]
const STALE_AT := 0.65   # доля срока: дальше — «несвежее» (есть опасно)
const SPOILED := "spoiled"

var main: Node3D
var ages := {}            # id → [возраст ч, ...] у героя, по убыванию
var _acc := 0.0
var _warn := {}           # id → предупреждали ли о скорой порче

## Скорость порчи от температуры воздуха.
static func temp_rate(temp: float) -> float:
	return clampf(0.7 + temp * 0.045, 0.12, 1.8)

func _temp() -> float:
	return float(main.weather.temp) if main != null and main.weather != null else 5.0

func shelf(id: String) -> float:
	return float(PERISH.get(id, 0.0))

func is_perishable(id: String) -> bool:
	return PERISH.has(id)

## Прожить dh игровых часов: старит короб (звать из structures._step, он же при сне и перемотке).
func tick(dh: float) -> void:
	if main == null or bool(main.get("creative_mode")):
		return
	_acc += dh
	if _acc < 0.04 and dh < 0.2:
		return
	var h := _acc
	_acc = 0.0
	sync()
	var r := temp_rate(_temp()) * h
	var rotted := 0
	for id: String in ages.keys():
		var a: Array = ages[id]
		for i in a.size():
			a[i] = float(a[i]) + r
		var life := shelf(id)
		while not a.is_empty() and float(a[0]) >= life:
			a.pop_front()
			main.inv[id] = int(main.inv.get(id, 0)) - 1
			if int(main.inv[id]) <= 0:
				main.inv.erase(id)
			main.inv[SPOILED] = int(main.inv.get(SPOILED, 0)) + 1
			rotted += 1
		if not a.is_empty():
			var soon: bool = float(a[0]) >= life * 0.8
			if soon and not _warn.get(id, false):
				_warn[id] = true
				main._say(("%s скоро завянет: съешьте или уберите в погреб" if id in VEG else "%s скоро испортится: пожарьте, провялите или закоптите") % IT.name_of(id))
			elif not soon:
				_warn[id] = false
	if rotted > 0:
		main._say("Испортилось в коробе: %d (тухлятина)" % rotted)
		if main.hero != null and main.hero.tools != null:
			main.hero.tools.sync()

## Сверить массивы возрастов с main.inv: убыль — с самых старых, прибыль — свежие.
func sync() -> void:
	for id: String in PERISH:
		var n := int(main.inv.get(id, 0))
		var a: Array = ages.get(id, [])
		while a.size() > n:
			a.pop_front()
		while a.size() < n:
			a.append(0.0)
		if a.is_empty():
			ages.erase(id)
		else:
			ages[id] = a

## Возраст самой старой штуки в долях срока (0 — свежая, 1 — на грани); -1 — не портится.
func freshness(id: String) -> float:
	if not PERISH.has(id):
		return -1.0
	sync()
	var a: Array = ages.get(id, [])
	if a.is_empty():
		return 0.0
	return clampf(float(a[0]) / shelf(id), 0.0, 1.0)

func fresh_text(id: String) -> String:
	var f := freshness(id)
	if f < 0.0:
		return ""
	return _text_of(id, f)

func _text_of(id: String, f: float) -> String:
	if f >= STALE_AT:
		return "вялое, подгнило: опасно есть" if id in VEG else "несвежее: опасно есть"
	if f >= 0.35:
		return "лежит давно"
	return "свежее"

## Свежесть самой старой штуки в хранилище постройки (подсказка в погребе); "" — не портится или пусто.
func store_text(s: Dictionary, id: String) -> String:
	if not PERISH.has(id):
		return ""
	var a: Array = (s.get("ages", {}) as Dictionary).get(id, [])
	if a.is_empty():
		return "свежее"
	return _text_of(id, clampf(float(a[0]) / shelf(id), 0.0, 1.0))

## Через сколько игровых часов самая старая штука испортится при нынешней погоде (k — множитель
## хранилища: погреб 0,25). -1 — не портится или на таком холоде почти не портится.
func store_hours_left(s: Dictionary, id: String, k: float) -> float:
	if not PERISH.has(id):
		return -1.0
	var a: Array = (s.get("ages", {}) as Dictionary).get(id, [])
	var age: float = float(a[0]) if not a.is_empty() else 0.0
	var rate := temp_rate(_temp()) * k
	if rate < 0.02:
		return -1.0
	return maxf(shelf(id) - age, 0.0) / rate

## Поправка еды: несвежее кормит хуже и травит. stale — freshness() до съедания.
func eat_adjust(e: Array, stale: float) -> Array:
	var out := e.duplicate()
	if stale >= STALE_AT:
		out[0] = float(out[0]) * 0.7
		out[2] = float(out[2]) - 0.05 - 0.15 * (stale - STALE_AT) / (1.0 - STALE_AT)
	return out

# ---------- перенос между коробом и хранилищем ----------

## Возрасты n самых старых штук короба (звать ДО списания вещи) — чтобы положить их в хранилище.
func take_ages(id: String, n: int) -> Array:
	if not PERISH.has(id):
		return []
	sync()
	var a: Array = ages.get(id, [])
	var out: Array = []
	for i in mini(n, a.size()):
		out.append(a[i])
	return out

## Вернуть возраст штуки в короб (звать ПОСЛЕ добавления вещи): продукт не становится свежим от переноса.
func give_age(id: String, age: float) -> void:
	if not PERISH.has(id):
		return
	var n := int(main.inv.get(id, 0))
	var a: Array = ages.get(id, [])
	while a.size() < n - 1:
		a.append(0.0)
	a.append(age)
	a.sort()
	a.reverse()
	while a.size() > n:
		a.pop_back()
	ages[id] = a

# ---------- хранилища построек ----------

## Порча в хранилище s: s["store"] (счёт) и s["ages"] (возрасты). k — множитель постройки.
func step_store(s: Dictionary, dh: float, k: float) -> void:
	var st: Dictionary = s["store"]
	var sa: Dictionary = s.get("ages", {})
	var r := temp_rate(_temp()) * dh * k
	var changed := false
	for id: String in PERISH:
		var n := int(st.get(id, 0))
		var a: Array = sa.get(id, [])
		while a.size() > n:
			a.pop_front()
		while a.size() < n:
			a.append(0.0)
		for i in a.size():
			a[i] = float(a[i]) + r
		while not a.is_empty() and float(a[0]) >= shelf(id):
			a.pop_front()
			st[id] = int(st[id]) - 1
			if int(st[id]) <= 0:
				st.erase(id)
			st[SPOILED] = int(st.get(SPOILED, 0)) + 1
			changed = true
		if a.is_empty():
			sa.erase(id)
		else:
			sa[id] = a
	if not sa.is_empty():
		s["ages"] = sa
	elif s.has("ages"):
		s.erase("ages")
	if changed and main.hero != null and main.hero.state != "dead":
		var hp: Vector3 = main.hero.position
		if Vector2(hp.x - s["pos"].x, hp.z - s["pos"].z).length() < 6.0:
			main._say("В хранилище что-то испортилось")

static func store_k(type: String) -> float:
	match type:
		"cellar":
			return 0.25
		"cache":
			return 0.7
	return 1.0

# ---------- сохранение ----------

func to_save() -> Dictionary:
	sync()
	return {"ages": ages.duplicate(true)}

func from_save(d: Dictionary) -> void:
	ages.clear()
	_warn.clear()
	var src: Dictionary = d.get("ages", {})
	for id: String in src:
		if not PERISH.has(id):
			continue
		var a: Array = []
		for v in src[id]:
			a.append(float(v))
		a.sort()
		a.reverse()
		ages[id] = a
