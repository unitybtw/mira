// @ts-nocheck
// Sitedeki Mira kopyasının verisi ve sahte sayfaları (website/app.js'den alındı).
export const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
export const ICONS = {
    sparkle: '<svg viewBox="0 0 20 20"><path class="fill" d="M10 2.8c.55 3.7 2.5 5.65 6.2 6.2-3.7.55-5.65 2.5-6.2 6.2-.55-3.7-2.5-5.65-6.2-6.2 3.7-.55 5.65-2.5 6.2-6.2z"/></svg>',
    briefcase: '<svg viewBox="0 0 20 20"><rect x="3" y="6.5" width="14" height="9.5" rx="2"/><path d="M7.5 6.5V5.2c0-.7.5-1.2 1.2-1.2h2.6c.7 0 1.2.5 1.2 1.2v1.3M3 10.5h14"/></svg>',
    moon: '<svg viewBox="0 0 20 20"><path d="M15.8 12.4A6.4 6.4 0 0 1 7.6 4.2a6.4 6.4 0 1 0 8.2 8.2z"/></svg>',
    folder: '<svg viewBox="0 0 20 20"><path d="M2.8 6.2c0-1 .8-1.7 1.7-1.7h3.2l1.6 1.8h6.2c1 0 1.7.8 1.7 1.7v6.3c0 1-.8 1.7-1.7 1.7H4.5c-1 0-1.7-.8-1.7-1.7z"/></svg>',
    plus: '<svg viewBox="0 0 20 20"><path d="M10 5v10M5 10h10"/></svg>',
  };

  // Uydurma siteler. Hiçbiri gerçek bir siteyi taklit etmez.
export const SITES = {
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

export const FAVORITES = ["post", "cal", "tide", "fm"];
export const SPACES = [
    { id: "personal", name: "Personal", icon: "sparkle", folder: { name: "Recipes", tabs: ["crumb"] }, tabs: ["fieldnotes"] },
    { id: "work", name: "Work", icon: "briefcase", folder: { name: "Mira", tabs: ["forge"] }, tabs: ["ledger"] },
    { id: "evening", name: "Evening", icon: "moon", folder: null, tabs: ["longform"] },
  ];

export const fav = (id) => { const [bg, fg, g] = SITES[id].fav; return `<span class="fav" style="background:${bg};color:${fg}">${esc(g)}</span>`; };

  // ---------- Sahte sayfalar ----------
export const PAGES = {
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

