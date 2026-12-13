// Exercise the public host adapter on every pinned .riv. This is a load and
// frame smoke test, independent of reference pixels and C++ assertion ports.
import assert from "node:assert/strict";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { corpus, revision } from "../test/upstream/snapshot.mjs";
import { Movie } from "../web/runtime.mjs";

const reference = JSON.parse(readFileSync(new URL("../test/upstream/native-catalog.json", import.meta.url)));
assert.equal(reference.revision, revision, "Reference and fixtures must use the same revision");

function checkFrame(picture) {
  for (const draw of picture.draws) {
    const { a, b, c, d, x, y } = draw.transform;
    assert.ok([a, b, c, d, x, y, draw.opacity].every(Number.isFinite), "Nonfinite transform or opacity");
    for (const path of draw.paths) {
      for (const segment of path.segments) {
        assert.ok(segment.every(Number.isFinite), "Nonfinite path coordinate");
      }
    }
  }
  for (const bone of picture.bones) {
    assert.ok([bone.x, bone.y, bone.tip_x, bone.tip_y].every(Number.isFinite), "Nonfinite bone");
  }
}

function inspect(doc) {
  const boards = doc.info.boards;
  const warnings = new Set();
  let machines = 0, supportedMachines = 0;
  for (const b of boards) {
    for (const warning of b.warnings) warnings.add(warning);
    for (const machine of b.machines) {
      machines++;
      if (machine.unsupported) warnings.add("SM:" + machine.unsupported);
      else supportedMachines++;
    }
  }
  const board = boards[0];
  const index = board.machines.findIndex((m) => !m.unsupported);
  doc.select(0, index < 0 && board.timelines.length ? 0 : -1, index);
  // No external resource loading, script execution or URL event handling.
  const first = doc.picture();
  const second = doc.picture(.123);
  checkFrame(first);
  checkFrame(second);
  return {
    status: "loaded",
    boards: boards.length,
    machines,
    supportedMachines,
    firstDraws: first.draws.length,
    warnings: [...warnings].sort(),
  };
}

const results = [];
const failures = [];
for (const suite of corpus()) {
  const rows = [];
  for (const file of suite.files) {
    try {
      const bytes = suite.read(file);
      if (reference.suites[suite.name].malformed.includes(file)) {
        assert.throws(() => new Movie(bytes), /invalid blend mode/i, "Expected a malformed file rejection");
        rows.push({ file, status: "rejected-as-expected" });
        continue;
      }
      const doc = new Movie(bytes);
      try {
        rows.push({ file, ...inspect(doc) });
      } finally {
        doc.dispose();
      }
    } catch (error) {
      rows.push({ file, status: "unexpected-error", reason: error.message });
      failures.push(suite.name + "/" + file + " " + error.message);
    }
  }
  const count = (pred) => rows.filter(pred).length;
  const summary = {
    files: rows.length,
    loaded: count((x) => x.status === "loaded"),
    rejectedAsExpected: count((x) => x.status === "rejected-as-expected"),
    withInitialDraws: count((x) => x.firstDraws > 0),
    withoutWarnings: count((x) => x.warnings?.length === 0),
    errors: count((x) => x.status === "unexpected-error"),
  };
  console.log(suite.name, JSON.stringify(summary));
  results.push({ suite: suite.name, summary, rows });
}
const directory = new URL("../_build/reports/", import.meta.url);
mkdirSync(directory, { recursive: true });
writeFileSync(new URL("corpus.json", directory), JSON.stringify({ revision, results }, null, 2) + "\n");
if (failures.length) throw Error(failures.join("\n"));
