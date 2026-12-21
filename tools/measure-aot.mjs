import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { openCompiled } from "../packages/lab/runtime/compiled.mjs";
import { withOfficialFile } from "../packages/lab/runtime/official.mjs";
import { installNodeCanvas } from "./lab/node-canvas.mjs";

const { values: { lite, timings, help } } = parseArgs({
  options: { lite: { type: "string" }, timings: { type: "boolean" }, help: { type: "boolean" } },
});
if (help) {
  console.log(`node tools/measure-aot.mjs [--lite <unpacked @rive-app/canvas-advanced-lite@2.59.0>] [--timings]
Run after npm run build. Uses only the original examples and local SDK files.
Writes JSON with raw and gzip bytes per resource, shared totals and Canvas 2D checks.
--timings measures warm signal instance creation and first draw with reusable sources.`);
  process.exit(0);
}

const samples = {
  signal: [
    { probe: [480, 466, "aba5c6ff"] },
    { input: 1, ms: 160, probe: [480, 466, "62b2a9ff"] },
    { ms: 160, probe: [480, 466, "19be8bff"] },
    { click: [480, 300], ms: 320, probe: [480, 466, "aba5c6ff"] },
  ],
  airship: [
    { probe: [480, 466, "b1dad1ff"] },
    { input: 1, ms: 650, probe: [480, 466, "62679bff"] },
    { input: 0, ms: 650, probe: [480, 466, "b1dad1ff"] },
  ],
  radio: [
    { probe: [613, 282, "f55330ff"] },
    { input: 88, probe: [501, 282, "f55330ff"] },
    { input: 93, probe: [557, 282, "f55330ff"] },
    { input: 108, probe: [725, 282, "f55330ff"] },
  ],
  orbit: [
    { probe: [527, 61, "fff9ebff"] },
    { ms: 2000, probe: [766, 300, "fff9ebff"] },
    { ms: 2000, probe: [527, 539, "fff9ebff"] },
  ],
  koi: [
    { probe: [363, 465, "e3a444ff"] },
    { ms: 370, probe: [387, 345, "e54625ff"] },
    { ms: 890, probe: [375, 321, "d93721ff"] },
    { ms: 1940, probe: [363, 501, "e4a747ff"] },
    { ms: 2310, probe: [372, 303, "e14124ff"] },
    { ms: 3790, probe: [384, 345, "e44424ff"] },
  ],
};

function size(data) {
  return { raw: data.byteLength, gzip9: gzipSync(data, { level: 9 }).byteLength };
}

function sum(...resources) {
  return resources.reduce((a, b) => ({ raw: a.raw + b.raw, gzip9: a.gzip9 + b.gzip9 }));
}

function loadModule(data) {
  return import("data:text/javascript;base64," + data.toString("base64"));
}

async function sdk(directory, name) {
  const pkg = JSON.parse(readFileSync(join(directory, "package.json"), "utf8"));
  assert.equal(pkg.name, name);
  assert.equal(pkg.version, "2.59.0");
  const js = readFileSync(join(directory, "canvas_advanced.mjs"));
  const wasm = readFileSync(join(directory, "rive.wasm"));
  // Why: --lite is an external directory. Import only the measured bytes from
  // the pinned npm release, even if another directory claims the same name.
  if (name.endsWith("-lite")) {
    assert.equal(createHash("sha256").update(js).update(wasm).digest("hex"),
      "92b4de4820f4c43d5e340c54afa6065136230cbec794e0d095e484974ffc74d6",
      "Expected the original canvas-advanced-lite 2.59.0 module and main Wasm");
  }
  const { default: init } = await loadModule(js);
  const files = { name, version: pkg.version, js: size(js), wasm: size(wasm) };
  return { runtime: await init({ wasmBinary: wasm }), files: { ...files, total: sum(files.js, files.wasm) } };
}

const width = 960, height = 600;
function capture(open, name, engine, inputs) {
  const canvas = createCanvas(width, height);
  const driver = open(canvas);
  try {
    assert.deepEqual([driver.width, driver.height], [width, height]);
    assert.deepEqual(driver.inputs.map(({ name, kind, initial }) => ({ name, kind, initial })), inputs);
    return samples[name].map(({ input, click, ms, probe: [x, y, rgba] }, index) => {
      if (input !== undefined) driver.do({ op: "input", index: 0, value: input });
      if (click) {
        for (const op of ["pointerDown", "pointerUp"]) {
          driver.do({ op, x: click[0], y: click[1], button: 0 });
        }
      }
      // Why: the compiled player already applies input changes at zero time.
      if (engine !== "aot" && (input !== undefined || click)) driver.do({ op: "advance", seconds: 0 });
      if (ms) driver.do({ op: "advance", seconds: ms / 1000 });
      if (input !== undefined && driver.inputs[0].kind !== "trigger") {
        assert.equal(driver.read().inputs[0], input);
      }
      driver.draw();
      const data = canvas.getContext("2d").getImageData(0, 0, width, height).data;
      const pixels = Buffer.from(data.buffer, data.byteOffset, data.byteLength);
      const offset = 4 * (y * width + x);
      assert.equal(pixels.toString("hex", offset, offset + 4), rgba,
        `${name} ${engine} frame ${index} at (${x}, ${y})`);
      return pixels;
    });
  } finally {
    driver.dispose();
  }
}

