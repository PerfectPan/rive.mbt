import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { checkedBytes, layoutFields } from "../packages/lab/guard.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compareLayout } from "../tools/upgrade/compare.mjs";
import { render } from "../tools/upgrade/render.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";
import { official } from "./official-runtime.mjs";
import { checkout, load } from "./upstream/snapshot.mjs";

const cli = fileURLToPath(new URL("../tools/upgrade.mjs", import.meta.url));
const installed = dirname(fileURLToPath(import.meta.resolve("@rive-app/canvas-advanced")));
const rows = "quiet_hosting_rows.riv";
const options = { board: 0, machine: "auto", steps: [0, 1 / 60] };

function pairedRenderer(R, fixed, configuration) {
  return async input => ({
    base: await render(R, fixed, configuration),
    candidate: await render(R, input, configuration),
  });
}

function invoke(...args) {
  const result = spawnSync(process.execPath, [cli, ...args], { encoding: "utf8" });
  assert.ok(result.stdout, result.stderr);
  const report = JSON.parse(result.stdout);
  assert.equal(result.status, { equal: 0, different: 1, error: 2, inconclusive: 2 }[report.status], result.stdout);
  return report;
}

function run(name, ...args) {
  load(name);
  const asset = join(checkout, "tests/unit_tests/assets", name);
  return invoke("layout", asset, ...args);
}

test("two fresh instances of the installed SDK agree and leave the fixture intact", () => {
  const bytes = load(rows);
  const report = run(rows, "--base", installed, "--board", "1", "--machine", "0", "--steps", "0,0.1");
  assert.equal(report.status, "equal");
  assert.equal(report.base, report.candidate);
  assert.deepEqual(report.stable, { base: true, candidate: true });
  assert.equal(report.scene.board.name, "Host Row");
  assert.equal(report.scene.machine.index, 0);
  assert.deepEqual(report.scene.steps, [0, 0.1]);
  assert.equal(report.original.pixels, 0);
  assert.equal(report.original.bounds, null);
  assert.deepEqual(report.trials, []);
  assert.deepEqual(load(rows), bytes);
});

test("one SDK with two controlled inputs isolates the layout field and checks restoration", async () => {
  const R = await official();
  const bytes = checkedBytes(load(rows));
  const [field] = layoutFields(bytes);
  const fixed = bytes.slice();
  new DataView(fixed.buffer).setFloat32(field.offset, 0, true);
  const sample = pairedRenderer(R, fixed, options);
  const report = await compareLayout(bytes, sample, 1);
  assert.equal(report.status, "different");
  assert.equal(report.original.pixels, 512);
  assert.deepEqual(report.original.bounds, { x: 0, y: 15, width: 120, height: 70 });
  assert.deepEqual(report.replayed, { base: true, candidate: true });
  const [trial] = report.trials;
  assert.equal(trial.name, "Tag Strip");
  assert.equal(trial.property, "x");
  assert.equal(trial.value, 60);
  assert.equal(trial.effect, "eliminated");
  assert.deepEqual(trial.changed, { base: false, candidate: true });
  assert.equal(trial.result.pixels, 0);
  assert.deepEqual(bytes, new Uint8Array(load(rows)));

  // Why: the source has no y field. Adding a small y offset to its copy
  // leaves a residual when x is reset, and moves an equal area when y is reset.
  const end = field.offset + 4;
  const shifted = Uint8Array.from([...bytes.subarray(0, end), 14, 0, 0, 0, 0, ...bytes.subarray(end)]);
  new DataView(shifted.buffer).setFloat32(end + 1, 2, true);
  const partial = await compareLayout(shifted, sample, 2);
  assert.deepEqual(partial.trials.map(t => [t.property, t.effect]), [["x", "reduced"], ["y", "changed"]]);
  assert.equal(partial.trials[1].result.pixels, partial.original.pixels);
  const limited = await compareLayout(shifted, sample, 1);
  assert.equal(limited.trials.length, 1);
  assert.equal(limited.skipped, 1);

  let tried = false;
  const unstable = await compareLayout(bytes, async input => {
    if (input !== bytes) tried = true;
    return sample(tried ? fixed : input);
  }, 1);
  assert.equal(unstable.status, "inconclusive");
  assert.equal(unstable.replayed.candidate, false);
  assert.equal(unstable.trials[0].effect, "inconclusive");
});

