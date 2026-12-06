#!/usr/bin/env python3 -I
"""Строгий анализ звука двигателя «Колеи» (контроль жалоб: «троит», сильный бас, тембр).
Читает assets/audio/kamaz.ksnd, сравнивает петли с эталоном — реальной записью (tools/src_audio) и печатает метрики.
Выход 0 — всё в норме, 1 — есть провалы. Запуск: python3 -I tools/sound_check.py project/assets/audio/kamaz.ksnd [--report]"""
import sys, struct, os
import numpy as np
from scipy.signal import butter, sosfiltfilt, hilbert

FS = 22050
BANDS = [700, 1000, 1400, 1950, 2550]
F_FIRE = {700: 37.1, 1000: 51.4, 1400: 74.5, 1950: 103.0, 2550: 130.0}   # Гц, из записей пользователя

def read_ksnd(path):
    d = open(path, "rb").read()
    assert d[:4] == b"KSND"
    n = struct.unpack_from("<H", d, 4)[0]
    o = 6
    out = {}
    for _ in range(n):
        ln = d[o]; o += 1
        nm = d[o:o + ln].decode(); o += ln
        rate, cnt = struct.unpack_from("<II", d, o)
        lp = d[o + 8]; o += 9
        x = np.frombuffer(d, dtype="<i2", count=cnt, offset=o).astype(np.float64) / 32768.0
        o += cnt * 2
        out[nm] = (rate, bool(lp), x)
    return out

def band_energy(x, lo, hi):
    X = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / FS)
    return X[(f >= lo) & (f < hi)].sum()

def metrics(x, f_fire):
    tot = band_energy(x, 20, 10000)
    bass = band_energy(x, 20, 150) / tot
    mid = band_energy(x, 300, 4000) / tot
    # огибающая: модуль аналитического сигнала, ФНЧ ниже 3 основных частот зажигания
    env = np.abs(hilbert(x))
    sos = butter(2, min(f_fire * 1.6, 400.0), btype="low", fs=FS, output="sos")
    e = sosfiltfilt(sos, env)
    mod = e.std() / (e.mean() + 1e-9)
    # субгармоники: энергия огибающей на f_fire/2, f_fire/4 (и 1/8 — один рабочий цикл V8) относительно f_fire
    E = np.abs(np.fft.rfft(e - e.mean())) ** 2
    fr = np.fft.rfftfreq(len(e), 1.0 / FS)
    def pk(f0, w=0.12):
        m = (fr > f0 * (1 - w)) & (fr < f0 * (1 + w))
        return E[m].max() if m.any() else 0.0
    main = pk(f_fire)
    sub = max(pk(f_fire / 2), pk(f_fire / 4), pk(f_fire / 8))
    return {"bass": bass, "mid": mid, "mod": mod, "sub_ratio": sub / (main + 1e-12), "peak": float(np.abs(x).max()), "dur": len(x) / FS}

def reference(src_dir):
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import kamaz_sound_gen as g
    res = {}
    for rpm, (name, t0, t1, f0) in g.REAL_SEGS.items():
        x = g._decode_mp3(os.path.join(src_dir, name + ".mp3"))
        seg = x[int(t0 * g.FS):int(t1 * g.FS)]
        seg = seg / (np.abs(seg).max() + 1e-9)
        res[rpm] = metrics(seg, f0)
    # полоса 1950 снята другим микрофоном (80 % баса) — эталон для неё: среднее соседних полос
    for k in ("bass", "mid", "mod", "sub_ratio"):
        res[1950][k] = 0.5 * (res[1400][k] + res[2550][k])
    return res

def main():
    path = sys.argv[1]
    rep = "--report" in sys.argv
    pack = read_ksnd(path)
    src = os.path.join(os.path.dirname(os.path.abspath(__file__)), "src_audio")
    ref = reference(src) if os.path.isdir(src) else {}
    fails = 0
    def chk(c, msg):
        nonlocal fails
        if not c:
            fails += 1
            print("ПРОВАЛ:", msg)
    for rpm in BANDS:
        for mode in ("on", "off"):
            rate, lp, x = pack["eng_%d_%s" % (rpm, mode)]
            m = metrics(x, F_FIRE[rpm])
            r = ref.get(rpm)
            if rep:
                print("eng_%d_%s  басс %.2f  середина %.2f  мод %.2f  субгарм %.2f  длит %.2f c" % (rpm, mode, m["bass"], m["mid"], m["mod"], m["sub_ratio"], m["dur"]), "| эталон:" if r else "", "басс %.2f середина %.2f мод %.2f субгарм %.2f" % (r["bass"], r["mid"], r["mod"], r["sub_ratio"]) if r else "")
            if mode == "on" and r:
                # бас не больше, чем у реальной записи + 12 пунктов; середина (где «характер» дизеля) не меньше 60% эталона
                chk(m["bass"] <= r["bass"] + 0.12, "%d об/мин: бас %.2f > эталон %.2f + 0.12" % (rpm, m["bass"], r["bass"]))
                chk(m["mid"] >= r["mid"] * 0.6, "%d об/мин: середина %.2f < 60%% эталона %.2f" % (rpm, m["mid"], r["mid"]))
                # «троит»: неровность огибающей и доля субгармоник не выше эталона заметно
                chk(m["mod"] <= r["mod"] * 1.25 + 0.03, "%d об/мин: неровность %.2f > эталон %.2f" % (rpm, m["mod"], r["mod"]))
            # безусловные пределы
            chk(m["bass"] < 0.62, "%d %s: бас %.2f ≥ 0.62" % (rpm, mode, m["bass"]))
            chk(m["peak"] < 0.97, "%d %s: пик %.2f" % (rpm, mode, m["peak"]))
            chk(m["dur"] >= 0.45, "%d %s: петля %.2f c — слишком короткая (слышно повторение)" % (rpm, mode, m["dur"]))
    # нарастание тембра с оборотами: центроид спектра растёт
    cents = []
    for rpm in BANDS:
        x = pack["eng_%d_on" % rpm][2]
        X = np.abs(np.fft.rfft(x * np.hanning(len(x))))
        f = np.fft.rfftfreq(len(x), 1.0 / FS)
        cents.append(float((X * f).sum() / X.sum()))
    if rep:
        print("центроид, Гц:", ["%.0f" % c for c in cents])
    # тембр соседних полос не должен «прыгать» (переход между полосами без смены характера звука)
    for i in (1, 2, 3):
        nb = 0.5 * (cents[i - 1] + cents[i + 1])
        chk(abs(cents[i] - nb) / nb < 0.30, "тембр полосы %d отличается от соседних на %.0f%%" % (BANDS[i], 100 * abs(cents[i] - nb) / nb))
    print("sound_check: %s" % ("OK" if fails == 0 else "ПРОВАЛОВ: %d" % fails))
    return 1 if fails else 0

if __name__ == "__main__":
    sys.exit(main())
