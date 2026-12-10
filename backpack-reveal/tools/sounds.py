"""Synthesize the backpack's sounds as WAV files in audio/.

Procedural (numpy, no samples), mono, 16-bit, 22050 Hz:
  tick_a, tick_b  zipper teeth passing the slider (two, alternated)
  pop             a piece of gear springing out
  snap            the slider hitting a stop
  open            a short bright chime when the pack is fully open
  zip_loop        three seconds of zipper rasp; the script loops it and sets
                  its volume from how fast the pull is moving
  whoosh          a piece of gear flying out of the pack
  flick           a hover card opening, like a page turned
  thud            a piece of gear dropping back inside
  closed          the slider seating home when the pack is zipped shut
  silence         a tenth of a second of nothing: the state machine plays it
                  on the first frame so the audio device is already running
                  when the script plays its first sound

usage: python tools/sounds.py
"""
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio")
SR = 22050
rng = np.random.default_rng(11)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def decay(n, curve=4.0, attack=0.002):
    x = np.linspace(0, 1, n)
    e = (1 - x) ** curve
    a = max(1, int(SR * attack))
    e[:a] *= np.linspace(0, 1, a)
    return e


def highpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.zeros_like(x)
    lp = 0.0
    for i, v in enumerate(x):
        lp = (1 - a) * v + a * lp
        y[i] = v - lp
    return y


def save(name, x, gain=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * gain
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def tick(freq, seed):
    r = np.random.default_rng(seed)
    tt = t(0.035)
    noise = highpass(r.standard_normal(len(tt)), 2500)
    ring = np.sin(2 * np.pi * freq * tt)
    return (noise * 0.7 + ring * 0.5) * decay(len(tt), 6)


def pop():
    tt = t(0.22)
    f = 260 + 520 * (tt / tt[-1]) ** 0.6           # rising "boing"
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) * decay(len(tt), 2.5, 0.004)
    puff = highpass(rng.standard_normal(len(tt)), 1200) * decay(len(tt), 9) * 0.25
    return body + puff


def snap():
    tt = t(0.09)
    click = highpass(rng.standard_normal(len(tt)), 3000) * decay(len(tt), 10)
    clank = (np.sin(2 * np.pi * 1850 * tt) + 0.6 * np.sin(2 * np.pi * 2740 * tt)) * decay(len(tt), 5)
    return click + clank * 0.6


def band(x, lo, hi):
    """Band-pass by masking the spectrum, with soft shoulders."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    m = np.clip((f - lo * 0.7) / (lo * 0.3 + 1), 0, 1) * np.clip((hi * 1.3 - f) / (hi * 0.3), 0, 1)
    return np.fft.irfft(np.fft.rfft(x) * m, len(x))


def zip_loop():
    """Teeth riding through the slider: a dense, jittered train of tiny
    clicks in a band of cloth noise, with a slow wobble so a loop of it
    never sounds like a machine."""
    n = int(SR * 3.0)
    out = np.zeros(n)
    r = np.random.default_rng(5)
    pos = 0.0
    while pos < n - 400:
        period = SR / (170 + 40 * np.sin(pos / SR * 7.3) + r.normal(0, 18))
        k = int(pos)
        ln = int(SR * 0.006)
        click = r.standard_normal(ln) * decay(ln, 5, 0.0004) * (0.6 + 0.4 * r.random())
        out[k:k + ln] += click
        pos += max(60, period)
    out = band(out, 1800, 7500)
    rasp = band(r.standard_normal(n), 900, 5000) * 0.35
    wob = 0.8 + 0.2 * np.sin(np.arange(n) / SR * 2 * np.pi * 1.7)
    x = (out + rasp) * wob
    fade = int(SR * 0.01)
    x[:fade] *= np.linspace(0, 1, fade)
    x[-fade:] *= np.linspace(1, 0, fade)
    return x


def whoosh():
    tt = t(0.42)
    x = rng.standard_normal(len(tt))
    env = np.sin(np.pi * (tt / tt[-1]) ** 0.55) ** 2
    lo = band(x, 300, 1400) * env
    hi = band(x, 1400, 5000) * env * np.clip((tt / tt[-1]) * 1.6, 0, 1) * 0.5
    return lo + hi


def flick():
    tt = t(0.12)
    x = band(rng.standard_normal(len(tt)), 2000, 9000) * decay(len(tt), 7, 0.004)
    tap = np.sin(2 * np.pi * 420 * tt) * decay(len(tt), 14) * 0.4
    return x + tap


def thud():
    tt = t(0.3)
    f = 150 * np.exp(-tt * 9) + 55
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * decay(len(tt), 4, 0.003)
    cloth = band(rng.standard_normal(len(tt)), 200, 1600) * decay(len(tt), 8) * 0.5
    return body + cloth


def closed():
    a = snap()
    tt = t(0.32)
    body = np.sin(2 * np.pi * 120 * tt) * decay(len(tt), 5, 0.002) * 0.8
    second = np.zeros(len(tt))
    k = int(SR * 0.06)
    second[k:k + len(a)] += a[: len(tt) - k] * 0.55
    head = np.zeros(len(tt))
    head[: len(a)] += a
    return head + second + body


def chime():
    tt = t(0.9)
    out = np.zeros(len(tt))
    for i, f in enumerate((784.0, 988.0, 1175.0, 1568.0)):     # G5 B5 D6 G6
        start = int(SR * 0.07 * i)
        seg = tt[: len(tt) - start]
        tone = np.sin(2 * np.pi * f * seg) + 0.3 * np.sin(2 * np.pi * f * 2 * seg)
        out[start:] += tone * decay(len(seg), 3.0, 0.003) * (1 - 0.12 * i)
    return out


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    save("tick_a", tick(3200, 1), 0.55)
    save("tick_b", tick(2900, 2), 0.55)
    save("pop", pop(), 0.7)
    save("snap", snap(), 0.7)
    save("open", chime(), 0.5)
    save("zip_loop", zip_loop(), 0.6)
    save("whoosh", whoosh(), 0.6)
    save("flick", flick(), 0.5)
    save("thud", thud(), 0.7)
    save("closed", closed(), 0.75)
    save("silence", np.zeros(int(SR * 0.1)), 0.0)
    print("wrote", sorted(os.listdir(OUT)))
