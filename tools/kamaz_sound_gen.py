#!/usr/bin/env python3
"""Офлайн-синтез звука КамАЗ-740 (V8 дизель, 4 такта) для игры «Станция».
Запуск:  python3 -I tools/kamaz_sound_gen.py assets/audio/kamaz.ksnd [--wav каталог_для_проверки]

Что делает. Двигатель — из ЗАПИСЕЙ пользователя (kamaz_idle/load.ogg, PSOLA, см. kamaz_engine_psola.py); если записей нет — физичная модель. Остальное — синтез:
  • двигатель — 5 диапазонов оборотов (700/1000/1400/1950/2550) × 2 режима (под газом / сброс газа). Каждая петля —
    ЦЕЛОЕ число рабочих циклов (2 оборота = 8 вспышек), поэтому стык бесшовный, а частота зажигания точна
    (700 об/мин → 46,7 Гц, 2000 → 133 Гц, f = rpm/60·4);
  • вспышка каждого из 8 цилиндров (порядок 1-5-4-2-6-3-7-8) = 1) стук сгорания (шумовой всплеск в полосе 0,5–3 кГц + резонансы блока),
    2) импульс выпуска, пропущенный через резонаторы трубы и глушителя (низкий «бубнящий» гул), 3) тик клапанов/ТНВД;
    у каждого цилиндра своя амплитуда, дрожание момента вспышки (на холостом сильнее — «бубнит»), слабые «ленивые» цилиндры;
  • гул шестерён двигателя (∝ rpm), гул/вой шестерён КПП (∝ скорости), ветер, хруст снега, шорох/скрип кунга,
    буксование, скрип тормозов — шумовые петли строятся в спектральной области (БПФ), поэтому периодичны сами по себе;
  • разовые: стартёр с прокруткой, удар подвески (4 вида), хлопок и скрип двери, лязг переключения, выпуск воздуха пневмотормоза.
Формат файла KSND: "KSND", u16 N; на звук: u8 длина имени, имя, u32 частота, u32 число семплов, u8 петля, s16 PCM (моно).
Никаких внешних данных: всё детерминированно из seed."""
import sys, struct, os
import numpy as np
from scipy.signal import lfilter, butter, sosfilt

FS = 22050
RNG = np.random.default_rng(740)
FIRING = [0, 4, 3, 1, 5, 2, 6, 7]   # 1-5-4-2-6-3-7-8 (индекс цилиндра − 1)
CYL_GAIN = np.array([1.0, 0.80, 0.96, 0.72, 1.05, 0.86, 0.76, 0.97])


def bp(x, lo, hi, order=2):
    sos = butter(order, [lo, hi], btype="band", fs=FS, output="sos")
    return sosfilt(sos, x)


def lp(x, fc, order=2):
    return sosfilt(butter(order, fc, btype="low", fs=FS, output="sos"), x)


def hp(x, fc, order=2):
    return sosfilt(butter(order, fc, btype="high", fs=FS, output="sos"), x)


def circ(fn, x, *a):
    """Применить фильтр к периодическому сигналу без стартового скачка: фильтруем три копии, берём среднюю."""
    L = len(x)
    return fn(np.tile(x, 3), *a)[L:2 * L]


def add_circ(buf, wave, pos):
    """Добавить wave в кольцевой буфер, начало в дробной позиции pos (линейная интерполяция по 2 семплам)."""
    i0 = int(np.floor(pos))
    fr = pos - i0
    n = len(wave)
    L = len(buf)
    idx = (i0 + np.arange(n)) % L
    np.add.at(buf, idx, wave * (1 - fr))
    idx2 = (i0 + 1 + np.arange(n)) % L
    np.add.at(buf, idx2, wave * fr)


# --------------------------------------------------------------------------- двигатель
def exhaust_kernel(rpm, load):
    """Импульс выпуска → резонансы трубы/глушителя. Длина ~0,35 с."""
    n = int(0.35 * FS)
    t = np.arange(n) / FS
    w = 0.0016 * (700.0 / rpm) ** 0.4              # время спада импульса продувки: короче на оборотах
    pulse = (1 - np.exp(-t / 0.00025)) * np.exp(-t / w)
    pulse -= 0.30 * (1 - np.exp(-(t - 0.0035).clip(0) / 0.0006)) * np.exp(-(t - 0.0035).clip(0) / (1.8 * w))  # отражённая волна
    # резонансы: (частота Гц, затухание с, вес)
    res = [(38.0, 0.050, 0.12), (62.0, 0.045, 0.30), (97.0, 0.036, 0.70), (151.0, 0.028, 1.00),
           (228.0, 0.022, 1.00), (341.0, 0.016, 0.80), (520.0, 0.011, 0.60), (760.0, 0.008, 0.35), (1100.0, 0.006, 0.2)]
    h = np.zeros(n)
    for f, _tau, a in res:
        tau = 2.2 / (np.pi * f)                    # добротность Q≈2,2: труба с глушителем сильно демпфирована
        h += a * np.exp(-t / tau) * np.sin(2 * np.pi * f * t)
    k = np.fft.irfft(np.fft.rfft(pulse) * np.fft.rfft(h))[:n]
    k = hp(k, 36.0, 2)
    k /= np.max(np.abs(k)) + 1e-9
    return k


