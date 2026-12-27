import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { directory, failure, invoke, json } from "./lab-cli.mjs";
import { finishLayer } from "./record-board.mjs";

function boardBytes(color = "FF0000") {
  const board = new Board("Pixel", 120, 90);
  board.rect(0, 10, 10, 60, 40, 4, color);
  return board.bytes();
}

function boardFile(dir, name, color) {
  const path = join(dir, name);
  writeFileSync(path, boardBytes(color));
  return path;
}

// Each control is a [label, authored semantic fields] pair on a board with
// its own state machine and an empty string model `level`. A third element
// binds the semantic value to that property.
function semanticFile(dir, name, ...controls) {
  const b = new Board("Labels", 200, 80, { 583: 0 });
  controls.forEach(([label, fields = {}, bound], i) => {
    const button = b.rect(0, 10 + 90 * i, 20, 80, 40, 8, "304154", { 4: label });
    b.add(668, { 5: button.id, 982: 1, 983: label, 984: fields.value, 985: fields.hint, 986: fields.headingLevel });
    if (bound) b.add(447, { 586: 984, 587: 0, 588: [0, 0] });
  });
  b.clip("Idle", 60, []);
  b.add(53, { 55: "Labels" });
  b.add(57);
  b.add(61, { 149: 0 });
  finishLayer(b);
  const path = join(dir, name);
  writeFileSync(path, packBoards([b], [
    [435, { 557: "Labels" }], [443, { 557: "level" }], [437, { 4: "Default", 566: 0 }], [433, { 554: 0, 561: "" }],
  ]));
  return path;
}

test("help lists the search commands and TUI bounds and defaults", () => {
  const all = json(["--help"]);
  assert.ok(all.diff.options["--pixels"]);
  assert.ok(all.diff.options["--save-peer"]);
  assert.ok(all.diff.options["--against"]);
  assert.ok(all.reach.options["--goal"]);
  assert.ok(all.coverage.options["--wait"]);
  assert.ok(all.coverage.options["--number"]);
  assert.match(all.tui.options["--cols"], /512/);
  assert.match(all.tui.options["--cols"], /80/);
  assert.match(all.tui.options["--rows"], /256/);
  assert.match(all.tui.options["--rows"], /20/);
  assert.ok(all.tui.options["--once"]);
  assert.ok(all.tui.options["--save"]);
  const tui = json(["tui", "--help"]);
  assert.ok(tui.common["--runtime"]);
  assert.ok(tui.tui.options["--save"]);
  assert.equal(tui.diff, undefined);
});

test("gate diff saves two bound v1 records and rolls back a failed pair", t => {
  const dir = directory(t);
  const witness = join(dir, "a.json"), peer = join(dir, "b.json");
  const report = json(["diff", "@gate", "@gate-next", "--save", witness, "--save-peer", peer], 1);
  assert.equal(report.status, "different");
  assert.deepEqual([report.runtime, report.against], ["moonbit", "moonbit"]);
  assert.ok(report.first);
  assert.equal(report.saved, witness);
  assert.equal(report.savedPeer, peer);
  const left = JSON.parse(readFileSync(witness, "utf8"));
  const right = JSON.parse(readFileSync(peer, "utf8"));
  assert.equal(left.version, 1);
  assert.equal(right.version, 1);
  assert.equal(left.sha256, report.sha256);
  assert.equal(right.sha256, report.candidateSha256);
  assert.notEqual(left.sha256, right.sha256);
  assert.deepEqual(left.steps, report.reduced.trace.steps);
  assert.deepEqual(right.steps, left.steps);
  assert.equal(json(["replay", "@gate", witness]).position, left.steps.length);
  assert.equal(json(["replay", "@gate-next", peer]).position, right.steps.length);
  const mismatch = invoke(["replay", "@gate-next", witness]);
  assert.equal(mismatch.status, 2, mismatch.stderr || mismatch.stdout);
  assert.match(mismatch.stderr, /SHA-256/);

  const existing = join(dir, "existing.json");
  const fresh = join(dir, "fresh.json");
  writeFileSync(existing, "keep\n");
  assert.match(failure(["diff", "@gate", "@gate-next", "--save", fresh, "--save-peer", existing]), /EEXIST/);
  assert.equal(existsSync(fresh), false);
  assert.equal(readFileSync(existing, "utf8"), "keep\n");

  const same = join(dir, "same.json");
  failure(["diff", "@gate", "@gate-next", "--save", same, "--save-peer", same]);
  assert.equal(existsSync(same), false);
});

