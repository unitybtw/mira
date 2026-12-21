// Denetim kareleri: node scripts/star_stills.mjs <klasör> <vuruş> <vuruş> …
import { bundle } from "@remotion/bundler";
import { openBrowser, renderStill, selectComposition } from "@remotion/renderer";
import path from "node:path";
const [out, ...beats] = process.argv.slice(2);
const chromiumOptions = { gl: "angle" };
const serveUrl = await bundle({ entryPoint: path.resolve("src/index.ts") });
const puppeteerInstance = await openBrowser("chrome", { chromiumOptions });
const composition = await selectComposition({ serveUrl, id: "MiraStar", puppeteerInstance });
const queue = [...beats];
await Promise.all([0, 1, 2, 3].map(async () => {
  for (let b; (b = queue.shift()) !== undefined;) {
    await renderStill({ serveUrl, composition, puppeteerInstance, chromiumOptions, frame: Math.min(composition.durationInFrames - 1, Math.round(b * 30)), output: `${out}/${String(b).padStart(6, "0")}.jpg`, imageFormat: "jpeg", jpegQuality: 88,
      onBrowserLog: (l) => l.type === "error" && console.log(b, l.text) });
  }
}));
await puppeteerInstance.close({ silent: true });