def colored_noise(n, lo, hi):
    return bp(RNG.standard_normal(n), lo, hi, 2)


def render_engine(rpm, load, ncyc, seed):
    """load: 1.0 — под газом, 0.0 — сброс газа (подача топлива мала, слышна прокачка воздуха и механика)."""
    rng = np.random.default_rng(seed)
    L = int(round(ncyc * 120.0 / rpm * FS))
    nev = 8 * ncyc
    period = L / nev                                          # семплов между вспышками
    buf = np.zeros(L)
    kern = exhaust_kernel(rpm, load)
    # неровность: на холостом сильнее; ленивые цилиндры; медленное «плавание» (регулятор ТНВД) периодично по петле
    idle_k = np.clip((1500.0 - rpm) / 800.0, 0.0, 1.0)
    jit = (0.004 + 0.030 * idle_k)                            # дрожание момента вспышки, доли периода
    amp_sp = 0.05 + 0.20 * idle_k                             # разброс амплитуды вспышек
    ph = rng.uniform(0, 2 * np.pi, 3)
    slow = lambda k: (0.5 * np.sin(2 * np.pi * k * 1.0 / nev + ph[0]) + 0.3 * np.sin(2 * np.pi * k * 2.0 / nev + ph[1])
                      + 0.2 * np.sin(2 * np.pi * k * 3.0 / nev + ph[2]))
    lazy = rng.choice(8, size=2, replace=False)
    # шум для стука сгорания, подготовленный заранее (всплески — случайные куски)
    knock_noise = colored_noise(int(FS * 2), 450.0, 3200.0)
    block_noise = colored_noise(int(FS * 2), 180.0, 900.0)
    tk = np.arange(int(0.05 * FS)) / FS
    tau_k = (0.0075 - 0.0035 * np.clip((rpm - 700) / 1800, 0, 1))
    env_k = (1 - np.exp(-tk / 0.0004)) * np.exp(-tk / tau_k)
    tb = np.arange(int(0.08 * FS)) / FS
    block_res = (np.exp(-tb / 0.012) * np.sin(2 * np.pi * 410 * tb) * 0.7 + np.exp(-tb / 0.009) * np.sin(2 * np.pi * 790 * tb + 0.6) * 0.4
                 + np.exp(-tb / 0.007) * np.sin(2 * np.pi * 1330 * tb + 1.1) * 0.22)
    # доля вспышек в тик/выпуск
    exh_gain = (0.20 + 0.80 * load) * (0.85 + 0.30 * np.clip((rpm - 700) / 1900, 0, 1))
    knock_gain = (0.18 + 0.82 * load) * 0.95 * (1.15 - 0.40 * np.clip((rpm - 700) / 1900, 0, 1))
    for k in range(nev):
        c = FIRING[k % 8]
        g = 1.0 + (CYL_GAIN[c] - 1.0) * (0.3 + 0.7 * idle_k)
        if c in lazy and idle_k > 0.2:
            g *= 1.0 - 0.42 * idle_k * rng.uniform(0.5, 1.0)
        g *= 1.0 + 0.4 * idle_k * slow(k) * 0.5
        g *= 1.0 + amp_sp * rng.standard_normal() * 0.5
        g = max(g, 0.2)
        pos = k * period + rng.standard_normal() * jit * period * 0.5
        # выпуск: задержка открытия клапана ≈ 140° коленвала → сдвиг в долях оборота
        delay = 140.0 / 360.0 * 60.0 / rpm * FS
        add_circ(buf, kern * (exh_gain * g * 1.0), pos + delay)
        # стук сгорания
        o = rng.integers(0, len(knock_noise) - len(tk))
        kn = knock_noise[o:o + len(tk)] * env_k
        o2 = rng.integers(0, len(block_noise) - len(tb))
        bk = block_res * (block_noise[o2:o2 + len(tb)] * 0.5 + 0.5)
        add_circ(buf, kn * (knock_gain * g * rng.uniform(0.7, 1.25) * 0.55), pos)
        add_circ(buf, bk * (knock_gain * g * 0.10), pos)
        # тик клапанов/форсунок
        tick = np.exp(-tk[:int(0.004 * FS)] / 0.0008) * np.sin(2 * np.pi * rng.uniform(1700, 2600) * tk[:int(0.004 * FS)])
        add_circ(buf, tick * (0.06 + 0.03 * idle_k) * rng.uniform(0.5, 1.2), pos + rng.uniform(0.3, 0.7) * period)
    # гул впуска/газообмена: шум 150–1400 Гц, огибающая по вспышкам (круговая)
    nz = colored_noise(L, 150.0, 1400.0)
    tt = np.arange(L) / L * nev * 2 * np.pi
    envn = 0.55 + 0.45 * np.cos(tt) ** 2
    buf += nz * envn * (0.10 + 0.10 * (1 - load) + 0.08 * np.clip((rpm - 700) / 1900, 0, 1))
    # шестерни ГРМ/ТНВД: тоны кратны оборотам (целое число периодов в петле)
    rev = rpm / 60.0
    tl = np.arange(L) / FS
    # целочисленность: подгоняем частоты к частоте петли f0 = 1/T
    T = L / FS
    for mult, a in ((12, 0.020), (24, 0.012), (36, 0.007)):
        cyc = round(mult * rev * T)
        buf += a * np.sin(2 * np.pi * cyc / T * tl + mult)
    buf = circ(hp, buf, 40.0, 2)
    # уровень по закону: громче с оборотами; на сбросе газа тише (diesel без подачи топлива)
    k = np.clip((rpm - 700.0) / 1850.0, 0.0, 1.0)
    target_db = (-19.5 + 4.5 * k) if load > 0.5 else (-28.0 + 5.5 * k)
    buf = buf / (np.sqrt(np.mean(buf ** 2)) + 1e-12) * 10 ** (target_db / 20.0)
    buf = np.tanh(buf * 1.2) / 1.2                   # мягкое ограничение пиков (периодично — стык не страдает)
    return buf, L


