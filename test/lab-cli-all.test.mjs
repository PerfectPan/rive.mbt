import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { gateBoard } from "../tools/artboards/gate.mjs";
import { directory, failure, json } from "./lab-cli.mjs";

function save(dir, name, bytes) {
  const path = join(dir, name);
  writeFileSync(path, bytes);
  return path;
}

function pixelBoard(name, color) {
  const board = new Board(name, 160, 100);
  board.rect(0, 48, 40, 32, 20, 0, color);
  return board;
}

function twoCheckoutBoards(secondThreshold) {
  return packBoards([
    gateBoard(0.75, { name: "First" }),
    gateBoard(secondThreshold, { name: "Checkout" }),
  ]);
}

test("diff --all finds a board-1 difference and leaves the single diff unchanged", t => {
  const dir = directory(t);
  const left = save(dir, "left.riv", twoCheckoutBoards(0.75));
  const right = save(dir, "right.riv", twoCheckoutBoards(0.90));

  const single = json(["diff", left, right, "--depth", "2", "--budget", "64"], 0);
  assert.equal(single.status, "no-difference");
  assert.equal(Object.hasOwn(single, "all"), false);
  assert.equal(Object.hasOwn(single, "cases"), false);

  const args = ["diff", left, right, "--all", "--depth", "2", "--budget", "64"];
  const report = json(args, 1);
  assert.equal(report.all, true);
  assert.equal(report.status, "different");
  assert.equal(report.cases.length, 2);
  const [control, changed] = report.cases;
  assert.deepEqual(
    [control.board, control.boardName, control.machine, control.machineName, control.clip, control.clipName],
    [0, "First", 0, "Checkout", -1, null],
  );
  assert.equal(control.status, "no-difference");
  assert.deepEqual(
    [changed.board, changed.boardName, changed.machine, changed.machineName, changed.clip, changed.clipName],
    [1, "Checkout", 0, "Checkout", -1, null],
  );
  assert.equal(changed.status, "different");
  assert.equal(changed.first.field, "events");
  assert.deepEqual(changed.first.left, ["Success"]);
  assert.deepEqual(changed.first.right, []);
  assert.equal(changed.reduced.trace.sha256, report.sha256);
  assert.equal(changed.peerTrace.sha256, report.candidateSha256);
  assert.deepEqual(
    [changed.reduced.trace.board, changed.reduced.trace.machine, changed.reduced.trace.clip],
    [1, 0, -1],
  );
  assert.ok(changed.reduced.trace.steps.length > 0);
  assert.equal(Object.hasOwn(changed, "coverage"), false);
  assert.equal(Object.hasOwn(changed, "attemptsByKind"), false);
  for (const [key, value] of Object.entries({
    selections: 2, tested: 2, noDifference: 1, different: 1,
    inconclusive: 0, incomparable: 0, untested: 0, failed: 0,
  })) {
    assert.equal(report.counts[key], value, key);
  }
  assert.ok(report.counts.attempts > 0);
  assert.ok(report.counts.reductions > 0);
  assert.equal(report.budget.limit, 512);
  assert.equal(report.budget.used, 512 - report.budget.remaining);
  assert.ok(report.budget.used <= report.budget.limit);

  const repeat = json(args, 1);
  assert.equal(repeat.status, report.status);
  assert.deepEqual(repeat.cases.map(c => [c.board, c.machine, c.status]),
    [[0, 0, "no-difference"], [1, 0, "different"]]);
  assert.deepEqual(repeat.cases[1].reduced.trace, changed.reduced.trace);
  assert.deepEqual(repeat.budget, report.budget);

  const witness = join(dir, "left-witness.json"), peer = join(dir, "right-witness.json");
  writeFileSync(witness, JSON.stringify(changed.reduced.trace));
  writeFileSync(peer, JSON.stringify(changed.peerTrace));
  const leftReplay = json(["replay", left, witness]);
  assert.equal(leftReplay.position, changed.reduced.trace.steps.length);
  assert.deepEqual(leftReplay.snapshot.events, changed.first.left);
  const rightReplay = json(["replay", right, peer]);
  assert.equal(rightReplay.position, changed.peerTrace.steps.length);
  assert.deepEqual(rightReplay.snapshot.events, changed.first.right);
  assert.match(failure(["replay", right, witness]), /SHA-256/);
  assert.match(failure(["replay", left, peer]), /SHA-256/);
});

