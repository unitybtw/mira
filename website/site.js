/* Mira sitesinin kurgusu: kaydırma konumundan yıldızın yerini, renklerini ve yörüngedeki panelleri hesaplar. */
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const root = document.documentElement;
const rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
const css = (c) => `rgb(${c.map((v) => Math.round(v * 255)).join(" ")})`;
const lerp = (a, b, t) => a + (b - a) * t;
const lerp3 = (a, b, t) => a.map((v, i) => lerp(v, b[i], t));
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
/* Gökyüzü renk çemberinden geçer; düz RGB karışımı ortada griye düşerdi. */
function hsl([r, g, b]) {
  const M = Math.max(r, g, b), m = Math.min(r, g, b), d = M - m, l = (M + m) / 2;
  const h = !d ? 0 : M === r ? ((g - b) / d + 6) % 6 : M === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h * 60, d ? d / (1 - Math.abs(2 * l - 1)) : 0, l];
}
function hueLerp(p, q, t) {
  if (t <= 0) return p;
  if (t >= 1) return q;
  const a = hsl(p), b = hsl(q);
  let turn = ((b[0] - a[0] + 540) % 360) - 180;
  // Çimen yeşilinden geçen yol yerine maviden, mordan dolaş.
  if ((a[0] - 110) * (a[0] + turn - 110) < 0) turn -= Math.sign(turn) * 360;
  const h = (a[0] + turn * t + 360) % 360, s = lerp(a[1], b[1], t), l = lerp(a[2], b[2], t), c = s * Math.min(l, 1 - l);
  return [0, 8, 4].map((n) => { const k = (n + h / 30) % 12; return l - c * Math.max(-1, Math.min(k - 3, 9 - k, 1)); });
}
const smooth = (t) => t * t * t * (t * (t * 6 - 15) + 10);
const D = 1600; // star.js'teki kamera uzaklığı

const star = (deep, mid, hot, rim) => ({ Deep: rgb(deep), Mid: rgb(mid), Hot: rgb(hot), Rim: rgb(rim) });
const WHITE = rgb("#ffffff"), NIGHT = rgb("#160a3d");
const DWARF = star("#4f9dff", "#b5dcff", "#ffffff", "#e4f4ff");

/* ---------- Alanlar (Spaces) ---------- */
const SPACES = {
  personal: {
    name: "Personal", host: "crumb.kitchen", tint: "#fbd3df", sky: "#d41c5c", sky2: "#a3107a",
    star: star("#ff6a00", "#ffae1a", "#fff3b8", "#ffe3c2"),
    tabs: [["Overnight focaccia", "#e8590c"], ["Trains to Izmir", "#1c7ed6"], ["Birthday list", "#d6336c"], ["Balcony tomatoes", "#2f9e44"]],
  },
  work: {
    name: "Work", host: "github.com", tint: "#cfe2ff", sky: "#0b57d0", sky2: "#0a2f9c",
    star: star("#00a7b5", "#4be3cf", "#f4ffe0", "#c6fff2"),
    tabs: [["Pull requests", "#24292f"], ["Release checklist", "#e8590c"], ["Q1 budget", "#2f9e44"], ["Team calendar", "#1c7ed6"], ["Swift forums", "#f76707"]],
  },
  evening: {
    name: "Evening", host: "longform.example", tint: "#ddd0fa", sky: "#5620b5", sky2: "#30107e",
    star: star("#ff2e7e", "#ff7fa0", "#ffe4c4", "#ffc4dd"),
    tabs: [["The slow death of a star", "#7048e8"], ["Tonight's film", "#212529"], ["Sea sounds, 3 hours", "#1098ad"]],
  },
};
let space = "personal";