test("gate reports the success-event timing difference with --against between runtimes", t => {
  const dir = directory(t);
  const trace = join(dir, "prefix.json");
  writeFileSync(trace, JSON.stringify({ version: 1, steps: [
    { op: "input", index: 0, value: 0.75 },
    { op: "advance", seconds: 0 },
    { op: "input", index: 1, value: 1 },
    { op: "advance", seconds: 0 },
  ] }));
  const events = (runtime, until) =>
    json(["replay", "@gate", trace, "--runtime", runtime, "--until", until]).snapshot.events;
  assert.deepEqual(events("official", 3), []);
  assert.deepEqual(events("moonbit", 3), ["Success"]);
  assert.deepEqual(events("official", 4), ["Success"]);
  assert.deepEqual(events("moonbit", 4), []);
  const compared = json([
    "compare", "@gate", trace, "--runtime", "official", "--against", "moonbit",
  ], 1);
  assert.equal(compared.equal, false);
  assert.deepEqual([compared.left, compared.right], ["official", "moonbit"]);
  assert.deepEqual([compared.first.index, compared.first.op, compared.first.field], [3, "input", "events"]);
  assert.deepEqual([compared.first.left, compared.first.right], [[], ["Success"]]);
});

test("bounded search reports a same-file control and an inconclusive limited search", t => {
  const dir = directory(t);
  const control = boardFile(dir, "control.riv");
  const same = json(["diff", control, control, "--depth", "2", "--budget", "64"], 0);
  assert.equal(same.status, "no-difference");
  assert.equal(Object.hasOwn(same, "first"), false);
  assert.equal(same.limitedBy.includes("budget"), false);

  const exhausted = invoke(["diff", "@gate", "@gate", "--depth", "1", "--budget", "1"]);
  assert.equal(exhausted.status, 2, exhausted.stderr || exhausted.stdout);
  const limited = JSON.parse(exhausted.stdout);
  assert.equal(limited.status, "inconclusive");
  assert.ok(limited.limitedBy.includes("budget"));
  assert.equal(exhausted.stderr.trim(), "");
});

test("diff reports authored semantic value, hint and heading level changes", t => {
  const dir = directory(t);
  const official = ["--runtime", "official"], diff = ["diff", "--depth", "0", ...official];
  const plain = semanticFile(dir, "plain.riv", ["Left"], ["Right"]);
  assert.equal(json([...diff, plain, plain]).status, "no-difference");
  const path = label => [[{ role: 1, label, ordinal: 0 }], [{ role: 1, label, ordinal: 0 }]];
  for (const [name, controls, field, index, left, right] of [
    ["value", [["Left", { value: "25%" }], ["Right"]], "value", 0, "", "25%"],
    ["hint", [["Left"], ["Right", { hint: "选择右侧" }]], "hint", 1, "", "选择右侧"],
    ["level", [["Left"], ["Right", { headingLevel: 2 }]], "headingLevel", 1, 0, 2],
  ]) {
    const changed = semanticFile(dir, name + ".riv", ...controls);
    // MoonBit reads the changed asset on the right, so a field it does not
    // report would skip the change instead of failing here.
    for (const against of ["official", "moonbit"]) {
      const report = json([...diff, plain, changed, "--against", against], 1);
      assert.equal(report.against, against);
      for (const first of [report.first, report.reduced.first]) {
        // The index is the step position; the node index is part of the field.
        assert.deepEqual(
          [first.index, first.op, first.field, first.left, first.right],
          [0, "initial", `nodes[${index}].${field}`, left, right],
        );
        assert.deepEqual(first.targets, path(controls[index][0]));
      }
      assert.deepEqual([report.reduced.minimal, report.reduced.trace.steps], [true, []]);
    }
  }
});

test("diff reports a bound semantic value that only a later advance exposes", t => {
  const dir = directory(t), text = "  音量 🌛 75%  ";
  const set = { op: "set", kind: "string", path: "level", value: text };
  const advance = { op: "advance", seconds: 0 };
  const trace = join(dir, "trace.json");
  writeFileSync(trace, JSON.stringify({ version: 1, steps: [{ op: "observe" }, set, advance, { op: "observe" }] }));
  // Both boards draw the same pixels; only the accessibility value changes.
  const plain = semanticFile(dir, "plain.riv", ["Volume"]);
  const bound = semanticFile(dir, "bound.riv", ["Volume", {}, true]);
  const report = json(["diff", plain, bound, trace, "--depth", "0", "--runtime", "official"], 1);
  for (const [first, index] of [[report.first, 3], [report.reduced.first, 2]]) {
    assert.deepEqual(
      [first.index, first.op, first.field, first.left, first.right],
      [index, "advance", "nodes[0].value", "", text],
    );
  }
  assert.deepEqual([report.reduced.minimal, report.reduced.trace.steps], [true, [set, advance]]);
});

