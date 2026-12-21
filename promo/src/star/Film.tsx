// "Mira" yıldız filmi, 53 sn, 1920×1080, 60 kare/sn.
// Kurgu: kapkaranlıkta atan tek bir ışık, parlama, tarayıcının özellikleri ve yıldızın en parlak hali.
// Zaman birimi vuruştur (b); ses de aynı timeline.json'dan üretildiği için kesmeler müziğe oturur.
import React from "react";
import { AbsoluteFill, Audio, continueRender, delayRender, Easing, interpolate, staticFile, useCurrentFrame } from "remotion";
import TL from "./timeline.json";
import { StarCanvas, StarView, Tone } from "./Star";
import * as W from "./Window";
const { MiraWindow, Sidebar, pageHTML, vars } = W as any;

export const STAR_FPS = TL.fps;
export const STAR_DURATION = TL.beats * TL.beat;

const FACES: [string, string, string, string][] = [
  ["Anybody", "Anybody-latin", "400 900", "50% 150%"],
  ["Instrument Sans", "InstrumentSans-latin", "400 700", "100%"],
];
if (typeof document !== "undefined") {
  const h = delayRender("yazı tipleri");
  Promise.all(FACES.map(([f, file, weight, stretch]) => new FontFace(f, `url(${staticFile(`fonts/${file}.woff2`)})`, { weight, stretch }).load()))
    .then((l) => { l.forEach((x) => (document as any).fonts.add(x)); continueRender(h); });
}
const DISPLAY = "Anybody", BODY = "'Instrument Sans'";

// ───────── Yardımcılar ─────────
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const outExpo = Easing.bezier(0.16, 1, 0.3, 1), inOut = Easing.bezier(0.76, 0, 0.18, 1), inQ = Easing.bezier(0.6, 0, 0.9, 0.3);
const at = (b: number, a: number, z: number, from = 0, to = 1, e: (n: number) => number = outExpo) => interpolate(b, [a, z], [from, to], { ...clamp, easing: e });
// Yay: vuruş cinsinden başlar, saniyeyle söner.
const spring = (b: number, a: number, freq = 2.1, damp = 7) => {
  const t = (b - a) / 2;
  return t <= 0 ? 0 : 1 - Math.exp(-damp * t) * Math.cos(2 * Math.PI * freq * t * 0.8);
};
const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
const rgb = (h: string) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255) as [number, number, number];
const tone = (d: string, m: string, h: string, r: string): Tone => ({ Deep: rgb(d), Mid: rgb(m), Hot: rgb(h), Rim: rgb(r) });
const mixTone = (p: Tone, q: Tone, t: number) => Object.fromEntries((["Deep", "Mid", "Hot", "Rim"] as const).map((k) => [k, p[k].map((v, i) => lerp(v, q[k][i], t))])) as Tone;

const S = TL.scenes, V = TL.vo;
const NIGHT = "#160a3d";
const [SW1, SW2, SW3] = TL.switch;
const [DRAG, DROP] = TL.drag;
const [H1, H2, H3, H4] = TL.hits;
const [ASK, SEND, ANS] = TL.ask;

// ───────── Gökyüzü: her yeni renk yıldızdan dışarı doğru açılır ─────────
type Sky = { b: number; c1: string; c2: string; d?: number };
const SKIES: Sky[] = [
  { b: -1, c1: "#07031c", c2: "#0c0530" },
  { b: S.name, c1: "#2b1fe0", c2: "#6a2bf2", d: 1.5 },
  { b: S.spaces - 0.5, c1: "#d41c5c", c2: "#a3107a" },
  { b: SW1, c1: "#0b57d0", c2: "#0a2f9c" },
  { b: SW2, c1: "#5620b5", c2: "#30107e" },
  { b: SW3, c1: "#d41c5c", c2: "#a3107a" },
  { b: S.split - 0.5, c1: "#00705f", c2: "#004a63" },
  { b: S.bar - 0.5, c1: "#d23a06", c2: "#a81445" },
  { b: S.ai - 0.5, c1: "#8d1187", c2: "#4d1296" },
  { b: S.tail - 0.5, c1: "#1a2fc0", c2: "#5a1fb0" },
  { b: H1 - 0.12, c1: "#00705f", c2: "#004a63", d: 0.7 },
  { b: H2 - 0.12, c1: "#c4300a", c2: "#a81445", d: 0.7 },
  { b: H3 - 0.12, c1: "#0b57d0", c2: "#0a2f9c", d: 0.7 },
  { b: H4 - 0.12, c1: "#8d1187", c2: "#4d1296", d: 0.7 },
  { b: S.end, c1: "#ffc21a", c2: "#ff8f2e", d: 1.4 },
];
const grad = (s: Sky) => `linear-gradient(165deg, ${s.c1} 20%, ${s.c2})`;
const SkyView: React.FC<{ b: number; x: number; y: number }> = ({ b, x, y }) => {
  let i = 0; SKIES.forEach((s, k) => { if (s.b <= b) i = k; });
  const cur = SKIES[i], p = i ? at(b, cur.b, cur.b + (cur.d ?? 1.1), 0, 1, Easing.bezier(0.5, 0, 0.15, 1)) : 1;
  return (
    <>
      {i > 0 && p < 1 && <AbsoluteFill style={{ background: grad(SKIES[i - 1]) }} />}
      <AbsoluteFill style={{ background: grad(cur), clipPath: p < 1 ? `circle(${p * 2250}px at ${x}px ${y}px)` : undefined }} />
    </>
  );
};