/* ---------- Sahneler: x, y ekran oranı; r kısa kenarın oranı ---------- */
const narrow = () => innerWidth <= 900;
const unit = () => (narrow() ? Math.min(innerWidth, innerHeight) : Math.min(innerHeight, innerWidth * 0.6));
let ratio = 0.56; // yan yana görünümdeki bölücü
const base = { x2: 0.5, y2: 0.5, r2: 0, belt: 0, shell: 0, tail: 0, glow: 1, dust: 1, ink: WHITE, b: DWARF };
const SCENES = {
  hero: () => ({ ...base, sky: "#2b1fe0", sky2: "#6a2bf2", a: star("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf"), belt: 1, ...heroStar() }),
  film: () => {
    const f = filmNow();
    return { ...base, sky: f.sky, sky2: f.sky2, ink: f.ink, a: f.star, ...eclipse };
  },
  spaces: () => {
    const s = SPACES[space];
    return { ...base, sky: s.sky, sky2: s.sky2, a: s.star, belt: 0.7, ...(narrow() ? { x: 0.8, y: 0.72, r: 0.52 } : { x: 0.76, y: 0.5, r: 0.38 }) };
  },
  split: () => {
    const k = Math.sqrt(ratio / 0.5), k2 = Math.sqrt((1 - ratio) / 0.5);
    return { ...base, sky: "#00705f", sky2: "#004a63", a: star("#ff4a1f", "#ff9a2b", "#fff0a0", "#ffd9b8"), belt: 0.35,
      ...(narrow() ? { x: 0.08, y: 0.68, r: 0.27 * k, x2: 0.92, y2: 0.88, r2: 0.2 * k2 } : { x: 0.1, y: 0.66, r: 0.23 * k, x2: 0.93, y2: 0.84, r2: 0.15 * k2 }) };
  },
  command: () => ({ ...base, sky: "#d23a06", sky2: "#a81445", a: star("#ff8a00", "#ffc21a", "#fffbd8", "#fff0c0"), belt: 0.4,
    ...(narrow() ? { x: 0.5, y: 1.02, r: 0.62 } : { x: 0.5, y: 1.2, r: 0.74 }) }),
  ai: () => ({ ...base, sky: "#8d1187", sky2: "#4d1296", a: star("#3b5bff", "#76c6ff", "#f2fffb", "#d2e9ff"), shell: 1, dust: 1.25,
    ...(narrow() ? { x: 0.5, y: 0.68, r: 0.44 } : { x: 0.25, y: 0.5, r: 0.285 }) }),
  tail: () => ({ ...base, sky: "#1a2fc0", sky2: "#5a1fb0", a: star("#ff2f6d", "#ff8a3d", "#ffe58a", "#ffc2d4"), tail: 1, dust: 1.35,
    ...(narrow() ? { x: 0.88, y: 0.14, r: 0.15, tail: 0.5, dust: 1 } : { x: 0.85, y: 0.24, r: 0.15 }) }),
  try: () => ({ ...base, sky: "#ffc21a", sky2: "#ff9d2e", ink: NIGHT, a: star("#ff4a2e", "#ff8436", "#fff0a8", "#fff3cf"), belt: 0.5,
    ...(narrow() ? { x: 0.97, y: 0.07, r: 0.22 } : { x: 0.86, y: 0.14, r: 0.24 }) }),
  get: () => ({ ...base, sky: "#ffc21a", sky2: "#ff8a3c", ink: NIGHT, a: star("#ff3d3d", "#ff7a2e", "#fff2b0", "#fff6da"), belt: 0.8,
    ...(narrow() ? { x: 0.5, y: 1.14, r: 0.72 } : { x: 0.5, y: 1.3, r: 0.72 }) }),
};