# --------------------------------------------------------------------------- периодические шумовые петли (БПФ)
def fft_noise(L, shape, seed):
    """Периодический шум: случайные фазы, амплитудный спектр shape(f_гц)."""
    rng = np.random.default_rng(seed)
    f = np.fft.rfftfreq(L, 1.0 / FS)
    mag = shape(np.maximum(f, 1e-9))
    mag[0] = 0.0
    ph = rng.uniform(0, 2 * np.pi, len(f))
    x = np.fft.irfft(mag * np.exp(1j * ph), L)
    return x / (np.std(x) + 1e-12)


def make_wind(L=FS * 4):
    sh = lambda f: (1.0 / np.sqrt(1 + (f / 180.0) ** 2)) * (1.0 / (1 + (f / 2600.0) ** 2)) * (f > 40.0) * (1 + 0.8 * np.exp(-0.5 * ((f - 900) / 250) ** 2))
    x = fft_noise(L, sh, 11)
    t = np.arange(L) / L
    gust = 1.0 + 0.30 * np.sin(2 * np.pi * 2 * t + 0.7) + 0.18 * np.sin(2 * np.pi * 5 * t + 2.0) + 0.10 * np.sin(2 * np.pi * 9 * t)
    # лёгкий свист щели в окне: узкий тон с плавающей амплитудой (целое число периодов)
    whist = np.sin(2 * np.pi * 1180 * 4 * t * 1.0) * (0.04 + 0.03 * np.sin(2 * np.pi * 3 * t))
    return x * gust * 0.4 + whist


def make_crunch(L=FS * 4):
    """Хруст снега под колёсами: серия коротких «хрустов» (шумовые всплески с резким фронтом и скрипом) + мелкая «крупа»."""
    rng = np.random.default_rng(21)
    buf = np.zeros(L)
    nz = RNG.standard_normal(FS)
    big = colored_noise(FS, 700.0, 4800.0)
    squeak = colored_noise(FS, 2200.0, 5200.0)
    n_ev = 96                                   # ≈ 24/с при скорости пропорционального питча 1,0
    for _ in range(n_ev):
        d = int(rng.uniform(0.012, 0.045) * FS)
        o = rng.integers(0, FS - d)
        t = np.arange(d) / FS
        env = (1 - np.exp(-t / 0.0008)) * np.exp(-t / rng.uniform(0.006, 0.016))
        w = (big[o:o + d] * rng.uniform(0.4, 1.0) + squeak[o:o + d] * rng.uniform(0.0, 0.5)) * env
        add_circ(buf, w * rng.uniform(0.25, 1.0), rng.uniform(0, L))
        # низкая «просадка» наста — глухой хруст
        dd = int(0.03 * FS)
        tt = np.arange(dd) / FS
        add_circ(buf, np.sin(2 * np.pi * rng.uniform(70, 140) * tt) * np.exp(-tt / 0.01) * rng.uniform(0.1, 0.5), rng.uniform(0, L))
    # мелкая «крупа»: плотные микро-щелчки
    for _ in range(900):
        d = int(rng.uniform(0.0008, 0.003) * FS)
        o = rng.integers(0, FS - d)
        t = np.arange(d) / FS
        add_circ(buf, big[o:o + d] * np.exp(-t / 0.0006) * rng.uniform(0.05, 0.3), rng.uniform(0, L))
    return circ(hp, buf, 90.0, 2)


