#!/usr/bin/env python3
"""Двигатель КамАЗ из ЗАПИСЕЙ пользователя (assets/audio/kamaz_idle.ogg, kamaz_load.ogg), а не из синтеза.
Обе записи сняты на ~600 об/мин (частота зажигания V8: rpm/60*4 = 40 Гц; 4,4 с = 176 вспышек, 8,4 с = 336).
Простое растягивание питчем (как было раньше) превращало 600 об/мин в «мультяшные» 2000+ — звук не походил на КамАЗ.
Здесь — питч-синхронный наложением окон (PSOLA): из записи вырезаются «зёрна» вокруг каждой вспышки (настоящий тембр,
резонансы блока и выхлопа, неровность цилиндров), и укладываются с шагом нужных оборотов. Зёрна идут по кругу в том же порядке,
что и в записи, поэтому характерная «неровность» сохраняется, а петля бесшовна (целое число вспышек записи).
"""
import subprocess, os
import numpy as np
from scipy.signal import resample_poly, butter, sosfiltfilt

F0 = 40.0          # частота зажигания в записях, Гц (600 об/мин)


def load_ogg(path, fs_out):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", "32000", "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype="<f4").astype(np.float64)
    from math import gcd
    g = gcd(fs_out, 32000)
    return resample_poly(x, fs_out // g, 32000 // g)


class Source:
    def __init__(self, x, fs):
        self.fs = fs
        n_per = int(round(len(x) / fs * F0))          # число вспышек в записи
        # подгоняем длину под целое число периодов: бесшовный круг
        self.x = x - np.mean(x)
        self.G = n_per
        self.p0 = len(self.x) / n_per                   # период вспышки в отсчётах (дробный)
        sos = butter(2, [25, 400], btype="band", fs=fs, output="sos")
        env = np.abs(sosfiltfilt(sos, self.x))
        sm = int(self.p0 * 0.25)
        env = np.convolve(env, np.ones(sm) / sm, mode="same")
        marks = []
        for n in range(n_per):
            g = (n + 0.5) * self.p0
            lo, hi = int(g - self.p0 * 0.3), int(g + self.p0 * 0.3)
            idx = np.arange(lo, hi) % len(self.x)
            marks.append(float(int(idx[np.argmax(env[idx])])))
        self.marks = np.array(marks)

    def grain(self, n, L):
        c = int(self.marks[n % self.G])
        h = L // 2
        idx = (np.arange(c - h, c - h + L)) % len(self.x)
        return self.x[idx] * np.hanning(L)


def render(src, rpm):
    """Один бесшовный круг: len = G вспышек на заданных оборотах."""
    f1 = rpm / 60.0 * 4.0
    p1 = src.fs / f1
    Lout = int(round(src.G * p1))
    out = np.zeros(Lout)
    # окно: не короче двух периодов записи на малых оборотах, на высоких — укорочено, чтобы хвосты не склеивались в гул
    L = int(max(1.6 * p1, 1.1 * src.p0))
    L += L % 2
    for n in range(src.G):
        c = n * p1
        g = src.grain(n, L)
        start = int(round(c)) - L // 2
        idx = (np.arange(start, start + L)) % Lout
        np.add.at(out, idx, g)
    # поправка на плотность наложения (сумма окон Хэннинга ≈ L/(2·p1)); потом общая нормировка в генераторе
    out *= (2.0 * p1) / L
    return out - np.mean(out)
