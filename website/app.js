// Mira interactive website: live browser preview + real ⌘T command palette
(() => {
  "use strict";

  const spaces = [
    { id: "ocean", name: "Personal", icon: "✦" },
    { id: "lavender", name: "Work", icon: "◆" },
    { id: "midnight", name: "Focus", icon: "☾" },
  ];

  const favorites = [
    { id: "fav-gh", title: "GitHub", host: "github.com", mark: "G", bg: "#181d25", kind: "github" },
    { id: "fav-apple", title: "Apple", host: "apple.com", mark: "", bg: "#1e293b", kind: "apple" },
    { id: "fav-swift", title: "Swift.org", host: "swift.org", mark: "S", bg: "#f05138", kind: "swift" },
    { id: "fav-dev", title: "Apple Dev", host: "developer.apple.com", mark: "D", bg: "#0a84ff", kind: "swiftui" },
  ];

  const defaultPinned = [
    { id: "pin-mira", title: "unitybtw/mira", host: "github.com", mark: "G", bg: "#181d25", kind: "github", folder: true },
    { id: "pin-sui", title: "SwiftUI Docs", host: "developer.apple.com", mark: "S", bg: "#0a84ff", kind: "swiftui", folder: true },
  ];

  const defaultToday = [
    { id: "t-swift", title: "Swift Documentation", host: "swift.org", mark: "S", bg: "#f05138", kind: "swift", category: "Development" },
    { id: "t-hn", title: "Hacker News", host: "news.ycombinator.com", mark: "Y", bg: "#ff6600", kind: "hn", category: "Reading" },
    { id: "t-wiki", title: "WebKit — Wikipedia", host: "en.wikipedia.org", mark: "W", bg: "#475569", kind: "webkit", category: "Reading" },
    { id: "t-wa", title: "WhatsApp", host: "web.whatsapp.com", mark: "W", bg: "#22c55e", kind: "chat", badge: "3", category: "Messages" },
    { id: "t-gh", title: "Pull request #42", host: "github.com", mark: "G", bg: "#24292f", kind: "github", category: "Development" },
  ];

  const pages = {
    github: {
      light: false,
      kicker: "unitybtw / mira",
      readerTitle: "Mira: A native, Arc-inspired macOS browser",
      summary: "Mira is an open-source macOS browser built with Swift, SwiftUI, and WebKit. It features Spaces, live tab dragging, split view, built-in ad blocking, and 100% local AI (Apple Intelligence, Ollama, LM Studio).",
      render: () => `
        <div class="gh-bar">
          <div class="gh-repo-name"><span>unitybtw / mira</span><span class="gh-pill">Public</span></div>
          <span class="gh-pill">MIT License</span>
        </div>
        <div class="gh-body">
          <div class="gh-tabs">
            <span class="active">Code</span><span>Issues</span><span>Pull requests</span><span>Actions</span>
          </div>
          <div class="gh-grid">
            <div class="gh-files">
              <div class="gh-row"><span>Sources/Mira</span><span>SwiftUI + WebKit</span></div>
              <div class="gh-row"><span>Resources</span><span>Adaptive icons</span></div>
              <div class="gh-row"><span>scripts</span><span>build-app.sh</span></div>
              <div class="gh-row"><span>website</span><span>mira-browser.vercel.app</span></div>
              <div class="gh-row"><span>README.md</span><span>Docs &amp; shortcuts</span></div>
              <div class="gh-row"><span>LICENSE</span><span>MIT License</span></div>
            </div>
            <div class="gh-about">
              <h4>About</h4>
              <p>A calm, fast macOS browser built natively with Swift, SwiftUI, and WebKit. Privacy-first with local AI.</p>
              <a class="gh-link" href="https://github.com/unitybtw/mira" target="_blank" rel="noopener">Open on GitHub →</a>
            </div>
          </div>
        </div>`,
    },
    swiftui: {
      light: false,
      readerTitle: "Declarative interfaces on macOS",
      summary: "SwiftUI powers Mira's sidebar, floating cards, Command Palette, and spring animations — compiled natively with Xcode Command Line Tools.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">developer.apple.com</div>
          <h3>SwiftUI Documentation</h3>
          <p>Declare the user interface and behavior for your app on every Apple platform with smooth spring physics and Liquid Glass materials.</p>
          <div class="web-cards">
            <div class="web-mini-card"><strong>ObservableObject</strong><span>Powers Mira's central BrowserStore and live tab updates.</span></div>
            <div class="web-mini-card"><strong>WKWebView</strong><span>Fast, energy-efficient native rendering with isolated content worlds.</span></div>
          </div>
        </div>`,
    },
    swift: {
      light: true,
      readerTitle: "Swift — Fast, safe, expressive",
      summary: "Mira compiles in ~12 seconds using Swift Package Manager and Xcode Command Line Tools, with zero full-Xcode requirement.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">swift.org</div>
          <h3>Swift Documentation</h3>
          <p>Mira is a single-target Swift Package Manager app written in Swift 5 language mode targeting macOS 15.4 and later.</p>
          <div class="web-cards">
            <div class="web-mini-card"><strong>Command Line Tools</strong><span>Run <code>scripts/build-app.sh</code> to bundle and sign Mira.app.</span></div>
            <div class="web-mini-card"><strong>Zero Dependencies</strong><span>Built strictly on native Apple frameworks.</span></div>
          </div>
        </div>`,
    },
    apple: {
      light: true,
      readerTitle: "Designed to feel at home on Mac",
      summary: "Adaptive dark and light vector icons match your macOS appearance automatically, alongside Liquid Glass on macOS 26+.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">apple.com</div>
          <h3>Built for macOS.</h3>
          <p>Mira follows native macOS conventions: responsive trackpad gestures, smooth springs, Touch ID password unlock, and on-device intelligence.</p>
          <div class="web-cards">
            <div class="web-mini-card"><strong>Liquid Glass</strong><span>Translucent chrome and floating cards on macOS 26+.</span></div>
            <div class="web-mini-card"><strong>Adaptive Dock Icon</strong><span>Switches between dark blue and monochrome white automatically.</span></div>
          </div>
        </div>`,
    },
    hn: {
      light: true,
      readerTitle: "Hacker News — Top Stories",
      summary: "Keep reading feeds tidy with Reader Mode, AI tab grouping, and automatic archiving after 12 hours.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">news.ycombinator.com</div>
          <h3>Hacker News</h3>
          <p>1. Show HN: Mira — an open-source, Arc-inspired native macOS browser</p>
          <p>2. Building a zero-dependency WebKit browser with Swift Package Manager</p>
          <p>3. On-device AI with Apple FoundationModels on macOS 26</p>
        </div>`,
    },
    webkit: {
      light: true,
      readerTitle: "WebKit — Fast, open browser engine",
      summary: "WebKit gives Mira native macOS performance, hardware-accelerated video, Picture-in-Picture, and strong process isolation.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">en.wikipedia.org</div>
          <h3>WebKit</h3>
          <p>WebKit is a browser engine developed by Apple and used in Safari and Mira. Each feature script in Mira runs inside its own isolated <code>WKContentWorld</code>.</p>
          <p>Click <strong>Reader</strong> in the toolbar above to switch this page into a distraction-free article view.</p>
        </div>`,
    },
    chat: {
      light: false,
      readerTitle: "WhatsApp Web Panel",
      summary: "Unread counts appear right on the tab row as badges. You can also dock chat apps as a persistent right-edge web panel.",
      render: () => `
        <div class="web-article">
          <div class="web-kicker">web.whatsapp.com</div>
          <h3>3 unread messages</h3>
          <p>Mira reads unread counts straight from page titles and renders crisp red badges on sidebar rows and favorite tiles.</p>
          <div class="web-cards">
            <div class="web-mini-card"><strong>Web Panels (⌥⌘P)</strong><span>Keep chat or music open beside any tab.</span></div>
            <div class="web-mini-card"><strong>Auto PiP</strong><span>Switch away from a video tab and it pops into a floating window.</span></div>
          </div>
        </div>`,
    },
  };

  // App state
  const state = {
    space: "ocean",
    folderOpen: true,
    sidebarHidden: false,
    split: false,
    reader: false,
    aiOpen: false,
    selectedId: "pin-mira",
    secondaryId: "t-swift",
    pinned: [...defaultPinned],
    today: [...defaultToday],
    groups: null, // null when ungrouped, array when tidied
    undoSnapshot: null,
    dragId: null,
    aiMessages: [
      { role: "bot", text: "Hi! I'm Mira AI. I run locally on your Mac using Apple Intelligence, Ollama, or LM Studio." },
    ],
  };

  const windowEl = document.getElementById("mira-window");
  const favGridEl = document.getElementById("fav-grid");
  const folderTabsEl = document.getElementById("folder-tabs");
  const folderToggleEl = document.getElementById("folder-toggle");
  const folderCountEl = document.getElementById("folder-count");
  const todayListEl = document.getElementById("today-list");
  const spaceSwitcherEl = document.getElementById("space-switcher");
  const spaceHeadIconEl = document.getElementById("space-head-icon");
  const spaceHeadNameEl = document.getElementById("space-head-name");
  const addressHostEl = document.getElementById("address-host");
  const primaryPaneEl = document.getElementById("primary-pane");
  const secondaryPaneEl = document.getElementById("secondary-pane");
  const toastEl = document.getElementById("mira-toast");
  const undoStripEl = document.getElementById("undo-strip");
  const undoLabelEl = document.getElementById("undo-label");
  const aiDrawerEl = document.getElementById("ai-drawer");
  const aiMessagesEl = document.getElementById("ai-messages");

  let toastTimer = null;
  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove("show"), 1900);
  }

  function allTabs() {
    return [...favorites, ...state.pinned, ...state.today];
  }

  function findTab(id) {
    return allTabs().find((t) => t.id === id) || state.pinned[0] || favorites[0];
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  function renderPane(el, tab, useReader) {
    const page = pages[tab.kind] || pages.github;
    el.classList.toggle("light-page", !!page.light && !useReader);
    el.classList.toggle("reader-mode", !!useReader);
    if (useReader) {
      el.innerHTML = `
        <div class="reader-inner">
          <div class="reader-meta">${escapeHtml(tab.host)} &middot; Reader Mode</div>
          <h3>${escapeHtml(page.readerTitle || tab.title)}</h3>
          <p>${escapeHtml(page.summary || "")}</p>
          <p>Reader mode strips menus, banners, and ads so you can focus on the words — or hit <strong>⌥⌘R</strong> to listen with Read Aloud.</p>
        </div>`;
    } else if (tab.kind === "custom") {
      el.classList.remove("light-page");
      el.innerHTML = `
        <div class="web-article">
          <div class="web-kicker">${escapeHtml(tab.host)}</div>
          <h3>${escapeHtml(tab.title)}</h3>
          <p>Opened right from the <strong>⌘T</strong> Command Palette inside the live preview.</p>
        </div>`;
    } else {
      el.innerHTML = page.render();
    }
  }

  function createTabRow(tab, draggable) {
    const btn = document.createElement("div");
    btn.className = "tab-row" + (state.selectedId === tab.id ? " active" : "");
    btn.setAttribute("role", "button");
    btn.tabIndex = 0;
    btn.dataset.id = tab.id;
    if (draggable) btn.draggable = true;

    btn.innerHTML = `
      <span class="tab-ico" style="background:${tab.bg}">${escapeHtml(tab.mark)}</span>
      <span class="tab-title">${escapeHtml(tab.title)}</span>
      ${tab.badge ? `<span class="tab-badge">${escapeHtml(tab.badge)}</span>` : ""}
      ${draggable ? `<button type="button" class="tab-close" aria-label="Close ${escapeHtml(tab.title)}">&times;</button>` : ""}
    `;

    btn.addEventListener("click", (e) => {
      if (e.target.closest(".tab-close")) {
        e.stopPropagation();
        closeTab(tab.id);
        return;
      }
      selectTab(tab.id);
    });
    btn.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); selectTab(tab.id); }
    });

    if (draggable) {
      btn.addEventListener("dragstart", () => {
        state.dragId = tab.id;
        btn.classList.add("dragging");
      });
      btn.addEventListener("dragend", () => {
        state.dragId = null;
        btn.classList.remove("dragging");
        document.querySelectorAll(".drag-over").forEach((el) => el.classList.remove("drag-over"));
      });
      btn.addEventListener("dragover", (e) => {
        if (!state.dragId || state.dragId === tab.id) return;
        e.preventDefault();
        btn.classList.add("drag-over");
      });
      btn.addEventListener("dragleave", () => btn.classList.remove("drag-over"));
      btn.addEventListener("drop", (e) => {
        e.preventDefault();
        btn.classList.remove("drag-over");
        if (!state.dragId || state.dragId === tab.id) return;
        const from = state.today.findIndex((t) => t.id === state.dragId);
        const to = state.today.findIndex((t) => t.id === tab.id);
        if (from === -1 || to === -1) return;
        const [moved] = state.today.splice(from, 1);
        state.today.splice(to, 0, moved);
        render();
        showToast("Tab reordered");
      });
    }
    return btn;
  }

  function render() {
    document.body.dataset.space = state.space;
    const sp = spaces.find((s) => s.id === state.space) || spaces[0];
    spaceHeadIconEl.textContent = sp.icon;
    spaceHeadNameEl.textContent = sp.name;

    windowEl.classList.toggle("sidebar-hidden", state.sidebarHidden);
    document.getElementById("btn-sidebar-reveal").hidden = !state.sidebarHidden;

    // Favorites
    favGridEl.innerHTML = "";
    favorites.forEach((fav) => {
      const tile = document.createElement("button");
      tile.type = "button";
      tile.className = "fav-tile" + (state.selectedId === fav.id ? " active" : "");
      tile.title = fav.title;
      tile.innerHTML = `<span class="tab-ico" style="background:${fav.bg};width:22px;height:22px;border-radius:6px;font-size:12px">${escapeHtml(fav.mark)}</span>`;
      tile.addEventListener("click", () => selectTab(fav.id));
      favGridEl.appendChild(tile);
    });

    // Folder
    folderCountEl.textContent = state.pinned.length;
    folderToggleEl.setAttribute("aria-expanded", String(state.folderOpen));
    folderTabsEl.innerHTML = "";
    if (state.folderOpen) {
      state.pinned.forEach((tab) => folderTabsEl.appendChild(createTabRow(tab, false)));
    }

    // Today tabs (grouped or flat)
    todayListEl.innerHTML = "";
    if (state.groups && state.groups.length) {
      state.groups.forEach((grp) => {
        const gBtn = document.createElement("button");
        gBtn.type = "button";
        gBtn.className = "group-row";
        gBtn.innerHTML = `<span>${grp.open ? "▾" : "▸"}</span><span>${escapeHtml(grp.name)}</span><span class="folder-count">${grp.ids.length}</span>`;
        gBtn.addEventListener("click", () => { grp.open = !grp.open; render(); });
        todayListEl.appendChild(gBtn);
        if (grp.open) {
          const wrap = document.createElement("div");
          wrap.className = "group-items";
          grp.ids.forEach((id) => {
            const tab = state.today.find((t) => t.id === id);
            if (tab) wrap.appendChild(createTabRow(tab, false));
          });
          todayListEl.appendChild(wrap);
        }
      });
      const groupedIds = new Set(state.groups.flatMap((g) => g.ids));
      state.today.filter((t) => !groupedIds.has(t.id)).forEach((t) => todayListEl.appendChild(createTabRow(t, true)));
    } else {
      state.today.forEach((t) => todayListEl.appendChild(createTabRow(t, true)));
    }

    // Undo strip
    undoStripEl.hidden = !state.undoSnapshot;
    if (state.undoSnapshot && state.groups) {
      undoLabelEl.textContent = `${state.groups.length} groups created`;
    }

    // Spaces switcher
    spaceSwitcherEl.innerHTML = "";
    spaces.forEach((s) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "space-btn" + (s.id === state.space ? " active" : "");
      b.title = s.name;
      b.textContent = s.icon;
      b.addEventListener("click", () => setSpace(s.id));
      spaceSwitcherEl.appendChild(b);
    });

    // Main page card(s)
    const activeTab = findTab(state.selectedId);
    addressHostEl.textContent = activeTab.host;
    renderPane(primaryPaneEl, activeTab, state.reader);

    if (state.split) {
      const second = findTab(state.secondaryId === activeTab.id ? "t-swift" : state.secondaryId);
      secondaryPaneEl.hidden = false;
      renderPane(secondaryPaneEl, second, false);
    } else {
      secondaryPaneEl.hidden = true;
    }

    // Quick pill active states
    document.querySelector('[data-action="split"]').classList.toggle("active", state.split);
    document.querySelector('[data-action="ai"]').classList.toggle("active", state.aiOpen);
    document.querySelector('[data-action="reader"]').classList.toggle("active", state.reader);

    // AI drawer
    aiDrawerEl.hidden = !state.aiOpen;
    aiMessagesEl.innerHTML = "";
    state.aiMessages.forEach((m) => {
      const d = document.createElement("div");
      d.className = `ai-msg ${m.role}`;
      d.textContent = m.text;
      aiMessagesEl.appendChild(d);
    });
    aiMessagesEl.scrollTop = aiMessagesEl.scrollHeight;
  }

  // Actions
  function selectTab(id) {
    state.selectedId = id;
    render();
  }

  function closeTab(id) {
    state.today = state.today.filter((t) => t.id !== id);
    if (state.groups) {
      state.groups = state.groups
        .map((g) => ({ ...g, ids: g.ids.filter((tid) => tid !== id) }))
        .filter((g) => g.ids.length > 0);
    }
    if (state.selectedId === id) {
      state.selectedId = (state.today[0] || state.pinned[0] || favorites[0]).id;
    }
    render();
    showToast("Tab archived");
  }

  function setSpace(id) {
    state.space = id;
    const sp = spaces.find((s) => s.id === id);
    render();
    if (sp) showToast(`Space: ${sp.name}`);
  }

  function toggleSidebar() {
    state.sidebarHidden = !state.sidebarHidden;
    render();
    showToast(state.sidebarHidden ? "Sidebar hidden" : "Sidebar shown");
  }

  function toggleSplit() {
    state.split = !state.split;
    render();
    showToast(state.split ? "Split view enabled" : "Split view closed");
  }

  function toggleReader() {
    state.reader = !state.reader;
    render();
    showToast(state.reader ? "Reader mode on" : "Reader mode off");
  }

  function toggleAI(force) {
    state.aiOpen = typeof force === "boolean" ? force : !state.aiOpen;
    render();
  }

  function organizeTabs() {
    if (state.today.length < 2) {
      showToast("Need at least 2 tabs to tidy");
      return;
    }
    state.undoSnapshot = { today: [...state.today], groups: state.groups };
    const buckets = new Map();
    state.today.forEach((t) => {
      const key = t.category || "General";
      if (!buckets.has(key)) buckets.set(key, []);
      buckets.get(key).push(t.id);
    });
    const groups = [];
    for (const [name, ids] of buckets.entries()) {
      if (ids.length >= 2) groups.push({ name, ids, open: true });
    }
    state.groups = groups.length ? groups : [{ name: "Today", ids: state.today.map((t) => t.id), open: true }];
    render();
    showToast(`Organized into ${state.groups.length} group${state.groups.length === 1 ? "" : "s"}`);
  }

  function undoOrganize() {
    if (!state.undoSnapshot) return;
    state.today = state.undoSnapshot.today;
    state.groups = state.undoSnapshot.groups;
    state.undoSnapshot = null;
    render();
    showToast("Layout restored");
  }

  function openNewTab(title, host, kind = "custom") {
    const id = "tab-" + Date.now();
    const mark = (host || title).replace(/^www\./, "").charAt(0).toUpperCase() || "•";
    const tab = { id, title, host, mark, bg: "#0a84ff", kind, category: "General" };
    state.today.unshift(tab);
    state.selectedId = id;
    render();
    showToast(`Opened ${host}`);
  }

  function sendAIPrompt(promptText) {
    const q = promptText.trim();
    if (!q) return;
    toggleAI(true);
    state.aiMessages.push({ role: "user", text: q });
    const tab = findTab(state.selectedId);
    const page = pages[tab.kind] || pages.github;
    let reply = page.summary || `Looking at ${tab.host} — all answers run locally on your Mac.`;
    if (/organi|tidy|group/i.test(q)) {
      organizeTabs();
      reply = `Done! I grouped your open tabs by topic right in the sidebar. Click Undo anytime to revert.`;
    } else if (/summar/i.test(q)) {
      reply = `Summary of ${tab.title}: ${page.summary}`;
    }
    state.aiMessages.push({ role: "bot", text: reply });
    render();
  }

  // Toolbar & window listeners
  folderToggleEl.addEventListener("click", () => { state.folderOpen = !state.folderOpen; render(); });
  document.getElementById("btn-sidebar").addEventListener("click", toggleSidebar);
  document.getElementById("btn-sidebar-reveal").addEventListener("click", toggleSidebar);
  document.getElementById("btn-tidy").addEventListener("click", organizeTabs);
  document.getElementById("btn-undo").addEventListener("click", undoOrganize);
  document.getElementById("btn-ai-toggle").addEventListener("click", () => toggleAI());
  document.getElementById("btn-ai-close").addEventListener("click", () => toggleAI(false));
  document.getElementById("btn-reload").addEventListener("click", () => showToast("Reloaded"));
  document.getElementById("btn-back").addEventListener("click", () => showToast("Back"));
  document.getElementById("btn-fwd").addEventListener("click", () => showToast("Forward"));

  document.querySelectorAll("[data-ai-prompt]").forEach((b) =>
    b.addEventListener("click", () => sendAIPrompt(b.dataset.aiPrompt))
  );
  document.getElementById("ai-form").addEventListener("submit", (e) => {
    e.preventDefault();
    const inp = document.getElementById("ai-input");
    sendAIPrompt(inp.value);
    inp.value = "";
  });

  document.querySelectorAll("[data-action]").forEach((b) =>
    b.addEventListener("click", () => {
      const act = b.dataset.action;
      if (act === "organize") organizeTabs();
      if (act === "split") toggleSplit();
      if (act === "ai") toggleAI();
      if (act === "reader") toggleReader();
    })
  );

  // Switch between Interactive Preview and Real Screenshot
  document.querySelectorAll(".view-switch button").forEach((btn) =>
    btn.addEventListener("click", () => {
      const mode = btn.dataset.mode;
      document.querySelectorAll(".view-switch button").forEach((b) =>
        b.setAttribute("aria-selected", String(b === btn))
      );
      document.getElementById("interactive-frame").hidden = mode !== "interactive";
      document.getElementById("screenshot-frame").hidden = mode !== "screenshot";
      document.getElementById("quick-pills").hidden = mode !== "interactive";
    })
  );

  // Copy clone command
  const copyBtn = document.getElementById("btn-copy-cmd");
  copyBtn.addEventListener("click", async () => {
    const cmd = "git clone https://github.com/unitybtw/mira.git && cd mira && scripts/build-app.sh debug --run";
    try {
      await navigator.clipboard.writeText(cmd);
      copyBtn.textContent = "Copied!";
      setTimeout(() => { copyBtn.textContent = "Copy"; }, 1600);
    } catch (_) {
      copyBtn.textContent = "Select & Copy";
    }
  });

  // ===== Shared ⌘T Command Palette Engine =====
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
  const siteShortcuts = {
    yt: ["YouTube", "youtube.com"],
    w: ["Wikipedia", "en.wikipedia.org"],
    gh: ["GitHub", "github.com"],
    amz: ["Amazon", "amazon.com"],
  };

  function getCommands() {
    return [
      { id: "cmd-ai", icon: "✦", title: "Mira AI — Summarize Page", sub: "Run locally on this Mac", hint: "⌘E", run: () => sendAIPrompt("Summarize this page") },
      { id: "cmd-tidy", icon: "✨", title: "Organize Tabs with AI", sub: "Group today's tabs by topic", hint: "⌥⌘E", run: organizeTabs },
      { id: "cmd-split", icon: "◫", title: state.split ? "Close Split View" : "Open Split View", sub: "View two pages side by side", hint: "⌃⇧=", run: toggleSplit },
      { id: "cmd-reader", icon: "¶", title: state.reader ? "Exit Reader Mode" : "Toggle Reader Mode", sub: "Clean article view", hint: "⇧⌘R", run: toggleReader },
      { id: "cmd-side", icon: "▤", title: state.sidebarHidden ? "Show Sidebar" : "Hide Sidebar", sub: "Expand page card", hint: "⌘S", run: toggleSidebar },
      { id: "cmd-ocean", icon: "●", title: "Theme: Ocean", sub: "Switch Space theme", hint: "↵", run: () => setSpace("ocean") },
      { id: "cmd-lav", icon: "●", title: "Theme: Lavender", sub: "Switch Space theme", hint: "↵", run: () => setSpace("lavender") },
      { id: "cmd-mid", icon: "●", title: "Theme: Midnight", sub: "Switch Space theme", hint: "↵", run: () => setSpace("midnight") },
      { id: "cmd-gh", icon: "↗", title: "Open Mira on GitHub", sub: "github.com/unitybtw/mira", hint: "↵", run: () => window.open("https://github.com/unitybtw/mira", "_blank", "noopener") },
    ];
  }

  function buildPaletteItems(raw) {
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
              icon: "=", title: `= ${out}`, sub: "Calculator · Press Enter to copy", hint: "Copy ↵",
              run: () => { navigator.clipboard?.writeText(String(val)); showToast(`Copied ${out}`); },
            });
          }
        } catch (_) {}
      }

      // sqrt
      const sq = ql.match(/^sqrt\s+(\d+(?:\.\d+)?)$/);
      if (sq) {
        const out = nf.format(Math.sqrt(parseFloat(sq[1])));
        items.push({
          icon: "√", title: `= ${out}`, sub: "Square root", hint: "Copy ↵",
          run: () => { navigator.clipboard?.writeText(out); showToast(`Copied ${out}`); },
        });
      }

      // Temp conversion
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

      // Unit conversion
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

      // Site shortcut
      const sm = q.match(/^(\S+)\s+(.+)$/);
      if (sm && siteShortcuts[sm[1].toLowerCase()]) {
        const [siteName, host] = siteShortcuts[sm[1].toLowerCase()];
        items.push({
          icon: "⚡", title: `Search ${siteName} for “${sm[2]}”`, sub: `Open in preview (${host})`, hint: "Open ↵",
          run: () => openNewTab(`${siteName}: ${sm[2]}`, host, "custom"),
        });
      }

      // URL / Search
      if (/^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(ql)) {
        items.push({
          icon: "↗", title: q, sub: "Open site in new tab", hint: "Open ↵",
          run: () => openNewTab(q, q.replace(/^https?:\/\//, "").split("/")[0], "custom"),
        });
      }
    }

    // Matching open tabs
    const matchingTabs = allTabs().filter((t) =>
      !ql || t.title.toLowerCase().includes(ql) || t.host.toLowerCase().includes(ql)
    ).slice(0, q ? 3 : 4);
    matchingTabs.forEach((t) => {
      items.push({
        icon: t.mark, title: t.title, sub: `Switch tab · ${t.host}`, hint: "Jump ↵", section: "Open Tabs",
        run: () => { selectTab(t.id); showToast(`Switched to ${t.title}`); },
      });
    });

    // Matching commands
    const cmds = getCommands().filter((c) => !ql || c.title.toLowerCase().includes(ql) || c.sub.toLowerCase().includes(ql)).slice(0, q ? 4 : 5);
    cmds.forEach((c) => items.push({ ...c, section: "Commands" }));

    if (q && !items.length) {
      items.push({
        icon: "⌕", title: `Search “${q}”`, sub: "Open results in new tab", hint: "Search ↵",
        run: () => openNewTab(q, "search.mira", "custom"),
      });
    }
    return items;
  }

  // Floating ⌘T Modal
  const backdrop = document.getElementById("palette-backdrop");
  const pInput = document.getElementById("palette-input");
  const pList = document.getElementById("palette-list");
  let pItems = [];
  let pIndex = 0;

  function renderFloatingPalette() {
    pItems = buildPaletteItems(pInput.value);
    if (pIndex >= pItems.length) pIndex = 0;
    pList.innerHTML = "";
    let lastSection = null;
    pItems.forEach((item, idx) => {
      if (item.section && item.section !== lastSection) {
        lastSection = item.section;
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
      row.addEventListener("mouseenter", () => { pIndex = idx; highlightFloating(); });
      row.addEventListener("click", () => runFloating(idx));
      pList.appendChild(row);
    });
  }

  function highlightFloating() {
    pList.querySelectorAll(".pal-row").forEach((el, i) => el.classList.toggle("active", i === pIndex));
  }

  function runFloating(idx) {
    const item = pItems[idx];
    if (!item) return;
    closePalette();
    item.run();
  }

  function openPalette(prefill = "") {
    backdrop.hidden = false;
    pInput.value = prefill;
    pIndex = 0;
    renderFloatingPalette();
    requestAnimationFrame(() => pInput.focus());
  }

  function closePalette() {
    backdrop.hidden = true;
  }

  document.querySelectorAll("[data-open-palette]").forEach((el) =>
    el.addEventListener("click", () => openPalette(""))
  );
  backdrop.addEventListener("click", (e) => { if (e.target === backdrop) closePalette(); });
  pInput.addEventListener("input", () => { pIndex = 0; renderFloatingPalette(); });
  pInput.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { e.preventDefault(); pIndex = (pIndex + 1) % Math.max(1, pItems.length); highlightFloating(); }
    if (e.key === "ArrowUp") { e.preventDefault(); pIndex = (pIndex - 1 + pItems.length) % Math.max(1, pItems.length); highlightFloating(); }
    if (e.key === "Enter") { e.preventDefault(); runFloating(pIndex); }
    if (e.key === "Escape") { e.preventDefault(); closePalette(); }
  });

  // Global keyboard shortcuts matching Mira
  window.addEventListener("keydown", (e) => {
    const mod = e.metaKey || e.ctrlKey;
    const key = e.key.toLowerCase();
    if (mod && (key === "t" || key === "k")) {
      e.preventDefault();
      openPalette("");
    } else if (e.key === "Escape" && !backdrop.hidden) {
      closePalette();
    } else if (mod && key === "e" && !e.shiftKey && !e.altKey) {
      e.preventDefault();
      toggleAI();
    }
  });

  // Inline Command Bar section
  const inlineInput = document.getElementById("inline-palette-input");
  const inlineResults = document.getElementById("inline-palette-results");
  function renderInline() {
    const items = buildPaletteItems(inlineInput.value).slice(0, 4);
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
  document.querySelectorAll(".examples button").forEach((b) =>
    b.addEventListener("click", () => {
      inlineInput.value = b.textContent;
      renderInline();
      inlineInput.focus();
    })
  );

  // Initial render
  render();
  renderInline();
})();
