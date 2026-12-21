import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { collectEdgeHints, edgePictureCandidates, MAX_EDGE_CANDIDATES } from "../packages/lab/edges.mjs";
import { load } from "./upstream/snapshot.mjs";

const cli = fileURLToPath(new URL("../tools/lab.mjs", import.meta.url));

function directory(t) {
  const dir = mkdtempSync(join(tmpdir(), "rive-lab-edges-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function invoke(args) {
  return spawnSync(process.execPath, [cli, ...args], { encoding: "utf8" });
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

function clickAsset(dir) {
  const path = join(dir, "click_event.riv");
  writeFileSync(path, load("click_event.riv"));
  return path;
}

function shapeBoard(centerX, centerY, width, height, boardWidth = 500, boardHeight = 300) {
  const board = new Board("Shape", boardWidth, boardHeight);
  board.rect(0, centerX, centerY, width, height, 0, "336699");
  return board;
}

test("--hit-edges is opt-in on search commands and rejects bad input", () => {
  const all = json(["--help"]);
  for (const command of ["diff", "reach", "coverage"]) {
    const text = all[command].options["--hit-edges"];
    assert.ok(text, command);
    assert.match(text, /initial|heuristic|outline|bounded/i);
  }
  for (const command of [
    "compare", "mutate", "explore", "sweep", "inspect", "replay", "session", "tui",
  ]) {
    assert.equal(all[command].options["--hit-edges"], undefined, command);
  }
  failure(["compare", "@gate", "--hit-edges"]);
  failure(["coverage", "@gate", "--hit-edges=yes"]);
  failure(["diff", "@gate", "@gate", "--hit-edges", "--grid", "17"]);
});

test("edge candidates project transformed closed paths and skip unsupported geometry", () => {
  const path = { segments: [[0, 0], [50, 0], [50, 25], [0, 25]], closed: true };
  const picture = {
    draws: [
      {
        masks: [], id: 1, opacity: 1, paint: [],
        transform: { a: 2, b: 0, c: 0, d: 2, x: 20, y: 10 },
        paths: [path],
      },
      {
        masks: [], id: 2, opacity: 1, paint: [],
        transform: { a: 2, b: 0, c: 0, d: 2, x: 20, y: 10 },
        paths: [path],
      },
      {
        masks: [{ paths: [] }], id: 3, opacity: 1,
        transform: { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 },
        paths: [path],
      },
      {
        masks: [], id: 4, opacity: 1, text: { styles: [] },
        transform: { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 },
        paths: [path],
      },
      {
        masks: [], id: 5, opacity: 1,
        transform: { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 },
        paths: [{ segments: [[0, 0], [20, 0]], closed: false }],
      },
      {
        masks: [], id: 6, opacity: 1,
        transform: { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 },
        paths: [{ segments: [[0, 0], [50, 0]], closed: true }],
      },
      {
        masks: [], id: 7, opacity: 1,
        transform: { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 },
        paths: [{ segments: [[0, 0], [100, 0], [100, 50], [0, 50]], closed: true }],
      },
    ],
  };
  const result = edgePictureCandidates(picture, 400, 300);
  assert.equal(result.truncated, false);
  assert.deepEqual(result.limits, []);
  assert.ok(result.skipped.masked >= 1);
  assert.ok(result.skipped.nonGeometric >= 1);
  assert.ok(result.skipped.open >= 1);
  assert.ok(result.skipped.degenerate >= 1);
  assert.ok(result.points.every(point =>
    Number.isFinite(point.x) && Number.isFinite(point.y) &&
    point.x >= 0 && point.x <= 400 && point.y >= 0 && point.y <= 300));
  const keys = result.points.map(point => point.x + "," + point.y);
  assert.equal(new Set(keys).size, keys.length);
  assert.ok(result.points.some(point => point.x === 120.5 && point.y === 22.5));
  assert.ok(!result.points.some(point => point.x === 220.5 && point.y === 22.5));

  const capped = edgePictureCandidates(picture, 400, 300, { maxCandidates: 4 });
  assert.equal(capped.points.length, 4);
  assert.equal(capped.truncated, true);
  assert.ok(capped.limits.includes("candidates"));
});

test("edge hints merge both source assets and follow the selected board", async () => {
  const left = shapeBoard(100, 100, 80, 40);
  const right = shapeBoard(300, 150, 80, 60);
  const trace = { version: 1, board: 0, machine: -1, clip: -1, steps: [] };
  const merged = await collectEdgeHints([
    { bytes: left.bytes(), sha256: "a".repeat(64) },
    { bytes: right.bytes(), sha256: "b".repeat(64) },
  ], trace);
  assert.equal(merged.report.sources.length, 2);
  assert.equal(merged.report.truncated, false);
  assert.equal(merged.report.candidates, merged.points.length);
  const has = (x, y) => merged.points.some(point => point.x === x && point.y === y);
  assert.ok(has(140.5, 90));
  assert.ok(has(340.5, 135));

  const packed = packBoards([left, right]);
  const second = await collectEdgeHints(
    [{ bytes: packed, sha256: "c".repeat(64) }],
    { version: 1, board: 1, machine: -1, clip: -1, steps: [] },
  );
  assert.ok(second.points.some(point => point.x === 340.5 && point.y === 135));
  assert.ok(!second.points.some(point => point.x === 140.5 && point.y === 90));
});

test("hit edges finds the pinned click edge on the default budget and saves SHA-bound witnesses", t => {
  const dir = directory(t);
  const asset = clickAsset(dir);
  const witness = join(dir, "edge.json"), peer = join(dir, "edge-peer.json");
  const result = invoke([
    "diff", asset, asset, "--hit-edges", "--depth", "1",
    "--runtime", "moonbit", "--against", "official",
    "--save", witness, "--save-peer", peer,
  ]);
  assert.equal(result.status, 1, result.stderr || result.stdout);
  const report = JSON.parse(result.stdout);
  assert.equal(report.status, "different");
  assert.equal(report.first.field, "events");
  assert.ok(report.first.left.includes("ev"));
  assert.equal(report.first.right.includes("ev"), false);
  assert.ok(report.attempts <= 64);
  assert.ok(report.attemptsByKind.edge > 0);
  assert.equal(report.edges.attempts, report.attemptsByKind.edge);
  assert.equal(report.edges.truncated, false);
  assert.equal(report.edges.sources.length, 2);
  assert.deepEqual(report.reduced.trace.steps.map(step => step.op), ["pointerDown", "pointerUp"]);
  assert.equal(report.reduced.trace.sha256, report.sha256);
  assert.equal(report.peerTrace.sha256, report.candidateSha256);

  const saved = JSON.parse(readFileSync(witness, "utf8"));
  const savedPeer = JSON.parse(readFileSync(peer, "utf8"));
  assert.equal(saved.version, 1);
  assert.equal(savedPeer.version, 1);
  assert.equal(saved.sha256, report.sha256);
  assert.equal(savedPeer.sha256, report.candidateSha256);
  assert.deepEqual(saved.steps, report.reduced.trace.steps);
  assert.deepEqual(savedPeer.steps, report.reduced.trace.steps);
  for (const step of saved.steps) {
    assert.ok(Number.isFinite(step.x) && Number.isFinite(step.y));
  }

  const leftReplay = json(["replay", asset, witness, "--runtime", "moonbit"]);
  assert.ok(leftReplay.snapshot.events.includes("ev"));
  const rightReplay = json(["replay", asset, peer, "--runtime", "official"]);
  assert.equal(rightReplay.snapshot.events.includes("ev"), false);

  const other = join(dir, "other.riv");
  writeFileSync(other, shapeBoard(100, 100, 80, 40).bytes());
  const mismatch = invoke(["replay", other, witness]);
  assert.equal(mismatch.status, 2, mismatch.stderr || mismatch.stdout);
  assert.match(mismatch.stderr, /SHA-256/);
});

test("hit edges keeps no-flag, same-runtime and depth-zero controls unchanged", t => {
  const dir = directory(t);
  const asset = clickAsset(dir);
  const plain = json([
    "diff", asset, asset, "--depth", "1", "--runtime", "moonbit", "--against", "official",
  ]);
  assert.equal(plain.status, "no-difference");
  assert.equal(plain.attempts, 0);
  assert.equal(Object.hasOwn(plain, "edges"), false);
  assert.equal(Object.hasOwn(plain.attemptsByKind, "edge"), false);

  const sameRuntime = json([
    "diff", asset, asset, "--hit-edges", "--depth", "1",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(sameRuntime.status, "no-difference");
  assert.ok(sameRuntime.edges.attempts > 0);
  assert.equal(sameRuntime.edges.attempts, sameRuntime.attemptsByKind.edge);

  const zero = json([
    "diff", asset, asset, "--hit-edges", "--depth", "0",
    "--runtime", "moonbit", "--against", "official",
  ]);
  assert.equal(zero.status, "no-difference");
  assert.equal(zero.attempts, 0);
  assert.equal(Object.hasOwn(zero, "edges"), false);
  assert.equal(Object.hasOwn(zero.attemptsByKind, "edge"), false);
});

test("coverage and reach report edge attempts with actual coordinates", t => {
  const dir = directory(t);
  const asset = clickAsset(dir);
  const coverage = json([
    "coverage", asset, "--hit-edges", "--depth", "1", "--budget", "8",
    "--runtime", "moonbit",
  ]);
  assert.equal(coverage.status, "sampled");
  assert.ok(coverage.attemptsByKind.edge > 0);
  assert.equal(coverage.edges.attempts, coverage.attemptsByKind.edge);
  assert.ok(coverage.edges.candidates > coverage.attempts);
  assert.ok(coverage.limitedBy.includes("budget"));
  const attempt = coverage.coverage.attempts.find(item => item.via === "edge");
  assert.ok(attempt);
  assert.equal(typeof attempt.x, "number");
  assert.equal(typeof attempt.y, "number");
  assert.deepEqual(attempt.steps, ["pointerMove", "pointerDown", "advance", "pointerUp", "advance"]);

  const reach = json([
    "reach", asset, "--hit-edges", "--goal", '{"kind":"event","name":"ev"}',
    "--depth", "1", "--runtime", "moonbit",
  ]);
  assert.equal(reach.status, "reached");
  assert.ok(reach.attemptsByKind.edge > 0);
  assert.equal(reach.edges.attempts, reach.attemptsByKind.edge);
  assert.ok(reach.trace.steps.some(step =>
    step.op === "pointerDown" && Number.isFinite(step.x) && Number.isFinite(step.y)));
});

test("edge hint limits report a deterministic cut instead of no-difference", t => {
  const dir = directory(t);
  const board = new Board("Many", 500, 500);
  for (let i = 0; i < 24; i++) {
    board.rect(0, 20 + (i % 6) * 80, 20 + Math.floor(i / 6) * 80, 50, 50, 0, "445566");
  }
  const asset = join(dir, "many.riv");
  writeFileSync(asset, board.bytes());
  const args = ["coverage", asset, "--hit-edges", "--depth", "1", "--budget", "4", "--runtime", "moonbit"];
  const first = json(args);
  const second = json(args);
  assert.equal(first.status, "sampled");
  assert.equal(first.edges.truncated, true);
  assert.ok(first.edges.limits.includes("candidates"));
  assert.equal(first.edges.candidates, MAX_EDGE_CANDIDATES);
  assert.ok(first.limitedBy.includes("edges"));
  assert.deepEqual(first.edges, second.edges);

  const diff = invoke([
    "diff", asset, asset, "--hit-edges", "--depth", "1", "--budget", "4",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(diff.status, 2, diff.stderr || diff.stdout);
  const report = JSON.parse(diff.stdout);
  assert.equal(report.status, "inconclusive");
  assert.ok(report.limitedBy.includes("edges"));
  assert.equal(report.edges.truncated, true);
});

test("requested hit edges report missing pointer capability on AOT radio", () => {
  const plain = json([
    "diff", "@radio", "@radio", "--depth", "1", "--budget", "32", "--runtime", "aot",
  ]);
  assert.equal(plain.status, "no-difference");
  assert.equal(plain.limitedBy.includes("capabilities"), false);
  assert.equal(Object.hasOwn(plain, "edges"), false);

  const requested = invoke([
    "diff", "@radio", "@radio", "--hit-edges", "--depth", "1", "--budget", "32",
    "--runtime", "aot",
  ]);
  assert.equal(requested.status, 2, requested.stderr || requested.stdout);
  const report = JSON.parse(requested.stdout);
  assert.equal(report.status, "inconclusive");
  assert.ok(report.limitedBy.includes("capabilities"));
  assert.equal(report.edges.attempts, 0);
  assert.equal(report.attemptsByKind.edge, 0);
  assert.ok(report.coverage.uncovered.items.some(item =>
    item.reason === "capabilities" && item.via === "edge"));
});

test("fractional artboard dimensions are valid edge hint metadata", t => {
  const dir = directory(t);
  const board = new Board("Fraction", 160.5, 100.25);
  const shape = board.rect(0, 80, 50, 40, 20, 0, "336699");
  const event = board.add(128, { 4: "edge", 5: 0 });
  board.add(53, { 55: "SM" });
  board.add(57);
  board.add(63);
  board.add(114, { 224: shape.id, 225: 6 });
  board.add(168, { 389: event });
  const asset = join(dir, "fraction.riv");
  writeFileSync(asset, board.bytes());
  const report = json([
    "coverage", asset, "--hit-edges", "--depth", "1", "--runtime", "moonbit",
  ]);
  assert.equal(report.status, "sampled");
  assert.equal(report.edges.truncated, false);
  assert.equal(report.edges.sources[0].width, 160.5);
  assert.equal(report.edges.sources[0].height, 100.25);
  assert.ok(report.edges.candidates > 0);
  assert.ok(report.attemptsByKind.edge > 0);

  const diff = json([
    "diff", asset, asset, "--hit-edges", "--depth", "1",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(diff.status, "no-difference");
  assert.equal(diff.edges.sources[0].width, 160.5);
  assert.equal(diff.edges.sources[0].height, 100.25);
  assert.ok(diff.attemptsByKind.edge > 0);
});

test("requested hit edges with no outlines reports an edge limitation", t => {
  const dir = directory(t);
  const board = new Board("Blank", 100, 100);
  board.add(53, { 55: "SM" });
  board.add(57);
  board.add(63);
  const asset = join(dir, "blank.riv");
  writeFileSync(asset, board.bytes());
  const result = invoke([
    "diff", asset, asset, "--hit-edges", "--depth", "1",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(result.status, 2, result.stderr || result.stdout);
  const report = JSON.parse(result.stdout);
  assert.equal(report.status, "inconclusive");
  assert.equal(report.attempts, 0);
  assert.equal(report.edges.candidates, 0);
  assert.ok(report.limitedBy.includes("edges"));
  assert.ok(report.coverage.uncovered.items.some(item => item.reason === "edges"));

  const zero = json([
    "diff", asset, asset, "--hit-edges", "--depth", "0",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(zero.status, "no-difference");
  assert.equal(Object.hasOwn(zero, "edges"), false);
  assert.deepEqual(zero.limitedBy, []);
});

test("depth zero does no geometry work and adds no hint cuts for large pictures", t => {
  const dir = directory(t);
  const board = new Board("Large", 1700, 1300);
  for (let i = 0; i < 300; i++) {
    board.rect(0, 50 + (i % 20) * 80, 50 + Math.floor(i / 20) * 80, 40, 40, 0, "445566");
  }
  const asset = join(dir, "large.riv");
  writeFileSync(asset, board.bytes());
  const coverage = json([
    "coverage", asset, "--hit-edges", "--depth", "0", "--runtime", "moonbit",
  ]);
  assert.equal(coverage.status, "sampled");
  assert.equal(coverage.attempts, 0);
  assert.equal(Object.hasOwn(coverage, "edges"), false);
  assert.equal(Object.hasOwn(coverage.attemptsByKind, "edge"), false);
  assert.equal(coverage.limitedBy.includes("edges"), false);

  const diff = json([
    "diff", asset, asset, "--hit-edges", "--depth", "0",
    "--runtime", "moonbit", "--against", "moonbit",
  ]);
  assert.equal(diff.status, "no-difference");
  assert.equal(diff.attempts, 0);
  assert.equal(diff.limitedBy.includes("edges"), false);
  assert.equal(Object.hasOwn(diff, "edges"), false);
});
