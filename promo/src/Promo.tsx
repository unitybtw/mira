import React from "react";
import {
  AbsoluteFill, Audio, Img, Easing, interpolate, interpolateColors, spring, staticFile, useCurrentFrame, useVideoConfig,
} from "remotion";
import { loadFont } from "@remotion/google-fonts/BricolageGrotesque";

const { fontFamily: display } = loadFont("normal", { weights: ["600", "800"] });
const ui = "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Helvetica Neue', sans-serif";

export const FPS = 30;
export const DURATION = 900; // 30 sn. 120 BPM: bir vuruş 15 kare, sahneler vuruşlara oturur.

// Sahne sınırları (kare)
const S = { intro: 0, tabs: 90, spaces: 300, split: 480, ai: 600, end: 795 };

// Mira'nın logosundan gelen renkler
const C = {
  night: "#120F24", night2: "#1D1838", rose: "#D6386E", peach: "#FF9C78", violet: "#7A35D0",
  cream: "#F6F1FF", ink: "#1D1A2E",
};

type Layout = "wide" | "tall";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const ease = Easing.bezier(0.22, 1, 0.36, 1);
const at = (f: number, from: number, to: number, a = 0, b = 1) =>
  interpolate(f, [from, to], [a, b], { ...clamp, easing: ease });

// ───────────────────────── Mira yıldızı ─────────────────────────

const MiraMark: React.FC<{ size: number; draw?: number; spin?: number }> = ({ size, draw = 1, spin = 0 }) => {
  const rx = size * 0.5, ry = size * 0.18, cx = size / 2, cy = size / 2;
  const ring = Math.max(2, size * 0.05);
  const len = Math.PI * (3 * (rx + ry) - Math.sqrt((3 * rx + ry) * (rx + 3 * ry)));
  const sphere = size * 0.28;
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} style={{ overflow: "visible" }}>
      <defs>
        <linearGradient id="sph" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFE2BD" /><stop offset="0.45" stopColor={C.peach} /><stop offset="1" stopColor={C.rose} />
        </linearGradient>
        <clipPath id="front"><rect x={-size} y={cy} width={size * 3} height={size} /></clipPath>
        <clipPath id="back"><rect x={-size} y={-size} width={size * 3} height={size + cy} /></clipPath>
      </defs>
      <g transform={`rotate(${-18 + spin} ${cx} ${cy})`}>
        <ellipse cx={cx} cy={cy} rx={rx} ry={ry} fill="none" stroke="#B9AEFF" strokeOpacity={0.5} strokeWidth={ring}
          clipPath="url(#back)" strokeDasharray={len} strokeDashoffset={len * (1 - draw)} />
      </g>
      <circle cx={cx} cy={cy} r={sphere * Math.min(1, draw * 1.4)} fill="url(#sph)" />
      <g transform={`rotate(${-18 + spin} ${cx} ${cy})`}>
        <ellipse cx={cx} cy={cy} rx={rx} ry={ry} fill="none" stroke={C.violet} strokeWidth={ring}
          clipPath="url(#front)" strokeDasharray={len} strokeDashoffset={len * (1 - draw)} />
      </g>
    </svg>
  );
};

// ───────────────────────── Pencere ─────────────────────────

type Tab = { title: string; color: string; letter: string; page: Page };
type Page = { kind: "article" | "board" | "music" | "mail"; heading: string };

