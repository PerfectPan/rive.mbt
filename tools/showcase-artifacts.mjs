// Build-time evidence for the public showcase. Every number written here is
// read from a project-owned input or measured from a generated file.
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, readFile, stat, writeFile } from "node:fs/promises";
import { isAbsolute, join, relative, resolve, sep } from "node:path";

const COMPARE_ARGS = ["diff", "@gate", "@gate-next", "--runtime", "official"];
const COMPARE_COMMAND = "node tools/lab.mjs diff @gate @gate-next --runtime official";
const AOT_COMMAND = "npm run lab";
const COMPARE_TIMEOUT_MS = 60_000;
const MODE_LABELS = new Map([
  ["Dawn", { zh: "晨", en: "Dawn" }],
  ["Day", { zh: "昼", en: "Day" }],
  ["Night", { zh: "夜", en: "Night" }],
]);

function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

function absolutePath(label, value) {
  if (typeof value !== "string" || value.length === 0 || !isAbsolute(value)) {
    throw new TypeError(`${label} must be an absolute path string`);
  }
  return resolve(value);
}

function protectBuildOutputs(root, outDir) {
  const inside = relative(root, outDir).split(sep).join("/");
  if (inside === "app" || inside.startsWith("app/")) {
    throw Error("Refusing to write showcase artifacts inside app/");
  }
  if (inside === "_build/lab" || inside.startsWith("_build/lab/")) {
    throw Error("Refusing to write showcase artifacts inside _build/lab");
  }
}

async function requiredBytes(file, label) {
  try {
    const bytes = await readFile(file);
    if (!bytes.length) throw Error("file is empty");
    return bytes;
  } catch (error) {
    if (error?.code === "ENOENT") throw Error(`Missing showcase input: ${label} (${file})`);
    throw Error(`Could not read showcase input ${label} (${file}): ${error.message}`);
  }
}

async function requiredText(file, label) {
  return (await requiredBytes(file, label)).toString("utf8");
}

async function readPackageVersion(root) {
  const text = await requiredText(join(root, "package.json"), "package.json");
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch (error) {
    throw Error(`package.json is not valid JSON: ${error.message}`);
  }
  if (!parsed || typeof parsed.version !== "string" || parsed.version.length === 0) {
    throw Error("package.json has no version");
  }
  return parsed.version;
}

function runComparison(root) {
  const result = spawnSync(process.execPath, [join(root, "tools", "lab.mjs"), ...COMPARE_ARGS], {
    cwd: root,
    env: { ...process.env, NO_COLOR: "1" },
    encoding: "utf8",
    timeout: COMPARE_TIMEOUT_MS,
    maxBuffer: 4 * 1024 * 1024,
    stdio: ["ignore", "pipe", "pipe"],
  });
  if (result.error) {
    if (result.error.code === "ETIMEDOUT") {
      throw Error(`The @gate comparison exceeded ${COMPARE_TIMEOUT_MS / 1000} s`);
    }
    if (result.error.code === "ENOBUFS") {
      throw Error("The @gate comparison output exceeded 4 MiB");
    }
    throw Error(`Could not run the @gate comparison: ${result.error.message}`);
  }
  if (result.signal) {
    throw Error(`The @gate comparison stopped with signal ${result.signal}`);
  }
  return { exitCode: result.status, stdout: result.stdout ?? "", stderr: result.stderr ?? "" };
}

function failureReason(stderr) {
  const lines = String(stderr ?? "").split("\n").map((line) => line.trim()).filter(Boolean);
  for (let i = lines.length - 1; i >= 0; i--) {
    try {
      const parsed = JSON.parse(lines[i]);
      if (typeof parsed?.error === "string" && parsed.error) return parsed.error;
    } catch {
      // Not a JSON error line.
    }
  }
  return lines.length ? lines[lines.length - 1].slice(0, 300) : "no diagnostic";
}

