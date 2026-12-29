import assert from "node:assert/strict";
import test from "node:test";
import { CompileError } from "../packages/aot/source.mjs";
import { Board } from "../tools/artboards/format.mjs";
import {
  classificationOf, coverageReport, exitCodeFor, parseFailure, reasonOf,
} from "../tools/check-aot-coverage.mjs";

function suiteOf(files) {
  return [{
    name: "synthetic",
    files: files.map(({ file }) => file),
    read(file) {
      const entry = files.find(item => item.file === file);
      if (!entry) throw Error("Unknown synthetic file " + file);
      return entry.bytes;
    },
  }];
}

function rectBoard() {
  const b = new Board("Ok", 120, 60);
  b.rect(0, 60, 30, 40, 20, 0, "FFCC22");
  return b.bytes();
}

function unsupportedRecordBoard() {
  const b = new Board("Record", 120, 60);
  b.rect(0, 60, 30, 40, 20, 0, "FFCC22");
  b.add(163);
  return b.bytes();
}

function unsupportedPropertyBoard() {
  const b = new Board("Property", 160, 100);
  b.add(28, { 5: 0, 60: 1, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  b.oval(0, 20, 15, 40, 30, "55FF55");
  return b.bytes();
}

function sizeLimitBoard() {
  const b = new Board("Limit", 120, 60);
  const name = "x".repeat(4096);
  for (let i = 0; i < 256; i++) b.add(2, { 4: name, 5: 0 });
  b.rect(0, 60, 30, 40, 20, 0, "FFCC22");
  return b.bytes();
}

function modeAlternateBoard() {
  const b = new Board("Mode", 120, 60);
  const stroke = b.path(0, "00FF00", [[5, 10], [25, 10]], 2);
  const trim = b.trim(stroke, 0, 1);
  b.clip("Trimmed", 60, [[trim, 115, [[0, 1.5]]]], 0);
  return b.bytes();
}

function multiClipRejectedBoard() {
  const b = new Board("Clips", 120, 60);
  b.rect(0, 60, 30, 40, 20, 0, "FFCC22");
  b.clip("One", 60, [], 0);
  b.clip("Two", 60, [], 0);
  b.add(163);
  return b.bytes();
}

test("failure details and classification retain record, property and unexpected errors", () => {
  const record = parseFailure("unsupported record 435 ViewModel");
  assert.deepEqual(record.record, { id: 435, name: "ViewModel" });
  assert.equal(reasonOf(record), "ViewModel");
  const property = parseFailure("unsupported property 60 on CubicEaseInterpolator");
  assert.deepEqual(property.property, { key: 60, owner: "CubicEaseInterpolator" });
  assert.equal(reasonOf(property), "CubicEaseInterpolator property 60");
  const animated = parseFailure("unsupported animated property 13 on component 7");
  assert.deepEqual(animated.property, { key: 13, owner: "component 7" });
  assert.deepEqual(parseFailure("unsupported animated target property 18").property,
    { key: 18, owner: "control target" });
  assert.deepEqual(parseFailure("unsupported Solo child 3").record, { id: 3 });
  assert.deepEqual(parseFailure("unsupported string control component 92").record, { id: 92 });
  assert.deepEqual(parseFailure("unsupported binding record 446").record, { id: 446 });
  assert.deepEqual(parseFailure("unsupported Solo option opacity").property,
    { key: 18, owner: "Solo option" });
  assert.deepEqual(parseFailure("unsupported FontAsset").record, { name: "FontAsset" });
  assert.equal(parseFailure("unsupported machine: ScriptedInterpolator").record, undefined);
  assert.equal(parseFailure("unsupported machine").record, undefined);
  assert.equal(parseFailure("unsupported layout").record, undefined);
  assert.equal(classificationOf(new CompileError("file exceeds 1 MiB")).category, "resource-limit");
  assert.equal(classificationOf(new CompileError("record limit exceeded")).category, "resource-limit");
  assert.equal(classificationOf(new CompileError("unsupported record 9 Text")).category,
    "unsupported-feature");
  const deliberate = classificationOf(new CompileError("record outside artboard"));
  assert.deepEqual([deliberate.category, deliberate.unexpected], ["unsupported-feature", false]);
  const unexpected = classificationOf(new Error("internal failure"));
  assert.deepEqual([unexpected.category, unexpected.unexpected], ["compiler-error", true]);
});

test("coverage report separates load, unsupported, limits, exceptions and generation", () => {
  const files = [
    { file: "malformed.riv", bytes: new Uint8Array([1, 2, 3]) },
    { file: "record.riv", bytes: unsupportedRecordBoard() },
    { file: "property.riv", bytes: unsupportedPropertyBoard() },
    { file: "limit.riv", bytes: sizeLimitBoard() },
    { file: "ok.riv", bytes: rectBoard() },
  ];
  const report = coverageReport({ suiteList: suiteOf(files), revisionId: "synthetic-pin" });
  assert.equal(report.revision, "synthetic-pin");
  assert.equal(report.selection.board, 0);
  assert.deepEqual(report.totals, {
    files: 5, loadFailures: 1, loaded: 4, success: 1, rejected: 3, unexpectedErrors: 0,
  });
  assert.deepEqual(report.counts, {
    "load-failure": 1, "unsupported-feature": 2, "resource-limit": 1,
    "compiler-error": 0, success: 1,
  });
  const byFile = Object.fromEntries(report.files.map(row => [row.file, row]));
  assert.equal(byFile["malformed.riv"].status, "load-failure");
  assert.equal(byFile["malformed.riv"].alternateMode, null);
  assert.deepEqual(byFile["record.riv"].firstFailure.record, { id: 163, name: "CubicInterpolatorComponent" });
  assert.equal(byFile["record.riv"].category, "unsupported-feature");
  assert.deepEqual(byFile["property.riv"].firstFailure.property,
    { key: 60, owner: "CubicEaseInterpolator" });
  assert.equal(byFile["limit.riv"].category, "resource-limit");
  assert.equal(byFile["limit.riv"].firstFailure.message, "file exceeds 1 MiB");
  assert.equal(byFile["ok.riv"].status, "success");
  assert.equal(byFile["ok.riv"].firstFailure, null);
  assert.equal(report.firstReasons.reduce((n, row) => n + row.count, 0), 3);
  assert.equal(exitCodeFor(report), 0);
  const text = JSON.stringify(report);
  assert.ok(!text.includes(process.cwd()), "report must not contain absolute paths");
  assert.ok(!/\bms\b|durationMs|elapsed/i.test(text), "report must not contain timing fields");
  const again = coverageReport({ suiteList: suiteOf(files), revisionId: "synthetic-pin" });
  assert.equal(JSON.stringify(again), text);
});

test("coverage probes same-board alternatives with a concrete success and a negative", () => {
  const positive = coverageReport({
    suiteList: suiteOf([{ file: "trim.riv", bytes: modeAlternateBoard() }]),
    revisionId: "synthetic-pin",
  });
  const [row] = positive.files;
  assert.equal(row.status, "rejected");
  assert.match(row.firstFailure.message, /animated trim end outside/);
  assert.deepEqual(row.alternateMode, {
    status: "compiled", mode: { board: 0, static: true }, checked: 1, available: 1, truncated: false,
  });
  const negativeBytes = multiClipRejectedBoard();
  const negative = coverageReport({
    suiteList: suiteOf([{ file: "clips.riv", bytes: negativeBytes }]),
    revisionId: "synthetic-pin",
  });
  const [negativeRow] = negative.files;
  assert.deepEqual(negativeRow.alternateMode, {
    status: "rejected", checked: 2, available: 2, truncated: false,
  });
  // A truncated probe reports unknown instead of claiming every mode failed.
  const truncated = coverageReport({
    suiteList: suiteOf([{ file: "clips.riv", bytes: negativeBytes }]),
    revisionId: "synthetic-pin",
    alternateLimit: 1,
  });
  assert.deepEqual(truncated.files[0].alternateMode, {
    status: "unknown", checked: 1, available: 2, truncated: true,
  });
});

test("unexpected compiler exceptions are signalled, not converted to refusals", () => {
  const bytes = rectBoard();
  const report = coverageReport({
    suiteList: suiteOf([{ file: "boom.riv", bytes }]),
    revisionId: "synthetic-pin",
    generateFn() { throw new TypeError("synthetic compiler failure"); },
  });
  const [row] = report.files;
  assert.equal(row.category, "compiler-error");
  assert.equal(row.unexpected, true);
  assert.deepEqual(row.firstFailure, { message: "synthetic compiler failure" });
  assert.deepEqual(row.alternateMode, { status: "not-checked" });
  assert.equal(report.totals.unexpectedErrors, 1);
  assert.equal(report.counts["compiler-error"], 1);
  assert.equal(exitCodeFor(report), 1);
  assert.equal(report.firstReasons.length, 1);
});
