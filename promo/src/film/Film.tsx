// Mira tanıtım filmi: sitedeki birebir Mira kopyası, kamera hareketleri, imleç, başlıklar,
// Kokoro ile seslendirilmiş dış ses ve kodla yazılmış müzik. Her şey kareye bağlı, yani her render aynı çıkar.
import React from "react";
import {
  AbsoluteFill, Audio, Img, Sequence, Easing, interpolate, interpolateColors, staticFile, useCurrentFrame,
} from "remotion";
import { loadFont } from "@remotion/google-fonts/BricolageGrotesque";
import "./mira.css";
import * as D from "./data";
const { SITES, FAVORITES, SPACES, ICONS, fav, PAGES, esc } = D as any;
import TL from "../timeline.json";

const { fontFamily: display } = loadFont("normal", { weights: ["600", "700", "800"] });

export const FILM_FPS = TL.fps;
export const FILM_DURATION = TL.total;
type Scene = { key: string; start: number; len: number; vo: number };
const S = Object.fromEntries((TL.scenes as Scene[]).map((s) => [s.key, s])) as Record<string, Scene>;
const end = (k: string) => S[k].start + S[k].len;

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const ease = Easing.bezier(0.22, 1, 0.36, 1);
const inOut = Easing.bezier(0.65, 0, 0.35, 1);
const at = (f: number, a: number, b: number, from = 0, to = 1, e = ease) => interpolate(f, [a, b], [from, to], { ...clamp, easing: e });
// Yaylı açılış: hafif taşıp yerine oturur.
const pop = (f: number, a: number, d = 22) => {
  const k = Math.min(1, Math.max(0, (f - a) / d));
  return k === 0 ? 0 : 1 - Math.pow(2, -10 * k) * Math.cos(k * Math.PI * 1.6);
};

// ───────────── Alan renkleri (Mira'nın adapted(to:) çıktısı) ─────────────
type Sp = "personal" | "work" | "evening";
const PAL: Record<Sp, Record<string, string>> = {
  personal: { bg1: "#dfe9f3", bg2: "#e8f0f3", w1: "#d8e5f1", w2: "#dfecf0", ink: "#0f1a2b", muted: "#556579", fill: "rgba(15,26,43,0.06)", sel: "rgba(255,255,255,1)", line: "rgba(15,26,43,0.1)", accent: "#0a63e0", glass: "rgba(248,251,255,0.7)" },
  work: { bg1: "#22303f", bg2: "#2a4148", w1: "#304257", w2: "#334d55", ink: "#eef3f8", muted: "#a2b2c4", fill: "rgba(255,255,255,0.07)", sel: "rgba(255,255,255,0.15)", line: "rgba(255,255,255,0.11)", accent: "#6fd2ff", glass: "rgba(36,48,62,0.66)" },
  evening: { bg1: "#3d2940", bg2: "#4a2f3e", w1: "#523853", w2: "#563949", ink: "#f7eef4", muted: "#cdb2c4", fill: "rgba(255,255,255,0.07)", sel: "rgba(255,255,255,0.15)", line: "rgba(255,255,255,0.12)", accent: "#ffb0cf", glass: "rgba(60,38,58,0.66)" },
};
const SPACE_IDX: Record<Sp, number> = { personal: 0, work: 1, evening: 2 };

// ───────────── Olaylar (kare) ─────────────
const T = S.tabs.vo, P = S.spaces.vo, Q = S.split.vo, K = S.palette.vo, A = S.ai.vo;
const spaceEvents: [number, Sp][] = [[0, "personal"], [P + 118, "work"], [P + 170, "evening"], [P + 224, "work"]];
const personalPage: [number, string, boolean][] = [[0, "fieldnotes", false], [T + 74, "crumb", false], [T + 142, "tide", true], [T + 204, "fieldnotes", false]];
const CLICKS = [T + 74, T + 142, T + 204, P + 118, P + 170, P + 224, Q + 44, A + 26];
const DROP = Q + 112;
const AI_OPEN = A + 26;
const SPLIT_CLOSE = S.ai.start + 4;
const PAL_OPEN = K + 44, PAL_CLOSE = S.ai.start;
const Q1 = "spring", Q2 = "5 km to mi";
const TYPE1 = K + 80, CLEAR1 = K + 160, TYPE2 = K + 196;
const ASK_TYPE = A + 58, ASK_SEND = A + 100, ANSWER = A + 116;
const QUESTION = "Summarize this page";

