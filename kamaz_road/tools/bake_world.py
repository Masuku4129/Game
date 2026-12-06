#!/usr/bin/env python3
"""Запекание мира «Колея»: трасса, съезд, грязевая колея через лесопосадку, рельеф, веса поверхностей, деревья.

Запуск: python3 -I tools/bake_world.py  (из kamaz_road/). Результат — assets/world/*.
Единственный источник правды по рельефу: GDScript читает те же float32-сетки (физика и вершинный шейдер).
"""
import json, math, os, struct, sys, zlib
import numpy as np
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter1d, map_coordinates, zoom
from scipy.spatial import cKDTree

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'world')
os.makedirs(OUT, exist_ok=True)
SEED = 5350
rng = np.random.default_rng(SEED)

TILE = 32.0           # размер плитки рельефа, м
RES = {0: 0.25, 1: 0.5, 2: 2.0}   # шаг сетки: у колеи / у дороги / дальше
CELL = 64.0           # ячейка объектов (деревья, трава), м


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ----------------------------------------------------------------------------- маршрут
def catmull(points, step=0.5):
    p = np.asarray(points, float)
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    cs = CubicSpline(d, p, bc_type='natural')
    n = int(d[-1] / step)
    t = np.linspace(0, d[-1], n)
    q = cs(t)
    seg = np.hypot(*np.diff(q, axis=0).T)
    s = np.r_[0, np.cumsum(seg)]
    return q, s


class Route:
    def __init__(self, pts, step=0.5):
        self.p, self.s = catmull(pts, step)
        t = np.gradient(self.p, axis=0)
        t /= np.linalg.norm(t, axis=1, keepdims=True)
        self.t = t
        self.n = np.stack([-t[:, 1], t[:, 0]], 1)   # слева от хода (в плоскости x,z; «лево» условно)
        self.tree = cKDTree(self.p)
        self.length = self.s[-1]

    def query(self, x, z):
        pts = np.stack([np.ravel(x), np.ravel(z)], 1)
        dist, i = self.tree.query(pts)
        c = self.p[i]
        d = (pts[:, 0] - c[:, 0]) * self.n[i, 0] + (pts[:, 1] - c[:, 1]) * self.n[i, 1]
        return d.reshape(np.shape(x)), self.s[i].reshape(np.shape(x)), i.reshape(np.shape(x))


# Шоссе идёт на «север» (−Z), мягкая дуга. Съезд — вправо (на +X) примерно в 500 м от старта.
HWY = [(0, 60), (0, 0), (-4, -120), (-18, -260), (-42, -400), (-60, -520), (-66, -640), (-62, -760), (-52, -880)]
hwy = Route(HWY)
# точка съезда
for s_try in np.arange(480, 560, 1.0):
    pass
jidx = int(np.searchsorted(hwy.s, 560.0))
J = hwy.p[jidx]
JT = hwy.t[jidx]
# колея: от обочины вправо, потом извилистый путь через посадки. Всего ≈ 1 км.
TRK_REL = [(0, 0), (14, -6), (34, -14), (60, -16), (92, -2), (122, 30), (140, 76), (170, 112), (214, 130), (262, 120), (300, 92),
           (322, 52), (352, 22), (396, 10), (446, 24), (484, 58), (504, 104), (530, 140), (576, 156), (630, 150), (684, 118), (730, 76), (768, 70)]
# в системе «шоссе»: +ось вправо от хода, ось вперёд = направление шоссе
trk_pts = []
for (a, b) in TRK_REL:
    pass
# проще: задаём колею прямо в мировых координатах относительно J, где +X вправо, −Z вперёд
trk_pts = [(J[0] + a, J[1] - b) for (a, b) in TRK_REL]
# первые метры — естественный съезд под ~35° к шоссе
trk = Route(trk_pts)
LEN_H_TO_J = hwy.s[jidx]
print(f'шоссе: старт→съезд {LEN_H_TO_J:.0f} м; колея {trk.length:.0f} м; всего {LEN_H_TO_J + trk.length:.0f} м; съезд в {J.round(1)}')

# ----------------------------------------------------------------------------- рельеф
X0, X1, Z0, Z1 = -420.0, 920.0, -1250.0, 400.0