/* ---------- Film: gökyüzü ve yıldız, oynayan sahnenin renklerini izler ---------- */
const reel = $("#reel"), playButton = $("#play"), screenBox = $("#screen");
const FILM = [ // [saniye, gökyüzü, gökyüzü 2, yıldız, koyu yazı]
  [0, "#07031c", "#0c0530", star("#8c0f3a", "#e8324f", "#ff9a6b", "#ff9fbf")],
  [2, "#07031c", "#0c0530", star("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf")],
  [3.5, "#07031c", "#0c0530", star("#1b3dff", "#5aa8ff", "#e8fbff", "#c5dcff")],
  [4.3, "#07031c", "#0c0530", star("#00a7b5", "#4be3cf", "#f4ffe0", "#c6fff2")],
  [5, "#07031c", "#0c0530", star("#8c0f3a", "#e8324f", "#ff9a6b", "#ff9fbf")],
  [6, "#2b1fe0", "#6a2bf2", star("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf")],
  [9.9, "#d41c5c", "#a3107a", star("#ff6a00", "#ffae1a", "#fff3b8", "#ffe3c2")],
  [14, "#0b57d0", "#0a2f9c", star("#00a7b5", "#4be3cf", "#f4ffe0", "#c6fff2")],
  [15, "#5620b5", "#30107e", star("#ff2e7e", "#ff7fa0", "#ffe4c4", "#ffc4dd")],
  [16, "#d41c5c", "#a3107a", star("#ff6a00", "#ffae1a", "#fff3b8", "#ffe3c2")],
  [17.9, "#00705f", "#004a63", star("#ff4a1f", "#ff9a2b", "#fff0a0", "#ffd9b8")],
  [23.9, "#d23a06", "#a81445", star("#ff8a00", "#ffc21a", "#fffbd8", "#fff0c0")],
  [31.9, "#8d1187", "#4d1296", star("#3b5bff", "#76c6ff", "#f2fffb", "#d2e9ff")],
  [37.9, "#1a2fc0", "#5a1fb0", star("#ff2f6d", "#ff8a3d", "#ffe58a", "#ffc2d4")],
  [40, "#00705f", "#004a63", star("#ff2f6d", "#ff8a3d", "#ffe58a", "#ffc2d4")],
  [41.5, "#c4300a", "#a81445", star("#ff8a00", "#ffc21a", "#fffbd8", "#fff0c0")],
  [43, "#0b57d0", "#0a2f9c", star("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf")],
  [44.5, "#8d1187", "#4d1296", star("#3b5bff", "#76c6ff", "#f2fffb", "#d2e9ff")],
  [46, "#ffc21a", "#ff8f2e", star("#ff3d3d", "#ff7a2e", "#fff2b0", "#fff6da"), true],
].map(([at, sky, sky2, s, dark]) => ({ at, sky, sky2, star: s, ink: dark ? NIGHT : WHITE }));
const LOBBY = { sky: "#0a0428", sky2: "#1c0a52", star: star("#e6195f", "#ff6a2b", "#ffd84f", "#ffb0cf"), ink: WHITE };
const FLASHES = [6, 14, 15, 16, 18.7, 22, 25, 27.8, 29.2, 30.8, 34, 40, 41.5, 43, 44.5, 46];
const filmNow = () => (reel.currentTime > 0 ? FILM.findLast((f) => f.at <= reel.currentTime) : LOBBY);
let eclipse = { x: 0.5, y: 0.55, r: 0.4 }, reelTime = 0;
function playFilm() { reel.play().catch(() => {}); }
reel.controls = false;
playButton.hidden = false;
playButton.addEventListener("click", () => { playFilm(); reel.focus({ preventScroll: true }); });
reel.addEventListener("play", () => { playButton.hidden = true; reel.controls = true; });
$$("[data-play]").forEach((a) => a.addEventListener("click", playFilm));
/* Film ekrandan çıkınca durur; bağlantıyla başlatıldığında ekrana gelmesi beklenir. */
let filmSeen = false;
new IntersectionObserver(([e]) => {
  if (e.intersectionRatio > 0.5) filmSeen = true;
  else if (filmSeen && e.intersectionRatio < 0.2) { filmSeen = false; if (!document.fullscreenElement) reel.pause(); }
}, { threshold: [0, 0.2, 0.5, 0.6] }).observe(screenBox);

