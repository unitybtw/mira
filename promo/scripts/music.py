"""Mira tanıtım filminin müziği: 120 BPM, 30 sn. Her şey kodla sentezlenir (telifsiz).
Sahne zamanları Promo.tsx'teki S ile aynı (kare / 30)."""
import numpy as np, wave, sys

SR = 44100
DUR = 30.0
BPM = 120
BEAT = 60 / BPM
t_all = np.arange(int(SR * DUR)) / SR
L = np.zeros_like(t_all); R = np.zeros_like(t_all)
rng = np.random.default_rng(3)

S = dict(tabs=3.0, spaces=10.0, split=16.0, ai=20.0, end=26.5)

def midi(n): return 440 * 2 ** ((n - 69) / 12)

def add(sig, start, pan=0.0, gain=1.0):
    i = int(start * SR); j = min(len(L), i + len(sig))
    if j <= i: return
    s = sig[: j - i] * gain
    L[i:j] += s * np.sqrt(0.5 * (1 - pan)); R[i:j] += s * np.sqrt(0.5 * (1 + pan))

def env(n, a, r, sustain=True):
    e = np.ones(n)
    na = max(1, int(a * SR)); nr = max(1, int(r * SR))
    e[:na] = np.linspace(0, 1, na)
    if nr < n: e[-nr:] *= np.linspace(1, 0, nr)
    return e

def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR); y = np.zeros_like(x); acc = 0.0
    for k in range(len(x)):
        acc = (1 - a) * x[k] + a * acc; y[k] = acc
    return y

# Akorlar (her biri 2 ölçü = 4 sn): Dmaj9, Bm9, Gmaj9, A6sus
chords = [[50, 57, 61, 64, 66], [47, 54, 57, 62, 66], [43, 50, 54, 59, 62], [45, 52, 57, 59, 64]]

# Pad: ayarı hafifçe kaçık sinüs + üçgen, yavaş giriş
for k in range(8):
    start = k * 4.0
    notes = chords[k % 4]
    n = int(4.4 * SR); t = np.arange(n) / SR
    sig = np.zeros(n)
    for m in notes:
        fr = midi(m + 12)
        for det in (-0.12, 0.12):
            sig += np.sin(2 * np.pi * fr * (1 + det / 100) * t) * 0.5
            sig += (2 / np.pi) * np.arcsin(np.sin(2 * np.pi * fr * 2 * (1 + det / 100) * t)) * 0.08
    sig *= env(n, 1.2, 1.4) / len(notes)
    g = 0.16 if start < S["tabs"] else 0.2
    if start >= S["end"] - 0.5: g = 0.24
    add(sig, start, gain=g)

# Bas: kök notası, sekizlikte nabız (sahne 2'den itibaren)
for b in range(int(S["tabs"] / BEAT), int(S["end"] / BEAT)):
    for half in (0, 1):
        st = b * BEAT + half * BEAT / 2
        root = chords[int(st // 4) % 4][0] - 12
        n = int(0.24 * SR); t = np.arange(n) / SR
        sig = np.sin(2 * np.pi * midi(root) * t) + 0.3 * np.sin(2 * np.pi * midi(root) * 2 * t)
        add(sig * env(n, 0.005, 0.16) * np.exp(-t * 6), st, gain=0.2 if half == 0 else 0.12)

# Arp: sekizlik pluck, akor notaları yukarı (alanlar sahnesinden itibaren)
for i in range(int(S["spaces"] / (BEAT / 2)), int(S["end"] / (BEAT / 2))):
    st = i * BEAT / 2
    notes = chords[int(st // 4) % 4]
    m = notes[i % len(notes)] + 24
    n = int(0.5 * SR); t = np.arange(n) / SR
    sig = np.sin(2 * np.pi * midi(m) * t) * np.exp(-t * 9) + 0.25 * np.sin(2 * np.pi * midi(m) * 3 * t) * np.exp(-t * 16)
    add(sig * env(n, 0.002, 0.1), st, pan=0.35 if i % 2 else -0.35, gain=0.09)

# Kick (alanlar sahnesinden), clap 2 ve 4'te (bölünmüş görünümden)
def kick():
    n = int(0.35 * SR); t = np.arange(n) / SR
    f = 120 * np.exp(-t * 30) + 45
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t * 9)
def clap():
    n = int(0.2 * SR); t = np.arange(n) / SR
    x = rng.standard_normal(n) * np.exp(-t * 22)
    return x - lowpass(x, 900)
def hat():
    n = int(0.06 * SR); t = np.arange(n) / SR
    x = rng.standard_normal(n)
    return (x - lowpass(x, 6000)) * np.exp(-t * 70)

K, CL, H = kick(), clap(), hat()
for b in range(int(S["spaces"] / BEAT), int(S["end"] / BEAT)):
    add(K, b * BEAT, gain=0.42)
    if b * BEAT >= S["split"] and b % 2 == 1: add(CL, b * BEAT, gain=0.12)
    add(H, b * BEAT + BEAT / 2, pan=0.2, gain=0.07)

# Geçiş hışırtıları: sahne başından hemen önce yükselen filtreli gürültü
def whoosh(length=0.9):
    n = int(length * SR); t = np.arange(n) / SR
    x = rng.standard_normal(n)
    x = lowpass(x, 2500) - lowpass(x, 300)
    shape = np.sin(np.pi * (t / length) ** 1.6)
    return x * shape
for name in ("tabs", "spaces", "split", "ai", "end"):
    add(whoosh(), S[name] - 0.65, gain=0.22)

# Tıklar: sekme tutma, bölünmüş görünüm bırakma, AI'a gönderme
def tick(freq=1800):
    n = int(0.05 * SR); t = np.arange(n) / SR
    return np.sin(2 * np.pi * freq * t) * np.exp(-t * 120)
for when, fr in ((S["tabs"] + 108 / 30, 1500), (S["tabs"] + 176 / 30, 1100), (S["split"] + 48 / 30, 1300), (S["ai"] + 60 / 30, 1700)):
    add(tick(fr), when, gain=0.25)

# Kapanış: logoda parlak bir çan akoru
n = int(3.2 * SR); t = np.arange(n) / SR
bell = sum(np.sin(2 * np.pi * midi(m + 24) * t) * np.exp(-t * 1.6) for m in (50, 57, 62, 66))
add(bell * env(n, 0.005, 1.0) / 4, S["end"] + 0.15, gain=0.3)

# Ana çıkış: yumuşak sınırlama, başta ve sonda kısa geçiş
mix = np.stack([L, R], axis=1)
fade = np.ones(len(t_all)); fi = int(0.3 * SR); fo = int(1.5 * SR)
fade[:fi] = np.linspace(0, 1, fi); fade[-fo:] = np.linspace(1, 0, fo)
mix *= fade[:, None]
mix = np.tanh(mix * 1.6) / np.tanh(1.6)
mix *= 0.89 / max(1e-9, np.abs(mix).max())

out = sys.argv[1]
with wave.open(out, "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((mix * 32767).astype("<i2").tobytes())
print("ok", out)