// ───────── Yıldız ─────────
const T = {
  gold: tone("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf"), blue: tone("#1b3dff", "#5aa8ff", "#e8fbff", "#c5dcff"), red: tone("#8c0f3a", "#e8324f", "#ff9a6b", "#ff9fbf"),
  amber: tone("#ff6a00", "#ffae1a", "#fff3b8", "#ffe3c2"), mint: tone("#00a7b5", "#4be3cf", "#f4ffe0", "#c6fff2"), pink: tone("#ff2e7e", "#ff7fa0", "#ffe4c4", "#ffc4dd"),
  ember: tone("#ff4a1f", "#ff9a2b", "#fff0a0", "#ffd9b8"), sun: tone("#ff8a00", "#ffc21a", "#fffbd8", "#fff0c0"), ice: tone("#3b5bff", "#76c6ff", "#f2fffb", "#d2e9ff"),
  comet: tone("#ff2f6d", "#ff8a3d", "#ffe58a", "#ffc2d4"), bright: tone("#ff3d3d", "#ff7a2e", "#fff2b0", "#fff6da"), dwarf: tone("#4f9dff", "#b5dcff", "#ffffff", "#e4f4ff"),
};
const TONES: [number, Tone, number?][] = [
  [0, T.red], [4, T.gold], [V.o2, T.blue, 1.2], [V.o2 + 1.6, T.mint, 1.2], [V.o2 + 3, T.red, 1.4], [S.name - 0.3, T.gold, 0.7], [S.spaces - 0.5, T.amber], [SW1, T.mint], [SW2, T.pink], [SW3, T.amber],
  [S.split - 0.5, T.ember], [S.bar - 0.5, T.sun], [S.ai - 0.5, T.ice], [S.tail - 0.5, T.comet], [H2, T.sun], [H3, T.gold], [H4, T.ice], [S.end, T.bright],
];
function toneAt(b: number) {
  let c = TONES[0][1];
  for (const [s, t, d = 0.8] of TONES) if (b > s) c = mixTone(c, t, at(b, s, s + d, 0, 1, inOut));
  return c;
}
type K = { b: number; d: number; e?: (n: number) => number } & Partial<Omit<StarView, "a" | "b">>;
const WORD = { font: 700, base: 1010 }; // dev "Mıra" yazısı
const DOT = { x: 829, y: 414, r: 172 }; // yıldızın ı üstündeki yeri (kare denetiminde ölçüldü)
const KEYS: K[] = [
  { b: -0.6, d: 3.4, r: 34, e: inOut }, { b: 3, d: 4.5, r: 74, e: inOut }, { b: 7, d: 4.4, r: 150, e: inOut },
  { b: 11, d: 0.95, r: 96, e: inOut },
  { b: S.name, d: 1.7, x: DOT.x, y: DOT.y, r: DOT.r, belt: 1, glow: 1 },
  { b: S.spaces - 1.5, d: 1.6, x: 1290, y: 560, r: 1150, belt: 0, e: inQ },
  { b: S.spaces + 0.1, d: 1.6, x: 1330, y: 540, r: 470, belt: 0.7 },
  { b: S.split - 1.3, d: 1.7, x: 760, y: 560, r: 300, belt: 0.3, e: inOut },
  { b: V.p1 + 0.4, d: 2, x: 250, y: 700, r: 280, x2: 1700, y2: 420, r2: 165, e: outExpo },
  { b: DROP, d: 1.4, x: 215, y: 640, r: 250, x2: 1740, y2: 560, r2: 205 },
  { b: S.bar - 1.2, d: 1.8, x: 960, y: 1330, r: 830, x2: 1500, y2: 1200, r2: 0, belt: 0.35, e: inOut },
  { b: S.ai - 1.3, d: 1.9, x: 660, y: 540, r: 425, belt: 0, shell: 1, dust: 1.5, e: inOut },
  { b: S.tail - 1.2, d: 2, x: 1560, y: 290, r: 175, shell: 0, tail: 1, dust: 2.1, e: inOut },
  { b: H1 - 0.5, d: 1, x: 1660, y: 200, r: 120 }, { b: H2 - 0.5, d: 1, x: 1560, y: 170, r: 150 }, { b: H3 - 0.5, d: 1, x: 1690, y: 230, r: 130 }, { b: H4 - 0.5, d: 1, x: 1600, y: 190, r: 160 },
  { b: S.end - 1.1, d: 1.1, x: 960, y: 540, r: 60, tail: 0, belt: 0, e: inQ },
  { b: S.end, d: 1.7, x: DOT.x, y: DOT.y, r: DOT.r + 6, belt: 1, dust: 1.6 },
];
function starAt(b: number): StarView {
  const v: any = { x: 960, y: 500, r: 12, x2: 960, y2: 540, r2: 0, belt: 0, shell: 0, tail: 0, tx: -1900, ty: 1000, glow: 0.9, dust: 1.5 };
  // İkinci yıldız ayrılırken ana yıldızın içinden çıkar.
  if (b > S.spaces && b < V.p1 + 0.4) { v.x2 = 760; v.y2 = 560; }
  for (const k of KEYS) {
    if (b <= k.b) break;
    const t = at(b, k.b, k.b + k.d, 0, 1, k.e ?? outExpo);
    for (const key of Object.keys(k)) if (!["b", "d", "e"].includes(key)) v[key] = lerp(v[key], (k as any)[key], t);
    if (k.b === S.spaces + 0.1 && b < V.p1) { v.x2 = 760; v.y2 = 560; }
  }
  v.x += Math.sin(b * 0.5) * 5; v.y += Math.cos(b * 0.43) * 6;
  v.a = toneAt(b); v.b = T.dwarf;
  return v;
}
// Parlamalar: [vuruş, güç, dalga]
const FLARES: [number, number, boolean][] = [
  ...[0, 2, 4, 6, 8, 10].map((x) => [x, 0.5, false] as [number, number, boolean]),
  [S.name, 1.2, true], [S.name + 0.25, 0.4, true], [SW1, 0.8, true], [SW2, 0.8, true], [SW3, 0.8, true], [V.p1 + 0.4, 0.8, true], [DROP, 0.9, true],
  [TL.keys, 0.8, true], ...TL.typing.map((t) => [t[2] as number, 1.1, true] as [number, number, boolean]),
  ...TL.typing.flatMap(([s, t]) => [...(t as string)].map((_, i) => [(s as number) + i * 0.16, 0.12, false] as [number, number, boolean])),
  [SEND, 0.6, true], [H1, 0.9, true], [H2, 0.9, true], [H3, 0.9, true], [H4, 0.9, true], [S.end, 1.2, true], [S.end + 0.3, 0.3, true], [V.e2 + 5.5, 0.6, true], [102, 0.5, true],
];
const flareAt = (b: number) => Math.min(1.25, FLARES.reduce((s, [f, p]) => (b >= f ? s + p * Math.min(1, (b - f + 0.034) / 0.2) * Math.exp(-(b - f) / 2 * 3.1) : s), 0));
const wavesAt = (b: number) => FLARES.filter(([f, , w]) => w && b >= f && b < f + 3.2).map(([f]) => (b - f) / 3.2).slice(-3);

