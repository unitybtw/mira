# Yıldız filminin zaman çizelgesi. Birim vuruştur (120 BPM, 60 kare/sn: 1 vuruş = 30 kare).
# Film (src/star/Film.tsx) ve ses (scripts/star_audio.py) aynı dosyayı okur.
import json
tl = {
    "fps": 60, "beat": 30, "beats": 106,
    "scenes": {"open": 0, "name": 12, "spaces": 20, "split": 36, "bar": 48, "ai": 64, "tail": 76, "end": 92},
    "vo": {"o1": 3, "o2": 7, "n1": 14, "s1": 21, "s2": 27.75, "p1": 37, "p2": 40.5, "b1": 48.75, "b2": 54, "b3": 57, "b4": 60,
           "a1": 65, "a2": 70.25, "t0": 76.75, "t1": 80, "t2": 83, "t3": 86, "t4": 89.1, "e1": 93, "e2": 95.5},
    "switch": [28, 30, 32],
    "drag": [40, 44],
    "keys": 50,
    "typing": [[53, "github.com", 55.6], [56.4, "fade", 58.4], [59.2, "5 km to mi", 61.6]],
    "ask": [65.5, 68, 69],
    "hits": [80, 83, 86, 89],
}
json.dump(tl, open("src/star/timeline.json", "w"), indent=1)
print(tl["beats"] / 2, "sn")