const SPACES = [
  { name: "Personal", icon: "✦", from: "#DCDDF5", to: "#E6DAF2", fg: C.ink, accent: "#6E72C9",
    tabs: [
      { title: "The slow art of bread", color: "#E07A3E", letter: "B", page: { kind: "article", heading: "The slow art of bread" } },
      { title: "Weekend playlist", color: "#2FA866", letter: "♪", page: { kind: "music", heading: "Weekend playlist" } },
      { title: "Inbox (3)", color: "#E5484D", letter: "M", page: { kind: "mail", heading: "Inbox" } },
      { title: "Trip to Lisbon", color: "#3B82F6", letter: "L", page: { kind: "article", heading: "Three days in Lisbon" } },
      { title: "Bike shop", color: "#8B5CF6", letter: "S", page: { kind: "board", heading: "Bike shop" } },
    ] as Tab[] },
  { name: "Work", icon: "◆", from: "#D2E2F3", to: "#D3EAEE", fg: C.ink, accent: "#4F7FB5",
    tabs: [
      { title: "Sprint board", color: "#0EA5E9", letter: "S", page: { kind: "board", heading: "Sprint 24" } },
      { title: "Launch plan", color: "#F59E0B", letter: "D", page: { kind: "article", heading: "Launch plan" } },
      { title: "Team chat", color: "#7C3AED", letter: "C", page: { kind: "mail", heading: "#design" } },
      { title: "Q3 numbers", color: "#10B981", letter: "Q", page: { kind: "board", heading: "Q3 numbers" } },
    ] as Tab[] },
  { name: "Night", icon: "☾", from: "#2A2B37", to: "#34354A", fg: "#F2F1F8", accent: "#B9AEFF",
    tabs: [
      { title: "Film club", color: "#EF4444", letter: "F", page: { kind: "article", heading: "Film club: Paris, Texas" } },
      { title: "Night radio", color: "#22C55E", letter: "♪", page: { kind: "music", heading: "Night radio" } },
      { title: "Long read", color: "#F97316", letter: "R", page: { kind: "article", heading: "Why we look up" } },
    ] as Tab[] },
];

const Favicon: React.FC<{ color: string; letter: string; size?: number }> = ({ color, letter, size = 18 }) => (
  <div style={{ width: size, height: size, borderRadius: size * 0.28, background: color, color: "white", flex: "none",
    display: "grid", placeItems: "center", fontSize: size * 0.58, fontWeight: 700, fontFamily: ui }}>{letter}</div>
);

const Bar: React.FC<{ w: number | string; h?: number; o?: number; c?: string; r?: number }> = ({ w, h = 10, o = 0.12, c = C.ink, r = 5 }) => (
  <div style={{ width: w, height: h, borderRadius: r, background: c, opacity: o }} />
);

