"""Простой бинарный формат мешей KMS1 (читается scripts/kms.gd) и построитель геометрии на numpy."""
import struct
import numpy as np


class Mesh:
    def __init__(self):
        self.p = np.zeros((0, 3), np.float32)
        self.n = np.zeros((0, 3), np.float32)
        self.uv = np.zeros((0, 2), np.float32)
        self.c = np.zeros((0, 4), np.uint8)
        self.i = np.zeros((0,), np.uint32)

    def add(self, p, n, uv, c, idx):
        base = len(self.p)
        self.p = np.vstack([self.p, np.asarray(p, np.float32)])
        self.n = np.vstack([self.n, np.asarray(n, np.float32)])
        self.uv = np.vstack([self.uv, np.asarray(uv, np.float32)])
        c = np.asarray(c)
        if c.dtype != np.uint8:
            c = (np.clip(c, 0, 1) * 255 + 0.5).astype(np.uint8)
        self.c = np.vstack([self.c, c])
        self.i = np.concatenate([self.i, np.asarray(idx, np.uint32) + base])

    def merge(self, o):
        self.add(o.p, o.n, o.uv, o.c, o.i)

    def tris(self):
        return len(self.i) // 3

    def transform(self, m, t):
        """m — 3×3, t — смещение"""
        m = np.asarray(m, np.float32)
        self.p = (self.p @ m.T + np.asarray(t, np.float32)).astype(np.float32)
        nm = np.linalg.inv(m).T
        n = self.n @ nm.T
        l = np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
        self.n = (n / l).astype(np.float32)


def fix_winding(m):
    """Godot: лицевая сторона — по часовой стрелке. Разворачиваем треугольники, чьи геометрические нормали смотрят вдоль вершинных."""
    if len(m.i) == 0:
        return
    t = m.i.reshape(-1, 3)
    p = m.p.astype(np.float64)
    g = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    nv = m.n[t].sum(1)
    flip = (g * nv).sum(1) > 0
    t = t.copy()
    t[flip] = t[flip][:, [0, 2, 1]]
    m.i = t.reshape(-1).astype(np.uint32)


def write_kms(path, parts):
    """parts: список (имя, Mesh)"""
    for _, m in parts:
        fix_winding(m)
    with open(path, 'wb') as f:
        f.write(b'KMS1')
        f.write(struct.pack('<B', len(parts)))
        for name, m in parts:
            f.write(name.encode()[:16].ljust(16, b'\0'))
            f.write(struct.pack('<II', len(m.p), len(m.i)))
            f.write(m.p.astype('<f4').tobytes())
            f.write(m.n.astype('<f4').tobytes())
            f.write(m.uv.astype('<f4').tobytes())
            f.write(m.c.astype(np.uint8).tobytes())
            f.write(m.i.astype('<u4').tobytes())


def rot_axis(axis, ang):
    a = np.asarray(axis, float)
    a = a / np.linalg.norm(a)
    c, s = np.cos(ang), np.sin(ang)
    x, y, z = a
    return np.array([[c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s],
                     [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s],
                     [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c)]])


def frame_from(d):
    d = np.asarray(d, float)
    d = d / (np.linalg.norm(d) + 1e-12)
    up = np.array([0, 1.0, 0]) if abs(d[1]) < 0.95 else np.array([1.0, 0, 0])
    u = np.cross(d, up)
    u /= np.linalg.norm(u)
    v = np.cross(d, u)
    return u, v, d


