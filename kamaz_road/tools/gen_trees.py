#!/usr/bin/env python3
"""Деревья и подлесок: сосна, ель, берёза (по 3 варианта × 3 LOD), кусты, трава, папоротник, иван-чай, пни, брёвна.
Геометрия настоящая (трубы стволов и ветвей, объёмные пучки хвои/листвы), без карточек и примитивов.
Запуск из kamaz_road/: python3 -I tools/gen_trees.py"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kms import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'models')
os.makedirs(OUT, exist_ok=True)


def bark_color_fn(base_lo, base_hi):
    lo, hi = np.asarray(base_lo, float), np.asarray(base_hi, float)

    def fn(t, a):
        c = lo * (1 - t) + hi * t
        c = c * (0.92 + 0.08 * np.sin(a * 5))
        return np.append(c, 1.0)
    return fn


def trunk_path(H, rng, bend=0.35, n=14):
    ys = np.linspace(0, H, n)
    ph = rng.random() * 6.28
    ax = rng.standard_normal() * bend
    az = rng.standard_normal() * bend
    pts = np.stack([ax * np.sin(ys / H * 2.2 + ph) * (ys / H) ** 1.3, ys, az * np.sin(ys / H * 1.9 + ph * 1.3) * (ys / H) ** 1.3], 1)
    return pts


def stubs(path, H, rng, n, y_max_frac=0.45):
    """Сухие сучки на нижней части ствола (настоящая геометрия)."""
    m = Mesh()
    for k in range(n):
        y = rng.uniform(0.7, H * y_max_frac)
        a = rng.random() * 6.28
        base = np.array([np.interp(y, path[:, 1], path[:, 0]), y, np.interp(y, path[:, 1], path[:, 2])])
        d = np.array([np.cos(a), rng.uniform(-0.1, 0.4), np.sin(a)])
        d /= np.linalg.norm(d)
        L = rng.uniform(0.15, 0.55)
        pts = np.array([base, base + d * L * 0.5, base + d * L + np.array([0, -0.03, 0])])
        m.merge(tube(pts, np.array([0.022, 0.014, 0.004]), 4, bark_color_fn((0.28, 0.24, 0.2), (0.33, 0.28, 0.23)), uv_v_scale=1.0))
    return m


def pine(seed, lod):
    rng = np.random.default_rng(seed)
    H = rng.uniform(11.0, 15.0)
    segs = {0: 16, 1: 8, 2: 4}[lod]
    sides = {0: 10, 1: 6, 2: 4}[lod]
    path = trunk_path(H, rng, bend=0.25, n=segs + 1)
    t = np.linspace(0, 1, segs + 1)
    r0 = 0.145 * (H / 13.0)
    radii = r0 * (1 - 0.92 * t ** 0.9) + 0.016
    radii[0] *= 1.28
    if lod > 0:
        radii[1] *= 1.08
    bark = tube(path, radii, sides, bark_color_fn((0.30, 0.25, 0.21), (0.66, 0.37, 0.19)), uv_v_scale=0.55, cap_end=True, wobble=0.035 if lod == 0 else 0.0, rng=rng)
    if lod == 0:
        bark.merge(stubs(path, H, rng, 28))
    fol = Mesh()
    y_c0 = H * rng.uniform(0.30, 0.38)
    K = {0: 9, 1: 6, 2: 3}[lod]
    nb = {0: 5, 1: 4, 2: 4}[lod]
    Rmax = H * rng.uniform(0.18, 0.23)
    pal_lo = np.array([0.06, 0.14, 0.08]) * rng.uniform(0.9, 1.15)
    pal_hi = np.array([0.24, 0.36, 0.13]) * rng.uniform(0.9, 1.15)
    for k in range(K):
        tt = (k + 0.5) / K
        y = y_c0 + (H * 0.96 - y_c0) * tt
        prof = np.sin(np.pi * (0.10 + 0.9 * tt ** 0.65)) ** 0.85
        R = Rmax * (0.22 + 0.78 * prof) * (1.0 - 0.6 * tt ** 2.4)
        ph = rng.random() * 6.28
        for b in range(nb):
            phi = ph + b * 2 * np.pi / nb + rng.standard_normal() * 0.28
            elev = (0.30 - 0.75 * tt) * rng.uniform(0.6, 1.3) - 0.10
            d = np.array([np.cos(phi) * np.cos(elev), np.sin(elev), np.sin(phi) * np.cos(elev)])
            L = R * rng.uniform(0.9, 1.15)
            base = np.array([np.interp(y, path[:, 1], path[:, 0]), y, np.interp(y, path[:, 1], path[:, 2])])
            if lod == 0:
                pts = np.array([base + d * L * s + np.array([0, -0.16 * L * s * s, 0]) for s in (0, 0.3, 0.62, 1.0)])
                rb = np.array([0.034, 0.026, 0.017, 0.007]) * (L / 2.2)
                bark.merge(tube(pts, rb, 5, bark_color_fn((0.30, 0.22, 0.17), (0.42, 0.30, 0.19)), uv_v_scale=1.0))
            stops = ((0.58, 0.85), (0.94, 1.0)) if lod == 0 else (((0.55, 0.8), (0.95, 1.0)) if lod == 1 else ((0.8, 1.0),))
            for sc, wt in stops:
                c = base + d * L * sc + np.array([0, -0.16 * L * sc * sc, 0])
                rad = L * 0.34 * wt
                if lod == 0:
                    fol.merge(pompom(c, rad * 1.25, rng, nspikes=34, lo=pal_lo, hi=pal_hi, squash=(1.1, 0.75, 1.1), width=0.03))
                elif lod == 1:
                    fol.merge(pompom(c, rad * 1.35, rng, nspikes=11, lo=pal_lo, hi=pal_hi, squash=(1.1, 0.75, 1.1), width=0.07))
                else:
                    fol.merge(lump(c, (rad * 1.5, rad * 0.9, rad * 1.5), rng, sub=0, bump=0.45, spike=0.25, color_lo=pal_lo, color_hi=pal_hi))
    top = path[-1] + np.array([0, 0.15, 0])
    if lod == 0:
        fol.merge(pompom(top, 0.55, rng, nspikes=24, lo=pal_lo, hi=pal_hi, squash=(0.8, 1.5, 0.8), width=0.05))
    else:
        fol.merge(lump(top, (0.4, 0.9, 0.4), rng, sub=0, bump=0.3, color_lo=pal_lo, color_hi=pal_hi))
    return bark, fol


def spruce(seed, lod):
    rng = np.random.default_rng(seed)
    H = rng.uniform(8.5, 13.0)
    segs = {0: 10, 1: 5, 2: 3}[lod]
    sides = {0: 8, 1: 5, 2: 4}[lod]
    path = trunk_path(H, rng, bend=0.10, n=segs + 1)
    t = np.linspace(0, 1, segs + 1)
    radii = 0.12 * (H / 11) * (1 - 0.93 * t) ** 0.95 + 0.012
    bark = tube(path, radii, sides, bark_color_fn((0.27, 0.2, 0.15), (0.36, 0.25, 0.17)), uv_v_scale=0.55)
    fol = Mesh()
    K = {0: 12, 1: 7, 2: 4}[lod]
    nb = {0: 6, 1: 5, 2: 5}[lod]
    y0 = H * 0.07
    Rmax = H * rng.uniform(0.18, 0.22)
    lo = np.array([0.025, 0.075, 0.05]) * rng.uniform(0.9, 1.15)
    hi = np.array([0.10, 0.19, 0.10]) * rng.uniform(0.9, 1.15)
    for k in range(K):
        tt = (k + 0.5) / K
        y = y0 + (H * 0.97 - y0) * tt
        R = Rmax * (1 - tt) ** 0.95 + 0.12
        ph = rng.random() * 6.28
        for b in range(nb):
            phi = ph + b * 2 * np.pi / nb + rng.standard_normal() * 0.25
            base = np.array([np.interp(y, path[:, 1], path[:, 0]), y, np.interp(y, path[:, 1], path[:, 2])])
            for sc in ((0.55, 1.0) if lod == 0 else ((0.55, 1.0) if lod == 1 else (0.8,))):
                dirv = np.array([np.cos(phi), 0, np.sin(phi)])
                c = base + dirv * R * sc + np.array([0, -0.35 * R * sc * sc - 0.1, 0])
                rad = R * 0.30
                if lod == 0:
                    fol.merge(pompom(c, rad * 1.2, rng, nspikes=26, lo=lo, hi=hi, squash=(1.0, 0.55, 1.0), droop=0.25, width=0.035))
                elif lod == 1:
                    fol.merge(pompom(c, rad * 1.3, rng, nspikes=10, lo=lo, hi=hi, squash=(1.0, 0.55, 1.0), droop=0.25, width=0.07))
                else:
                    fol.merge(lump(c, (rad * 1.5, rad * 0.8, rad * 1.5), rng, sub=0, bump=0.42, spike=0.2, color_lo=lo, color_hi=hi))
    fol.merge(lump(path[-1] + np.array([0, 0.2, 0]), (0.2, 0.9, 0.2), rng, sub=0, bump=0.25, color_lo=lo, color_hi=hi))
    return bark, fol


def birch(seed, lod):
    rng = np.random.default_rng(seed)
    H = rng.uniform(9.0, 13.0)
    segs = {0: 14, 1: 6, 2: 3}[lod]
    sides = {0: 9, 1: 5, 2: 4}[lod]
    path = trunk_path(H, rng, bend=0.75, n=segs + 1)
    t = np.linspace(0, 1, segs + 1)
    radii = 0.10 * (H / 11) * (1 - 0.9 * t) ** 0.8 + 0.012
    radii[0] *= 1.2
    bark = tube(path, radii, sides, bark_color_fn((0.62, 0.60, 0.57), (0.86, 0.85, 0.82)), uv_v_scale=0.5)
    fol = Mesh()
    nbr = {0: 10, 1: 6, 2: 3}[lod]
    autumn = rng.random()
    if autumn > 0.4:
        cols = ((0.62, 0.52, 0.07), (0.84, 0.66, 0.10), (0.50, 0.40, 0.06), (0.74, 0.45, 0.07))
    else:
        cols = ((0.30, 0.42, 0.08), (0.45, 0.50, 0.08), (0.62, 0.55, 0.08))
    for b in range(nbr):
        tt = 0.34 + 0.62 * (b + rng.random() * 0.8) / nbr
        y = H * min(tt, 0.96)
        phi = rng.random() * 6.28 + b * 2.4
        base = np.array([np.interp(y, path[:, 1], path[:, 0]), y, np.interp(y, path[:, 1], path[:, 2])])
        L = H * 0.24 * (1.0 - 0.5 * (tt - 0.34)) * rng.uniform(0.8, 1.2)
        d = np.array([np.cos(phi), 0.55 - 0.55 * tt, np.sin(phi)])
        d /= np.linalg.norm(d)
        pts = np.array([base + d * L * s + np.array([0, -0.30 * L * s * s, 0]) for s in (0, 0.35, 0.7, 1.0)])
        if lod == 0:
            bark.merge(tube(pts, np.array([0.024, 0.017, 0.010, 0.005]), 4, bark_color_fn((0.5, 0.47, 0.44), (0.66, 0.63, 0.6)), uv_v_scale=0.5))
        c = pts[0] + (pts[-1] - pts[0]) * 0.8
        rad = L * 0.5
        if lod == 0:
            fol.merge(leaf_cloud(c, rad, rng, 70, size=0.085, cols=cols))
        else:
            fol.merge(lump(c, (rad, rad * 0.7, rad), rng, sub=0 if lod == 2 else 1, bump=0.4, spike=0.15, color_lo=np.array(cols[2]) * 0.6, color_hi=np.array(cols[1])))
    if lod == 0:
        fol.merge(leaf_cloud(path[-1], H * 0.08, rng, 60, size=0.08, cols=cols))
    else:
        fol.merge(lump(path[-1], (H * 0.09, H * 0.1, H * 0.09), rng, sub=0, bump=0.35, color_lo=np.array(cols[2]) * 0.6, color_hi=np.array(cols[1])))
    return bark, fol


def bush(seed, lod):
    rng = np.random.default_rng(seed)
    fol = Mesh()
    lo = np.array([0.07, 0.13, 0.05]) * rng.uniform(0.9, 1.2)
    hi = np.array([0.24, 0.32, 0.10]) * rng.uniform(0.9, 1.2)
    n = {0: 7, 1: 4, 2: 2}[lod]
    for k in range(n):
        a = rng.random() * 6.28
        r = rng.random() * 0.55
        h = rng.uniform(0.35, 0.85)
        fol.merge(lump((np.cos(a) * r, h * 0.55, np.sin(a) * r), (0.38, h * 0.55, 0.38), rng, sub=1 if lod == 0 else 0, bump=0.4, color_lo=lo, color_hi=hi))
    twig = tube(np.array([[0, 0, 0], [0.02, 0.3, 0.0], [0.0, 0.55, 0.03]]), np.array([0.03, 0.02, 0.01]), 4, bark_color_fn((0.25, 0.18, 0.12), (0.3, 0.22, 0.15)))
    return twig, fol


def grass_tuft(seed, lod):
    """Пучок трав: серповидные лезвия из настоящих полосок (изгиб в 3 сегмента), без текстур."""
    rng = np.random.default_rng(seed)
    nb = {0: 16, 1: 9, 2: 5}[lod]
    m = Mesh()
    c_base = np.array([0.20, 0.18, 0.07])
    c_tip = np.array([0.52, 0.47, 0.18]) * rng.uniform(0.85, 1.1)
    for b in range(nb):
        a = rng.random() * 6.28
        r0 = rng.random() * 0.10
        h = rng.uniform(0.35, 0.8)
        lean = rng.uniform(0.25, 0.85)
        w = rng.uniform(0.012, 0.024)
        segs = 3
        P, N, C, UV = [], [], [], []
        d = np.array([np.cos(a), 0, np.sin(a)])
        side = np.array([-d[2], 0, d[0]])
        for s in range(segs + 1):
            u = s / segs
            pos = np.array([np.cos(a) * r0, 0, np.sin(a) * r0]) + d * lean * h * u * u * 0.8 + np.array([0, h * u * (1 - 0.15 * u), 0])
            ww = w * (1 - u) ** 0.8 + 0.0005
            for sg in (-1, 1):
                P.append(pos + side * ww * sg)
                N.append(np.cross(side, d * lean * u + np.array([0, 1, 0])))
                col = c_base * (1 - u) + c_tip * u
                C.append(np.append(col * (0.8 + 0.4 * rng.random()), 1.0))
                UV.append((0.5 + 0.5 * sg, u))
        idx = []
        for s in range(segs):
            a0 = s * 2
            idx += [a0, a0 + 1, a0 + 2, a0 + 1, a0 + 3, a0 + 2]
        N = np.array(N)
        N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
        m.add(np.array(P), N, np.array(UV), np.array(C), idx)
    return Mesh(), m


def fern(seed, lod):
    rng = np.random.default_rng(seed)
    nb = {0: 7, 1: 5, 2: 3}[lod]
    m = Mesh()
    lo = np.array([0.08, 0.17, 0.05])
    hi = np.array([0.22, 0.38, 0.11])
    for b in range(nb):
        a = b * 2 * np.pi / nb + rng.random() * 0.5
        L = rng.uniform(0.5, 0.85)
        # дуга листа + перья-пластинки по сторонам
        segs = 6 if lod == 0 else 3
        for sgm in range(segs):
            u = sgm / segs
            u2 = (sgm + 1) / segs
            pass
        P, N, C, UV, idx = [], [], [], [], []
        d = np.array([np.cos(a), 0, np.sin(a)])
        side = np.array([-d[2], 0, d[0]])
        for s in range(segs + 1):
            u = s / segs
            pos = d * L * u * 0.85 + np.array([0, L * (0.5 * np.sin(u * 2.4) * 0.9), 0])
            wd = 0.16 * np.sin(np.pi * min(u * 1.1, 1.0)) * (L / 0.7) + 0.003
            for sg in (-1, 1):
                P.append(pos + side * wd * sg + np.array([0, -wd * 0.25, 0]))
                N.append(np.array([0, 1.0, 0]))
                col = lo * (1 - u) + hi * u
                C.append(np.append(col * (0.85 + 0.3 * rng.random()), 1.0))
                UV.append((0.5 + 0.5 * sg, u))
        for s in range(segs):
            a0 = s * 2
            idx += [a0, a0 + 1, a0 + 2, a0 + 1, a0 + 3, a0 + 2]
        m.add(np.array(P), np.array(N), np.array(UV), np.array(C), idx)
    return Mesh(), m


def fireweed(seed, lod):
    """Иван-чай: стебель-труба, листья-ланцеты и розовое соцветие из мелких шариков"""
    rng = np.random.default_rng(seed)
    H = rng.uniform(0.9, 1.5)
    path = np.array([[0.02 * np.sin(k), H * k / 4, 0.02 * np.cos(k)] for k in range(5)])
    stem = tube(path, np.array([0.011, 0.009, 0.007, 0.005, 0.003]), 4, bark_color_fn((0.18, 0.28, 0.1), (0.35, 0.3, 0.14)))
    fol = Mesh()
    for k in range(7 if lod == 0 else 3):
        y = H * (0.15 + 0.6 * k / 7)
        a = rng.random() * 6.28
        d = np.array([np.cos(a), 0.18, np.sin(a)])
        c = np.array([0, y, 0]) + d * 0.10
        fol.merge(lump(c, (0.10, 0.012, 0.025), rng, sub=0, bump=0.1, color_lo=(0.10, 0.2, 0.06), color_hi=(0.2, 0.34, 0.1), orient=rot_axis([0, 1, 0], -a)))
    for k in range(9 if lod == 0 else 4):
        y = H * (0.72 + 0.28 * k / 9)
        a = rng.random() * 6.28
        c = np.array([np.cos(a) * 0.03, y, np.sin(a) * 0.03])
        fol.merge(lump(c, (0.028, 0.026, 0.028), rng, sub=0, bump=0.2, color_lo=(0.42, 0.12, 0.30), color_hi=(0.78, 0.30, 0.55)))
    return stem, fol


def stump(seed, lod):
    rng = np.random.default_rng(seed)
    h = rng.uniform(0.25, 0.55)
    r = rng.uniform(0.14, 0.22)
    path = np.array([[0, 0, 0], [0.01, h * 0.5, 0], [0, h, 0.01]])
    m = tube(path, np.array([r * 1.35, r * 1.05, r]), 10 if lod == 0 else 6, bark_color_fn((0.25, 0.19, 0.14), (0.40, 0.30, 0.20)), uv_v_scale=0.7, cap_end=False, wobble=0.12, rng=rng)
    # торец-срез
    return m, Mesh()


def log(seed, lod):
    rng = np.random.default_rng(seed)
    L = rng.uniform(3.5, 7.0)
    r = rng.uniform(0.09, 0.16)
    path = np.array([[0.02 * k, r * 0.8 + 0.01 * np.sin(k), L * k / 6 - L / 2] for k in range(7)])
    t = np.linspace(0, 1, 7)
    m = tube(path, r * (1 - 0.35 * t), 8 if lod == 0 else 5, bark_color_fn((0.30, 0.24, 0.19), (0.34, 0.27, 0.21)), uv_v_scale=0.7, cap_end=True, wobble=0.04, rng=rng)
    return m, Mesh()


SPECIES = {
    'pine': (pine, 3), 'spruce': (spruce, 3), 'birch': (birch, 3),
    'bush': (bush, 2), 'grass': (grass_tuft, 3), 'fern': (fern, 2), 'fireweed': (fireweed, 2),
    'stump': (stump, 2), 'log': (log, 2),
}

if __name__ == '__main__':
    only = sys.argv[1:] or list(SPECIES)
    for name in only:
        fn, nvar = SPECIES[name]
        for v in range(nvar):
            for lod in (0, 1, 2):
                b, f = fn(1000 * (list(SPECIES).index(name) + 1) + v * 17 + 3, lod)
                parts = [('bark', b), ('foliage', f)]
                write_kms(os.path.join(OUT, f'{name}_{v}_{lod}.kms'), parts)
            print(f'{name}_{v}: LOD0 {b.tris() if lod == 0 else 0}', end=' ')
        # печать числа треугольников
        b0, f0 = fn(1000 * (list(SPECIES).index(name) + 1) + 3, 0)
        b1, f1 = fn(1000 * (list(SPECIES).index(name) + 1) + 3, 1)
        b2, f2 = fn(1000 * (list(SPECIES).index(name) + 1) + 3, 2)
        print(f'\n  {name}: треугольников LOD0 {b0.tris() + f0.tris()} / LOD1 {b1.tris() + f1.tris()} / LOD2 {b2.tris() + f2.tris()}')
