extends RefCounted
## Карта мира и туман войны.
## Мир делится на клетки CELL=8 м (N×N); клетка «исследована», когда герой подошёл ближе REVEAL_R.
## Битовая маска хранится в сохранении (раздел main → "fog"), картинка местности рисуется по ней:
## PX пикселей на клетку, цвет — по рельефу, воде, участку леса (раскраска считается один раз при открытии клетки).
## Публичное:
##   setup(main)                       — привязка к миру (после рельефа)
##   reveal(p, r)                      — открыть круг вокруг точки
##   is_explored(x, z) -> bool
##   texture() -> ImageTexture         — карта (прозрачное — неисследованное)
##   landmarks() -> Array              — [{x, z, kind, name}] только в исследованных клетках
##   to_save() / from_save(d)          — сохранение
##   static from_legacy(dict) -> Dictionary — перевод старого explored_map (клетки 16 м) в новый формат

const CELL := 8.0
const PX := 4                    # пикселей на клетку по стороне (2 м на пиксель)
const REVEAL_R := 30.0           # радиус открытия вокруг героя, м

var main: Node3D
var n := 64                      # клеток по стороне
var half := 256.0
var bits := PackedByteArray()    # n*n байт: 1 — исследовано
var count := 0
var img: Image
var tex: ImageTexture
var _dirty := false
var _last_cell := Vector2i(-9999, -9999)

func setup(m: Node3D) -> void:
	main = m
	half = float(m.world_half())
	n = int(round(half * 2.0 / CELL))
	clear()

