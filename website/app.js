// Mira landing page: interactive command bar demo.
(() => {
  "use strict";

  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;

  const input = document.getElementById("palette-input");
  const result = document.querySelector(".palette-result");
  if (!input || !result) return;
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
