import assert from "node:assert/strict";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { createCanvas } from "@napi-rs/canvas";
import { showcaseLayers, showcasePosterSvg } from "../_build/js/release/build/internal/showcase/showcase.js";
import { copy, renderCopy } from "../app/showcase/copy.mjs";
import { drawLayers } from "../app/showcase/layers.mjs";
import { buildPosterSvg } from "../app/showcase/poster.mjs";
import {
  LAB_FILES,
  assertBundleInputs,
  copyLabOutputs,
  renderShowcasePage,
} from "../tools/build-site.mjs";
import { checkSite } from "../tools/check-showcase.mjs";

// Run through `npm test` or `npm run verify`: test:host compiles the scene
// package and builds the Lab before this file imports build-site.mjs, whose
// static dependency chain reaches the compiled MoonBit scene.

const root = fileURLToPath(new URL("../", import.meta.url));
const template = readFileSync(join(root, "app/showcase/index.html"), "utf8");
const packageVersion = JSON.parse(readFileSync(join(root, "package.json"), "utf8")).version;

const MARKERS = `<html><head><style>/* STYLE */</style></head><body><!-- POSTER --><script id="showcase-data" type="application/json">/* DATA */</script><!-- SCRIPT --></body></html>`;

function tempDir(t, prefix) {
  const dir = mkdtempSync(join(tmpdir(), prefix));
  t.after(() => rmSync(dir, { force: true, recursive: true }));
  return dir;
}

test("copy defines every template placeholder in Chinese and English", () => {
  const keys = new Set(
    [...template.matchAll(/\{\{copy:([^{}]+)\}\}/g)].map((match) => match[1]),
  );
  assert.ok(keys.size > 10, "the template should use copy placeholders");
  const zh = copy.zh;
  const en = copy.en;
  assert.deepEqual(Object.keys(zh).sort(), Object.keys(en).sort());
  for (const key of keys) {
    assert.ok(Object.hasOwn(zh, key), `missing zh copy key ${key}`);
    assert.ok(Object.hasOwn(en, key), `missing en copy key ${key}`);
    assert.ok(typeof zh[key] === "string" && zh[key].length > 0, `empty zh copy key ${key}`);
    assert.ok(typeof en[key] === "string" && en[key].length > 0, `empty en copy key ${key}`);
  }
  const rendered = renderCopy(template, "zh");
  assert.ok(!rendered.includes("{{copy:"));
  assert.throws(() => renderCopy("{{copy:__missing__}}", "zh"), /Unknown copy key/);
});

test("renderShowcasePage fills each marker once and escapes embedded JSON", () => {
  const data = { schema: 1, text: "</script><b>天色</b>" };
  const html = renderShowcasePage({
    template: MARKERS,
    css: "body{color:#0E1A2B}",
    poster: "<svg></svg>",
    data,
    scriptSrc: "./showcase/app-AbC123.js",
  });
  assert.ok(html.includes("body{color:#0E1A2B}"));
  assert.ok(html.includes("<svg></svg>"));
  assert.ok(html.includes('<script type="module" src="./showcase/app-AbC123.js"></script>'));
  const raw = /<script id="showcase-data" type="application\/json">([\s\S]*?)<\/script>/.exec(html)[1];
  assert.ok(!raw.includes("<"));
  assert.deepEqual(JSON.parse(raw), data);

  const page = { css: "a{}", poster: "<svg></svg>", data, scriptSrc: "./showcase/app-AbC123.js" };
  assert.throws(
    () => renderShowcasePage({ ...page, template: MARKERS.replace("<!-- POSTER -->", "<!-- POSTER --><!-- POSTER -->") }),
    /exactly one <!-- POSTER -->/,
  );
  assert.throws(
    () => renderShowcasePage({ ...page, template: MARKERS.replace("/* STYLE */", "") }),
    /exactly one \/\* STYLE \*\//,
  );
  assert.throws(
    () => renderShowcasePage({ ...page, template: MARKERS, scriptSrc: "/showcase/app-AbC123.js" }),
    /relative hashed module URL/,
  );
});

test("assertBundleInputs rejects third-party modules", () => {
  assert.throws(
    () => assertBundleInputs({ inputs: { "node_modules/three/build/three.module.js": {} } }),
    /third-party modules/,
  );
  assert.doesNotThrow(() =>
    assertBundleInputs({ inputs: { "app/showcase/app.mjs": {}, "packages/host/runtime.mjs": {} } }),
  );
});

