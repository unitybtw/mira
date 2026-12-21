# Yıldız filminin sesi: müzik, efektler ve dış ses tek dosyada karıştırılır (public/star/mix.wav).
# Bütün sesler numpy ile üretilir; kayıt ya da örnek kullanılmaz.
import json, numpy as np, soundfile as sf
SR = 48000
tl = json.load(open("src/star/timeline.json")); vo = json.load(open("src/star/vo.json"))
BEAT = tl["beat"] / tl["fps"]
N = int(SR * tl["beats"] * BEAT)
rng = np.random.default_rng(3)
S = tl["scenes"]
hz = lambda m: 440 * 2 ** ((m - 69) / 12)
tt = lambda sec: np.arange(int(sec * SR)) / SR

class Bus:
    def __init__(self): self.x = np.zeros((N, 2))
    def add(self, sig, beat, gain=1.0, pan=0.0):
        i = int(beat * BEAT * SR); j = min(N, i + len(sig))
        if i < 0 or j <= i: return
        s = sig[: j - i] * gain
        if s.ndim == 1: s = np.stack([s * np.sqrt(0.5 * (1 - pan)), s * np.sqrt(0.5 * (1 + pan))], 1) * 1.2
        self.x[i:j] += s

def band(x, lo=None, hi=None, order=4):
    n = len(x); f = np.fft.rfftfreq(n, 1 / SR); g = np.ones(len(f))
    if hi: g /= np.sqrt(1 + (f / hi) ** (2 * order))
    if lo: g *= np.sqrt(1 / (1 + (lo / np.maximum(f, 1e-3)) ** (2 * order)))
    return np.fft.irfft(np.fft.rfft(x, axis=0) * (g if x.ndim == 1 else g[:, None]), n, axis=0)

def saw(m, sec, det=0.0):
    t = tt(sec); return 2 * ((t * hz(m + det) + rng.random()) % 1) - 1

def env(sec, a, r, n=None):
    t = tt(sec); return np.clip(t / a, 0, 1) * np.clip((sec - t) / r, 0, 1)

def pad(notes, beats, hi, a=0.25, r=0.5):
    sec = beats * BEAT + r; L = R = 0
    for m in notes:
        for d in (-0.14, -0.06, 0.05, 0.13):
            L = L + saw(m, sec, d); R = R + saw(m, sec, -d * 1.07)
    x = np.stack([L, R], 1) / (len(notes) * 4)
    return band(x, 130, hi, 2) * env(sec, a, r)[:, None]

def pluck(m, sec=0.5, bright=1.0):
    t = tt(sec); o = 0
    for h in range(1, 9): o = o + np.sin(2 * np.pi * hz(m) * h * t) / h * np.exp(-t * (6 + 5 * h / bright))
    return o * np.clip(t / 0.002, 0, 1) * np.clip((sec - t) / 0.05, 0, 1)

def bell(m, sec=2.4):
    t = tt(sec); f = hz(m)
    return (np.sin(2 * np.pi * f * t + 1.6 * np.exp(-t * 5) * np.sin(2 * np.pi * f * 3.5 * t)) * np.exp(-t * 2.2) + 0.3 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 4)) * np.clip(t / 0.003, 0, 1)

def bassn(m, sec):
    x = saw(m, sec, 0.0) * 0.5 + np.sin(2 * np.pi * hz(m) * tt(sec)) * 1.0
    return band(x, None, 420, 2) * env(sec, 0.008, 0.06)

def kick(g=1.0, sec=0.42):
    t = tt(sec); f = 47 + 130 * np.exp(-t * 34)
    return (np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7.5) + band(rng.normal(0, 1, len(t)), 2500, None) * np.exp(-t * 260) * 0.25) * g

def clap():
    t = tt(0.32); n = band(rng.normal(0, 1, len(t)), 900, 7500, 2)
    e = sum(np.where(t >= d, np.exp(-(t - d) * 95), 0) for d in (0, 0.011, 0.022)) * 0.5 + np.exp(-t * 17) * 0.55
    return n * e

def hat(d=60): t = tt(0.13); return band(rng.normal(0, 1, len(t)), 7500, None) * np.exp(-t * d)

