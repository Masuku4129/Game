#!/usr/bin/env python3
"""Запекание КамАЗа из исходного GLB (AI-модель, одна сетка с текстурой) в compact-формат KMZ2 для игры.
Что делает: режет сетку на кузов / 6 колёс / 2 двери кабины, переводит текстуру в палитру игры (цвета вершин),
переносит в метры и в оси Godot (−Z — вперёд, +X — вправо). Запуск: python3 tools/kamaz_bake.py src.glb assets/models/kamaz.kmz
Формат: "KMZ2", u8 число частей, u32 длина JPEG + JPEG-текстура (1024²);  на часть: 16 байт имя, 3×f32 pivot, u32 nv, u32 ni, nv×(3×f32 pos, 3×i8 norm, u8 pad, 4×u8 rgba (a — свечение), 2×u16 UV), ni×u16."""
import struct, json, io, sys
import numpy as np
from PIL import Image

K = 3.85                        # метров на единицу модели (длина 2 ед. → 7,7 м)
WHEELS = [(-0.60, -0.26, +1), (0.25, -0.26, +1), (0.59, -0.26, +1)]  # (x, y, —) оси; R ниже
WR = 0.155
DOOR = dict(x0=-0.905, x1=-0.525, y0=-0.10, y1=0.28)

# палитра игры (как в vehicle_geo.gd), линейный sRGB не нужен — Godot берёт vertex_color_use_as_albedo в sRGB
OLIVE = np.array([0.35, 0.41, 0.26]); FRAME = np.array([0.15, 0.15, 0.17]); RUBBER = np.array([0.075, 0.075, 0.08])
GLASS = np.array([0.12, 0.17, 0.20]); STEEL = np.array([0.28, 0.29, 0.31]); LAMP_O = np.array([1.0, 0.55, 0.12]); LAMP_W = np.array([1.0, 0.92, 0.7])

def load(path):
    f = open(path, 'rb').read()
    l, = struct.unpack('<I', f[12:16]); j = json.loads(f[20:20 + l])
    off = 20 + l; bl, = struct.unpack('<I', f[off:off + 4]); b = f[off + 8:off + 8 + bl]
    def acc(i):
        a = j['accessors'][i]; bv = j['bufferViews'][a['bufferView']]
        nc = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]
        dt = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[a['componentType']]
        return np.frombuffer(b, dt, a['count'] * nc, bv.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(a['count'], nc)
    pr = j['meshes'][0]['primitives'][0]; A = pr['attributes']
    pos = acc(A['POSITION']).copy(); nor = acc(A['NORMAL']).copy(); uv = acc(A['TEXCOORD_0']).copy()
    idx = acc(pr['indices']).ravel().reshape(-1, 3).astype(np.int64)
    ti = j['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index']
    bv = j['bufferViews'][j['images'][j['textures'][ti]['source']]['bufferView']]
    tex = Image.open(io.BytesIO(b[bv.get('byteOffset', 0):bv.get('byteOffset', 0) + bv['byteLength']])).convert('RGB')
    return pos, nor, uv, idx, np.asarray(tex).astype(np.float32) / 255.0

def sample(tex, uv):
    H, W, _ = tex.shape
    x = np.clip(uv[:, 0] * W - 0.5, 0, W - 1.001); y = np.clip(uv[:, 1] * H - 0.5, 0, H - 1.001)
    x0 = x.astype(int); y0 = y.astype(int); fx = (x - x0)[:, None]; fy = (y - y0)[:, None]
    c = (tex[y0, x0] * (1 - fx) * (1 - fy) + tex[y0, x0 + 1] * fx * (1 - fy) + tex[y0 + 1, x0] * (1 - fx) * fy + tex[y0 + 1, x0 + 1] * fx * fy)
    return c

def palette(c, tire, P=None, idx=None):
    """Цвет текстуры → цвет палитры + флаг свечения. Текстура у модели блёклая: ориентируемся на яркость и тёплый/холодный оттенок."""
    r, g, bl = c[:, 0], c[:, 1], c[:, 2]
    mx = c.max(1); mn = c.min(1)
    s = np.where(mx > 1e-4, (mx - mn) / np.maximum(mx, 1e-4), 0)
    lum = 0.3 * r + 0.59 * g + 0.11 * bl
    out = np.zeros_like(c); emit = np.zeros(len(c))
    orange = (r > 0.55) & (r > g * 1.3) & (g > bl * 1.4) & (s > 0.5)
    white = (mx > 0.78) & (s < 0.2)
    glass = (bl > r + 0.012) & (lum < 0.5)
    kk = np.clip(lum / 0.36, 0.85, 1.15)
    if idx is not None:                                   # сглаживаем пятнистость краски по соседним вершинам
        e = np.concatenate([idx[:, [0, 1]], idx[:, [1, 2]], idx[:, [2, 0]]])
        for _ in range(10):
            t = kk.copy(); n = np.ones(len(kk))
            np.add.at(t, e[:, 0], kk[e[:, 1]]); np.add.at(n, e[:, 0], 1)
            np.add.at(t, e[:, 1], kk[e[:, 0]]); np.add.at(n, e[:, 1], 1)
            kk = t / n
    k = (1.0 + 0.5 * (kk - 1.0))[:, None]
    out[:] = OLIVE * k                                   # краска кузова/кабины
    out[lum < 0.265] = FRAME                             # шасси, рама, тени
    neutral = (lum >= 0.265) & (s < 0.06)
    high = (P[:, 1] > 0.35 * K) if P is not None else np.zeros(len(c), bool)   # выше ~1,3 м от земли: стёкла и окантовка
    out[neutral & ~high] = STEEL                         # нейтрально-серое внизу — металл
    out[neutral & high] = GLASS                          # вверху — стёкла
    out[glass] = GLASS
    out[tire & (lum < 0.4)] = (RUBBER * np.clip(lum / 0.2, 0.7, 1.6)[:, None])[tire & (lum < 0.4)]
    out[white] = LAMP_W; emit[white] = 0.6
    out[orange] = LAMP_O; emit[orange] = 1.0
    return np.clip(out, 0, 1), emit

def smooth_normals(P, idx, passes=14):
    """Нормали из геометрии: сначала усредняем по совпадающим позициям (швы UV), затем размываем по соседям."""
    fn = np.cross(P[idx[:, 1]] - P[idx[:, 0]], P[idx[:, 2]] - P[idx[:, 0]])
    key = np.round(P * 1e4).astype(np.int64)
    _, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.ravel(); m = inv.max() + 1
    acc = np.zeros((m, 3))
    for k in range(3): np.add.at(acc, inv[idx[:, k]], fn)
    e = np.concatenate([idx[:, [0, 1]], idx[:, [1, 2]], idx[:, [2, 0]]])
    a = inv[e[:, 0]]; b = inv[e[:, 1]]
    for _ in range(passes):
        nxt = acc / np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-9)
        t = nxt.copy()
        np.add.at(t, a, nxt[b]); np.add.at(t, b, nxt[a])
        acc = t
    n = acc / np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-9)
    return n[inv]

