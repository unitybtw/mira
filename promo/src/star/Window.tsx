// @ts-nocheck
// Filmdeki Mira penceresi: 1000×680 ölçüsünde, her şeyi dışarıdan verilen değerlerle çizer.
import React from "react";
import "../film/mira.css";
import * as D from "../film/data";
const { ICONS, PAGES, esc } = D;

export const SITES = {
  ...D.SITES,
  mira: { host: "fieldnotes.example", title: "Watching Mira fade", fav: ["#141b33", "#ffb04a", "✦"] },
  tonight: { host: "ledger.example", title: "Tonight's list", fav: ["#0b7a68", "#fff", "✓"] },
};
const fav = (id) => { const [bg, fg, g] = SITES[id].fav; return `<span class="fav" style="background:${bg};color:${fg}">${esc(g)}</span>`; };
const html = (s) => ({ dangerouslySetInnerHTML: { __html: s } });

const CURVE = "M0 122 C22 120 30 30 52 28 C80 26 104 104 176 122 C200 124 208 40 232 36 C262 32 290 106 372 122 L400 118";
const miraPage = (draw = 1) => `
  <div class="pg"><div class="pg-nav"><b>Field Notes</b><span>Sky guide</span><span>Gear</span><span>About</span></div>
  <div class="pg-pad fn">
    <h1>Watching Mira fade</h1><p class="by">A star you can see, and then can't</p>
    <svg viewBox="-6 6 412 140" style="width:100%;height:auto;display:block;margin:0 0 20px;stroke:none;font:600 12px -apple-system">
      <path d="M0 128 H400" stroke="#d5d8de" fill="none"/>
      <path d="${CURVE}" pathLength="1" stroke-dasharray="1" stroke-dashoffset="${1 - draw}" stroke="#ff5a1f" stroke-width="4" stroke-linecap="round" fill="none"/>
      <circle cx="52" cy="28" r="6" fill="#ff5a1f" opacity="${draw > 0.2 ? 1 : 0}"/><circle cx="232" cy="36" r="6" fill="#ff5a1f" opacity="${draw > 0.62 ? 1 : 0}"/>
      <text x="64" y="24" fill="#333" opacity="${draw > 0.2 ? 1 : 0}">brightest</text><text x="112" y="144" fill="#333" opacity="${draw > 0.62 ? 1 : 0}">332 days apart</text>
    </svg>
    <p>At its brightest you can find Mira with your own eyes. A few months later you need a telescope to see the same star.</p>
    <p>It climbs quickly and sinks slowly, and no two peaks are the same height. That's what makes people keep looking.</p>
    <p>To find it, wait for a clear winter evening and look for Cetus, low in the south.</p>
  </div></div>`;
const tonightPage = () => `
  <div class="pg"><div class="pg-pad lg"><h1>Tonight</h1><p class="sub">Clear skies after 22:00</p>
    ${[["Charge the camera", 1], ["Find a dark spot", 1], ["Look for Cetus, low in the south", 0], ["Compare with last week's photo", 0], ["Write down the brightness", 0], ["Tea", 0]]
      .map(([t, d]) => `<div class="task${d ? " done" : ""}"><i>✓</i>${t}</div>`).join("")}
  </div></div>`;
export const pageHTML = (id, draw) => (id === "mira" ? miraPage(draw) : id === "tonight" ? tonightPage() : PAGES[id]());

export const SPACES = [
  { id: "personal", name: "Personal", icon: "sparkle", folder: { name: "Sky", tabs: ["mira", "tonight"] }, tabs: ["crumb", "tide"] },
  { id: "work", name: "Work", icon: "briefcase", folder: { name: "Mira", tabs: ["forge"] }, tabs: ["ledger", "cal"] },
  { id: "evening", name: "Evening", icon: "moon", folder: null, tabs: ["longform", "fm"] },
];
const FAVS = ["post", "cal", "tide", "fm"];

const Page = ({ id, draw, shift = 0 }) => (
  <div className="m-scroll" style={{ background: "#fff" }}><div className="m-page" style={{ height: "100%", transform: `translateY(${-shift}px)` }} {...html(pageHTML(id, draw))} /></div>
);

/* tint: [w1, w2, ink, muted, accent]; idx: alan konumu (0 ile 2 arası, ara değer kayar) */
export const vars = ([w1, w2, ink, muted, accent]) => ({
  "--w1": w1, "--w2": w2, "--ink": ink, "--muted": muted, "--accent": accent,
  "--fill": "rgba(20,8,50,0.075)", "--sel": "#fff", "--line": "rgba(20,8,50,0.12)", "--glass": "rgba(255,255,255,0.8)",
});