test("malformed search options, goals and traces fail before a search runs", t => {
  const dir = directory(t);
  const badTrace = join(dir, "bad.json");
  writeFileSync(badTrace, JSON.stringify({ version: 1, steps: [{ op: "advance", seconds: -1 }] }));
  const validGoal = '{"kind":"event","name":"Success"}';
  for (const args of [
    ["diff", "@gate"],
    ["reach", "@gate"],
    ["reach", "@gate", "--goal", "not json"],
    ["reach", "@gate", "--goal", '{"op":"act","target":{"label":"x"}}'],
    ["reach", "@gate", "--goal", '{"kind":"selected","target":{"label":"x"},"equals":true,"extra":1}'],
    ["reach", "@gate", "--goal", '{"kind":"value","path":"mode","equals":true}'],
    ["reach", "@gate", "--goal", '[]'],
    ["reach", "@gate", badTrace, "--goal", validGoal],
    ["diff", "@gate", "@gate-next", "--depth", "9"],
    ["diff", "@gate", "@gate-next", "--budget", "0"],
    ["diff", "@gate", "@gate-next", "--grid", "17"],
    ["diff", "@gate", "@gate-next", "--bounds=-1"],
    ["diff", "@gate", "@gate-next", "--number", "1"],
    ["diff", "@gate", "@gate-next", "--number", "0:NaN"],
    ["diff", "@gate", "@gate-next", "--number", "0:1e40"],
    ["diff", "@gate", "@gate-next", "--wait", "0"],
    ["diff", "@gate", "@gate-next", "--wait", "60001"],
    ["diff", "@gate", "@gate-next", "--machine", "0", "--clip", "0"],
    ["coverage", "@gate", "--pixels"],
    ["tui", "@gate", "--cols", "0"],
    ["tui", "@gate", "--rows", "257"],
    ["tui", "@gate", "--cols", "1.5"],
  ]) {
    failure(args);
  }
});

test("reach and coverage follow expect goals and report sampled inputs", t => {
  const dir = directory(t);
  const witness = join(dir, "reach.json");
  const reached = json([
    "reach", "@gate", "--goal", '{"kind":"input","index":0,"equals":0.75}',
    "--depth", "1", "--budget", "16", "--number", "0:0.75", "--save", witness,
  ]);
  assert.equal(reached.status, "reached");
  assert.equal(reached.saved, witness);
  const saved = JSON.parse(readFileSync(witness, "utf8"));
  assert.equal(saved.version, 1);
  assert.ok(saved.steps.some(step => step.op === "input"));
  assert.equal(json(["replay", "@gate", witness]).snapshot.inputs[0], 0.75);

  const control = boardFile(dir, "control.riv");
  const missing = json([
    "reach", control, "--goal", '{"op":"expect","kind":"event","name":"Missing"}', "--depth", "2",
  ], 1);
  assert.equal(missing.status, "not-found");
  const bounded = json([
    "reach", "@gate", "--goal", '{"kind":"event","name":"Missing"}', "--depth", "1", "--budget", "1",
  ], 2);
  assert.equal(bounded.status, "inconclusive");

  const coverage = json([
    "coverage", "@gate", "--depth", "1", "--budget", "32",
    "--number", "0:0.75", "--number", "0:0.9", "--wait", "100", "--wait", "200",
  ]);
  assert.equal(coverage.status, "sampled");
  const progress = coverage.coverage.inputs.find(input => input.name === "progress");
  assert.ok(progress.values.includes(Math.fround(0.75)));
  assert.ok(progress.values.includes(Math.fround(0.9)));
  assert.equal(coverage.attemptsByKind.wait, 2);
  assert.ok(coverage.coverage.observations >= 1);
});

