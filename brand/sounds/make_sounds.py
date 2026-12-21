# Synthesizes SHUELA's motion tones (pure Python, no deps): mono 16-bit 22.05 kHz WAVs.
# Run: python3 brand/sounds/make_sounds.py packages/shuela_ui/assets/sounds
import math, random, struct, sys, wave

SR = 22050
OUT = sys.argv[1] if len(sys.argv) > 1 else '.'
rnd = random.Random(7)

def env(t, a, d):  # attack / exponential decay
    return (t / a if t < a else math.exp(-(t - a) / d))

def write(name, samples, gain=0.8):
    peak = max(1e-9, max(abs(x) for x in samples))
    k = gain / peak
    fade = int(SR * 0.01)
    data = bytearray()
    for i, x in enumerate(samples):
        if i > len(samples) - fade: x *= (len(samples) - i) / fade
        data += struct.pack('<h', int(max(-1, min(1, x * k)) * 32767))
    with wave.open(f'{OUT}/{name}.wav', 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(bytes(data))

def lowpass(xs, a):
    y, out = 0.0, []
    for x in xs: y += a * (x - y); out.append(y)
    return out

def chime(freqs, dur, decay, spread=0.0):
    n = int(SR * dur)
    out = [0.0] * n
    for j, f in enumerate(freqs):
        st = int(SR * spread * j)
        for i in range(st, n):
            t = (i - st) / SR
            e = env(t, 0.006, decay)
            out[i] += e * (math.sin(2 * math.pi * f * t) + 0.25 * math.sin(2 * math.pi * 2 * f * t) + 0.08 * math.sin(2 * math.pi * 3.01 * f * t)) / len(freqs)
    return out

# ignite: a soft air rush that swells into a warm thump and an ember shimmer.
def ignite():
    n = int(SR * 1.1)
    noise = lowpass([rnd.uniform(-1, 1) for _ in range(n)], 0.12)
    out = []
    for i in range(n):
        t = i / SR
        rush = noise[i] * (min(1, t / 0.08) * math.exp(-t / 0.18)) * 0.9
        thump = math.sin(2 * math.pi * (95 - 40 * t) * t) * env(t, 0.004, 0.16) * 0.9
        shimmer = sum(math.sin(2 * math.pi * f * t) for f in (1318.5, 1975.5, 2637.0)) / 3 * env(max(0, t - 0.05), 0.02, 0.35) * 0.22 * (t > 0.05)
        out.append(rush + thump + shimmer)
    return out

# day: bright ascending three-note chime; night: soft descending with a low pad.
def day():
    return chime([659.25, 880.0, 1174.66], 0.9, 0.28, spread=0.07)

def night():
    c = chime([987.77, 739.99, 587.33], 1.0, 0.36, spread=0.09)
    for i in range(len(c)):
        t = i / SR
        c[i] += 0.25 * math.sin(2 * math.pi * 146.83 * t) * env(t, 0.12, 0.5)
    return c

# whoosh: band-passed noise sweeping up then fading (globe spin).
def whoosh():
    n = int(SR * 0.75)
    out, y1, y2 = [], 0.0, 0.0
    for i in range(n):
        t = i / SR
        x = rnd.uniform(-1, 1)
        a = 0.04 + 0.25 * math.sin(math.pi * min(1, t / 0.75))
        y1 += a * (x - y1); y2 += a * (y1 - y2)
        out.append((y1 - y2) * math.sin(math.pi * min(1, t / 0.75)) ** 1.5)
    return out

# pop: quick bubbly pitch drop + tiny sparkle (flag appears).
def pop():
    n = int(SR * 0.35)
    out = []
    for i in range(n):
        t = i / SR
        f = 900 * math.exp(-t * 18) + 380
        out.append(math.sin(2 * math.pi * f * t) * env(t, 0.003, 0.06) + 0.25 * math.sin(2 * math.pi * 2093 * t) * env(t, 0.01, 0.08))
    return out

write('ignite', ignite(), 0.75)
write('day', day(), 0.7)
write('night', night(), 0.7)
write('whoosh', whoosh(), 0.6)
write('pop', pop(), 0.7)
print('ok')
