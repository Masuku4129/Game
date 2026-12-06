#!/usr/bin/env python3
"""Процедурные тайловые текстуры (1024²): альбедо(+шероховатость в альфе) и нормали. Запуск из kamaz_road/: python3 -I tools/gen_textures.py"""
import os
import numpy as np
from PIL import Image, ImageDraw
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, map_coordinates

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'textures')
os.makedirs(OUT, exist_ok=True)
N = 1024


def fnoise(n, beta, seed):
    """Тайловый шум 1/f^beta, нормирован в [-1,1]."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(n)[:, None] ** 2 + np.fft.fftfreq(n)[None, :] ** 2
    f[0, 0] = 1
    spec = (r.standard_normal((n, n)) + 1j * r.standard_normal((n, n))) / f ** (beta / 2)
    spec[0, 0] = 0
    a = np.fft.ifft2(spec).real
    a -= a.min()
    a /= a.max() + 1e-9
    return a * 2 - 1


def voronoi(n, count, seed):
    """Периодическая диаграмма Вороного: расстояния до ближайшей и второй точки + индекс."""
    r = np.random.default_rng(seed)
    pts = r.random((count, 2)) * n
    tr = cKDTree(pts, boxsize=n)
    g = np.stack(np.meshgrid(np.arange(n) + 0.5, np.arange(n) + 0.5, indexing='ij'), -1).reshape(-1, 2)
    d, i = tr.query(g, k=2)
    return d[:, 0].reshape(n, n), d[:, 1].reshape(n, n), i[:, 0].reshape(n, n), pts


def to_normal(h, strength):
    dx = np.roll(h, -1, 1) - np.roll(h, 1, 1)
    dz = np.roll(h, -1, 0) - np.roll(h, 1, 0)
    nx, nz, ny = -dx * strength, -dz * strength, np.ones_like(h)
    l = np.sqrt(nx ** 2 + nz ** 2 + ny ** 2)
    return np.stack([nx / l, nz / l, ny / l], -1) * 0.5 + 0.5


def save(name, rgb, rough, h, nstr):
    a = np.concatenate([np.clip(rgb, 0, 1), np.clip(rough, 0, 1)[..., None]], -1)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8), 'RGBA').save(os.path.join(OUT, name + '_a.png'), optimize=True)
    nm = to_normal(h, nstr)
    Image.fromarray((np.clip(nm, 0, 1) * 255 + 0.5).astype(np.uint8), 'RGB').save(os.path.join(OUT, name + '_n.png'), optimize=True)
    print('✓', name)


def asphalt():
    base = 0.17 + 0.05 * fnoise(N, 2.2, 1) + 0.02 * fnoise(N, 1.0, 2)
    # щебень: мелкие светлые и тёмные зёрна
    gr = fnoise(N, 0.2, 3)
    grains = np.clip(gr * 1.8, -1, 1)
    d1, d2, idx, _ = voronoi(N, 90000, 4)
    stone = np.random.default_rng(5).random(90000)[idx]
    rgb = base[..., None] * np.array([1.0, 1.0, 1.02])
    rgb = rgb + (0.07 * (stone - 0.45) * (d1 < 2.2))[..., None]
    rgb = rgb + 0.025 * grains[..., None]
    # колеи: более тёмные полосы и жирные пятна
    rgb *= (1 - 0.15 * np.clip(fnoise(N, 2.8, 6), 0, 1))[..., None]
    # трещины
    cr = np.abs(fnoise(N, 2.6, 7))
    crack = np.clip(1 - cr / 0.012, 0, 1) * (fnoise(N, 2.0, 8) > 0.15)
    rgb *= (1 - 0.65 * crack)[..., None]
    h = 0.5 * grains * 0.03 + (d1 < 2.0) * 0.04 * (stone - 0.4) - crack * 0.06
    rough = 0.78 + 0.12 * fnoise(N, 1.5, 9) - 0.1 * np.clip(fnoise(N, 2.5, 10), 0, 1)
    save('asphalt', rgb, rough, h, 40.0)


def gravel():
    d1, d2, idx, pts = voronoi(N, 2600, 11)
    r = np.random.default_rng(12)
    tone = r.random(2600)
    hue = r.random(2600)
    t = tone[idx]
    base = np.array([[0.42, 0.40, 0.37], [0.55, 0.52, 0.47], [0.36, 0.33, 0.29], [0.50, 0.44, 0.36]])
    pick = (hue[idx] * 4).astype(int) % 4
    col = base[pick] * (0.7 + 0.5 * t)[..., None]
    edge = np.clip((d2 - d1) / 3.0, 0, 1)         # у границ зёрен — щели
    stone_h = np.clip((d2 - d1) / 9.0, 0, 1) ** 0.6
    rgb = col * (0.40 + 0.60 * edge[..., None]) * (0.92 + 0.08 * fnoise(N, 0.5, 13)[..., None])
    # земля/пыль между камнями
    dust = np.array([0.28, 0.24, 0.19])
    rgb = rgb * edge[..., None] + dust * (1 - edge[..., None]) * (0.8 + 0.2 * fnoise(N, 1.5, 14)[..., None]) * 1.0
    rgb *= (0.9 + 0.1 * fnoise(N, 2.0, 15))[..., None]
    save('gravel', rgb, 0.85 - 0.15 * edge, stone_h * 0.9 + 0.1 * fnoise(N, 0.8, 16), 55.0)


def mud():
    f1 = fnoise(N, 2.4, 20)
    f2 = fnoise(N, 1.4, 21)
    f3 = fnoise(N, 0.6, 22)
    # потоки/складки: гребни по абсолютному значению шума
    ridge = 1 - np.abs(fnoise(N, 2.0, 23))
    h = 0.55 * f1 + 0.22 * f2 + 0.05 * f3 + 0.35 * ridge ** 3
    wet = np.clip(0.5 + 0.9 * fnoise(N, 2.2, 24), 0, 1)       # где мокро
    dark = np.array([0.105, 0.075, 0.05])
    light = np.array([0.30, 0.22, 0.14])
    t = np.clip(0.45 + 0.5 * h + 0.25 * f2, 0, 1)
    rgb = dark[None, None] * (1 - t[..., None]) + light[None, None] * t[..., None]
    rgb *= (1 - 0.45 * wet)[..., None]
    # вкрапления камешков и соломы
    d1, d2, idx, _ = voronoi(N, 5200, 25)
    pe = np.random.default_rng(26).random(5200)[idx]
    st = (d1 < 3.2) & (pe > 0.55)
    rgb = np.where(st[..., None], rgb * 0.4 + np.array([0.28, 0.26, 0.24]) * (0.5 + 0.7 * pe[..., None]) * 0.6, rgb)
    h = h + st * 0.25 * (1 - d1 / 3.2)
    rough = 0.9 - 0.62 * wet + 0.05 * f3
    save('mud', rgb, rough, h, 38.0)


def litter():
    """Хвойная подстилка: иглы, шишки, мох."""
    img = Image.new('RGB', (N, N), (62, 44, 28))
    hm = Image.new('L', (N, N), 100)
    d = ImageDraw.Draw(img)
    dh = ImageDraw.Draw(hm)
    r = np.random.default_rng(31)
    base = fnoise(N, 2.0, 32)
    arr = np.array(img).astype(float)
    arr *= (0.8 + 0.25 * base)[..., None]
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    cols = [(122, 82, 44), (96, 64, 34), (141, 99, 52), (74, 56, 34), (110, 84, 52), (58, 66, 36), (150, 116, 70)]
    for k in range(52000):
        x, y = r.random() * N, r.random() * N
        a = r.random() * np.pi
        L = 9 + r.random() * 14
        c = cols[int(r.random() * len(cols))]
        c = tuple(int(v * (0.8 + 0.4 * r.random())) for v in c)
        # парные иглы
        for off in (-1.0, 1.0):
            x2, y2 = x + np.cos(a) * L, y + np.sin(a) * L
            for ox in (-N, 0, N):
                for oy in (-N, 0, N):
                    d.line([(x + ox + off * 0.6, y + oy), (x2 + ox + off * 0.6, y2 + oy)], fill=c, width=1)
                    dh.line([(x + ox + off * 0.6, y + oy), (x2 + ox + off * 0.6, y2 + oy)], fill=int(120 + 90 * r.random()), width=1)
    # мох — зелёные пятна
    moss = np.clip(fnoise(N, 2.4, 33) * 1.8 - 0.7, 0, 1) * (0.7 + 0.3 * fnoise(N, 0.3, 34))
    arr = np.array(img).astype(float) / 255
    mc = np.array([0.18, 0.28, 0.10]) * (0.7 + 0.5 * fnoise(N, 0.6, 35)[..., None])
    arr = arr * (1 - moss[..., None] * 0.85) + mc * moss[..., None] * 0.85
    # шишки: тёмные эллипсы
    d1, d2, idx, _ = voronoi(N, 90, 36)
    cone = np.clip(1 - d1 / 11.0, 0, 1) * (np.random.default_rng(37).random(90)[idx] > 0.7)
    arr = arr * (1 - 0.6 * cone[..., None]) + np.array([0.22, 0.14, 0.08]) * 0.6 * cone[..., None]
    h = np.array(hm).astype(float) / 255
    h = gaussian_filter(h, 0.6) + 0.35 * cone + 0.15 * moss
    save('litter', arr, 0.9 - 0.2 * moss, h, 18.0)


def grass():
    """Поздняя осень: пожухшая трава, жёлто-зелёная, с прорехами."""
    r = np.random.default_rng(41)
    base = 0.5 + 0.5 * fnoise(N, 2.0, 42)
    img = np.zeros((N, N, 3))
    c0 = np.array([0.20, 0.22, 0.10])
    c1 = np.array([0.43, 0.40, 0.17])
    c2 = np.array([0.30, 0.17, 0.09])
    patch = np.clip(fnoise(N, 2.4, 43) * 1.4, -1, 1) * 0.5 + 0.5
    img = c0 * (1 - patch[..., None]) + c1 * patch[..., None]
    img = img * (1 - 0.3 * np.clip(fnoise(N, 2.0, 44), 0, 1)[..., None]) + c2 * 0.3 * np.clip(fnoise(N, 2.0, 44), 0, 1)[..., None]
    im = Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8))
    hm = Image.new('L', (N, N), 90)
    d = ImageDraw.Draw(im)
    dh = ImageDraw.Draw(hm)
    for k in range(70000):
        x, y = r.random() * N, r.random() * N
        a = -np.pi / 2 + (r.random() - 0.5) * 1.2 + (r.random() < 0.15) * (r.random() - 0.5) * 3
        L = 12 + r.random() * 26
        t = r.random()
        col = tuple(int(255 * v) for v in (c0 * (1 - t) + c1 * t) * (0.65 + 0.75 * r.random()))
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                d.line([(x + ox, y + oy), (x + ox + np.cos(a) * L, y + oy + np.sin(a) * L)], fill=col, width=1)
                dh.line([(x + ox, y + oy), (x + ox + np.cos(a) * L, y + oy + np.sin(a) * L)], fill=int(110 + 120 * r.random()), width=1)
    arr = np.array(im).astype(float) / 255
    h = gaussian_filter(np.array(hm).astype(float) / 255, 0.7)
    save('grass', arr, 0.9 + 0 * h, h, 14.0)


def bark():
    """Кора сосны: пластины, красно-коричневая; тайл по U (вокруг ствола) и V."""
    h = 0.5 * fnoise(N, 2.6, 51)
    d1, d2, idx, _ = voronoi(N, 420, 52)
    # вытянутые пластины: растягиваем по вертикали (v)
    n = N
    yy, xx = np.meshgrid(np.arange(n), np.arange(n), indexing='ij')
    r = np.random.default_rng(53)
    pts = np.stack([r.random(520) * n, r.random(520) * n], 1)
    pts_s = pts.copy()
    tr = cKDTree(np.stack([pts[:, 0] * 0.22, pts[:, 1]], 1), boxsize=[n * 0.22, n])
    g = np.stack([xx.ravel() * 0.22, yy.ravel()], -1)
    d, i = tr.query(g, k=2)
    d1 = d[:, 0].reshape(n, n)
    d2 = d[:, 1].reshape(n, n)
    idx = i[:, 0].reshape(n, n)
    plate = np.random.default_rng(54).random(520)[idx]
    crack = np.clip(1 - (d2 - d1) / 2.2, 0, 1)
    top = np.array([0.55, 0.30, 0.17])
    mid = np.array([0.30, 0.19, 0.12])
    dk = np.array([0.08, 0.055, 0.04])
    rgb = (mid * (1 - plate[..., None]) + top * plate[..., None]) * (0.75 + 0.4 * fnoise(N, 1.4, 55)[..., None])
    rgb = rgb * (1 - 0.8 * crack[..., None]) + dk * 0.8 * crack[..., None]
    rgb *= (0.85 + 0.2 * fnoise(N, 0.4, 56))[..., None]
    hh = (1 - crack) * (0.6 + 0.4 * plate) + 0.05 * fnoise(N, 1.0, 57)
    save('bark', rgb, 0.92 - 0 * hh, hh, 30.0)


def birch_bark():
    r = np.random.default_rng(61)
    base = np.full((N, N, 3), 0.80) * np.array([1.0, 0.99, 0.95])
    base *= (0.9 + 0.12 * fnoise(N, 2.2, 62))[..., None]
    # чёрные горизонтальные «чечевички»
    img = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    hm = Image.new('L', (N, N), 128)
    dh = ImageDraw.Draw(hm)
    for k in range(900):
        x, y = r.random() * N, r.random() * N
        w = 20 + r.random() * 90
        hgt = 3 + r.random() * 9
        col = int(15 + 40 * r.random())
        for ox in (-N, 0, N):
            d.ellipse([x + ox - w / 2, y - hgt / 2, x + ox + w / 2, y + hgt / 2], fill=(col, col, col - 3))
            dh.ellipse([x + ox - w / 2, y - hgt / 2, x + ox + w / 2, y + hgt / 2], fill=210)
    arr = np.array(img).astype(float) / 255
    arr = gaussian_filter(arr, (0.8, 0.8, 0))
    h = gaussian_filter(np.array(hm).astype(float) / 255, 1.0)
    save('birch', arr, 0.8 + 0 * h, h, 16.0)


def metal_paint_dirt():
    """Грязевая маска для кузова: альбедо брызг/подтёков (в RGB — коричневое, в A — сила)."""
    f = fnoise(N, 2.3, 71)
    sp = np.clip((fnoise(N, 0.8, 72) - 0.35) * 3, 0, 1)
    m = np.clip(0.5 + 0.6 * f, 0, 1) * 0.6 + sp * 0.4
    col = np.array([0.20, 0.14, 0.09]) * (0.8 + 0.4 * fnoise(N, 1.2, 73)[..., None])
    a = np.concatenate([col, m[..., None]], -1)
    Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8), 'RGBA').save(os.path.join(OUT, 'dirt_mask.png'), optimize=True)
    print('✓ dirt_mask')


def water_normal():
    h = 0.6 * fnoise(N, 2.2, 81) + 0.4 * fnoise(N, 1.2, 82)
    nm = to_normal(h, 70.0)
    Image.fromarray((nm * 255 + 0.5).astype(np.uint8), 'RGB').save(os.path.join(OUT, 'water_n.png'), optimize=True)
    print('✓ water_n')


def clouds():
    f = (fnoise(1024, 2.6, 91) * 0.5 + 0.5) * 0.65 + (fnoise(1024, 1.6, 92) * 0.5 + 0.5) * 0.35
    Image.fromarray((np.clip(f, 0, 1) * 255).astype(np.uint8), 'L').save(os.path.join(OUT, 'clouds.png'), optimize=True)
    print('✓ clouds')


if __name__ == '__main__':
    asphalt(); gravel(); mud(); litter(); grass(); bark(); birch_bark(); metal_paint_dirt(); water_normal(); clouds()