test("LAB_FILES is the exact set of Lab build outputs", () => {
  assert.deepEqual([...LAB_FILES].sort(), [
    "index.html",
    "pulse-replay.html",
    "pulse.json",
    "pulse.riv",
    "sky.html",
    "sky.mjs",
    "sky.riv",
  ]);
});

test("copyLabOutputs copies only the named Lab outputs and refuses bad inputs", async (t) => {
  const dir = tempDir(t, "rive-showcase-copy-");
  const src = join(dir, "lab-src");
  const dest = join(dir, "site", "lab");
  mkdirSync(src, { recursive: true });
  for (const name of LAB_FILES) writeFileSync(join(src, name), `lab:${name}`);
  // Files a local build or a visitor may have left in _build/lab.
  writeFileSync(join(src, "user-upload.riv"), "user bytes");
  writeFileSync(join(src, "signal.riv"), "not a build output");
  writeFileSync(join(src, "fixture.json"), "{}");
  mkdirSync(join(src, "nested"));
  writeFileSync(join(src, "nested", "x.txt"), "x");
  await copyLabOutputs(src, dest);
  assert.deepEqual(readdirSync(dest).sort(), [...LAB_FILES].sort());
  for (const name of LAB_FILES) {
    assert.equal(readFileSync(join(dest, name), "utf8"), `lab:${name}`);
  }
  assert.equal(existsSync(join(dest, "signal.riv")), false);
  assert.equal(existsSync(join(dest, "user-upload.riv")), false);

  const missing = join(dir, "missing-src");
  mkdirSync(missing, { recursive: true });
  for (const name of LAB_FILES) {
    if (name !== "sky.mjs") writeFileSync(join(missing, name), "x");
  }
  await assert.rejects(copyLabOutputs(missing, join(dir, "out-missing")), /_build\/lab\/sky\.mjs/);

  const bad = join(dir, "bad-src");
  mkdirSync(bad, { recursive: true });
  for (const name of LAB_FILES) writeFileSync(join(bad, name), "x");
  rmSync(join(bad, "pulse.json"));
  mkdirSync(join(bad, "pulse.json"));
  await assert.rejects(copyLabOutputs(bad, join(dir, "out-bad")), /regular file/);
});

async function makeWorkspace(t, prefix = "rive-showcase-site-") {
  const dir = tempDir(t, prefix);
  const site = join(dir, "_build/site");
  const write = async (rel, content) => {
    const file = join(dir, rel);
    await mkdir(dirname(file), { recursive: true });
    await writeFile(file, content);
  };
  await write("package.json", JSON.stringify({ version: packageVersion }));
  await write("index.html", "<!doctype html><title>preview</title>\n");
  await write("LICENSE", "MIT License\n");
  await write("THIRD_PARTY_NOTICES.md", "Third party notices\n");
  for (const name of LAB_FILES) await write(`_build/lab/${name}`, `lab ${name}\n`);
  const aotScript = "export const sky = true;\n";
  const aotPage = "<!doctype html><script>console.log('sky')</script>\n";
  const data = {
    schema: 1,
    version: packageVersion,
    sample: { id: "sky", name: { zh: "山湖天色", en: "Alpine Lake" } },
    evidence: {
      comparison: {
        command: "node tools/lab.mjs diff @gate @gate-next --runtime official",
        exitCode: 1,
        report: { changed: 1 },
      },
      regression: {
        traceUrl: "./lab/pulse.json",
        replayUrl: "./lab/pulse-replay.html",
        trace: { version: 1, steps: [] },
      },
      aot: {
        command: "node tools/compile.mjs sky.riv --out _build/site/aot/sky.mjs",
        source: "sky.riv",
        board: 0,
        machine: 0,
        moduleUrl: "./aot/sky.mjs",
        pageUrl: "./aot/sky.html",
        moduleBytes: Buffer.byteLength(aotScript),
        pageBytes: Buffer.byteLength(aotPage),
      },
    },
    routes: {
      lab: "./lab/",
      preview: "./preview/",
      aot: "./aot/sky.html",
      docs: "https://github.com/PerfectPan/rive.mbt/tree/main/docs",
      api: "https://mooncakes.io/docs/PerfectPan/rive",
      github: "https://github.com/PerfectPan/rive.mbt",
      toolkit: `https://github.com/PerfectPan/rive.mbt/releases/download/v${packageVersion}/rive.mbt-${packageVersion}.zip`,
    },
  };
  const html = renderShowcasePage({
    template,
    css: "body{background:#0E1A2B;color:#F4E4BE}",
    poster: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900"></svg>',
    data,
    scriptSrc: "./showcase/app-AbC123.js",
  });
  await write("_build/site/index.html", html);
  await write("_build/site/showcase/app-AbC123.js", 'import("./chunks/rive-Def456.js");\n');
  await write("_build/site/showcase/chunks/rive-Def456.js", "export const ready = true;\n");
  for (const name of LAB_FILES) await write(`_build/site/lab/${name}`, `lab ${name}\n`);
  await write("_build/site/preview/index.html", "<!doctype html><title>preview</title>\n");
  await write("_build/site/aot/sky.mjs", aotScript);
  await write("_build/site/aot/sky.html", aotPage);
  await write("_build/site/data/evidence.json", JSON.stringify(data.evidence));
  await write("_build/site/licenses/LICENSE", "MIT License\n");
  await write("_build/site/licenses/THIRD_PARTY_NOTICES.md", "Third party notices\n");
  return { dir, site, data, write };
}