class Noise:
    def __init__(self, cell, amp, seed):
        r = np.random.default_rng(seed)
        self.cell, self.amp = cell, amp
        nx, nz = int((X1 - X0) / cell) + 6, int((Z1 - Z0) / cell) + 6
        g = r.standard_normal((nx // 2 + 3, nz // 2 + 3))
        self.g = zoom(g, 2, order=3)[:nx, :nz]

    def __call__(self, x, z):
        u = (np.asarray(x) - X0) / self.cell + 2
        v = (np.asarray(z) - Z0) / self.cell + 2
        return self.amp * map_coordinates(self.g, [u, v], order=3, mode='nearest')


N1, N2, N3, N4 = Noise(70, 4.2, 1), Noise(22, 0.9, 2), Noise(6, 0.14, 3), Noise(1.7, 0.03, 4)
NM = Noise(4.5, 1.0, 9)        # поле грязи/луж
NV = Noise(3.0, 1.0, 11)       # пятна растительности


def natural(x, z):
    return 55.0 + N1(x, z) + N2(x, z) + N3(x, z) + N4(x, z)


def road_profile(route, sigma_m, maxgrade=None):
    h = natural(route.p[:, 0], route.p[:, 1])
    k = sigma_m / 0.5
    h = gaussian_filter1d(h, k, mode='nearest')
    return h


HH = road_profile(hwy, 90.0)
HT = road_profile(trk, 34.0)
# шоссе заканчивается там же, где идёт; колею «пришиваем» к высоте шоссе на съезде
blend = smooth(0.0, 40.0, trk.s)
HT = HT * blend + HH[jidx] * (1 - blend)

# колея: выбоины и лужи по длине
puddles = []
for sc, L, wd, off in [(95, 9, 3.0, 0.2), (190, 16, 3.4, -0.3), (275, 7, 2.6, 0.4), (360, 22, 3.8, 0.0), (470, 12, 3.0, -0.2),
                       (560, 8, 2.8, 0.3), (700, 14, 3.4, 0.0), (810, 10, 3.0, -0.3)]:
    if sc < trk.length - 60:
        puddles.append((sc, L, wd, off))
puddle_info = []
for (sc, L, wd, off) in puddles:
    i = int(np.searchsorted(trk.s, sc))
    c = trk.p[i] + trk.n[i] * off
    hw = HT[i] - 0.05
    puddle_info.append(dict(x=float(c[0]), z=float(c[1]), rx=L / 2, rz=wd / 2, yaw=float(math.atan2(trk.t[i][0], trk.t[i][1])), level=float(hw)))


def puddle_depth(x, z):
    """Углубление под лужами и их уровень воды: возвращает (глубина-маска, уровень)"""
    dep = np.zeros(np.shape(x))
    lvl = np.zeros(np.shape(x))
    for P in puddle_info:
        dx, dz = x - P['x'], z - P['z']
        # локально: вдоль хода ось u = (sin yaw, cos yaw)
        u = dx * math.sin(P['yaw']) + dz * math.cos(P['yaw'])
        v = dx * math.cos(P['yaw']) - dz * math.sin(P['yaw'])
        r2 = (u / P['rx']) ** 2 + (v / P['rz']) ** 2
        m = smooth(1.2, 0.8, np.sqrt(r2))
        dep = np.maximum(dep, m * (0.06 + 0.16 * np.clip(1 - r2, 0, 1)))
        lvl = np.where(m > 0.01, np.maximum(lvl, P['level']), lvl)
    return dep, lvl


# площадка цели: в конце колеи
ti = int(np.searchsorted(trk.s, trk.length - 38.0))
TGT = trk.p[ti]
TGT_T = trk.t[ti]
CLEAR_R = 24.0
HW_HALF = 3.6          # полуширина проезжей части
HW_SH = 5.2            # + обочина
TRK_HALF = 2.45


def fields(x, z):
    """Высота, веса поверхностей (асфальт, гравий, грязь, подстилка), «грязность» для физики."""
    x = np.asarray(x, float); z = np.asarray(z, float)
    Nn = natural(x, z)
    dH, sH, iH = hwy.query(x, z)
    dT, sT, iT = trk.query(x, z)
    adH, adT = np.abs(dH), np.abs(dT)
    # --- шоссе: профиль с двускатным уклоном, обочины, кювет
    hH = HH[iH] - 0.025 * np.minimum(adH, HW_HALF) / 1.0 * 1.0 - 0.07 * np.clip(adH - HW_HALF, 0, 2) / 2.0
    dich = -0.55 * smooth(HW_SH + 0.5, HW_SH + 2.2, adH) * (1 - smooth(HW_SH + 3.2, HW_SH + 6.2, adH))
    wH = 1.0 - smooth(HW_SH + 0.2, HW_SH + 11.0, adH)
    hH = hH + dich * (wH > 0)
    # --- колея: две колеи + бугор посередине, выбоины
    wob = NM(x, z)
    sub = np.clip(adT, 0, 3)
    rut = np.zeros_like(x)
    for sg in (-1, 1):
        dd = dT - sg * 0.95 + 0.12 * N2(x * 0.7, z * 0.7)
        depth = 0.075 + 0.045 * np.clip(NM(x * 0.35 + 7, z * 0.35), -1.5, 1.5)
        rut += -np.clip(depth, 0.02, 0.2) * np.exp(-(dd / 0.30) ** 2)
    hump = 0.045 * np.exp(-(dT / 0.45) ** 2)
    hT = HT[iT] + rut + hump + 0.10 * N3(x, z) - 0.03 * smooth(1.8, 3.0, adT)
    wT = 1.0 - smooth(TRK_HALF + 0.3, TRK_HALF + 6.5, adT)
    # стык: у шоссе колея начинается от обочины
    wT = wT * smooth(0.0, 4.0, sT)
    w_tot = 1.0 - (1 - wH) * (1 - wT)
    num = wH * hH + wT * hT
    den = np.maximum(wH + wT, 1e-6)
    h = Nn * (1 - w_tot) + (num / den) * w_tot
    # --- лужи
    dep, lvl = puddle_depth(x, z)
    h = np.where(dep > 0.001, np.minimum(h, np.where(lvl > 0, lvl - 0.04 - dep + 0.05, h)), h)
    # --- веса поверхностей
    cl = smooth(CLEAR_R + 6.0, CLEAR_R - 4.0, np.hypot(x - TGT[0], z - TGT[1]))
    asph = smooth(HW_HALF + 0.25, HW_HALF - 0.1, adH)
    asph = np.clip(asph - 0.55 * np.clip(NV(x * 2.5, z * 2.5) - 0.4, 0, 1) * smooth(2.6, 3.6, adH), 0, 1)
    grav = smooth(HW_HALF - 0.2, HW_HALF + 0.3, adH) * smooth(HW_SH + 1.0, HW_SH - 0.2, adH) * 0.95
    mud_mask = smooth(TRK_HALF + 0.35, TRK_HALF - 0.55, adT + 0.35 * NV(x * 1.7, z * 1.7)) * smooth(0.0, 6.0, sT)
    # у съезда грязь выносится на асфальт
    carry = (1 - smooth(0, 22.0, sT)) * smooth(HW_HALF + 3.0, 0.0, adH) * smooth(-2, 4, sT) * (0.5 + 0.5 * NV(x * 3, z * 3))
    mud = np.clip(np.maximum(mud_mask, carry * 0.9 * (adH < HW_HALF + 1)), 0, 1)
    grav_t = smooth(TRK_HALF + 1.2, TRK_HALF - 0.2, adT) * (1 - mud_mask) * 0.7 * smooth(0.0, 6.0, sT)
    grav = np.clip(np.maximum(grav, grav_t), 0, 1)
    grav = np.maximum(grav, cl * 0.85 * (1 - mud))
    # подстилка леса: лесопосадка с 40 м колеи, по обе стороны
    forest = smooth(TRK_HALF + 1.5, TRK_HALF + 4.0, adT) * smooth(30, 70, sT) * smooth(36, 52, adH) * (1 - smooth(150, 190, adT)) * (1 - cl)
    litter = np.clip(forest * (0.75 + 0.25 * NV(x * 0.9, z * 0.9)), 0, 1)
    tot = asph + grav + mud
    sc = np.where(tot > 1, 1 / np.maximum(tot, 1e-6), 1.0)
    asph, grav, mud = asph * sc, grav * sc, mud * sc
    litter = litter * np.clip(1 - tot, 0, 1)
    # физика: «грязность»: колея сильнее
    mudp = np.clip(mud, 0, 1)
    return h, np.stack([asph, grav, mud, litter], -1), mudp, dH, sH, dT, sT


# ----------------------------------------------------------------------------- плитки
def tiles_needed():
    pts = np.vstack([hwy.p[::8], trk.p[::8]])
    tr = cKDTree(pts)
    out = {}
    for ix in range(int(X0 // TILE), int(X1 // TILE) + 1):
        for iz in range(int(Z0 // TILE), int(Z1 // TILE) + 1):
            c = np.array([(ix + 0.5) * TILE, (iz + 0.5) * TILE])
            d, _ = tr.query(c)
            if d < 230:
                dt = cKDTree(trk.p[::4]).query(c)[0]
                dh = cKDTree(hwy.p[::4]).query(c)[0]
                lod = 0 if dt < 26 else (1 if min(dt, dh) < 74 else 2)
                out[(ix, iz)] = lod
    return out


def bake_tiles():
    tl = tiles_needed()
    print('плиток:', len(tl), {k: sum(1 for v in tl.values() if v == k) for k in (0, 1, 2)})
    blobs = []
    index = []
    off = 0
    for (ix, iz), lod in sorted(tl.items()):
        step = RES[lod]
        n = int(TILE / step) + 1
        xs = ix * TILE + np.arange(n) * step
        zs = iz * TILE + np.arange(n) * step
        gx, gz = np.meshgrid(xs, zs, indexing='xy')   # [z, x]
        h, w, mud, *_ = fields(gx, gz)
        hb = h.astype('<f4').tobytes()
        wb = (np.clip(w, 0, 1) * 255 + 0.5).astype(np.uint8)
        mb = (np.clip(mud, 0, 1) * 255 + 0.5).astype(np.uint8)
        wb = np.concatenate([wb[..., :3], wb[..., 3:4]], -1).astype(np.uint8).tobytes()
        raw = hb + wb + mb.tobytes()
        z = zlib.compress(raw, 6)
        blobs.append(z)
        index.append((ix, iz, lod, n, off, len(z), len(raw)))
        off += len(z)
    with open(os.path.join(OUT, 'tiles.pack'), 'wb') as f:
        f.write(b'KTL1')
        f.write(struct.pack('<If', len(index), TILE))
        for e in index:
            f.write(struct.pack('<iiBHIII', *e))
        for b in blobs:
            f.write(b)
    print('tiles.pack', off // 1024, 'КБ')
    return tl


# ----------------------------------------------------------------------------- проверка уклонов
def report():
    for name, r, H in (('шоссе', hwy, HH), ('колея', trk, HT)):
        g = np.abs(np.gradient(H, r.s))
        print(f'{name}: макс. уклон {g.max() * 100:.1f}%  средний {g.mean() * 100:.1f}%  перепад высот {H.max() - H.min():.1f} м')


def overview():
    from PIL import Image
    sc = 0.5
    W, Hh = int((X1 - X0) * sc), int((Z1 - Z0) * sc)
    xs = X0 + (np.arange(W) + 0.5) / sc
    zs = Z0 + (np.arange(Hh) + 0.5) / sc
    gx, gz = np.meshgrid(xs, zs)
    h, w, *_ = fields(gx, gz)
    hs = (h - h.min()) / (h.max() - h.min())
    col = np.stack([hs * 0.5 + 0.25] * 3, -1)
    col = col * (1 - w[..., 0:1] * 0.8) + w[..., 0:1] * 0.1
    col[..., 2] += w[..., 2] * 0.0
    col[..., 0] = col[..., 0] * (1 - w[..., 2]) + 0.45 * w[..., 2]
    col[..., 1] = col[..., 1] * (1 - w[..., 3] * 0.5) + 0.35 * w[..., 3] * 0.5
    Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)).save('/tmp/work/overview.png')


def route_json():
    j = dict(
        highway=hwy.p[::4].round(2).tolist(), highway_h=HH[::4].round(3).tolist(),
        track=trk.p[::4].round(2).tolist(), track_h=HT[::4].round(3).tolist(),
        junction=J.round(2).tolist(), target=TGT.round(2).tolist(), target_t=TGT_T.round(4).tolist(), target_h=float(HT[ti]), junction_s=float(LEN_H_TO_J),
        track_len=float(trk.length), puddles=puddle_info,
        start=dict(x=float(hwy.p[0][0]), z=float(hwy.p[0][1])),
        tile=TILE, res={str(k): v for k, v in RES.items()},
    )
    with open(os.path.join(OUT, 'route.json'), 'w') as f:
        json.dump(j, f)


# ----------------------------------------------------------------------------- объекты
KINDS = ['pine_0', 'pine_1', 'pine_2', 'spruce_0', 'spruce_1', 'spruce_2', 'birch_0', 'birch_1', 'birch_2',
         'bush_0', 'bush_1', 'grass_0', 'grass_1', 'grass_2', 'fern_0', 'fern_1', 'fireweed_0', 'fireweed_1', 'stump_0', 'stump_1', 'log_0', 'log_1']
KID = {k: i for i, k in enumerate(KINDS)}
OCELL = 32.0


def pick(prefix, n, r):
    return KID[f'{prefix}_{int(r.integers(n))}']


def objects():
    r = np.random.default_rng(SEED + 1)
    inst = []     # (kind_id, x, z, yaw, scale)

    def add(kinds, xs, zs, yaws, scs):
        for k, x, z, a, sc in zip(kinds, xs, zs, yaws, scs):
            inst.append((k, x, z, a, sc))

    # --- лесопосадка: блоки рядов вдоль колеи
    BL = 100.0
    nblk = int(trk.length // BL) + 1
    for b in range(nblk):
        s0 = b * BL + BL / 2
        i0 = min(int(s0 / 0.5), len(trk.p) - 1)
        c = trk.p[i0]
        th = trk.t[i0]
        nn = np.array([-th[1], th[0]])
        us = np.arange(-BL * 0.65, BL * 0.65, 1.8)
        vs = np.arange(-175.0, 175.0, 3.0)
        U, V = np.meshgrid(us, vs, indexing='ij')
        U = U + r.uniform(-0.18, 0.18, U.shape)
        V = V + r.uniform(-0.15, 0.15, V.shape)
        X = c[0] + U * th[0] + V * nn[0]
        Z = c[1] + U * th[1] + V * nn[1]
        X, Z = X.ravel(), Z.ravel()
        h, w, mud, dH, sH, dT, sT = fields(X, Z)
        ok = (np.floor(sT / BL) == b) & (w[:, 3] > 0.45) & (np.abs(dT) > 5.0) & (w[:, 0] < 0.1) & (w[:, 2] < 0.2)
        ok &= r.random(len(X)) > 0.10         # прорехи
        # деревья ближе к колее — «опушечные»: крупнее, нижние ветви
        X, Z, dT_ = X[ok], Z[ok], np.abs(dT[ok])
        n = len(X)
        edge = np.clip(1 - (dT_ - 5.0) / 12.0, 0, 1)
        blockf = 0.9 + 0.2 * ((b * 37) % 11) / 11.0
        sc = r.uniform(0.82, 1.12, n) * blockf * (1 + 0.1 * edge)
        isspr = (r.random(n) < (0.05 + 0.12 * edge)) 
        kinds = np.where(isspr, [pick('spruce', 3, r) for _ in range(n)], [pick('pine', 3, r) for _ in range(n)])
        add(kinds, X, Z, r.uniform(0, 6.28, n), sc)
        # подлесок
        for (dens, kp, nv, lat_max) in ((0.020, 'bush', 2, 120), (0.075, 'fern', 2, 30), (0.0012, 'stump', 2, 120), (0.0010, 'log', 2, 90), (0.22, 'grass', 3, 14)):
            area = BL * 2 * lat_max
            m = int(area * dens)
            u = r.uniform(-BL / 2, BL / 2, m)
            v = r.uniform(-lat_max, lat_max, m)
            x = c[0] + u * th[0] + v * nn[0]
            z = c[1] + u * th[1] + v * nn[1]
            h2, w2, mud2, dH2, sH2, dT2, sT2 = fields(x, z)
            ok2 = (np.floor(sT2 / BL) == b) & (np.abs(dT2) > 2.9) & (w2[:, 0] < 0.1) & (w2[:, 2] < 0.15)
            if kp in ('bush', 'fern', 'stump', 'log'):
                ok2 &= w2[:, 3] > 0.35
            else:
                ok2 &= (np.abs(dT2) < 14)
            x, z = x[ok2], z[ok2]
            kk = [pick(kp, nv, r) for _ in range(len(x))]
            scc = r.uniform(0.7, 1.3, len(x))
            add(kk, x, z, r.uniform(0, 6.28, len(x)), scc)
    # --- иван-чай по обочине колеи, пучки травы
    for kp, nv, dens, lo, hi in (('fireweed', 2, 0.10, 2.7, 9.0), ('grass', 3, 0.55, 2.6, 7.5)):
        m = int(trk.length * (hi - lo) * 2 * dens)
        si = r.integers(0, len(trk.p), m)
        lat = (r.uniform(lo, hi, m)) * r.choice([-1, 1], m)
        x = trk.p[si, 0] + trk.n[si, 0] * lat
        z = trk.p[si, 1] + trk.n[si, 1] * lat
        h2, w2, mud2, *_ = fields(x, z)
        ok = (w2[:, 2] < 0.2) & (w2[:, 0] < 0.1)
        x, z = x[ok], z[ok]
        add([pick(kp, nv, r) for _ in range(len(x))], x, z, r.uniform(0, 6.28, len(x)), r.uniform(0.7, 1.4, len(x)))
    # --- шоссе: лесополоса (берёзы, сосны, ели), трава у обочин, куски поля
    for side in (-1, 1):
        s = 20.0
        while s < hwy.length - 20:
            i = int(s / 0.5)
            for off in (side * r.uniform(11.5, 14.0), side * r.uniform(17.0, 21.0)):
                p = hwy.p[i] + hwy.n[i] * off
                kp = 'birch' if r.random() < 0.55 else ('pine' if r.random() < 0.6 else 'spruce')
                add([pick(kp, 3, r)], [p[0]], [p[1]], [r.uniform(0, 6.28)], [r.uniform(0.8, 1.2)])
            s += r.uniform(5.5, 10.5)
    m = int(hwy.length * 60 * 0.10)
    si = r.integers(0, len(hwy.p), m)
    lat = r.uniform(HW_SH + 0.4, 40, m) * r.choice([-1, 1], m)
    x = hwy.p[si, 0] + hwy.n[si, 0] * lat
    z = hwy.p[si, 1] + hwy.n[si, 1] * lat
    h2, w2, mud2, dH2, sH2, dT2, sT2 = fields(x, z)
    ok = (w2[:, 3] < 0.3) & (np.abs(dT2) > 7)
    x, z = x[ok], z[ok]
    add([pick('grass', 3, r) for _ in range(len(x))], x, z, r.uniform(0, 6.28, len(x)), r.uniform(0.8, 1.6, len(x)))
    # кусты у обочины шоссе
    m = int(hwy.length * 0.06)
    si = r.integers(0, len(hwy.p), m)
    lat = r.uniform(HW_SH + 1.0, 14, m) * r.choice([-1, 1], m)
    x = hwy.p[si, 0] + hwy.n[si, 0] * lat
    z = hwy.p[si, 1] + hwy.n[si, 1] * lat
    add([pick('bush', 2, r) for _ in range(len(x))], x, z, r.uniform(0, 6.28, len(x)), r.uniform(0.8, 1.5, len(x)))
    arr = np.array(inst, dtype=np.float64)
    h, *_ = fields(arr[:, 1], arr[:, 2])
    arr = np.column_stack([arr[:, 0], arr[:, 1], h, arr[:, 2], arr[:, 3], arr[:, 4]])   # kind, x, y, z, yaw, scale
    # убрать вылезшие на проезжую часть
    _, w, mud, *_ = fields(arr[:, 1], arr[:, 3])
    keep = (w[:, 0] < 0.2) & (mud < 0.4)
    arr = arr[keep]
    cells = {}
    for row in arr:
        k = (int(floor(row[1] / OCELL)), int(floor(row[3] / OCELL)), int(row[0]))
        cells.setdefault(k, []).append(row[1:])
    blobs, index, off = [], [], 0
    for (cx, cz, kd), rows in sorted(cells.items()):
        a = np.array(rows, '<f4')       # x y z yaw scale
        z_ = zlib.compress(a.tobytes(), 6)
        blobs.append(z_)
        index.append((cx, cz, kd, len(rows), off, len(z_)))
        off += len(z_)
    with open(os.path.join(OUT, 'objects.pack'), 'wb') as f:
        f.write(b'KOB1')
        f.write(struct.pack('<I', len(index)))
        for e in index:
            f.write(struct.pack('<iiBIII', *e))
        for b in blobs:
            f.write(b)
    cnt = {}
    for row in arr:
        n = KINDS[int(row[0])].split('_')[0]
        cnt[n] = cnt.get(n, 0) + 1
    print('объекты:', cnt, 'всего', len(arr), 'в', len(index), 'записях,', off // 1024, 'КБ')
    with open(os.path.join(OUT, 'kinds.json'), 'w') as f:
        json.dump(KINDS, f)


from math import floor

if __name__ == '__main__':
    os.makedirs('/tmp/work', exist_ok=True)
    report()
    route_json()
    if '--overview' in sys.argv:
        overview()
    if '--tiles' in sys.argv:
        bake_tiles()
    if '--objects' in sys.argv:
        objects()
