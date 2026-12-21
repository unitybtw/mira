// Mira sitesi: Mira penceresinin çalışan kopyası ve kaydırmayla ilerleyen tur.
(() => {
  "use strict";

  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;

  const ICONS = {
    sparkle: '<svg viewBox="0 0 20 20"><path class="fill" d="M10 2.8c.55 3.7 2.5 5.65 6.2 6.2-3.7.55-5.65 2.5-6.2 6.2-.55-3.7-2.5-5.65-6.2-6.2 3.7-.55 5.65-2.5 6.2-6.2z"/></svg>',
    briefcase: '<svg viewBox="0 0 20 20"><rect x="3" y="6.5" width="14" height="9.5" rx="2"/><path d="M7.5 6.5V5.2c0-.7.5-1.2 1.2-1.2h2.6c.7 0 1.2.5 1.2 1.2v1.3M3 10.5h14"/></svg>',
    moon: '<svg viewBox="0 0 20 20"><path d="M15.8 12.4A6.4 6.4 0 0 1 7.6 4.2a6.4 6.4 0 1 0 8.2 8.2z"/></svg>',
    folder: '<svg viewBox="0 0 20 20"><path d="M2.8 6.2c0-1 .8-1.7 1.7-1.7h3.2l1.6 1.8h6.2c1 0 1.7.8 1.7 1.7v6.3c0 1-.8 1.7-1.7 1.7H4.5c-1 0-1.7-.8-1.7-1.7z"/></svg>',
    plus: '<svg viewBox="0 0 20 20"><path d="M10 5v10M5 10h10"/></svg>',
  };

  // Uydurma siteler. Hiçbiri gerçek bir siteyi taklit etmez.
  const SITES = {
    fieldnotes: { host: "fieldnotes.blog", title: "Saturn is up all night this month", fav: ["#141b33", "#ffd68a", "✦"],
      ai: "Saturn rises in the east around sunset this month and stays up until dawn. Look for a steady, pale yellow point that doesn't twinkle. It's highest, and easiest to see, after 11 PM; even a small telescope shows the rings." },
    crumb: { host: "crumb.kitchen", title: "Overnight focaccia", fav: ["#4d6a2f", "#f3f6e9", "c"],
      ai: "You need 500 g flour, 400 g water, 10 g salt and 3 g yeast. Mix, leave it in the fridge for 12 to 18 hours, stretch it into an oiled pan, dimple it and bake for 25 minutes at 230 °C." },
    tide: { host: "tidewatch.app", title: "Lisbon tides", fav: ["#2f80d0", "#fff", "≈"],
      ai: "It's 18 °C and clear in Lisbon. Low tide is at 4:12 PM and high tide at 10:31 PM, so the riverside path is best between 3 and 5." },
    cal: { host: "daybook.app", title: "Thursday, May 14", fav: ["#e5484d", "#fff", "14"],
      ai: "Four things today. The design review at 11:00 is the longest, lunch with Defne is at 1:00, and you're free after 3:30." },
    post: { host: "post.email", title: "Inbox (3)", fav: ["#2f6fe4", "#fff", "@"],
      ai: "Three unread messages. Defne moved lunch to 1:00, the Lisbon apartment confirmed your booking, and Arda wants feedback on the spring plan by Friday." },
    fm: { host: "static.fm", title: "Static FM, Night Drive", fav: ["#1a1426", "#ff8fb4", "◉"],
      ai: "Static FM is playing Night Drive by Lumen Hall, a slow ambient set. The station plays instrumental music around the clock, without ads." },
    ledger: { host: "ledger.so", title: "Spring plan", fav: ["#7a5af5", "#fff", "L"],
      ai: "The spring plan has three goals: ship split view, cut the memory used by background tabs by a third, and get first-launch setup under two minutes. Two of the seven tasks are done." },
    forge: { host: "forge.dev", title: "Put idle tabs to sleep after 30 minutes", fav: ["#1d1a2c", "#b9a7ff", "ƒ"],
      ai: "This change makes tabs you haven't opened in 30 minutes give their memory back; they reload when you click them. It touches two files and adds a setting to turn it off." },
    longform: { host: "longform.press", title: "The quiet web", fav: ["#15120f", "#f2b38a", "L"],
      ai: "The essay argues the web felt calmer when pages were documents rather than feeds. It suggests a few habits: fewer open tabs, reading mode, and bookmarking things instead of leaving them open." },
  };

  const FAVORITES = ["post", "cal", "tide", "fm"];
  const SPACES = [
    { id: "personal", name: "Personal", icon: "sparkle", folder: { name: "Recipes", tabs: ["crumb"] }, tabs: ["fieldnotes"] },
    { id: "work", name: "Work", icon: "briefcase", folder: { name: "Mira", tabs: ["forge"] }, tabs: ["ledger"] },
    { id: "evening", name: "Evening", icon: "moon", folder: null, tabs: ["longform"] },
  ];

  const fav = (id) => { const [bg, fg, g] = SITES[id].fav; return `<span class="fav" style="background:${bg};color:${fg}">${esc(g)}</span>`; };

  // ---------- Sahte sayfalar ----------
  const PAGES = {
    fieldnotes: () => `
      <div class="pg"><div class="pg-nav"><b>Field Notes</b><span>Sky guide</span><span>Gear</span><span>About</span></div>
      <div class="pg-pad fn">
        <h1>Saturn is up all night this month</h1>
        <p class="by">By Ada Lindqvist, May 12</p>
        <svg class="sky" viewBox="0 0 600 210" preserveAspectRatio="xMidYMid slice">
          <defs><linearGradient id="skyg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0b1026"/><stop offset="1" stop-color="#27325e"/></linearGradient>
          <radialGradient id="sat" cx=".38" cy=".32"><stop offset="0" stop-color="#fff3d1"/><stop offset="1" stop-color="#d9a85a"/></radialGradient></defs>
          <rect width="600" height="210" fill="url(#skyg)"/>
          ${Array.from({ length: 46 }, (_, i) => `<circle cx="${(i * 137.5) % 600}" cy="${(i * 71.3) % 180}" r="${i % 5 ? 0.9 : 1.6}" fill="#fff" opacity="${0.4 + (i % 4) * 0.15}"/>`).join("")}
          <ellipse cx="392" cy="96" rx="58" ry="15" fill="none" stroke="#e8c88c" stroke-width="5" transform="rotate(-16 392 96)" opacity=".55"/>
          <circle cx="392" cy="96" r="30" fill="url(#sat)"/>
          <path d="M335 108a58 15 -16 0 0 114 -30" fill="none" stroke="#f1d9a6" stroke-width="5" transform="rotate(0)" opacity=".95"/>
          <path d="M0 210 L0 176 Q80 160 150 172 T300 166 T450 176 T600 162 L600 210Z" fill="#070a18"/>
        </svg>
        <p>If you step outside after dark this month, the brightest steady light low in the east is Saturn. It rises as the sun sets and crosses the sky all night, which only happens for a few weeks a year.</p>
        <p>It won't twinkle the way stars do. Planets are close enough to show a tiny disc, so the air smears them less. That calm, pale yellow glow is the easiest way to tell it apart.</p>
        <p>Binoculars show an oval. A small telescope at 40× shows the rings clearly, tilted just enough this year to make the gap between ring and planet visible on a steady night.</p>
      </div></div>`,
    crumb: () => `
      <div class="pg"><div class="ck-top"><b>crumb</b><span>Breads</span><span>Weeknights</span><span>Saved</span></div>
      <div class="pg-pad ck">
        <h1>Overnight focaccia</h1>
        <div class="meta"><span>20 min of work</span><span>14 hours of rest</span><span>Serves 8</span></div>
        <div class="cols">
          <div><h3>Ingredients</h3><ul>
            ${["500 g bread flour", "400 g warm water", "10 g salt", "3 g dried yeast", "4 tbsp olive oil", "Flaky salt, rosemary"].map((x) => `<li class="ing"><i>✓</i>${x}</li>`).join("")}
          </ul></div>
          <div><h3>Method</h3><ol>
            <li>Stir flour, water, salt and yeast until no dry bits are left. It will look shaggy.</li>
            <li>Cover and leave in the fridge for 12 to 18 hours.</li>
            <li>Tip into an oiled pan and stretch gently to the corners. Rest for 2 hours.</li>
            <li>Dimple with oily fingers, top with salt and rosemary, and bake at 230 °C for 25 minutes.</li>
          </ol></div>
        </div>
      </div></div>`,
    tide: () => `
      <div class="pg td">
        <div class="city">Lisbon</div><div class="temp">18°</div><div class="cond">Clear, light wind from the north-west</div>
        <div class="card"><h3>Tide</h3>
          <svg class="curve" viewBox="0 0 500 90" preserveAspectRatio="none">
            <path d="M0 30 C60 0 120 0 170 40 S270 92 330 70 S430 10 500 26 L500 90 L0 90Z" fill="rgba(255,255,255,.22)"/>
            <path d="M0 30 C60 0 120 0 170 40 S270 92 330 70 S430 10 500 26" fill="none" stroke="#fff" stroke-width="2.5"/>
            <circle cx="262" cy="78" r="6" fill="#fff"/>
          </svg>
          <div style="display:flex;justify-content:space-between;font-size:13px;margin-top:4px"><span>Low 4:12 PM</span><span>High 10:31 PM</span></div>
        </div>
        <div class="card"><div class="hours">
          ${[["Now", "18°"], ["4 PM", "18°"], ["5 PM", "17°"], ["6 PM", "16°"], ["7 PM", "15°"], ["8 PM", "14°"]].map(([h, t]) => `<div><span>${h}</span><b>${t}</b></div>`).join("")}
        </div></div>
      </div>`,
    cal: () => `
      <div class="pg cal"><h1>Thursday, May 14</h1><p class="sub">4 events</p>
        <div class="grid">
          ${["9 AM", "10", "11", "12 PM", "1", "2", "3", "4", "5"].map((h) => `<div class="hr"><span>${h}</span></div>`).join("")}
          <div class="ev" style="top:10px;height:36px;background:#e8f0ff;color:#23448a"><b>Standup</b>9:15</div>
          <div class="ev" style="top:94px;height:82px;background:#efe9ff;color:#4b2a9a"><b>Design review</b>11:00 to 12:45, Room 3</div>
          <div class="ev" style="top:186px;height:56px;background:#e6f6ec;color:#1f6a3d"><b>Lunch with Defne</b>1:00</div>
          <div class="ev" style="top:278px;height:40px;background:#fff1e6;color:#8a4a12"><b>Pick up film</b>3:00</div>
          <div class="now" style="top:150px"></div>
        </div>
      </div>`,
    post: () => `
      <div class="pg po"><aside><b class="on">Inbox</b><b>Starred</b><b>Sent</b><b>Archive</b></aside>
        <div>${[
          ["Defne Aras", "Lunch moved to 1:00", "Same place, I booked the table by the window.", "10:42", 0],
          ["Casa Alfama", "Your booking is confirmed", "Check-in from 3 PM on Saturday. The code for the door is in the app.", "9:18", 0],
          ["Arda Kaya", "Spring plan, thoughts?", "Could you look at the goals before Friday? Mostly the memory one.", "8:05", 0],
          ["Field Notes", "This week: Saturn all night", "The ringed planet is up from dusk to dawn. Here's how to find it.", "Tue", 1],
          ["Static FM", "New overnight sets", "Three new ambient mixes are on the air after midnight.", "Mon", 1],
        ].map(([f, s, p, t, r]) => `<div class="mail${r ? " read" : ""}"><i class="dot"></i><b>${f}</b><time>${t}</time><p><span style="color:#222">${s}</span>, ${p}</p></div>`).join("")}</div>
      </div>`,
    fm: () => `
      <div class="pg fm" id="fm"><div class="cover"></div>
        <div><h2>Night Drive</h2><small>Lumen Hall on Static FM</small></div>
        <div class="bars">${"<i></i>".repeat(14)}</div>
        <button class="play" data-act="fm-play" title="Play">▶</button>
      </div>`,
    ledger: () => `
      <div class="pg"><div class="pg-pad lg">
        <h1>Spring plan</h1><p class="sub">Edited by Arda, 2 hours ago</p>
        <p>Three things we want true by June. Everything else waits.</p>
        <h3>Progress</h3><div class="bar"><i id="lg-bar" style="width:28%"></i></div>
        <h3>Tasks</h3>
        ${[["Ship split view", 1], ["Drag a tab onto the page to split", 1], ["Put idle tabs to sleep", 0], ["Measure memory with 40 tabs open", 0], ["First-launch setup in under two minutes", 0], ["Import bookmarks from other browsers", 0], ["Write the release notes", 0]]
          .map(([t, d]) => `<div class="task${d ? " done" : ""}"><i>✓</i>${t}</div>`).join("")}
      </div></div>`,
    forge: () => `
      <div class="pg"><div class="fg-top"><b>forge</b><span>Pull requests</span><span>Issues</span></div>
      <div class="fg">
        <div class="path">mira / mira</div>
        <h1>Put idle tabs to sleep after 30 minutes <span>#212</span></h1>
        <div class="state"><span class="pill">Open</span><span>2 files changed, 41 additions, 6 deletions</span></div>
        <div class="diff"><header>Model/BrowserStore.swift</header>
          <div class="ctx">  func sleepIdleTabs() {</div>
          <div class="del">-     let limit: TimeInterval = 3600</div>
          <div class="add">+     let limit = Preferences.shared.sleepAfter</div>
          <div class="add">+     guard limit > 0 else { return }</div>
          <div class="ctx">      for tab in tabs where !tab.isActive {</div>
          <div class="add">+         guard !tab.isPlayingAudio else { continue }</div>
          <div class="ctx">          if tab.idleTime > limit { tab.sleep() }</div>
          <div class="ctx">      }</div>
          <div class="ctx">  }</div>
        </div>
      </div></div>`,
    longform: () => `
      <div class="pg lf"><div class="mast">Longform, an essay</div>
        <h1>The quiet web</h1>
        <p class="dek">Pages used to end. What we lost when everything became a feed, and a few ways to get it back.</p>
        <p class="first">There was a time when a web page was a thing you finished. You read to the bottom, the page ran out, and you closed it. Nothing refilled itself while you were deciding what to do next.</p>
        <p>Most of what we open now is built not to end. The fix isn't to leave; it's to read on purpose. Open fewer things, close what you've finished, and keep the rest somewhere quieter than an open tab.</p>
      </div>`,
  };

  // ---------- Durum ----------
  const body = document.body;
  const mira = $("#mira");
  const state = {
    space: matchMedia("(prefers-color-scheme: dark)").matches ? "work" : "personal",
    current: { personal: "fieldnotes", work: "ledger", evening: "longform" },
    favOpen: { personal: null, work: null, evening: null },
    split: { personal: null, work: null, evening: null },
    focus: 0,
    history: [],
    ai: false,
  };

  const spaceOf = (id) => SPACES.find((s) => s.id === id);
  const visiblePages = () => {
    const sp = state.space;
    const main = state.favOpen[sp] || state.current[sp];
    return state.split[sp] ? [main, state.split[sp]] : [main];
  };
  const focusedPage = () => visiblePages()[Math.min(state.focus, visiblePages().length - 1)];

  // ---------- Kenar çubuğu ----------
  function buildSidebar() {
    $("#m-favs").innerHTML = FAVORITES.map((id, i) => `<button class="m-fav" data-fav="${id}" title="${esc(SITES[id].title)}" style="--d:${0.05 + i * 0.04}s">${fav(id)}</button>`).join("");
    let d = 0.2;
    $("#m-list").innerHTML = SPACES.map((sp) => {
      const row = (id, child) => `<button class="m-row${child ? " child" : ""}" data-tab="${id}" style="--d:${(d += 0.05).toFixed(2)}s">${fav(id)}<span>${esc(SITES[id].title)}</span></button>`;
      return `<div class="m-pane" data-pane="${sp.id}">
        <div class="m-space-title" style="--d:0.16s">${ICONS[sp.icon]}<span>${sp.name}</span></div>
        ${sp.folder ? `<div class="m-row muted" style="--d:${(d += 0.05).toFixed(2)}s">${ICONS.folder}<span style="color:var(--ink)">${sp.folder.name}</span></div>${sp.folder.tabs.map((t) => row(t, true)).join("")}` : ""}
        <div class="m-divider"></div>
        <button class="m-row muted" data-act="palette" style="--d:${(d += 0.05).toFixed(2)}s">${ICONS.plus}<span>New Tab</span></button>
        ${sp.tabs.map((t) => row(t)).join("")}
      </div>`;
    }).join("");
    $("#m-spaces").innerHTML = SPACES.map((sp) => `<button class="m-ic" data-space="${sp.id}" title="${sp.name}">${ICONS[sp.icon]}</button>`).join("");
  }

  function renderChrome() {
    const sp = state.space;
    body.dataset.space = sp;
    const idx = SPACES.findIndex((s) => s.id === sp);
    $("#m-list").style.transform = `translateX(${-idx * 33.3333}%)`;
    $$("#m-spaces .m-ic").forEach((b) => b.classList.toggle("on", b.dataset.space === sp));
    const pages = visiblePages();
    $$(".m-pane").forEach((pane) => {
      const p = pane.dataset.pane;
      const shown = p === state.space ? pages : [state.favOpen[p] ? null : state.current[p], state.split[p]];
      $$(".m-row[data-tab]", pane).forEach((r) => r.classList.toggle("on", shown.includes(r.dataset.tab) && !(p === sp && state.favOpen[sp])));
    });
    $$(".m-fav").forEach((f) => f.classList.toggle("on", pages.includes(f.dataset.fav)));
    $("#m-host").textContent = SITES[focusedPage()].host;
  }

  function renderCards(animate = true) {
    const cards = $("#m-cards");
    const pages = visiblePages();
    const existing = $$(".m-card", cards).map((c) => c.dataset.page);
    if (existing.join() !== pages.join()) {
      cards.innerHTML = pages.map((id, i) => `
        <div class="m-card${i === state.focus ? " focus" : ""}" data-page="${id}" data-i="${i}" ${animate ? "" : 'style="animation:none"'}>
          <div class="m-progress"></div>
          ${pages.length > 1 ? `<button class="m-grip" data-act="unsplit" data-i="${i}" title="Close this side"></button>` : ""}
          <div class="m-scroll"><div class="m-page">${PAGES[id]()}</div></div>
        </div>`).join("");
    }
    cards.classList.toggle("split", pages.length > 1);
    $$(".m-card", cards).forEach((c, i) => c.classList.toggle("focus", i === state.focus));
  }

  function render(animate) { renderChrome(); renderCards(animate); if (state.ai) renderAIEmpty(); }

  // ---------- Eylemler ----------
  function openTab(id) {
    const sp = state.space;
    state.history.push(JSON.stringify({ c: state.current[sp], f: state.favOpen[sp] }));
    state.favOpen[sp] = null;
    if (state.split[sp] === id) { state.focus = 1; render(); return; }
    if (state.split[sp] && state.focus === 1) state.split[sp] = id; else state.current[sp] = id;
    render();
    progress();
  }
  function openFav(id) {
    const sp = state.space;
    state.favOpen[sp] = id; state.split[sp] = null; state.focus = 0;
    render(); progress();
  }
  function setSpace(id) {
    if (state.space === id) return;
    state.space = id; state.focus = 0;
    render();
    resetAIThread();
  }
  function openSplit(id, side = "right") {
    const sp = state.space;
    const main = state.favOpen[sp] || state.current[sp];
    if (id === main) return;
    state.favOpen[sp] = null;
    if (side === "right") { state.current[sp] = main; state.split[sp] = id; state.focus = 1; }
    else { state.split[sp] = main; state.current[sp] = id; state.focus = 0; }
    render();
    toast("Opened side by side");
  }
  function closeSplit(i = 1) {
    const sp = state.space;
    if (!state.split[sp]) return;
    if (i === 0) state.current[sp] = state.split[sp];
    state.split[sp] = null; state.focus = 0;
    render();
  }
  function progress() {
    const bar = $(`.m-card[data-i="${state.focus}"] .m-progress`) || $(".m-progress");
    if (!bar) return;
    bar.classList.remove("run"); void bar.offsetWidth; bar.classList.add("run");
  }
  function back() {
    const prev = state.history.pop();
    if (!prev) { toast("Nothing to go back to"); return; }
    const { c, f } = JSON.parse(prev);
    state.current[state.space] = c; state.favOpen[state.space] = f;
    render(); progress();
  }
  function toggleSidebar() { mira.classList.toggle("no-side"); }

  let toastTimer;
  function toast(msg) {
    const t = $("#m-toast");
    t.textContent = msg; t.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove("show"), 1800);
  }

  // ---------- Mira AI ----------
  const AI_CHIPS = ["Summarize this page", "What should I do next?"];
  function renderAIEmpty() {
    const thread = $("#ai-thread");
    if (!thread.children.length) thread.innerHTML = `<p class="ai-empty">Ask anything about ${esc(SITES[focusedPage()].host)}. Answers come from a model running on your Mac.</p>`;
    $("#ai-chips").innerHTML = AI_CHIPS.map((c) => `<button data-ask="${esc(c)}">${c}</button>`).join("");
  }
  function resetAIThread() { $("#ai-thread").innerHTML = ""; if (state.ai) renderAIEmpty(); }
  function setAI(open) {
    state.ai = open;
    mira.classList.toggle("ai-open", open);
    $$('.m-ic[data-act="ai"]').forEach((b) => b.classList.toggle("on", open));
    if (open) renderAIEmpty();
  }
  let aiRun = 0;
  async function ask(question) {
    const run = ++aiRun;
    const thread = $("#ai-thread");
    $(".ai-empty", thread)?.remove();
    const q = document.createElement("div"); q.className = "ai-q"; q.textContent = question; thread.appendChild(q);
    const a = document.createElement("div"); a.className = "ai-a"; thread.appendChild(a);
    const site = SITES[focusedPage()];
    const text = question.startsWith("What") ? "Finish reading this page first, then close what you're done with. " + site.ai.split(". ")[0] + "." : site.ai;
    a.innerHTML = '<span class="ai-caret"></span>';
    await sleep(450);
    const words = text.split(" ");
    for (let i = 0; i < words.length; i++) {
      if (run !== aiRun) return;
      a.innerHTML = esc(words.slice(0, i + 1).join(" ")) + '<span class="ai-caret"></span>';
      thread.scrollTop = thread.scrollHeight;
      await sleep(reduceMotion ? 0 : 38);
    }
    a.innerHTML = esc(text) + '<span class="ai-note">This demo uses a written answer. In Mira, the model on your Mac reads the page.</span>';
    thread.scrollTop = thread.scrollHeight;
  }

  // ---------- Komut çubuğu ----------
  const pal = $("#m-palette"), palInput = $("#m-pal-input"), palList = $("#m-pal-list");
  let palItems = [], palIndex = 0;
  const nf = new Intl.NumberFormat("en-US", { maximumFractionDigits: 4 });
  const UNITS = { km: { mi: 0.621371, m: 1000 }, mi: { km: 1.609344 }, kg: { lb: 2.20462, g: 1000 }, lb: { kg: 0.453592 }, m: { ft: 3.28084, cm: 100 }, ft: { m: 0.3048 }, cm: { in: 0.393701 }, in: { cm: 2.54 }, gb: { mb: 1000 }, mb: { gb: 0.001 } };
  const CITIES = { tokyo: "Asia/Tokyo", istanbul: "Europe/Istanbul", london: "Europe/London", paris: "Europe/Paris", berlin: "Europe/Berlin", lisbon: "Europe/Lisbon", "new york": "America/New_York", "san francisco": "America/Los_Angeles" };
  const copy = (text, msg) => { navigator.clipboard?.writeText(String(text)).catch(() => {}); toast(msg || `Copied ${text}`); };

  function paletteItems(raw) {
    const q = raw.trim(), ql = q.toLowerCase(), out = [];
    if (q) {
      if (/^[\d\s+\-*/().,^%]+$/.test(ql) && /\d/.test(ql) && /[+\-*/^%]/.test(ql)) {
        try {
          const v = Function(`"use strict";return (${ql.replace(/,/g, "").replace(/\^/g, "**").replace(/(\d+(?:\.\d+)?)%/g, "($1/100)")})`)();
          if (Number.isFinite(v)) out.push({ sec: "Calculator", icon: "=", title: nf.format(v), sub: q, hint: "Copy", run: () => copy(nf.format(v)) });
        } catch (_) {}
      }
      const t = ql.match(/^(-?\d+(?:\.\d+)?)\s*°?\s*(f|c)\s+(?:to|in)?\s*°?\s*(c|f)$/);
      if (t && t[2] !== t[3]) { const v = +t[1], r = t[2] === "f" ? (v - 32) * 5 / 9 : v * 9 / 5 + 32, s = `${nf.format(r)} °${t[3].toUpperCase()}`; out.push({ sec: "Conversion", icon: "⇄", title: s, sub: `${nf.format(v)} °${t[2].toUpperCase()}`, hint: "Copy", run: () => copy(s) }); }
      const u = ql.match(/^(\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:to|in)?\s*([a-z]+)$/);
      if (u && UNITS[u[2]]?.[u[3]]) { const s = `${nf.format(+u[1] * UNITS[u[2]][u[3]])} ${u[3]}`; out.push({ sec: "Conversion", icon: "⇄", title: s, sub: `${u[1]} ${u[2]}`, hint: "Copy", run: () => copy(s) }); }
      if (/time|clock/.test(ql)) for (const [c, tz] of Object.entries(CITIES)) if (ql.includes(c)) {
        const time = new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", timeZone: tz }).format(new Date());
        const name = c.replace(/\b\w/g, (m) => m.toUpperCase());
        out.push({ sec: "World clock", icon: "◷", title: time, sub: `in ${name}`, hint: "Copy", run: () => copy(`${name} ${time}`) });
      }
    }
    for (const sp of SPACES) {
      for (const id of [...(sp.folder?.tabs || []), ...sp.tabs]) {
        const s = SITES[id];
        if (!q || s.title.toLowerCase().includes(ql) || s.host.includes(ql)) out.push({ sec: "Open tabs", fav: id, title: s.title, sub: s.host, hint: sp.id === state.space ? "Switch to Tab" : sp.name, run: () => { setSpace(sp.id); openTab(id); } });
      }
    }
    const actions = [
      { title: "Ask Mira AI", sub: "about this page", icon: "✦", run: () => { setAI(true); ask("Summarize this page"); } },
      { title: state.split[state.space] ? "Close Split View" : "Open Split View", sub: "two pages side by side", icon: "◫", run: () => state.split[state.space] ? closeSplit() : openSplit(state.space === "work" ? "forge" : state.space === "personal" ? "crumb" : "fm") },
      { title: "Toggle Sidebar", sub: "", icon: "▤", run: toggleSidebar },
      ...SPACES.filter((s) => s.id !== state.space).map((s) => ({ title: `Go to ${s.name}`, sub: "space", icon: "◐", run: () => setSpace(s.id) })),
    ].filter((a) => !q || a.title.toLowerCase().includes(ql));
    out.push(...actions.map((a) => ({ ...a, sec: "Commands", hint: "" })));
    if (q && /^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(ql)) out.unshift({ sec: "Go to", icon: "↗", title: q, sub: "opens in your browser", hint: "Open", run: () => window.open(q.startsWith("http") ? q : `https://${q}`, "_blank", "noopener") });
    if (q && !out.length) out.push({ sec: "Search", icon: "⌕", title: q, sub: "search the web", hint: "Search", run: () => window.open("https://duckduckgo.com/?q=" + encodeURIComponent(q), "_blank", "noopener") });
    return out.slice(0, 8);
  }

  function renderPalette() {
    palItems = paletteItems(palInput.value);
    palIndex = Math.min(palIndex, Math.max(0, palItems.length - 1));
    let sec = null;
    palList.innerHTML = palItems.map((it, i) => {
      const head = it.sec !== sec ? `<div class="m-pal-sec">${esc((sec = it.sec))}</div>` : "";
      return `${head}<button class="m-pal-row${i === palIndex ? " on" : ""}" data-i="${i}">
        <span class="pi">${it.fav ? fav(it.fav) : esc(it.icon)}</span>
        <span class="pm"><b>${esc(it.title)}</b><small>${esc(it.sub)}</small></span>
        <span class="ph">${esc(it.hint)}</span></button>`;
    }).join("");
  }
  function highlightPalette() { $$(".m-pal-row", palList).forEach((r) => r.classList.toggle("on", +r.dataset.i === palIndex)); }
  function openPalette(focus = true) {
    if (!pal.hidden && !pal.classList.contains("closing")) { if (focus) palInput.focus({ preventScroll: true }); return; }
    pal.classList.remove("closing"); pal.hidden = false;
    palInput.value = ""; palIndex = 0; renderPalette();
    if (focus) requestAnimationFrame(() => palInput.focus({ preventScroll: true }));
  }
  function closePalette() {
    if (pal.hidden) return;
    pal.classList.add("closing");
    setTimeout(() => { pal.hidden = true; pal.classList.remove("closing"); }, reduceMotion ? 0 : 170);
  }
  function runPalette(i) { const it = palItems[i]; if (!it) return; closePalette(); it.run(); }

  palInput.addEventListener("input", () => { palIndex = 0; renderPalette(); });
  palInput.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { e.preventDefault(); palIndex = (palIndex + 1) % Math.max(1, palItems.length); highlightPalette(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); palIndex = (palIndex - 1 + palItems.length) % Math.max(1, palItems.length); highlightPalette(); }
    else if (e.key === "Enter") { e.preventDefault(); runPalette(palIndex); }
    else if (e.key === "Escape") { e.preventDefault(); closePalette(); }
  });
  palList.addEventListener("mousemove", (e) => { const r = e.target.closest(".m-pal-row"); if (r && +r.dataset.i !== palIndex) { palIndex = +r.dataset.i; highlightPalette(); } });
  palList.addEventListener("click", (e) => { const r = e.target.closest(".m-pal-row"); if (r) runPalette(+r.dataset.i); });

  // ---------- Tıklamalar ----------
  mira.addEventListener("click", (e) => {
    if (suppressClick) { suppressClick = false; return; }
    const el = e.target.closest("[data-tab],[data-fav],[data-space],[data-act],[data-ask],.m-card,.ing,.task");
    if (!el) { if (!pal.hidden && !e.target.closest(".m-palette")) closePalette(); return; }
    if (!pal.hidden && !el.closest(".m-palette") && el.dataset.act !== "palette") closePalette();
    if (el.dataset.tab) return openTab(el.dataset.tab);
    if (el.dataset.fav) return openFav(el.dataset.fav);
    if (el.dataset.space) return setSpace(el.dataset.space);
    if (el.dataset.ask) return ask(el.dataset.ask);
    if (el.classList.contains("ing") || el.classList.contains("task")) {
      el.classList.toggle("done");
      const bar = $("#lg-bar"); if (bar) { const all = $$(".lg .task"); bar.style.width = `${(all.filter((t) => t.classList.contains("done")).length / all.length) * 100}%`; }
      return;
    }
    if (el.classList.contains("m-card")) { if (state.focus !== +el.dataset.i) { state.focus = +el.dataset.i; renderChrome(); renderCards(); } return; }
    switch (el.dataset.act) {
      case "palette": return pal.hidden ? openPalette() : closePalette();
      case "sidebar": return toggleSidebar();
      case "ai": return setAI(!state.ai);
      case "back": return back();
      case "forward": return toast("Nothing to go forward to");
      case "reload": return progress();
      case "library": return toast("The library keeps history, downloads and archived tabs");
      case "unsplit": e.stopPropagation(); return closeSplit(+el.dataset.i);
      case "fm-play": { const fm = $("#fm"); fm.classList.toggle("playing"); el.textContent = fm.classList.contains("playing") ? "❚❚" : "▶"; toast(fm.classList.contains("playing") ? "Playing, silently: this is a demo" : "Paused"); return; }
    }
  });

  // ---------- Sekmeyi sayfaya sürükleyip yan yana açma ----------
  let drag = null, suppressClick = false;
  const scale = () => parseFloat(getComputedStyle(mira).getPropertyValue("--s")) || 1;
  const local = (cx, cy) => { const r = mira.getBoundingClientRect(), s = scale(); return { x: (cx - r.left) / s, y: (cy - r.top) / s }; };

  function makeGhost(id, x, y) {
    const g = document.createElement("div");
    g.className = "m-ghost"; g.innerHTML = `${fav(id)}<span>${esc(SITES[id].title)}</span>`;
    mira.appendChild(g);
    moveGhost(g, x, y);
    return g;
  }
  function moveGhost(g, x, y) { g.style.left = `${x - 30}px`; g.style.top = `${y - 17}px`; }
  function dropSideAt(x, y) {
    const main = $(".m-main"), mr = main.getBoundingClientRect(), s = scale(), r = mira.getBoundingClientRect();
    const left = (mr.left - r.left) / s, top = (mr.top - r.top) / s, w = mr.width / s, h = mr.height / s;
    if (x < left || y < top || y > top + h) return null;
    return x > left + w / 2 ? "right" : "left";
  }
  function showDrop(side) {
    const d = $("#m-drop");
    d.classList.toggle("show", !!side);
    if (side) d.classList.toggle("left", side === "left");
  }

  mira.addEventListener("pointerdown", (e) => {
    const row = e.target.closest(".m-row[data-tab]");
    if (!row || e.button !== 0) return;
    drag = { id: row.dataset.tab, row, sx: e.clientX, sy: e.clientY, started: false, pid: e.pointerId };
  });
  window.addEventListener("pointermove", (e) => {
    if (!drag || e.pointerId !== drag.pid) return;
    if (!drag.started) {
      if (Math.hypot(e.clientX - drag.sx, e.clientY - drag.sy) < 5) return;
      drag.started = true;
      drag.row.classList.add("dragging");
      const p = local(e.clientX, e.clientY);
      drag.ghost = makeGhost(drag.id, p.x, p.y);
    }
    const p = local(e.clientX, e.clientY);
    moveGhost(drag.ghost, p.x, p.y);
    drag.side = dropSideAt(p.x, p.y);
    showDrop(drag.side);
  });
  window.addEventListener("pointerup", (e) => {
    if (!drag || e.pointerId !== drag.pid) return;
    const d = drag; drag = null;
    if (!d.started) return;
    suppressClick = true; setTimeout(() => { suppressClick = false; }, 0);
    finishDrag(d.ghost, d.row, d.id, d.side);
  });
  function finishDrag(ghost, row, id, side) {
    showDrop(null);
    row?.classList.remove("dragging");
    ghost.style.opacity = "0"; ghost.style.transform = "scale(0.9)";
    setTimeout(() => ghost.remove(), 260);
    if (side) openSplit(id, side);
  }

  // ---------- Ölçek ve sahne ----------
  const stage = $("#stage"), frame = $("#stage-frame");
  function layout() {
    const w = stage.clientWidth;
    const narrow = innerWidth <= 920;
    const maxH = narrow ? innerHeight * 0.42 : innerHeight - 130;
    const s = Math.min(w / 1000, maxH / 680, 1.25);
    mira.style.setProperty("--s", s);
    frame.style.height = `${680 * s}px`;
    mira.style.marginLeft = `${Math.max(0, (w - 1000 * s) / 2)}px`;
    stage.style.setProperty("--stage-top", narrow ? "64px" : `${Math.max(76, (innerHeight - 680 * s) / 2 + 20)}px`);
  }
  new ResizeObserver(layout).observe(stage);
  addEventListener("resize", layout);

  // Pencere parçalarına ayrılmış halde, 3D uzayda süzülerek başlar; kaydırdıkça katmanlar birleşip
  // gerçek pencereye dönüşür. Birleştikten sonra imlece hafifçe eğilir ve camı parlar.
  const tiltState = { rx: 0, ry: 0, trx: 0, try: 0, gx: 50, gy: 0, glare: 0, tglare: 0 };
  const smooth = (t) => t * t * (3 - 2 * t);
  function frameLoop() {
    const endY = parseFloat(stage.style.getPropertyValue("--stage-top")) || 90;
    const dock = $("#tour").offsetTop - endY;
    const p = Math.min(1, Math.max(0, scrollY / Math.max(1, dock)));
    const ex = reduceMotion ? 0 : 1 - smooth(p);
    const k = 0.08;
    tiltState.rx += (tiltState.trx - tiltState.rx) * k;
    tiltState.ry += (tiltState.try - tiltState.ry) * k;
    tiltState.glare += (tiltState.tglare - tiltState.glare) * k;
    const t = performance.now() / 1000;
    const float = ex * Math.sin(t * 0.8) * 1.5;
    frame.style.transformOrigin = "50% 45%";
    frame.style.transform =
      `translateY(${ex * 20 + float * 4}px) rotateX(${ex * 34 + tiltState.rx}deg) rotateY(${tiltState.ry + ex * Math.sin(t * 0.5) * 3}deg) rotateZ(${-ex * 10}deg) scale(${1 - ex * 0.08})`;
    mira.style.setProperty("--ex", ex.toFixed(4));
    mira.classList.toggle("exploded", ex > 0.002);
    mira.style.setProperty("--gx", `${tiltState.gx}%`);
    mira.style.setProperty("--gy", `${tiltState.gy}%`);
    mira.style.setProperty("--glare", (tiltState.glare * (1 - ex)).toFixed(3));
    requestAnimationFrame(frameLoop);
  }
  requestAnimationFrame(frameLoop);
  if (!reduceMotion && matchMedia("(pointer: fine)").matches) {
    stage.addEventListener("pointermove", (e) => {
      const r = frame.getBoundingClientRect();
      const x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height;
      tiltState.try = (x - 0.5) * 5; tiltState.trx = (0.5 - y) * 4;
      tiltState.gx = x * 100; tiltState.gy = y * 100; tiltState.tglare = 1;
    });
    stage.addEventListener("pointerleave", () => { tiltState.trx = tiltState.try = 0; tiltState.tglare = 0; });
  }
  function tilt() {}

  // ---------- Açılış: 3D yıldız alanı ----------
  // Yıldızlar ekrana doğru süzülür; imleç bakış açısını kaydırır, hızlı kaydırınca hızlanırlar.
  const sky = document.getElementById("starfield");
  if (sky && !reduceMotion) {
    const ctx = sky.getContext("2d");
    const N = 340;
    const stars = Array.from({ length: N }, () => ({ x: (Math.random() - 0.5) * 2, y: (Math.random() - 0.5) * 2, z: Math.random() }));
    let w = 0, h = 0, dpr = 1, mx = 0, my = 0, tmx = 0, tmy = 0, warp = 0, lastY = scrollY, color = "#0a63e0", ink = "#0f1a2b", tick = 0;
    const resize = () => { dpr = Math.min(2, devicePixelRatio || 1); w = sky.clientWidth; h = sky.clientHeight; sky.width = w * dpr; sky.height = h * dpr; };
    resize(); addEventListener("resize", resize);
    addEventListener("pointermove", (e) => { tmx = (e.clientX / innerWidth - 0.5); tmy = (e.clientY / innerHeight - 0.5); });
    addEventListener("scroll", () => { warp = Math.min(6, warp + Math.abs(scrollY - lastY) * 0.02); lastY = scrollY; }, { passive: true });
    const draw = () => {
      if (tick++ % 30 === 0) { const cs = getComputedStyle(body); color = cs.getPropertyValue("--accent").trim(); ink = cs.getPropertyValue("--ink").trim(); }
      mx += (tmx - mx) * 0.05; my += (tmy - my) * 0.05; warp *= 0.92;
      const visible = scrollY < h;
      if (visible) {
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, w, h);
        const cx = w / 2 - mx * 120, cy = h * 0.42 - my * 80, f = Math.max(w, h) * 0.55;
        for (const s of stars) {
          const pz = s.z;
          s.z -= 0.0009 * (1 + warp);
          if (s.z <= 0.02) { s.x = (Math.random() - 0.5) * 2; s.y = (Math.random() - 0.5) * 2; s.z = 1; continue; }
          const sx = cx + (s.x / s.z) * f * 0.5, sy = cy + (s.y / s.z) * f * 0.5;
          if (sx < -20 || sx > w + 20 || sy < -20 || sy > h + 20) continue;
          const near = 1 - s.z;
          const size = 0.4 + near * 2.2;
          const light = body.dataset.space === "personal";
          ctx.globalAlpha = Math.min(1, near * 1.3) * (light ? 0.55 : 0.85);
          ctx.fillStyle = s.z < 0.35 || light ? color : ink;
          if (warp > 0.4) {
            const px = cx + (s.x / pz) * f * 0.5, py = cy + (s.y / pz) * f * 0.5;
            ctx.strokeStyle = ctx.fillStyle; ctx.lineWidth = size; ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(sx, sy); ctx.stroke();
          } else { ctx.beginPath(); ctx.arc(sx, sy, size, 0, 6.283); ctx.fill(); }
        }
        ctx.globalAlpha = 1;
      }
      requestAnimationFrame(draw);
    };
    requestAnimationFrame(draw);
  }

  // ---------- Açılış: başlık harfleri 3D döner ----------
  if (!reduceMotion) {
    let i = 0;
    $$(".ht-page, .ht-side").forEach((el) => {
      const words = el.textContent.split(" ");
      el.innerHTML = `<span>${words.map((w) => `<span class="w">${[...w].map((ch) => `<span class="ch" style="--i:${i++}">${esc(ch)}</span>`).join("")}</span>`).join(" ")}</span>`;
    });
    document.documentElement.classList.add("letters");
  }

  // ---------- Otomatik gösterim ----------
  const cursor = $("#m-cursor");
  let pos = { x: 700, y: 420 }, demo = null;
  class Stop extends Error {}
  function placeCursor(x, y) { pos = { x, y }; cursor.style.transform = `translate(${x - 6}px, ${y - 4}px)`; }
  placeCursor(pos.x, pos.y);
  function center(el) { const r = el.getBoundingClientRect(), m = mira.getBoundingClientRect(), s = scale(); return { x: (r.left - m.left + r.width / 2) / s, y: (r.top - m.top + r.height / 2) / s }; }

  function newDemo() {
    if (demo) demo.stopped = true;
    const tok = { stopped: false };
    demo = tok;
    const check = () => { if (tok.stopped) throw new Stop(); };
    const wait = async (ms) => { await sleep(ms); check(); };
    const move = (x, y, ms = 650, onFrame) => new Promise((res, rej) => {
      const from = { ...pos }, t0 = performance.now();
      const step = (now) => {
        if (tok.stopped) return rej(new Stop());
        const k = Math.min(1, (now - t0) / ms), e = k < 0.5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2;
        placeCursor(from.x + (x - from.x) * e, from.y + (y - from.y) * e);
        onFrame?.(pos);
        k < 1 ? requestAnimationFrame(step) : res();
      };
      requestAnimationFrame(step);
    });
    const click = async (el, fn) => {
      const c = center(el);
      await move(c.x, c.y, 600 + Math.hypot(c.x - pos.x, c.y - pos.y) * 0.4);
      cursor.classList.add("down");
      await wait(110);
      cursor.classList.remove("down", "ping"); void cursor.offsetWidth; cursor.classList.add("ping");
      fn();
      await wait(80);
    };
    return { tok, wait, move, click, check };
  }

  function stopDemo() { if (demo) demo.stopped = true; demo = null; cursor.classList.remove("show"); }

  function baseline(space) {
    stopDemo();
    if (state.space !== space) setSpace(space);
    if (state.split[space]) closeSplit();
    if (state.ai) setAI(false);
    mira.classList.remove("no-side");
    closePalette();
  }

  const DEMOS = {
    async tabs(d) {
      baseline("personal");
      state.favOpen.personal = null; state.current.personal = "fieldnotes"; render();
      await d.wait(500);
      cursor.classList.add("show");
      await d.click($('.m-pane[data-pane="personal"] [data-tab="crumb"]'), () => openTab("crumb"));
      await d.wait(1500);
      await d.click($('.m-fav[data-fav="tide"]'), () => openFav("tide"));
      await d.wait(1500);
      await d.click($('.m-pane[data-pane="personal"] [data-tab="fieldnotes"]'), () => openTab("fieldnotes"));
    },
    async spaces(d) {
      baseline("personal");
      await d.wait(400);
      cursor.classList.add("show");
      await d.click($('#m-spaces [data-space="work"]'), () => setSpace("work"));
      await d.wait(1700);
      await d.click($('#m-spaces [data-space="evening"]'), () => setSpace("evening"));
      await d.wait(1700);
      await d.click($('#m-spaces [data-space="work"]'), () => setSpace("work"));
    },
    async split(d) {
      baseline("work");
      state.favOpen.work = null; state.current.work = "ledger"; render();
      await d.wait(450);
      cursor.classList.add("show");
      const row = $('.m-pane[data-pane="work"] [data-tab="forge"]');
      const c = center(row);
      await d.move(c.x, c.y, 700);
      cursor.classList.add("down");
      await d.wait(160);
      row.classList.add("dragging");
      const ghost = makeGhost("forge", c.x, c.y);
      const main = center($(".m-main"));
      try {
        await d.move(main.x + 200, main.y - 40, 1100, (p) => { moveGhost(ghost, p.x, p.y); showDrop(dropSideAt(p.x, p.y)); });
        await d.wait(380);
      } catch (err) { finishDrag(ghost, row, "forge", null); throw err; }
      cursor.classList.remove("down");
      finishDrag(ghost, row, "forge", "right");
    },
    async palette(d) {
      baseline(state.space === "personal" ? "work" : state.space);
      await d.wait(400);
      cursor.classList.add("show");
      await d.click($(".m-address"), () => openPalette(false));
      await d.wait(350);
      cursor.classList.remove("show");
      for (const ch of "5 km to mi") { palInput.value += ch; palIndex = 0; renderPalette(); await d.wait(85); }
      await d.wait(1800);
      palInput.value = ""; renderPalette();
      for (const ch of "time in tokyo") { palInput.value += ch; palIndex = 0; renderPalette(); await d.wait(70); }
    },
    async ai(d) {
      baseline(state.space === "personal" ? "work" : state.space);
      await d.wait(400);
      cursor.classList.add("show");
      await d.click($('.m-bottom [data-act="ai"]'), () => { resetAIThread(); setAI(true); });
      await d.wait(700);
      await d.click($('#ai-chips [data-ask]'), () => ask("Summarize this page"));
      await d.wait(600);
      cursor.classList.remove("show");
    },
  };

  async function runDemo(name) {
    if (!DEMOS[name] || reduceMotion) return;
    const d = newDemo();
    try { await DEMOS[name](d); } catch (err) { if (!(err instanceof Stop)) console.error(err); }
    if (demo === d.tok) { cursor.classList.remove("show"); demo = null; }
  }

  // Kullanıcı pencereye dokunduğu an gösterim durur, pencere onun olur.
  mira.addEventListener("pointerdown", (e) => { if (e.isTrusted) stopDemo(); }, true);
  mira.addEventListener("wheel", () => stopDemo(), { passive: true });

  let active = null;
  const chapters = $$(".chapter");
  const io = new IntersectionObserver((entries) => {
    for (const en of entries) {
      if (!en.isIntersecting) continue;
      const name = en.target.dataset.chapter;
      if (name === active) continue;
      active = name;
      chapters.forEach((c) => c.classList.toggle("on", c === en.target));
      runDemo(name);
    }
  }, { rootMargin: innerWidth <= 920 ? "-66% 0px -24% 0px" : "-45% 0px -45% 0px" });
  chapters.forEach((c) => io.observe(c));

  // ---------- Sayfa düzeyinde ----------
  function showPaletteFromPage(text) {
    stopDemo();
    const r = stage.getBoundingClientRect();
    if (r.bottom < 80 || r.top > innerHeight - 120) $("#tour").scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" });
    openPalette();
    if (text != null) { palInput.value = text; palIndex = 0; renderPalette(); }
  }
  $$("[data-palette]").forEach((b) => b.addEventListener("click", () => showPaletteFromPage()));
  $$(".try").forEach((b) => b.addEventListener("click", () => showPaletteFromPage(b.dataset.try)));
  addEventListener("keydown", (e) => {
    const inField = /input|textarea/i.test(document.activeElement?.tagName) && document.activeElement !== palInput;
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); showPaletteFromPage(); }
    else if (e.key === "/" && !inField && pal.hidden) { e.preventDefault(); showPaletteFromPage(); }
    else if (e.key === "Escape" && !pal.hidden) closePalette();
  });

  const copyBtn = $("#copy-cmd");
  copyBtn.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText($("#build-cmd").textContent); copyBtn.textContent = "Copied"; }
    catch (_) { getSelection().selectAllChildren($("#build-cmd")); copyBtn.textContent = "Press ⌘C"; }
    setTimeout(() => { copyBtn.textContent = "Copy"; }, 1600);
  });

  // ---------- Başlangıç ----------
  buildSidebar();
  render(false);
  layout();
  tilt();
  // Pencerenin bir kez kurulması: görünür olunca satırlar sırayla yerine oturur.
  const boot = new IntersectionObserver(([en]) => {
    if (!en.isIntersecting) return;
    boot.disconnect();
    requestAnimationFrame(() => mira.classList.remove("booting"));
  }, { threshold: 0 });
  boot.observe(mira);
  // Menü çubuğu, içerik altına girmeye başlayınca buzlu cama dönüşür.
  const nav = $(".nav");
  const onScroll = () => nav.classList.toggle("scrolled", scrollY > 8);
  addEventListener("scroll", onScroll, { passive: true }); onScroll();
})();