const last = <L extends readonly [number, ...any[]]>(list: L[], f: number): L => {
  let r = list[0]; for (const e of list) if (e[0] <= f) r = e; return r;
};

function spaceBlend(f: number) {
  const cur = last(spaceEvents, f);
  const i = spaceEvents.indexOf(cur);
  const prev = i > 0 ? spaceEvents[i - 1][1] : cur[1];
  const k = at(f, cur[0], cur[0] + 26, 0, 1, inOut);
  return { from: prev, to: cur[1], k };
}
function palette(f: number) {
  const { from, to, k } = spaceBlend(f);
  const out: Record<string, string> = {};
  for (const key of Object.keys(PAL.personal)) out[key] = interpolateColors(k, [0, 1], [PAL[from][key], PAL[to][key]]);
  return { vars: out, dark: (k < 0.5 ? from : to) !== "personal", from, to, k };
}

// Kartta gösterilen sayfa ve en son ne zaman değiştiği (çapraz geçiş için)
type View = { page: string; fav: boolean };
function viewAt(f: number): View {
  const sp = last(spaceEvents, f)[1];
  if (sp === "personal") { const e = last(personalPage, f); return { page: e[1], fav: e[2] as boolean }; }
  return { page: sp === "work" ? "ledger" : "longform", fav: false };
}
const VIEW_CACHE: { key: string; since: number; prev: string }[] = [];
(() => {
  let key = "", since = 0, prev = "";
  for (let f = 0; f <= TL.total; f++) {
    const k = viewAt(f).page;
    if (k !== key) { prev = key; key = k; since = f; }
    VIEW_CACHE[f] = { key, since, prev };
  }
})();

// ───────────── İmleç yolu (pencere koordinatları) ─────────────
type Move = { f: number; d: number; x: number; y: number };
const MOVES: Move[] = [
  { f: 0, d: 1, x: 640, y: 430 },
  { f: T + 34, d: 38, x: 92, y: 237 }, // Overnight focaccia
  { f: T + 108, d: 32, x: 144, y: 122 }, // Lisbon tides (favori)
  { f: T + 170, d: 32, x: 96, y: 322 }, // Field Notes
  { f: P + 70, d: 46, x: 101, y: 650 }, // Work
  { f: P + 148, d: 20, x: 133, y: 650 }, // Evening
  { f: P + 202, d: 20, x: 101, y: 650 },
  { f: Q + 2, d: 40, x: 92, y: 237 }, // forge sekmesi
  { f: Q + 52, d: 58, x: 790, y: 330 }, // sağ yarıya sürükle
  { f: DROP + 20, d: 40, x: 700, y: 520 },
  { f: A - 6, d: 30, x: 180, y: 650 }, // Mira AI
];
function cursorAt(f: number) {
  let x = MOVES[0].x, y = MOVES[0].y;
  for (let i = 1; i < MOVES.length; i++) {
    const m = MOVES[i];
    if (f < m.f) break;
    const k = at(f, m.f, m.f + m.d, 0, 1, inOut);
    x = x + (m.x - x) * k; y = y + (m.y - y) * k;
  }
  return { x, y };
}
const CURSOR_ON: [number, number][] = [[T + 20, T + 236], [P + 50, P + 250], [Q - 6, DROP + 64], [A - 14, A + 52]];
const cursorOpacity = (f: number) => Math.max(0, ...CURSOR_ON.map(([a, b]) => Math.min(at(f, a, a + 10), 1 - at(f, b - 10, b))));

