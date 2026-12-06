#!/usr/bin/env python3 -I
"""Процедурные тайловые текстуры (альбедо + нормали) для «Колеи». Запуск: python3 -I tools/gen_textures.py project/assets/textures"""
import sys, os
import numpy as np
from PIL import Image

N = 512
rng = np.random.default_rng(7)

def fbm(size, octaves, persistence=0.5, seed=0, base=4):
    """Тайловый шум: сумма октав, каждая — случайная сетка, растянутая бикубически (через FFT-фильтр)."""
    r = np.random.default_rng(seed)
    out = np.zeros((size, size))
    amp = 1.0
    tot = 0.0
    for o in range(octaves):
        f = base * (2 ** o)
        g = r.random((f, f))
        # тайловая интерполяция: косинусная по обеим осям
        xs = np.linspace(0, f, size, endpoint=False)
        x0 = np.floor(xs).astype(int)
        t = xs - x0
        t = t * t * (3 - 2 * t)
        x1 = (x0 + 1) % f
        a = g[np.ix_(x0, x0)] * (1 - t)[None, :] * (1 - t)[:, None] + g[np.ix_(x0, x1)] * t[None, :] * (1 - t)[:, None]
        b = g[np.ix_(x1, x0)] * (1 - t)[None, :] * t[:, None] + g[np.ix_(x1, x1)] * t[None, :] * t[:, None]
        out += (a + b) * amp
        tot += amp
        amp *= persistence
    return out / tot

def normal_from_height(h, strength=2.0):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nx, ny, nz = -gx * strength * N / 64.0, -gy * strength * N / 64.0, np.ones_like(h)
    l = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
    n = np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5
    return (n * 255).astype(np.uint8)

def save(path, arr):
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(path)

def tint(h, lo, hi):
    lo = np.array(lo, float); hi = np.array(hi, float)
    return lo[None, None, :] + (hi - lo)[None, None, :] * h[..., None]

def asphalt(out):
    # мокрый асфальт после дождя: тёмный, щебёнка, трещины, потёртая колея. Разметка рисуется отдельной текстурой дороги.
    h = fbm(N, 6, 0.55, 1, 8)
    grit = fbm(N, 3, 0.9, 2, 64)
    crack = np.abs(fbm(N, 5, 0.5, 3, 3) - 0.5)
    crack = np.clip(1 - crack * 22, 0, 1) ** 2
    base = 0.25 + h * 0.18 + (grit - 0.5) * 0.15 - crack * 0.14
    col = tint(np.clip(base, 0, 1), (0.10, 0.10, 0.105), (0.34, 0.34, 0.345))
    save(os.path.join(out, "asphalt_a.png"), col * 255)
    save(os.path.join(out, "asphalt_n.png"), normal_from_height(h * 0.6 + grit * 0.5 - crack * 0.8, 1.6))

def dirt(out):
    # грунтовка: суглинок с галькой
    h = fbm(N, 6, 0.55, 11, 6)
    peb = fbm(N, 2, 0.9, 12, 48)
    pe = np.clip((peb - 0.62) * 6, 0, 1)
    base = 0.35 + h * 0.4 + pe * 0.25
    col = tint(np.clip(base, 0, 1), (0.20, 0.145, 0.095), (0.52, 0.41, 0.29))
    save(os.path.join(out, "dirt_a.png"), col * 255)
    save(os.path.join(out, "dirt_n.png"), normal_from_height(h * 0.8 + pe * 0.8, 2.4))

def mud(out):
    # жидкая грязь после дождя: гладкая, тёмная, с водяными бликами (градиент по высоте; блеск — в шейдере по альфе = влажность)
    h = fbm(N, 5, 0.5, 21, 3)
    ripple = fbm(N, 3, 0.8, 22, 20)
    base = 0.2 + h * 0.5
    col = tint(np.clip(base, 0, 1), (0.085, 0.06, 0.04), (0.27, 0.19, 0.12))
    wet = np.clip((h - 0.55) * 4, 0, 1)
    rgba = np.concatenate([col * 255, (wet * 255)[..., None]], -1)
    Image.fromarray(rgba.astype(np.uint8), "RGBA").save(os.path.join(out, "mud_a.png"))
    save(os.path.join(out, "mud_n.png"), normal_from_height(h * 0.7 + ripple * 0.2, 1.5))

def grass(out):
    # мокрая трава у дороги и на опушке
    h = fbm(N, 6, 0.6, 31, 8)
    blades = fbm(N, 2, 0.9, 32, 96)
    dry = fbm(N, 3, 0.5, 33, 3)
    base = np.clip(0.3 + h * 0.4 + (blades - 0.5) * 0.35, 0, 1)
    g = tint(base, (0.07, 0.12, 0.04), (0.28, 0.40, 0.14))
    d = tint(base, (0.20, 0.18, 0.08), (0.42, 0.38, 0.20))
    m = np.clip((dry - 0.5) * 3, 0, 1)[..., None]
    save(os.path.join(out, "grass_a.png"), (g * (1 - m) + d * m) * 255)
    save(os.path.join(out, "grass_n.png"), normal_from_height(blades * 0.9 + h * 0.3, 1.6))