def make_body(L=FS * 6):
    """Шорох и скрип кузова/кунга: низкое дребезжание, жестяные панели, редкие скрипы (стик-слип, глиссандо)."""
    rng = np.random.default_rng(31)
    t = np.arange(L) / FS
    rum = fft_noise(L, lambda f: (f > 35) * (f < 420) / (1 + (f / 140.0) ** 2), 5)
    mod = 0.6 + 0.4 * np.sin(2 * np.pi * 1 * t / (L / FS) * 3 + 0.4) * np.sin(2 * np.pi * 7 * t / (L / FS))
    x = rum * np.abs(mod) * 0.45
    tin = colored_noise(L, 600.0, 2800.0)
    for _ in range(26):                          # жестяной дребезг: короткие затухающие пачки
        d = int(rng.uniform(0.04, 0.16) * FS)
        s = rng.integers(0, L - d)
        tt = np.arange(d) / FS
        env = np.exp(-tt / rng.uniform(0.02, 0.06)) * (1 + np.sign(np.sin(2 * np.pi * rng.uniform(25, 60) * tt)) * 0.5)
        add_circ(x, tin[s:s + d] * env * rng.uniform(0.04, 0.12), rng.uniform(0, L))
    # скрипы убраны: пила стик-слип резала слух (замечание игрока) — остаётся низкий гул и жестяной дребезг
    return circ(hp, x, 30.0, 1)


def make_slip(L=FS * 3):
    """Буксование: шипящий рёв пробуксовки, амплитудная модуляция от вращения колёс (≈8 Гц) + визг резины."""
    t = np.arange(L) / FS
    x = fft_noise(L, lambda f: (f > 120) / (1 + (f / 1800.0) ** 2) * (1 + 1.2 * np.exp(-0.5 * ((f - 1100) / 400) ** 2)), 41)
    # целое число периодов за 3 с: 24 Гц·3 = 72; модуляция 8 Гц → 24
    x *= 0.65 + 0.35 * np.sin(2 * np.pi * 8 * t) * np.sin(2 * np.pi * 1 * t + 1.2) ** 2 + 0.2 * np.sin(2 * np.pi * 16 * t)
    sq = 0.5 * np.sin(2 * np.pi * 1020 * t + 3.0 * np.sin(2 * np.pi * 7 * t)) + 0.3 * np.sin(2 * np.pi * 1530 * t + 2.0 * np.sin(2 * np.pi * 5 * t))
    sq *= 0.35 + 0.35 * np.sin(2 * np.pi * 2 * t) ** 2
    return x * 0.5 + sq * 0.12


def make_brake(L=FS * 3):
    """Скрип тормозных колодок: два тона с неустойчивой амплитудой (стик-слип) + шорох."""
    t = np.arange(L) / FS
    f1 = 1760.0
    f2 = 3290.0
    am = 0.5 + 0.5 * np.sin(2 * np.pi * 3 * t + 0.3) * np.sin(2 * np.pi * 1 * t + 1.0)
    sig = (np.sin(2 * np.pi * f1 * t + 0.35 * np.sin(2 * np.pi * 4 * t)) * 0.55
           + np.sin(2 * np.pi * f2 * t + 0.7) * 0.25 + np.sin(2 * np.pi * f1 * 2 * t) * 0.10) * np.clip(am, 0, 1) ** 1.5
    # сколько тона — почти чистый; сверху шорох дисков
    sh = fft_noise(L, lambda f: (f > 800) / (1 + (f / 5000.0) ** 2), 52)
    return sig * 0.5 + sh * 0.08 * am


def make_gear_in(L=FS * 2):
    """Гул входных шестерён КПП/двигателя: опорная частота при 1500 об/мин = 25 Гц·17 зубьев = 425 Гц, гармоники, модуляция оборотами."""
    t = np.arange(L) / FS
    x = np.zeros(L)
    for k, a in ((1, 1.0), (2, 0.55), (3, 0.22), (4, 0.10)):
        x += a * np.sin(2 * np.pi * 425.0 * k * t + k)
    x *= 1 + 0.18 * np.sin(2 * np.pi * 25.0 * t)
    x += fft_noise(L, lambda f: (f > 150) / (1 + (f / 1500.0) ** 2), 61) * 0.12
    return x


def make_whine(base, harm, L=FS * 2, mod=6.0, seed=70):
    """Вой/гул шестерён по скорости. base — частота при опорной скорости; тональный, с гармониками и бортовой модуляцией."""
    t = np.arange(L) / FS
    x = np.zeros(L)
    for k, a in harm:
        x += a * np.sin(2 * np.pi * base * k * t + 0.9 * k)
    x *= 1 + 0.16 * np.sin(2 * np.pi * mod * t) + 0.07 * np.sin(2 * np.pi * 2 * mod * t + 1.0)
    x += fft_noise(L, lambda f: (f > 100) / (1 + (f / 1200.0) ** 2), seed) * 0.10
    return x


# --------------------------------------------------------------------------- разовые
def _seam(x, ms=25.0, cyc=None):
    """Бесшовная петля. Обрезаем ЦЕЛОЕ число циклов зажигания (cyc — длина цикла в семплах), иначе фаза двигателя скачет на каждом круге;
    начало плавно подмешивается к срезанному хвосту, который отличается ровно на целое число циклов."""
    n = int(ms / 1000.0 * FS)
    if len(x) < 6 * n:
        return x
    if cyc is None:
        trim = n
    else:
        trim = int(round(np.ceil(n / cyc) * cyc))
    fi = np.sin(np.linspace(0, np.pi / 2, n))
    fo = np.cos(np.linspace(0, np.pi / 2, n))
    L = len(x)
    y = x[:L - trim].copy()
    y[:n] = x[:n] * fi + x[L - trim:L - trim + n] * fo
    return y