// ───────────── Kamera ─────────────
type Cam = { f: number; d: number; ax: number; ay: number; fx: number; fy: number; z: number };
const WIN = { x: 300, y: 150, s: 1.3 }; // pencerenin dünyadaki yeri ve ölçeği
const wx = (x: number) => WIN.x + x * WIN.s, wy = (y: number) => WIN.y + y * WIN.s;
const CAMS: Cam[] = [
  { f: 0, d: 1, ax: 960, ay: 600, fx: wx(500), fy: wy(340), z: 1.0 },
  { f: S.tabs.start - 6, d: 60, ax: 1250, ay: 560, fx: wx(300), fy: wy(330), z: 1.42 },
  { f: S.spaces.start - 4, d: 54, ax: 1215, ay: 560, fx: wx(500), fy: wy(340), z: 0.92 },
  { f: S.split.start - 4, d: 50, ax: 1270, ay: 560, fx: wx(560), fy: wy(340), z: 0.98 },
  { f: S.palette.start + 20, d: 60, ax: 1330, ay: 500, fx: wx(560), fy: wy(260), z: 1.06 },
  { f: S.ai.start, d: 56, ax: 1350, ay: 560, fx: wx(600), fy: wy(340), z: 0.98 },
  { f: S.end.start - 6, d: 50, ax: 960, ay: 600, fx: wx(500), fy: wy(340), z: 0.86 },
];
function camAt(f: number) {
  let c = { ...CAMS[0] };
  for (let i = 1; i < CAMS.length; i++) {
    const m = CAMS[i];
    if (f < m.f) break;
    const k = at(f, m.f, m.f + m.d, 0, 1, inOut);
    c = { ...c, ax: c.ax + (m.ax - c.ax) * k, ay: c.ay + (m.ay - c.ay) * k, fx: c.fx + (m.fx - c.fx) * k, fy: c.fy + (m.fy - c.fy) * k, z: c.z + (m.z - c.z) * k };
  }
  return c;
}

// ───────────── Pencerenin parçaları ─────────────
const html = (s: string) => ({ dangerouslySetInnerHTML: { __html: s } });

const Sidebar: React.FC<{ f: number; view: View; splitOn: boolean; aiOn: boolean }> = ({ f, view, splitOn, aiOn }) => {
  const { from, to, k } = spaceBlend(f);
  const idx = SPACE_IDX[from] + (SPACE_IDX[to] - SPACE_IDX[from]) * k;
  const cur = last(spaceEvents, f)[1];
  const dragging = f >= Q + 50 && f < DROP;
  return (
    <aside className="m-side">
      <div className="m-toolbar">
        <span className="m-lights"><i /><i /><i /></span>
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><rect x="2.5" y="4" width="15" height="12" rx="2.8"/><path d="M7.5 4v12"/></svg>')} />
        <span className="m-flex" />
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M16 10H4.5M9 5.5 4.5 10 9 14.5"/></svg>')} />
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M4 10h11.5M11 5.5l4.5 4.5-4.5 4.5"/></svg>')} />
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M15.6 10.2a5.6 5.6 0 1 1-1.7-4.1M15.6 3.8v3.6H12"/></svg>')} />
      </div>
      <button className="m-address" {...html(`<svg viewBox="0 0 20 20"><rect x="5.2" y="9" width="9.6" height="7.4" rx="1.8"/><path d="M7.3 9V7.1a2.7 2.7 0 0 1 5.4 0V9"/></svg><span>${esc(SITES[view.page].host)}</span>`)} />
      <div className="m-favs">
        {FAVORITES.map((id: string) => <button key={id} className={`m-fav${view.fav && view.page === id ? " on" : ""}`} {...html(fav(id))} />)}
      </div>
      <div className="m-list-view">
        <div className="m-list" style={{ transform: `translateX(${-idx * 33.3333}%)` }}>
          {SPACES.map((sp: any) => {
            const rowOn = (id: string) => (sp.id === "personal" && sp.id === cur ? !view.fav && view.page === id
              : sp.id === "work" ? id === "ledger" || (splitOn && id === "forge") : sp.id === "evening" && id === "longform");
            const row = (id: string, child = false) => (
              <button key={id} className={`m-row${child ? " child" : ""}${rowOn(id) ? " on" : ""}${dragging && id === "forge" ? " dragging" : ""}`}
                {...html(`${fav(id)}<span>${esc(SITES[id].title)}</span>`)} />
            );
            return (
              <div className="m-pane" key={sp.id}>
                <div className="m-space-title" {...html(`${ICONS[sp.icon]}<span>${sp.name}</span>`)} />
                {sp.folder && <div className="m-row muted" {...html(`${ICONS.folder}<span style="color:var(--ink)">${sp.folder.name}</span>`)} />}
                {sp.folder && sp.folder.tabs.map((t: string) => row(t, true))}
                <div className="m-divider" />
                <button className="m-row muted" {...html(`${ICONS.plus}<span>New Tab</span>`)} />
                {sp.tabs.map((t: string) => row(t))}
              </div>
            );
          })}
        </div>
      </div>
      <div className="m-bottom">
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M4 4.5v11M7 4.5v11M10 4.5v11M12.6 5.3l3.4 9.8M3 15.5h14"/></svg>')} />
        <div className="m-spaces">
          {SPACES.map((sp: any) => <button key={sp.id} className={`m-ic${sp.id === cur ? " on" : ""}`} {...html(ICONS[sp.icon])} />)}
        </div>
        <button className={`m-ic${aiOn ? " on" : ""}`}><span className="m-orb" /></button>
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M10 4.5v11M4.5 10h11"/></svg>')} />
      </div>
    </aside>
  );
};