test("pixels observation detects a visible-only difference at 160x100", t => {
  const dir = directory(t);
  const old = boardFile(dir, "old.riv", "FF0000");
  const next = boardFile(dir, "new.riv", "00FF00");
  const plain = json(["diff", old, next, "--depth", "0"]);
  assert.equal(plain.status, "no-difference");
  assert.equal(Object.hasOwn(plain, "first"), false);
  const report = json(["diff", old, next, "--pixels", "--depth", "0"], 1);
  assert.equal(report.status, "different");
  assert.equal(report.first.field, "frame");
  assert.match(report.first.left, /^[0-9a-f]{64}$/);
  assert.notEqual(report.first.left, report.first.right);
});

test("tui --once prints a console frame without save and interactive mode needs a TTY", () => {
  const plain = invoke(["tui", "@sky", "--once"]);
  assert.equal(plain.status, 0, plain.stderr || plain.stdout);
  assert.match(plain.stdout, /\u001b\[/);
  assert.match(plain.stdout, /\u001b\[0m/);
  assert.equal(plain.stdout.trim().startsWith("{"), false);
  assert.doesNotMatch(plain.stderr, /"error":/);

  assert.match(failure(["tui", "@sky"]), /TTY|tty|terminal|interactive/);
});

test("reach --assert-goal saves the validated goal only after a confirmed hit", t => {
  const dir = directory(t);
  const witness = join(dir, "event-goal.json");
  const report = json([
    "reach", "@gate", "--goal", '{"kind":"event","name":"Success"}',
    "--depth", "2", "--budget", "64", "--number", "0:0.75",
    "--assert-goal", "--save", witness,
  ]);
  assert.equal(report.status, "reached");
  assert.equal(report.saved, witness);
  const saved = JSON.parse(readFileSync(witness, "utf8"));
  assert.deepEqual(saved.steps.at(-1), { op: "expect", kind: "event", name: "Success", equals: true });
  assert.equal(saved.sha256, report.sha256);
  assert.deepEqual(saved.steps.slice(0, -1), report.trace.steps);
  assert.equal(report.trace.steps.some(step => step.op === "expect"), false);
  const replay = json(["replay", "@gate", witness]);
  assert.equal(replay.position, saved.steps.length);
  assert.equal(replay.snapshot.events.includes("Success"), true);

  const plain = join(dir, "plain.json");
  const plainReport = json([
    "reach", "@gate", "--goal", '{"kind":"input","index":0,"equals":0.75}',
    "--depth", "1", "--budget", "16", "--number", "0:0.75", "--save", plain,
  ]);
  const plainSaved = JSON.parse(readFileSync(plain, "utf8"));
  assert.deepEqual(plainSaved.steps, plainReport.trace.steps);
  assert.equal(plainSaved.steps.some(step => step.op === "expect"), false);
});

test("reach --assert-goal is reach-only and requires --save", () => {
  const help = json(["--help"]);
  assert.ok(help.reach.options["--assert-goal"]);
  assert.match(help.reach.options["--assert-goal"], /--save/);
  assert.equal(help.diff.options["--assert-goal"], undefined);
  assert.equal(help.coverage.options["--assert-goal"], undefined);
  assert.match(failure([
    "reach", "@gate", "--goal", '{"kind":"event","name":"Success"}', "--assert-goal",
  ]), /--save/);
  failure(["diff", "@gate", "@gate-next", "--assert-goal"]);
  failure(["coverage", "@gate", "--assert-goal"]);
});

test("reach --assert-goal writes nothing when the goal is absent or not reached", t => {
  const dir = directory(t);
  const control = boardFile(dir, "control.riv");
  const missing = join(dir, "missing.json");
  const report = json([
    "reach", control, "--goal", '{"kind":"event","name":"Success"}',
    "--depth", "2", "--assert-goal", "--save", missing,
  ], 1);
  assert.equal(report.status, "not-found");
  assert.equal(report.saved, null);
  assert.equal(existsSync(missing), false);

  const existing = join(dir, "existing.json");
  writeFileSync(existing, "keep\n");
  const kept = json([
    "reach", control, "--goal", '{"kind":"event","name":"Success"}',
    "--depth", "2", "--assert-goal", "--save", existing,
  ], 1);
  assert.equal(kept.saved, null);
  assert.equal(readFileSync(existing, "utf8"), "keep\n");

  const noGoal = join(dir, "no-goal.json");
  assert.match(failure(["reach", "@gate", "--assert-goal", "--save", noGoal]), /--goal/);
  assert.equal(existsSync(noGoal), false);
});