def tube(path, radii, sides, color_fn, uv_v_scale=1.0, cap_end=True, wobble=None, rng=None):
    """Труба по ломаной с переменным радиусом. UV: u вокруг (0..1), v вдоль (метры × uv_v_scale)."""
    path = np.asarray(path, float)
    n = len(path)
    # параллельный перенос системы координат
    tang = np.gradient(path, axis=0)
    tang /= np.linalg.norm(tang, axis=1, keepdims=True) + 1e-12
    u0, v0, _ = frame_from(tang[0])
    P, N, UV, C = [], [], [], []
    vlen = 0.0
    prev = path[0]
    for k in range(n):
        d = tang[k]
        if k > 0:
            vlen += np.linalg.norm(path[k] - prev)
            prev = path[k]
            u0 = u0 - d * np.dot(u0, d)
            u0 /= np.linalg.norm(u0) + 1e-12
            v0 = np.cross(d, u0)
        for s in range(sides + 1):
            a = 2 * np.pi * s / sides
            r = radii[k]
            if wobble is not None and rng is not None:
                r = r * (1 + wobble * np.sin(a * 3 + k * 1.7 + wobble * 5))
            dirv = np.cos(a) * u0 + np.sin(a) * v0
            P.append(path[k] + dirv * r)
            N.append(dirv)
            UV.append((s / sides, vlen * uv_v_scale))
            C.append(color_fn(k / max(n - 1, 1), a))
    idx = []
    w = sides + 1
    for k in range(n - 1):
        for s in range(sides):
            a = k * w + s
            b = a + 1
            c = a + w
            d_ = c + 1
            idx += [a, b, c, b, d_, c]
    m = Mesh()
    m.add(np.array(P), np.array(N), np.array(UV), np.array(C), np.array(idx))
    if cap_end:
        # конус на конце (закрывает трубу)
        tip = path[-1] + tang[-1] * radii[-1] * 0.8
        base = len(m.p)
        cp = np.vstack([m.p, tip[None]])
        m.p = cp.astype(np.float32)
        m.n = np.vstack([m.n, tang[-1][None]]).astype(np.float32)
        m.uv = np.vstack([m.uv, [[0.5, vlen * uv_v_scale]]]).astype(np.float32)
        m.c = np.vstack([m.c, np.asarray(C[-1], np.uint8)[None] if np.asarray(C[-1]).dtype == np.uint8 else (np.clip(np.asarray(C[-1]), 0, 1) * 255).astype(np.uint8)[None]])
        last = (n - 1) * w
        ii = []
        for s in range(sides):
            ii += [last + s, last + s + 1, base]
        m.i = np.concatenate([m.i, np.asarray(ii, np.uint32)])
    return m