const PageLayer: React.FC<{ id: string; opacity?: number; shift?: number }> = ({ id, opacity = 1, shift = 0 }) => (
  <div className="m-scroll" style={{ opacity, background: "#fff" }}>
    <div className="m-page" style={{ transform: `translateY(${-shift}px)` }} {...html(PAGES[id]())} />
  </div>
);

function paletteRows(text: string) {
  type Row = { sec: string; icon?: string; fav?: string; title: string; sub: string; hint: string };
  const rows: Row[] = [];
  if (!text) return rows;
  if (text === Q2) rows.push({ sec: "Conversion", icon: "⇄", title: "3.1069 mi", sub: "5 km", hint: "Copy" });
  else if (Q2.startsWith(text) && text.length > 1) rows.push({ sec: "Search", icon: "⌕", title: text, sub: "search the web", hint: "Search" });
  if ("spring plan".startsWith(text) || (text.length > 1 && "spring".startsWith(text)))
    rows.push({ sec: "Open tabs", fav: "ledger", title: "Spring plan", sub: "ledger.so", hint: "Switch to Tab" });
  if (text.length >= 2 && "spring".startsWith(text)) rows.push({ sec: "Commands", icon: "◫", title: "Open Split View", sub: "two pages side by side", hint: "" });
  return rows;
}