def to_game(p):   # модель (x вперёд −, y вверх, z влево +) → Godot (X вправо, Y вверх, −Z вперёд), метры, ноль по земле
    q = np.empty_like(p, dtype=np.float64)
    q[:, 0] = -p[:, 2] * K; q[:, 1] = (p[:, 1] + 0.415) * K; q[:, 2] = p[:, 0] * K
    return q

def pack(name, pivot, P, N, C, E, UV, tris):
    used, inv = np.unique(tris.ravel(), return_inverse=True)
    idx = inv.astype(np.uint16)
    v = P[used] - pivot
    n = np.clip(np.round(N[used] * 127), -127, 127).astype(np.int8)
    col = np.zeros((len(used), 4), np.uint8); col[:, :3] = np.round(C[used] * 255); col[:, 3] = np.round(E[used] * 255)
    b = name.encode().ljust(16, b'\0') + struct.pack('<3fII', *pivot, len(used), len(idx))
    rec = np.zeros(len(used), dtype=[('p', '<f4', 3), ('n', 'i1', 3), ('pad', 'u1'), ('c', 'u1', 4), ('uv', '<u2', 2)])
    rec['p'] = v; rec['n'] = n; rec['c'] = col
    rec['uv'] = np.clip(np.round(UV[used] * 65535), 0, 65535).astype(np.uint16)
    return b + rec.tobytes() + idx.tobytes()

def lighten_glass(tex, uv, idx, C):
    """Стёкла в текстуре почти чёрные: закрашиваем UV-острова стёкол светлым голубовато-серым, оставляя блики и тени."""
    from PIL import ImageDraw
    H, W, _ = tex.shape
    gl = (np.abs(C - GLASS).sum(1) < 0.05)
    sel = gl[idx].all(1)
    m = Image.new('L', (W, H), 0); dr = ImageDraw.Draw(m)
    for tri in idx[sel]:
        dr.polygon([(float(uv[i, 0] * W), float(uv[i, 1] * H)) for i in tri], fill=255)
    mk = np.asarray(m.filter(__import__('PIL.ImageFilter', fromlist=['x']).GaussianBlur(1.2))).astype(np.float32)[..., None] / 255.0
    lum = (0.3 * tex[..., 0] + 0.59 * tex[..., 1] + 0.11 * tex[..., 2])[..., None]
    gcol = np.array([0.30, 0.38, 0.42]) * (0.75 + 1.6 * lum)
    print('стёкол: %d треугольников' % sel.sum())
    return np.clip(tex * (1 - mk) + gcol * mk, 0, 1)