test("all mode keeps official event timing and side-bound replayable witnesses", t => {
  const dir = directory(t);
  const report = json(["diff", "@gate", "@gate-next", "--all", "--runtime", "official"], 1);
  assert.equal(report.all, true);
  assert.equal(report.status, "different");
  const [item] = report.cases;
  assert.equal(item.status, "different");
  assert.deepEqual(item.first.left, ["Success"]);
  assert.deepEqual(item.first.right, []);
  assert.ok(item.reduced.trace.steps.some(step => step.op === "advance"));
  assert.equal(item.reduced.trace.sha256, report.sha256);
  assert.equal(item.peerTrace.sha256, report.candidateSha256);
  const left = join(dir, "official-left.json"), right = join(dir, "official-right.json");
  writeFileSync(left, JSON.stringify(item.reduced.trace));
  writeFileSync(right, JSON.stringify(item.peerTrace));
  const leftReplay = json(["replay", "@gate", left, "--runtime", "official"]);
  assert.equal(leftReplay.position, item.reduced.trace.steps.length);
  assert.deepEqual(leftReplay.snapshot.events, item.first.left);
  const rightReplay = json(["replay", "@gate-next", right, "--runtime", "official"]);
  assert.equal(rightReplay.position, item.peerTrace.steps.length);
  assert.deepEqual(rightReplay.snapshot.events, item.first.right);
  assert.match(failure(["replay", "@gate-next", left, "--runtime", "official"]), /SHA-256/);
});

test("all mode enumerates static boards, clips and every named machine in file order", t => {
  const dir = directory(t);
  const bytes = packBoards([
    pixelBoard("Still", "FF0000"),
    gateBoard(0.75, { name: "Clips", machines: [] }),
    gateBoard(0.75, { name: "Machines", machines: ["Alpha", "Beta"] }),
  ]);
  const path = save(dir, "selections.riv", bytes);
  const args = ["diff", path, path, "--all", "--depth", "0", "--budget", "1"];
  const report = json(args, 0);
  assert.equal(report.status, "no-difference");
  assert.equal(report.cases.length, 5);
  assert.deepEqual(report.cases.map(c => [
    c.board, c.boardName, c.machine, c.machineName, c.clip, c.clipName, c.status,
  ]), [
    [0, "Still", -1, null, -1, null, "no-difference"],
    [1, "Clips", -1, null, 0, "Pending", "no-difference"],
    [1, "Clips", -1, null, 1, "Paid", "no-difference"],
    [2, "Machines", 0, "Alpha", -1, null, "no-difference"],
    [2, "Machines", 1, "Beta", -1, null, "no-difference"],
  ]);
  assert.equal(report.counts.noDifference, 5);
  assert.equal(report.counts.tested, 5);
  assert.equal(report.budget.used, 5);
  for (const item of report.cases) {
    assert.equal(Object.hasOwn(item, "coverage"), false);
    assert.equal(Object.hasOwn(item, "attemptsByKind"), false);
  }
  assert.deepEqual(json(args, 0).cases, report.cases);
});

