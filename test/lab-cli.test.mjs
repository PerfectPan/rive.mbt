import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { load } from "./upstream/snapshot.mjs";
import { Board } from "../tools/artboards/format.mjs";

const cli = fileURLToPath(new URL("../tools/lab.mjs", import.meta.url));
function directory(t) {
  const dir = mkdtempSync(join(tmpdir(), "rive-lab-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function invoke(args, input, cwd) {
  return spawnSync(process.execPath, [cli, ...args], { encoding: "utf8", input, cwd });
}

function run(args, status = 0, input) {
  const result = invoke(args, input);
  assert.equal(result.status, status, result.stderr || result.stdout);
  if (status === 2) assert.match(result.stderr, /"error":/);
  if (input !== undefined) return result.stdout.trim().split("\n").map(line => JSON.parse(line));
  return status === 2 ? result.stderr : JSON.parse(result.stdout);
}

test("help and version are options only before the argument terminator", t => {
  const { name, version } = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8"));
  assert.deepEqual(run(["--version"]), { name, version });
  const all = run(["--help"]), compare = run(["compare", "--help"]);
  assert.ok(all.sweep.options["--interval"]);
  assert.ok(compare.common["--runtime"]);
  assert.ok(compare.compare.options["--every-step"]);
  assert.equal(compare.sweep, undefined);

  const dir = directory(t);
  const trace = { version: 1, steps: [{ op: "act", target: { label: "Day" } }] };
  for (const file of ["--help", "--version"]) {
    writeFileSync(join(dir, file), JSON.stringify(trace));
    const replay = invoke(["replay", "@sky", "--", file], undefined, dir);
    assert.equal(replay.status, 0, replay.stderr);
    assert.equal(JSON.parse(replay.stdout).snapshot.values.mode, "Day");
  }
});

test("JSONL queries leave the prefix intact and only a valid branch discards the tail", t => {
  const path = join(directory(t), "branch.json");
  const messages = [
    { op: "act", target: { label: "Day" } }, { op: "advance", seconds: 0 },
    { op: "snapshot" }, { op: "branch", until: 3 }, { op: "act", target: { label: "Lost" } },
    { op: "trace" }, { op: "branch", until: 0 }, { op: "act", target: { label: "Night" } },
    { op: "dispose" }, { op: "observe" },
  ];
  const replies = run(["session", "@sky", "--save", path], 2,
    messages.map(m => JSON.stringify(m)).join("\n"));
  assert.deepEqual(replies.map(r => r.position), [1, 2, 2, 2, 2, 2, 0, 1, 1]);
  assert.equal(replies[2].snapshot.values.mode, "Day");
  assert.ok(!replies[3].ok && !replies[4].ok);
  assert.equal(replies[5].trace.steps.length, 2);
  assert.equal(replies[6].snapshot.values.mode, "Dawn");
  assert.equal(replies[8].saved, path);
  const saved = readFileSync(path, "utf8");
  assert.equal(run(["replay", "@sky", path]).snapshot.values.mode, "Night");
  assert.match(run(["replay", "@sky", path, "--until", "0", "--save", path], 2), /EEXIST/);
  assert.equal(readFileSync(path, "utf8"), saved);
  assert.match(run(["replay", "@pulse", path], 2), /SHA-256/);
});

test("exploration exports a replayable action and comparison saves a shorter witness", t => {
  const dir = directory(t);
  const action = join(dir, "action.json"), reduced = join(dir, "reduced.json");
  const report = run(["explore", "@sky", "--depth", "1", "--budget", "4", "--grid", "1", "--save", action]);
  assert.equal(report.edges.length, 4);
  assert.equal(run(["compare", "@sky", action, "--bounds", ".02", "--save", reduced]).equal, true);
  assert.equal(existsSync(reduced), false);
  const diff = run(["compare", "@sky", action, "--every-step", "--shrink", "--save", reduced], 1);
  assert.equal(diff.first.field, "values.mode");
  const trace = JSON.parse(readFileSync(reduced, "utf8"));
  assert.deepEqual(trace, diff.reduced.trace);
  assert.deepEqual(trace.steps.map(s => s.op), ["act"]);
  assert.equal(run(["compare", "@sky", reduced, "--against", "moonbit"]).equal, true);
});

test("sweep keeps the same physical click and the original time prefix in its saved sample", t => {
  const dir = directory(t);
  const input = join(dir, "input.json"), output = join(dir, "sample.json");
  const prefix = [{ op: "advance", seconds: 0 }];
  writeFileSync(input, JSON.stringify({ version: 1, steps: prefix }));
  const result = invoke(["sweep", "@pulse", input, "--label", "Pulse", "--start", "1480",
    "--end", "1520", "--interval", "10", "--hold", "0", "--save", output]);
  assert.ok(result.stdout, result.stderr);
  const report = JSON.parse(result.stdout);
  assert.deepEqual([report.left, report.right], ["official", "moonbit"]);
  assert.deepEqual(report.samples.map(s => s.ms), [1480, 1490, 1500, 1510, 1520]);
  for (const sample of report.samples) {
    assert.equal(typeof sample.left?.lastPressed, "string");
    assert.equal(typeof sample.right?.lastPressed, "string");
  }
  const first = report.samples.find(s => s.change);
  if (!first) {
    assert.equal(result.status, 0, result.stderr);
    assert.equal(report.equal, true);
    for (const sample of report.samples) assert.deepEqual(sample.left, sample.right);
    assert.equal(existsSync(output), false);
    return;
  }
  assert.equal(result.status, 1, result.stderr);
  assert.equal(report.equal, false);
  assert.equal(report.saved, output);
  const trace = JSON.parse(readFileSync(output, "utf8"));
  assert.deepEqual(trace.steps, [...prefix, ...first.steps]);
  for (const runtime of [report.left, report.right]) {
    const replay = run(["replay", "@pulse", output, "--runtime", runtime]);
    assert.deepEqual(replay.snapshot.values, runtime === report.left ? first.left : first.right);
  }
});

test("inspection selects static boards and timelines and compiles only the requested asset", t => {
  const dir = directory(t);
  const asset = join(dir, "minimal.riv");
  const board = new Board("Minimal", 300, 300);
  board.rect(0, 80, 100, 20, 20, 0, "FFCC22");
  writeFileSync(asset, board.bytes());
  const still = run(["inspect", asset]);
  assert.deepEqual([still.machine, still.clip], [-1, -1]);
  board.clip("Idle", 60, []);
  writeFileSync(asset, board.bytes());
  const motion = run(["inspect", asset, "--runtime", "aot"]);
  assert.deepEqual([motion.machine, motion.clip], [-1, 0]);
  assert.deepEqual(motion.boards[0].clips, ["Idle"]);
  assert.notEqual(motion.sha256, still.sha256);
  assert.match(run(["inspect", "@signal", "--runtime", asset], 2), /moonbit.*official.*aot/);
});

test("official letter shortcuts work in Node even without a browser navigator", t => {
  const asset = join(directory(t), "fields.riv");
  writeFileSync(asset, load("text_input_tray.riv"));
  const messages = [
    { op: "focusNext" }, { op: "text", text: "AB" },
    { op: "key", key: 65 }, { op: "key", key: 65, down: false }, { op: "advance", seconds: 0 },
  ].map(step => JSON.stringify(step)).join("\n");
  const response = run(["session", asset, "--board", "3", "--watch", "first:string", "--runtime", "official"], 0, messages);
  assert.equal(response.at(-1).position, 5);
  assert.equal(response.at(-1).snapshot.values.first, "AB");
});

test("AOT static selection stays static even when the asset has a default machine", () => {
  const normal = run(["inspect", "@signal", "--runtime", "aot"]);
  const still = run(["inspect", "@signal", "--runtime", "aot", "--machine=-1"]);
  assert.equal(normal.inputs[0].kind, "trigger");
  assert.deepEqual(still.inputs, []);
  assert.deepEqual([still.machine, still.clip], [-1, -1]);
});