def _decode_mp3(path):
    import subprocess
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-ac", "1", "-ar", str(FS), "-f", "s16le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768.0


def _f0_of(x, guess):
    """Точная частота зажигания участка по автокорреляции (нижние 300 Гц), около догадки guess."""
    from scipy.signal import butter, sosfiltfilt
    y = sosfiltfilt(butter(4, 300, "low", fs=FS, output="sos"), x)
    y = y - np.mean(y)
    n = len(y)
    ac = np.correlate(y, y, "full")[n - 1:]
    ac /= ac[0] + 1e-12
    lo, hi = int(FS / (guess * 1.15)), int(FS / (guess * 0.87))
    k = lo + int(np.argmax(ac[lo:hi]))
    a, b, c = ac[k - 1], ac[k], ac[k + 1]
    d = (a - c) / (2.0 * (a - 2 * b + c) + 1e-12)
    return FS / (k + d)


def _real_loop(x, f_seg, f_nom, xf_ms=30.0):
    """Бесшовная петля из настоящей записи: подгоняем частоту зажигания к номиналу полосы (небольшая передискретизация),
    длина — целое число периодов, стык — подмешивание продолжения записи (фаза не скачет)."""
    from fractions import Fraction
    from scipy.signal import resample_poly
    r = Fraction(f_seg / f_nom).limit_denominator(400)      # новая длина = старая * (f_seg/f_nom)
    y = resample_poly(x, r.numerator, r.denominator)
    P = FS / f_nom
    xf = int(xf_ms / 1000.0 * FS)
    N = int(np.floor((len(y) - xf) / P))
    L = int(round(N * P))
    fi = np.sin(np.linspace(0, np.pi / 2, xf))
    fo = np.cos(np.linspace(0, np.pi / 2, xf))
    out = y[:L].copy()
    out[:xf] = y[:xf] * fi + y[L:L + xf] * fo
    return out


# (обороты полосы, источник, начало с, конец с, частота зажигания приблизительно) — устойчивые участки из записей пользователя;
# обороты ↔ частота: 700 об/мин = 37 Гц (холостой в записи)
REAL_SEGS = {
    700: ("depart", 2.0, 4.3, 37.1),
    1000: ("depart", 12.0, 13.1, 51.4),
    1400: ("depart", 18.0, 23.4, 74.5),
    1950: ("gears", 10.0, 10.75, 103.0),
    2550: ("depart", 13.2, 14.65, 130.0),
}


def _smooth_psd(y, f_grid):
    """Сглаженная (1/3 октавы) спектральная плотность периодической петли — на общей сетке частот."""
    from scipy.signal import welch
    yy = np.tile(y, int(np.ceil(16384 / len(y))) + 1)
    f, p = welch(yy, fs=FS, nperseg=8192)
    lf = np.log2(np.maximum(f, 1.0))
    out = np.zeros_like(f_grid)
    lg = np.log2(np.maximum(f_grid, 1.0))
    for i, c in enumerate(lg):
        m = np.abs(lf - c) < (1.0 / 6.0)
        out[i] = p[m].mean() if m.any() else 1e-14
    return out


def _match_spectrum(y, target_psd, f_grid, max_db=18.0):
    """Подгоняет спектральный наклон петли под целевой (петля периодична — умножение в частотной области не рвёт стык)."""
    src = _smooth_psd(y, f_grid)
    g = np.sqrt(np.maximum(target_psd, 1e-14) / np.maximum(src, 1e-14))
    g = np.clip(g, 10 ** (-max_db / 20.0), 10 ** (max_db / 20.0))
    Y = np.fft.rfft(y)
    fr = np.fft.rfftfreq(len(y), 1.0 / FS)
    gi = np.interp(fr, f_grid, g)
    gi[fr < 25.0] = 0.0
    return np.fft.irfft(Y * gi, n=len(y))


