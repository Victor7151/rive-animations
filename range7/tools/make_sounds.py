"""Range 7: synthesise the sound effects (no samples, all original).

Run:  python tools/make_sounds.py
Writes sfx/*.wav (mono, 16-bit, 22.05 kHz):
  shot       rifle report: a hard crack, a body thump and the room's tail
  shot_supp  suppressed: a thudded pop with a little mechanical clack
  steel      a struck steel plate ringing out
  paper      a round through paper and the wood behind it
  popup      a pneumatic target arm swinging up
  dry        the click of an empty chamber
  reload     magazine out, magazine in, bolt forward
  beep       the range timer's start tone
  buzzer     time up / a hit on a no-shoot target
  done       a short positive chime for a finished drill
  hum        a quiet looping room tone (fluorescent hum and air)
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'sfx')
rnd = random.Random(7)


def n(sec):
    return int(sec * RATE)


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


def lowpass(x, cutoff):
    a = 1 - math.exp(-math.tau * cutoff / RATE)
    y, out = 0.0, []
    for v in x:
        y += a * (v - y)
        out.append(y)
    return out


def highpass(x, cutoff):
    lp = lowpass(x, cutoff)
    return [a - b for a, b in zip(x, lp)]


def noise(sec):
    return [rnd.uniform(-1, 1) for _ in range(n(sec))]


def mix(length, *tracks):
    out = [0.0] * n(length)
    for offset, gain, t in tracks:
        o = n(offset)
        for i, v in enumerate(t):
            if o + i < len(out):
                out[o + i] += v * gain
    return out


def decay(x, tau, attack=0.0008):
    return [v * min(1, (i / RATE) / attack) * math.exp(-(i / RATE) / tau) for i, v in enumerate(x)]


def tone(freq, sec, tau, partials=((1, 1),), sweep=0.0):
    out = []
    ph = [0.0] * len(partials)
    for i in range(n(sec)):
        t = i / RATE
        f = freq * (1 + sweep * math.exp(-t * 30))
        v = 0.0
        for k, (m, a) in enumerate(partials):
            ph[k] += math.tau * f * m / RATE
            v += a * math.sin(ph[k]) * math.exp(-t / (tau / m ** 0.4))
        out.append(v * min(1, t / 0.002))
    return out


def room(x, tail=0.6, mixv=0.35):
    """A cheap concrete-room reverb: a few feedback delays."""
    out = list(x) + [0.0] * n(tail)
    for delay_ms, g in ((37, 0.5), (53, 0.42), (71, 0.36), (97, 0.3), (131, 0.24)):
        d = n(delay_ms / 1000)
        buf = [0.0] * len(out)
        for i in range(len(out)):
            fb = buf[i - d] if i >= d else 0.0
            buf[i] = (x[i] if i < len(x) else 0.0) + fb * g
        for i in range(len(out)):
            out[i] += buf[i] * mixv * 0.25
    return lowpass(out, 5000)


# Rifle report.
crack = decay(highpass(noise(0.05), 1800), 0.006)
body = decay(lowpass(noise(0.25), 500), 0.05, attack=0.001)
thump = tone(70, 0.25, 0.06, sweep=1.5)
write('shot', room(mix(0.35, (0, 1.0, crack), (0, 1.3, body), (0, 0.9, thump)), tail=0.7))

# Suppressed.
pop = decay(lowpass(noise(0.12), 900), 0.025, attack=0.002)
clack = decay(highpass(noise(0.02), 3000), 0.004)
write('shot_supp', room(mix(0.2, (0, 1.0, pop), (0, 0.5, tone(110, 0.12, 0.03)), (0.015, 0.35, clack)), tail=0.3, mixv=0.2), gain=0.6)

# Steel plate: inharmonic ring.
ring = tone(820, 1.4, 0.45, partials=((1, 1), (2.32, 0.6), (3.87, 0.35), (5.41, 0.2), (7.1, 0.1)))
hit = decay(highpass(noise(0.02), 2500), 0.003)
write('steel', mix(1.4, (0, 1.0, ring), (0, 0.6, hit)), gain=0.75)

# Paper and wood.
tear = decay(highpass(noise(0.04), 2200), 0.008)
knock = tone(240, 0.12, 0.03, partials=((1, 1), (2.7, 0.4)))
write('paper', mix(0.15, (0, 0.8, tear), (0.002, 1.0, knock)), gain=0.6)

# Pop-up arm: a pneumatic hiss into a clunk.
hiss = [v * math.sin(math.pi * min(1, i / n(0.18))) for i, v in enumerate(lowpass(highpass(noise(0.18), 1500), 6000))]
clunk = tone(150, 0.15, 0.04, partials=((1, 1), (2.1, 0.5), (3.3, 0.2)))
write('popup', mix(0.35, (0, 0.35, hiss), (0.17, 1.0, clunk)), gain=0.55)

# Dry fire.
write('dry', mix(0.1, (0, 1.0, decay(highpass(noise(0.02), 2500), 0.004)), (0, 0.6, tone(1800, 0.04, 0.01))), gain=0.5)

# Reload: mag out (slide + clack), mag in (thunk), bolt (two snaps).
slide = [v * math.sin(math.pi * min(1, i / n(0.12))) for i, v in enumerate(highpass(noise(0.12), 2500))]
magclack = mix(0.1, (0, 1.0, decay(highpass(noise(0.03), 1500), 0.008)), (0, 0.8, tone(420, 0.08, 0.02, partials=((1, 1), (2.6, 0.5)))))
thunk = mix(0.12, (0, 1.0, tone(180, 0.12, 0.03, partials=((1, 1), (2.2, 0.6)))), (0, 0.7, decay(lowpass(noise(0.05), 1500), 0.01)))
snap = mix(0.06, (0, 1.0, decay(highpass(noise(0.02), 3000), 0.003)), (0, 0.6, tone(900, 0.05, 0.012)))
write('reload', room(mix(1.7, (0.0, 0.25, slide), (0.12, 0.9, magclack), (0.85, 1.0, thunk), (1.3, 0.9, snap), (1.42, 1.0, snap)), tail=0.3, mixv=0.15), gain=0.7)

# Timer beep.
write('beep', mix(0.25, (0, 1.0, [v * (1 if i < n(0.2) else 0) for i, v in enumerate(tone(1400, 0.25, 10))])), gain=0.45)

# Buzzer: a harsh square-ish tone.
buzz = []
for i in range(n(0.45)):
    t = i / RATE
    s = 1 if math.sin(math.tau * 160 * t) > 0 else -1
    buzz.append(s * min(1, t / 0.01) * min(1, (0.45 - t) / 0.05))
write('buzzer', lowpass(buzz, 2500), gain=0.4)

# Drill done: three rising notes.
done = mix(0.9, *[(k * 0.11, 1.0, tone(f, 0.6, 0.25, partials=((1, 1), (2, 0.3), (3, 0.1)))) for k, f in enumerate((523.25, 659.25, 783.99))])
write('done', done, gain=0.5)

# Room tone: 4 s seamless loop of mains hum and soft air.
L = n(4.0)
air = lowpass(noise(4.0), 400)
hum = []
for i in range(L):
    t = i / RATE
    hum.append(0.5 * math.sin(math.tau * 100 * t) + 0.25 * math.sin(math.tau * 200 * t) + 0.12 * math.sin(math.tau * 300 * t))
fade = n(0.5)
loop = [h * 0.25 + a * 1.4 for h, a in zip(hum, air)]
# Crossfade the end into the start so it loops without a click.
for i in range(fade):
    w = i / fade
    loop[i] = loop[i] * w + loop[L - fade + i] * (1 - w)
write('hum', loop[: L - fade], gain=0.25)