test("selection and input mismatches report the affected index and both observed values", t => {
  const dir = directory(t);
  const renamed = json(["diff",
    save(dir, "renamed-left.riv", packBoards([
      gateBoard(0.75, { name: "First" }), gateBoard(0.75, { name: "Left" }),
    ])),
    save(dir, "renamed-right.riv", packBoards([
      gateBoard(0.75, { name: "First" }), gateBoard(0.75, { name: "Right" }),
    ])),
    "--all", "--depth", "0",
  ], 2);
  assert.equal(renamed.status, "inconclusive");
  assert.equal(renamed.counts.incomparable, 1);
  const boardMismatch = renamed.cases.find(item => item.status === "incomparable");
  assert.equal(boardMismatch.board, 1);
  assert.equal(Object.hasOwn(boardMismatch, "field"), false);
  assert.deepEqual(boardMismatch.mismatch, {
    field: "board", reason: "renamed", index: 1, left: "Left", right: "Right",
  });

  const missingMachine = json(["diff",
    save(dir, "two-machines.riv", gateBoard(0.75, { name: "Two", machines: ["A", "B"] }).bytes()),
    save(dir, "one-machine.riv", gateBoard(0.75, { name: "Two", machines: ["A"] }).bytes()),
    "--all", "--depth", "0",
  ], 2);
  assert.equal(missingMachine.status, "inconclusive");
  const missing = missingMachine.cases.find(item => item.status === "incomparable");
  assert.deepEqual([missing.machine, missing.machineName], [1, "B"]);
  assert.deepEqual(missing.mismatch, {
    field: "machine", reason: "missing", index: 1, missing: "right", left: "B", right: null,
  });

  const extraBoard = json(["diff",
    save(dir, "one-board.riv", packBoards([gateBoard(0.75, { name: "Only" })])),
    save(dir, "extra-board.riv", packBoards([
      gateBoard(0.75, { name: "Only" }), gateBoard(0.75, { name: "Extra" }),
    ])),
    "--all", "--depth", "0",
  ], 2);
  assert.deepEqual(extraBoard.cases.find(item => item.status === "incomparable").mismatch, {
    field: "board", reason: "missing", index: 1, missing: "left", left: null, right: "Extra",
  });

  const machineRenamed = json(["diff",
    save(dir, "machines-left.riv", gateBoard(0.75, { name: "Machines", machines: ["First", "Second"] }).bytes()),
    save(dir, "machines-right.riv", gateBoard(0.75, { name: "Machines", machines: ["First", "Third"] }).bytes()),
    "--all", "--depth", "0",
  ], 2);
  const renamedMachine = machineRenamed.cases.find(item => item.status === "incomparable");
  assert.deepEqual([renamedMachine.machine, renamedMachine.machineName], [1, "Second"]);
  assert.deepEqual(renamedMachine.mismatch, {
    field: "machine", reason: "renamed", index: 1, left: "Second", right: "Third",
  });

  const staticFile = save(dir, "static-mixed.riv", packBoards([pixelBoard("Shared", "FF0000")]));
  const clipFile = save(dir, "clip-mixed.riv",
    gateBoard(0.75, { name: "Shared", width: 160, machines: [] }).bytes());
  const staticFirst = json(["diff", staticFile, clipFile, "--all", "--depth", "0"], 2);
  const clipFirst = json(["diff", clipFile, staticFile, "--all", "--depth", "0"], 2);
  assert.deepEqual(
    staticFirst.cases.find(item => item.status === "incomparable" && item.mismatch.field === "static").mismatch,
    { field: "static", reason: "missing", index: 0, missing: "right", left: null, right: null },
  );
  assert.deepEqual(
    clipFirst.cases.find(item => item.status === "incomparable" && item.mismatch.field === "static").mismatch,
    { field: "static", reason: "missing", index: 0, missing: "left", left: null, right: null },
  );

  const inputFile = save(dir, "input-mismatch.riv",
    gateBoard(0.75, { name: "Checkout", progress: "progress" }).bytes());
  const inputPeer = save(dir, "input-mismatch-peer.riv",
    gateBoard(0.75, { name: "Checkout", progress: "score" }).bytes());
  const inputMismatch = json([
    "diff", inputFile, inputPeer, "--all", "--depth", "0", "--total-budget", "1",
  ], 2);
  assert.equal(inputMismatch.status, "inconclusive");
  assert.equal(inputMismatch.counts.incomparable, 1);
  assert.equal(inputMismatch.counts.tested, 0);
  assert.equal(inputMismatch.budget.used, 1);
  assert.deepEqual(inputMismatch.cases[0].mismatch, {
    field: "inputs", reason: "renamed", index: 0,
    left: { name: "progress", kind: "number" },
    right: { name: "score", kind: "number" },
    message: "Incompatible input names, kinds or order",
  });

  const sizeMismatch = json(["diff",
    save(dir, "wide.riv", gateBoard(0.75, { name: "Same", width: 320 }).bytes()),
    save(dir, "narrow.riv", gateBoard(0.75, { name: "Same", width: 300 }).bytes()),
    "--all", "--depth", "0",
  ], 2);
  assert.deepEqual(sizeMismatch.cases[0].mismatch, {
    field: "dimensions", reason: "incompatible", index: null,
    left: { width: 320, height: 160 }, right: { width: 300, height: 160 },
    message: "Incompatible artboard dimensions",
  });
});