// ───────── Yazı ─────────
// Kelimeler maskenin altından çıkar, genişlikleri açılarak oturur.
const Words: React.FC<{ b: number; text: string; a: number; z: number; size: number; color?: string; step?: number; style?: React.CSSProperties; wdth?: number }> = ({ b, text, a, z, size, color = "#fff", step = 0.16, style, wdth = 96 }) => {
  if (b < a || b > z + 0.7) return null;
  return (
    <div style={{ font: `800 ${size}px/0.98 ${DISPLAY}`, letterSpacing: "-0.025em", color, zIndex: 4, position: "absolute", ...style }}>
      {text.split("\n").map((line, li) => (
        <div key={li} style={{ whiteSpace: "nowrap" }}>
          {line.split(" ").map((w, i) => {
            const n = i + li * 2, p = at(b, a + n * step, a + n * step + 1.3), q = at(b, z + n * 0.04, z + 0.6, 0, 1, inQ);
            return (
              <span key={i} style={{ display: "inline-block", overflow: "hidden", padding: "0.06em 0.03em 0.2em 0", margin: "-0.06em 0.2em -0.2em 0", verticalAlign: "top" }}>
                <span style={{ display: "inline-block", transform: `translateY(${(1 - p) * 118 - q * 118}%)`, fontVariationSettings: `"wdth" ${lerp(60, wdth, p)}` }}>{w}</span>
              </span>
            );
          })}
        </div>
      ))}
    </div>
  );
};

// Dev "Mıra": harfler sırayla yükselir, genişlikleri yıldızın nabzıyla dalgalanır.
const BigWord: React.FC<{ b: number; a: number; z: number; color: string }> = ({ b, a, z, color }) => {
  if (b < a || b > z + 1) return null;
  return (
    <div style={{ position: "absolute", left: 66, top: 0, height: WORD.base, display: "flex", alignItems: "flex-end", font: `850 ${WORD.font}px/0.74 ${DISPLAY}`, letterSpacing: "-0.045em", color, zIndex: 0 }}>
      {["M", "ı", "r", "a"].map((c, i) => {
        const p = spring(b, a + 0.12 + i * 0.13, 1.25, 6.5), q = at(b, z + i * 0.06, z + 0.9, 0, 1, inQ);
        return <span key={c} style={{ display: "inline-block", transformOrigin: "50% 100%", transform: `translateY(${(1 - p) * 760 + q * 900}px) scaleY(${1 + (1 - Math.min(1, p)) * 0.3})`, fontVariationSettings: `"wdth" ${100 + 5 * Math.sin((b - a) * 0.8 - i * 1.4)}` }}>{c}</span>;
      })}
    </div>
  );
};

const Keycap: React.FC<{ label: string; down: number; o: number }> = ({ label, down, o }) => (
  <div style={{ width: 190, height: 190, borderRadius: 44, display: "grid", placeItems: "center", background: "#fffaf2", color: NIGHT, font: `600 92px ${BODY}`, opacity: o,
    transform: `translateY(${down * 16}px) scale(${1 - down * 0.03})`, boxShadow: `0 ${22 - down * 17}px 0 #e9b794, 0 ${50 - down * 30}px 60px rgba(70,0,20,0.45)` }}>{label}</div>
);

// ───────── Paneller ─────────
const TINT: Record<string, string[]> = {
  rose: ["#fbd3df", "#f7c2d6", "#2a0a1c", "#7d4a62", "#d41c5c"], blue: ["#cfe2ff", "#bcd4fb", "#0a1c42", "#4a628f", "#0b57d0"],
  violet: ["#ddd0fa", "#cdbdf5", "#1c0c42", "#5f4d8d", "#5620b5"], mint: ["#c9eee2", "#b5e3d8", "#04302a", "#3d6d64", "#00806c"],
};
const Bar: React.FC<{ text: string; caret: boolean; rows: { icon: string; title: string; hint: string; big?: boolean }[]; grow: number }> = ({ text, caret, rows, grow }) => (
  <div style={{ width: 1180, borderRadius: 48, background: "#fffaf2", color: NIGHT, overflow: "hidden", font: `500 32px ${BODY}`, boxShadow: "0 70px 130px -40px rgba(60,0,30,0.7)" }}>
    <div style={{ display: "flex", alignItems: "center", gap: 28, padding: "40px 46px" }}>
      <svg viewBox="0 0 20 20" width={46} fill="none" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round"><circle cx="8.5" cy="8.5" r="5.5" /><path d="m13 13 4.5 4.5" /></svg>
      <span style={{ flex: 1, fontSize: 50, whiteSpace: "pre", color: text ? NIGHT : "rgba(22,10,61,0.5)" }}>{text || "Search or type a command"}{text && <span style={{ display: "inline-block", width: 4, height: 50, marginLeft: 4, verticalAlign: -8, borderRadius: 2, background: "#ff5a1f", opacity: caret ? 1 : 0 }} />}</span>
      <kbd style={{ font: `600 28px ${BODY}`, padding: "10px 18px", borderRadius: 16, background: "rgba(22,10,61,0.09)" }}>⌘T</kbd>
    </div>
    <div style={{ height: grow * 206, padding: "0 20px", overflow: "hidden" }}>
      {rows.map((r, i) => (
        <div key={i} style={{ display: "flex", alignItems: "center", gap: 24, height: r.big ? 176 : 88, padding: "0 28px", borderRadius: 28, background: i ? "none" : "#ffe2cf" }}>
          <span style={{ width: 50, height: 50, borderRadius: 14, display: "grid", placeItems: "center", background: r.icon === "✦" ? "#141b33" : "rgba(22,10,61,0.09)", color: r.icon === "✦" ? "#ffb04a" : NIGHT, fontSize: 28 }}>{r.icon}</span>
          <span style={{ font: r.big ? `800 92px ${DISPLAY}` : `600 36px ${BODY}` }}>{r.title}</span>
          <span style={{ marginLeft: "auto", fontSize: 28, opacity: 0.62 }}>{r.hint}</span>
        </div>
      ))}
    </div>
  </div>
);

