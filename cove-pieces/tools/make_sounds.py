"""Cove Pieces: synthesise the sound effects (no samples, all original).

Run:  python tools/make_sounds.py
Writes sfx/*.wav (mono, 16-bit, 22.05 kHz). Soft, rounded sounds that fit a
cosy seaside puzzle: bubbly pops for pick-up, a wooden tap for a drop, a bell
for a piece clicking home, a little arpeggio for a finished picture, and a
looping ocean bed.
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'sfx')
rnd = random.Random(11)


def write(name, samples, gain=0.9):
    peak = max(1e-9, max(abs(s) for s in samples))
    k = gain / peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, s * k)) * 32000)) for s in samples))
    print('wrote', name, f'{len(samples) / RATE:.2f}s')


def n(sec):
    return int(sec * RATE)


def env(i, total, attack=0.004, decay=None):
    t = i / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    if decay is None:
        return a * (1 - i / total)
    return a * math.exp(-t / decay)


def bell(freq, sec, decay, partials=((1, 1), (2.0, 0.35), (3.01, 0.18), (4.2, 0.08))):
    out = []
    for i in range(n(sec)):
        t = i / RATE
        v = sum(a * math.sin(math.tau * freq * m * t) * math.exp(-t / (decay / m ** 0.5)) for m, a in partials)
        out.append(v * min(1, t / 0.003))
    return out


def mix(*tracks):
    length = max(len(t) for _, t in tracks)
    out = [0.0] * length
    for offset, t in tracks:
        o = n(offset)
        for i, v in enumerate(t):
            if o + i < length + n(offset):
                if o + i >= len(out):
                    out.extend([0.0] * (o + i - len(out) + 1))
                out[o + i] += v
    return out


def sweep(f0, f1, sec, decay, shape=math.sin):
    out = []
    phase = 0.0
    total = n(sec)
    for i in range(total):
        f = f0 + (f1 - f0) * (i / total)
        phase += math.tau * f / RATE
        out.append(shape(phase) * env(i, total, 0.003, decay))
    return out


def noise_burst(sec, decay, lp=0.15):
    out, y = [], 0.0
    for i in range(n(sec)):
        y += lp * (rnd.uniform(-1, 1) - y)
        out.append(y * math.exp(-(i / RATE) / decay))
    return out


# Button tap: a short soft pop.
write('tap', sweep(900, 620, 0.07, 0.018), 0.7)

# Pick up: a bubbly upward blip.
write('pick', sweep(320, 620, 0.11, 0.05), 0.65)

# Drop: a little wooden tap (low tone + filtered click).
write('drop', mix((0, sweep(210, 150, 0.14, 0.035)), (0, noise_burst(0.05, 0.008, 0.35))), 0.75)

# Wrong spot / locked: a soft low bonk.
write('wrong', sweep(170, 120, 0.22, 0.07, lambda p: math.sin(p) + 0.3 * math.sin(2 * p)), 0.7)

# Piece home: two bell notes, E6 then B6.
write('snap', mix((0, bell(1318.5, 0.5, 0.16)), (0.07, bell(1975.5, 0.55, 0.18))), 0.6)

# Peek: an airy whoosh that swells and fades.
whoosh, y = [], 0.0
total = n(0.6)
for i in range(total):
    y += 0.08 * (rnd.uniform(-1, 1) - y)
    whoosh.append(y * math.sin(math.pi * i / total) ** 2)
write('peek', whoosh, 0.55)

# Picture complete: C major arpeggio up to a sparkle.
notes = [523.25, 659.25, 783.99, 1046.5, 1318.5]
win = mix(*[(k * 0.11, bell(f, 1.1 - k * 0.1, 0.35)) for k, f in enumerate(notes)])
write('win', win, 0.7)

# Out of time: a gentle descending three-note fall.
lose = mix((0, bell(659.25, 0.6, 0.25)), (0.18, bell(523.25, 0.6, 0.25)), (0.36, bell(392.0, 0.9, 0.35)))
write('lose', lose, 0.6)

# Last seconds: a quiet woodblock tick.
write('tick', mix((0, sweep(1400, 1300, 0.05, 0.01)), (0, noise_burst(0.03, 0.004, 0.5))), 0.45)

# Ocean bed: brown noise with slow swells, crossfaded so it loops cleanly.
LOOP = 8.0
extra = 1.0
raw, y, y2 = [], 0.0, 0.0
for i in range(n(LOOP + extra)):
    y += 0.02 * (rnd.uniform(-1, 1) - y)
    y2 += 0.3 * (y - y2)
    raw.append(y2)
loop = raw[:n(LOOP)]
fade = n(extra)
for i in range(fade):
    a = i / fade
    loop[i] = loop[i] * a + raw[n(LOOP) + i] * (1 - a)
for i in range(len(loop)):
    t = i / RATE
    swell = 0.55 + 0.45 * (0.5 - 0.5 * math.cos(math.tau * t / (LOOP / 2)))
    loop[i] *= swell
write('ocean', loop, 0.5)