const MiraWindow: React.FC<{ f: number }> = ({ f }) => {
  const view = viewAt(f);
  const vc = VIEW_CACHE[Math.min(f, VIEW_CACHE.length - 1)];
  const fadeIn = at(f, vc.since, vc.since + 9);
  // Yan yana görünüm
  const splitP = f < DROP ? 0 : f < SPLIT_CLOSE ? at(f, DROP, DROP + 22) : 1 - at(f, SPLIT_CLOSE, SPLIT_CLOSE + 20, 0, 1, inOut);
  const splitOn = splitP > 0.01;
  // Mira AI
  const aiP = at(f, AI_OPEN + 2, AI_OPEN + 26);
  // Komut çubuğu
  const palP = f < PAL_CLOSE ? pop(f, PAL_OPEN, 20) : 1 - at(f, PAL_CLOSE, PAL_CLOSE + 7);
  let text = "";
  if (f >= TYPE1 && f < CLEAR1) text = Q1.slice(0, Math.floor((f - TYPE1) / 3) + 1);
  if (f >= TYPE2) text = Q2.slice(0, Math.floor((f - TYPE2) / 3) + 1);
  const rows = paletteRows(text);
  // Sürükleme
  const c = cursorAt(f);
  const dragging = f >= Q + 50 && f < DROP;
  const mainLeft = 232, mainW = 760;
  const dropOn = dragging && c.x > mainLeft + 40 ? at(f, Q + 70, Q + 82) : f >= DROP ? 1 - at(f, DROP, DROP + 8) : 0;
  const ghostOut = f >= DROP ? at(f, DROP, DROP + 8) : 0;
  const down = CLICKS.some((k) => f >= k - 4 && f < k + 2) || dragging;
  const ping = Math.max(0, ...CLICKS.map((k) => (f >= k && f < k + 16 ? (f - k) / 16 : 0)));
  const toastP = Math.min(at(f, DROP + 6, DROP + 16), 1 - at(f, DROP + 64, DROP + 74));
  // AI sohbeti
  const typed = f >= ASK_TYPE && f < ASK_SEND ? QUESTION.slice(0, Math.floor((f - ASK_TYPE) / 2) + 1) : "";
  const words = SITES.ledger.ai.split(" ");
  const shown = f >= ANSWER ? Math.min(words.length, Math.floor((f - ANSWER) / 2.1) + 1) : 0;
  const shift = f >= A ? at(f, A + 120, end("ai"), 0, 70, inOut) : 0;

  return (
    <div className="mira" style={{ ["--s" as string]: WIN.s, left: WIN.x, top: WIN.y }}>
      <Sidebar f={f} view={view} splitOn={splitOn} aiOn={aiP > 0.5} />
      <div className="m-main">
        <div className={`m-cards${splitOn ? " split" : ""}`}>
          <div className="m-card" style={{ flexGrow: 1 }}>
            {vc.prev && fadeIn < 1 && <PageLayer id={vc.prev} />}
            <PageLayer id={vc.key} opacity={fadeIn} shift={vc.key === "ledger" ? shift : 0} />
            {splitOn && <button className="m-grip" style={{ opacity: splitP }} />}
          </div>
          {splitOn && (
            <div className="m-card focus" style={{ flexGrow: splitP, opacity: Math.min(1, splitP * 1.6), marginLeft: -8 * (1 - splitP) }}>
              <PageLayer id="forge" />
              <button className="m-grip" />
            </div>
          )}
        </div>
        <aside className="m-ai" style={{ width: 290 * aiP, opacity: aiP, marginLeft: -8 * (1 - aiP) }}>
          <header><span className="ai-orb" /><b>Mira AI</b><button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M6 6l8 8M14 6l-8 8"/></svg>')} /></header>
          <div className="ai-thread">
            {f < ASK_SEND && <p className="ai-empty">Ask anything about ledger.so. Answers come from a model running on your Mac.</p>}
            {f >= ASK_SEND && (
              <div className="ai-q" style={{ opacity: at(f, ASK_SEND, ASK_SEND + 8), transform: `translateY(${(1 - pop(f, ASK_SEND, 16)) * 10}px)` }}>{QUESTION}</div>
            )}
            {f >= ASK_SEND + 6 && (
              <div className="ai-a">{words.slice(0, shown).join(" ")}{shown < words.length && <span className="ai-caret" style={{ opacity: Math.floor(f / 8) % 2 ? 0.2 : 1 }} />}</div>
            )}
          </div>
          <div className="ai-field"><span style={{ color: typed ? "var(--ink)" : undefined }}>{typed || "Ask about this page"}</span><i>↑</i></div>
        </aside>
        <div className="m-drop">
          <div className="m-drop-zone" style={{ opacity: dropOn, transform: `scale(${0.97 + 0.03 * dropOn})` }}><span>Open side by side</span></div>
        </div>
      </div>

      {palP > 0.001 && (
        <div className="m-palette" style={{ opacity: Math.min(1, palP), transform: `scale(${0.94 + 0.06 * palP}) translateY(${-10 * (1 - palP)}px)` }}>
          <label className="m-pal-field">
            <span {...html('<svg viewBox="0 0 20 20"><circle cx="8.6" cy="8.6" r="5.4"/><path d="m12.8 12.8 4 4"/></svg>')} style={{ display: "grid" }} />
            <span style={{ flex: 1, fontSize: 16, color: text ? "var(--ink)" : "var(--muted)" }}>
              {text || "Search, enter an address or type a command…"}
              {text && <span style={{ display: "inline-block", width: 2, height: 18, marginLeft: 1, verticalAlign: -3, background: "var(--accent)", opacity: Math.floor(f / 9) % 2 ? 0 : 1 }} />}
            </span>
          </label>
          {rows.length > 0 && (
            <div className="m-pal-list">
              {rows.map((r, i) => (
                <React.Fragment key={r.title + i}>
                  {(i === 0 || rows[i - 1].sec !== r.sec) && <div className="m-pal-sec">{r.sec}</div>}
                  <div className={`m-pal-row${i === 0 ? " on" : ""}`}>
                    <span className="pi" {...html(r.fav ? fav(r.fav) : esc(r.icon))} />
                    <span className="pm"><b>{r.title}</b><small>{r.sub}</small></span>
                    <span className="ph">{r.hint}</span>
                  </div>
                </React.Fragment>
              ))}
            </div>
          )}
        </div>
      )}

      {dragging || ghostOut < 1 && f >= Q + 50 && f < DROP + 10 ? (
        <div className="m-ghost" style={{ left: c.x - 30, top: c.y - 17, opacity: 1 - ghostOut, transform: `rotate(-1.5deg) scale(${1.03 - 0.1 * ghostOut})` }}
          {...html(`${fav("forge")}<span>${esc(SITES.forge.title)}</span>`)} />
      ) : null}

      <div className="m-toast" style={{ opacity: toastP, transform: `translateY(${8 * (1 - toastP)}px)` }}>Opened side by side</div>

      <div className="m-cursor" style={{ opacity: cursorOpacity(f), transform: `translate(${c.x - 6}px, ${c.y - 4}px)` }}>
        {ping > 0 && <div style={{ position: "absolute", left: -12, top: -14, width: 36, height: 36, borderRadius: "50%", background: "color-mix(in srgb, var(--accent) 40%, transparent)", opacity: Math.sin(ping * Math.PI), transform: `scale(${0.3 + ping})` }} />}
        <svg viewBox="0 0 24 24" style={{ transform: `scale(${down ? 0.86 : 1})` }}><path d="M5.5 3.5v15.6l4-3.9 2.7 6.1 2.6-1.1-2.6-6h5.6z" /></svg>
      </div>
    </div>
  );
};