const Orb = ({ s = 44 }) => <span style={{ width: s, height: s, borderRadius: "50%", flex: "none", background: "radial-gradient(circle at 32% 28%, #ff9c78, #d6386e 52%, #7a36d1)" }} />;
const QUESTION = "When can I see it?";
const ANSWER = "Near its peak, from a dark spot. On winter evenings, look for Cetus low in the south. In between peaks, bring a telescope.";
const AICard: React.FC<{ b: number; mini?: boolean }> = ({ b, mini }) => {
  const typed = mini ? "" : QUESTION.slice(0, Math.max(0, Math.floor((b - ASK) / 0.125)));
  const words = ANSWER.split(" "), n = mini ? words.length : Math.max(0, Math.floor((b - ANS) / 0.2));
  const sent = mini || b >= SEND, p = mini ? 1 : spring(b, SEND, 1.6, 8), a = mini ? 1 : spring(b, ANS - 0.2, 1.6, 8);
  return (
    <div style={{ width: 620, height: 640, borderRadius: 46, background: "#fff", color: NIGHT, padding: 34, display: "flex", flexDirection: "column", font: `500 30px/1.4 ${BODY}`, boxShadow: "0 70px 130px -40px rgba(30,0,70,0.75)" }}>
      <div style={{ display: "flex", alignItems: "center", gap: 18, paddingBottom: 26 }}><Orb /><b style={{ fontWeight: 700 }}>Mira AI</b><span style={{ marginLeft: "auto", fontSize: 25, opacity: 0.62 }}>on this Mac</span></div>
      <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 18 }}>
        {sent && <div style={{ alignSelf: "flex-end", padding: "18px 26px", borderRadius: 32, background: "#7d1090", color: "#fff", transformOrigin: "100% 100%", transform: `scale(${p})` }}>{QUESTION}</div>}
        {(mini || b >= ANS - 0.2) && <div style={{ padding: "20px 26px", borderRadius: 32, background: "#f3eaf8", maxWidth: 500, transformOrigin: "0 0", transform: `scale(${a})` }}>{n ? words.slice(0, n).join(" ") : "…"}</div>}
      </div>
      <div style={{ display: "flex", alignItems: "center", padding: "18px 18px 18px 28px", borderRadius: 30, background: "#f3eaf8" }}>
        <span style={{ flex: 1, opacity: typed && !sent ? 1 : 0.55 }}>{typed && !sent ? typed : "Ask about this page"}</span>
        <span style={{ width: 52, height: 52, borderRadius: "50%", background: "#7d1090", color: "#fff", display: "grid", placeItems: "center", transform: `scale(${b >= SEND - 0.1 && b < SEND + 0.2 && !mini ? 0.82 : 1})` }}>↑</span>
      </div>
    </div>
  );
};
const PageCard: React.FC<{ id: string; draw?: number; w: number; h: number; s?: number; children?: React.ReactNode }> = ({ id, draw = 1, w, h, s = 1.5, children }) => (
  <div style={{ width: w, height: h, borderRadius: 34, overflow: "hidden", background: "#fff", position: "relative", boxShadow: "0 70px 130px -40px rgba(10,0,50,0.7)" }}>
    <div className="mira-page" style={{ width: w / s, transform: `scale(${s})`, transformOrigin: "0 0" }} dangerouslySetInnerHTML={{ __html: pageHTML(id, draw) }} />
    {children}
  </div>
);

const mixTint = (p: string[], q: string[], t: number) => p.map((v, i) => { const a = rgb(v), z = rgb(q[i]); return `rgb(${a.map((n, k) => Math.round(lerp(n, z[k], t) * 255)).join(",")})`; });

// ───────── Sahneler ─────────
const FIELD = Array.from({ length: 170 }, (_, i) => ({ x: (i * 0.754877666 % 1) * 1920, y: (i * 0.569840291 % 1) * 1080, r: 0.8 + ((i * 7919) % 13) / 9, p: i * 2.4 }));
const OpenScene: React.FC<{ b: number }> = ({ b }) => b > S.name + 1 ? null : (
  <>
    <svg width={1920} height={1080} style={{ position: "absolute", inset: 0, zIndex: 0, opacity: at(b, 0, 1.6, 0.45, 1, inOut) * (1 - at(b, S.name - 0.1, S.name + 0.3)), transform: `scale(${1 + b * 0.012})` }}>
      {FIELD.map((s, i) => <circle key={i} cx={s.x} cy={s.y} r={s.r} fill={i % 5 ? "#dfe0ff" : "#ffd9b0"} opacity={0.38 + 0.3 * Math.sin(b * 0.9 + s.p)} />)}
    </svg>
    <Words b={b} text="There's a star called Mira." a={V.o1 - 0.1} z={6.4} size={76} style={{ left: 0, right: 0, bottom: 130, textAlign: "center" }} />
    <Words b={b} text="It never looks the same for long." a={V.o2 - 0.1} z={11} size={76} style={{ left: 0, right: 0, bottom: 130, textAlign: "center" }} />
  </>
);

const NameScene: React.FC<{ b: number; star: StarView }> = ({ b, star }) => {
  if (b < S.name || b > S.spaces + 0.4) return null;
  const items: [React.ReactNode, number, number, number][] = [
    [<div className="mira" style={{ ...vars(TINT.rose), position: "relative", width: 248, height: 460, padding: "8px 8px 8px 8px" }}><Sidebar idx={0} page="mira" /></div>, 248, 460, 0.44],
    [<PageCard id="mira" w={760} h={560} s={1.1} />, 760, 560, 0.3],
    [<Bar text="5 km to mi" caret rows={[{ icon: "⇄", title: "3.11 mi", hint: "", big: true }]} grow={1} />, 1180, 330, 0.2],
    [<AICard b={b} mini />, 620, 640, 0.27],
  ];
  return (
    <>
      <BigWord b={b} a={S.name} z={S.spaces - 1.5} color="#fff" />
      <Words b={b} text={"The browser\nnamed after it."} a={V.n1 - 0.1} z={S.spaces - 1.6} size={70} style={{ left: 1300, top: 100 }} />
      <Words b={b} text="For the Mac." a={V.n1 + 2.8} z={S.spaces - 1.6} size={40} style={{ left: 1303, top: 262, opacity: 0.85 }} />
      {items.map(([node, w, h, k], i) => {
        const p = spring(b, S.name + 0.5 + i * 0.16, 1, 5), q = at(b, S.spaces - 1.6, S.spaces - 0.7, 0, 1, inQ);
        const a = [0.95, 2.55, 4.05, 5.5][i] + (b - S.name) * 0.2 + (1 - Math.min(1, p)) * -2.2, R = 308 * p * (1 + q * 2.4);
        const ox = Math.cos(a) * R, oz = Math.sin(a) * R, oy = Math.sin(a) * R * 0.2 + ox * 0.26 - 40;
        const persp = 1600 / (1600 - oz);
        return (
          <div key={i} style={{ position: "absolute", left: star.x + ox * persp - w / 2, top: star.y + oy * persp - h / 2, width: w, height: h, zIndex: oz < 0 ? 1 : 3, opacity: Math.min(1, p * 2) * (1 - q),
            transform: `perspective(900px) scale(${k * persp * Math.min(1.1, p)}) rotateY(${Math.cos(a) * 34}deg) rotateX(-9deg) rotateZ(${Math.cos(a) * 7}deg)` }}>{node}</div>
        );
      })}
    </>
  );
};

const SpacesScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.spaces - 0.2 || b > S.split + 0.6) return null;
  const e = (x: number) => at(b, x, x + 0.95, 0, 1, inOut);
  const idx = e(SW1 - 0.1) + e(SW2 - 0.1) - 2 * e(SW3 - 0.1);
  const which = b < SW1 ? 0 : b < SW2 ? 1 : b < SW3 ? 2 : 0;
  const pages = ["mira", "ledger", "longform"], last = b < SW1 ? 0 : b < SW2 ? SW1 : b < SW3 ? SW2 : SW3;
  const prev = b < SW1 ? undefined : b < SW2 ? "mira" : b < SW3 ? "ledger" : "longform";
  const tints = [TINT.rose, TINT.blue, TINT.violet], was = b < SW2 ? 0 : b < SW3 ? 1 : 2;
  const tint = last ? mixTint(tints[was], tints[which], at(b, last, last + 0.7, 0, 1, inOut)) : tints[0];
  // Kamera: önce kenar çubuğuna yakın, sonra bütün pencere.
  const enter = spring(b, S.spaces - 0.1, 0.8, 5), wide = at(b, 25.6, 27.9, 0, 1, inOut), out = at(b, S.split - 1.1, S.split - 0.1, 0, 1, inQ);
  const s = lerp(1.95, 1.26, wide), fx = lerp(150, 500, wide), fy = lerp(300, 340, wide), ax = lerp(1360, 1345, wide), ay = lerp(570, 550, wide);
  const kick = [SW1, SW2, SW3].reduce((m, x) => (b >= x ? m + Math.exp(-(b - x) * 3.2) : m), 0);
  const target = b < SW1 ? 101 : b < SW2 ? 133 : 69; // tıklanacak alan simgesi
  const from = b < SW1 ? 380 : b < SW2 ? 101 : 133, start = b < SW1 ? 26.6 : b < SW2 ? SW1 + 0.5 : SW2 + 0.5;
  const m = b >= SW3 ? 1 : at(b, start, start + 1.1, 0, 1, inOut);
  const curX = b >= SW3 ? 69 : lerp(from, target, m), curY = b < SW1 ? lerp(470, 648, m) : 648;
  return (
    <>
      <Words b={b} text={"Every Space,\nits own tabs."} a={V.s1} z={26} size={92} style={{ left: 110, top: 440 }} />
      <Words b={b} text={"One click.\nWhole new\nwindow."} a={V.s2 - 0.2} z={S.split - 1.3} size={90} style={{ left: 96, top: 400 }} />
      <div style={{ position: "absolute", inset: 0, zIndex: 3, perspective: 2200, perspectiveOrigin: "50% 50%" }}>
        <div style={{ position: "absolute", left: ax - fx, top: ay - fy, width: 1000, height: 680, transformOrigin: `${fx}px ${fy}px`,
          transform: `translate3d(${(1 - enter) * 1300}px, ${out * 1200 + (1 - enter) * 200}px, 0) rotateY(${lerp(-24, -13, wide) + Math.sin(b * 0.4) * 1.6}deg) rotateX(${5 + Math.cos(b * 0.36) * 1.2}deg) scale(${s * (1 + kick * 0.022)})` }}>
          <MiraWindow tint={tint} idx={idx} page={pages[which]} prev={prev} mixPage={last ? at(b, last, last + 0.9, 0, 1, outExpo) : 1} draw={at(b, S.spaces + 1.5, S.spaces + 5, 0, 1, inOut)}
            press={[SW1, SW2, SW3].some((x) => b > x - 0.12 && b < x + 0.15) ? [1, 2, 0][b < SW1 + 0.5 ? 0 : b < SW2 + 0.5 ? 1 : 2] : -1}
            cursor={{ x: curX, y: curY, o: at(b, 26.4, 27) * (1 - at(b, SW3 + 1, SW3 + 1.6)), down: [SW1, SW2, SW3].some((x) => b > x - 0.12 && b < x + 0.15), ping: ([SW1, SW2, SW3].map((x) => (b - x) / 0.8).find((q) => q > 0 && q < 1)) ?? 0 }} />
        </div>
      </div>
    </>
  );
};

const SplitScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.split - 0.4 || b > S.bar + 0.6) return null;
  const enter = spring(b, S.split - 0.3, 0.85, 5.2), out = at(b, S.bar - 1.1, S.bar - 0.1, 0, 1, inQ);
  const go = at(b, DRAG + 0.25, DROP - 0.35, 0, 1, inOut), grab = b >= DRAG && b < DROP;
  const toTab = at(b, 38.4, DRAG - 0.1, 0, 1, inOut);
  const x = b < DRAG ? lerp(520, 110, toTab) : lerp(110, 800, go), y = b < DRAG ? lerp(560, 271, toTab) : lerp(271, 420, go) - Math.sin(go * Math.PI) * 60;
  const land = spring(b, DROP, 1.3, 6);
  return (
    <>
      <Words b={b} text="Mira has a companion." a={V.p1 - 0.1} z={DRAG - 0.3} size={112} style={{ left: 0, right: 0, top: 76, textAlign: "center" }} />
      <Words b={b} text="So does your page." a={42.2} z={S.bar - 1.3} size={112} style={{ left: 0, right: 0, top: 76, textAlign: "center" }} />
      <div style={{ position: "absolute", inset: 0, zIndex: 3, perspective: 2200 }}>
        <div style={{ position: "absolute", left: 460, top: 300, width: 1000, height: 680, transformOrigin: "50% 50%",
          transform: `translateY(${(1 - enter) * 1000 - out * 1500}px) rotateX(${9 - enter * 4 + Math.cos(b * 0.5) * 1.2}deg) rotateY(${Math.sin(b * 0.55) * 4 + go * 3}deg) scale(${1.12 + 0.03 * at(b, DRAG, DROP, 0, 1, inOut) + Math.exp(-Math.max(0, b - DROP) * 3) * (b >= DROP ? 0.02 : 0)})` }}>
          <MiraWindow tint={TINT.mint} idx={0} page="mira" split={b >= DROP ? Math.max(0.001, Math.min(1.04, land)) : 0} drop={grab ? at(b, DRAG + 1.7, DRAG + 2.3) : b >= DROP ? 1 - at(b, DROP, DROP + 0.3) : 0} dragging={grab ? "tonight" : ""}
            ghost={grab ? { x, y, o: at(b, DRAG, DRAG + 0.2), r: -2 + Math.sin(go * Math.PI) * -5 } : undefined}
            cursor={{ x, y, o: at(b, 38, 38.6) * (1 - at(b, DROP + 1, DROP + 1.6)), down: grab, ping: b > DROP ? (b - DROP) / 0.8 : (b - DRAG) / 0.8 }} />
        </div>
      </div>
    </>
  );
};

