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

# send / receive: Farouq's chat tones (owner, 21-12) — round, low and soft, like a gentle owl call.
def hoot(notes, dur, decay):  # notes: (start s, from Hz, to Hz, loudness)
    n = int(SR * dur)
    out = [0.0] * n
    for st, f0, f1, amp in notes:
        ph = 0.0
        for i in range(int(SR * st), n):
            t = i / SR - st
            f = f1 + (f0 - f1) * math.exp(-t * 14)
            ph += 2 * math.pi * f / SR
            e = (1 - math.exp(-t / 0.018)) * math.exp(-t / decay)
            out[i] += amp * e * (math.sin(ph) + 0.16 * math.sin(2 * ph) + 0.03 * math.sin(3 * ph))
    return lowpass(out, 0.35)

def send():
    return hoot([(0, 392, 523.25, 1.0)], 0.32, 0.075)

def receive():
    return hoot([(0, 466, 440, 0.8), (0.17, 600, 587.33, 1.0)], 0.85, 0.17)

write('send', send(), 0.5)
write('receive', receive(), 0.55)
write('day', day(), 0.7)
write('night', night(), 0.7)
write('whoosh', whoosh(), 0.6)
write('pop', pop(), 0.7)
print('ok')