/* Açılışta yıldızın yeri: noktasız ı harfinin tam üstü. */
const iota = $("#iota"), baseline = $("#base"), word = $("#word");
let wordFont = 0, xHeight = 0.55;
function heroStar() {
  const vmin = unit();
  const r = narrow() ? innerWidth * 0.17 : Math.min(innerWidth * 0.105, innerHeight * 0.17);
  const box = iota.getBoundingClientRect();
  const top = baseline.getBoundingClientRect().bottom - wordFont * xHeight + scrollY; // sayfa koordinatı
  return { x: (box.left + box.width / 2) / innerWidth, y: (top - r * 1.24) / innerHeight, r: r / vmin };
}

/* ---------- Kaydırma: her sahnenin dinlenme aralığı ---------- */
let stops = [], docks = [], vw = 0, vh = 0;
function measure() {
  vw = innerWidth; vh = innerHeight;
  wordFont = parseFloat(getComputedStyle(word).fontSize);
  stops = $$("[data-scene]").map((el) => {
    const top = el.getBoundingClientRect().top + scrollY, h = el.offsetHeight;
    const name = el.dataset.scene;
    const slack = Math.max(0, h - vh);
    const from = name === "hero" ? 0 : top - vh * 0.04, to = name === "hero" ? vh * 0.06 : top + slack + vh * 0.04;
    return { name, from, to };
  });
  // Yıldız, film ekranının tam arkasında durur.
  const sb = screenBox.getBoundingClientRect(), st = $("#film").getBoundingClientRect().top;
  eclipse = { x: (sb.left + sb.width / 2) / vw, y: (sb.top - st + sb.height / 2) / vh, r: (narrow() ? Math.max(sb.width * 0.43, sb.height * 0.62) : sb.height * 0.585) / unit() };
  const order = stops.map((s) => s.name);
  docks = $$(".panel").map((el) => {
    const d = el.parentElement, r = d.getBoundingClientRect();
    return { el, n: +el.dataset.panel, home: order.indexOf(el.closest("[data-scene]").dataset.scene), w: el.offsetWidth, h: el.offsetHeight, x: r.left + el.offsetLeft - d.offsetLeft + el.offsetWidth / 2, y: r.top + scrollY + el.offsetTop - d.offsetTop + el.offsetHeight / 2 };
  });
}

/* Sahne konumu: 0 açılış, 1 alanlar, 2 yan yana, … Aradaki değerler geçiştir. */
function position(y) {
  for (let i = 0; i < stops.length; i++) {
    if (y <= stops[i].to) {
      if (i === 0 || y >= stops[i].from) return i;
      return i - 1 + clamp((y - stops[i - 1].to) / Math.max(1, stops[i].from - stops[i - 1].to));
    }
  }
  return stops.length - 1;
}

function mix(a, b, t) {
  const o = {};
  for (const k of ["x", "y", "r", "x2", "y2", "r2", "belt", "shell", "tail", "glow", "dust"]) o[k] = lerp(a[k], b[k], t);
  o.sky = hueLerp(rgb(a.sky), rgb(b.sky), t);
  o.sky2 = hueLerp(rgb(a.sky2), rgb(b.sky2), t);
  o.ink = t < 0.5 ? a.ink : b.ink;
  const m = (p, q) => Object.fromEntries(Object.keys(p).map((k) => [k, lerp3(p[k], q[k], t)]));
  o.a = m(a.a, b.a);
  o.b = m(a.b, b.b);
  return o;
}

/* Alan değişince renkler anında değil, yumuşayarak döner. */
let eased = null;
function ease(o, dt) {
  if (!eased) return (eased = o);
  const k = 1 - Math.exp(-dt * 7);
  for (const key of ["sky", "sky2"]) eased[key] = lerp3(eased[key], o[key], k);
  for (const set of ["a", "b"]) for (const c in o[set]) eased[set][c] = lerp3(eased[set][c], o[set][c], k);
  return { ...o, sky: eased.sky, sky2: eased.sky2, a: eased.a, b: eased.b };
}