test("mixed differences and incompatibilities keep exit 2 and retain the difference evidence", t => {
  const dir = directory(t);
  const left = save(dir, "mixed-left.riv", packBoards([
    gateBoard(0.75, { name: "Diff" }), gateBoard(0.75, { name: "Mismatch" }),
  ]));
  const right = save(dir, "mixed-right.riv", packBoards([
    gateBoard(0.90, { name: "Diff" }), gateBoard(0.75, { name: "Other" }),
  ]));
  const report = json(["diff", left, right, "--all", "--depth", "2", "--budget", "64"], 2);
  assert.equal(report.status, "inconclusive");
  assert.equal(report.counts.different, 1);
  assert.equal(report.counts.incomparable, 1);
  assert.deepEqual(report.cases.map(c => [c.boardName, c.status]),
    [["Diff", "different"], ["Mismatch", "incomparable"]]);
  const [diffCase, mismatch] = report.cases;
  assert.equal(diffCase.first.field, "events");
  assert.equal(diffCase.reduced.trace.sha256, report.sha256);
  assert.equal(diffCase.peerTrace.sha256, report.candidateSha256);
  assert.deepEqual(mismatch.mismatch, {
    field: "board", reason: "renamed", index: 1, left: "Mismatch", right: "Other",
  });
});

test("all mode applies SDK preflight to assets that reach the official runtime", t => {
  const dir = directory(t);
  const unsafe = new Board("Unsafe", 160, 100);
  unsafe.add(529, {});
  const path = save(dir, "unsafe.riv", unsafe.bytes());
  assert.match(failure(["diff", path, path, "--all", "--runtime", "official"]),
    /official runtime|Script|Shader|Unknown Rive type/);
  assert.match(failure(["diff", path, path, "--all", "--against", "official"]),
    /official runtime|Script|Shader|Unknown Rive type/);
});

test("all mode bounds aggregate probes, truncates cleanly and never overruns the budget", t => {
  const dir = directory(t);
  const path = save(dir, "four.riv", packBoards(
    Array.from({ length: 4 }, (_, i) => pixelBoard("Board" + i, "FF0000")),
  ));
  const limited = json([
    "diff", path, path, "--all", "--depth", "0", "--total-budget", "2",
  ], 2);
  assert.equal(limited.status, "inconclusive");
  assert.deepEqual(limited.budget, { limit: 2, used: 2, remaining: 0 });
  assert.deepEqual(limited.counts, {
    selections: 4, tested: 2, noDifference: 2, different: 0,
    inconclusive: 0, incomparable: 0, untested: 2, failed: 0, attempts: 0, reductions: 0,
  });
  assert.ok(limited.limitedBy.includes("total-budget"));
  assert.deepEqual(limited.cases.map(c => [c.boardName, c.status]),
    [["Board0", "no-difference"], ["Board1", "no-difference"], ["Board2", "untested"], ["Board3", "untested"]]);
  assert.equal(limited.cases[2].reason, "total-budget");

  const one = json([
    "diff", "@gate", "@gate-next", "--all", "--depth", "2", "--total-budget", "1",
  ], 2);
  assert.equal(one.status, "inconclusive");
  assert.deepEqual(one.budget, { limit: 1, used: 1, remaining: 0 });
  assert.ok(one.limitedBy.includes("total-budget"));
  assert.equal(one.cases[0].status, "inconclusive");
  assert.equal(Object.hasOwn(one.cases[0], "reduced"), false);

  const two = json([
    "diff", "@gate", "@gate-next", "--all", "--depth", "2", "--total-budget", "2",
  ], 2);
  assert.deepEqual(two.budget, { limit: 2, used: 2, remaining: 0 });
  assert.equal(two.status, "inconclusive");

  const seventeen = json([
    "diff", "@gate", "@gate-next", "--all", "--runtime", "official", "--total-budget", "17",
  ], 2);
  assert.deepEqual(seventeen.budget, { limit: 17, used: 17, remaining: 0 });
  assert.equal(seventeen.status, "inconclusive");
  assert.ok(seventeen.limitedBy.includes("total-budget"));
  assert.equal(seventeen.cases[0].status, "inconclusive");
  assert.equal(Object.hasOwn(seventeen.cases[0], "reduced"), false);
  assert.equal(Object.hasOwn(seventeen.cases[0], "first"), false);

  const perCase = json([
    "diff", "@gate", "@gate-next", "--all", "--depth", "1", "--budget", "1",
  ], 2);
  assert.equal(perCase.cases[0].status, "inconclusive");
  assert.ok(perCase.cases[0].limitedBy.includes("budget"));
  assert.ok(perCase.budget.used <= perCase.budget.limit);
});

