import { mkdir, readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { createCanvas } from "@napi-rs/canvas";
import { build } from "esbuild";
import { compile } from "../packages/aot/compile.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { createBackend } from "../packages/lab/session.mjs";
import { sweep } from "../packages/lab/explore.mjs";
import { nodeOfficial } from "./lab/official.mjs";
import { packPage } from "../app/lab/reproduction.mjs";
import { renderLab } from "../app/lab/ui/_build/js/release/build/lab.js";
import { helpers } from "../packages/aot/emit.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { skyBytes } from "./artboards/sky.mjs";
import { pulseBytes } from "./artboards/pulse.mjs";
import { tideBytes } from "./artboards/tide.mjs";
import { atlasBytes } from "./artboards/atlas.mjs";
import { featuredSamples } from "./artboards/featured.mjs";
import { gateBytes } from "./artboards/gate.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const file = (path, encoding) => readFile(new URL("../" + path, import.meta.url), encoding);
const featured = featuredSamples();
const expectedFeatured = ["aurora", "reef", "foundry"];
if (!Array.isArray(featured) ||
    featured.map(item => item?.id).join(",") !== expectedFeatured.join(",")) {
  throw Error("featuredSamples() must return aurora, reef, foundry in order");
}
const moreSamples = [
  ["tide", "双生水母", "换色与图层切换", tideBytes()],
  ["atlas", "旅行图鉴", "网格与裁剪", atlasBytes()],
  ["sky", "山湖天色", "语义选择", skyBytes()],
  ["pulse", "脉冲信标", "动态命中", pulseBytes()],
  ["signal", "轻触开关", "触发器"],
  ["airship", "飞艇巡航", "多层过渡"],
  ["radio", "调频电台", "数值混合"],
  ["orbit", "环星轨道", "动画时钟"],
  ["koi", "锦鲤游弋", "骨骼变形"],
];
const assets = [];
const seen = new Set();
for (const item of featured) {
  if (!item || typeof item.id !== "string" || !item.id || seen.has(item.id) ||
      !item.name || !item.topic || !(item.bytes instanceof Uint8Array) || !item.bytes.length) {
    throw Error("Invalid featured sample: " + String(item?.id));
  }
  seen.add(item.id);
  assets.push({ ...item, featured: true, emit: false });
}
for (const [id, name, topic, embedded] of moreSamples) {
  if (seen.has(id)) throw Error("Duplicate sample id: " + id);
  seen.add(id);
  const bytes = embedded ?? await file("examples/" + id + ".riv");
  assets.push({ id, name, topic, bytes, featured: false, emit: Boolean(embedded) });
}

function thumbnail(bytes) {
  const movie = new Movie(bytes);
  try {
    const b = movie.info.boards[0];
    movie.select(0, -1, b.machines.length ? 0 : -1);
    const surface = createCanvas(144, Math.round(144 * b.height / b.width));
    drawFrame(surface.getContext("2d"), b, movie.picture());
    return surface.toDataURL("image/png");
  } finally {
    movie.dispose();
  }
}

const catalog = [];
for (const { id, name, topic, bytes, featured } of assets) {
  catalog.push({
    id, name, topic, featured,
    image: thumbnail(bytes),
    data: Buffer.from(bytes).toString("base64"),
  });
}

// Why: Lab runs offline without esbuild. Ship separate code for animated
// vertices so a control with fixed paths keeps its existing download size.
async function prebundle(modules, globalName) {
  const exports = Object.entries(modules).map(([mod, symbols]) =>
    'export { ' + symbols + ' } from "./' + mod + '.mjs";').join("\n");
  const { outputFiles } = await build({
    stdin: { contents: exports, resolveDir: root + "packages/aot" },
    format: "iife", globalName, platform: "neutral",
    minify: true, bundle: true, write: false, target: "es2020",
  });
  return outputFiles[0].text + "\nconst {" + Object.values(modules).join(",") + "}=" + globalName + ";\n";
}
const { points, callbacks, reversals, boolean, scalar, timed, ...common } = helpers;
const [core, pointSupport, callbackSupport, reversalSupport, booleanSupport, scalarSupport, timedSupport] =
  await Promise.all([
    prebundle(common, "support"),
    prebundle({ points }, "pointSupport"),
    prebundle({ callbacks }, "callbackSupport"),
    prebundle({ reversals }, "reversalSupport"),
    prebundle({ boolean }, "booleanSupport"),
    prebundle({ scalar }, "scalarSupport"),
    prebundle({ timed }, "timedSupport"),
  ]);
const [template, css, notices, validation, license, tailwind, apache] = await Promise.all([
  file("app/lab/index.html", "utf8"), file("_build/lab-ui.css", "utf8"),
  file("THIRD_PARTY_NOTICES.md", "utf8"), file("node_modules/valibot/LICENSE.md", "utf8"),
  file("LICENSE", "utf8"),
  file("node_modules/tailwindcss/LICENSE", "utf8"),
  file("app/lab/ui/.mooncakes/moonbitlang/moonback/LICENSE", "utf8"),
]);
for (const marker of ["/* STYLE */", "/* SCRIPT */", "<!-- LAB -->"]) {
  if (!template.includes(marker)) throw Error("Missing Lab template marker: " + marker);
}
const shell = template.replace("<!-- LAB -->", () => renderLab())
  .replace("/* STYLE */", () => css)
  .replace("</body>", () => "<!--\n" + [license, notices, "Valibot", validation, "Tailwind CSS", tailwind, "Rabbita and MoonBack", apache].join("\n") + "\n--></body>");
const gatePair = [gateBytes(.75), gateBytes(.9)]
  .map(bytes => Buffer.from(bytes).toString("base64"));
const bundle = await build({
  absWorkingDir: root,
  entryPoints: ["app/lab/app.mjs"], bundle: true, minify: true, write: false,
  format: "esm", target: "es2022", platform: "browser",
  define: {
    LAB_SHELL: JSON.stringify(shell),
    LAB_EXAMPLES: JSON.stringify(catalog),
    LAB_GATE_PAIR: JSON.stringify(gatePair),
    LAB_PRELUDE: JSON.stringify({
      core: "/*!\n" + license + "\n*/\n" + core,
      points: pointSupport,
      callbacks: callbackSupport,
      reversals: reversalSupport,
      boolean: booleanSupport,
      scalar: scalarSupport,
      timed: timedSupport,
    }),
  },
  loader: { ".wasm": "binary" },
});
const js = bundle.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");
const output = shell.replace("/* SCRIPT */", () => js);
if (!output.includes('id="program"') || !output.includes('id="recording">null')) {
  throw Error("Missing an offline lab entry point");
}
const destination = root + "_build/lab/";
await mkdir(destination, { recursive: true });
await writeFile(destination + "index.html", output);
for (const { id, bytes, emit } of assets) {
  if (emit) await writeFile(destination + id + ".riv", bytes);
}

const { code, info } = await compile(skyBytes());
await writeFile(destination + "sky.mjs", code);
await writeFile(destination + "sky.html", standalonePage(Buffer.from(code), info));

// Produce a real reloadable case with the same probe as the UI. A runtime
// fix can close the discrepancy, in which case keep the centre sample.
const pulse = pulseBytes();
const reference = await createBackend("official", pulse, { official: await nodeOfficial() });
const moonbit = await createBackend("moonbit", pulse);
const trace = {
  version: 1, sha256: moonbit.sha256, board: 0, machine: 0, clip: -1,
  watch: [{ path: "lastPressed", kind: "string" }], steps: [],
};
const { samples } = await sweep(reference, moonbit, trace, { role: 1, label: "Pulse" });
const sample = samples.find(s => s.change) ?? samples[Math.floor(samples.length / 2)];
if (!sample.steps) throw Error("Pulse target not found");
trace.steps = sample.steps;
const record = { asset: { id: "pulse" }, runtime: "moonbit", pair: true, trace };
await writeFile(destination + "pulse.json", JSON.stringify(trace) + "\n");
await writeFile(destination + "pulse-replay.html", packPage(shell, js, record));
console.log("Built _build/lab with the workbench, standalone sky control and pulse replay");