/* ---------- Kare döngüsü ---------- */
const canvas = $("#star"), still = $("#star-still");
let scene = null, paused = matchMedia("(prefers-reduced-motion: reduce)").matches;
let clock = 0, last = 0, mx = 0, my = 0, px = 0, py = 0, pointer = false, inkNow = "";
const letters = $$(".letters i");

function frame(now) {
  requestAnimationFrame(frame);
  const raw = Math.min(0.05, (now - last) / 1000 || 0.016);
  last = now;
  const dt = paused ? 0 : raw;
  clock += dt;

  // M ı r a: harf genişlikleri yıldızın nabzıyla sırayla açılıp kapanır.
  const y = scrollY;
  if (y < vh && !paused) {
    letters.forEach((l, i) => { l.style.fontVariationSettings = `"wdth" ${(100 + 15 * Math.sin(clock * 0.9 - i * 1.57)).toFixed(1)}`; });
  }

  const g = position(y), i = Math.min(stops.length - 2, Math.floor(g)), t = smooth(g - i);
  const s = ease(mix(SCENES[stops[i].name](), SCENES[stops[i + 1].name](), t), paused ? 1 : raw);
  const vmin = unit();
  // Açılışta yıldız sayfayla birlikte kayar; sonrakilerde ekranda sabit durur.
  const lift = i === 0 ? y * (1 - t) : 0;
  const view = {
    ...s, x: s.x * vw, y: s.y * vh - lift, r: s.r * vmin, x2: s.x2 * vw, y2: s.y2 * vh, r2: s.r2 * vmin,
    mx, my, pointer: pointer && !paused, tx: -vw * 1.05, ty: vh * 0.95,
  };
  px = lerp(px, mx / vw - 0.5, 0.06); py = lerp(py, my / vh - 0.5, 0.06);
  view.px = px; view.py = py;
  if (!paused) { view.x += px * vmin * 0.02; view.y += py * vmin * 0.02; }

  root.style.setProperty("--sky", css(s.sky));
  root.style.setProperty("--sky2", css(s.sky2));
  const ink = css(s.ink);
  if (ink !== inkNow) root.style.setProperty("--ink", (inkNow = ink));

  // Filmdeki parlamalarda sayfanın yıldızı da parlar.
  const rt = reel.currentTime;
  if (rt > reelTime && rt - reelTime < 0.5 && FLASHES.some((f) => f > reelTime && f <= rt)) flare(1);
  reelTime = rt;

  panels(g, view, y);
  if (scene) { tune(raw); scene.render(view, dt); }
  else {
    still.style.transform = `translate(${view.x - 1}px, ${view.y - 1}px) scale(${view.r})`;
    still.style.background = `radial-gradient(circle at 35% 30%, ${css(s.a.Hot)}, ${css(s.a.Mid)} 45%, ${css(s.a.Deep)})`;
  }
}