def forest_floor(out):
    # подстилка: хвоя, шишки, мох
    h = fbm(N, 6, 0.6, 41, 8)
    needles = fbm(N, 2, 0.95, 42, 128)
    moss = np.clip((fbm(N, 4, 0.5, 43, 4) - 0.5) * 4, 0, 1)[..., None]
    base = np.clip(0.3 + h * 0.4 + (needles - 0.5) * 0.4, 0, 1)
    br = tint(base, (0.12, 0.085, 0.05), (0.38, 0.28, 0.17))
    ms = tint(base, (0.05, 0.10, 0.03), (0.18, 0.30, 0.09))
    save(os.path.join(out, "floor_a.png"), (br * (1 - moss * 0.6) + ms * moss * 0.6) * 255)
    save(os.path.join(out, "floor_n.png"), normal_from_height(needles * 0.8 + h * 0.4, 2.0))

def bark(out):
    # кора сосны: вертикальные пластины и борозды; тайлится по высоте
    W, H = 256, 512
    r = np.random.default_rng(51)
    cols = 14
    x = np.linspace(0, cols, W, endpoint=False)
    base = np.zeros((H, W))
    ridge = np.abs(np.sin((x[None, :] + fbm(max(W, H), 3, 0.5, 52, 4)[:H, :W] * 2.2) * np.pi)) 
    n1 = fbm(512, 5, 0.6, 53, 6)[:H, :W]
    n2 = fbm(512, 3, 0.9, 54, 24)[:H, :W]
    groove = np.clip(1 - ridge * 1.1, 0, 1) ** 2
    height = np.clip(0.55 + n1 * 0.5 - groove * 0.55 + (n2 - 0.5) * 0.15, 0, 1)
    col = tint(height, (0.07, 0.05, 0.035), (0.37, 0.26, 0.17))
    # зелёноватый лишайник на влажной коре
    lich = np.clip((fbm(512, 3, 0.6, 55, 4)[:H, :W] - 0.62) * 5, 0, 1)[..., None]
    col = col * (1 - lich * 0.5) + tint(height, (0.06, 0.09, 0.04), (0.22, 0.28, 0.12)) * lich * 0.5
    save(os.path.join(out, "bark_a.png"), col * 255)
    gx = np.roll(height, -1, 1) - np.roll(height, 1, 1)
    gy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    nx, ny, nz = -gx * 6, -gy * 6, np.ones_like(height)
    l = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
    save(os.path.join(out, "bark_n.png"), (np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5) * 255)