def engine_from_recordings(src_dir):
    srcs = {"depart": _decode_mp3(os.path.join(src_dir, "depart.mp3")), "gears": _decode_mp3(os.path.join(src_dir, "gears.mp3"))}
    from scipy.signal import butter, sosfiltfilt
    lp = butter(2, 1700.0, btype="low", fs=FS, output="sos")
    raw = {}
    for rpm, (src, t0, t1, g) in REAL_SEGS.items():
        seg = srcs[src][int(t0 * FS):int(t1 * FS)]
        f_seg = _f0_of(seg, g)
        f_nom = rpm / 700.0 * 37.1
        loop = _real_loop(seg, f_seg, f_nom)
        loop = loop - np.mean(loop)
        loop /= max(np.sqrt(np.mean(loop ** 2)), 1e-9)
        off = _real_loop(sosfiltfilt(lp, seg), f_seg, f_nom)
        off = off - np.mean(off)
        off /= max(np.sqrt(np.mean(off ** 2)), 1e-9)
        raw[rpm] = (loop, off)
        print("  eng %d: f_seg %.1f -> %.1f Гц, петля %.2f с" % (rpm, f_seg, f_nom, len(loop) / FS))
    # Участок 1950 снят другим микрофоном/местом (в нём 80 % энергии — бас: «гудит на оборотах»): тембр берём как среднее
    # соседних полос 1400 и 2550 (по спектру, в дБ), сохраняя саму структуру импульсов зажигания записи.
    fg = np.geomspace(30.0, 9000.0, 160)
    p14 = _smooth_psd(raw[1400][0], fg)
    p25 = _smooth_psd(raw[2550][0], fg)
    tgt = np.sqrt(p14 * p25)
    tgt *= 1.0 / np.sum(tgt)
    for k, name in enumerate(("on", "off")):
        y = raw[1950][k]
        t = tgt.copy()
        if name == "off":
            t = t * np.where(fg > 1700.0, 0.03, 1.0)
        y2 = _match_spectrum(y, t * np.sum(_smooth_psd(y, fg)), fg)
        y2 = y2 - np.mean(y2)
        raw[1950] = (y2, raw[1950][1]) if k == 0 else (raw[1950][0], y2)
    eng = {}
    for rpm in raw:
        k = (rpm - 700.0) / 1850.0
        for name, y, tgt_rms in (("on", raw[rpm][0], 0.17 * (1.0 + 0.35 * k)), ("off", raw[rpm][1] * 0.9, 0.11 * (1.0 + 0.35 * k))):
            y = y * (tgt_rms / max(np.sqrt(np.mean(y ** 2)), 1e-9))
            eng[(rpm, name)] = np.tanh(y * 1.2) * 0.85
    return eng


def make_starter():
    """Стартёр: щелчок втягивающего реле, раскрутка с компрессионными «ту-ту-ту» (4/оборот), вой бендикса; кончается за миг до схватывания."""
    rng = np.random.default_rng(81)
    T = 1.5
    n = int(T * FS)
    t = np.arange(n) / FS
    x = np.zeros(n)
    # реле
    d = int(0.05 * FS)
    tt = np.arange(d) / FS
    x[:d] += (np.sin(2 * np.pi * 220 * tt) * np.exp(-tt / 0.02) * 0.8 + bp(RNG.standard_normal(d), 800, 3500, 1) * np.exp(-tt / 0.004) * 0.6)
    # обороты проворота: 0 → 190 → 215 об/мин за 1,3 с
    rpm_c = 60 + 150 * (1 - np.exp(-(t - 0.05).clip(0) / 0.35)) - 0.0 * t
    ph = np.cumsum(rpm_c / 60.0) / FS            # обороты вала
    # компрессионные толчки: 4 на оборот, неровные (разная компрессия цилиндров)
    comp = np.zeros(n)
    kern_t = np.arange(int(0.05 * FS)) / FS
    kern = np.exp(-kern_t / 0.012) * np.sin(2 * np.pi * 55 * kern_t) + 0.5 * bp(RNG.standard_normal(len(kern_t)), 300, 1500, 1) * np.exp(-kern_t / 0.006)
    ev = np.floor(ph * 4).astype(int)
    idx = np.where(np.diff(ev) > 0)[0]
    for j, i in enumerate(idx):
        a = (0.7 + 0.5 * rng.random()) * (1.0 if (j % 8) not in (2, 5) else 0.6)
        end = min(n, i + len(kern))
        comp[i:end] += kern[:end - i] * a
    x += comp * 0.9
    # вой стартёра и бендикса (частота растёт с оборотами)
    f_w = 160 + 2.2 * rpm_c
    ph_w = 2 * np.pi * np.cumsum(f_w) / FS
    whirr = np.sin(ph_w) * 0.07 + np.sin(2 * ph_w) * 0.03
    whirr += bp(RNG.standard_normal(n), 400, 1400, 1) * 0.015
    ramp = np.clip((t - 0.05) / 0.08, 0, 1)
    x += whirr * ramp
    # плавный выход в конце (схватывание берёт на себя двигатель)
    x *= np.clip((T - t) / 0.25, 0, 1)
    return hp(x, 30.0, 1)


def make_thump(kind):
    """Удар подвески об отбойник/упор: глухой низкочастотный «бум» рамы + лязг металла + дребезг кунга. Четыре вида."""
    rng = np.random.default_rng(90 + kind)
    n = int(0.9 * FS)
    t = np.arange(n) / FS
    f0 = [62.0, 74.0, 52.0, 88.0][kind]
    x = np.sin(2 * np.pi * f0 * t * (1 - 0.18 * (1 - np.exp(-t / 0.06)))) * np.exp(-t / [0.10, 0.08, 0.14, 0.07][kind]) * 1.0
    x += np.sin(2 * np.pi * f0 * 2.1 * t) * np.exp(-t / 0.05) * 0.35
    cl = bp(RNG.standard_normal(n), 700, 3200, 2) * np.exp(-t / 0.018) * 0.6
    cl += np.sin(2 * np.pi * rng.uniform(900, 1500) * t) * np.exp(-t / 0.045) * 0.20
    x += cl * (1 - 0.15 * kind)
    # дребезг кунга после удара: затухающие пачки
    rat = bp(RNG.standard_normal(n), 250, 1800, 1)
    ev = np.zeros(n)
    for j in range(7):
        p0 = int((0.03 + j * rng.uniform(0.04, 0.08)) * FS)
        d = int(0.04 * FS)
        if p0 + d < n:
            tt = np.arange(d) / FS
            ev[p0:p0 + d] += rat[p0:p0 + d] * np.exp(-tt / 0.012) * (0.5 ** j) * 0.9
    x += ev * 0.5
    x *= np.clip(t / 0.0015, 0, 1)
    return hp(x, 25.0, 1)