// ───────────── Başlıklar ─────────────
const TITLES: Record<string, string> = {
  tabs: "Tabs on the side.",
  spaces: "A space for every part of the day.",
  split: "Two pages, one window.",
  palette: "One field for everything.",
  ai: "An assistant that stays on your Mac.",
};
const Title: React.FC<{ f: number; k: string; ink: string; muted: string }> = ({ f, k, ink, muted }) => {
  const s = S[k];
  const a = s.start + 14, b = s.start + s.len - 10;
  if (f < a - 2 || f > b + 12) return null;
  const out = at(f, b - 4, b + 10, 0, 1, Easing.in(Easing.cubic));
  const words = TITLES[k].split(" ");
  return (
    <div style={{ position: "absolute", left: 104, top: 0, bottom: 0, width: 410, display: "flex", flexDirection: "column", justifyContent: "center", gap: 18 }}>
      <div style={{ fontSize: 13, fontWeight: 600, letterSpacing: 0.2, color: muted, fontFamily: "-apple-system, sans-serif", opacity: at(f, a, a + 14) * (1 - out) }}>
        {["Sidebar", "Spaces", "Split View", "Command bar", "Mira AI"][["tabs", "spaces", "split", "palette", "ai"].indexOf(k)]}
      </div>
      <h2 style={{ margin: 0, font: `800 60px/0.98 ${display}`, letterSpacing: "-0.035em", color: ink, fontVariationSettings: '"wdth" 86' }}>
        {words.map((w, i) => {
          const p = at(f, a + i * 3, a + i * 3 + 20);
          return (
            <span key={i} style={{ display: "inline-block", overflow: "hidden", verticalAlign: "top", paddingBottom: 6, marginRight: "0.22em" }}>
              <span style={{ display: "inline-block", transform: `translateY(${(1 - p) * 105 - out * 40}%)`, opacity: Math.min(p * 1.4, 1) * (1 - out) }}>{w}</span>
            </span>
          );
        })}
      </h2>
    </div>
  );
};

// ───────────── Masaüstü ─────────────
const MenuBar: React.FC<{ f: number; ink: string }> = ({ f, ink }) => {
  const o = Math.min(at(f, 150, 190), 1 - at(f, S.end.start + 10, S.end.start + 30));
  if (o <= 0) return null;
  return (
    <div style={{ position: "absolute", inset: "0 0 auto", height: 30, display: "flex", alignItems: "center", gap: 22, padding: "0 22px", opacity: o,
      font: "500 14px -apple-system, sans-serif", color: ink, background: "rgba(255,255,255,0.14)", backdropFilter: "blur(20px)", boxShadow: "0 0.5px 0 rgba(0,0,0,0.12)" }}>
      <b style={{ fontWeight: 700 }}>Mira</b>
      {["File", "Edit", "View", "History", "Spaces", "Window", "Help"].map((m) => <span key={m}>{m}</span>)}
      <span style={{ marginLeft: "auto" }}>Thu May 14  9:41</span>
    </div>
  );
};

