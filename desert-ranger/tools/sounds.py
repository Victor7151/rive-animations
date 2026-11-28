"""Synthesize the game's sound effects and music loop as WAV files.

Everything here is generated procedurally with numpy (no samples), mono,
16-bit, 22050 Hz, into audio/.

usage: python tools/sounds.py
"""
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio")
SR = 22050
rng = np.random.default_rng(7)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def env(n, attack=0.005, release=None, curve=3.0):
    """Fast attack, exponential-ish decay over the whole length."""
    x = np.linspace(0, 1, n)
    e = (1 - x) ** curve
    a = max(1, int(SR * attack))
    e[:a] *= np.linspace(0, 1, a)
    return e


def lowpass(x, cutoff):
    # one-pole low-pass
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.zeros_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def sweep(f0, f1, sec, shape="sine"):
    tt = t(sec)
    f = f0 * (f1 / f0) ** (tt / sec)
    ph = 2 * np.pi * np.cumsum(f) / SR
    if shape == "square":
        return np.sign(np.sin(ph))
    if shape == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1) - 1
    return np.sin(ph)


def tone(freq, sec, shape="sine"):
    return sweep(freq, freq, sec, shape)


def noise(sec):
    return rng.uniform(-1, 1, int(SR * sec))


def save(name, x, gain=0.8):
    x = np.asarray(x, np.float64)
    peak = np.max(np.abs(x)) or 1.0
    x = np.clip(x / peak * gain, -1, 1)
    # 3 ms fades so nothing clicks
    f = min(len(x) // 4, int(SR * 0.003))
    x[:f] *= np.linspace(0, 1, f)
    x[-f:] *= np.linspace(1, 0, f)
    data = (x * 32767).astype("<i2").tobytes()
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)
    return len(x) / SR


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    made = {}
    # rifle: a bright zap with a noise crack
    s = 0.1
    made["shot"] = save("shot", mix(sweep(1400, 320, s, "square") * env(int(SR * s), curve=4) * 0.5,
                                    lowpass(noise(0.05), 5000) * env(int(SR * 0.05), curve=2)), 0.55)
    # lance: a longer, higher, ringing beam
    s = 0.2
    made["lance"] = save("lance", mix(sweep(2200, 900, s) * env(int(SR * s), curve=2),
                                      sweep(1100, 450, s, "saw") * env(int(SR * s), curve=3) * 0.4), 0.55)
    # enemy hit: a short metallic tick
    s = 0.06
    made["hit"] = save("hit", mix(tone(1800, s, "square") * env(int(SR * s), curve=6) * 0.4,
                                  lowpass(noise(s), 3000) * env(int(SR * s), curve=5)), 0.5)
    # enemy down: a sandy burst with a low thump
    s = 0.45
    made["explode"] = save("explode", mix(lowpass(noise(s), 900) * env(int(SR * s), curve=2.5),
                                          sweep(140, 45, s) * env(int(SR * s), curve=3) * 0.9), 0.8)
    # hero hurt: a falling buzz
    s = 0.3
    made["hurt"] = save("hurt", sweep(420, 120, s, "saw") * env(int(SR * s), curve=1.5) * 0.7, 0.6)
    # coin: two quick bell notes
    a = tone(988, 0.06) * env(int(SR * 0.06), curve=2)
    b = tone(1319, 0.16) * env(int(SR * 0.16), curve=2.5)
    made["coin"] = save("coin", np.concatenate([a, b]), 0.4)
    # pickup: a rising arpeggio
    notes = [523, 659, 784, 1047]
    made["pickup"] = save("pickup", np.concatenate([tone(f, 0.07, "square") * env(int(SR * 0.07), curve=1.5) * 0.5 for f in notes]), 0.45)
    # jump: a short upward chirp
    s = 0.12
    made["jump"] = save("jump", sweep(260, 620, s, "square") * env(int(SR * s), curve=2) * 0.4, 0.35)
    # checkpoint: a warm two-note chime
    made["checkpoint"] = save("checkpoint", mix(tone(659, 0.5) * env(int(SR * 0.5), curve=2),
                                                np.concatenate([np.zeros(int(SR * 0.12)), tone(988, 0.5) * env(int(SR * 0.5), curve=2)])), 0.45)
    # the queen: a low growl, and a heavier hit
    s = 1.1
    growl = sweep(95, 60, s, "saw") * (0.6 + 0.4 * np.sin(2 * np.pi * 23 * t(s)))
    made["roar"] = save("roar", mix(growl * env(int(SR * s), attack=0.08, curve=1.2),
                                    lowpass(noise(s), 600) * env(int(SR * s), attack=0.05, curve=1.5) * 0.8), 0.85)
    s = 0.12
    made["boss_hit"] = save("boss_hit", mix(sweep(220, 90, s) * env(int(SR * s), curve=4),
                                            lowpass(noise(s), 2000) * env(int(SR * s), curve=4) * 0.6), 0.55)
    # win and lose stings
    fan = [(523, 0.14), (659, 0.14), (784, 0.14), (1047, 0.5)]
    made["victory"] = save("victory", np.concatenate([mix(tone(f, d, "square") * 0.35, tone(f / 2, d)) * env(int(SR * d), curve=1.2) for f, d in fan]), 0.55)
    lose = [(392, 0.2), (349, 0.2), (311, 0.6)]
    made["defeat"] = save("defeat", np.concatenate([tone(f, d, "saw") * env(int(SR * d), curve=1.3) * 0.5 for f, d in lose]), 0.5)

    # ---- music: a 16-bar desert loop in D (phrygian dominant), 112 bpm ----
    bpm = 112
    beat = 60 / bpm
    bars = 8
    total = bars * 4 * beat
    n = int(SR * total)
    music = np.zeros(n)
    D = 146.83
    scale = [0, 1, 4, 5, 7, 8, 10, 12]     # D Eb F# G A Bb C D
    # drone
    tt = np.arange(n) / SR
    music += 0.16 * np.sin(2 * np.pi * D / 2 * tt) + 0.07 * np.sin(2 * np.pi * D * 1.5 / 2 * tt)
    # plucked melody (eighth notes, a fixed hand-written phrase)
    phrase = [0, 1, 2, 1, 0, 4, 3, 2, 1, 2, 3, 4, 5, 4, 3, 1,
              0, 1, 2, 4, 5, 6, 5, 4, 3, 2, 1, 2, 1, 0, -1, 0,
              4, 5, 6, 7, 6, 5, 4, 3, 2, 3, 4, 3, 2, 1, 2, 1,
              0, 2, 4, 5, 4, 2, 1, 2, 3, 2, 1, 0, 1, 0, -1, 0]
    step = beat / 2
    for i, deg in enumerate(phrase):
        if deg < 0:
            continue
        f = D * 2 ** (scale[deg] / 12) * 2
        start = int(SR * i * step)
        d = int(SR * step * 1.6)
        seg = np.arange(d) / SR
        pl = (np.sin(2 * np.pi * f * seg) + 0.35 * np.sin(2 * np.pi * 2 * f * seg)) * np.exp(-seg * 7)
        end = min(n, start + d)
        music[start:end] += 0.22 * pl[:end - start]
    # percussion: a low drum on 1 and 3, a frame-drum slap on 2 and 4
    for b in range(bars * 4):
        start = int(SR * b * beat)
        if b % 2 == 0:
            d = int(SR * 0.25)
            seg = np.arange(d) / SR
            hit = np.sin(2 * np.pi * (90 * np.exp(-seg * 12) + 45) * seg) * np.exp(-seg * 14)
            music[start:start + d] += 0.5 * hit[:max(0, min(d, n - start))]
        else:
            d = int(SR * 0.12)
            hit = lowpass(noise(0.12), 2500) * env(d, curve=4)
            music[start:start + d] += 0.22 * hit[:max(0, min(d, n - start))]
        # off-beat shaker
        st = int(SR * (b + 0.5) * beat)
        d = int(SR * 0.05)
        if st + d < n:
            music[st:st + d] += 0.08 * noise(0.05) * env(d, curve=3)
    made["music"] = save("music", music, 0.6)

    for k, v in made.items():
        print(f"{k:<10} {v:5.2f}s  {os.path.getsize(os.path.join(OUT, k + '.wav')) // 1024} KB")


if __name__ == "__main__":
    main()