/* Paneller açılışta yıldızın etrafında döner, sırası gelen kendi bölümüne iner (home: bölümün sırası). */
const ORBIT = [0, 0.9, 2.5, 4.0, 5.4], SIZE = [0, 112, 180, 186, 106];
function panels(g, v, y) {
  const small = narrow() ? 0.52 : clamp(vw / 1440, 0.72, 1.25);
  for (const d of docks) {
    const land = paused ? 1 : smooth(clamp((g - (d.home - 1) - 0.12) / 0.8));
    if (land >= 1) {
      if (d.state !== "docked") { d.state = "docked"; d.el.classList.remove("flying"); for (const k of ["opacity", "visibility", "zIndex", "transform"]) d.el.style[k] = ""; }
      continue;
    }
    if (d.state !== "flying") { d.state = "flying"; d.el.classList.add("flying"); }
    const a = ORBIT[d.n] + clock * 0.32, R = v.r * 1.8;
    let ox = Math.cos(a) * R, oz = Math.sin(a) * R, oy = Math.sin(a) * R * 0.2 + Math.cos(a) * R * 0.26 - R * 0.08;
    oy += Math.sin(clock * 0.9 + d.n) * 5;
    const persp = D / (D - oz);
    const k = (SIZE[d.n] * small) / d.w * persp;
    const cx = v.x + ox * persp, cy = v.y + oy * persp;
    const tx = d.x, ty = d.y - y;
    // İnişte hafif bir yay çizer.
    const arc = Math.sin(land * Math.PI) * -60;
    const X = lerp(cx, tx, land) - tx, Y = lerp(cy, ty, land) + arc - ty;
    const visible = Math.max(clamp(1 - g * 2.4), clamp((g - (d.home - 1)) * 5));
    d.el.style.opacity = visible;
    d.el.style.visibility = visible < 0.01 ? "hidden" : "";
    d.el.style.zIndex = oz < 0 && land < 0.35 ? 1 : 3;
    d.el.style.transform = `translate(${X}px, ${Y}px) perspective(900px) scale(${lerp(k, 1, land)}) rotateY(${(1 - land) * Math.cos(a) * 34}deg) rotateX(${(1 - land) * -10}deg) rotateZ(${(1 - land) * Math.cos(a) * 7}deg)`;
  }
}

/* Yavaş makinelerde çözünürlüğü düşür. */
let slow = 0, seen = 0;
function tune(raw) {
  if (++seen < 40 || document.hidden) return;
  slow = raw > 0.024 ? slow + 1 : Math.max(0, slow - 1);
  if (slow > 45 && scene.dpr > 0.8) { slow = 0; scene.resize(vw, vh, Math.max(0.75, scene.dpr * 0.75)); }
}

/* ---------- Bölüm etkileşimleri ---------- */
const flare = (p) => { if (!paused) scene?.flare(p); };