test("all mode localizes pixel differences per selection and keeps compact evidence", t => {
  const dir = directory(t);
  const left = save(dir, "pixels-left.riv", packBoards([
    pixelBoard("Stable", "FF0000"), pixelBoard("Changed", "FF0000"),
  ]));
  const right = save(dir, "pixels-right.riv", packBoards([
    pixelBoard("Stable", "FF0000"), pixelBoard("Changed", "0000FF"),
  ]));
  const report = json(["diff", left, right, "--all", "--pixels", "--depth", "0"], 1);
  assert.equal(report.status, "different");
  assert.equal(report.cases[0].status, "no-difference");
  const changed = report.cases[1];
  assert.equal(changed.status, "different");
  assert.equal(changed.first.field, "frame");
  assert.equal(changed.pixels.width, 160);
  assert.equal(changed.pixels.height, 100);
  assert.equal(changed.pixels.changedPixels, 640);
  assert.equal(changed.reduced.trace.sha256, report.sha256);
  assert.equal(changed.peerTrace.sha256, report.candidateSha256);
});

test("all mode rejects conflicting selection and record flags with clear help", t => {
  const dir = directory(t);
  const trace = join(dir, "trace.json");
  writeFileSync(trace, JSON.stringify({ version: 1, steps: [] }));
  const help = json(["--help"]);
  assert.ok(help.diff.options["--all"]);
  assert.ok(help.diff.options["--total-budget"]);
  assert.match(help.diff.notes, /limitedBy/);
  assert.match(help.diff.notes, /precedence/i);
  assert.match(json(["diff", "--help"]).diff.notes, /total-budget/);
  for (const args of [
    ["diff", "@gate", "@gate-next", "--all", "--board", "0"],
    ["diff", "@gate", "@gate-next", "--all", "--machine", "0"],
    ["diff", "@gate", "@gate-next", "--all", "--clip", "0"],
    ["diff", "@gate", "@gate-next", "--all", "--watch", "mode:enum"],
    ["diff", "@gate", "@gate-next", "--all", "--save", join(dir, "w.json")],
    ["diff", "@gate", "@gate-next", "--all", "--save-peer", join(dir, "p.json")],
    ["diff", "@gate", "@gate-next", "--all", trace],
    ["diff", "@gate", "@gate-next", "--total-budget", "10"],
    ["diff", "@gate", "@gate-next", "--all", "--total-budget", "0"],
    ["diff", "@gate", "@gate-next", "--all", "--total-budget", "4097"],
    ["diff", "@gate", "@gate-next", "--all", "--total-budget", "1.5"],
    ["diff", "@gate", "--all"],
    ["coverage", "@gate", "--all"],
  ]) {
    failure(args);
  }
  assert.equal(existsSync(join(dir, "w.json")), false);
  assert.equal(readFileSync(trace, "utf8"), JSON.stringify({ version: 1, steps: [] }));
});