async function readComparison(root) {
  await requiredBytes(join(root, "tools", "lab.mjs"), "Lab CLI");
  const result = runComparison(root);
  if (result.exitCode !== 1) {
    const reason = failureReason(result.stderr);
    if (result.exitCode === 0) {
      throw Error(
        "The @gate comparison reported no difference; the showcase requires its real differing case.",
      );
    }
    throw Error(
      `The @gate comparison did not reproduce its difference (exit ${result.exitCode}): ${reason}`,
    );
  }
  let report;
  try {
    report = JSON.parse(result.stdout.trim());
  } catch (error) {
    throw Error(`The @gate comparison did not print a JSON report: ${error.message}`);
  }
  if (!report || typeof report !== "object" || Array.isArray(report)) {
    throw Error("The @gate comparison printed an unexpected report");
  }
  if (report.status !== "different") {
    throw Error(`The @gate comparison reported status ${JSON.stringify(report.status)} instead of different`);
  }
  if (!report.reduced?.trace || !Array.isArray(report.reduced.trace.steps)) {
    throw Error("The @gate comparison report has no reduced witness trace");
  }
  return {
    command: COMPARE_COMMAND,
    exitCode: result.exitCode,
    report,
  };
}

async function readRegression(root) {
  const pulsePath = join(root, "_build", "lab", "pulse.json");
  const text = await requiredText(pulsePath, "_build/lab/pulse.json");
  let trace;
  try {
    trace = JSON.parse(text);
  } catch (error) {
    throw Error(`_build/lab/pulse.json is not valid JSON: ${error.message}`);
  }
  if (!trace || trace.version !== 1 || !Array.isArray(trace.steps) || trace.steps.length === 0) {
    throw Error("_build/lab/pulse.json is not a recorded Lab trace");
  }
  if (!Array.isArray(trace.watch) ||
      !trace.watch.some((item) => item?.path === "lastPressed" && item?.kind === "string")) {
    throw Error("_build/lab/pulse.json does not watch the recorded lastPressed string");
  }
  if (typeof trace.sha256 !== "string" || !/^[0-9a-f]{64}$/.test(trace.sha256)) {
    throw Error("_build/lab/pulse.json has no asset digest");
  }
  const pulseRivPath = join(root, "_build", "lab", "pulse.riv");
  try {
    const bytes = await readFile(pulseRivPath);
    if (sha256(bytes) !== trace.sha256) {
      throw Error("_build/lab/pulse.json is stale: its digest does not match _build/lab/pulse.riv");
    }
  } catch (error) {
    if (error?.code !== "ENOENT") throw error;
  }
  return {
    traceUrl: "./lab/pulse.json",
    replayUrl: "./lab/pulse-replay.html",
    trace,
  };
}

async function readSampleMetadata(root) {
  const bytes = await requiredBytes(join(root, "_build", "lab", "sky.riv"), "_build/lab/sky.riv");
  const { Movie } = await import("../packages/host/runtime.mjs");
  const movie = new Movie(new Uint8Array(bytes));
  try {
    const boardInfo = movie.info.boards?.[0];
    if (!boardInfo) throw Error("_build/lab/sky.riv has no artboard 0");
    if (!boardInfo.machines?.[0]) throw Error("_build/lab/sky.riv has no state machine 0");
    movie.select(0, -1, 0);
    const prop = movie.vmGet("mode");
    if (!prop || prop.kind !== "enum" || typeof prop.enum_value !== "string" ||
        prop.enum_value.length === 0) {
      throw Error("_build/lab/sky.riv has no enum property named mode");
    }
    const initialMode = prop.enum_value;
    const tabs = movie.semanticNodes().filter((node) =>
      node &&
      node.role === 12 &&
      typeof node.label === "string" &&
      Array.isArray(node.actions) &&
      node.actions.includes("tap")
    );
    const labels = tabs.map((node) => node.label);
    if (labels.join(",") !== "Dawn,Day,Night") {
      throw Error(
        `_build/lab/sky.riv exposes unexpected semantic modes: ${labels.join(", ") || "(none)"}`,
      );
    }
    if (!labels.includes(initialMode)) {
      throw Error(`_build/lab/sky.riv starts in unknown mode ${initialMode}`);
    }
    return {
      id: "sky",
      name: { zh: "山湖天色", en: boardInfo.name || "Alpine Lake" },
      bytesBase64: bytes.toString("base64"),
      sha256: sha256(bytes),
      board: 0,
      machine: 0,
      watch: { path: "mode", kind: "enum" },
      initialMode,
      modes: tabs.map((node) => ({
        value: node.label,
        label: MODE_LABELS.get(node.label) ?? { zh: node.label, en: node.label },
        semantic: { label: node.label },
        role: node.role,
      })),
    };
  } finally {
    movie.dispose();
  }
}

