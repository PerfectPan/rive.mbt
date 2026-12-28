import { existsSync } from "node:fs";
import { lstat, readFile, readdir } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { isDeepStrictEqual } from "node:util";
import { LAB_FILES } from "./build-site.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));

export const REQUIRED_IDS = [
  "showcase",
  "stage",
  "scene-canvas",
  "scene-poster",
  "fallback-note",
  "rive-panel",
  "rive-canvas",
  "rive-status",
  "rive-alert",
  "mode-tabs",
  "rive-play",
  "motion-toggle",
  "lang-toggle",
  "evidence-comparison",
  "evidence-regression",
  "aot-frame",
  "aot-open",
  "aot-download",
  "copy-install",
];

// Pages uploads the whole directory, so only these published paths may exist.
export const SITE_FILES = [
  /^index\.html$/,
  /^showcase\/app-[A-Za-z0-9_-]+\.js$/,
  /^showcase\/chunks\/(?:[A-Za-z0-9_.-]+\/)*[A-Za-z0-9_.-]+\.js$/,
  /^lab\/(?:index\.html|pulse-replay\.html|pulse\.json|pulse\.riv|sky\.html|sky\.mjs|sky\.riv)$/,
  /^preview\/index\.html$/,
  /^aot\/sky\.mjs$/,
  /^aot\/sky\.html$/,
  /^data\/evidence\.json$/,
  /^licenses\/(?:LICENSE|THIRD_PARTY_NOTICES\.md)$/,
  /^licenses\/moonbitlang-core\/(?:LICENSE|NOTICE)$/,
];

async function walk(dir, prefix, files) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const rel = prefix ? `${prefix}/${entry.name}` : entry.name;
    if (entry.isSymbolicLink() || !entry.isDirectory() && !entry.isFile()) {
      files.push({ rel, bad: true });
    } else if (entry.isDirectory()) {
      await walk(join(dir, entry.name), rel, files);
    } else {
      files.push({ rel });
    }
  }
}

function tagAttributes(html) {
  const found = [];
  for (const match of html.matchAll(/<([a-zA-Z][a-zA-Z0-9-]*)\b([^>]*)>/g)) {
    for (const attr of match[2].matchAll(/\b(src|href)\s*=\s*(?:"([^"]*)"|'([^']*)')/gi)) {
      found.push({
        tag: match[1].toLowerCase(),
        attr: attr[1].toLowerCase(),
        value: attr[2] ?? attr[3] ?? "",
      });
    }
  }
  return found;
}

function sitePath(site, value) {
  if (!value.startsWith("./")) return null;
  const clean = value.split("#")[0].split("?")[0];
  const parts = [];
  for (const part of clean.split("/")) {
    if (part === "" || part === ".") continue;
    if (part === "..") {
      if (parts.length === 0) return null;
      parts.pop();
    } else {
      parts.push(part);
    }
  }
  if (clean.endsWith("/")) parts.push("index.html");
  const rel = parts.join("/");
  return existsSync(join(site, rel)) ? rel : null;
}