function difference(a, b) {
  let differentPixels = 0, error = 0;
  for (let i = 0; i < a.length; i += 4) {
    let delta = 0;
    for (let j = i; j < i + 4; j++) delta += Math.abs(a[j] - b[j]);
    if (delta) differentPixels++;
    error += delta;
  }
  return { differentPixels, meanChannelError: error / a.length };
}

function measure(open, count) {
  const canvases = Array.from({ length: count }, () => createCanvas(width, height));
  const times = [];
  for (let round = -3; round < 11; round++) {
    const players = [];
    try {
      const start = performance.now();
      for (const canvas of canvases) {
        const player = open(canvas);
        players.push(player);
        player.draw();
        canvas.getContext("2d").getImageData(480, 466, 1, 1);
      }
      if (round >= 0) times.push(performance.now() - start);
    } finally {
      for (const player of players) player.dispose();
    }
  }
  times.sort((a, b) => a - b);
  return Number(times[Math.floor(times.length / 2)].toFixed(3));
}

function totals(riv, aot, sdks) {
  const result = { riv, aot };
  for (const [id, sdk] of Object.entries(sdks)) result[id] = sum(riv, sdk.files.total);
  return result;
}

async function main() {
  installNodeCanvas({ blobOnly: true });
  globalThis.fetch = () => { throw Error("Network disabled"); };
  const full = "@rive-app/canvas-advanced";
  const sdks = { advanced: await sdk(dirname(fileURLToPath(import.meta.resolve(full))), full) };
  if (lite !== undefined) sdks.lite = await sdk(lite, full + "-lite");
  const report = {
    node: process.version, zlib: process.versions.zlib,
    bytes: "Separate gzip level 9 per resource. AOT includes a complete ESM per asset. " +
      "Asset and shared SDK costs include one canvas_advanced.mjs, one rive.wasm and the original .riv files. " +
      "Excludes fallback Wasm and host code. With a cached SDK only .riv files transfer.",
    sdk: Object.fromEntries(Object.entries(sdks).map(([id, sdk]) => [id, sdk.files])),
    canvas: "960x600 RGBA. Apply optional input at index 0 or click, then advance by the specified ms. " +
      "Probe [x,y,rgbaHex] must match every engine. Pixel differences are measured against AOT.",
    assets: {}, unsupported: {},
  };
  for (const name of Object.keys(samples)) {
    const bytes = readFileSync(new URL(`../examples/${name}.riv`, import.meta.url));
    const mode = name === "orbit" ? { clip: 0 } : { machine: 0 };
    let output;
    try {
      output = await compile(bytes, mode);
    } catch (error) {
      if (!(error instanceof CompileError)) throw error;
      report.unsupported[name] = { riv: size(bytes), reason: error.message };
      process.exitCode = 1;
      continue;
    }
    const js = Buffer.from(output.code);
    const module = await loadModule(js);
    const config = { board: 0, clip: -1, machine: -1, ...mode, watch: [] };
    const aot = canvas => openCompiled(module, { ...config, canvas });
    const inputs = module.info.inputs.map(({ name, kind, initial }) => ({ name, kind, initial }));
    const frames = capture(aot, name, "aot", inputs);
    const asset = report.assets[name] = {
      ...totals(size(bytes), size(js), sdks), ...mode, inputs,
      checkpoints: samples[name].map(step => ({ ...step })),
    };
    const timed = timings && name === "signal";
    if (timed) {
      report.signalMedianMs = {
        scope: "Node Lab adapters, 3 warmups then 11 rounds per batch. " +
          "Create distinct players, draw and read one pixel each. Reuse loaded ESM, initialized SDK, " +
          "parsed file and canvases. Excludes downloads, imports, source loading and disposal.",
        aot: { one: measure(aot, 1), four: measure(aot, 4) },
      };
    }
    for (const [id, sdk] of Object.entries(sdks)) {
      await withOfficialFile(sdk.runtime, bytes, open => {
        const official = canvas => open({ ...config, canvas });
        const reference = capture(official, name, id, inputs);
        for (const [i, pixels] of reference.entries()) {
          asset.checkpoints[i][id] = difference(frames[i], pixels);
        }
        if (timed) report.signalMedianMs[id] = { one: measure(official, 1), four: measure(official, 4) };
      });
    }
  }
  const assets = Object.values(report.assets);
  if (assets.length) report.shared = totals(sum(...assets.map(a => a.riv)), sum(...assets.map(a => a.aot)), sdks);
  return report;
}

// Why: the Lite SDK prints a WebGL capability notice during Canvas 2D setup.
console.log = console.error;
try {
  process.stdout.write(JSON.stringify(await main(), null, 2) + "\n");
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
