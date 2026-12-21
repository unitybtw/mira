# Tanıtım filminin müziği, tamamen kodla: sıcak pad akorları, yumuşak arpej, alt bas, sahne geçişlerinde
# süpürme sesi ve finalde açılan akor. Zamanlama src/timeline.json'dan gelir.
import json, wave, numpy as np
SR = 44100
tl = json.load(open("src/timeline.json"))
FPS, TOTAL = tl["fps"], tl["total"]
DUR = TOTAL / FPS + 0.5
N = int(SR * DUR)
L = np.zeros(N); R = np.zeros(N)
rng = np.random.default_rng(7)
sec = lambda f: f / FPS
scene = {s["key"]: s for s in tl["scenes"]}

def add(sig, start, pan=0.0, gain=1.0):
    i = int(start * SR); j = min(N, i + len(sig))
    if j <= i: return
    s = sig[: j - i] * gain
    L[i:j] += s * np.sqrt(0.5 * (1 - pan)); R[i:j] += s * np.sqrt(0.5 * (1 + pan))


def hz(m): return 440 * 2 ** ((m - 69) / 12)

def pad(notes, length, gain=0.05):
    n = int(length * SR); t = np.arange(n) / SR
    env = np.minimum(1, t / 1.2) * np.minimum(1, (length - t) / 1.4).clip(0)
    out = np.zeros(n)
    for m in notes:
        for d in (-0.07, 0.0, 0.08):
            f = hz(m + d)
            out += np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) + 0.28 * np.sin(4 * np.pi * f * t) + 0.1 * np.sin(6 * np.pi * f * t)
    return out * env * gain / len(notes)

def pluck(m, length=1.1, gain=0.09):
    n = int(length * SR); t = np.arange(n) / SR
    f = hz(m)
    env = np.exp(-t * 4.2) * np.minimum(1, t / 0.004)
    return (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(4 * np.pi * f * t) * np.exp(-t * 6)) * env * gain

def bass(m, length, gain=0.12):
    n = int(length * SR); t = np.arange(n) / SR
    env = np.minimum(1, t / 0.05) * np.exp(-t * 0.9)
    return np.sin(2 * np.pi * hz(m) * t) * env * gain

def kick(gain=0.22):
    n = int(0.35 * SR); t = np.arange(n) / SR
    f = 48 + 90 * np.exp(-t * 28)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9) * gain

def whoosh(length=0.9, gain=0.05):
    n = int(length * SR); t = np.arange(n) / SR
    noise = rng.normal(0, 1, n)
    env = (t / length) ** 2.2 * np.exp(-((t - length) ** 2) / 0.002 * 0) 
    env = np.where(t < length * 0.85, (t / (length * 0.85)) ** 2.5, np.exp(-(t - length * 0.85) * 30))
    # süpürme: kesim frekansı yükselir
    out = np.zeros(n); y = 0.0
    for k in range(0, n, 256):
        c = 300 + 5000 * (k / n) ** 2
        a = np.exp(-2 * np.pi * c / SR)
        seg = noise[k:k + 256]; o = np.empty_like(seg)
        for q in range(len(seg)): y = (1 - a) * seg[q] + a * y; o[q] = y
        out[k:k + 256] = o
    return out * env * gain * 3

# Akorlar (Re majör çevresi): D maj9, B m11, G maj7#11, A add9
CHORDS = [[50, 57, 61, 64, 66], [47, 54, 57, 61, 64], [43, 50, 54, 57, 61], [45, 52, 57, 59, 64]]
BAR = 2.5  # 96 BPM'de 4 vuruş
end_start = sec(scene["end"]["start"])
t = 0.3; i = 0
while t < end_start:
    add(pad(CHORDS[i % 4], BAR + 1.6), t, pan=-0.2 if i % 2 else 0.2)
    if t > sec(scene["tabs"]["start"]) - 0.1:
        add(bass(CHORDS[i % 4][0] - 12, BAR), t)
        for b in range(4):
            add(kick(0.13 if b % 2 else 0.2), t + b * BAR / 4)
        ar = [CHORDS[i % 4][k] + 12 for k in (1, 2, 3, 4, 3, 2, 1, 2)]
        for k, m in enumerate(ar):
            add(pluck(m, gain=0.05 + 0.02 * (k % 2 == 0)), t + k * BAR / 8, pan=0.35 if k % 2 else -0.35)
    t += BAR; i += 1

for s in tl["scenes"][1:]:
    add(whoosh(0.8), sec(s["start"]) - 0.8, gain=0.8)

# Final: açılan akor ve parıltı
add(pad([50, 57, 62, 66, 69, 74], 6.0, gain=0.085), end_start)
add(bass(38, 4.0, gain=0.16), end_start)
add(kick(0.26), end_start)
for k, m in enumerate([74, 78, 81, 86, 90]):
    add(pluck(m, length=2.2, gain=0.05), end_start + 0.15 + k * 0.11, pan=(k - 2) * 0.25)

# Basit stüdyo yankısı
def reverb(x):
    out = x.copy()
    for d, g in ((0.031, 0.32), (0.047, 0.27), (0.071, 0.22), (0.113, 0.17), (0.173, 0.12)):
        k = int(d * SR); out[k:] += x[:-k] * g
    return out
L = reverb(L); R = reverb(R[::-1])[::-1] * 0 + reverb(R)
fade = np.ones(N); fo = int(2.0 * SR); fade[-fo:] = np.linspace(1, 0, fo); fade[: int(0.4 * SR)] = np.linspace(0, 1, int(0.4 * SR))
L *= fade; R *= fade
peak = max(np.abs(L).max(), np.abs(R).max()); L /= peak / 0.85; R /= peak / 0.85
pcm = (np.stack([L, R], 1) * 32767).astype(np.int16)
with wave.open("public/film-music.wav", "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print("ok", DUR)
