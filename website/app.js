// Mira landing page: real screenshot switcher + working ⌘T Command Bar
(() => {
  "use strict";

  const captions = {
    split: "Real screenshot captured from build/Mira.app on macOS — native Split View with Liquid Glass ⌘T.",
    dark: "Real screenshot captured from build/Mira.app — dark Ocean space with folders, favorites, and GitHub open.",
    light: "Real screenshot captured from build/Mira.app — light Sky space matching macOS light appearance.",
  };

  const toastEl = document.getElementById("site-toast");
  let toastTimer = null;
  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove("show"), 1900);
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  // Real screenshot switcher
  const tabBtns = document.querySelectorAll(".showcase-tabs button");
  const shotCaption = document.getElementById("shot-caption");
  function selectShot(name) {
    tabBtns.forEach((b) => b.setAttribute("aria-selected", String(b.dataset.shot === name)));
    document.querySelectorAll(".shot-stage .shot").forEach((img) => {
      img.classList.toggle("active", img.id === `shot-${name}`);
    });
    if (captions[name]) shotCaption.textContent = captions[name];
  }
  tabBtns.forEach((b) => b.addEventListener("click", () => selectShot(b.dataset.shot)));

  // Copy clone command
  const cloneCmd = "git clone https://github.com/unitybtw/mira.git && cd mira && scripts/build-app.sh debug --run";
  const copyBtn = document.getElementById("btn-copy-cmd");
  copyBtn.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(cloneCmd);
      copyBtn.textContent = "Copied!";
      showToast("Build command copied");
      setTimeout(() => { copyBtn.textContent = "Copy"; }, 1600);
    } catch (_) {
      copyBtn.textContent = "Select & Copy";
    }
  });

  // ===== Live ⌘T Command Bar Engine =====
  const nf = new Intl.NumberFormat("en-US", { maximumFractionDigits: 4 });
  const units = {
    km: { to: { mi: 0.621371, m: 1000 }, label: "km" },
    mi: { to: { km: 1.609344 }, label: "mi" },
    kg: { to: { lb: 2.20462, g: 1000 }, label: "kg" },
    lb: { to: { kg: 0.453592 }, label: "lb" },
    m: { to: { ft: 3.28084, cm: 100 }, label: "m" },
    ft: { to: { m: 0.3048 }, label: "ft" },
    gb: { to: { mb: 1000 }, label: "GB" },
    mb: { to: { gb: 0.001 }, label: "MB" },
  };
  const cities = {
    tokyo: ["Tokyo", "Asia/Tokyo"],
    istanbul: ["Istanbul", "Europe/Istanbul"],
    london: ["London", "Europe/London"],
    paris: ["Paris", "Europe/Paris"],
    berlin: ["Berlin", "Europe/Berlin"],
    "new york": ["New York", "America/New_York"],
    "san francisco": ["San Francisco", "America/Los_Angeles"],
  };
  const sites = {
    yt: ["YouTube", "https://www.youtube.com/results?search_query="],
    w: ["Wikipedia", "https://en.wikipedia.org/w/index.php?search="],
    gh: ["GitHub", "https://github.com/search?q="],
    amz: ["Amazon", "https://www.amazon.com/s?k="],
  };

  function commands() {
    return [
      { icon: "◫", title: "Show Split View & Liquid Glass ⌘T", sub: "Real macOS screenshot", hint: "View ↵", section: "Showcase",
        run: () => { selectShot("split"); document.getElementById("showcase").scrollIntoView({ behavior: "smooth" }); } },
      { icon: "☾", title: "Show Dark Mode (Ocean Space)", sub: "Real macOS screenshot", hint: "View ↵", section: "Showcase",
        run: () => { selectShot("dark"); document.getElementById("showcase").scrollIntoView({ behavior: "smooth" }); } },
      { icon: "☀", title: "Show Light Mode (Sky Space)", sub: "Real macOS screenshot", hint: "View ↵", section: "Showcase",
        run: () => { selectShot("light"); document.getElementById("showcase").scrollIntoView({ behavior: "smooth" }); } },
      { icon: "⌘", title: "Copy Build Command", sub: "git clone & scripts/build-app.sh", hint: "Copy ↵", section: "Actions",
        run: () => { navigator.clipboard?.writeText(cloneCmd); showToast("Build command copied"); } },
      { icon: "↗", title: "Open Mira on GitHub", sub: "github.com/unitybtw/mira", hint: "Open ↵", section: "Actions",
        run: () => window.open("https://github.com/unitybtw/mira", "_blank", "noopener") },
    ];
  }

  function buildItems(raw) {
    const q = raw.trim();
    const ql = q.toLowerCase();
    const items = [];

    if (q) {
      // Calculator
      if (/^[\d\s+\-*/().,^%]+$/.test(ql) && /\d/.test(ql) && /[+\-*/^%]/.test(ql)) {
        try {
          const expr = ql.replace(/,/g, "").replace(/\^/g, "**").replace(/(\d+(?:\.\d+)?)%/g, "($1/100)");
          const val = Function(`"use strict";return (${expr})`)();
          if (Number.isFinite(val)) {
            const out = nf.format(val);
            items.push({
              icon: "=", title: `= ${out}`, sub: "Calculator · Click or Enter to copy", hint: "Copy ↵",
              run: () => { navigator.clipboard?.writeText(String(val)); showToast(`Copied ${out}`); },
            });
          }
        } catch (_) {}
      }

      // Square root
      const sq = ql.match(/^sqrt\s+(\d+(?:\.\d+)?)$/);
      if (sq) {
        const out = nf.format(Math.sqrt(parseFloat(sq[1])));
        items.push({
          icon: "√", title: `= ${out}`, sub: "Square root", hint: "Copy ↵",
          run: () => { navigator.clipboard?.writeText(out); showToast(`Copied ${out}`); },
        });
      }

      // Temperature
      const tm = ql.match(/^(-?\d+(?:\.\d+)?)\s*°?\s*(f|c)\s+(?:(?:to|in)\s+)?°?\s*(c|f)$/);
      if (tm) {
        const v = parseFloat(tm[1]);
        const out = tm[2] === "f" ? (v - 32) * 5 / 9 : v * 9 / 5 + 32;
        const formatted = `${nf.format(out)} °${tm[3].toUpperCase()}`;
        items.push({
          icon: "⇄", title: `= ${formatted}`, sub: `${nf.format(v)} °${tm[2].toUpperCase()}`, hint: "Copy ↵",
          run: () => { navigator.clipboard?.writeText(formatted); showToast(`Copied ${formatted}`); },
        });
      }

      // Units
      const um = ql.match(/^(\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:(?:to|in)\s+)?([a-z]+)$/);
      if (um && units[um[2]] && units[um[2]].to[um[3]]) {
        const v = parseFloat(um[1]);
        const formatted = `${nf.format(v * units[um[2]].to[um[3]])} ${units[um[3]]?.label || um[3]}`;
        items.push({
          icon: "⇄", title: `= ${formatted}`, sub: `${nf.format(v)} ${units[um[2]].label}`, hint: "Copy ↵",
          run: () => { navigator.clipboard?.writeText(formatted); showToast(`Copied ${formatted}`); },
        });
      }

      // World clock
      for (const [key, [name, tz]] of Object.entries(cities)) {
        if (ql.includes(key) && /time|clock|saat/.test(ql)) {
          const time = new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", timeZone: tz }).format(new Date());
          items.push({
            icon: "◷", title: `${name} · ${time}`, sub: "World Clock", hint: "Copy ↵",
            run: () => { navigator.clipboard?.writeText(`${name} ${time}`); showToast(`${name}: ${time}`); },
          });
        }
      }

      // Site shortcuts
      const sm = q.match(/^(\S+)\s+(.+)$/);
      if (sm && sites[sm[1].toLowerCase()]) {
        const [name, base] = sites[sm[1].toLowerCase()];
        items.push({
          icon: "⚡", title: `Search ${name} for “${sm[2]}”`, sub: "Site shortcut", hint: "Open ↵",
          run: () => window.open(base + encodeURIComponent(sm[2]), "_blank", "noopener"),
        });
      }

      // URL
      if (/^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(ql)) {
        const url = q.startsWith("http") ? q : `https://${q}`;
        items.push({
          icon: "↗", title: q, sub: "Open website", hint: "Open ↵",
          run: () => window.open(url, "_blank", "noopener"),
        });
      }
    }

    const matched = commands().filter((c) => !ql || c.title.toLowerCase().includes(ql) || c.sub.toLowerCase().includes(ql));
    items.push(...matched);

    if (q && !items.length) {
      items.push({
        icon: "⌕", title: `Search Google for “${q}”`, sub: "Open in new tab", hint: "Search ↵",
        run: () => window.open("https://www.google.com/search?q=" + encodeURIComponent(q), "_blank", "noopener"),
      });
    }
    return items;
  }

  // Floating ⌘T modal
  const backdrop = document.getElementById("palette-backdrop");
  const pInput = document.getElementById("palette-input");
  const pList = document.getElementById("palette-list");
  let pItems = [];
  let pIndex = 0;

  function renderFloating() {
    pItems = buildItems(pInput.value);
    if (pIndex >= pItems.length) pIndex = 0;
    pList.innerHTML = "";
    let lastSec = null;
    pItems.forEach((item, idx) => {
      if (item.section && item.section !== lastSec) {
        lastSec = item.section;
        const sec = document.createElement("div");
        sec.className = "palette-section";
        sec.textContent = item.section;
        pList.appendChild(sec);
      }
      const row = document.createElement("button");
      row.type = "button";
      row.className = "pal-row" + (idx === pIndex ? " active" : "");
      row.innerHTML = `
        <span class="pal-ico">${escapeHtml(item.icon)}</span>
        <span class="pal-meta"><strong>${escapeHtml(item.title)}</strong><small>${escapeHtml(item.sub)}</small></span>
        <span class="pal-hint">${escapeHtml(item.hint)}</span>
      `;
      row.addEventListener("mouseenter", () => { pIndex = idx; highlight(); });
      row.addEventListener("click", () => runFloating(idx));
      pList.appendChild(row);
    });
  }
  function highlight() {
    pList.querySelectorAll(".pal-row").forEach((el, i) => el.classList.toggle("active", i === pIndex));
  }
  function runFloating(idx) {
    const item = pItems[idx];
    if (!item) return;
    backdrop.hidden = true;
    item.run();
  }
  function openPalette() {
    backdrop.hidden = false;
    pInput.value = "";
    pIndex = 0;
    renderFloating();
    requestAnimationFrame(() => pInput.focus());
  }

  document.querySelectorAll("[data-open-palette]").forEach((el) => el.addEventListener("click", openPalette));
  backdrop.addEventListener("click", (e) => { if (e.target === backdrop) backdrop.hidden = true; });
  pInput.addEventListener("input", () => { pIndex = 0; renderFloating(); });
  pInput.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { e.preventDefault(); pIndex = (pIndex + 1) % Math.max(1, pItems.length); highlight(); }
    if (e.key === "ArrowUp") { e.preventDefault(); pIndex = (pIndex - 1 + pItems.length) % Math.max(1, pItems.length); highlight(); }
    if (e.key === "Enter") { e.preventDefault(); runFloating(pIndex); }
    if (e.key === "Escape") { e.preventDefault(); backdrop.hidden = true; }
  });
  window.addEventListener("keydown", (e) => {
    if ((e.metaKey || e.ctrlKey) && (e.key.toLowerCase() === "t" || e.key.toLowerCase() === "k")) {
      e.preventDefault();
      openPalette();
    } else if (e.key === "Escape" && !backdrop.hidden) {
      backdrop.hidden = true;
    }
  });

  // Inline Command Bar
  const inlineInput = document.getElementById("inline-palette-input");
  const inlineResults = document.getElementById("inline-palette-results");
  function renderInline() {
    const items = buildItems(inlineInput.value).slice(0, 4);
    inlineResults.innerHTML = "";
    items.forEach((item) => {
      const row = document.createElement("button");
      row.type = "button";
      row.className = "pal-row";
      row.innerHTML = `
        <span class="pal-ico">${escapeHtml(item.icon)}</span>
        <span class="pal-meta"><strong>${escapeHtml(item.title)}</strong><small>${escapeHtml(item.sub)}</small></span>
        <span class="pal-hint">${escapeHtml(item.hint)}</span>
      `;
      row.addEventListener("click", () => item.run());
      inlineResults.appendChild(row);
    });
  }
  inlineInput.addEventListener("input", renderInline);
  document.querySelectorAll(".examples button").forEach((b) => b.addEventListener("click", () => {
    inlineInput.value = b.textContent;
    renderInline();
    inlineInput.focus();
  }));

  renderInline();
})();