test("checkSite accepts a complete site with the CI core license added", async (t) => {
  const { dir, site, write } = await makeWorkspace(t);
  assert.deepEqual(await checkSite(site, dir), []);
  await write("_build/site/licenses/moonbitlang-core/LICENSE", "MoonBit core license\n");
  await write("_build/site/licenses/moonbitlang-core/NOTICE", "MoonBit core notice\n");
  assert.deepEqual(await checkSite(site, dir), []);
  const missing = await checkSite(join(dir, "absent"), dir);
  assert.ok(missing.some((problem) => /missing/.test(problem)));
});

test("checkSite rejects files outside the publishing allowlist", async (t) => {
  const { dir, site, write } = await makeWorkspace(t);
  await write("_build/site/lab/signal.riv", "not a build output");
  let problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /allowlist: lab\/signal\.riv/.test(problem)));

  await rm(join(site, "lab/signal.riv"));
  await write("_build/site/report.json", "{}");
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /allowlist: report\.json/.test(problem)));
});

test("checkSite rejects changed copies and missing published files", async (t) => {
  const { dir, site, write, data } = await makeWorkspace(t);
  await write("_build/site/lab/pulse.json", "tampered\n");
  let problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /lab\/pulse\.json differs/.test(problem)));

  await write("_build/site/lab/pulse.json", `lab pulse.json\n`);
  await rm(join(site, "lab/sky.riv"));
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /Missing published file: lab\/sky\.riv/.test(problem)));

  await write("_build/site/lab/sky.riv", `lab sky.riv\n`);
  assert.deepEqual(await checkSite(site, dir), []);
  assert.equal(JSON.parse(await readFile(join(site, "data/evidence.json"), "utf8")).aot.source, data.evidence.aot.source);
});

test("checkSite verifies real evidence, sizes, relative URLs and template safety", async (t) => {
  const { dir, site, write } = await makeWorkspace(t);
  const siteHtml = () => readFile(join(site, "index.html"), "utf8");

  let html = await siteHtml();
  const patchedEvidence = html.replace('"exitCode":1', '"exitCode":0');
  assert.notEqual(patchedEvidence, html);
  await write("_build/site/index.html", patchedEvidence);
  let problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /Comparison evidence/.test(problem)));
  assert.ok(problems.some((problem) => /differs from data\/evidence\.json/.test(problem)));

  await write("_build/site/index.html", html);
  await write("_build/site/aot/sky.mjs", "export const sky = true;\n// appended\n");
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /moduleBytes/.test(problem)));
  await write("_build/site/aot/sky.mjs", "export const sky = true;\n");

  await write(
    "_build/site/index.html",
    html.replace("</body>", '<script src="https://cdn.example/x.js"></script></body>'),
  );
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /remote or non-relative resource on <script>/.test(problem)));

  await write("_build/site/index.html", html.replace("</body>", '<a href="/lab/">lab</a></body>'));
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /root-absolute URL/.test(problem)));

  await write("_build/site/index.html", html.replace("</body>", "{{copy:hero.tagline}}</body>"));
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /copy placeholder/.test(problem)));

  await write("_build/site/index.html", html.replace('id="rive-alert"', 'data-id="rive-alert"'));
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /#rive-alert/.test(problem)));

  await write(
    "_build/site/index.html",
    html.replace("</body>", '<span id="rive-status"></span></body>'),
  );
  problems = await checkSite(site, dir);
  assert.ok(problems.some((problem) => /#rive-status/.test(problem)));
});

function renderLayers(layers, width = 320, height = 180) {
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext("2d");
  drawLayers(ctx, layers, width, height);
  return Buffer.from(ctx.getImageData(0, 0, width, height).data);
}