function findLocalPath(value, root, outDir) {
  const text = JSON.stringify(value);
  for (const local of [root, outDir]) {
    if (typeof local === "string" && local.length > 1 && text.includes(local)) return local;
  }
  const absolute = text.match(
    /(?:^|["\s(\[=])(?:\/(?:Users|home|private|tmp|var|mnt|opt|workspace|workspaces)\/|[A-Za-z]:\\)/,
  );
  return absolute ? absolute[0].trim().replace(/^["\s(\[=]/, "") : null;
}

function assertPortable(evidence, root, outDir) {
  const found = findLocalPath(evidence, root, outDir);
  if (found) {
    throw Error("Showcase evidence contains a local filesystem path; refusing to publish it");
  }
}

export async function buildShowcaseArtifacts({ root, outDir } = {}) {
  const absoluteRoot = absolutePath("root", root);
  const absoluteOut = absolutePath("outDir", outDir);
  protectBuildOutputs(absoluteRoot, absoluteOut);

  const version = await readPackageVersion(absoluteRoot);
  const sample = await readSampleMetadata(absoluteRoot);
  const radio = await requiredBytes(
    join(absoluteRoot, "examples", "radio.riv"),
    "examples/radio.riv",
  );
  const comparison = await readComparison(absoluteRoot);
  const regression = await readRegression(absoluteRoot);

  const aotModule = await requiredBytes(
    join(absoluteRoot, "_build", "lab", "sky.mjs"),
    "_build/lab/sky.mjs",
  );
  const aotPage = await requiredBytes(
    join(absoluteRoot, "_build", "lab", "sky.html"),
    "_build/lab/sky.html",
  );

  const aotDir = join(absoluteOut, "aot");
  const dataDir = join(absoluteOut, "data");
  await mkdir(aotDir, { recursive: true });
  await mkdir(dataDir, { recursive: true });
  const modulePath = join(aotDir, "sky.mjs");
  const pagePath = join(aotDir, "sky.html");
  await writeFile(modulePath, aotModule);
  await writeFile(pagePath, aotPage);
  const moduleBytes = (await stat(modulePath)).size;
  const pageBytes = (await stat(pagePath)).size;

  const evidence = {
    comparison,
    regression,
    aot: {
      command: AOT_COMMAND,
      source: "sky.riv",
      board: 0,
      machine: 0,
      moduleUrl: "./aot/sky.mjs",
      pageUrl: "./aot/sky.html",
      moduleBytes,
      pageBytes,
    },
  };
  assertPortable(evidence, absoluteRoot, absoluteOut);
  await writeFile(
    join(dataDir, "evidence.json"),
    JSON.stringify(evidence, null, 2) + "\n",
  );

  const routes = {
    lab: "./lab/",
    preview: "./preview/",
    aot: "./aot/sky.html",
    docs: "https://github.com/PerfectPan/rive.mbt/tree/main/docs",
    api: "https://mooncakes.io/docs/PerfectPan/rive",
    github: "https://github.com/PerfectPan/rive.mbt",
    toolkit: `https://github.com/PerfectPan/rive.mbt/releases/download/v${version}/rive.mbt-${version}.zip`,
  };

  return {
    schema: 1,
    version,
    sample,
    evidence,
    routes,
    radioBase64: radio.toString("base64"),
  };
}