def make_door_slam():
    """Хлопок двери кабины: тупой удар 60–110 Гц, металлический щелчок замка, короткое дребезжание."""
    n = int(0.7 * FS)
    t = np.arange(n) / FS
    x = np.sin(2 * np.pi * 85 * t) * np.exp(-t / 0.05) * 1.0 + np.sin(2 * np.pi * 150 * t) * np.exp(-t / 0.035) * 0.5
    x += bp(RNG.standard_normal(n), 500, 3500, 2) * np.exp(-t / 0.012) * 0.7
    # замок: второй щелчок через ~25 мс
    d = int(0.03 * FS)
    p = int(0.026 * FS)
    tt = np.arange(d) / FS
    x[p:p + d] += (np.sin(2 * np.pi * 2300 * tt) * np.exp(-tt / 0.004) * 0.35 + np.sin(2 * np.pi * 1450 * tt) * np.exp(-tt / 0.006) * 0.3)
    x += bp(RNG.standard_normal(n), 300, 1500, 1) * np.exp(-((t - 0.09) / 0.05) ** 2) * 0.12
    x *= np.clip(t / 0.001, 0, 1)
    return hp(x, 30.0, 1)


def make_door_open():
    """Открывание двери: щелчок ручки/замка и мягкий глухой ход двери на упор (без скрипа петли), 0,45 с."""
    n = int(0.45 * FS)
    t = np.arange(n) / FS
    x = np.zeros(n)
    d = int(0.03 * FS)
    tt = np.arange(d) / FS
    x[:d] += bp(RNG.standard_normal(d), 700, 3200, 1) * np.exp(-tt / 0.005) * 0.45 + np.sin(2 * np.pi * 1250 * tt) * np.exp(-tt / 0.008) * 0.18
    p = int(0.12 * FS)
    tt2 = np.arange(n - p) / FS
    x[p:] += np.sin(2 * np.pi * 70 * tt2) * np.exp(-tt2 / 0.06) * 0.5 + bp(RNG.standard_normal(n - p), 120, 700, 1) * np.exp(-tt2 / 0.025) * 0.25
    return hp(x, 35.0, 1)


def make_shift():
    """Переключение передачи: лязг шестерён/синхронизатора + «щёлк» рычага."""
    n = int(0.5 * FS)
    t = np.arange(n) / FS
    x = bp(RNG.standard_normal(n), 400, 3000, 2) * np.exp(-t / 0.02) * 0.9
    x += np.sin(2 * np.pi * 135 * t) * np.exp(-t / 0.05) * 0.7
    x += np.sin(2 * np.pi * 980 * t) * np.exp(-t / 0.02) * 0.2
    d = int(0.16 * FS)
    p = int(0.12 * FS)
    tt = np.arange(d) / FS
    x[p:p + d] += (bp(RNG.standard_normal(d), 300, 2500, 1) * np.exp(-tt / 0.015) * 0.5 + np.sin(2 * np.pi * 110 * tt) * np.exp(-tt / 0.04) * 0.5)
    x *= np.clip(t / 0.001, 0, 1)
    return hp(x, 30.0, 1)


def make_air():
    """Пневмотормоз КамАЗа: выпуск воздуха «пш-ш», 0,9 с, шипение с мягким окончанием."""
    n = int(1.0 * FS)
    t = np.arange(n) / FS
    x = fft_noise(n, lambda f: (f > 300) / (1 + (f / 5500.0) ** 2) * (1 + 1.5 * np.exp(-0.5 * ((f - 3300) / 900) ** 2)), 111)
    env = (1 - np.exp(-t / 0.012)) * np.exp(-t / 0.28) + 0.35 * np.exp(-t / 0.7) * np.clip((t - 0.03) / 0.05, 0, 1)
    return x * env * 0.45


# --------------------------------------------------------------------------- упаковка
def normalize(x, peak):
    x = x - np.mean(x)
    m = np.max(np.abs(x))
    return x / m * peak if m > 0 else x