const RESULTS = [
  [{ icon: "→", title: "github.com", hint: "Open" }],
  [{ icon: "✦", title: "Watching Mira fade", hint: "Switch to tab" }],
  [{ icon: "⇄", title: "3.11 mi", hint: "Converted", big: true }],
];
const BarScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.bar - 0.3 || b > S.ai + 0.5) return null;
  const K0 = TL.keys, inn = spring(b, S.bar - 0.1, 1.1, 6), gone = at(b, K0 + 0.35, K0 + 0.9, 0, 1, inOut), open = spring(b, K0 + 0.4, 1.3, 6.2), out = at(b, S.ai - 1.2, S.ai - 0.2, 0, 1, inQ);
  let i = -1; TL.typing.forEach(([s], k) => { if (b >= (s as number)) i = k; });
  const [st, txt, ent] = (i >= 0 ? TL.typing[i] : [0, "", 0]) as [number, string, number];
  const text = i >= 0 ? txt.slice(0, Math.floor((b - st) / 0.16) + 1) : "";
  // Sonuç, yazı ona yetecek kadar ilerleyince gelir; o ana dek yalnızca yazılanı aratan satır durur.
  const doneAt = st + (i === 2 ? txt.length - 1 : 3) * 0.16;
  const grow = i < 0 ? 0 : lerp(i === 0 ? at(b, st, st + 0.4) * 0.51 : lerp(1, 0.51, at(b, st, st + 0.3)), 1, at(b, doneAt, doneAt + 0.5));
  const search = { icon: "⌕", title: `Search for “${text}”`, hint: "Search" };
  const rows = i < 0 ? [] : b < doneAt ? [search] : i === 2 ? RESULTS[2] : [RESULTS[i][0], search];
  const hit = i >= 0 && b >= ent ? Math.exp(-(b - ent) * 3) : 0;
  return (
    <>
      <Words b={b} text="Ask for anything." a={K0 + 0.9} z={S.ai - 1.3} size={124} style={{ left: 0, right: 0, top: 120, textAlign: "center" }} />
      <div style={{ position: "absolute", zIndex: 3, left: 0, right: 0, top: 400, display: "flex", justifyContent: "center", gap: 34, transform: `translateY(${(1 - inn) * 500}px) scale(${1 - gone * 0.6})`, opacity: 1 - gone }}>
        <Keycap label="⌘" down={at(b, K0 - 0.4, K0 - 0.25)} o={1} /><Keycap label="T" down={at(b, K0 - 0.1, K0 + 0.02)} o={1} />
      </div>
      {b > K0 + 0.4 && (
        <div style={{ position: "absolute", zIndex: 3, left: 370, top: 360, perspective: 1800 }}>
          <div style={{ transformOrigin: "50% 20%", transform: `translateY(${out * -900}px) rotateX(${(1 - Math.min(1, open)) * -30}deg) scale(${lerp(0.5, 1, open) + hit * 0.025})`, opacity: Math.min(1, open * 3) }}>
            <Bar text={text} caret={Math.floor(b * 2.2) % 2 === 0 || b < doneAt} rows={rows as any} grow={grow} />
          </div>
        </div>
      )}
    </>
  );
};

const AIScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.ai - 0.4 || b > S.tail + 0.5) return null;
  const p1 = spring(b, S.ai - 0.2, 0.8, 5), p2 = spring(b, S.ai + 0.25, 0.8, 5), out = at(b, S.tail - 1.1, S.tail - 0.1, 0, 1, inQ);
  const scan = at(b, ANS - 1, ANS + 1.4, 0, 1, inOut);
  return (
    <>
      <Words b={b} text={"It reads\nwith you."} a={V.a1} z={V.a2 - 0.4} size={98} style={{ left: 1310, top: 440 }} />
      <Words b={b} text={"It never\nleaves\nyour Mac."} a={V.a2} z={S.tail - 1.3} size={98} style={{ left: 1310, top: 400 }} />
      <div style={{ position: "absolute", inset: 0, zIndex: 3, perspective: 2000, perspectiveOrigin: "35% 50%" }}>
        <div style={{ position: "absolute", left: 110, top: 170, transform: `translate3d(${(1 - p1) * -900 - out * 1100}px,0,-120px) rotateY(${15 + Math.sin(b * 0.45) * 2}deg)` }}>
          <PageCard id="mira" w={700} h={760} s={1.25} draw={at(b, S.ai + 0.6, S.ai + 3.4, 0, 1, inOut)}>
            <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: 190, transform: `translateY(${-200 + scan * 1000}px)`, background: "linear-gradient(rgba(125,16,144,0), rgba(150,60,255,0.32) 92%, #9a3cff 98%, rgba(154,60,255,0))" }} />
          </PageCard>
        </div>
        <div style={{ position: "absolute", left: 580, top: 270, transform: `translate3d(0,${(1 - p2) * 900 + out * 1000}px,120px) rotateY(${-9 + Math.sin(b * 0.45 + 1) * 2}deg)` }}><AICard b={b} /></div>
      </div>
    </>
  );
};

