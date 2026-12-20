// Mira tanıtım sitesi: canlı pencere örneği ve komut çubuğu.
(() => {
  "use strict";

  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Her alanın sekmeleri. Sayfa içerikleri aynı zamanda özellikleri anlatır.
  const spaces = {
    personal: {
      name: "Personal", emoji: "✦",
      tabs: [
        { title: "WhatsApp", site: "web.whatsapp.com", color: "#25d366", mark: "W", badge: "3",
          heading: "Unread messages show up as a badge in the sidebar.",
          text: "See how many messages are waiting without opening the chat. Add it as a web panel and it stays open on the right edge." },
        { title: "Lofi beats — YouTube", site: "youtube.com", color: "#ff3030", mark: "▶",
          heading: "Switch tabs and the video keeps playing in a small window.",
          text: "Whatever's playing lives in the mini player at the bottom of the sidebar, so you can pause it without hunting for the tab." },
        { title: "Moon — Wikipedia", site: "en.wikipedia.org", color: "#64607a", mark: "W",
          heading: "Open long reads in reader mode, or listen to them.",
          text: "Reader mode strips out ads and menus. Read aloud goes paragraph by paragraph in your Mac's natural voice." },
        { title: "Wireless earbuds", site: "amazon.com", color: "#f29b1a", mark: "a",
          heading: "Drag a tab next to the page to compare two sites side by side.",
          text: "In split view, drag the divider to set the ratio; the page you click comes forward." },
      ],
    },
    work: {
      name: "Work", emoji: "◆",
      tabs: [
        { title: "Inbox — Gmail", site: "mail.google.com", color: "#ea4335", mark: "M", badge: "5",
          heading: "Your work space can use its own sign-ins.",
          text: "Keep your work and personal accounts signed in at the same time; cookies never mix between spaces." },
        { title: "Calendar", site: "calendar.google.com", color: "#4285f4", mark: "31",
          heading: "Pin the sites you open every day.",
          text: "Pinned tabs stay put when closed, and if you wander off, one click takes them back to their pinned page." },
        { title: "Project board", site: "linear.app", color: "#5e6ad2", mark: "L",
          heading: "Summarize a page or ask about it; the answer is made on this Mac.",
          text: "Mira AI works with Apple Intelligence or local models like Ollama. Page content is never sent to a server." },
        { title: "Pull request #42", site: "github.com", color: "#24292f", mark: "G",
          heading: "⌃Tab flips between the tabs you used last.",
          text: "Hold ⌃ and tap Tab to step back, let go to open that tab; just like the app switcher on macOS." },
      ],
    },
    night: {
      name: "Night", emoji: "☾",
      tabs: [
        { title: "Late night mix — Spotify", site: "open.spotify.com", color: "#1db954", mark: "S",
          heading: "Every space has its own color; Night is dark.",
          text: "Switch spaces and the sidebar, the page card and the icons ease into the new color." },
        { title: "Movie picks", site: "letterboxd.com", color: "#ff8000", mark: "L",
          heading: "Darken bright sites with one key.",
          text: "Dark mode is remembered per site. With Boost you can change fonts and colors too." },
        { title: "Recipes", site: "seriouseats.com", color: "#d23c3c", mark: "S",
          heading: "Remove the boxes that get in your way.",
          text: "Click an ad or pop-up with Hide Element and it never shows up on that site again." },
      ],
    },
  };
  const order = ["personal", "work", "night"];

  const body = document.body;
  const list = document.querySelector(".tabs");
  const page = document.querySelector(".page");
  const card = document.querySelector(".card");
  const pillText = document.querySelector(".pill-text");
  const spaceName = document.querySelector(".space-name");
  const spaceEmoji = document.querySelector(".space-emoji");
  const switcher = document.querySelectorAll(".switcher button");
  const ROW = 39; // satır yüksekliği + boşluk

  let current = "personal";
  let selected = 0;
  let split = null; // { leading, trailing }

  const hint = document.createElement("div");
  hint.className = "split-hint";
  hint.innerHTML = "<div></div><div></div>";
  card.appendChild(hint);

  // MARK: Çizim

  function renderTabs() {
    const tabs = spaces[current].tabs;
    list.innerHTML = "";
    tabs.forEach((tab, i) => {
      const li = document.createElement("li");
      li.className = "tab";
      li.setAttribute("role", "option");
      li.setAttribute("aria-selected", String(i === selected));
      li.tabIndex = 0;
      li.dataset.index = i;
      li.innerHTML = `<span class="dot" style="background:${tab.color}">${tab.mark}</span>` +
        `<span class="title"></span>` + (tab.badge ? `<span class="badge">${tab.badge}</span>` : "");
      li.querySelector(".title").textContent = tab.title;
      list.appendChild(li);
    });
  }

  function pageHTML(tab) {
    return `<div class="site"><i style="background:${tab.color}"></i><span>${tab.site}</span></div>` +
      `<h4></h4><p></p><div class="blocks" style="--block:${tab.color}1f"><span></span><span></span><span></span><span></span></div>`;
  }

  function fill(el, tab) {
    el.innerHTML = pageHTML(tab);
    el.querySelector("h4").textContent = tab.heading;
    el.querySelector("p").textContent = tab.text;
  }

  function renderPage(animate = true) {
    const tabs = spaces[current].tabs;
    if (split) {
      page.innerHTML = `<div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;height:100%">` +
        `<div class="pane" style="border-right:1px solid rgba(0,0,0,.06);padding-right:18px;overflow:hidden"></div><div class="pane" style="overflow:hidden"></div></div>`;
      const panes = page.querySelectorAll(".pane");
      fill(panes[0], tabs[split.leading]);
      fill(panes[1], tabs[split.trailing]);
    } else {
      fill(page, tabs[selected]);
    }
    pillText.textContent = tabs[split ? split.trailing : selected].site;
    if (animate && !reduceMotion) {
      page.classList.remove("swap");
      void page.offsetWidth;
      page.classList.add("swap");
    }
  }

  function select(index) {
    if (index === selected && !split) return;
    selected = index;
    split = null;
    list.querySelectorAll(".tab").forEach((el, i) => el.setAttribute("aria-selected", String(i === selected)));
    renderPage();
  }

  // MARK: Alanlar

  function switchSpace(id) {
    if (id === current) return;
    const forward = order.indexOf(id) > order.indexOf(current);
    current = id;
    selected = 0;
    split = null;
    body.dataset.space = id;
    switcher.forEach((b) => b.setAttribute("aria-selected", String(b.dataset.space === id)));
    spaceName.textContent = spaces[id].name;
    spaceEmoji.textContent = spaces[id].emoji;

    const swap = () => {
      list.classList.remove("leaving");
      list.style.setProperty("--in", forward ? "28px" : "-28px");
      renderTabs();
      renderPage();
      if (!reduceMotion) {
        list.classList.remove("entering");
        void list.offsetWidth;
        list.classList.add("entering");
      }
    };
    if (reduceMotion) return swap();
    list.style.setProperty("--out", forward ? "-28px" : "28px");
    list.classList.remove("entering");
    list.classList.add("leaving");
    setTimeout(swap, 200);
  }

  switcher.forEach((b) => b.addEventListener("click", () => switchSpace(b.dataset.space)));

  // MARK: Sekme sürükleme (Mira'daki gibi: tutulan sekme kalkar, diğerleri yer açar, bırakınca yerine oturur)

  let drag = null;

  list.addEventListener("pointerdown", (event) => {
    const row = event.target.closest(".tab");
    if (!row || event.button !== 0) return;
    drag = {
      row, from: Number(row.dataset.index), to: Number(row.dataset.index),
      startX: event.clientX, startY: event.clientY, active: false, splitSide: null,
      pointer: event.pointerId,
    };
    row.setPointerCapture(event.pointerId);
  });

  list.addEventListener("pointermove", (event) => {
    if (!drag || event.pointerId !== drag.pointer) return;
    const dx = event.clientX - drag.startX;
    const dy = event.clientY - drag.startY;
    if (!drag.active) {
      if (Math.hypot(dx, dy) < 4) return;
      drag.active = true;
      drag.row.classList.add("dragging");
    }
    const rows = [...list.children];
    const count = rows.length;

    // Sayfa kartının üstü: bölünmüş görünüm önizlemesi
    const cardBox = card.getBoundingClientRect();
    const overCard = card.offsetParent && event.clientX > cardBox.left && event.clientX < cardBox.right &&
      event.clientY > cardBox.top && event.clientY < cardBox.bottom;
    if (overCard) {
      const side = event.clientX < cardBox.left + cardBox.width / 2 ? 0 : 1;
      if (drag.splitSide !== side) {
        drag.splitSide = side;
        const halves = hint.children;
        [...halves].forEach((h, i) => {
          h.className = i === side ? "target" : "";
          h.textContent = i === side ? spaces[current].tabs[drag.from].title : "";
        });
      }
      hint.classList.add("on");
      drag.row.style.opacity = "0.55";
    } else {
      drag.splitSide = null;
      hint.classList.remove("on");
      drag.row.style.opacity = "";
    }

    // Satır kendi sütununda yukarı-aşağı gider
    const maxUp = -drag.from * ROW;
    const maxDown = (count - 1 - drag.from) * ROW;
    const y = Math.max(maxUp - 10, Math.min(maxDown + 10, dy));
    drag.row.style.transform = `translate(${Math.max(-6, Math.min(10, dx * 0.06))}px, ${y}px)`;

    const to = Math.max(0, Math.min(count - 1, drag.from + Math.round(y / ROW)));
    if (to !== drag.to) {
      drag.to = to;
      rows.forEach((el, i) => {
        if (el === drag.row) return;
        let shift = 0;
        if (drag.from < to && i > drag.from && i <= to) shift = -ROW;
        if (drag.from > to && i >= to && i < drag.from) shift = ROW;
        el.style.transform = shift ? `translateY(${shift}px)` : "";
      });
    }
  });

  function finishDrag(event) {
    if (!drag || (event && event.pointerId !== drag.pointer)) return;
    const { row, from, to, active, splitSide } = drag;
    drag = null;
    hint.classList.remove("on");
    row.style.opacity = "";
    if (!active) {
      select(from);
      return;
    }

    const tabs = spaces[current].tabs;

    if (splitSide !== null) {
      // Bölünmüş görünüm: sürüklenen sekme seçilen yarıya, açık sayfa diğer yarıya
      settle(row, 0, () => {
        const other = from === selected ? (selected + 1) % tabs.length : selected;
        split = splitSide === 0 ? { leading: from, trailing: other } : { leading: other, trailing: from };
        renderTabs();
        list.querySelectorAll(".tab").forEach((el, i) =>
          el.setAttribute("aria-selected", String(i === split.leading || i === split.trailing)));
        renderPage();
      });
      return;
    }

    // Kopya boşalan yuvaya yaylı animasyonla oturur, sonra sıra kalıcı olur
    settle(row, (to - from) * ROW, () => {
      if (to !== from) {
        const [moved] = tabs.splice(from, 1);
        tabs.splice(to, 0, moved);
        const selectedTab = split ? null : (selected === from ? to
          : selected > from && selected <= to ? selected - 1
          : selected < from && selected >= to ? selected + 1 : selected);
        if (selectedTab !== null) selected = selectedTab;
        split = null;
      }
      renderTabs();
    });
  }

  function settle(row, y, done) {
    row.classList.remove("dragging");
    row.classList.add("settling");
    row.style.transform = `translate(0px, ${y}px)`;
    const finish = () => { row.removeEventListener("transitionend", onEnd); done(); };
    const onEnd = (e) => { if (e.propertyName === "transform") finish(); };
    if (reduceMotion) return done();
    row.addEventListener("transitionend", onEnd);
    setTimeout(() => { if (row.isConnected && row.classList.contains("settling")) finish(); }, 650);
  }

  list.addEventListener("pointerup", finishDrag);
  list.addEventListener("pointercancel", finishDrag);
  list.addEventListener("keydown", (event) => {
    const row = event.target.closest(".tab");
    if (!row) return;
    const i = Number(row.dataset.index);
    if (event.key === "Enter" || event.key === " ") { event.preventDefault(); select(i); }
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const next = list.children[Math.max(0, Math.min(list.children.length - 1, i + (event.key === "ArrowDown" ? 1 : -1)))];
      next && next.focus();
    }
  });

  renderTabs();
  renderPage(false);
  if (!reduceMotion) body.classList.add("intro");

  // MARK: Command bar demo

  const input = document.getElementById("palette-input");
  const result = document.querySelector(".palette-result");
  const resultText = result.querySelector(".result-text");
  const nf = new Intl.NumberFormat("en-US", { maximumFractionDigits: 4 });

  const units = {
    km: { to: { mi: 0.621371, m: 1000 }, label: "km" }, mi: { to: { km: 1.609344 }, label: "mi" },
    kg: { to: { lb: 2.20462, g: 1000 }, label: "kg" }, lb: { to: { kg: 0.453592 }, label: "lb" },
    m: { to: { ft: 3.28084, cm: 100 }, label: "m" }, ft: { to: { m: 0.3048 }, label: "ft" },
    gb: { to: { mb: 1000 }, label: "GB" }, mb: { to: { gb: 0.001 }, label: "MB" },
  };
  units.mile = units.mi; units.miles = units.mi; units.kilometers = units.km;
  const cities = {
    tokyo: ["Tokyo", "Asia/Tokyo"], london: ["London", "Europe/London"], paris: ["Paris", "Europe/Paris"],
    berlin: ["Berlin", "Europe/Berlin"], dubai: ["Dubai", "Asia/Dubai"], "new york": ["New York", "America/New_York"],
    istanbul: ["Istanbul", "Europe/Istanbul"], sydney: ["Sydney", "Australia/Sydney"], "los angeles": ["Los Angeles", "America/Los_Angeles"],
  };
  const sites = { yt: "YouTube", w: "Wikipedia", gh: "GitHub", amz: "Amazon" };

  function answer(raw) {
    const q = raw.trim().toLowerCase();
    if (!q) return ["Type something, or pick an example below.", ""];

    // Calculator
    if (/^[\d\s+\-*/().,^%]+$/.test(q) && /\d/.test(q) && /[+\-*/^%]/.test(q)) {
      try {
        const expr = q.replace(/,/g, "").replace(/\^/g, "**").replace(/(\d+(?:\.\d+)?)%/g, "($1/100)");
        const value = Function(`"use strict";return (${expr})`)();
        if (Number.isFinite(value)) return [`<strong>${nf.format(value)}</strong>`, "Calculator, press ↵ to copy"];
      } catch (_) { /* not a valid expression */ }
    }

    // Temperature and units: "100 f to c", "5 km to mi"
    let m = q.match(/^(-?\d+(?:\.\d+)?)\s*°?\s*(f|c)\s+(?:(?:to|in)\s+)?°?\s*(c|f)$/);
    if (m) {
      const v = parseFloat(m[1]);
      const out = m[2] === "f" ? (v - 32) * 5 / 9 : v * 9 / 5 + 32;
      return [`<strong>${nf.format(out)} °${m[3].toUpperCase()}</strong>`, `${nf.format(v)} °${m[2].toUpperCase()}`];
    }
    m = q.match(/^(\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:(?:to|in)\s+)?([a-z]+)$/);
    if (m && units[m[2]]) {
      const target = units[m[3]] ? units[m[3]].label.toLowerCase() : m[3];
      const factor = units[m[2]].to[target];
      if (factor) {
        const v = parseFloat(m[1]);
        const label = (units[m[3]] && units[m[3]].label) || m[3];
        return [`<strong>${nf.format(v * factor)} ${label}</strong>`, `${nf.format(v)} ${units[m[2]].label}`];
      }
    }

    // World clock
    for (const key of Object.keys(cities)) {
      if (q.includes(key) && /time/.test(q)) {
        const [name, zone] = cities[key];
        const time = new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", timeZone: zone }).format(new Date());
        return [`<strong>${time}</strong>`, `Time in ${name}`];
      }
    }

    // Site shortcuts: "yt lofi"
    m = q.match(/^(\S+)\s+(.+)$/);
    if (m && sites[m[1]]) return [`Search ${sites[m[1]]} for <strong></strong>`, "Site shortcut", m[2]];

    if (/^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(q)) return [`Go to <strong></strong>`, "Address", q];
    return [`Search Google for <strong></strong>`, "Suggestions appear as you type", raw.trim()];
  }

  function update() {
    const [html, sub, plain] = answer(input.value);
    resultText.innerHTML = html + (sub ? `<small>${sub}</small>` : "");
    if (plain !== undefined) resultText.querySelector("strong").textContent = plain;
    if (!reduceMotion) {
      result.classList.remove("fresh");
      void result.offsetWidth;
      result.classList.add("fresh");
    }
  }

  input.addEventListener("input", update);
  document.querySelectorAll(".examples button").forEach((b) => b.addEventListener("click", () => {
    input.value = b.textContent;
    update();
    input.focus();
  }));
})();