test("candidate pages reach layout coordinates past unrelated artboards", async () => {
  function makeBoard(name, count) {
    const board = new Board(name, 180, 90);
    board.paint(0, "334455");
    board.records[1][1][494] = board.add(420, { 5: 0 });
    for (let i = 0; i < count; i++) {
      const box = addLayoutBox(board, 0, name + i, { width: 50, height: 40, fill: "ff1122" });
      board.records[box.id + 1][1][13] = 20 + i;
    }
    return board;
  }
  const source = packBoards([makeBoard("Ignored", 16), makeBoard("Selected", 1)]);
  // Why: the sample writer emits v7.0. Stored layout offsets take effect from v7.3.
  source[5] = 3;
  const bytes = checkedBytes(source);
  const field = layoutFields(bytes).at(-1);
  const fixed = bytes.slice();
  new DataView(fixed.buffer).setFloat32(field.offset, 0, true);
  const R = await official();
  const selection = { ...options, board: 1 };
  const sample = pairedRenderer(R, fixed, selection);
  const first = await compareLayout(bytes, sample, 16);
  assert.equal(first.eligible, 17);
  assert.equal(first.offset, 0);
  assert.equal(first.nextOffset, 16);
  assert.equal(first.trials.length, 16);
  assert.ok(first.trials.every(t => t.effect === "unchanged"));
  const last = await compareLayout(bytes, sample, 16, first.nextOffset);
  assert.equal(last.offset, 16);
  assert.equal(last.nextOffset, null);
  assert.equal(last.trials.length, 1);
  assert.equal(last.trials[0].index, field.index);
  assert.equal(last.trials[0].name, "Selected0");
  assert.equal(last.trials[0].effect, "eliminated");
});

test("a missing SDK view model API permits unbound files but cannot certify bound frames", async () => {
  const R = await official();
  const legacy = Object.create(R);
  legacy.load = async (...args) => {
    const file = await R.load(...args);
    file.defaultArtboardViewModel = undefined;
    file.viewModelCount = undefined;
    return file;
  };
  const sample = async bytes => ({
    base: await render(legacy, bytes, options),
    candidate: await render(R, bytes, options),
  });
  const unbound = await compareLayout(load("light_switch.riv"), sample, 1);
  assert.equal(unbound.status, "equal");
  assert.equal(unbound.scene.defaultModelBound, false);
  const bound = await compareLayout(load(rows), sample, 1);
  assert.equal(bound.status, "inconclusive");
  assert.match(bound.reason, /view model/);
  assert.deepEqual(bound.trials, []);
});

test("pointer argument conflicts fail before opening any input or SDK", () => {
  const args = ["pointer", "missing.riv", "--base", "missing-sdk"];
  assert.match(invoke(...args, "--columns", "32", "--rows", "17").error, /512 grid points/);
  assert.match(invoke(...args, "--replay", "missing.json", "--board", "0").error, /Replay takes/);
});

test("blank controls, incomplete assets and excessive canvas sizes cannot pass", async () => {
  const R = await official();
  const empty = await render(R, load("layout/transform_offset.riv"), options);
  const report = await compareLayout(load("layout/transform_offset.riv"), () => ({
    base: empty, candidate: empty,
  }), 1);
  assert.equal(report.status, "inconclusive");
  const board = new Board("No image", 100, 100);
  const missing = packBoards([board], [[105, { 203: "missing", 204: 1 }]]);
  await assert.rejects(render(R, missing, options), /Missing embedded resource/);
  const header = Buffer.from("89504e470d0a1a0a0000000d494844520000200000000200", "hex");
  const large = packBoards([board], [[105, { 203: "huge", 204: 1 }], [106, { 212: header }]]);
  await assert.rejects(render(R, large, options), /Canvas must fit/);
  for (const [w, h] of [[4097, 1], [3000, 2000]]) {
    await assert.rejects(render(R, new Board("Oversize", w, h).bytes(), options), /Canvas must fit/);
  }
});

test("the CLI rejects scripts before SDK lookup, invalid controls and an unrelated package", () => {
  assert.match(run("quiet_script_rows.riv", "--base", "unavailable").error, /Script/);
  assert.match(run(rows, "--base", installed, "--board", "99").error, /Unknown artboard/);
  assert.match(run(rows, "--base", installed, "--machine", "99").error, /Unknown state machine/);
  const root = fileURLToPath(new URL("../", import.meta.url));
  assert.match(run(rows, "--base", root).error, /@rive-app\/canvas-advanced/);
  for (const args of [
    ["--limit", "17"], ["--offset", "1.5"], ["--steps", "6,6"], ["--steps", Array(61).fill(0).join(",")],
  ]) {
    assert.equal(run(rows, "--base", installed, ...args).status, "error");
  }
});