function setSpace(id, loud = true) {
  space = id;
  const s = SPACES[id];
  $$(".picks [data-space]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.space === id));
  $$(".switch [data-space]").forEach((b) => b.classList.toggle("on", b.dataset.space === id));
  $("#side-host").textContent = s.host;
  $("#side-name").textContent = s.name;
  $(".p-side").style.setProperty("--t", s.tint);
  $("#side-tabs").innerHTML = s.tabs.map(([t, f], i) => `<li class="${i ? "" : "on"}" style="--f:${f}">${t}</li>`).join("");
  if (loud) flare(0.9);
}
$$(".picks [data-space]").forEach((b) => b.addEventListener("click", () => setSpace(b.dataset.space)));

const gutter = $("#gutter"), splitPanel = $("#split-panel");
function setRatio(v) {
  ratio = clamp(v, 0.28, 0.72);
  splitPanel.style.setProperty("--ratio", `${(ratio * 100).toFixed(1)}%`);
  gutter.setAttribute("aria-valuenow", Math.round(ratio * 100));
}
gutter.addEventListener("pointerdown", (e) => { gutter.setPointerCapture(e.pointerId); e.preventDefault(); });
gutter.addEventListener("pointermove", (e) => {
  if (!gutter.hasPointerCapture(e.pointerId)) return;
  const r = splitPanel.getBoundingClientRect();
  setRatio((e.clientX - r.left) / r.width);
});
gutter.addEventListener("dblclick", () => setRatio(0.5));
gutter.addEventListener("keydown", (e) => {
  if (e.key === "ArrowLeft") setRatio(ratio - 0.04);
  else if (e.key === "ArrowRight") setRatio(ratio + 0.04);
  else return;
  e.preventDefault();
});

/* Komut çubuğu */
const input = $("#bar-in"), out = $("#bar-out");
const UNITS = { "km>mi": (n) => n * 0.621371, "mi>km": (n) => n * 1.609344, "kg>lb": (n) => n * 2.204623, "lb>kg": (n) => n * 0.453592, "c>f": (n) => n * 1.8 + 32, "f>c": (n) => (n - 32) / 1.8 };
const CITIES = { tokyo: "Asia/Tokyo", istanbul: "Europe/Istanbul", london: "Europe/London", berlin: "Europe/Berlin", "new york": "America/New_York", sydney: "Australia/Sydney" };
const num = (n) => new Intl.NumberFormat("en-US", { maximumFractionDigits: 2 }).format(n);

/* Küçük bir hesap makinesi: + - * / ve parantez. */
function calc(src) {
  const tk = src.match(/\d+(?:\.\d+)?|[-+*/()]/g);
  if (!tk || tk.join("") !== src.replace(/\s/g, "")) return NaN;
  let p = 0;
  const atom = () => {
    const x = tk[p++];
    if (x === "-") return -atom();
    if (x === "(") { const v = sum(); return tk[p++] === ")" ? v : NaN; }
    return x === undefined ? NaN : Number(x);
  };
  const term = () => { let v = atom(); while (tk[p] === "*" || tk[p] === "/") v = tk[p++] === "*" ? v * atom() : v / atom(); return v; };
  const sum = () => { let v = term(); while (tk[p] === "+" || tk[p] === "-") v = tk[p++] === "+" ? v + term() : v - term(); return v; };
  const v = sum();
  return p === tk.length ? v : NaN;
}

function answer(q) {
  const u = q.match(/^(-?\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:to|in)\s+([a-z]+)$/i);
  const f = u && UNITS[`${u[2]}>${u[3]}`.toLowerCase()];
  if (f) return [`${num(f(+u[1]))} ${u[3]}`, "Converted"];
  const c = q.match(/^time in (.+)$/i), zone = c && CITIES[c[1].trim().toLowerCase()];
  if (zone) return [new Date().toLocaleTimeString("en-US", { timeZone: zone, hour: "numeric", minute: "2-digit" }), "Local time"];
  if (/[-+*/]/.test(q)) { const v = calc(q); if (Number.isFinite(v)) return [num(v), "Calculated"]; }
  return null;
}

const ROWS = [
  ["Watching Mira fade", "Open tab"], ["Overnight focaccia", "Open tab"], ["Release checklist", "Open tab"],
  ["Open in Split View", "Command"], ["New Space", "Command"], ["Turn on Reader", "Command"],
];
function renderBar() {
  const q = input.value.trim(), ql = q.toLowerCase(), a = answer(q);
  const rows = ROWS.filter((r) => !q || r[0].toLowerCase().includes(ql)).slice(0, a ? 1 : 3);
  if (q && !a && rows.length < 3) rows.push([`Search for “${q}”`, "Search"]);
  out.replaceChildren(...(a ? [a, ...rows] : rows).map(([t, k], n) => {
    const b = document.createElement("button"), st = document.createElement("strong"), sp = document.createElement("span");
    b.type = "button"; b.tabIndex = -1;
    b.className = `${n ? "" : "hi"} ${a && !n ? "big" : ""}`;
    st.textContent = t; sp.textContent = k;
    b.append(st, sp);
    b.addEventListener("click", () => flare(1));
    return b;
  }));
}
input.addEventListener("input", () => { renderBar(); flare(0.22); });
$("#bar").addEventListener("submit", (e) => { e.preventDefault(); flare(1); });
let typing = 0;
$$("[data-try]").forEach((b) => b.addEventListener("click", () => {
  clearInterval(typing);
  const text = b.dataset.try;
  if (paused) { input.value = text; renderBar(); return; }
  let n = 0;
  typing = setInterval(() => {
    input.value = text.slice(0, ++n);
    renderBar();
    flare(0.2);
    if (n >= text.length) { clearInterval(typing); flare(1); }
  }, 55);
}));

/* Mira AI: yazılı örnek cevaplar */
const thread = $("#thread");
const ANSWERS = {
  "Can I see it tonight?": "Only near a peak, and from a dark place. Look for the constellation Cetus, low in the south on winter evenings. Otherwise bring a telescope.",
  "Summarize the page": "Mira brightens quickly and fades slowly, about every 332 days. Near its peak you can see it unaided; near its low point you can't.",
};
let writing = 0;
$("#asks").addEventListener("click", (e) => {
  const q = e.target.closest("button")?.textContent;
  if (!q) return;
  clearInterval(writing);
  const me = Object.assign(document.createElement("p"), { className: "me", textContent: q });
  const it = Object.assign(document.createElement("p"), { className: "it" });
  thread.replaceChildren(me, it);
  const words = ANSWERS[q].split(" ");
  if (paused) { it.textContent = ANSWERS[q]; return; }
  let n = 0;
  flare(0.4);
  writing = setInterval(() => {
    it.textContent = words.slice(0, ++n).join(" ");
    if (n >= words.length) clearInterval(writing);
  }, 45);
});

/* Kopyala, hareketi durdur, menü */
$("#copy").addEventListener("click", async (e) => {
  const b = e.currentTarget;
  try { await navigator.clipboard.writeText($("#cmd").textContent); b.textContent = "Copied"; flare(1); }
  catch { getSelection().selectAllChildren($("#cmd")); b.textContent = "Press ⌘C"; }
  setTimeout(() => { b.textContent = "Copy"; }, 1800);
});
const motion = $("#motion");
const syncMotion = () => { motion.textContent = paused ? "Play motion" : "Pause motion"; motion.setAttribute("aria-pressed", paused); };
motion.addEventListener("click", () => { paused = !paused; syncMotion(); });

addEventListener("pointermove", (e) => { mx = e.clientX; my = e.clientY; pointer = e.pointerType === "mouse"; }, { passive: true });
document.addEventListener("pointerleave", () => { pointer = false; });
addEventListener("scroll", () => root.classList.toggle("scrolled", scrollY > innerHeight * 0.5), { passive: true });
/* Yıldıza tıklayınca parlar. */
addEventListener("click", (e) => {
  if (e.target.closest("a, button, input, .panel, .land, .cmd, .screen")) return;
  const s = SCENES[stops[Math.round(position(scrollY))].name](), r = s.r * unit();
  const top = Math.round(position(scrollY)) === 0 ? scrollY : 0;
  if (Math.hypot(e.clientX - s.x * vw, e.clientY - (s.y * vh - top)) < r * 1.1) flare(1);
});

/* ---------- Başlat ---------- */
$$(".tail dl div").forEach((d, i) => d.style.setProperty("--i", i));
mx = innerWidth / 2; my = innerHeight / 2;
setSpace(space, false);
renderBar();
syncMotion();
function remeasure() {
  measure();
  scene?.resize(vw, vh, Math.min(devicePixelRatio || 1, 1.75));
}
measure();
addEventListener("resize", remeasure);
new ResizeObserver(measure).observe(document.body);
document.fonts?.ready.then(() => {
  // Yazı tipinin gerçek x yüksekliğini ölç: yıldız tam ı'nın üstüne otursun.
  const c = document.createElement("canvas").getContext("2d");
  c.font = `850 200px Anybody`;
  const m = c.measureText("ı").actualBoundingBoxAscent;
  if (m > 40) xHeight = m / 200;
  measure();
});
requestAnimationFrame(frame);

import("./star.js").then(({ createStar }) => {
  scene = createStar(canvas);
  remeasure();
  root.classList.add("has-star");
  if (!paused) setTimeout(() => flare(1), 500);
}).catch((err) => {
  console.warn("WebGL kullanılamıyor, düz yıldız gösteriliyor.", err);
  root.classList.add("no-star");
});