def riser(beats, top=9000):
    sec = beats * BEAT; t = tt(sec); k = t / sec
    n = rng.normal(0, 1, (len(t), 2)); out = np.zeros_like(n)
    for i in range(6):  # yükselen bantlar arasında geçiş
        c = 300 * (top / 300) ** (i / 5); w = np.clip(1 - abs(k * 5 - i), 0, 1)
        out += band(n, c * 0.7, c * 1.5, 2) * w[:, None]
    tone = np.sin(2 * np.pi * np.cumsum(110 * 2 ** (k * 2.0)) / SR) * 0.25
    return (out + tone[:, None]) * (k ** 2.4)[:, None] * np.clip((sec - t) / 0.02, 0, 1)[:, None]

def impact(sec=3.2):
    t = tt(sec); f = 34 + 75 * np.exp(-t * 7)
    sub = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 1.9)
    n = np.stack([band(rng.normal(0, 1, len(t)), 200, 6000, 1) for _ in range(2)], 1) * np.exp(-t * 4.2)[:, None]
    return sub[:, None] * 1.0 + n * 0.55

def whoosh(sec=0.7, peak=0.55, c0=500, c1=5000):
    t = tt(sec); k = t / sec; n = rng.normal(0, 1, (len(t), 2))
    e = np.where(k < peak, (k / peak) ** 2, ((1 - k) / (1 - peak)) ** 1.6)
    lo, hi = band(n, c0 * 0.6, c0 * 2, 2), band(n, c1 * 0.5, c1 * 1.6, 2)
    p = np.sin(k * np.pi / 2)
    x = (lo * (1 - e)[:, None] + hi * e[:, None]) * e[:, None]
    return x * np.stack([np.sqrt(1 - p * 0.8), np.sqrt(0.2 + p * 0.8)], 1)

def tick(m=88, g=1.0):
    t = tt(0.05); return (np.sin(2 * np.pi * hz(m) * t) * np.exp(-t * 160) * 0.5 + band(rng.normal(0, 1, len(t)), 2500, 9000) * np.exp(-t * 300)) * g

def click(): x = np.zeros(int(0.12 * SR)); a = tick(80, 1.2); x[: len(a)] += a; x[int(0.055 * SR): int(0.055 * SR) + len(a)] += a * 0.55; return x

music, drums, bassb, wet, fx = Bus(), Bus(), Bus(), Bus(), Bus()
CH = {"D": [50, 57, 62, 66, 69], "A": [45, 57, 61, 64, 69], "Bm": [47, 57, 62, 66, 69], "G": [43, 55, 59, 62, 69], "Em": [40, 55, 59, 64, 67], "D/F#": [42, 57, 62, 64, 69]}

# --- Açılış: kalp atışı ve tek nota ---
for b in range(0, 12, 2):
    drums.add(kick(0.55), b); drums.add(kick(0.3), b + 0.36)
music.add(pad([50, 57, 62], 12, 700, 2.5, 0.3), 0, 0.5)
for b, m in [(1, 81), (4, 78), (7, 85), (8, 81), (9, 86), (10, 88)]: wet.add(bell(m), b, 0.09, rng.uniform(-0.5, 0.5))
fx.add(riser(4.5), 7.5, 0.42)

# --- Isim: patlama ---
fx.add(impact(), 12, 0.62)
prog = [(12, 4, "D"), (16, 4, "A"), (20, 4, "Bm"), (24, 4, "G"), (28, 4, "D"), (32, 4, "A"), (36, 4, "Bm"), (40, 4, "G"), (44, 4, "A"), (48, 4, "D"), (52, 4, "Bm"), (56, 4, "G"), (60, 4, "A"),
        (64, 4, "Em"), (68, 4, "G"), (72, 4, "D/F#"), (76, 4, "G"), (80, 3, "Bm"), (83, 3, "A"), (86, 3, "G"), (89, 3, "A")]
