#!/usr/bin/env python3
"""Проверка ассета kamaz.ksnd: клиппинг, стык петель, частота зажигания двигателя, спектр.
Запуск: python3 -I tools/kamaz_sound_check.py assets/audio/kamaz.ksnd"""
import sys, struct
import numpy as np

def load(path):
    d = open(path, "rb").read()
    assert d[:4] == b"KSND"
    n = struct.unpack_from("<H", d, 4)[0]
    o = 6
    out = {}
    for _ in range(n):
        ln = d[o]; o += 1
        name = d[o:o + ln].decode(); o += ln
        fs, cnt, loop = struct.unpack_from("<IIB", d, o); o += 9
        x = np.frombuffer(d, "<i2", cnt, o).astype(float) / 32768.0; o += cnt * 2
        out[name] = (fs, x, loop)
    return out

def main():
    snd = load(sys.argv[1])
    bad = 0
    print("%-12s %7s %6s %8s %8s %s" % ("имя", "длит,с", "пик", "rms,дБ", "стык", "петля"))
    for name, (fs, x, loop) in snd.items():
        pk = np.max(np.abs(x))
        rms = 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)
        # стык: скачок между последним и первым семплом против типичного шага соседних семплов
        seam = abs(x[0] - x[-1])
        typ = np.percentile(np.abs(np.diff(x)), 99)
        ok = (seam <= max(3.0 * typ, 0.02)) if loop else True
        ok = ok and pk < 0.97
        if not ok:
            bad += 1
        print("%-12s %7.2f %6.3f %8.1f %8.4f %s %s" % (name, len(x) / fs, pk, rms, seam, "петля" if loop else "разовый", "OK" if ok else "FAIL"))
    # частота зажигания: гребёнка гармоник f_fire·k должна доминировать
    for rpm in (700, 1000, 1400, 1950, 2550):
        for m in ("on", "off"):
            fs, x, _ = snd["eng_%d_%s" % (rpm, m)]
            X = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
            fr = np.fft.rfftfreq(len(x), 1 / fs)
            ff = rpm / 60.0 * 4
            band = (fr > 20) & (fr < 700)
            pk = fr[band][np.argmax(X[band])]
            # доля энергии 20–700 Гц, лежащая в ±3 % вокруг гармоник f_fire·k (k=1..14)
            near = np.zeros(len(fr), bool)
            for k in range(1, 15):
                near |= np.abs(fr - ff * k) < 0.03 * ff * k
            share = X[band & near].sum() / X[band].sum()
            # энергия на основной частоте зажигания (±5 %) относительно среднего уровня соседней полосы
            e1 = X[np.abs(fr - ff) < 0.05 * ff].max()
            # реальная частота петли: число рабочих циклов
            print("eng %4d %-3s f_fire=%6.1f Гц, пик спектра(20–700)=%6.1f Гц, доля в гармониках=%.2f, пик на f_fire/медиана 20-700 = %.0f дБ"
                  % (rpm, m, ff, pk, share, 10 * np.log10(e1 / np.median(X[band]))))
    # общая оценка баланса: спектральные центроиды
    for rpm in (700, 1400, 2550):
        fs, x, _ = snd["eng_%d_on" % rpm]
        X = np.abs(np.fft.rfft(x)); fr = np.fft.rfftfreq(len(x), 1 / fs)
        print("eng %d on: центроид %.0f Гц; энергия <100 Гц %.0f%%, 100–500 %.0f%%, 500–3000 %.0f%%, >3000 %.0f%%" % (
            rpm, (X * fr).sum() / X.sum(), *[100 * (X[(fr >= a) & (fr < b)] ** 2).sum() / (X ** 2).sum() for a, b in ((0, 100), (100, 500), (500, 3000), (3000, 11025))]))
    print("ПРОБЛЕМ: %d" % bad)
    sys.exit(1 if bad else 0)

main()
