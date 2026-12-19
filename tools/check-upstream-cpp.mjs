// Run the pinned runtime's own C++ unit tests. Only translation units that
// live in the public repository are linked; upstream sources are never
// modified. This reports the health of the reference at the pinned revision
// and is not part of `npm run verify`.
//
//   node tools/check-upstream-cpp.mjs [--keep]
//
// --keep leaves the build tree in place for a faster next run.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { createHash } from "node:crypto";
import {
  closeSync,
  cpSync,
  existsSync,
  mkdirSync,
  openSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { availableParallelism, platform } from "node:os";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { checkout, revision } from "../test/upstream/snapshot.mjs";

// Upstream's build script bootstraps premake from source when its install
// directory is empty, which fails wherever the default SDK is newer than the
// linker. Release archives are pinned by checksum instead.
const PREMAKE = {
  "v5.0.0-beta7": {
    darwin: [
      "premake-5.0.0-beta7-macosx.tar.gz",
      "f7a6d4978960aefbc0b2c522f211eedf014e6a2783b04a096c3716213c1bff67",
    ],
    linux: [
      "premake-5.0.0-beta7-linux.tar.gz",
      "805114ae7002fe90b643630aa0947476565071bfcefa237d97f95df836e0f2f1",
    ],
  },
};
// The arguments upstream's tests/unit_tests/test.sh passes to build_rive.sh.
const BUILD = [
  "--with_rive_tools",
  "--with_rive_audio=external",
  "--with_rive_scripting",
  "--no_ffp_contract",
];
const TEST_TIMEOUT_MS = 20 * 60 * 1000;

const keep = process.argv.includes("--keep");
const root = fileURLToPath(new URL("../", import.meta.url));
const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const scratch = join(root, "_build", "upstream-cpp");
const tree = join(scratch, "rive-runtime");
const unit = join(tree, "tests", "unit_tests");
const build = join(unit, "out", "debug");
const reports = join(root, "_build", "reports");
const expectations = JSON.parse(
  readFileSync(here("../test/upstream/cpp-test-expectations.json"), "utf8"),
);
assert.equal(
  expectations.revision,
  revision,
  "Expectations and fixtures must use the same revision",
);

// On macOS the default CLT SDK can be newer than the selected Xcode linker.
const env = { ...process.env };
if (platform() === "darwin" && !env.SDKROOT) {
  env.SDKROOT = execFileSync("xcrun", ["--sdk", "macosx", "--show-sdk-path"], {
    encoding: "utf8",
  }).trim();
}
mkdirSync(reports, { recursive: true });
const buildLog = join(reports, "cpp-tests-build.log");
const testReport = join(reports, "cpp-tests.xml");
rmSync(buildLog, { force: true });

function step(title, command, args, cwd) {
  const started = Date.now();
  process.stdout.write(`${title} ... `);
  const out = openSync(buildLog, "a");
  try {
    execFileSync(command, args, { cwd, env, stdio: ["ignore", out, out] });
    console.log(`ok (${((Date.now() - started) / 1000).toFixed(0)}s)`);
  } catch (error) {
    console.log(`failed, see ${relative(root, buildLog)}`);
    throw error;
  } finally {
    closeSync(out);
  }
}

function installPremake() {
  const tag =
    /RIVE_PREMAKE_TAG="\$\{RIVE_PREMAKE_TAG:-([^}]+)\}"/.exec(
      readFileSync(join(tree, "build", "build_rive.sh"), "utf8"),
    )?.[1];
  const target = join(
    tree,
    "build",
    "dependencies",
    "premake-core",
    "bin",
    `${tag}_release`,
    "premake5",
  );
  mkdirSync(join(target, ".."), { recursive: true });
  if (env.PREMAKE5) return cpSync(resolve(env.PREMAKE5), target);
  const release = PREMAKE[tag]?.[platform()];
  assert.ok(
    release,
    `No pinned premake archive for ${tag} on ${platform()}; set PREMAKE5 to a premake binary`,
  );
  const cache = join(root, "_build", "tools", `premake-${tag}`, platform());
  const archive = join(cache, release[0]);
  if (!existsSync(archive)) {
    process.stdout.write("Downloading premake ... ");
    mkdirSync(cache, { recursive: true });
    const data = execFileSync(
      "curl",
      [
        "-fsSL",
        `https://github.com/premake/premake-core/releases/download/${tag}/${release[0]}`,
      ],
      { maxBuffer: 64 << 20 },
    );
    assert.equal(
      createHash("sha256").update(data).digest("hex"),
      release[1],
      "premake archive checksum mismatch",
    );
    writeFileSync(archive, data);
    console.log("ok");
  }
  execFileSync("tar", ["-xzf", archive, "-C", cache]);
  return cpSync(join(cache, "premake5"), target);
}

// An earlier build of another revision is not an incremental base.
function prepareTree() {
  const ready = join(scratch, ".ready");
  if (existsSync(ready) && readFileSync(ready, "utf8").trim() === revision) {
    return false;
  }
  rmSync(scratch, { recursive: true, force: true });
  mkdirSync(scratch, { recursive: true });
  step(
    "Checking out the pinned revision",
    "git",
    ["clone", "--quiet", "--no-checkout", checkout, tree],
    root,
  );
  execFileSync(
    "git",
    ["-c", "advice.detachedHead=false", "checkout", "--quiet", "--detach", revision],
    { cwd: tree, env, stdio: "ignore" },
  );
  writeFileSync(ready, revision + "\n");
  return true;
}

// The skip list is only justified while the source still needs the private
// header. A skip that no longer applies would silently drop real tests.
function checkSkips(makefile) {
  for (const { object, source, includes } of expectations.skipped) {
    assert.ok(
      makefile.includes(`$(OBJDIR)/${object}:`),
      `${object} is no longer a unit of unit_tests; update the expectations`,
    );
    if (!source) continue;
    const text = readFileSync(join(unit, source), "utf8");
    assert.ok(
      text.includes(`#include "${includes}"`),
      `${source} no longer includes ${includes}; update the expectations`,
    );
  }
}

function runTests(binary) {
  const out = openSync(testReport, "w");
  const child = spawn(binary, ["--reporter", "xml"], {
    cwd: unit,
    env: { ...env, MallocNanoZone: "0" },
    stdio: ["ignore", out, out],
  });
  const watchdog = setTimeout(() => child.kill("SIGABRT"), TEST_TIMEOUT_MS);
  return new Promise((done, reject) => {
    child.on("error", reject);
    child.on("close", (code, signal) => {
      clearTimeout(watchdog);
      closeSync(out);
      done({ code, signal });
    });
  });
}

// Read the Catch2 XML report. The console reporter only names the cases that
// printed something, the XML one lists every case with its source location.
// Tests write plain text to stdout, so this scans tags instead of parsing XML.
function parseTests(report) {
  const decode = (value) =>
    value
      .replaceAll("&lt;", "<")
      .replaceAll("&gt;", ">")
      .replaceAll("&quot;", '"')
      .replaceAll("&apos;", "'")
      .replaceAll("&amp;", "&");
  const attribute = (text, name) =>
    decode(new RegExp(` ${name}="([^"]*)"`).exec(text)?.[1] ?? "");
  const cases = [];
  for (const [, opening, body] of report.matchAll(
    /<TestCase\b([^>]*)>([\s\S]*?)<\/TestCase>/g,
  )) {
    cases.push({
      name: attribute(opening, "name"),
      file: attribute(opening, "filename"),
      line: Number(attribute(opening, "line")),
      failures: /<OverallResult success="false"\/>/.test(body) ? 1 : 0,
    });
  }
  const count = (element, field) => {
    const all = [...report.matchAll(new RegExp(`<${element}\\b[^>]*>`, "g"))];
    return Number(new RegExp(` ${field}="(\\d+)"`).exec(all.at(-1)?.[0] ?? "")?.[1]);
  };
  const summary = {
    cases: count("OverallResultsCases", "successes") + count("OverallResultsCases", "failures"),
    failed: count("OverallResultsCases", "failures"),
    assertions:
      count("OverallResults", "successes") + count("OverallResults", "failures"),
  };
  assert.ok(
    Number.isFinite(summary.cases) &&
      summary.cases === cases.length &&
      summary.failed === cases.filter((c) => c.failures).length,
    "Could not read every test case from the Catch2 report",
  );
  return { cases, summary };
}

// Upstream test files this repository names as the source of an expectation.
function citedTestFiles() {
  const tracked = execFileSync("git", ["ls-files"], {
    cwd: root,
    encoding: "utf8",
    maxBuffer: 16 << 20,
  }).split("\n");
  const names = new Set();
  for (const path of tracked) {
    if (
      !/\.(mjs|mbt|md|json|cpp|hpp|mk|yml)$/.test(path) ||
      path.startsWith("docs/plans/")
    ) {
      continue;
    }
    for (const match of readFileSync(join(root, path), "utf8").matchAll(
      /\b([a-z0-9_]+_test\.cpp)\b/g,
    )) {
      names.add(match[1]);
    }
  }
  return names;
}

async function main() {
  const started = Date.now();
  if (prepareTree()) installPremake();
  step("Generating the upstream makefiles", "../../build/build_rive.sh", [
    "nobuild",
    "debug",
    ...BUILD,
  ], unit);
  const makefile = readFileSync(join(build, "unit_tests.make"), "utf8");
  checkSkips(makefile);
  const libraries = [...makefile.matchAll(/^LDDEPS \+= (.+)$/gm)]
    .flatMap((match) => match[1].trim().split(/\s+/))
    .map((lib) => /^lib(.+)\.a$/.exec(lib)?.[1]);
  step("Building the upstream libraries", "../../build/build_rive.sh", [
    "debug",
    ...BUILD,
    "--",
    ...libraries,
  ], unit);
  step("Building the unit tests from public sources", "make", [
    "-C",
    build,
    "-f",
    "unit_tests.make",
    "-f",
    here("../test/upstream/subset.mk"),
    `-j${availableParallelism()}`,
    "subset",
  ], unit);

  process.stdout.write("Running the unit tests ... ");
  let status;
  try {
    status = await runTests(join(build, "unit_tests_subset"));
  } finally {
    // The binary and the fixtures it reads live in the scratch tree.
    if (!keep) rmSync(scratch, { recursive: true, force: true });
  }
  const { cases, summary } = parseTests(readFileSync(testReport, "utf8"));
  const failed = cases.filter((c) => c.failures);
  assert.equal(status.signal, null, "The unit tests were terminated by a signal");

  const allowed = new Set(
    expectations.allowedFailures
      .filter((f) => f.platform === platform())
      .map((f) => f.name),
  );
  const unexpected = failed.filter((c) => !allowed.has(c.name));
  const allowedFailures = failed.filter((c) => allowed.has(c.name));
  const noLongerFailing = [...allowed].filter(
    (name) => cases.some((c) => c.name === name) && !failed.some((c) => c.name === name),
  );
  const cited = citedTestFiles();
  const inCited = cases.filter((c) => cited.has(c.file.split("/").pop()));
  const skippedCases = expectations.skipped.reduce((n, s) => n + s.cases, 0);

  const report = {
    revision,
    platform: platform(),
    cases: summary.cases,
    failed: failed.map(({ name, file, line }) => ({ name, file, line })),
    allowedFailures: allowedFailures.map((c) => c.name),
    assertions: summary.assertions,
    skippedCases,
    cited: {
      files: cited.size,
      cases: inCited.length,
      failed: inCited.filter((c) => c.failures).map((c) => c.name),
    },
    seconds: Math.round((Date.now() - started) / 1000),
  };
  writeFileSync(join(reports, "cpp-tests.json"), JSON.stringify(report, null, 2) + "\n");

  console.log(`done (${((Date.now() - started) / 1000).toFixed(0)}s in total)`);
  console.log(
    `Rive ${revision.slice(0, 8)} unit tests: ${summary.cases} cases, ${summary.cases - failed.length} passed, ${failed.length} failed; ${summary.assertions} assertions.`,
  );
  console.log(
    `Skipped ${expectations.skipped.length} translation units (${skippedCases} cases) that need private repositories.`,
  );
  console.log(
    `Allowed failures seen: ${allowedFailures.length}. In the ${cited.size} upstream test files this repository cites: ${inCited.length} cases, ${report.cited.failed.length} failed.`,
  );
  for (const c of unexpected) console.log(`  unexpected: ${c.file}:${c.line}  ${c.name}`);
  for (const name of noLongerFailing) {
    console.log(`  now passing: ${name} (remove it from the allowed failures)`);
  }
  console.log(`Report: ${relative(root, join(reports, "cpp-tests.json"))}  Full output: ${relative(root, testReport)}`);
  if (unexpected.length) {
    console.log("Unit tests failed that are not in the expectations.");
    process.exitCode = 1;
  }
}

await main();