function changedPixels(a, b) {
  let changed = 0;
  for (let i = 0; i < a.length; i += 4) {
    if (
      Math.abs(a[i] - b[i]) > 8 ||
      Math.abs(a[i + 1] - b[i + 1]) > 8 ||
      Math.abs(a[i + 2] - b[i + 2]) > 8
    ) {
      changed += 1;
    }
  }
  return changed / (a.length / 4);
}

function assertSafePoster(svg, label) {
  assert.ok(typeof svg === "string" && svg.trimStart().startsWith("<svg"), `${label}: no SVG root`);
  assert.ok(svg.includes("</svg>"), `${label}: SVG is truncated`);
  assert.ok(!/<script\b/i.test(svg), `${label}: poster contains a script`);
  assert.ok(!/<foreignObject\b/i.test(svg), `${label}: poster contains foreignObject`);
  assert.ok(!/<image\b/i.test(svg), `${label}: poster embeds an image`);
  assert.ok(!/\son[a-z]+\s*=/i.test(svg), `${label}: poster has an inline event handler`);
  assert.ok(!/(?:href|src)\s*=\s*["'](?!#)/i.test(svg), `${label}: poster references an external resource`);
  assert.ok(!/url\(\s*["']?(?:https?:)?\/\//i.test(svg), `${label}: poster uses a remote url()`);
  assert.ok(!/@import\b/i.test(svg), `${label}: poster imports a stylesheet`);
}

test("drawLayers paints supplied layers over the paper ground", () => {
  const empty = renderLayers({ width: 160, height: 90, layers: [] }, 160, 90);
  const painted = renderLayers(
    {
      width: 160,
      height: 90,
      layers: [
        {
          id: "ridge",
          points: [[0.1, 0.2], [0.9, 0.25], [0.8, 0.85], [0.2, 0.8]],
          fill: [0.95, 0.35, 0.2, 1],
        },
      ],
    },
    160,
    90,
  );
  assert.ok(changedPixels(painted, empty) > 0.15, "a sheet layer should change the canvas");
});

test("the compiled scene projects non-empty Dawn, Day and Night canvases and posters", () => {
  const scenes = [0, 1, 2].map((mode) =>
    JSON.parse(showcaseLayers(0, mode, mode, 1, 0, 0, true)));
  const empty = renderLayers({ width: 320, height: 180, layers: [] });
  const posters = [];
  const renders = [];
  for (const [index, scene] of scenes.entries()) {
    const label = ["Dawn", "Day", "Night"][index];
    assert.ok(Array.isArray(scene.layers) && scene.layers.length >= 4, `${label}: no projected layers`);
    for (const layer of scene.layers) {
      assert.ok(Array.isArray(layer.points) && layer.points.length >= 3, `${label}: layer has no polygon`);
      for (const point of layer.points) {
        const [x, y] = point;
        assert.ok(Number.isFinite(x) && Number.isFinite(y), `${label}: non-finite point`);
        assert.ok(x >= -0.01 && x <= 1.01 && y >= -0.01 && y <= 1.01, `${label}: point outside 0..1`);
      }
      assert.ok(Array.isArray(layer.fill) && layer.fill.length === 4, `${label}: layer has no fill`);
    }
    const poster = showcasePosterSvg(800, 450, index);
    assertSafePoster(poster, label);
    assert.ok(
      (poster.match(/<(?:path|polygon|polyline|circle|ellipse|rect)\b/g) ?? []).length >= 4,
      `${label}: poster draws no paper shapes`,
    );
    assert.ok(poster.length > 2000, `${label}: poster is suspiciously small`);
    posters.push(poster);
    const pixels = renderLayers(scene);
    assert.ok(changedPixels(pixels, empty) > 0.1, `${label}: canvas does not paint the projection`);
    renders.push(pixels);
  }
  assert.equal(new Set(posters).size, 3, "Dawn, Day and Night posters should differ");
  assert.ok(changedPixels(renders[0], renders[1]) > 0.03, "Dawn and Day canvases should differ");
  assert.ok(changedPixels(renders[0], renders[2]) > 0.03, "Dawn and Night canvases should differ");
  assert.ok(changedPixels(renders[1], renders[2]) > 0.03, "Day and Night canvases should differ");
});

test("buildPosterSvg returns the safe reduced-motion first frame", () => {
  const poster = buildPosterSvg({ width: 800, height: 450 });
  assertSafePoster(poster, "buildPosterSvg");
  assert.ok((poster.match(/<(?:path|polygon|polyline|circle|ellipse|rect)\b/g) ?? []).length >= 4);
  assert.ok(poster.length > 2000);
});