def main():
    out = sys.argv[1]
    wavdir = None
    if "--wav" in sys.argv:
        wavdir = sys.argv[sys.argv.index("--wav") + 1]
        os.makedirs(wavdir, exist_ok=True)
    sounds = {}
    # двигатель: общая нормировка по самой громкой петле, чтобы уровни между оборотами были естественными
    bands = [(700, 17), (1000, 24), (1400, 33), (1950, 46), (2550, 60)]   # (об/мин, целых рабочих циклов) → 2,4…2,8 с
    root = os.path.dirname(os.path.dirname(os.path.abspath(out)))
    idle_ogg = os.path.join(os.path.dirname(os.path.abspath(out)), "kamaz_idle.ogg")
    load_ogg = os.path.join(os.path.dirname(os.path.abspath(out)), "kamaz_load.ogg")
    eng = {}
    src_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "src_audio")
    if os.path.exists(os.path.join(src_dir, "depart.mp3")):
        # ДВИГАТЕЛЬ ИЗ НАСТОЯЩИХ ЗАПИСЕЙ: устойчивые участки на нужных оборотах (без растягивания холостого вверх по высоте)
        for (rpm, name), x in engine_from_recordings(src_dir).items():
            sounds["eng_%d_%s" % (rpm, name)] = (x, True)
    elif os.path.exists(idle_ogg) and os.path.exists(load_ogg):
        # ДВИГАТЕЛЬ ИЗ ЗАПИСЕЙ ПОЛЬЗОВАТЕЛЯ (PSOLA, tools/kamaz_engine_psola.py): тембр настоящий, обороты — по частоте зажигания
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import kamaz_engine_psola as KP
        from scipy.signal import butter as _bt, sosfiltfilt as _sf
        srcs = {"on": KP.Source(KP.load_ogg(load_ogg, FS), FS), "off": KP.Source(KP.load_ogg(idle_ogg, FS), FS)}
        hp_sos = _bt(2, 1500.0, btype="high", fs=FS, output="sos")
        lp_sos = _bt(2, 7000.0, btype="low", fs=FS, output="sos")
        for rpm, _nc in bands:
            k = (rpm - 700.0) / 1850.0
            for name in ("on", "off"):
                y = KP.render(srcs[name], float(rpm))
                # с ростом оборотов двигатель звучит ярче и громче (в записях обороты постоянны)
                y = y + (0.22 * k) * _sf(hp_sos, y)      # было 0.9 с срезом 700 Гц: визгливый «скрип» на скорости
                y = _sf(lp_sos, y)
                y = y - np.mean(y)
                tgt = (0.16 if name == "on" else 0.11) * (1.0 + 0.55 * k)
                eng[(rpm, name)] = y * (tgt / max(np.sqrt(np.mean(y ** 2)), 1e-9))
        for (rpm, name), x in eng.items():
            sounds["eng_%d_%s" % (rpm, name)] = (_seam(np.tanh(x * 1.7) * 0.80, cyc=FS * 120.0 / rpm), True)   # мягкий лимитер вместо жёсткого клиппинга (был ±0.97 «квадрат»)
    else:
        for rpm, nc in bands:
            for name, load in (("on", 1.0), ("off", 0.0)):
                x, L = render_engine(float(rpm), load, nc, seed=rpm + (7 if load > 0.5 else 3))
                eng[(rpm, name)] = x
        peak_all = max(np.max(np.abs(x)) for x in eng.values())
        for (rpm, name), x in eng.items():
            sounds["eng_%d_%s" % (rpm, name)] = (0.80 * (x - np.mean(x)) / peak_all, True)
    sounds["gear_in"] = (normalize(make_gear_in(), 0.5), True)
    sounds["whine1"] = (normalize(make_whine(150.0, ((1, 1.0), (2, 0.6), (3, 0.3), (4, 0.15), (6, 0.08)), mod=5.0, seed=71), 0.5), True)
    sounds["whine2"] = (normalize(make_whine(420.0, ((1, 1.0), (2, 0.35), (3, 0.12)), mod=8.0, seed=72), 0.5), True)
    sounds["wind"] = (normalize(make_wind(), 0.6), True)
    sounds["crunch"] = (normalize(make_crunch(), 0.7), True)
    sounds["body"] = (normalize(make_body(), 0.6), True)
    sounds["slip"] = (normalize(make_slip(), 0.6), True)
    sounds["brake"] = (normalize(make_brake(), 0.6), True)
    sounds["starter"] = (normalize(make_starter(), 0.7), False)
    for i in range(4):
        sounds["thump%d" % i] = (normalize(make_thump(i), 0.85), False)
    sounds["door_open"] = (normalize(make_door_open(), 0.6), False)
    sounds["door_slam"] = (normalize(make_door_slam(), 0.8), False)
    sounds["shift"] = (normalize(make_shift(), 0.7), False)
    sounds["air"] = (normalize(make_air(), 0.6), False)
    with open(out, "wb") as f:
        f.write(b"KSND")
        f.write(struct.pack("<H", len(sounds)))
        total = 0
        for name, (x, loop) in sounds.items():
            pcm = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
            nb = name.encode()
            f.write(struct.pack("<B", len(nb)) + nb)
            f.write(struct.pack("<IIB", FS, len(pcm), 1 if loop else 0))
            f.write(pcm.tobytes())
            total += len(pcm) * 2
            if wavdir:
                import wave
                with wave.open(os.path.join(wavdir, name + ".wav"), "wb") as w:
                    w.setnchannels(1)
                    w.setsampwidth(2)
                    w.setframerate(FS)
                    w.writeframes(pcm.tobytes())
    print("записано %s: %d звуков, %.2f МБ PCM" % (out, len(sounds), total / 1e6))


if __name__ == "__main__":
    main()
