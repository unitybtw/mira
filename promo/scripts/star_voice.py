# Yıldız filminin dış sesi: her cümle ayrı dosya, böylece görüntü her cümleye tam oturur.
# Kullanım: tts/.venv/bin/python scripts/star_voice.py
import json, os, subprocess, numpy as np, soundfile as sf
from kokoro_onnx import Kokoro

LINES = {
    "o1": ("There's a star called Mira.", 0.9),
    "o2": ("It never looks the same for long.", 0.92),
    "n1": ("This is the browser named after it.", 0.95),
    "s1": ("Every Space has its own tabs, and its own color.", 0.96),
    "s2": ("Switch, and the whole window follows.", 0.96),
    "p1": ("The star has a companion.", 0.94),
    "p2": ("Drag a tab across, and so does your page.", 0.96),
    "b1": ("Press Command T, and ask for anything.", 0.96),
    "b2": ("An address.", 0.96),
    "b3": ("An open tab.", 0.96),
    "b4": ("Five kilometers, in miles.", 0.96),
    "a1": ("Mira AI reads the page with you.", 0.95),
    "a2": ("It runs on your Mac, so your questions stay there.", 0.95),
    "t0": ("And then, there's the tail.", 0.95),
    "t1": ("Ad blocking.", 1.0),
    "t2": ("Reader mode.", 1.0),
    "t3": ("Touch I D for passwords.", 1.0),
    "t4": ("Picture in picture.", 1.0),
    "e1": ("Mira.", 0.88),
    "e2": ("Free, open source, and made for the Mac.", 0.93),
}
os.makedirs("public/star", exist_ok=True)
k = Kokoro("tts/models/kokoro-v1.0.onnx", "tts/models/voices-v1.0.bin")
meta = {}
for key, (text, speed) in LINES.items():
    a, sr = k.create(text, voice="af_heart", speed=speed, lang="en-us")
    # Baştaki ve sondaki sessizliği kırp
    on = np.where(np.abs(a) > 0.012)[0]
    a = a[max(0, on[0] - int(sr * 0.03)): on[-1] + int(sr * 0.12)]
    a[-int(sr * 0.05):] *= np.linspace(1, 0, int(sr * 0.05))
    raw = f"/tmp/mira-{key}.wav"; sf.write(raw, a, sr)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", raw, "-af",
        "highpass=f=75,equalizer=f=220:t=q:w=1:g=-1.5,equalizer=f=3400:t=q:w=1.1:g=2.5,treble=g=2:f=9000,"
        "acompressor=threshold=-22dB:ratio=3:attack=6:release=90:makeup=2,alimiter=limit=0.9",
        "-ar", "48000", f"public/star/{key}.wav"], check=True)
    # Cümleler arasında ses düzeyini eşitle
    x, sr2 = sf.read(f"public/star/{key}.wav")
    act = x[np.abs(x) > 0.01]; x = x * (0.13 / np.sqrt(np.mean(act ** 2))); x = np.clip(x, -0.98, 0.98)
    sf.write(f"public/star/{key}.wav", x, sr2)
    meta[key] = round(len(x) / sr2, 3)
json.dump(meta, open("src/star/vo.json", "w"), indent=1)
print(meta, sum(meta.values()))