def grade_texture(tex_arr, size=1024):
    """Текстура модели → в стиль игры: чуть светлее, насыщеннее, оливковый оттенок; JPEG 1024²."""
    import io
    t = np.clip(tex_arr, 0, 1)
    t = t ** 0.82 * 1.12
    g = (0.3 * t[..., 0] + 0.59 * t[..., 1] + 0.11 * t[..., 2])[..., None]
    t = g + (t - g) * 1.32
    t = t * np.array([1.0, 1.05, 0.9])
    t = np.clip(t, 0, 1)
    im = Image.fromarray((t * 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)
    bio = io.BytesIO(); im.save(bio, 'JPEG', quality=84, optimize=True)
    return bio.getvalue()

def main(src, dst):
    pos, nor, uv, idx, tex = load(src)
    cen = pos[idx].mean(1)                                   # центры треугольников (модельные оси)
    part = np.zeros(len(idx), np.int32)                      # 0 кузов, 1..6 колёса, 7 дверь +z (водитель), 8 дверь −z
    wheel_info = []
    for i, (cx, cy, _) in enumerate(WHEELS):
        d = np.hypot(cen[:, 0] - cx, cen[:, 1] - cy)
        for side in (+1, -1):
            sel = (d < WR + 0.002) & (cen[:, 2] * side > 0.15)
            part[sel] = 1 + i * 2 + (0 if side > 0 else 1)
            zc = np.abs(pos[idx[sel]].reshape(-1, 3)[:, 2]).mean()
            wheel_info.append((cx, cy, side * zc))
    for side, pid in ((+1, 7), (-1, 8)):
        sel = (part == 0) & (cen[:, 0] > DOOR['x0']) & (cen[:, 0] < DOOR['x1']) & (cen[:, 1] > DOOR['y0']) & (cen[:, 1] < DOOR['y1']) & (cen[:, 2] * side > 0.27)
        part[sel] = pid
    print('треугольников по частям:', np.bincount(part, minlength=9))
    # ориентация треугольников по исходным нормалям (у AI-сетки обход местами вывернут → крыша «пропадала»)
    fnm = np.cross(pos[idx[:, 1]] - pos[idx[:, 0]], pos[idx[:, 2]] - pos[idx[:, 0]])
    nm = nor[idx].sum(1)
    flip = (fnm * nm).sum(1) < 0
    print('перевёрнуто треугольников: %d из %d' % (flip.sum(), len(idx)))
    idx[flip] = idx[flip][:, [0, 2, 1]]
    P = to_game(pos); N = smooth_normals(P, idx)
    col = sample(tex, uv)
    tire = np.zeros(len(pos), bool)
    for p in range(1, 7):
        tire[np.unique(idx[part == p].ravel())] = True
    C, E = palette(col, tire, P, idx)
    tex = lighten_glass(tex, uv, idx, C)
    jpg = grade_texture(tex)
    out = [b'KMZ2', bytes([9]), struct.pack('<I', len(jpg)), jpg]
    names = ['body'] + ['wheel_%s%d' % ('l' if k % 2 == 0 else 'r', k // 2) for k in range(6)] + ['door_l', 'door_r']
    for pid in range(9):
        t = idx[part == pid]
        if pid == 0: pivot = np.zeros(3)
        elif pid <= 6:
            cx, cy, zc = wheel_info[pid - 1]; pivot = to_game(np.array([[cx, cy, zc]]))[0]
        else:
            side = +1 if pid == 7 else -1
            pivot = to_game(np.array([[DOOR['x0'], (DOOR['y0'] + DOOR['y1']) / 2, side * 0.30]]))[0]
        out.append(pack(names[pid], pivot, P, N, C, E, uv, t))
    open(dst, 'wb').write(b''.join(out))
    print('записано', dst, sum(len(o) for o in out) // 1024, 'КБ')
    for n, pv in zip(names, [None] * 9): pass
    print('колёса (модель):', [tuple(round(float(x), 3) for x in w) for w in wheel_info])
    mm = P.min(0), P.max(0); print('габариты, м:', np.round(mm[1] - mm[0], 2), 'min', np.round(mm[0], 2))

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
