(() => {
  "use strict";

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
  const prefersReduced = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  const esc = (s) =>
    String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

  let motionPaused = prefersReduced();
  let heroVisible = true;
  let rafId = null;

  /* ========================================================================
     1. OPTIMIZED 3D DAYLIGHT MIRA PLANET SILHOUETTE
     Pauses rAF automatically when hero leaves viewport or tab is hidden.
     ======================================================================== */

  const planetCanvas = $("#planet-canvas");
  const ctx = planetCanvas.getContext("2d");

  const SPACE_RGB = {
    work: { r: 104, g: 112, b: 196 },
    personal: { r: 190, g: 116, b: 54 },
    reading: { r: 46, g: 132, b: 98 },
  };
  let targetRGB = { ...SPACE_RGB.work };
  let curRGB = { ...SPACE_RGB.work };

  const dust = Array.from({ length: 96 }, (_, i) => ({
    angle: (i / 96) * Math.PI * 2 + (i % 5) * 0.17,
    radiusMul: 1.4 + ((i * 41) % 100) / 220,
    speed: 0.0009 + ((i * 17) % 9) * 0.00014,
    size: 0.85 + ((i * 11) % 7) * 0.13,
    alpha: 0.15 + ((i * 19) % 8) * 0.028,
  }));

  let w = 0, h = 0, px = 0, py = 0, spx = 0, spy = 0;

  function resizePlanet() {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const rect = planetCanvas.getBoundingClientRect();
    w = rect.width;
    h = rect.height;
    planetCanvas.width = Math.round(w * dpr);
    planetCanvas.height = Math.round(h * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    renderPlanet(performance.now());
  }

  window.addEventListener("pointermove", (e) => {
    if (!heroVisible) return;
    px = (e.clientX / window.innerWidth - 0.5) * 2;
    py = (e.clientY / window.innerHeight - 0.5) * 2;
  }, { passive: true });

  function drawStar(x, y, r, rgb) {
    ctx.save();
    ctx.translate(x, y);
    const halo = ctx.createRadialGradient(0, 0, 0, 0, 0, r * 2.5);
    halo.addColorStop(0, `rgba(${rgb}, 0.18)`);
    halo.addColorStop(1, "rgba(247, 248, 250, 0)");
    ctx.fillStyle = halo;
    ctx.beginPath();
    ctx.arc(0, 0, r * 2.5, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = "rgba(15, 23, 42, 0.28)";
    ctx.beginPath();
    const inner = r * 0.22;
    for (let i = 0; i < 8; i++) {
      const a = (i * Math.PI) / 4;
      const d = i % 2 === 0 ? r : inner;
      if (i === 0) ctx.moveTo(Math.cos(a) * d, Math.sin(a) * d);
      else ctx.lineTo(Math.cos(a) * d, Math.sin(a) * d);
    }
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  }

  function renderPlanet(time) {
    if (!w || !h) return;
    curRGB.r += (targetRGB.r - curRGB.r) * 0.05;
    curRGB.g += (targetRGB.g - curRGB.g) * 0.05;
    curRGB.b += (targetRGB.b - curRGB.b) * 0.05;
    spx += (px - spx) * 0.045;
    spy += (py - spy) * 0.045;

    const rgb = `${Math.round(curRGB.r)}, ${Math.round(curRGB.g)}, ${Math.round(curRGB.b)}`;
    ctx.clearRect(0, 0, w, h);

    const scrollRatio = Math.min(1, window.scrollY / Math.max(1, h * 0.85));
    const sceneAlpha = Math.max(0.06, 1 - scrollRatio * 0.82);

    const cx = w * 0.5 + spx * 18;
    const cy = h * 0.49 + spy * 11 - scrollRatio * 68;
    const R = Math.min(w * 0.23, h * 0.29, 210);

    ctx.save();
    ctx.globalAlpha = sceneAlpha;

    const mist = ctx.createRadialGradient(cx + R * 0.24, cy - R * 0.3, R * 0.2, cx, cy, R * 2.35);
    mist.addColorStop(0, `rgba(${rgb}, 0.085)`);
    mist.addColorStop(0.55, "rgba(216, 224, 238, 0.25)");
    mist.addColorStop(1, "rgba(247, 248, 250, 0)");
    ctx.fillStyle = mist;
    ctx.beginPath();
    ctx.arc(cx, cy, R * 2.35, 0, Math.PI * 2);
    ctx.fill();

    const tilt = -0.34 + spx * 0.04;
    const pitch = 0.28 + spy * 0.04;

    const drawRingHalf = (front) => {
      ctx.save();
      ctx.translate(cx, cy);
      ctx.rotate(tilt);

      const ribbons = [
        { rx: R * 1.66, lw: 15, a: front ? 0.11 : 0.04 },
        { rx: R * 1.56, lw: 2.5, a: front ? 0.24 : 0.08 },
        { rx: R * 1.44, lw: 1.0, a: front ? 0.15 : 0.05 },
      ];
      for (const rib of ribbons) {
        const ry = rib.rx * pitch;
        ctx.beginPath();
        if (front) ctx.ellipse(0, 0, rib.rx, ry, 0, 0, Math.PI);
        else ctx.ellipse(0, 0, rib.rx, ry, 0, Math.PI, Math.PI * 2);

        const g = ctx.createLinearGradient(-rib.rx, 0, rib.rx, 0);
        g.addColorStop(0, `rgba(15, 23, 42, ${rib.a * 0.15})`);
        g.addColorStop(0.45, `rgba(15, 23, 42, ${rib.a})`);
        g.addColorStop(0.75, `rgba(${rgb}, ${rib.a * 1.05})`);
        g.addColorStop(1, `rgba(15, 23, 42, ${rib.a * 0.15})`);
        ctx.strokeStyle = g;
        ctx.lineWidth = rib.lw;
        ctx.lineCap = "round";
        ctx.stroke();
      }

      for (const d of dust) {
        if (!motionPaused) d.angle += d.speed;
        const s = Math.sin(d.angle);
        if ((front && s < 0) || (!front && s >= 0)) continue;
        ctx.fillStyle = `rgba(15, 23, 42, ${(d.alpha * (front ? 1 : 0.35)).toFixed(3)})`;
        ctx.beginPath();
        ctx.arc(Math.cos(d.angle) * R * d.radiusMul, s * R * d.radiusMul * pitch, d.size, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.restore();
    };

    drawRingHalf(false);

    ctx.save();
    ctx.beginPath();
    ctx.arc(cx, cy, R, 0, Math.PI * 2);
    const sphereGrad = ctx.createRadialGradient(cx - R * 0.34, cy - R * 0.36, R * 0.08, cx + R * 0.12, cy + R * 0.16, R * 1.15);
    sphereGrad.addColorStop(0, "#FFFFFF");
    sphereGrad.addColorStop(0.52, "#EBEEF5");
    sphereGrad.addColorStop(0.86, "#D8DFEC");
    sphereGrad.addColorStop(1, "#C5D0E2");
    ctx.fillStyle = sphereGrad;
    ctx.fill();

    const rimGrad = ctx.createLinearGradient(cx - R, cy - R, cx + R, cy + R);
    rimGrad.addColorStop(0, "rgba(255, 255, 255, 0.95)");
    rimGrad.addColorStop(0.5, `rgba(${rgb}, 0.16)`);
    rimGrad.addColorStop(1, "rgba(15, 23, 42, 0.12)");
    ctx.strokeStyle = rimGrad;
    ctx.lineWidth = 1.4;
    ctx.stroke();

    ctx.clip();
    const rot = motionPaused ? 0.45 : time * 0.00016;
    ctx.strokeStyle = "rgba(15, 23, 42, 0.045)";
    ctx.lineWidth = 1;
    for (let m = 0; m < 3; m++) {
      const rx = Math.max(2, Math.abs(Math.cos(rot + (m * Math.PI) / 3)) * R);
      ctx.beginPath();
      ctx.ellipse(cx, cy, rx, R, -0.22, 0, Math.PI * 2);
      ctx.stroke();
    }

    ctx.save();
    ctx.translate(cx, cy + R * 0.06);
    ctx.rotate(tilt);
    ctx.beginPath();
    ctx.ellipse(0, 0, R * 1.56, R * 1.56 * pitch, 0, 0.08, Math.PI - 0.08);
    ctx.strokeStyle = "rgba(15, 23, 42, 0.055)";
    ctx.lineWidth = 12;
    ctx.stroke();
    ctx.restore();
    ctx.restore();

    drawRingHalf(true);

    const bob = motionPaused ? 0 : Math.sin(time * 0.0016) * 4.5;
    drawStar(cx + R * 1.12 + spx * 8, cy - R * 0.88 + bob + spy * 6, 15, rgb);
    ctx.restore();
  }

  function startLoop() {
    if (rafId !== null || document.hidden || !heroVisible) return;
    const tick = (t) => {
      if (document.hidden || !heroVisible) {
        rafId = null;
        return;
      }
      renderPlanet(t);
      rafId = requestAnimationFrame(tick);
    };
    rafId = requestAnimationFrame(tick);
  }

  function stopLoop() {
    if (rafId !== null) {
      cancelAnimationFrame(rafId);
      rafId = null;
    }
  }

  if ("IntersectionObserver" in window) {
    new IntersectionObserver(
      (entries) => {
        heroVisible = entries[0].isIntersecting;
        if (heroVisible) startLoop();
        else stopLoop();
      },
      { threshold: 0 }
    ).observe($("#top"));
  }

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) stopLoop();
    else startLoop();
  });

  /* ========================================================================
     2. 1:1 AUTHENTIC MIRA BROWSER REPLICA ENGINE
     ======================================================================== */

  const SPACES = {
    work: {
      name: "Work",
      theme: "lavender",
      icon: `<svg viewBox="0 0 16 16" aria-hidden="true"><rect x="2.2" y="5" width="11.6" height="8" rx="1.8"/><path d="M5.6 5V3.7A1.2 1.2 0 0 1 6.8 2.5h2.4a1.2 1.2 0 0 1 1.2 1.2V5"/></svg>`,
      folder: { name: "Open Source", tabs: ["github"] },
      today: ["swift", "hn"],
      splitPair: ["github", "swift"],
    },
    personal: {
      name: "Personal",
      theme: "sand",
      icon: `<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M2.5 7.6 8 3l5.5 4.6M4.2 6.8v5.7h7.6V6.8"/></svg>`,
      folder: { name: "Saved", tabs: ["essay"] },
      today: ["apple", "github"],
      splitPair: ["essay", "apple"],
    },
    reading: {
      name: "Reading",
      theme: "forest",
      icon: `<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M2.8 4a2.6 2.6 0 0 1 2.6-.2L8 5l2.6-1.2A2.6 2.6 0 0 1 13.2 4v8.2a2.6 2.6 0 0 0-2.6-.2L8 13.2 5.4 12a2.6 2.6 0 0 0-2.6.2V4Z"/></svg>`,
      folder: { name: "Essays", tabs: ["essay", "webkit"] },
      today: ["hn"],
      splitPair: ["essay", "webkit"],
    },
  };

  const TABS = {
    github: {
      host: "github.com",
      title: "GitHub - unitybtw/mira",
      favBg: "#24292F",
      favText: "G",
      render(reader) {
        if (reader) return renderReaderSheet("github.com", "Mira — Native macOS Browser", "Mira is an open-source macOS browser focused on calm productivity, fluid spring-animated UI, and strict privacy. Pure Swift, SwiftUI, and WKWebView in ~19,000 lines with zero Electron overhead.");
        return `
          <div class="sim-gh">
            <div class="sim-gh-top">
              <div class="sim-gh-brand"><span translate="no">unitybtw / mira</span></div>
              <span class="sim-gh-pill">Public</span>
            </div>
            <div class="sim-gh-tabs">
              <span class="on">Code</span><span>Issues</span><span>Pull requests</span><span>Actions</span>
            </div>
            <div class="sim-gh-body">
              <div class="sim-gh-repo"><span translate="no">mira</span><span class="sim-gh-pill">MIT License</span></div>
              <p class="sim-gh-about">A fast, native, Arc-inspired macOS browser built with Swift, SwiftUI, and WebKit. Privacy-first, local AI built in, zero Xcode required to build.</p>
              <span class="sim-gh-link">mira-browser.vercel.app</span>
              <div class="sim-gh-tree">
                <div class="sim-gh-tree-hdr"><strong>unitybtw</strong><span>main · 0 warnings</span></div>
                <div class="sim-gh-row"><span>Resources</span><span>AppIcon, Info.plist, Entitlements</span></div>
                <div class="sim-gh-row"><span>Sources/Mira</span><span>Model &amp; SwiftUI Views</span></div>
                <div class="sim-gh-row"><span>scripts</span><span>build-app.sh, make-icon.sh</span></div>
                <div class="sim-gh-row"><span>website</span><span>Interactive landing page</span></div>
              </div>
            </div>
          </div>`;
      },
    },
    swift: {
      host: "swift.org",
      title: "Swift Programming Language",
      favBg: "#F05138",
      favText: "S",
      render(reader) {
        if (reader) return renderReaderSheet("swift.org", "Swift Programming Language", "Swift is a powerful, flexible, multiplatform programming language. Mira compiles in Swift 5 language mode using only macOS Command Line Tools, without needing a full Xcode download.");
        return `
          <div class="sim-swift">
            <div class="sim-swift-nav"><span translate="no">Swift</span><span aria-hidden="true">≡</span></div>
            <div class="sim-swift-hero">
              <h3>Swift is the powerful, flexible, multiplatform programming language.</h3>
              <p>Fast. Expressive. Safe.</p>
              <span class="sim-swift-btn">Install</span>
              <span class="sim-swift-meta">Tools for macOS, Linux, and Windows</span>
            </div>
          </div>`;
      },
    },
    hn: {
      host: "news.ycombinator.com",
      title: "Hacker News",
      favBg: "#FF6600",
      favText: "Y",
      render(reader) {
        if (reader) return renderReaderSheet("news.ycombinator.com", "Show HN: Mira — Native Swift Browser for Mac", "Built with pure SwiftUI and WKWebView. Supports vertical tabs, isolated Spaces, Split View, AES-GCM Keychain password vault, and 100% local AI.");
        return `
          <div class="sim-light-page">
            <span class="sim-lp-meta">Hacker News · Front Page</span>
            <h3>Top discussions</h3>
            <ul class="sim-hn-list">
              <li><strong>Show HN: Mira — A native Swift &amp; WebKit browser for macOS</strong><span>248 points · 94 comments · github.com/unitybtw/mira</span></li>
              <li><strong>Why isolated WKContentWorlds matter for browser extensions</strong><span>184 points · 51 comments · webkit.org</span></li>
              <li><strong>Zero-cloud on-device models on Apple Silicon</strong><span>142 points · 67 comments · apple.com</span></li>
              <li><strong>Building macOS apps with Swift Package Manager only</strong><span>119 points · 38 comments · swift.org</span></li>
            </ul>
          </div>`;
      },
    },
    apple: {
      host: "developer.apple.com",
      title: "Apple Developer",
      favBg: "#1D1D1F",
      favText: "A",
      render(reader) {
        if (reader) return renderReaderSheet("developer.apple.com", "WKWebView & WKContentWorld", "Use isolated content worlds to execute browser features separately from untrusted page scripts, keeping autofill and reader overlays protected.");
        return `
          <div class="sim-light-page">
            <span class="sim-lp-meta">Apple Developer Documentation</span>
            <h3>WKWebView &amp; FoundationModels</h3>
            <p>Combine hardware-accelerated WebKit rendering with macOS 26 Liquid Glass materials and on-device Apple Intelligence.</p>
            <ul class="sim-hn-list">
              <li><strong>WKContentWorld</strong><span>Isolate script message handlers from .page JavaScript.</span></li>
              <li><strong>WKWebsiteDataStore</strong><span>Give each Space its own cookie and storage container.</span></li>
              <li><strong>WKWebExtensionController</strong><span>Load unpacked or zipped Safari Web Extensions directly.</span></li>
            </ul>
          </div>`;
      },
    },
    webkit: {
      host: "webkit.org",
      title: "WebKit Security Architecture",
      favBg: "#1B87F5",
      favText: "W",
      render() {
        return renderReaderSheet("webkit.org", "Isolated Content Worlds", "Every Mira capability — Password Autofill, Reader Mode, Page Translator, Boosts, and AI Agent — executes in its own dedicated WKContentWorld. Page scripts can never inspect or intercept Mira handlers.");
      },
    },
    essay: {
      host: "mira.local",
      title: "On Calm Software",
      favBg: "#2F855A",
      favText: "R",
      render() {
        return renderReaderSheet("Reader Mode · 3 min read", "Software should stay out of your way.", "Most modern browsers fight for your attention with horizontal tab slivers, sidebars full of cloud upsells, and gigabytes of bundled runtime overhead. Mira starts from the opposite premise: keep tabs vertical, separate spaces cleanly, and keep every computation on your Mac.", true);
      },
    },
  };

  function renderReaderSheet(meta, title, body, sepia = false) {
    return `
      <div class="sim-light-page${sepia ? " is-sepia" : ""}">
        <span class="sim-lp-meta">${esc(meta)}</span>
        <h3>${esc(title)}</h3>
        <p>${esc(body)}</p>
        <p>Strict Content Security Policy (<code>default-src 'none'</code>) ensures scripts, trackers, and meta redirects cannot run inside Reader Mode.</p>
      </div>`;
  }

  const state = {
    space: "work",
    themeOverride: null,
    primaryTab: "github",
    secondaryTab: "swift",
    focusedPane: "primary",
    folderOpen: true,
    sidebarOpen: true,
    libraryOpen: false,
    split: false,
    aiOpen: false,
    aiMode: "chat",
    paletteOpen: false,
    paletteExpanded: false,
    paletteHi: 0,
    readerTabs: new Set(),
    bookmarks: new Set(["github", "swift"]),
    history: ["github"],
    historyIdx: 0,
    realCapture: false,
    aiMessages: [],
  };

  const miraShell = $("#mira-shell");
  const miraWin = $("#mira-window");
  const spaceScroll = $("#m-space-scroll");
  const hostEl = $("#m-host");
  const panePrimary = $("#pane-primary");
  const paneSecondary = $("#pane-secondary");
  const panePrimaryBody = $("#pane-primary-body");
  const paneSecondaryBody = $("#pane-secondary-body");
  const webcardWrap = $("#m-webcard-wrap");
  const paletteEl = $("#m-palette");
  const palInput = $("#m-pal-input");
  const palResults = $("#m-pal-results");
  const aiFeed = $("#ai-feed");
  const aiModes = $(".ai-modes");
  const toastEl = $("#m-toast");
  let toastTimer = null;

  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add("is-shown");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove("is-shown"), 1800);
  }

  function activeTabID() {
    return state.split && state.focusedPane === "secondary" ? state.secondaryTab : state.primaryTab;
  }

  function selectTab(id, recordHistory = true) {
    if (!TABS[id]) return;
    if (state.split && state.focusedPane === "secondary") {
      if (id === state.primaryTab) state.focusedPane = "primary";
      else state.secondaryTab = id;
    } else {
      if (state.split && id === state.secondaryTab) state.focusedPane = "secondary";
      else state.primaryTab = id;
    }
    if (recordHistory && state.history[state.historyIdx] !== id) {
      state.history = state.history.slice(0, state.historyIdx + 1);
      state.history.push(id);
      state.historyIdx = state.history.length - 1;
    }
    renderMira();
  }

  function renderSidebarTabs() {
    const sp = SPACES[state.space];
    const current = activeTabID();
    const isSplitTab = (id) => state.split && (id === state.primaryTab || id === state.secondaryTab);

    const rowHTML = (id, isChild = false) => {
      const t = TABS[id];
      const sel = id === current;
      return `<button type="button" class="m-tab-row${isChild ? " is-child" : ""}${sel ? " is-selected" : ""}" data-tab="${id}">
        <span class="m-tab-fav" style="background:${t.favBg}">${esc(t.favText)}</span>
        <span class="m-tab-label">${esc(t.title)}</span>
        ${isSplitTab(id) ? `<svg class="m-tab-split-ind" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="3" width="12" height="10" rx="2"/><path d="M8 3v10"/></svg>` : ""}
      </button>`;
    };

    const folderTabs = state.folderOpen
      ? sp.folder.tabs
      : sp.folder.tabs.filter((id) => id === current);

    spaceScroll.innerHTML = `
      <div class="m-space-hdr">${sp.icon}<span>${esc(sp.name)}</span></div>
      <button type="button" class="m-folder-row" id="btn-folder-toggle" aria-expanded="${state.folderOpen}">
        <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M2 4.5A1.5 1.5 0 0 1 3.5 3h3l1.3 1.5h4.7A1.5 1.5 0 0 1 14 6v5.5a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 2 11.5Z"/></svg>
        <span>${esc(sp.folder.name)}</span>
      </button>
      ${folderTabs.map((id) => rowHTML(id, true)).join("")}
      <div class="m-today-divider"></div>
      <button type="button" class="m-new-tab-row" id="btn-new-tab-row">
        <span aria-hidden="true">+</span><span>New Tab</span>
      </button>
      ${sp.today.map((id) => rowHTML(id, false)).join("")}
    `;
  }

  function renderLibrary() {
    const list = $("#m-lib-list");
    list.innerHTML = [...state.bookmarks]
      .map((id) => {
        const t = TABS[id];
        if (!t) return "";
        return `<button type="button" class="m-lib-row" data-lib-tab="${id}">
          <strong>${esc(t.title)}</strong>
          <span>${esc(t.host)}</span>
        </button>`;
      })
      .join("");
  }

  function renderAI() {
    aiModes.dataset.active = state.aiMode;
    $$("[data-ai-mode]").forEach((b) => b.setAttribute("aria-selected", String(b.dataset.aiMode === state.aiMode)));

    if (!state.aiMessages.length) {
      const prompts = state.aiMode === "chat"
        ? ["Summarize this page", "List the key points", "Check privacy & trackers"]
        : ["Group today’s tabs by topic", "Open Swift.org in Split View"];
      aiFeed.innerHTML = `
        <div class="ai-msg-bot">${state.aiMode === "chat"
          ? "Ask anything about this page. Everything runs locally on your Mac."
          : "Agent mode navigates and acts on pages locally, confirming before risky steps."}</div>
        ${prompts.map((p) => `<button type="button" class="ai-suggest" data-ai-quick="${esc(p)}">${esc(p)}</button>`).join("")}
      `;
    } else {
      aiFeed.innerHTML = state.aiMessages
        .map((m) => `<div class="${m.role === "user" ? "ai-msg-user" : "ai-msg-bot"}">${esc(m.text)}</div>`)
        .join("");
      aiFeed.scrollTop = aiFeed.scrollHeight;
    }
  }

  function sendAIMessage(text) {
    const clean = text.trim();
    if (!clean) return;
    state.aiMessages.push({ role: "user", text: clean });
    const tab = TABS[activeTabID()];
    let reply = `On-device summary of ${tab.host}: Built natively with Swift & WebKit, isolated content worlds active, 0 cloud requests made.`;
    const lower = clean.toLowerCase();
    if (lower.includes("split")) {
      state.split = true;
      state.secondaryTab = "swift";
      reply = "Opened Swift.org beside your current page in Split View.";
    } else if (lower.includes("group") || lower.includes("tidy")) {
      reply = "Clustered today’s tabs into Engineering (GitHub, Swift.org) and News (Hacker News). Press ⌥⌘E anytime with one-click Undo.";
    } else if (lower.includes("privacy") || lower.includes("tracker")) {
      reply = `Privacy audit for ${tab.host}: HTTPS verified, 0 trackers allowed, feature scripts isolated in dedicated WKContentWorlds.`;
    }
    state.aiMessages.push({ role: "bot", text: reply });
    renderMira();
  }

  function renderMira() {
    const sp = SPACES[state.space];
    const current = activeTabID();
    const theme = state.themeOverride || sp.theme;

    document.documentElement.dataset.space = state.space;
    targetRGB = { ...SPACE_RGB[state.space] };
    miraWin.dataset.theme = theme;
    miraWin.dataset.sidebar = state.sidebarOpen ? "open" : "closed";
    miraWin.dataset.library = String(state.libraryOpen);
    miraWin.dataset.split = String(state.split);
    miraWin.dataset.ai = String(state.aiOpen);
    miraWin.dataset.palette = String(state.paletteOpen);

    hostEl.textContent = TABS[current].host;
    $("#btn-back").disabled = state.historyIdx <= 0;
    $("#btn-fwd").disabled = state.historyIdx >= state.history.length - 1;
    $("#act-reader").classList.toggle("is-on", state.readerTabs.has(current));
    $("#act-bookmark").classList.toggle("is-on", state.bookmarks.has(current));
    $("#btn-library").classList.toggle("is-active", state.libraryOpen);
    $("#btn-ai").classList.toggle("is-active", state.aiOpen);
    $("#m-library-view").setAttribute("aria-hidden", String(!state.libraryOpen));
    $("#m-ai-panel").setAttribute("aria-hidden", String(!state.aiOpen));
    $("#m-palette-backdrop").setAttribute("aria-hidden", String(!state.paletteOpen));

    $$(".m-fav-tile").forEach((b) => b.classList.toggle("is-selected", b.dataset.tab === current));
    $$(".m-space-ic").forEach((b) => b.classList.toggle("is-active", b.dataset.pickSpace === state.space));
    $$(".chip[data-pick-space]").forEach((b) => b.classList.toggle("is-selected", b.dataset.pickSpace === state.space));

    renderSidebarTabs();
    if (state.libraryOpen) renderLibrary();

    panePrimary.classList.toggle("is-focused", !state.split || state.focusedPane === "primary");
    paneSecondary.classList.toggle("is-focused", state.split && state.focusedPane === "secondary");
    paneSecondary.setAttribute("aria-hidden", String(!state.split));
    panePrimaryBody.innerHTML = TABS[state.primaryTab].render(state.readerTabs.has(state.primaryTab));
    paneSecondaryBody.innerHTML = TABS[state.secondaryTab].render(state.readerTabs.has(state.secondaryTab));

    if (state.aiOpen) renderAI();
    miraShell.classList.toggle("is-real", state.realCapture);
    $("#real-capture").setAttribute("aria-hidden", String(!state.realCapture));
  }

  /* --- Exact Liquid Glass Command Palette Logic (CommandPalette.swift) --- */
  function quickCompute(raw) {
    const q = raw.trim();
    if (!q) return null;
    if (/^[\d\s+\-*/().]+$/.test(q) && /[+\-*/]/.test(q)) {
      try {
        const v = Function(`"use strict"; return (${q});`)();
        if (typeof v === "number" && Number.isFinite(v)) {
          const fmt = Number.isInteger(v) ? new Intl.NumberFormat().format(v) : Number(v.toFixed(4)).toString();
          return { title: `= ${fmt}`, sub: "Copy result", hint: "Copy ↵", copy: String(v) };
        }
      } catch { /* ignore */ }
    }
    const m = q.match(/^(-?\d+(?:\.\d+)?)\s*(km|mi|kg|lb|c|f)\s+(?:to|in)\s+(km|mi|kg|lb|c|f)$/i);
    if (m) {
      const n = parseFloat(m[1]), a = m[2].toLowerCase(), b = m[3].toLowerCase();
      let res = null;
      if (a === "km" && b === "mi") res = `${(n * 0.621371).toFixed(2)} mi`;
      else if (a === "mi" && b === "km") res = `${(n * 1.60934).toFixed(2)} km`;
      else if (a === "kg" && b === "lb") res = `${(n * 2.20462).toFixed(2)} lb`;
      else if (a === "lb" && b === "kg") res = `${(n * 0.453592).toFixed(2)} kg`;
      else if (a === "c" && b === "f") res = `${((n * 9) / 5 + 32).toFixed(1)} °F`;
      else if (a === "f" && b === "c") res = `${(((n - 32) * 5) / 9).toFixed(1)} °C`;
      if (res) return { title: `= ${res}`, sub: `${n} ${a}, copy result`, hint: "Copy ↵", copy: res };
    }
    const tm = q.match(/^time(?:\s+in)?\s+([a-z\s]+)$/i);
    if (tm) {
      const city = tm[1].trim().toLowerCase();
      const zones = { tokyo: "Asia/Tokyo", istanbul: "Europe/Istanbul", london: "Europe/London", "new york": "America/New_York", berlin: "Europe/Berlin" };
      if (zones[city]) {
        const t = new Intl.DateTimeFormat("en-US", { timeZone: zones[city], hour: "2-digit", minute: "2-digit" }).format(new Date());
        const name = city[0].toUpperCase() + city.slice(1);
        return { title: `${name} · ${t}`, sub: "World Clock", hint: "Copy ↵", copy: `${name} ${t}` };
      }
    }
    return null;
  }

  let palItems = [];

  function renderPalette() {
    const q = palInput.value.trim();
    const expanded = q.length > 0 || state.paletteExpanded;
    paletteEl.dataset.expanded = String(expanded);
    if (!expanded) {
      palItems = [];
      palResults.innerHTML = "";
      return;
    }

    const ql = q.toLowerCase();
    const list = [];
    const ans = quickCompute(q);
    if (ans) {
      list.push({
        sec: "Quick Answer",
        title: ans.title,
        sub: ans.sub,
        hint: ans.hint,
        run: () => {
          navigator.clipboard?.writeText(ans.copy);
          showToast(`Copied ${ans.title.replace(/^=\s*/, "")}`);
        },
      });
    }

    for (const [id, t] of Object.entries(TABS)) {
      if (!ql || t.title.toLowerCase().includes(ql) || t.host.includes(ql)) {
        list.push({
          sec: "Open Tabs",
          title: t.title,
          sub: t.host,
          hint: "Switch ↵",
          run: () => selectTab(id),
        });
      }
    }

    const commands = [
      { title: state.split ? "Close Split View" : "New Tab in Split View", sub: "Side-by-side browsing", hint: "⌃⇧=", run: () => { state.split = !state.split; renderMira(); } },
      { title: "Chat with Mira AI", sub: "On this Mac", hint: "⌘E", run: () => { state.aiOpen = true; renderMira(); } },
      { title: "Toggle Reader Mode", sub: "Clean typographic article view", hint: "⇧⌘R", run: () => toggleReader() },
      { title: "Theme: Lavender", sub: "Switch Space gradient", hint: "Theme", run: () => { state.themeOverride = "lavender"; renderMira(); } },
      { title: "Theme: Sand (Light)", sub: "Switch Space gradient", hint: "Theme", run: () => { state.themeOverride = "sand"; renderMira(); } },
      { title: "Theme: Forest", sub: "Switch Space gradient", hint: "Theme", run: () => { state.themeOverride = "forest"; renderMira(); } },
    ];
    for (const c of commands) {
      if (!ql || c.title.toLowerCase().includes(ql) || c.sub.toLowerCase().includes(ql)) {
        list.push({ sec: "Commands", ...c });
      }
    }

    palItems = list.slice(0, 7);
    state.paletteHi = Math.min(state.paletteHi, Math.max(0, palItems.length - 1));
    let lastSec = null;
    palResults.innerHTML = palItems
      .map((it, i) => {
        const hdr = it.sec !== lastSec ? `<div class="m-pal-sec">${esc((lastSec = it.sec))}</div>` : "";
        return `${hdr}<button type="button" class="m-pal-item${i === state.paletteHi ? " is-hi" : ""}" data-pi="${i}" role="option" aria-selected="${i === state.paletteHi}">
          <span class="m-pal-item-l"><strong>${esc(it.title)}</strong><span>${esc(it.sub)}</span></span>
          <small>${esc(it.hint)}</small>
        </button>`;
      })
      .join("");
  }

  function openPalette(expand = false) {
    state.paletteOpen = true;
    state.paletteExpanded = expand;
    state.paletteHi = 0;
    palInput.value = "";
    renderMira();
    renderPalette();
    requestAnimationFrame(() => palInput.focus({ preventScroll: true }));
  }

  function closePalette() {
    state.paletteOpen = false;
    state.paletteExpanded = false;
    renderMira();
  }

  function toggleReader() {
    const id = activeTabID();
    if (state.readerTabs.has(id)) {
      state.readerTabs.delete(id);
      showToast("Exited Reader Mode");
    } else {
      state.readerTabs.add(id);
      showToast("Reader Mode");
    }
    renderMira();
  }

  /* --- Wiring all authentic Mira interactions --- */
  function pickSpace(id) {
    if (!SPACES[id]) return;
    state.space = id;
    state.themeOverride = null;
    state.primaryTab = SPACES[id].splitPair[0];
    state.secondaryTab = SPACES[id].splitPair[1];
    state.focusedPane = "primary";
    state.realCapture = false;
    syncRealCaptureBtn();
    renderMira();
  }

  $$("[data-pick-space]").forEach((b) => b.addEventListener("click", () => pickSpace(b.dataset.pickSpace)));
  $$(".m-fav-tile").forEach((b) => b.addEventListener("click", () => selectTab(b.dataset.tab)));

  spaceScroll.addEventListener("click", (e) => {
    if (e.target.closest("#btn-folder-toggle")) {
      state.folderOpen = !state.folderOpen;
      renderMira();
      return;
    }
    if (e.target.closest("#btn-new-tab-row")) {
      openPalette(false);
      return;
    }
    const row = e.target.closest("[data-tab]");
    if (row) selectTab(row.dataset.tab);
  });

  $("#m-lib-list").addEventListener("click", (e) => {
    const row = e.target.closest("[data-lib-tab]");
    if (row) {
      state.libraryOpen = false;
      selectTab(row.dataset.libTab);
    }
  });

  $("#btn-sidebar").addEventListener("click", () => { state.sidebarOpen = false; renderMira(); });
  $("#btn-reopen-sidebar").addEventListener("click", () => { state.sidebarOpen = true; renderMira(); });
  $("#btn-library").addEventListener("click", () => { state.libraryOpen = !state.libraryOpen; renderMira(); });
  $("#btn-lib-close").addEventListener("click", () => { state.libraryOpen = false; renderMira(); });
  $("#btn-open-palette").addEventListener("click", () => openPalette(false));
  $("#btn-new-tab-foot").addEventListener("click", () => openPalette(false));
  $("#btn-site-info").addEventListener("click", () => showToast(`HTTPS verified · ${TABS[activeTabID()].host}`));
  $("#btn-reload").addEventListener("click", () => showToast(`Reloaded ${TABS[activeTabID()].host}`));
  $("#btn-back").addEventListener("click", () => {
    if (state.historyIdx > 0) {
      state.historyIdx -= 1;
      selectTab(state.history[state.historyIdx], false);
    }
  });
  $("#btn-fwd").addEventListener("click", () => {
    if (state.historyIdx < state.history.length - 1) {
      state.historyIdx += 1;
      selectTab(state.history[state.historyIdx], false);
    }
  });

  $("#act-copy-link").addEventListener("click", () => {
    const url = `https://${TABS[activeTabID()].host}`;
    navigator.clipboard?.writeText(url);
    showToast(`Copied ${url}`);
  });
  $("#act-reader").addEventListener("click", toggleReader);
  $("#act-bookmark").addEventListener("click", () => {
    const id = activeTabID();
    if (state.bookmarks.has(id)) {
      state.bookmarks.delete(id);
      showToast("Removed bookmark");
    } else {
      state.bookmarks.add(id);
      showToast("Bookmarked");
    }
    renderMira();
  });

  $("#btn-ai").addEventListener("click", () => {
    state.aiOpen = !state.aiOpen;
    if (state.aiOpen) state.paletteOpen = false;
    renderMira();
  });
  $("#btn-ai-close").addEventListener("click", () => { state.aiOpen = false; renderMira(); });
  $("#btn-ai-clear").addEventListener("click", () => { state.aiMessages = []; renderAI(); });
  $$("[data-ai-mode]").forEach((b) => b.addEventListener("click", () => {
    state.aiMode = b.dataset.aiMode;
    state.aiMessages = [];
    renderAI();
  }));
  aiFeed.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-ai-quick]");
    if (btn) sendAIMessage(btn.dataset.aiQuick);
  });
  $("#ai-form").addEventListener("submit", (e) => {
    e.preventDefault();
    const inp = $("#ai-input");
    sendAIMessage(inp.value);
    inp.value = "";
  });

  /* Split View Pane Focus & SplitPaneBar actions */
  panePrimary.addEventListener("pointerdown", () => { if (state.split && state.focusedPane !== "primary") { state.focusedPane = "primary"; renderMira(); } });
  paneSecondary.addEventListener("pointerdown", () => { if (state.split && state.focusedPane !== "secondary") { state.focusedPane = "secondary"; renderMira(); } });

  webcardWrap.addEventListener("click", (e) => {
    const act = e.target.closest("[data-split-act]")?.dataset.splitAct;
    if (!act) return;
    if (act === "swap") {
      [state.primaryTab, state.secondaryTab] = [state.secondaryTab, state.primaryTab];
    } else if (act === "expand-primary" || act === "close-secondary") {
      state.split = false;
      state.focusedPane = "primary";
    } else if (act === "expand-secondary" || act === "close-primary") {
      state.primaryTab = state.secondaryTab;
      state.split = false;
      state.focusedPane = "primary";
    }
    renderMira();
  });

  /* Draggable Split Gutter + Double-click to even out (exact WebCard.swift!) */
  const gutter = $("#m-gutter");
  let draggingGutter = false;
  let wrapRect = null;

  function applyRatio(clientX) {
    if (!wrapRect) return;
    const pct = Math.min(72, Math.max(28, ((clientX - wrapRect.left) / wrapRect.width) * 100));
    webcardWrap.style.setProperty("--split-ratio", `${pct.toFixed(1)}%`);
  }

  gutter.addEventListener("pointerdown", (e) => {
    draggingGutter = true;
    wrapRect = webcardWrap.getBoundingClientRect();
    document.body.style.userSelect = "none";
    gutter.setPointerCapture(e.pointerId);
    applyRatio(e.clientX);
  });
  gutter.addEventListener("pointermove", (e) => { if (draggingGutter) applyRatio(e.clientX); });
  gutter.addEventListener("pointerup", () => {
    draggingGutter = false;
    wrapRect = null;
    document.body.style.userSelect = "";
  });
  gutter.addEventListener("dblclick", () => {
    webcardWrap.style.setProperty("--split-ratio", "50%");
    showToast("Split evened to 50 / 50");
  });
  gutter.addEventListener("keydown", (e) => {
    const cur = parseFloat(getComputedStyle(webcardWrap).getPropertyValue("--split-ratio")) || 52;
    if (e.key === "ArrowLeft") webcardWrap.style.setProperty("--split-ratio", `${Math.max(28, cur - 4)}%`);
    if (e.key === "ArrowRight") webcardWrap.style.setProperty("--split-ratio", `${Math.min(72, cur + 4)}%`);
  });

  /* Palette Events */
  $("#m-palette-backdrop").addEventListener("click", (e) => {
    if (e.target === $("#m-palette-backdrop")) closePalette();
  });
  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && state.paletteOpen) {
      closePalette();
    }
  });
  $("#m-pal-expand-btn").addEventListener("click", () => {
    state.paletteExpanded = !state.paletteExpanded;
    renderPalette();
    palInput.focus({ preventScroll: true });
  });
  palInput.addEventListener("input", () => { state.paletteHi = 0; renderPalette(); });
  palInput.addEventListener("keydown", (e) => {
    if (e.key === "Escape") { e.preventDefault(); closePalette(); return; }
    if (e.key === "ArrowDown") {
      e.preventDefault();
      if (!state.paletteExpanded && !palInput.value.trim()) { state.paletteExpanded = true; renderPalette(); return; }
      if (palItems.length) { state.paletteHi = (state.paletteHi + 1) % palItems.length; renderPalette(); }
    } else if (e.key === "ArrowUp" && palItems.length) {
      e.preventDefault();
      state.paletteHi = (state.paletteHi - 1 + palItems.length) % palItems.length;
      renderPalette();
    } else if (e.key === "Enter" && palItems[state.paletteHi]) {
      e.preventDefault();
      const fn = palItems[state.paletteHi].run;
      closePalette();
      fn();
    }
  });
  palResults.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-pi]");
    if (!btn) return;
    const fn = palItems[+btn.dataset.pi]?.run;
    closePalette();
    if (fn) fn();
  });

  /* Real macOS Screenshot Toggle */
  const realBtn = $("#toggle-real-capture");
  function syncRealCaptureBtn() {
    realBtn.setAttribute("aria-pressed", String(state.realCapture));
    realBtn.textContent = state.realCapture ? "Back to interactive Mira" : "Compare with real macOS screenshot";
  }
  realBtn.addEventListener("click", () => {
    state.realCapture = !state.realCapture;
    syncRealCaptureBtn();
    renderMira();
  });

  /* ========================================================================
     3. SCROLL-STORY CHOREOGRAPHY (Beats morph the real Mira replica smoothly)
     ======================================================================== */

  const beats = $$(".beat");
  let activeBeat = "spaces";

  function applyBeat(name) {
    if (activeBeat === name) return;
    activeBeat = name;
    beats.forEach((b) => b.classList.toggle("is-active", b.dataset.beat === name));

    if (state.realCapture) {
      state.realCapture = false;
      syncRealCaptureBtn();
    }

    if (name === "spaces") {
      state.split = false;
      state.aiOpen = false;
      state.paletteOpen = false;
      state.sidebarOpen = true;
    } else if (name === "split") {
      state.split = true;
      state.aiOpen = false;
      state.paletteOpen = false;
      state.primaryTab = "github";
      state.secondaryTab = "swift";
    } else if (name === "command") {
      state.split = true;
      state.aiOpen = false;
      state.paletteOpen = true;
      state.paletteExpanded = false;
      palInput.value = "";
      renderPalette();
    } else if (name === "ai") {
      state.split = false;
      state.paletteOpen = false;
      state.aiOpen = true;
      state.primaryTab = "github";
    }
    renderMira();
  }

  if ("IntersectionObserver" in window) {
    const beatIO = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (e.isIntersecting) applyBeat(e.target.dataset.beat);
        }
      },
      { rootMargin: "-36% 0px -44% 0px", threshold: 0 }
    );
    beats.forEach((b) => beatIO.observe(b));
  }

  beats.forEach((b) => {
    b.addEventListener("click", (e) => {
      if (e.target.closest("button")) return;
      applyBeat(b.dataset.beat);
    });
    b.addEventListener("keydown", (e) => {
      if ((e.key === "Enter" || e.key === " ") && e.target === b) {
        e.preventDefault();
        applyBeat(b.dataset.beat);
      }
    });
  });

  /* ========================================================================
     4. HEADER SCROLL, COPY COMMAND & MOTION CONTROL
     ======================================================================== */

  const header = $("#site-header");
  let scrollTick = false;
  window.addEventListener("scroll", () => {
    if (!scrollTick) {
      scrollTick = true;
      requestAnimationFrame(() => {
        scrollTick = false;
        header.classList.toggle("is-scrolled", window.scrollY > 24);
        if (heroVisible && motionPaused) renderPlanet(performance.now());
      });
    }
  }, { passive: true });

  const copyBtn = $("#copy-cmd");
  const copyStatus = $("#copy-status");
  let copyTimer = null;
  copyBtn.addEventListener("click", () => {
    navigator.clipboard?.writeText($("#build-cmd").textContent.trim());
    copyBtn.classList.add("is-copied");
    copyBtn.textContent = "Copied";
    copyStatus.textContent = "Build command copied to clipboard.";
    clearTimeout(copyTimer);
    copyTimer = setTimeout(() => {
      copyBtn.classList.remove("is-copied");
      copyBtn.textContent = "Copy command";
    }, 1800);
  });

  const motionBtn = $("#motion-btn");
  function syncMotionBtn() {
    motionBtn.textContent = motionPaused ? "Resume motion" : "Pause motion";
  }
  motionBtn.addEventListener("click", () => {
    motionPaused = !motionPaused;
    syncMotionBtn();
    renderPlanet(performance.now());
  });

  let resizeTimer = null;
  window.addEventListener("resize", () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(resizePlanet, 90);
  });

  /* Boot */
  renderMira();
  resizePlanet();
  syncMotionBtn();
  startLoop();
})();