def icosphere(sub=1):
    t = (1 + 5 ** 0.5) / 2
    v = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
         (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    v = [np.array(a, float) / np.linalg.norm(a) for a in v]
    for _ in range(sub):
        cache = {}
        nf = []

        def mid(a, b):
            k = (min(a, b), max(a, b))
            if k not in cache:
                m = (v[a] + v[b]) / 2
                v.append(m / np.linalg.norm(m))
                cache[k] = len(v) - 1
            return cache[k]
        for a, b, c in f:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            nf += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        f = nf
    return np.array(v), np.array(f)


def hash3(p):
    """Дешёвый детерминированный шум от 3D точки → [-1,1]"""
    p = np.asarray(p, float)
    return np.sin(p[..., 0] * 12.9898 + p[..., 1] * 78.233 + p[..., 2] * 37.719) * 43758.5453 % 1.0 * 2 - 1


def vnoise(p, f):
    """гладкий value-шум на сумме синусов"""
    p = np.asarray(p, float) * f
    return (np.sin(p[..., 0] * 1.7 + np.sin(p[..., 1] * 2.3)) * np.cos(p[..., 2] * 1.9 + np.sin(p[..., 0] * 1.3)) + 0.5 * np.sin(p[..., 1] * 3.1 + p[..., 2] * 2.7)) / 1.5


def lump(center, radii, rng, sub=1, bump=0.35, spike=0.0, color_lo=(0.1, 0.2, 0.1), color_hi=(0.25, 0.35, 0.15), up=(0, 1, 0), flat_bottom=0.0, orient=None):
    """Неровный «клубок» хвои/листвы: икосфера с шумовым смещением. Сглаженные нормали."""
    v, f = icosphere(sub)
    seed = rng.random(3) * 10
    r = 1 + bump * vnoise(v * 1.6 + seed, 1.0) + bump * 0.6 * vnoise(v * 3.7 + seed * 2, 1.0)
    if spike > 0:
        r = r + spike * rng.standard_normal(len(v)) * 0.5
    r = np.clip(r, 0.35, 2.0)
    p = v * r[:, None]
    p = p * np.asarray(radii)[None]
    if flat_bottom > 0:
        p[:, 1] = np.where(p[:, 1] < 0, p[:, 1] * (1 - flat_bottom), p[:, 1])
    if orient is not None:
        p = p @ np.asarray(orient).T
    p = p + np.asarray(center)
    # нормали: по вершинам (усреднение граней) → «мягкая» форма, неровность даёт шум
    fn = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
    n = np.zeros_like(p)
    for k in range(3):
        np.add.at(n, f[:, k], fn)
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    # цвет: ниже — темнее, снаружи — светлее
    h = (v[:, 1] * 0.5 + 0.5)
    t = np.clip(h * 0.75 + 0.25 * (r - 0.6), 0, 1)
    lo, hi = np.asarray(color_lo), np.asarray(color_hi)
    col = lo[None] * (1 - t[:, None]) + hi[None] * t[:, None]
    col *= (0.9 + 0.2 * rng.random((len(v), 1)))
    col = np.concatenate([col, np.ones((len(v), 1))], 1)
    m = Mesh()
    m.add(p, n, np.zeros((len(p), 2)), col, f.reshape(-1))
    return m


def fib_sphere(n, rng=None):
    i = np.arange(n) + 0.5
    phi = np.arccos(1 - 2 * i / n)
    th = np.pi * (1 + 5 ** 0.5) * i
    d = np.stack([np.cos(th) * np.sin(phi), np.cos(phi), np.sin(th) * np.sin(phi)], 1)
    if rng is not None:
        d = d + rng.standard_normal(d.shape) * 0.12
        d /= np.linalg.norm(d, axis=1, keepdims=True)
    return d


def pompom(center, R, rng, nspikes=24, lo=(0.05, 0.12, 0.07), hi=(0.2, 0.3, 0.12), squash=(1.0, 0.7, 1.0), droop=0.0, width=0.05, core=True, up_bias=0.0):
    """Пучок хвои «ёжик»: ядро (икосаэдр) + нспайков тонких 3-гранных игл. Игла: основание у ядра, остриё — наружу."""
    d = fib_sphere(nspikes, rng)
    d[:, 1] += up_bias
    d[:, 1] -= droop * (d[:, 1] * 0 + 1)
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    sq = np.asarray(squash)
    lo, hi = np.asarray(lo), np.asarray(hi)
    P, N, C, I = [], [], [], []
    for k in range(nspikes):
        dd = d[k]
        L = R * rng.uniform(0.75, 1.25)
        r0 = R * 0.30
        base = center + dd * sq * r0
        tip = center + dd * sq * (r0 + L * 0.78)
        u, v, _ = frame_from(dd)
        w = R * width * rng.uniform(0.8, 1.3) * 3.2
        b = len(P)
        for a in (0, 2.094, 4.188):
            P.append(base + (u * np.cos(a) + v * np.sin(a)) * w)
            N.append(dd * 0.6 + (u * np.cos(a) + v * np.sin(a)) * 0.5)
            C.append(np.append(lo * rng.uniform(0.85, 1.1), 1.0))
        P.append(tip)
        N.append(dd)
        t = rng.uniform(0.6, 1.0) * (0.55 + 0.45 * (dd[1] * 0.5 + 0.5))
        C.append(np.append(lo * (1 - t) + hi * t, 1.0))
        I += [b, b + 1, b + 3, b + 1, b + 2, b + 3, b + 2, b, b + 3]
    m = Mesh()
    m.add(np.array(P), np.array(N) / (np.linalg.norm(np.array(N), axis=1, keepdims=True) + 1e-9), np.zeros((len(P), 2)), np.array(C), I)
    if core:
        c = lump(center, (R * 0.42 * sq[0], R * 0.42 * sq[1], R * 0.42 * sq[2]), rng, sub=0, bump=0.2, color_lo=lo * 0.8, color_hi=lo * 1.2)
        m.merge(c)
    return m


def leaf_cloud(center, R, rng, n, sq=(1, 0.75, 1), size=0.07, cols=((0.55, 0.48, 0.08), (0.80, 0.62, 0.10), (0.35, 0.40, 0.08))):
    """Облако настоящих листьев (ромбики 2 треугольника), случайно ориентированных."""
    P, N, C, I = [], [], [], []
    for k in range(n):
        d = rng.standard_normal(3)
        d /= np.linalg.norm(d)
        pos = center + d * R * rng.random() ** 0.45 * np.asarray(sq)
        nrm = rng.standard_normal(3)
        nrm /= np.linalg.norm(nrm)
        nrm = nrm * 0.6 + d * 0.5 + np.array([0, 0.3, 0])
        nrm /= np.linalg.norm(nrm)
        u, v, _ = frame_from(nrm)
        sz = size * rng.uniform(0.7, 1.3)
        b = len(P)
        for q in ((-1, 0), (0, 1.2), (1, 0), (0, -0.9)):
            P.append(pos + u * q[0] * sz * 0.7 + v * q[1] * sz)
            N.append(nrm)
        col = np.asarray(cols[rng.integers(len(cols))]) * rng.uniform(0.8, 1.15)
        for _ in range(4):
            C.append(np.append(col, 1.0))
        I += [b, b + 1, b + 2, b, b + 2, b + 3]
    m = Mesh()
    m.add(np.array(P), np.array(N), np.zeros((len(P), 2)), np.array(C), I)
    return m