def needles(out):
    # карточка еловой лапы: ветка и пучки хвои, RGBA (альфа — для scissor)
    S = 256
    img = np.zeros((S, S, 4), float)
    r = np.random.default_rng(61)
    yy, xx = np.mgrid[0:S, 0:S]
    def line(x0, y0, x1, y1, w, col):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * 1.5) + 2
        for t in np.linspace(0, 1, n):
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            xi, yi = int(x), int(y)
            for dx in range(-int(w), int(w) + 1):
                for dy in range(-int(w), int(w) + 1):
                    if 0 <= xi + dx < S and 0 <= yi + dy < S and dx * dx + dy * dy <= w * w + 0.3:
                        img[yi + dy, xi + dx] = col
    # главная ось снизу вверх
    line(S / 2, S - 4, S / 2, 8, 2.0, (0.20, 0.13, 0.07, 1))
    for k in range(34):
        y = S - 18 - k * (S - 40) / 34
        side = 1 if k % 2 == 0 else -1
        L = (S / 2 - 8) * (0.35 + 0.65 * np.sin(np.pi * (0.12 + 0.82 * k / 34))) * (0.8 + r.random() * 0.3)
        ang = 0.5 + r.random() * 0.25
        x1 = S / 2 + side * L * np.cos(ang * 0.6)
        y1 = y - L * np.sin(ang) * 0.35
        line(S / 2, y, x1, y1, 1.1, (0.2, 0.13, 0.07, 1))
        # хвоинки пучками вдоль веточки
        for q in range(int(10 + L / 4)):
            t = r.random()
            bx, by = S / 2 + (x1 - S / 2) * t, y + (y1 - y) * t
            a = (r.random() - 0.5) * 1.6 + (0 if side > 0 else np.pi)
            a += -0.5 * side
            ln = 9 + r.random() * 9
            g = 0.10 + r.random() * 0.12
            col = (0.05 + g * 0.3, 0.17 + g * 1.2, 0.06 + g * 0.25, 1)
            line(bx, by, bx + np.cos(a) * ln, by + np.sin(a) * ln * 0.8 - 2, 0.75, col)
    out_img = (np.clip(img, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(out_img, "RGBA").save(os.path.join(out, "spruce_branch.png"))

def camo(out):
    # камуфляж (цифрофлора): пятна четырёх тонов с «пикселями»
    S = 256
    a = fbm(S, 5, 0.55, 71, 3)
    b = fbm(S, 5, 0.55, 72, 3)
    q = np.zeros((S, S, 3))
    base = np.array([0.30, 0.34, 0.20])
    q[:] = base
    q[a > 0.52] = [0.43, 0.43, 0.27]
    q[b > 0.56] = [0.22, 0.25, 0.15]
    q[(a + b) > 1.18] = [0.16, 0.14, 0.09]
    # квантование под «цифру»
    blk = 4
    q = q.reshape(S // blk, blk, S // blk, blk, 3).mean((1, 3))
    q = np.kron(q, np.ones((blk, blk, 1)))
    q *= (0.94 + 0.06 * fbm(S, 2, 0.9, 73, 48)[..., None])
    save(os.path.join(out, "camo_a.png"), q * 255)

def road_marks(out):
    # поперечный профиль шоссе 12 м (U — поперёк): обочина, кромка, полосы, сплошные и прерывистая разметка; V тайлится вдоль 8 м
    W, H = 512, 256
    asp = np.array(Image.open(os.path.join(out, "asphalt_a.png")).resize((W, H)), float) / 255.0
    img = asp.copy()
    u = np.linspace(0, 12.0, W)  # метры поперёк
    v = np.linspace(0, 8.0, H)
    # кромки белые сплошные 0.8 м от краёв, осевая прерывистая
    def stripe(x0, w, solid=True):
        m = (np.abs(u - x0) < w / 2)[None, :] * np.ones((H, 1))
        if not solid:
            m = m * ((v % 8.0) < 3.0)[:, None]
        return m
    for m, c in ((stripe(0.8, 0.14), 0.88), (stripe(11.2, 0.14), 0.88), (stripe(6.0, 0.14, False), 0.9)):
        wear = 0.75 + 0.25 * fbm(W, 4, 0.7, 81, 12)[:H, :W]
        img = img * (1 - m[..., None] * 0.9) + m[..., None] * c * wear[..., None]
    # колея в полосах: светлее (отполирована), по краям — пыль/грязь
    for cx in (3.0, 9.0):
        for off in (-0.8, 0.8):
            m = np.exp(-((u - cx - off) ** 2) / 0.12)[None, :]
            img *= (1 - 0.1 * m[..., None])
    shoulder = ((u < 0.35) | (u > 11.65))[None, :, None]
    img = np.where(shoulder, img * 0.8 + np.array([0.05, 0.04, 0.02]), img)
    save(os.path.join(out, "road_a.png"), img * 255)

def birch(out):
    W, H = 256, 512
    n1 = fbm(512, 5, 0.6, 91, 5)[:H, :W]
    n2 = fbm(512, 4, 0.8, 92, 48)[:H, :W]
    base = np.clip(0.80 + (n1 - 0.5) * 0.25 + (n2 - 0.5) * 0.12, 0, 1)
    img = np.stack([base * 0.96, base * 0.95, base * 0.90], -1)
    r = np.random.default_rng(93)
    yy, xx = np.mgrid[0:H, 0:W]
    for _ in range(120):
        cy, cx = r.integers(0, H), r.integers(0, W)
        w, h = r.integers(14, 70), r.integers(2, 7)
        m = (np.abs((xx - cx + W // 2) % W - W // 2) < w) & (np.abs(yy - cy) < h)
        k = (1 - np.sqrt(((xx - cx) / max(w, 1)) ** 2 + ((yy - cy) / max(h, 1)) ** 2)).clip(0, 1) * m
        img *= (1 - 0.8 * k[..., None])
    save(os.path.join(out, "birch_a.png"), img * 255)

def leaf(out):
    S = 256
    img = np.zeros((S, S, 4), float)
    r = np.random.default_rng(101)
    yy, xx = np.mgrid[0:S, 0:S]
    for _ in range(70):
        cx, cy = r.normal(S / 2, S * 0.2), r.normal(S / 2, S * 0.2)
        a = r.random() * np.pi
        L, Wd = 20 + r.random() * 12, 8 + r.random() * 5
        dx, dy = xx - cx, yy - cy
        u = dx * np.cos(a) + dy * np.sin(a)
        v = -dx * np.sin(a) + dy * np.cos(a)
        m = (u / L) ** 2 + (v / Wd) ** 2 < 1
        g = 0.28 + r.random() * 0.2
        shade = 0.7 + 0.3 * (1 - np.abs(v) / Wd)
        col = np.array([0.12 + g * 0.2, 0.28 + g * 0.5, 0.08 + g * 0.1])
        vein = (np.abs(v) < 0.7) & (np.abs(u) < L)
        for ch in range(3):
            img[..., ch] = np.where(m, col[ch] * shade * (1.25 if False else 1.0) * np.where(vein, 1.35, 1.0), img[..., ch])
        img[..., 3] = np.where(m, 1.0, img[..., 3])
    save(os.path.join(out, "leaf_cluster.png"), np.zeros((1, 1, 3)))  # placeholder (удалим ниже)
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGBA").save(os.path.join(out, "leaf_cluster.png"))

def tuft(out):
    S = 256
    img = np.zeros((S, S, 4), float)
    r = np.random.default_rng(111)
    yy, xx = np.mgrid[0:S, 0:S]
    for _ in range(46):
        bx = r.normal(S / 2, S * 0.16)
        h = S * (0.35 + r.random() * 0.6)
        lean = r.normal(0, 0.35)
        wd = 3.2 + r.random() * 2.4
        t = (S - 1 - yy) / h
        cx = bx + lean * (S - 1 - yy) * (t.clip(0, 1) ** 1.2)
        wy = wd * (1 - t.clip(0, 1)) ** 0.8
        m = (t > 0) & (t < 1) & (np.abs(xx - cx) < wy)
        g = 0.35 + r.random() * 0.35
        col = np.array([0.10 + g * 0.25, 0.25 + g * 0.45, 0.06 + g * 0.1])
        for ch in range(3):
            img[..., ch] = np.where(m, col[ch] * (0.7 + 0.5 * t), img[..., ch])
        img[..., 3] = np.where(m, 1.0, img[..., 3])
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGBA").save(os.path.join(out, "grass_tuft.png"))

def rock(out):
    h = fbm(N, 6, 0.6, 121, 5)
    cr = np.abs(fbm(N, 4, 0.5, 122, 4) - 0.5)
    cr = np.clip(1 - cr * 18, 0, 1) ** 2
    lich = np.clip((fbm(N, 3, 0.6, 123, 3) - 0.58) * 5, 0, 1)[..., None]
    base = np.clip(0.38 + h * 0.4 - cr * 0.25, 0, 1)
    g = tint(base, (0.14, 0.14, 0.14), (0.52, 0.51, 0.49))
    l = tint(base, (0.14, 0.17, 0.07), (0.40, 0.44, 0.22))
    save(os.path.join(out, "rock_a.png"), (g * (1 - lich * 0.45) + l * lich * 0.45) * 255)
    save(os.path.join(out, "rock_n.png"), normal_from_height(h + cr * -0.6, 2.2))

def wood(out):
    # доски: вертикальные, серые от дождя
    W = 256
    x = np.linspace(0, 1, W, endpoint=False)
    board = (np.floor(x * 6)).astype(int)
    r = np.random.default_rng(131)
    tone = r.random(6) * 0.3 + 0.35
    n = fbm(256, 5, 0.6, 132, 3)
    grain = fbm(256, 3, 0.9, 133, 96)
    g = np.zeros((W, W))
    for i in range(W):
        g[:, i] = tone[board[i]]
    edge = np.abs(((x * 6) % 1.0) - 0.5) > 0.47
    v = np.clip(g + (n - 0.5) * 0.25 + (grain - 0.5) * 0.2 - edge[None, :] * 0.25, 0, 1)
    save(os.path.join(out, "wood_a.png"), tint(v, (0.10, 0.08, 0.06), (0.52, 0.44, 0.34)) * 255)

def metal(out):
    # крашеный металл с потёртостями и ржавыми подтёками (хаки)
    h = fbm(N, 5, 0.6, 141, 6)
    streak = fbm(N, 3, 0.9, 142, 24)
    sm = np.clip((streak - 0.55) * 4, 0, 1)
    base = np.clip(0.5 + (h - 0.5) * 0.25, 0, 1)
    paint = tint(base, (0.14, 0.17, 0.10), (0.30, 0.34, 0.20))
    rust = tint(base, (0.22, 0.10, 0.05), (0.42, 0.20, 0.09))
    save(os.path.join(out, "metal_a.png"), (paint * (1 - sm[..., None] * 0.55) + rust * sm[..., None] * 0.55) * 255)

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out, exist_ok=True)
    for fn in (asphalt, dirt, mud, grass, forest_floor, bark, needles, camo, road_marks, birch, leaf, tuft, rock, wood, metal):
        fn(out)
        print("ok", fn.__name__)