/* Kuyruk: dört özellik, dört vuruş kümesi */
const Ads: React.FC<{ t: number }> = ({ t }) => {
  const k = (d: number) => at(t, d, d + 0.35, 0, 1, Easing.bezier(0.5, -0.4, 0.8, 0.4));
  const ad = (h: number, d: number, c: string, txt: string) => (
    <div style={{ height: h * (1 - at(t, d + 0.28, d + 0.8, 0, 1, inOut)), overflow: "visible" }}>
      <div style={{ height: h - 18, borderRadius: 18, background: c, display: "grid", placeItems: "center", color: "#fff", font: `800 34px ${DISPLAY}`, transform: `scale(${1 - k(d)}) rotate(${k(d) * 9}deg)` }}>{txt}</div>
    </div>
  );
  const line = (w: string) => <div style={{ height: 17, width: w, borderRadius: 9, background: "#d9dbe3", marginBottom: 15 }} />;
  return (
    <div style={{ width: 760, height: 700, borderRadius: 40, background: "#fff", padding: 44, overflow: "hidden", boxShadow: "0 70px 130px -40px rgba(0,20,30,0.8)" }}>
      {ad(120, 0.55, "#ff3d6e", "MEGA SALE")}
      <div style={{ font: `700 46px/1.1 ${BODY}`, color: NIGHT, margin: "4px 0 22px" }}>Overnight focaccia</div>
      {line("96%")}{line("88%")}{line("93%")}
      {ad(170, 0.8, "#7a3cff", "YOU WON")}
      {line("90%")}{line("97%")}{line("70%")}
      <div style={{ height: 190, borderRadius: 20, background: "linear-gradient(150deg,#f6c56b,#d8843a 60%,#8f4a1c)", marginTop: 26 }} />
      <div style={{ marginTop: 26 }}>{line("94%")}{line("89%")}{line("95%")}{line("60%")}</div>
    </div>
  );
};
const Reader: React.FC<{ t: number }> = ({ t }) => {
  const p = at(t, 0.5, 1.25, 0, 1, inOut);
  return (
    <div style={{ width: 760, height: 700, borderRadius: 40, overflow: "hidden", position: "relative", boxShadow: "0 70px 130px -40px rgba(50,0,10,0.8)" }}>
      <div style={{ position: "absolute", inset: 0, background: "#eceef3", padding: 30, display: "grid", gridTemplateColumns: "150px 1fr 170px", gap: 22, font: `500 20px ${BODY}`, color: NIGHT }}>
        <div>{Array.from({ length: 9 }, (_, i) => <div key={i} style={{ height: 40, borderRadius: 10, background: "#cfd4e0", marginBottom: 14 }} />)}</div>
        <div><b style={{ fontSize: 27 }}>The quiet web</b>{Array.from({ length: 13 }, (_, i) => <div key={i} style={{ height: 11, borderRadius: 6, background: "#aab0c0", marginTop: 13, width: `${80 + (i * 37) % 20}%` }} />)}<div style={{ height: 160, background: "#c3c9d8", borderRadius: 14, marginTop: 20 }} /></div>
        <div>{["#ff8a5b", "#5bb8ff", "#9b7bff"].map((c) => <div key={c} style={{ height: 180, borderRadius: 14, background: c, marginBottom: 18 }} />)}</div>
      </div>
      <div style={{ position: "absolute", inset: 0, background: "#fbf3e4", color: "#33261a", padding: "70px 76px", clipPath: `inset(0 ${(1 - p) * 100}% 0 0)`, fontFamily: "ui-serif, 'New York', Georgia, serif" }}>
        <div style={{ fontSize: 66, lineHeight: 1.05, letterSpacing: "-0.02em", marginBottom: 34 }}>The quiet web</div>
        <p style={{ fontSize: 33, lineHeight: 1.55, margin: 0 }}>There was a time when a web page was a thing you finished. You read to the bottom, the page ran out, and you closed it. Nothing refilled itself while you were deciding what to do next.</p>
      </div>
      <div style={{ position: "absolute", top: 0, bottom: 0, left: `${p * 100}%`, width: 8, marginLeft: -4, background: "#ff5a1f", opacity: p > 0 && p < 1 ? 1 : 0 }} />
    </div>
  );
};
const Touch: React.FC<{ t: number }> = ({ t }) => {
  const p = at(t, 0.3, 1.35, 0, 1, inOut), ok = spring(t, 1.4, 1.6, 8), dots = Math.floor(at(t, 1.45, 2.1, 0, 12, (n) => n));
  const arcs = ["M30 62 C24 34 44 18 60 18 C82 18 94 34 92 58", "M40 78 C34 50 42 30 60 30 C78 30 84 46 82 66 C81 80 78 90 74 98", "M50 92 C44 66 46 42 60 42 C74 42 74 58 72 72 C70 88 66 96 60 104", "M60 54 C62 70 60 84 54 100"];
  return (
    <div style={{ width: 760, height: 640, borderRadius: 40, background: "#fff", color: NIGHT, padding: 56, boxShadow: "0 70px 130px -40px rgba(0,10,60,0.8)", font: `500 30px ${BODY}` }}>
      <div style={{ font: `700 50px ${BODY}`, letterSpacing: "-0.02em", marginBottom: 30 }}>Welcome back</div>
      {["ada@fieldnotes.example", "•".repeat(dots)].map((v, i) => <div key={i} style={{ height: 84, borderRadius: 22, border: `3px solid ${i && dots ? "#0b57d0" : "#d5dbea"}`, display: "flex", alignItems: "center", padding: "0 28px", marginBottom: 20, letterSpacing: i ? 6 : 0 }}>{v}</div>)}
      <div style={{ display: "flex", alignItems: "center", justifyContent: "center", height: 230, position: "relative" }}>
        <svg viewBox="16 8 90 106" width={180} fill="none" strokeWidth={6} strokeLinecap="round" style={{ transform: `scale(${1 + Math.sin(ok * Math.PI) * 0.08})` }}>
          {arcs.map((d) => <path key={d} d={d} stroke="#e3e7f2" />)}
          {arcs.map((d, i) => <path key={d + "p"} d={d} stroke={ok > 0.3 ? "#0b57d0" : "#ff3d6e"} pathLength={1} strokeDasharray="1.02" strokeDashoffset={1.02 * (1 - Math.min(1, Math.max(0, p * 1.5 - i * 0.16)))} opacity={p > 0.02 ? 1 : 0} />)}
        </svg>
      </div>
    </div>
  );
};
const PiP: React.FC<{ t: number }> = ({ t }) => {
  const p = spring(t, 0.7, 0.9, 5.5), w = lerp(640, 420, p), x = lerp(60, 400, p), y = lerp(142, 430, p);
  const line = (w2: string) => <div style={{ height: 17, width: w2, borderRadius: 9, background: "#ded6ea", marginBottom: 16 }} />;
  return (
    <div style={{ width: 760, height: 660, position: "relative" }}>
      <div style={{ position: "absolute", inset: 0, borderRadius: 40, background: "#fff", padding: 60, boxShadow: "0 70px 130px -40px rgba(30,0,70,0.8)", overflow: "hidden" }}>
        <div style={{ font: `700 44px/52px ${BODY}`, color: NIGHT, marginBottom: 30 }}>Night Drive</div>
        <div style={{ width: 640, height: 360, borderRadius: 24, border: "3px dashed #cfc2e2", opacity: p, marginBottom: 30 }} />{line("92%")}{line("84%")}{line("60%")}
      </div>
      <div style={{ position: "absolute", left: x, top: y, width: w, height: w * 0.5625, borderRadius: 26, overflow: "hidden", transform: `rotate(${Math.sin(Math.min(1, p) * Math.PI) * -7}deg)`, boxShadow: `0 ${20 + p * 40}px ${40 + p * 60}px -20px rgba(20,0,60,${0.3 + p * 0.45})`, background: "linear-gradient(#241a6b,#c2316f 58%,#ff9a4a)" }}>
        <div style={{ position: "absolute", left: "50%", top: "42%", width: "26%", aspectRatio: "1", borderRadius: "50%", background: "#ffe08a", transform: "translateX(-50%)" }} />
        <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: "38%", background: "#120a2e" }} />
        <div style={{ position: "absolute", left: "50%", bottom: 0, width: 0, height: 0, borderLeft: `${w * 0.16}px solid transparent`, borderRight: `${w * 0.16}px solid transparent`, borderBottom: `${w * 0.214}px solid #2c1d55`, transform: "translateX(-50%)" }} />
        {[0, 1, 2, 3].map((i) => { const k = ((t * 0.9 + i / 4) % 1) ** 2; return <div key={i} style={{ position: "absolute", left: "50%", bottom: `${(1 - k) * 36}%`, width: 3 + k * 12, height: 4 + k * 26, marginLeft: -(1.5 + k * 6), background: "#ffd98a", borderRadius: 4 }} />; })}
        <div style={{ position: "absolute", left: 22, right: 22, bottom: 16, height: 7, borderRadius: 4, background: "rgba(255,255,255,0.35)" }}><div style={{ width: `${34 + t * 5}%`, height: "100%", borderRadius: 4, background: "#fff" }} /></div>
      </div>
    </div>
  );
};
const HITS: [number, string, React.FC<{ t: number }>, number][] = [[H1, "Ads,\ngone.", Ads, 700], [H2, "Just the\narticle.", Reader, 700], [H3, "One\ntouch.", Touch, 640], [H4, "Keep\nwatching.", PiP, 660]];
const TailScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.tail - 0.2 || b > S.end) return null;
  return (
    <>
      <Words b={b} text={"And then,\nthe tail."} a={V.t0} z={H1 - 0.75} size={190} style={{ left: 110, top: 520 }} />
      {HITS.map(([h, title, Demo, dh], i) => {
        const next = i < 3 ? HITS[i + 1][0] : S.end - 0.4;
        if (b < h - 0.1 || b > next + 0.1) return null;
        const p = spring(b, h - 0.1, 1.1, 6.4), q = at(b, next - 0.45, next, 0, 1, inQ), dir = i % 2 ? -1 : 1;
        return (
          <React.Fragment key={h}>
            <Words b={b} text={title} a={h - 0.05} z={next - 0.5} size={172} step={0.08} style={{ left: 110, top: 400 }} />
            <div style={{ position: "absolute", inset: 0, zIndex: 3, perspective: 1900 }}>
              <div style={{ position: "absolute", left: 1040, top: 560 - dh / 2, transform: `translate3d(${(1 - p) * 500}px, ${(1 - p) * 700 * dir - q * 1000 * dir}px, 0) rotateY(${-14 + (b - h) * 2.4}deg) rotateZ(${(1 - p) * 14 * dir}deg)` }}><Demo t={b - h} /></div>
            </div>
          </React.Fragment>
        );
      })}
    </>
  );
};