export const Sidebar = ({ idx, page, host, press = -1, dragging, split }) => {
  const cur = Math.round(idx);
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
      <button className="m-address" {...html(`<svg viewBox="0 0 20 20"><rect x="5.2" y="9" width="9.6" height="7.4" rx="1.8"/><path d="M7.3 9V7.1a2.7 2.7 0 0 1 5.4 0V9"/></svg><span>${host || SITES[page].host}</span>`)} />
      <div className="m-favs">{FAVS.map((id) => <button key={id} className="m-fav" {...html(fav(id))} />)}</div>
      <div className="m-list-view"><div className="m-list" style={{ transform: `translateX(${-idx * 33.3333}%)` }}>
        {SPACES.map((sp) => {
          const row = (id, child) => (
            <button key={id} className={`m-row${child ? " child" : ""}${id === page || (split && id === "tonight") ? " on" : ""}${dragging === id ? " dragging" : ""}`} {...html(`${fav(id)}<span>${esc(SITES[id].title)}</span>`)} />
          );
          return (
            <div className="m-pane" key={sp.id}>
              <div className="m-space-title" {...html(`${ICONS[sp.icon]}<span>${sp.name}</span>`)} />
              {sp.folder && <div className="m-row muted" {...html(`${ICONS.folder}<span style="color:var(--ink)">${sp.folder.name}</span>`)} />}
              {sp.folder && sp.folder.tabs.map((t) => row(t, true))}
              <div className="m-divider" />
              <button className="m-row muted" {...html(`${ICONS.plus}<span>New Tab</span>`)} />
              {sp.tabs.map((t) => row(t))}
            </div>
          );
        })}
      </div></div>
      <div className="m-bottom">
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M4 4.5v11M7 4.5v11M10 4.5v11M12.6 5.3l3.4 9.8M3 15.5h14"/></svg>')} />
        <div className="m-spaces">{SPACES.map((sp, i) => <button key={sp.id} className={`m-ic${i === cur ? " on" : ""}`} style={{ transform: `scale(${press === i ? 0.82 : 1})` }} {...html(ICONS[sp.icon])} />)}</div>
        <button className="m-ic"><span className="m-orb" /></button>
        <button className="m-ic" {...html('<svg viewBox="0 0 20 20"><path d="M10 4.5v11M4.5 10h11"/></svg>')} />
      </div>
    </aside>
  );
};

export const Cursor = ({ x, y, down, ping, o = 1 }) => (
  <div className="m-cursor" style={{ opacity: o, transform: `translate(${x - 6}px, ${y - 4}px)` }}>
    {ping > 0 && ping < 1 && <div style={{ position: "absolute", left: -12, top: -14, width: 36, height: 36, borderRadius: "50%", background: "color-mix(in srgb, var(--accent) 45%, transparent)", opacity: Math.sin(ping * Math.PI), transform: `scale(${0.3 + ping * 1.2})` }} />}
    <svg viewBox="0 0 24 24" style={{ transform: `scale(${down ? 0.84 : 1})` }}><path d="M5.5 3.5v15.6l4-3.9 2.7 6.1 2.6-1.1-2.6-6h5.6z" /></svg>
  </div>
);

export const MiraWindow = ({ tint, idx, page, prev, mixPage = 1, draw = 1, split = 0, drop = 0, ghost, cursor, press, dragging, style }) => (
  <div className="mira" style={{ ...vars(tint), "--s": 1, ...style }}>
    <Sidebar idx={idx} page={page} press={press} dragging={dragging} split={split > 0.5} />
    <div className="m-main">
      <div className={`m-cards${split > 0 ? " split" : ""}`}>
        <div className="m-card" style={{ flexGrow: 1 }}>
          {prev && mixPage < 1 && <Page id={prev} draw={1} />}
          <div style={{ position: "absolute", inset: 0, transform: `translateY(${(1 - mixPage) * 100}%)` }}><Page id={page} draw={draw} /></div>
        </div>
        {split > 0 && <div className="m-card focus" style={{ flexGrow: split, opacity: Math.min(1, split * 1.8), marginLeft: -8 * (1 - split) }}><Page id="tonight" /></div>}
      </div>
      <div className="m-drop"><div className="m-drop-zone" style={{ opacity: drop, transform: `scale(${0.95 + 0.05 * drop})` }}><span>Open side by side</span></div></div>
    </div>
    {ghost && <div className="m-ghost" style={{ left: ghost.x - 30, top: ghost.y - 17, opacity: ghost.o, transform: `rotate(${ghost.r}deg) scale(1.06)` }} {...html(`${fav("tonight")}<span>${esc(SITES.tonight.title)}</span>`)} />}
    {cursor && <Cursor {...cursor} />}
  </div>
);