for b, n, c in prog:
    quiet = 64 <= b < 76
    hi = 900 if quiet else 1500 if b < 20 else 2300 if b < 76 else 1800 + (b - 76) * 170
    music.add(pad(CH[c][1:], n, hi, 0.5 if quiet else 0.04), b, 0.42 if quiet else 0.5)
    root = CH[c][0]
    if quiet: bassb.add(bassn(root, n * BEAT), b, 0.22)
    elif b >= 20:
        for q in np.arange(0, n, 0.5):
            if q % 1: bassb.add(bassn(root, 0.21), b + q, 0.42)
            else: bassb.add(bassn(root, 0.12), b + q, 0.2)
    else: bassb.add(bassn(root, n * BEAT), b, 0.32)
    arp = [CH[c][i] + 12 for i in (1, 2, 3, 4, 3, 2, 4, 3)]
    if b >= 12:
        for i, q in enumerate(np.arange(0, n, 0.5 if quiet else 0.25)):
            m = arp[i % 8] + (12 if (i // 8) % 2 and not quiet else 0)
            wet.add(pluck(m, 0.45, 1.2 if not quiet else 0.7), b + q, (0.05 if quiet else 0.062) * (1.25 if i % 4 == 0 else 0.85), 0.55 * np.sin(i * 1.3))

kicks = [b for b in range(20, 64)] + [80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90]
kicks = [k for k in kicks if k not in (47, 63)]
for b in kicks: drums.add(kick(0.62), b)
for b in range(20, 64):
    if b % 2: drums.add(clap(), b, 0.24)
    drums.add(hat(48), b + 0.5, 0.15, 0.15)
    for q in (0.25, 0.75): drums.add(hat(110), b + q, 0.055, -0.3)
for h in tl["hits"]:
    drums.add(clap(), h, 0.3); fx.add(impact(1.2), h, 0.28); fx.add(whoosh(0.5, 0.8), h - 0.8, 0.3)
for i, b in enumerate(np.arange(80, 92, 0.5)): drums.add(hat(60), b + 0.25, 0.1 + i * 0.002, 0.2)
for i, b in enumerate(np.arange(90, 92, 0.125)): drums.add(clap(), b, 0.05 + i * 0.011)

# Geçişler
for b, g in [(20, 0.42), (36, 0.4), (48, 0.4), (64, 0.34), (76, 0.38)]:
    fx.add(whoosh(1.0, 0.8, 300, 4500), b - 1.6, g); fx.add(impact(1.4), b, 0.24)
fx.add(riser(3), 77, 0.24); fx.add(riser(3.5), 88.5, 0.4)
# Alan geçişleri: her renge bir akor
for b, ns in zip(tl["switch"], ([74, 78, 81], [76, 81, 85], [78, 81, 86])):
    fx.add(click(), b - 0.02, 0.3)
    for i, m in enumerate(ns): wet.add(bell(m, 1.6), b + i * 0.04, 0.1, (i - 1) * 0.5)
    fx.add(whoosh(0.45, 0.3, 700, 3500), b, 0.2)
a, d = tl["drag"]
fx.add(click(), a, 0.26); fx.add(whoosh(1.4, 0.75, 400, 2200), a + 0.6, 0.13)
fx.add(kick(0.5), d); wet.add(bell(81, 1.4), d, 0.1, -0.4); wet.add(bell(86, 1.4), d + 0.08, 0.1, 0.4)
# Klavye
fx.add(tick(60, 1.5), tl["keys"] - 0.3, 0.34); fx.add(tick(64, 1.5), tl["keys"], 0.4)
fx.add(whoosh(0.4, 0.3, 600, 3000), tl["keys"], 0.2)
for start, text, enter in tl["typing"]:
    for i in range(len(text)): fx.add(tick(84 + (i * 5) % 7), start + i * 0.16, 0.2, rng.uniform(-0.2, 0.2))
    fx.add(tick(66, 1.4), enter, 0.34); fx.add(whoosh(0.9, 0.12, 400, 5000), enter, 0.17)
    for i, m in enumerate((74, 81, 86)): wet.add(bell(m, 1.5), enter + i * 0.07, 0.07, (i - 1) * 0.5)
s, send, ans = tl["ask"]
for i in range(18): fx.add(tick(86 + (i * 3) % 5, 0.7), s + i * 0.125, 0.15, rng.uniform(-0.2, 0.2))
fx.add(click(), send, 0.24)
for i in range(22): wet.add(bell(74 + [0, 4, 7, 12, 7, 4][i % 6], 0.7), ans + i * 0.22, 0.022, rng.uniform(-0.6, 0.6))

# --- Final ---
fx.add(impact(4), 92, 0.75)
music.add(pad([50, 57, 62, 66, 69, 76], 10, 2600, 0.03, 2.2), 92, 0.62)
bassb.add(bassn(38, 5.0) * np.exp(-tt(5.0) * 0.45), 92, 0.5)
for i, m in enumerate([74, 78, 81, 86, 90, 93]): wet.add(bell(m, 3.2), 92 + i * 0.125, 0.09, (i - 2.5) * 0.25)
for i, m in enumerate([81, 86, 90]): wet.add(bell(m, 3.2), 101 + i * 0.25, 0.06, (i - 1) * 0.5)
for b in (94, 96, 98, 100, 102): drums.add(kick(0.42), b); drums.add(kick(0.22), b + 0.36)

# Yan zincir: davul vurdukça pad ve bas geri çekilir
pump = np.ones(N); t = tt(0.34)
for b in kicks:
    i = int(b * BEAT * SR); j = min(N, i + len(t)); pump[i:j] = np.minimum(pump[i:j], 0.28 + 0.72 * np.clip(t[: j - i] / 0.3, 0, 1) ** 1.4)
music.x *= pump[:, None]; bassb.x *= (0.2 + 0.8 * pump)[:, None]; wet.x *= (0.55 + 0.45 * pump)[:, None]

# Yankı: üretilmiş oda tepkisi ve noktalı sekizlik gecikme
def delay(x, beats=0.75, fb=0.42, n=5):
    d = int(beats * BEAT * SR); o = np.zeros_like(x)
    for k in range(1, n + 1):
        y = np.zeros_like(x); y[d * k:] = x[: N - d * k] * fb ** k; o += y[:, ::-1] if k % 2 else y
    return o
def reverb(x, sec=2.4):
    t = tt(sec); ir = np.stack([band(rng.normal(0, 1, len(t)), 250, 6500, 1) for _ in range(2)], 1) * np.exp(-t * 2.9)[:, None]
    ir /= np.sqrt((ir ** 2).sum(0)); m = N + len(t)
    return np.fft.irfft(np.fft.rfft(x, m, axis=0) * np.fft.rfft(ir, m, axis=0), m, axis=0)[:N]
wetd = wet.x + delay(wet.x) * 0.7
bed = music.x * 0.95 + bassb.x + drums.x + wetd + fx.x
bed += reverb(music.x * 0.18 + wetd * 0.42 + fx.x * 0.2 + drums.x * 0.05)

# Dış ses ve müziğin onun altında kısılması
v = np.zeros(N)
for k, b in tl["vo"].items():
    x, sr = sf.read(f"public/star/{k}.wav"); assert sr == SR
    i = int(b * BEAT * SR); j = min(N, i + len(x)); v[i:j] += x[: j - i]
e = np.convolve(np.abs(v), np.ones(4800) / 4800, "same"); act = (e > 0.006).astype(float)
g = np.fft.irfft(np.fft.rfft(act) * np.fft.rfft(np.pad(np.hanning(14400) / np.hanning(14400).sum(), (0, N - 14400))), N); g = np.roll(g, -7200)
bed = band(bed, 28, None, 2)
bed /= np.percentile(np.abs(bed), 99.7) / 0.6
mid = band(bed, 900, 4800, 2)  # sesin anlaşıldığı bant biraz daha çok kısılır
bed = bed * (1 - 0.56 * np.clip(g, 0, 1))[:, None] - mid * (0.2 * np.clip(g, 0, 1))[:, None]
vs = v[:, None] * 1.9 + reverb(np.stack([v, v], 1), 1.2) * 0.07
mix = bed * 0.8 + vs
mix = np.tanh(mix * 1.05) * 0.93
fade = np.ones(N); n = int(1.6 * SR); fade[-n:] = np.linspace(1, 0, n) ** 1.5
sf.write("public/star/mix.wav", mix * fade[:, None], SR, subtype="PCM_24")
rms = lambda a: 20 * np.log10(np.sqrt(np.mean(a ** 2)) + 1e-9)
sec = lambda a, b, x: x[int(a * BEAT * SR): int(b * BEAT * SR)]
print("ses/müzik farkı (dB):", {k: round(rms(sec(b, b + vo[k] / BEAT, vs)) - rms(sec(b, b + vo[k] / BEAT, bed * 0.8)), 1) for k, b in tl["vo"].items()})
ks = sorted(tl["vo"].items(), key=lambda q: q[1])
print("çakışan cümle:", [(a[0], b[0]) for a, b in zip(ks, ks[1:]) if a[1] * BEAT + vo[a[0]] > b[1] * BEAT])