const EndScene: React.FC<{ b: number }> = ({ b }) => {
  if (b < S.end) return null;
  return (
    <>
      <BigWord b={b} a={S.end} z={999} color={NIGHT} />
      <Words b={b} text={"Free. Open source.\nMade for the Mac."} a={V.e2} z={999} size={54} color={NIGHT} style={{ left: 1212, top: 96 }} />
      <div style={{ position: "absolute", zIndex: 4, left: 1212, top: 246, transformOrigin: "0 50%", transform: `scale(${spring(b, V.e2 + 3, 1.3, 7)})`, padding: "22px 32px", borderRadius: 26, background: NIGHT, color: "#ffc21a", font: `650 34px ${BODY}` }}>mira-browser.vercel.app</div>
    </>
  );
};

// ───────── Film ─────────
export const StarFilm: React.FC = () => {
  const b = useCurrentFrame() / TL.beat;
  const star = starAt(b), flare = flareAt(b);
  // Vuruşlarda çok hafif kamera sarsıntısı
  const hits = [S.name, S.end, ...TL.hits, DROP], shake = hits.reduce((m, h) => (b >= h ? m + Math.exp(-(b - h) * 4) : m), 0);
  const sx = Math.sin(b * 41) * shake * 7, sy = Math.cos(b * 53) * shake * 6;
  const white = Math.max(...[S.name, S.end].map((h) => (b >= h ? Math.exp(-(b - h) * 5) * 0.75 : at(b, h - 0.15, h, 0, 0.75, (n) => n) * (b > h - 0.15 ? 1 : 0))));
  return (
    <AbsoluteFill style={{ background: "#07031c", overflow: "hidden", fontFamily: BODY }}>
      <style>{`.mira, .mira *, .mira-page * { transition: none !important; animation: none !important; } .mira-page h1,.mira-page h2,.mira-page h3,.mira-page p,.mira h1,.mira h2,.mira h3,.mira p { margin-top: 0; } .mira .fn h1 { font-size: 27px; } .m-drop-zone { place-items: start center !important; padding-top: 170px; } * { box-sizing: border-box; }`}</style>
      <AbsoluteFill style={{ transform: `translate(${sx}px, ${sy}px) scale(${1 + shake * 0.006})` }}>
        <AbsoluteFill style={{ zIndex: -1, inset: -20, width: 1960, height: 1120 }}><SkyView b={b} x={star.x + 20} y={star.y + 20} /></AbsoluteFill>
        <StarCanvas view={star} time={b / 2 + 3} flare={flare} waves={wavesAt(b)} />
        <OpenScene b={b} />
        <NameScene b={b} star={star} />
        <SpacesScene b={b} />
        <SplitScene b={b} />
        <BarScene b={b} />
        <AIScene b={b} />
        <TailScene b={b} />
        <EndScene b={b} />
      </AbsoluteFill>
      {white > 0.01 && <AbsoluteFill style={{ background: "#fff8e8", opacity: white, zIndex: 9 }} />}
      <Audio src={staticFile("star/mix.wav")} />
    </AbsoluteFill>
  );
};
