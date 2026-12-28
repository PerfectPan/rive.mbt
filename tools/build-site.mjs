import { build } from "esbuild";
import { lstat, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { renderCopy } from "../app/showcase/copy.mjs";
import { buildPosterSvg } from "../app/showcase/poster.mjs";
import { buildShowcaseArtifacts } from "./showcase-artifacts.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
// The site has one fixed output directory. Only the named outputs below are
// copied; anything else in _build/lab may be a user file and is never read.
const site = join(root, "_build/site");
export const LAB_FILES = [
  "index.html",
  "pulse-replay.html",
  "pulse.json",
  "pulse.riv",
  "sky.html",
  "sky.mjs",
  "sky.riv",
];

async function requireFile(path, label) {
  let info;
  try {
    info = await lstat(path);
  } catch (error) {
    if (error.code === "ENOENT") throw Error(`Missing ${label}.`);
    throw error;
  }
  if (!info.isFile()) throw Error(`${label} must be a regular file.`);
}

export async function copyLabOutputs(srcDir, destDir) {
  await mkdir(destDir, { recursive: true });
  for (const name of LAB_FILES) {
    const source = join(srcDir, name);
    await requireFile(source, `_build/lab/${name} (run npm run lab first)`);
    await writeFile(join(destDir, name), await readFile(source));
  }
  return LAB_FILES.slice();
}

export function assertBundleInputs(metafile) {
  for (const input of Object.keys(metafile.inputs)) {
    if (input.split("\\").join("/").includes("node_modules/")) {
      throw Error(`The showcase bundle must not include third-party modules: ${input}`);
    }
  }
}

function escapeScriptJson(value) {
  return JSON.stringify(value)
    .replace(/</g, "\\u003c")
    .replace(/\u2028/g, "\\u2028")
    .replace(/\u2029/g, "\\u2029");
}

export function renderShowcasePage({ template, css, poster, data, scriptSrc }) {
  if (!/^\.\/showcase\/app-[A-Za-z0-9_-]+\.js$/.test(scriptSrc)) {
    throw Error(`The showcase entry must be a relative hashed module URL, got ${scriptSrc}`);
  }
  const fills = [
    ["/* STYLE */", css],
    ["<!-- POSTER -->", poster],
    ["/* DATA */", escapeScriptJson(data)],
    ["<!-- SCRIPT -->", `<script type="module" src="${scriptSrc}"></script>`],
  ];
  for (const [marker, value] of fills) {
    if (template.split(marker).length !== 2) {
      throw Error(`Expected exactly one ${marker} in app/showcase/index.html.`);
    }
    if (typeof value !== "string" || value.length === 0) {
      throw Error(`The value for ${marker} is missing.`);
    }
  }
  let html = renderCopy(template, "zh");
  if (html.includes("{{copy:")) {
    throw Error("The rendered showcase template still contains a copy placeholder.");
  }
  for (const [marker, value] of fills) {
    html = html.replace(marker, () => value);
  }
  return html;
}

async function bundleShowcase() {
  const result = await build({
    absWorkingDir: root,
    entryPoints: ["app/showcase/app.mjs"],
    bundle: true,
    splitting: true,
    format: "esm",
    platform: "browser",
    target: "es2022",
    minify: true,
    metafile: true,
    write: false,
    // Shaders live as readable .glsl sources and are inlined at build time;
    // no shader file is published next to the bundles.
    loader: { ".glsl": "text" },
    outdir: join(site, "showcase"),
    entryNames: "app-[hash]",
    chunkNames: "chunks/[name]-[hash]",
    assetNames: "assets/[name]-[hash]",
    logLevel: "silent",
  });
  assertBundleInputs(result.metafile);
  const outputs = Object.entries(result.metafile.outputs);
  const entry = outputs.find(([, meta]) =>
    meta.entryPoint?.split("\\").join("/").endsWith("app/showcase/app.mjs"));
  if (!entry) throw Error("The showcase bundle has no entry output.");
  const [entryKey, entryMeta] = entry;
  const riveInput = Object.keys(result.metafile.inputs)
    .find((path) => path.split("\\").join("/").endsWith("app/showcase/rive-stage.mjs"));
  if (!riveInput) throw Error("The showcase app must import app/showcase/rive-stage.mjs.");
  const entryInputs = Object.keys(entryMeta.inputs ?? {});
  if (entryInputs.includes(riveInput)) {
    throw Error("The Rive runtime must be loaded lazily, not from the showcase entry module.");
  }
  if (!outputs.some(([key, meta]) => key !== entryKey && Object.keys(meta.inputs ?? {}).includes(riveInput))) {
    throw Error("The lazy Rive runtime chunk is missing from the showcase bundle.");
  }
  for (const file of result.outputFiles) {
    await mkdir(dirname(file.path), { recursive: true });
    await writeFile(file.path, file.contents);
  }
  const entryFile = resolve(root, entryKey);
  const scriptSrc = "./" + relative(site, entryFile).split(sep).join("/");
  if (!/^\.\/showcase\/app-[A-Za-z0-9_-]+\.js$/.test(scriptSrc)) {
    throw Error(`Unexpected showcase entry output: ${entryKey}`);
  }
  return scriptSrc;
}

export async function buildSite() {
  for (const rel of [
    "app/showcase/index.html",
    "app/showcase/style.css",
    "app/showcase/app.mjs",
    "index.html",
    "LICENSE",
    "THIRD_PARTY_NOTICES.md",
    ...LAB_FILES.map((name) => `_build/lab/${name}`),
  ]) {
    await requireFile(join(root, rel), rel);
  }
  await rm(site, { recursive: true, force: true });
  await mkdir(join(site, "showcase"), { recursive: true });
  const scriptSrc = await bundleShowcase();
  await copyLabOutputs(join(root, "_build/lab"), join(site, "lab"));
  for (const [source, target] of [
    ["index.html", "preview/index.html"],
    ["LICENSE", "licenses/LICENSE"],
    ["THIRD_PARTY_NOTICES.md", "licenses/THIRD_PARTY_NOTICES.md"],
  ]) {
    await mkdir(join(site, dirname(target)), { recursive: true });
    await writeFile(join(site, target), await readFile(join(root, source)));
  }
  const data = await buildShowcaseArtifacts({ root, outDir: site });
  for (const rel of ["data/evidence.json", "aot/sky.mjs", "aot/sky.html"]) {
    await requireFile(join(site, rel), `generated ${rel}`);
  }
  const [template, css] = await Promise.all([
    readFile(join(root, "app/showcase/index.html"), "utf8"),
    readFile(join(root, "app/showcase/style.css"), "utf8"),
  ]);
  const html = renderShowcasePage({
    template,
    css,
    poster: buildPosterSvg({ width: 1600, height: 900 }),
    data,
    scriptSrc,
  });
  await writeFile(join(site, "index.html"), html);
  console.log("Built _build/site with the showcase page, Lab, preview, AOT control and evidence.");
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    await buildSite();
  } catch (error) {
    console.error(error.message ?? String(error));
    process.exitCode = 1;
  }
}