const PageView: React.FC<{ page: Page; tab: Tab; reveal?: number }> = ({ page, tab, reveal = 1 }) => {
  const lines = [100, 96, 92, 98, 70];
  return (
    <div style={{ position: "absolute", inset: 0, background: "white", padding: 36, fontFamily: ui, color: C.ink, overflow: "hidden" }}>
      <div style={{ display: "flex", alignItems: "center", gap: 10, marginBottom: 26, opacity: 0.85 }}>
        <Favicon color={tab.color} letter={tab.letter} size={22} />
        <Bar w={110} h={9} o={0.18} />
        <div style={{ flex: 1 }} />
        <Bar w={60} h={9} o={0.1} /><Bar w={60} h={9} o={0.1} />
      </div>
      <div style={{ fontFamily: display, fontWeight: 800, fontSize: 40, lineHeight: 1.05, letterSpacing: -0.5, marginBottom: 18,
        opacity: reveal, transform: `translateY(${(1 - reveal) * 12}px)` }}>{page.heading}</div>
      {page.kind === "article" && (
        <>
          <div style={{ height: 170, borderRadius: 14, marginBottom: 20,
            background: `linear-gradient(135deg, ${tab.color}33, ${tab.color}88)` }} />
          <div style={{ display: "flex", flexDirection: "column", gap: 11 }}>
            {lines.map((w, i) => <Bar key={i} w={`${w}%`} o={0.1} />)}
          </div>
        </>
      )}
      {page.kind === "board" && (
        <div style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: 14 }}>
          {[0, 1, 2].map((col) => (
            <div key={col} style={{ background: "#F3F2F8", borderRadius: 12, padding: 12, display: "flex", flexDirection: "column", gap: 10 }}>
              <Bar w="50%" h={8} o={0.25} />
              {[0, 1, 2].slice(0, 3 - (col % 2)).map((r) => (
                <div key={r} style={{ background: "white", borderRadius: 9, padding: 10, display: "flex", flexDirection: "column", gap: 7,
                  boxShadow: "0 1px 2px rgba(29,26,46,.08)" }}>
                  <Bar w="85%" h={8} o={0.16} /><Bar w="55%" h={8} o={0.1} />
                  <div style={{ width: 34, height: 6, borderRadius: 3, background: [tab.color, "#F59E0B", "#10B981"][r] }} />
                </div>
              ))}
            </div>
          ))}
        </div>
      )}
      {page.kind === "music" && (
        <div style={{ display: "flex", flexDirection: "column", gap: 12 }}>
          {[0, 1, 2, 3, 4].map((i) => (
            <div key={i} style={{ display: "flex", alignItems: "center", gap: 14 }}>
              <div style={{ width: 46, height: 46, borderRadius: 8, background: `hsl(${(i * 53 + 140) % 360} 55% 62%)` }} />
              <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 7 }}><Bar w="60%" o={0.18} /><Bar w="35%" o={0.1} /></div>
              <Bar w={34} h={8} o={0.1} />
            </div>
          ))}
        </div>
      )}
      {page.kind === "mail" && (
        <div style={{ display: "flex", flexDirection: "column" }}>
          {[0, 1, 2, 3, 4, 5].map((i) => (
            <div key={i} style={{ display: "flex", alignItems: "center", gap: 12, padding: "12px 0", borderBottom: "1px solid #EEEDF3" }}>
              <div style={{ width: 8, height: 8, borderRadius: 4, background: i < 3 ? tab.color : "transparent" }} />
              <div style={{ width: 30, height: 30, borderRadius: 15, background: `hsl(${i * 70} 45% 75%)` }} />
              <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 6 }}><Bar w="40%" o={i < 3 ? 0.3 : 0.15} /><Bar w="75%" o={0.08} /></div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
};

const TabRow: React.FC<{ tab: Tab; selected: boolean; fg: string; dark: boolean; y: number; lift?: number; opacity?: number }> =
  ({ tab, selected, fg, dark, y, lift = 0, opacity = 1 }) => (
    <div style={{
      position: "absolute", left: 10, right: 10, top: y, height: 38, borderRadius: 10, display: "flex", alignItems: "center",
      gap: 10, padding: "0 10px", fontFamily: ui, fontSize: 15, color: fg, opacity,
      background: selected ? (dark ? "rgba(255,255,255,.18)" : "rgba(255,255,255,.92)") : "transparent",
      boxShadow: lift > 0 ? `0 ${14 * lift}px ${30 * lift}px -10px rgba(20,16,40,${0.45 * lift})` : selected ? "0 1px 2px rgba(0,0,0,.08)" : "none",
      transform: `scale(${1 + lift * 0.04})`, zIndex: lift > 0 ? 5 : 1,
    }}>
      <Favicon color={tab.color} letter={tab.letter} />
      <span style={{ whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{tab.title}</span>
    </div>
  );

// ───────────────────────── Film ─────────────────────────

export const Promo: React.FC<{ layout: Layout }> = ({ layout }) => {
  const f = useCurrentFrame();
  const { fps, width, height } = useVideoConfig();
  const wide = layout === "wide";

  // Pencere ölçüleri
  const winW = wide ? 1120 : 900, winH = wide ? 720 : 900, side = 250;
  const winX = wide ? width - winW - 110 : (width - winW) / 2;
  const winY = wide ? (height - winH) / 2 + 10 : 820;
  const zoom = wide ? 1 : 1.15; // telefonda okunabilsin diye dikeyde pencere büyütülür

  // ── Alan seçimi: 300'den sonra Work, 390'dan sonra Night; split ve AI için Personal'a dönülür.
  const spaceT1 = at(f, S.spaces + 30, S.spaces + 52); // Personal → Work
  const spaceT2 = at(f, S.spaces + 110, S.spaces + 132); // Work → Night
  const spaceT3 = at(f, S.split - 12, S.split + 8); // Night → Personal
  const spaceIndex = f < S.spaces + 41 ? 0 : f < S.spaces + 121 ? 1 : f < S.split - 2 ? 2 : 0;
  const space = SPACES[spaceIndex];
  const mix = (k: "from" | "to" | "fg") =>
    interpolateColors(spaceT3, [0, 1], [
      interpolateColors(spaceT2, [0, 1], [interpolateColors(spaceT1, [0, 1], [SPACES[0][k], SPACES[1][k]]), SPACES[2][k]]),
      SPACES[0][k],
    ]);
  const bgFrom = mix("from"), bgTo = mix("to"), fg = mix("fg");
  const dark = spaceIndex === 2 && spaceT3 < 0.5;
  // Alan değişirken sekme listesi yana kayar
  const slide = (t: number) => (t > 0 && t < 1 ? Math.sin(t * Math.PI) : 0);
  const listShift = (spaceT1 > 0 && spaceT1 < 1 ? (spaceT1 < 0.5 ? -spaceT1 : 1 - spaceT1) : 0)
    + (spaceT2 > 0 && spaceT2 < 1 ? (spaceT2 < 0.5 ? -spaceT2 : 1 - spaceT2) : 0)
    + (spaceT3 > 0 && spaceT3 < 1 ? (spaceT3 < 0.5 ? spaceT3 : spaceT3 - 1) : 0);
  const listFade = 1 - 0.9 * Math.max(slide(spaceT1), slide(spaceT2), slide(spaceT3));

  // ── Sekmelerin sırası: Personal alanında 3. sekme (Inbox) tutulup en üste taşınır.
  const personal = SPACES[0].tabs;
  const dragT = at(f, S.tabs + 120, S.tabs + 160);
  const dragLift = at(f, S.tabs + 108, S.tabs + 122) - at(f, S.tabs + 160, S.tabs + 176);
  const reordered = dragT >= 1;
  const order = reordered ? [2, 0, 1, 3, 4] : [0, 1, 2, 3, 4];
  const rowH = 44, listTop = 128;

  // Seçili sekme
  let selected = spaceIndex === 0 ? (f < S.tabs + 70 ? 0 : 2) : 0;
  if (spaceIndex === 0 && f >= S.split) selected = 0;
  const shownTabs = space.tabs;
  const selTab = shownTabs[Math.min(selected, shownTabs.length - 1)];

  // ── Pencere girişi
  const winIn = spring({ frame: f - (S.tabs - 18), fps, config: { damping: 18, mass: 0.9 } });
  const winOut = at(f, S.end - 6, S.end + 14);
  const tabsIn = (i: number) => at(f, S.tabs + 6 + i * 6, S.tabs + 22 + i * 6);

  // ── Bölünmüş görünüm: Weekend playlist sekmesi sayfaya sürüklenir
  const splitDrag = at(f, S.split + 14, S.split + 48);
  const splitOpen = spring({ frame: f - (S.split + 48), fps, config: { damping: 20 } });
  const splitClose = at(f, S.ai - 8, S.ai + 10);
  const splitAmount = f < S.split + 48 ? 0 : splitOpen * (1 - splitClose);
  const ghost = f >= S.split + 10 && f < S.split + 52;

  // ── Mira AI paneli
  const aiOpen = spring({ frame: f - (S.ai + 6), fps, config: { damping: 19 } }) * (1 - at(f, S.end - 10, S.end + 4));
  const aiW = 340 * aiOpen;
  const typed = "Summarize this page";
  const typedN = Math.round(at(f, S.ai + 28, S.ai + 52, 0, typed.length));
  const sent = f >= S.ai + 60;
  const answer = ["A long, slow rise builds flavor.", "Keep the dough at 24 °C.", "Bake in a hot pot, lid on, then off."];
  const answerChars = Math.max(0, Math.round((f - (S.ai + 78)) * 2.2));
  const thinking = f >= S.ai + 62 && f < S.ai + 80;

  // ── Başlıklar
  type Line = { from: number; to: number; title: string; sub?: string };
  const lines: Line[] = [
    { from: S.tabs + 10, to: S.spaces - 6, title: "Your tabs live\non the side.", sub: "The page gets the rest of the screen." },
    { from: S.spaces + 6, to: S.split - 8, title: "A space for\nevery part\nof your day.", sub: "Each with its own tabs and colors." },
    { from: S.split + 4, to: S.ai - 6, title: "Two pages,\nside by side.", sub: "Drag a tab onto the page." },
    { from: S.ai + 6, to: S.end - 6, title: "Mira AI runs\non your Mac.", sub: "Summaries and answers that never leave it." },
  ];

  const music = staticFile("music.wav");

  // ── Giriş ve kapanış sahneleri
  const introDraw = at(f, 6, 46);
  const introOut = at(f, S.tabs - 20, S.tabs - 2);
  const endIn = at(f, S.end + 4, S.end + 30);

  const winScale = (0.92 + 0.08 * winIn) * zoom;
  const winOpacity = Math.min(winIn, 1 - winOut);

  return (
    <AbsoluteFill style={{ background: `radial-gradient(120% 90% at 30% 20%, ${C.night2}, ${C.night} 70%)`, overflow: "hidden" }}>
      <Audio src={music} />
      <Stars f={f} w={width} h={height} />

      {/* Giriş: Mira yıldızı çizilir */}
      {f < S.tabs && (
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", opacity: 1 - introOut,
          transform: `scale(${1 + introOut * 0.08})` }}>
          <MiraMark size={wide ? 300 : 380} draw={introDraw} spin={at(f, 0, 90, -20, 0)} />
          <div style={{ fontFamily: display, fontWeight: 800, color: C.cream, fontSize: wide ? 96 : 120, letterSpacing: -2,
            marginTop: 24, opacity: at(f, 34, 56), transform: `translateY(${(1 - at(f, 34, 60)) * 24}px)` }}>Mira</div>
        </AbsoluteFill>
      )}

      {/* Başlıklar */}
      {lines.map((l, i) => {
        const inT = at(f, l.from, l.from + 18), outT = at(f, l.to - 12, l.to);
        if (f < l.from - 1 || f > l.to + 1) return null;
        const o = inT * (1 - outT);
        return (
          <div key={i} style={{
            position: "absolute", left: wide ? 110 : 70, right: wide ? undefined : 70, top: wide ? 330 : 250, width: wide ? 560 : undefined,
            opacity: o, transform: `translateY(${(1 - inT) * 30 - outT * 16}px)`,
          }}>
            <div style={{ fontFamily: display, fontWeight: 800, color: C.cream, fontSize: wide ? 76 : 96, lineHeight: 0.98,
              letterSpacing: -1.5, whiteSpace: "pre-line" }}>{l.title}</div>
            {l.sub && <div style={{ fontFamily: ui, color: C.cream, opacity: 0.68, fontSize: wide ? 28 : 36, marginTop: 26, lineHeight: 1.3 }}>{l.sub}</div>}
          </div>
        );
      })}

      {/* Pencere */}
      {f >= S.tabs - 18 && f < S.end + 16 && (
        <div style={{
          position: "absolute", left: winX, top: winY, width: winW, height: winH, borderRadius: 18, overflow: "hidden",
          background: `linear-gradient(135deg, ${bgFrom}, ${bgTo})`, opacity: winOpacity,
          transform: `translateY(${(1 - winIn) * 80}px) scale(${winScale})`,
          boxShadow: "0 0 0 1px rgba(255,255,255,.08), 0 50px 120px -30px rgba(0,0,0,.7)",
        }}>
          {/* Kenar çubuğu */}
          <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: side }}>
            <div style={{ position: "absolute", left: 18, top: 18, display: "flex", gap: 8 }}>
              {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => <div key={c} style={{ width: 12, height: 12, borderRadius: 6, background: c }} />)}
            </div>
            <div style={{ position: "absolute", left: 12, right: 12, top: 46, height: 34, borderRadius: 10,
              background: dark ? "rgba(255,255,255,.1)" : "rgba(0,0,0,.05)", display: "flex", alignItems: "center", padding: "0 12px",
              fontFamily: ui, fontSize: 13, color: fg, opacity: 0.75 }}>
              {selTab.title.toLowerCase().replace(/[^a-z]+/g, "").slice(0, 12)}.com
            </div>
            <div style={{ position: "absolute", left: 22, top: 96, fontFamily: ui, fontSize: 13, fontWeight: 600, color: fg, opacity: 0.7 * listFade,
              transform: `translateX(${listShift * 120}px)` }}>
              {space.icon}  {space.name}
            </div>
            <div style={{ position: "absolute", left: 0, right: 0, top: 0, bottom: 60, transform: `translateX(${listShift * 120}px)`, opacity: listFade }}>
              {spaceIndex === 0
                ? personal.map((t, i) => {
                    // Sürüklenen sekme (2) yukarı taşınır; diğerleri yer açar.
                    const pos = order.indexOf(i);
                    let y = listTop + pos * rowH;
                    if (!reordered && dragLift > 0) {
                      if (i === 2) y = listTop + interpolate(dragT, [0, 1], [2, 0]) * rowH;
                      else if (i < 2) y = listTop + (i + dragT) * rowH;
                    }
                    const isGhost = ghost && i === 1;
                    return <TabRow key={t.title} tab={t} selected={i === selected} fg={fg} dark={dark} y={y}
                      lift={i === 2 ? Math.max(0, dragLift) : 0} opacity={tabsIn(pos) * (isGhost ? 0.35 : 1)} />;
                  })
                : shownTabs.map((t, i) => <TabRow key={t.title} tab={t} selected={i === 0} fg={fg} dark={dark} y={listTop + i * rowH} />)}
            </div>
            <div style={{ position: "absolute", bottom: 18, left: 0, right: 0, display: "flex", justifyContent: "center", gap: 14 }}>
              {SPACES.map((s, i) => (
                <div key={s.name} style={{ width: 28, height: 28, borderRadius: 8, display: "grid", placeItems: "center", fontSize: 14,
                  color: fg, background: i === spaceIndex ? (dark ? "rgba(255,255,255,.18)" : "rgba(255,255,255,.85)") : "transparent" }}>{s.icon}</div>
              ))}
            </div>
          </div>

          {/* Sayfa kartı(ları) */}
          <div style={{ position: "absolute", left: side, top: 8, bottom: 8, right: 8 + aiW + (aiW > 1 ? 8 : 0), display: "flex", gap: 8 }}>
            <div style={{ position: "relative", flex: 1, borderRadius: 12, overflow: "hidden", boxShadow: "0 1px 3px rgba(0,0,0,.12)" }}>
              <PageView key={selTab.title} page={selTab.page} tab={selTab} reveal={at(f, S.tabs + 70, S.tabs + 86) || 1} />
            </div>
            {splitAmount > 0.01 && (
              <div style={{ position: "relative", flex: splitAmount, borderRadius: 12, overflow: "hidden", boxShadow: "0 1px 3px rgba(0,0,0,.12)",
                opacity: Math.min(1, splitAmount * 1.5) }}>
                <PageView page={personal[1].page} tab={personal[1]} />
              </div>
            )}
            {/* Sürüklenirken sayfanın sağ yarısında bırakma önizlemesi */}
            {ghost && splitDrag > 0.6 && (
              <div style={{ position: "absolute", right: 0, top: 0, bottom: 0, width: "50%", borderRadius: 12,
                background: `${SPACES[0].accent}33`, border: `2px solid ${SPACES[0].accent}` , opacity: at(f, S.split + 34, S.split + 44) }} />
            )}
          </div>

          {/* Sürüklenen sekme */}
          {ghost && (
            <div style={{ position: "absolute", width: 220,
              left: interpolate(splitDrag, [0, 1], [10, side + (winW - side) * 0.62]),
              top: interpolate(splitDrag, [0, 1], [listTop + rowH, winH * 0.42]) }}>
              <TabRow tab={personal[1]} selected fg={C.ink} dark={false} y={0} lift={1} />
            </div>
          )}

          {/* Mira AI paneli */}
          {aiW > 1 && (
            <div style={{ position: "absolute", right: 8, top: 8, bottom: 8, width: aiW - 8, borderRadius: 12, overflow: "hidden",
              background: "rgba(255,255,255,.94)", fontFamily: ui, color: C.ink, boxShadow: "0 1px 3px rgba(0,0,0,.12)" }}>
              <div style={{ width: 332, padding: 18 }}>
                <div style={{ display: "flex", alignItems: "center", gap: 10, fontWeight: 600, fontSize: 15 }}>
                  <MiraMark size={26} spin={thinking ? (f * 9) % 360 : 0} /> Mira AI
                </div>
                {sent && (
                  <div style={{ display: "flex", justifyContent: "flex-end", marginTop: 26 }}>
                    <div style={{ background: C.rose, color: "white", borderRadius: "16px 16px 5px 16px", padding: "9px 14px", fontSize: 14 }}>{typed}</div>
                  </div>
                )}
                {f >= S.ai + 62 && (
                  <div style={{ display: "flex", gap: 10, marginTop: 18 }}>
                    <div style={{ flex: "none" }}><MiraMark size={22} spin={thinking ? (f * 9) % 360 : 0} /></div>
                    <div style={{ fontSize: 14, lineHeight: 1.45, display: "flex", flexDirection: "column", gap: 8 }}>
                      {thinking ? <span style={{ opacity: 0.5 }}>Reading the page…</span> :
                        answer.map((a, i) => {
                          const start = answer.slice(0, i).join("").length;
                          const shown = a.slice(0, Math.max(0, answerChars - start));
                          return shown ? <div key={i}>• {shown}</div> : null;
                        })}
                    </div>
                  </div>
                )}
              </div>
              <div style={{ position: "absolute", left: 14, right: 14, bottom: 14, height: 42, borderRadius: 21, background: "#F1F0F6",
                display: "flex", alignItems: "center", padding: "0 6px 0 16px", fontSize: 14 }}>
                <span style={{ flex: 1, opacity: sent || typedN ? 1 : 0.45, whiteSpace: "nowrap", overflow: "hidden" }}>
                  {sent ? "" : typedN ? typed.slice(0, typedN) : "Ask about this page"}
                  {!sent && typedN > 0 && f % 16 < 9 && <span style={{ opacity: 0.6 }}>|</span>}
                </span>
                <div style={{ width: 30, height: 30, borderRadius: 15, background: typedN > 0 && !sent ? C.rose : "#DDDBE6",
                  color: "white", display: "grid", placeItems: "center", fontSize: 15, fontWeight: 700 }}>↑</div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* Kapanış */}
      {f >= S.end && (
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", opacity: endIn }}>
          <Img src={staticFile("icon.png")} style={{ width: wide ? 200 : 260, height: wide ? 200 : 260,
            transform: `scale(${0.85 + 0.15 * spring({ frame: f - S.end - 4, fps, config: { damping: 14 } })})` }} />
          <div style={{ fontFamily: display, fontWeight: 800, color: C.cream, fontSize: wide ? 110 : 130, letterSpacing: -2, marginTop: 18 }}>Mira</div>
          <div style={{ fontFamily: ui, color: C.cream, opacity: 0.7, fontSize: wide ? 32 : 40, marginTop: 6 }}>A browser for the Mac</div>
          <div style={{ fontFamily: ui, fontWeight: 600, color: C.night, background: C.cream, borderRadius: 999,
            padding: wide ? "14px 30px" : "18px 38px", fontSize: wide ? 24 : 32, marginTop: 40,
            opacity: at(f, S.end + 26, S.end + 44), transform: `translateY(${(1 - at(f, S.end + 26, S.end + 48)) * 14}px)` }}>Free for Apple silicon Macs</div>
        </AbsoluteFill>
      )}
    </AbsoluteFill>
  );
};

// Gece göğündeki yıldızlar: sabit konumlu, yavaşça parıldayan noktalar.
const Stars: React.FC<{ f: number; w: number; h: number }> = ({ f, w, h }) => {
  const stars = React.useMemo(() => {
    let seed = 7;
    const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    return Array.from({ length: 70 }, () => ({ x: rnd() * w, y: rnd() * h, r: 0.6 + rnd() * 1.6, p: rnd() * 6.28 }));
  }, [w, h]);
  return (
    <svg width={w} height={h} style={{ position: "absolute", inset: 0 }}>
      {stars.map((s, i) => (
        <circle key={i} cx={s.x} cy={s.y} r={s.r} fill="#E9E4FF" opacity={0.25 + 0.35 * (0.5 + 0.5 * Math.sin(f / 18 + s.p))} />
      ))}
    </svg>
  );
};