export async function checkSite(siteDir = join(root, "_build/site"), base = root) {
  const site = resolve(siteDir);
  const problems = [];
  const fail = (message) => problems.push(message);
  try {
    if (!(await lstat(site)).isDirectory()) return [`${site} is not a directory.`];
  } catch {
    return [`${site} is missing. Run npm run site first.`];
  }

  const files = [];
  await walk(site, "", files);
  const present = new Set();
  for (const file of files) {
    if (file.bad) fail(`The site contains a link or special file: ${file.rel}`);
    else if (!SITE_FILES.some((pattern) => pattern.test(file.rel))) {
      fail(`The site contains a file outside the publishing allowlist: ${file.rel}`);
    } else present.add(file.rel);
  }

  const entries = [...present].filter((rel) => /^showcase\/app-[A-Za-z0-9_-]+\.js$/.test(rel));
  if (entries.length !== 1) fail(`Expected one hashed showcase entry module, found ${entries.length}.`);
  if (![...present].some((rel) => /^showcase\/chunks\/.*\.js$/.test(rel))) {
    fail("The showcase lazy chunks are missing.");
  }
  for (const rel of [
    "index.html",
    "preview/index.html",
    "aot/sky.mjs",
    "aot/sky.html",
    "data/evidence.json",
    "licenses/LICENSE",
    "licenses/THIRD_PARTY_NOTICES.md",
    ...LAB_FILES.map((name) => `lab/${name}`),
  ]) {
    if (!present.has(rel)) fail(`Missing published file: ${rel}`);
  }

  const compare = async (siteRel, sourceFile) => {
    if (!present.has(siteRel)) return;
    const [actual, expected] = await Promise.all([
      readFile(join(site, siteRel)),
      readFile(sourceFile).catch(() => null),
    ]);
    if (!expected) fail(`Cannot read the source for ${siteRel}.`);
    else if (!actual.equals(expected)) fail(`${siteRel} differs from its source file.`);
  };
  for (const name of LAB_FILES) await compare(`lab/${name}`, join(base, "_build/lab", name));
  await compare("preview/index.html", join(base, "index.html"));
  await compare("licenses/LICENSE", join(base, "LICENSE"));
  await compare("licenses/THIRD_PARTY_NOTICES.md", join(base, "THIRD_PARTY_NOTICES.md"));

  if (!present.has("index.html")) return problems;
  const html = await readFile(join(site, "index.html"), "utf8");
  for (const marker of ["/* STYLE */", "<!-- POSTER -->", "/* DATA */", "<!-- SCRIPT -->"]) {
    if (html.includes(marker)) fail(`index.html still contains the template marker ${marker}.`);
  }
  if (html.includes("{{copy:")) fail("index.html still contains a copy placeholder.");
  const idCounts = new Map();
  for (const tag of html.matchAll(/<([a-zA-Z][a-zA-Z0-9-]*)\b([^>]*)>/g)) {
    for (const attr of tag[2].matchAll(/(?:^|\s)([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) {
      if (attr[1].toLowerCase() !== "id") continue;
      const value = attr[2] ?? attr[3] ?? "";
      idCounts.set(value, (idCounts.get(value) ?? 0) + 1);
    }
  }
  for (const id of REQUIRED_IDS) {
    const count = idCounts.get(id) ?? 0;
    if (count !== 1) fail(`index.html must contain exactly one #${id}, found ${count}.`);
  }
  if ((html.match(/<h1\b/g) ?? []).length !== 1) fail("index.html must contain exactly one h1.");
  if (entries.length === 1 && !html.includes(`src="./${entries[0]}"`)) {
    fail(`index.html does not load the hashed entry ${entries[0]}.`);
  }
  for (const block of html.matchAll(/<style\b[^>]*>([\s\S]*?)<\/style>/gi)) {
    if (/@import\b/i.test(block[1]) || /url\(\s*["']?(?:https?:)?\/\//i.test(block[1])) {
      fail("index.html loads a stylesheet resource from a remote URL.");
    }
  }

  let github = false;
  for (const { tag, value } of tagAttributes(html)) {
    if (value === "" || value.startsWith("#")) continue;
    if (/^(?:[a-z][a-z0-9+.-]*:|\/\/)/i.test(value)) {
      if (tag === "a" && /^https?:\/\//i.test(value)) {
        if (value.includes("github.com/PerfectPan/rive.mbt")) github = true;
      } else {
        fail(`index.html uses a remote or non-relative resource on <${tag}>: ${value}`);
      }
    } else if (value.startsWith("/")) {
      fail(`index.html uses a root-absolute URL that breaks under /rive.mbt/: ${value}`);
    } else if (sitePath(site, value) === null) {
      fail(`index.html references a relative URL that is not published: ${value}`);
    }
  }
  if (!github) fail("index.html does not link to the GitHub repository.");

  const dataBlocks = [
    ...html.matchAll(/<script\b[^>]*\bid\s*=\s*["']showcase-data["'][^>]*>([\s\S]*?)<\/script>/gi),
  ];
  if (dataBlocks.length !== 1) {
    fail(`Expected exactly one #showcase-data script, found ${dataBlocks.length}.`);
  } else {
    const raw = dataBlocks[0][1];
    if (raw.includes("<")) fail("Embedded showcase JSON must escape < as \\u003c.");
    let data = null;
    try {
      data = JSON.parse(raw);
    } catch (error) {
      fail(`Embedded showcase JSON is not valid JSON: ${error.message}`);
    }
    if (data) await checkData({ base, site, data, fail });
  }

  if (present.has("aot/sky.html")) {
    const aot = await readFile(join(site, "aot/sky.html"), "utf8");
    if (!/<script\b/i.test(aot)) fail("aot/sky.html does not contain its compiled script.");
    if (/<(?:script|link|img|iframe)\b[^>]*(?:src|href)\s*=\s*["'](?:https?:)?\/\//i.test(aot)) {
      fail("aot/sky.html loads a remote subresource.");
    }
  }
  return problems;
}

async function checkData({ base, site, data, fail }) {
  if (data.schema !== 1) fail("Showcase data schema must be 1.");
  const version = JSON.parse(await readFile(join(base, "package.json"), "utf8")).version;
  if (data.version !== version) fail(`Showcase version ${data.version} does not match package.json ${version}.`);
  const { comparison, regression, aot } = data.evidence ?? {};
  if (!comparison || !regression || !aot) {
    fail("Showcase evidence is missing comparison, regression or aot.");
    return;
  }
  if (typeof comparison.command !== "string" || !comparison.command.includes("@gate") ||
      !comparison.command.includes("diff") || comparison.exitCode !== 1 ||
      !comparison.report || typeof comparison.report !== "object") {
    fail("Comparison evidence does not record the real @gate diff command, exit code 1 and report.");
  }
  if (!regression.trace || typeof regression.trace !== "object" ||
      typeof regression.traceUrl !== "string" || typeof regression.replayUrl !== "string") {
    fail("Regression evidence is missing the real trace or its replay links.");
  }
  for (const value of [regression.traceUrl, regression.replayUrl, data.routes?.lab, data.routes?.preview, data.routes?.aot]) {
    if (typeof value === "string" && sitePath(site, value) === null) {
      fail(`Published URL does not resolve inside the site: ${value}`);
    }
  }
  if (aot.source !== "sky.riv" || typeof aot.command !== "string" || aot.command.length === 0) {
    fail("AOT evidence must record its reproduce command and sky.riv input.");
  }
  for (const [urlKey, sizeKey] of [["moduleUrl", "moduleBytes"], ["pageUrl", "pageBytes"]]) {
    const value = aot[urlKey];
    if (typeof value !== "string" || sitePath(site, value) === null) {
      fail(`AOT ${urlKey} does not resolve inside the site: ${value}`);
      continue;
    }
    const { size } = await lstat(join(site, sitePath(site, value)));
    if (aot[sizeKey] !== size) fail(`AOT ${sizeKey} is ${aot[sizeKey]}, but the file is ${size} bytes.`);
  }
  let evidenceFile = null;
  try {
    evidenceFile = JSON.parse(await readFile(join(site, "data/evidence.json"), "utf8"));
  } catch (error) {
    fail(`data/evidence.json cannot be parsed: ${error.message}`);
  }
  if (evidenceFile && !isDeepStrictEqual(evidenceFile, data.evidence)) {
    fail("The evidence embedded in index.html differs from data/evidence.json.");
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const problems = await checkSite(process.argv[2] ? resolve(process.argv[2]) : undefined);
  if (problems.length > 0) {
    for (const problem of problems) console.error(`- ${problem}`);
    console.error(`The showcase site check failed with ${problems.length} issue(s).`);
    process.exitCode = 1;
  } else {
    console.log("The showcase site is complete: routes, evidence, relative assets and publishing allowlist verified.");
  }
}
