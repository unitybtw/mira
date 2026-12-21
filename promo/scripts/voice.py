# Tanıtım filminin dış sesi: Kokoro (yerel sinirsel ses) ile her sahne ayrı dosya.
# Kullanım: tts/.venv/bin/python scripts/voice.py
import json, sys, soundfile as sf, numpy as np
from kokoro_onnx import Kokoro

LINES = [
    ("intro", "This is Mira. A browser for the Mac, built around the way you actually work."),
    ("tabs", "Your tabs live in the sidebar, where you can read every title. Favorites stay on top, and folders keep the rest in order."),
    ("spaces", "Spaces give each part of your day its own tabs, and its own color. Work, home, the evening reading pile. One click, and you're somewhere else."),
    ("split", "Need two pages at once? Drag a tab onto the page, and Mira opens it right beside the one you're reading."),
    ("palette", "Everything starts with Command T. Type an address, search, jump to an open tab, or ask it a quick question. Five kilometers in miles? Done."),
    ("ai", "And when a page runs long, Mira AI reads it for you. It runs on your Mac, so what you ask stays on your Mac."),
    ("end", "Mira. Free, open source, and made for the Mac."),
]
voice = sys.argv[1] if len(sys.argv) > 1 else "af_heart"
k = Kokoro("tts/models/kokoro-v1.0.onnx", "tts/models/voices-v1.0.bin")
meta = {}
for key, text in LINES:
    audio, sr = k.create(text, voice=voice, speed=0.94, lang="en-us")
    pad = np.zeros(int(sr * 0.08), dtype=audio.dtype)
    audio = np.concatenate([pad, audio, pad])
    sf.write(f"public/vo-{key}.wav", audio, sr)
    meta[key] = round(len(audio) / sr, 3)
json.dump(meta, open("src/vo.json", "w"), indent=1)
print(meta)