const Stars: React.FC<{ f: number; o: number }> = ({ f, o }) => (
  <svg width={1920} height={1080} style={{ position: "absolute", inset: 0, opacity: o }}>
    {Array.from({ length: 90 }, (_, i) => {
      const x = (i * 211.7) % 1920, y = (i * 97.3 + i * i * 0.7) % 1080;
      const tw = 0.35 + 0.35 * Math.sin(f / 18 + i * 1.7);
      return <circle key={i} cx={x} cy={y} r={i % 7 ? 1 : 1.8} fill="#cfefff" opacity={tw} />;
    })}
  </svg>
);

// ───────────── Film ─────────────
export const Film: React.FC = () => {
  const f = useCurrentFrame();
  const { vars, dark } = palette(f);
  const night = Math.max(1 - at(f, 112, 176, 0, 1, inOut), at(f, S.end.start + 4, S.end.start + 40, 0, 1, inOut));
  const cam = camAt(f);
  const drift = Math.sin(f / 70) * 0.012;
  const z = cam.z * (1 + drift);
  // Pencere: girişte aşağıdan eğik yükselir, finalde uzaklaşıp kaybolur.
  const rise = at(f, 108, 200, 0, 1, Easing.bezier(0.16, 1, 0.3, 1));
  const leave = at(f, S.end.start, S.end.start + 34, 0, 1, Easing.bezier(0.5, 0, 0.75, 0));
  const rotX = (1 - rise) * 34 + leave * -8;
  const winY = (1 - rise) * 520 + leave * 60;
  const winO = Math.min(1, rise * 1.5) * (1 - leave);
  const rotY = Math.sin(f / 95) * 1.3;

  // Logo ve son kart
  const logoIn = pop(f, 6, 30);
  const logoOut = at(f, 108, 150, 0, 1, Easing.in(Easing.cubic));
  const endIn = (d: number) => at(f, S.end.start + 30 + d, S.end.start + 56 + d);
  const cssVars = Object.fromEntries(Object.entries(vars).map(([k, v]) => [`--${k}`, v]));

  // Müzik, dış ses varken kısılır.
  const voRanges = (TL.scenes as Scene[]).map((s) => [s.vo, s.start + s.len - 14]);
  const musicVol = (fr: number) => {
    let duck = 0;
    for (const [a, b] of voRanges) duck = Math.max(duck, Math.min(at(fr, a - 8, a + 4), 1 - at(fr, b - 4, b + 14)));
    return 0.62 - duck * 0.4;
  };

  return (
    <AbsoluteFill className={`film${dark ? " dark" : ""}`} style={{ ...cssVars, background: `linear-gradient(160deg, var(--bg1), var(--bg2))`, overflow: "hidden" } as React.CSSProperties}>
      <style>{`.film .mira, .film .mira * { transition: none !important; animation: none !important; } .film .m-cursor { transition: none !important; }`}</style>
      {/* Masaüstü ışıkları */}
      <AbsoluteFill style={{ background: "radial-gradient(1200px 700px at 85% 10%, color-mix(in srgb, var(--accent) 16%, transparent), transparent 60%), radial-gradient(900px 600px at 10% 95%, color-mix(in srgb, var(--w2) 70%, white 8%), transparent 70%)" }} />

      {/* Gece: açılış ve kapanış */}
      <AbsoluteFill style={{ opacity: night, background: "radial-gradient(1400px 900px at 50% 40%, #16264a, #0a1122 70%)" }}>
        <Stars f={f} o={1} />
      </AbsoluteFill>

      {/* Dünya: kamera burayı taşır */}
      <AbsoluteFill style={{ perspective: 2600 }}>
        <div style={{
          position: "absolute", inset: 0, transformOrigin: "0 0",
          transform: `translate(${cam.ax}px, ${cam.ay}px) scale(${z}) translate(${-cam.fx}px, ${-cam.fy}px)`,
        }}>
          <div style={{ position: "absolute", inset: 0, transformOrigin: `${wx(500)}px ${wy(340)}px`, transform: `translateY(${winY}px) rotateX(${rotX}deg) rotateY(${rotY}deg)`, opacity: winO }}>
            <MiraWindow f={f} />
          </div>
        </div>
      </AbsoluteFill>

      {Object.keys(TITLES).map((k) => <Title key={k} f={f} k={k} ink={vars.ink} muted={vars.muted} />)}
      <MenuBar f={f} ink={vars.ink} />

      {/* ⌘T tuşları */}
      {f > K - 4 && f < K + 70 && (
        <div style={{ position: "absolute", left: 0, right: 0, top: 0, bottom: 0, display: "flex", alignItems: "center", justifyContent: "center", gap: 16, paddingLeft: 560 }}>
          {["⌘", "T"].map((key, i) => {
            const p = pop(f, K + i * 5, 18), o = 1 - at(f, K + 44, K + 60);
            const press = f > K + 28 + i * 2 && f < K + 38 ? 6 : 0;
            return (
              <div key={key} style={{ width: 120, height: 120, borderRadius: 26, display: "grid", placeItems: "center", font: "500 58px -apple-system, sans-serif",
                color: "var(--ink)", background: "var(--glass)", backdropFilter: "blur(24px) saturate(1.8)",
                boxShadow: `inset 0 0 0 1px rgba(255,255,255,0.35), 0 ${18 - press * 2}px 40px -12px rgba(0,0,0,0.45)`,
                transform: `translateY(${(1 - p) * 40 + press}px) scale(${0.8 + 0.2 * p})`, opacity: Math.min(1, p) * o }}>{key}</div>
            );
          })}
        </div>
      )}

      {/* Logo (açılış) */}
      {f < 160 && (
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", gap: 26, flexDirection: "column", opacity: 1 - logoOut, transform: `translateY(${-logoOut * 120}px) scale(${1 - logoOut * 0.2})` }}>
          <Img src={staticFile("icon-dark.png")} style={{ width: 220, height: 220, transform: `scale(${0.6 + 0.4 * logoIn}) rotate(${(1 - logoIn) * -10}deg)`, opacity: Math.min(1, logoIn * 1.5), filter: "drop-shadow(0 40px 60px rgba(0,0,0,0.5))" }} />
          <div style={{ font: `800 92px/1 ${display}`, letterSpacing: "-0.04em", color: "#eef6ff", overflow: "hidden", paddingBottom: 8 }}>
            <div style={{ transform: `translateY(${(1 - at(f, 26, 52)) * 110}%)` }}>Mira</div>
          </div>
        </AbsoluteFill>
      )}

      {/* Son kart */}
      {f > S.end.start + 20 && (
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", flexDirection: "column", gap: 22 }}>
          <Img src={staticFile("icon-dark.png")} style={{ width: 200, height: 200, opacity: endIn(0), transform: `scale(${0.7 + 0.3 * pop(f, S.end.start + 30, 30)})`, filter: "drop-shadow(0 40px 60px rgba(0,0,0,0.5))" }} />
          <div style={{ font: `800 104px/1 ${display}`, letterSpacing: "-0.04em", color: "#eef6ff", opacity: endIn(6), transform: `translateY(${(1 - endIn(6)) * 30}px)` }}>Mira</div>
          <div style={{ font: "500 30px -apple-system, sans-serif", color: "#a9bdd8", opacity: endIn(16), transform: `translateY(${(1 - endIn(16)) * 20}px)` }}>Free and open source. Made for the Mac.</div>
          <div style={{ marginTop: 18, padding: "14px 26px", borderRadius: 16, font: "600 24px -apple-system, sans-serif", color: "#eef6ff", background: "rgba(255,255,255,0.08)", boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.14)", opacity: endIn(30) }}>
            github.com/unitybtw/mira
          </div>
        </AbsoluteFill>
      )}

      {/* Ses */}
      <Audio src={staticFile("film-music.wav")} volume={musicVol} />
      {(TL.scenes as Scene[]).map((s) => (
        <Sequence key={s.key} from={s.vo}><Audio src={staticFile(`vo-${s.key}.wav`)} volume={1} /></Sequence>
      ))}
      {[...CLICKS, DROP].map((k, i) => (
        <Sequence key={i} from={k}><Audio src={staticFile("click.wav")} volume={0.5} /></Sequence>
      ))}
    </AbsoluteFill>
  );
};
