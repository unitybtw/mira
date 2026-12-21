# Sahne zamanlaması dış ses sürelerinden çıkar; film ve müzik aynı dosyayı okur.
import json, math
vo = json.load(open("src/vo.json"))
FPS = 30
plan = [("intro", 54, 26), ("tabs", 10, 24), ("spaces", 10, 22), ("split", 10, 26), ("palette", 10, 22), ("ai", 10, 30), ("end", 12, 96)]
t, scenes = 0, []
for key, lead, tail in plan:
    n = lead + math.ceil(vo[key] * FPS) + tail
    scenes.append({"key": key, "start": t, "len": n, "vo": t + lead})
    t += n
json.dump({"fps": FPS, "total": t, "scenes": scenes}, open("src/timeline.json", "w"), indent=1)
print(t, t / FPS, [(s["key"], s["start"], s["len"]) for s in scenes])