func clear() -> void:
	bits = PackedByteArray()
	bits.resize(n * n)
	count = 0
	img = Image.create(n * PX, n * PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	tex = ImageTexture.create_from_image(img)
	_dirty = false
	_last_cell = Vector2i(-9999, -9999)

func _idx(x: float, z: float) -> int:
	var ix := floori((x + half) / CELL)
	var iz := floori((z + half) / CELL)
	if ix < 0 or iz < 0 or ix >= n or iz >= n:
		return -1
	return iz * n + ix

func is_explored(x: float, z: float) -> bool:
	var i := _idx(x, z)
	return i >= 0 and bits[i] != 0

func explored_share() -> float:
	return float(count) / float(n * n)

## Открыть клетки, центр которых ближе r к точке. Возвращает число вновь открытых.
func reveal(p: Vector3, r: float = REVEAL_R) -> int:
	var c := Vector2i(floori((p.x + half) / CELL), floori((p.z + half) / CELL))
	if c == _last_cell and r == REVEAL_R:
		return 0
	_last_cell = c
	var fresh := 0
	var k := int(ceil(r / CELL)) + 1
	for dz in range(-k, k + 1):
		for dx in range(-k, k + 1):
			var ix := c.x + dx
			var iz := c.y + dz
			if ix < 0 or iz < 0 or ix >= n or iz >= n:
				continue
			var cx := (float(ix) + 0.5) * CELL - half
			var cz := (float(iz) + 0.5) * CELL - half
			if Vector2(cx - p.x, cz - p.z).length() > r:
				continue
			if bits[iz * n + ix] != 0:
				continue
			bits[iz * n + ix] = 1
			count += 1
			fresh += 1
			_paint_cell(ix, iz)
	if fresh > 0:
		_dirty = true
	return fresh

func texture() -> ImageTexture:
	if _dirty:
		tex.update(img)
		_dirty = false
	return tex

# ---------- раскраска ----------

func _paint_cell(ix: int, iz: int) -> void:
	if main == null or (not main.streamed and (main.terrain_hs as PackedFloat32Array).is_empty()):
		return
	var x0 := float(ix) * CELL - half
	var z0 := float(iz) * CELL - half
	var cxm := x0 + CELL * 0.5
	var czm := z0 + CELL * 0.5
	var zn: int = main.zone(cxm, czm)
	var fd: float = main.forest_density(cxm, czm)
	var rocky: float = main.cliff_k(cxm, czm)
	var step := CELL / float(PX)
	for pz in PX:
		for px in PX:
			var x := x0 + (float(px) + 0.5) * step
			var z := z0 + (float(pz) + 0.5) * step
			var h: float = main.grid_height(x, z)
			var wl: float = main.water_level(x, z)
			var col: Color
			if wl > h + 0.04:
				var depth := clampf((wl - h) / 2.2, 0.0, 1.0)
				col = Color(0.36, 0.60, 0.68).lerp(Color(0.14, 0.30, 0.45), depth)
			else:
				col = Color(0.50, 0.55, 0.30).lerp(Color(0.19, 0.36, 0.19), clampf(fd, 0.0, 1.0))
				if zn == 2:
					col = col.lerp(Color(0.38, 0.44, 0.31), 0.7)
				elif zn == 1:
					col = Color(0.29, 0.25, 0.21).lerp(col, 0.15)
				elif zn == 4:
					col = col.lerp(Color(0.42, 0.37, 0.25), 0.5)
				if rocky > 0.45:
					col = col.lerp(Color(0.44, 0.42, 0.36), clampf((rocky - 0.45) * 1.6, 0.0, 0.7))
				if h - wl < 0.35:
					col = col.lerp(Color(0.62, 0.58, 0.40), 0.5)      # прибрежный песок и ил
				# отмывка рельефа: свет с северо-запада
				var sh: float = (main.grid_height(x - 3.0, z - 3.0) - main.grid_height(x + 3.0, z + 3.0)) * 0.05
				col = Color(clampf(col.r + sh, 0.0, 1.0), clampf(col.g + sh, 0.0, 1.0), clampf(col.b + sh, 0.0, 1.0))
			col.a = 1.0
			img.set_pixel(ix * PX + px, iz * PX + pz, col)

# ---------- ориентиры ----------

const CAMP_KIND := {
	"cabin": ["cabin", "Изба"], "campfire": ["fire", "Костёр"], "clay_oven": ["fire", "Глиняная печь"],
	"cache": ["cache", "Схрон"], "cellar": ["cache", "Погреб"], "well": ["well", "Колодец"],
	"leanto": ["shelter", "Шалаш"], "tree_shelter": ["shelter", "Шалаш у дерева"], "snow_shelter": ["shelter", "Снежная пещера"],
}

func landmarks() -> Array:
	var out: Array = []
	if main == null:
		return out
	if main.camp != null:
		for s: Dictionary in main.camp.list:
			var t := String(s.get("type", ""))
			if not CAMP_KIND.has(t):
				continue
			var p: Vector3 = s["pos"]
			if not is_explored(p.x, p.z):
				continue
			out.append({"x": p.x, "z": p.z, "kind": CAMP_KIND[t][0], "name": CAMP_KIND[t][1]})
	if main.raft != null and bool(main.raft.get("has")):
		var rp: Vector3 = main.raft.pos
		if is_explored(rp.x, rp.z):
			out.append({"x": rp.x, "z": rp.z, "kind": "raft", "name": "Плот"})
	if main.locations != null:
		for s: Dictionary in main.locations.sites:
			if bool(s.get("seen", false)):
				var sp: Vector3 = s["pos"]
				out.append({"x": sp.x, "z": sp.z, "kind": "site", "name": String(s["name"])})
	return out

# ---------- сохранение ----------

func to_save() -> Dictionary:
	var packed := PackedByteArray()
	packed.resize((n * n + 7) >> 3)
	for i in n * n:
		if bits[i] != 0:
			packed[i >> 3] = packed[i >> 3] | (1 << (i & 7))
	return {"n": n, "bits": Marshalls.raw_to_base64(packed)}

func from_save(d: Dictionary) -> void:
	clear()
	if int(d.get("n", 0)) != n:
		return
	var packed := Marshalls.base64_to_raw(String(d.get("bits", "")))
	if packed.size() != (n * n + 7) >> 3:
		return
	for i in n * n:
		if (packed[i >> 3] >> (i & 7)) & 1 == 1:
			bits[i] = 1
			count += 1
	for iz in n:
		for ix in n:
			if bits[iz * n + ix] != 0:
				_paint_cell(ix, iz)
	_dirty = true

## Старый формат: explored_map {"gx,gz": {...}} по клеткам 16 м (индекс floor(x/16)) → маска клеток 8 м.
static func from_legacy(old: Dictionary, size: float = 512.0) -> Dictionary:
	var nn := int(round(size / CELL))
	var packed := PackedByteArray()
	packed.resize((nn * nn + 7) >> 3)
	var hf := int(round(size * 0.5 / 16.0))
	for key: Variant in old:
		var parts := String(key).split(",")
		if parts.size() != 2:
			continue
		var gx := int(parts[0]) + hf
		var gz := int(parts[1]) + hf
		for dz in 2:
			for dx in 2:
				var ix := gx * 2 + dx
				var iz := gz * 2 + dz
				if ix < 0 or iz < 0 or ix >= nn or iz >= nn:
					continue
				var i := iz * nn + ix
				packed[i >> 3] = packed[i >> 3] | (1 << (i & 7))
	return {"n": nn, "bits": Marshalls.raw_to_base64(packed)}
