import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { pixelDifference } from "../tools/pixels.mjs";

const cli = fileURLToPath(new URL("../tools/lab.mjs", import.meta.url));

function directory(t) {
  const dir = mkdtempSync(join(tmpdir(), "rive-lab-sensitivity-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function invoke(args, input, cwd) {
  return spawnSync(process.execPath, [cli, ...args], { encoding: "utf8", input, cwd });
}

function json(args, status = 0) {
  const result = invoke(args);
  assert.equal(result.status, status, result.stderr || result.stdout);
  return JSON.parse(result.stdout);
}

function failure(args) {
  const result = invoke(args);
  assert.equal(result.status, 2, args.join(" ") + "\n" + (result.stderr || result.stdout));
  assert.match(result.stderr, /"error":/, args.join(" "));
  return result.stderr;
}

function boardBytes(color, semantic) {
  const board = new Board("Pixel", 160, 100);
  const rect = board.rect(0, 48, 40, 32, 20, 0, color, semantic ? { 4: semantic } : {});
  if (semantic) board.add(668, { 5: rect.id, 982: 12, 983: semantic, 987: 34 });
  return board.bytes();
}

function boardFile(dir, name, color, semantic) {
  const path = join(dir, name);
  writeFileSync(path, boardBytes(color, semantic));
  return path;
}

function twoConditionBoard() {
  const board = new Board("Thresholds", 160, 100);
  const dot = board.rect(0, 48, 40, 32, 20, 0, "FF0000");
  board.clip("Idle", 60, [[dot.id, 13, [[0, 48]]]], 0);
  board.clip("On", 60, [[dot.id, 13, [[0, 48]]]], 0);
  board.add(53, { 55: "SM" });
  board.add(56, { 138: "value", 140: 0 });
  board.add(57, { 138: "L1" });
  board.add(61, { 149: 0 });
  board.add(65, { 151: 1 });
  board.add(70, { 155: 0, 156: 3, 157: 0.25 });
  board.add(70, { 155: 0, 156: 3, 157: 0.75 });
  board.add(61, { 149: 1 });
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
  return board.bytes();
}

test("help documents mutate outcomes and pixel localization without extra switches", () => {
  const all = json(["--help"]);
  const mutate = all.mutate;
  for (const flag of ["--discover", "--depth", "--budget", "--limit", "--pixels", "--save"]) {
    assert.ok(mutate.options[flag], flag);
  }
  for (const flag of ["--number", "--wait", "--grid", "--bounds", "--goal", "--against", "--clip"]) {
    assert.equal(mutate.options[flag], undefined, flag);
  }
  assert.ok(all.common["--clip"]);
  assert.match(all.note, /--clip/);
  for (const command of ["diff", "reach", "coverage", "tui", "inspect", "replay", "session", "compare", "explore", "sweep"]) {
    assert.equal(all[command].options["--clip"], undefined, command);
  }
  assert.equal(mutate.outcomes.detected, 0);
  assert.equal(mutate.outcomes.missed, 1);
  assert.equal(mutate.outcomes.inconclusive, 2);
  assert.equal(mutate.outcomes["no-sites"], 2);
  assert.match(all.diff.options["--pixels"], /bounds|rectangle/i);
  assert.match(all.exit["1"], /missed/);
  assert.match(all.exit["2"], /no-sites/);
  const help = json(["mutate", "--help"]);
  assert.equal(help.common["--clip"], undefined);
  assert.match(help.note, /--clip/);
  assert.match(help.usage, /\[trace\.json \.\.\.\]/);
  assert.doesNotMatch(help.usage, /second\.riv if diff/);
  assert.ok(help.mutate.options["--discover"]);
  assert.equal(help.mutate.outcomes.missed, 1);
  assert.equal(help.diff, undefined);
  const diffHelp = json(["diff", "--help"]);
  assert.ok(diffHelp.common["--clip"]);
  assert.equal(diffHelp.diff.options["--clip"], undefined);
});

test("shared RGBA difference respects sliced views and alpha-only changes", () => {
  const leftBacking = new Uint8Array(4 + 16 + 4).fill(9);
  const left = leftBacking.subarray(4, 20);
  left.set([10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 1, 2, 3, 4]);
  const rightBacking = new Uint8Array(8 + 16);
  const right = rightBacking.subarray(8, 24);
  right.set([10, 20, 30, 40, 50, 60, 70, 95, 90, 100, 120, 160, 1, 2, 3, 4]);
  assert.deepEqual(pixelDifference(left, right, 2, 2), {
    changedPixels: 2, maxChannelDelta: 40, bounds: { x: 0, y: 0, width: 2, height: 2 },
  });
  const same = new Uint8Array(left);
  assert.deepEqual(pixelDifference(left, same, 2, 2), {
    changedPixels: 0, maxChannelDelta: 0, bounds: null,
  });
  const alpha = new Uint8Array(left);
  alpha[3] = 41;
  assert.deepEqual(pixelDifference(left, alpha, 2, 2), {
    changedPixels: 1, maxChannelDelta: 1, bounds: { x: 0, y: 0, width: 1, height: 1 },
  });
  assert.throws(() => pixelDifference(left, right, 1, 1), /dimensions/);
});

test("diff --pixels localizes a known color change and leaves non-pixel cases unchanged", t => {
  const dir = directory(t);
  const red = boardFile(dir, "red.riv", "FF0000");
  const blue = boardFile(dir, "blue.riv", "0000FF");
  const redCopy = boardFile(dir, "red-copy.riv", "FF0000");

  for (const runtime of ["moonbit", "official", "aot"]) {
    const result = invoke(["diff", red, blue, "--pixels", "--depth", "0", "--runtime", runtime]);
    assert.equal(result.status, 1, runtime + ": " + (result.stderr || result.stdout));
    const report = JSON.parse(result.stdout);
    assert.equal(report.status, "different");
    assert.equal(report.first.field, "frame");
    assert.match(report.first.left, /^[0-9a-f]{64}$/);
    assert.notEqual(report.first.left, report.first.right);
    assert.deepEqual(report.pixels, {
      width: 160, height: 100, changedPixels: 640, maxChannelDelta: 255,
      bounds: { x: 32, y: 30, width: 32, height: 20 },
    });
    assert.equal(report.reduced.first.field, "frame");
    assert.equal(report.reduced.first.left, report.first.left);
    assert.equal(report.reduced.first.right, report.first.right);
  }

  const witness = join(dir, "left.json");
  const peer = join(dir, "right.json");
  const savedResult = invoke([
    "diff", red, blue, "--pixels", "--depth", "0", "--save", witness, "--save-peer", peer,
  ]);
  assert.equal(savedResult.status, 1, savedResult.stderr || savedResult.stdout);
  const savedReport = JSON.parse(savedResult.stdout);
  assert.equal(savedReport.pixels.changedPixels, 640);
  const leftTrace = JSON.parse(readFileSync(witness, "utf8"));
  const rightTrace = JSON.parse(readFileSync(peer, "utf8"));
  assert.deepEqual(leftTrace.steps, savedReport.reduced.trace.steps);
  assert.equal(rightTrace.sha256, savedReport.candidateSha256);
  assert.equal(leftTrace.sha256, savedReport.sha256);

  const same = json(["diff", red, redCopy, "--pixels", "--depth", "0"], 0);
  assert.equal(same.status, "no-difference");
  assert.equal(Object.hasOwn(same, "first"), false);
  assert.equal(Object.hasOwn(same, "pixels"), false);

  const plain = json(["diff", red, blue, "--depth", "0"], 0);
  assert.equal(plain.status, "no-difference");
  assert.equal(Object.hasOwn(plain, "first"), false);
  assert.equal(Object.hasOwn(plain, "pixels"), false);

  const labeled = boardFile(dir, "alpha.riv", "FF0000", "Alpha");
  const relabeled = boardFile(dir, "beta.riv", "FF0000", "Beta");
  const semantic = json(["diff", labeled, relabeled, "--pixels", "--depth", "0"], 1);
  assert.equal(semantic.status, "different");
  assert.notEqual(semantic.first.field, "frame");
  assert.equal(Object.hasOwn(semantic, "pixels"), false);
});

test("mutate rejects malformed requests before reading assets or traces", t => {
  const dir = directory(t);
  const missing = Array.from({ length: 9 }, (_, index) => join(dir, "missing-" + index + ".json"));
  assert.match(failure(["mutate", "@gate", ...missing]), /8/);
  assert.match(failure(["mutate", "@gate", "--save", join(dir, "w.json")]), /--discover/);
  for (const flag of [
    ["--limit", "0"], ["--limit", "33"], ["--depth", "9"], ["--budget", "0"], ["--budget", "513"],
  ]) {
    assert.match(failure(["mutate", "@gate", ...flag]), /limit|depth|budget/);
  }
  for (const flag of [
    ["--number", "0:1"], ["--wait", "10"], ["--grid", "1"], ["--bounds", "1"],
    ["--goal", '{"kind":"event","name":"Success"}'], ["--against", "official"], ["--clip", "0"],
  ]) {
    failure(["mutate", "@gate", ...flag]);
  }
  const malformed = join(dir, "malformed.json");
  writeFileSync(malformed, JSON.stringify({ version: 1, steps: [{ op: "advance", seconds: -1 }] }));
  failure(["mutate", "@gate", malformed]);
  const broken = join(dir, "broken.json");
  writeFileSync(broken, "{");
  failure(["mutate", "@gate", broken]);
  const foreign = join(dir, "foreign.json");
  writeFileSync(foreign, JSON.stringify({ version: 1, sha256: "0".repeat(64), steps: [] }));
  assert.match(failure(["mutate", "@gate", foreign]), /SHA-256/);
  const a = join(dir, "a.json");
  const b = join(dir, "b.json");
  writeFileSync(a, JSON.stringify({ version: 1, board: 0, machine: 0, clip: -1, steps: [] }));
  writeFileSync(b, JSON.stringify({ version: 1, board: 1, machine: 0, clip: -1, steps: [] }));
  assert.match(failure(["mutate", "@gate", a, b]), /board, machine and clip/);
});

test("mutate reports no-sites, missed, detected, limited and inconclusive outcomes", t => {
  const dir = directory(t);
  const gate = gateBytes(0.75);
  const gateFile = join(dir, "gate.riv");
  writeFileSync(gateFile, gate);
  const digest = createHash("sha256").update(gate).digest("hex");

  const noSitesResult = invoke(["mutate", "@gate", "--machine=-1"]);
  assert.equal(noSitesResult.status, 2, noSitesResult.stderr || noSitesResult.stdout);
  const noSites = JSON.parse(noSitesResult.stdout);
  assert.equal(noSites.status, "no-sites");
  assert.deepEqual(noSites.sites, []);

  const missedResult = invoke(["mutate", gateFile]);
  assert.equal(missedResult.status, 1, missedResult.stderr || missedResult.stdout);
  const missed = JSON.parse(missedResult.stdout);
  assert.equal(missed.status, "missed");
  assert.ok(missed.sites.length > 0);
  for (const site of missed.sites) {
    assert.equal(site.status, "missed");
    assert.ok(site.object !== undefined && site.input !== undefined);
    assert.ok(Object.hasOwn(site, "from") && Object.hasOwn(site, "to"));
  }
  assert.deepEqual(readFileSync(gateFile), Buffer.from(gate));

  const traceFile = join(dir, "detect.json");
  const traceText = JSON.stringify({ version: 1, steps: [
    { op: "input", index: 0, value: 0.75 },
    { op: "input", index: 1, value: 1 },
    { op: "advance", seconds: 0 },
  ] }) + "\n";
  writeFileSync(traceFile, traceText);
  const detectedResult = invoke(["mutate", gateFile, traceFile, "--pixels"]);
  assert.equal(detectedResult.status, 0, detectedResult.stderr || detectedResult.stdout);
  const detected = JSON.parse(detectedResult.stdout);
  assert.equal(detected.status, "detected");
  assert.ok(detected.sites.length > 0);
  assert.ok(detected.sites.every(site => site.status === "detected"));
  assert.equal(detected.sha256, digest);
  assert.equal(readFileSync(traceFile, "utf8"), traceText);
  assert.deepEqual(readFileSync(gateFile), Buffer.from(gate));

  const multiFile = join(dir, "multi.riv");
  writeFileSync(multiFile, twoConditionBoard());
  const limited = json(["mutate", multiFile, "--limit", "1"], 2);
  assert.equal(limited.status, "inconclusive");
  assert.equal(limited.counts.untested, 1);

  const badTrace = join(dir, "bad-action.json");
  writeFileSync(badTrace, JSON.stringify({
    version: 1, steps: [{ op: "act", target: { label: "Missing" } }],
  }));
  const inconclusiveResult = invoke(["mutate", gateFile, badTrace]);
  assert.equal(inconclusiveResult.status, 2, inconclusiveResult.stderr || inconclusiveResult.stdout);
  const inconclusive = JSON.parse(inconclusiveResult.stdout);
  assert.equal(inconclusive.status, "inconclusive");
  assert.ok(Array.isArray(inconclusive.failures));
  assert.ok(inconclusive.failures.length > 0);
});

test("mutate discovery saves only a new source-bound witness and keeps missed status", t => {
  const dir = directory(t);
  const gate = gateBytes(0.75);
  const gateFile = join(dir, "gate.riv");
  writeFileSync(gateFile, gate);
  const digest = createHash("sha256").update(gate).digest("hex");
  const inputFile = join(dir, "input.json");
  const inputText = JSON.stringify({ version: 1, steps: [] }) + "\n";
  writeFileSync(inputFile, inputText);
  const witness = join(dir, "witness.json");

  const discoveredResult = invoke([
    "mutate", gateFile, inputFile, "--discover", "--depth", "2", "--budget", "64", "--save", witness,
  ]);
  assert.equal(discoveredResult.status, 1, discoveredResult.stderr || discoveredResult.stdout);
  const discovered = JSON.parse(discoveredResult.stdout);
  assert.equal(discovered.status, "missed");
  assert.equal(discovered.saved, witness);
  assert.ok(existsSync(witness));
  const saved = JSON.parse(readFileSync(witness, "utf8"));
  assert.equal(saved.version, 1);
  assert.equal(saved.sha256, digest);
  assert.ok(saved.steps.length > 0);
  assert.equal(readFileSync(inputFile, "utf8"), inputText);
  assert.deepEqual(readFileSync(gateFile), Buffer.from(gate));
  assert.equal(discovered.witness.sha256, digest);

  const existing = join(dir, "existing.json");
  writeFileSync(existing, "keep\n");
  const conflictResult = invoke([
    "mutate", gateFile, inputFile, "--discover", "--depth", "2", "--budget", "64", "--save", existing,
  ]);
  assert.equal(conflictResult.status, 2, conflictResult.stderr || conflictResult.stdout);
  assert.match(conflictResult.stderr, /EEXIST|"error"/);
  assert.equal(readFileSync(existing, "utf8"), "keep\n");

  const noWitness = join(dir, "no-witness.json");
  const noSites = invoke(["mutate", "@gate", "--machine=-1", "--discover", "--save", noWitness]);
  assert.equal(noSites.status, 2, noSites.stderr || noSites.stdout);
  assert.equal(existsSync(noWitness), false);
});
