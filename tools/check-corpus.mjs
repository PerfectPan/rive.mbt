// Exercise the public host adapter on every pinned .riv. This is a load and
// frame smoke test, independent of reference pixels and C++ assertion ports.
import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { corpus, revision } from "../test/upstream/snapshot.mjs";
import { Movie } from "../web/runtime.mjs";

const unsupported = new Map([
  ["nested artboard cycle detected", ["nested_artboard_cycle.riv"]],
  ["nested artboard reference out of range", [
    "bindable_artboard_nesty.riv",
    "data_binding_test_3.riv",
    "databind_external_artboard_main.riv",
    "entry.riv",
    "library_with_text_and_image.riv",
    "magic_alley_db_reduced_export.riv",
    "quiet_hosting_rows.riv",
    "stateful_artboard_swap.riv",
    "text_opacity_modifier.riv",
  ]],
  ["invalid blend animation", ["joel_v3.riv", "rewards_demo.riv"]],
  ["invalid artboard count", ["layout/matrix/matrix.riv", "layout/matrix/matrix_font.riv"]],
  ["invalid artboard size", [
    "library_export_animation_test.riv",
    "library_export_state_machine_test.riv",
    "reset_phase.riv",
  ]],
  ["请选择 8 MiB 以内的 .riv 文件", ["text_vertical_trim_test.riv"]],
].flatMap(([reason, files]) => files.map((file) => [file, reason])));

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

function inspect(data, file, group) {
  let doc;
  try {
    doc = new Movie(data);
  } catch (e) {
    const reason = e.message.replace(/^.*?FAILED: /, "");
    if (e.constructor === Error && group === "unit_tests" && unsupported.get(file) === reason) {
      return { status: "unsupported", reason };
    }
    throw e;
  }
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
      rows.push({ file, ...inspect(suite.read(file), file, suite.name) });
    } catch (error) {
      rows.push({ file, status: "unexpected-error", reason: error.message });
      failures.push(suite.name + "/" + file + " " + error.message);
    }
  }
  if (suite.name === "unit_tests") {
    for (const [file, reason] of unsupported) {
      const row = rows.find((r) => r.file === file);
      if (row?.status === "loaded" || !row) {
        failures.push("Recheck the obsolete exception for " + file + " (" + reason + ")");
      }
    }
  }
  const count = (pred) => rows.filter(pred).length;
  const summary = {
    files: rows.length,
    loaded: count((x) => x.status === "loaded"),
    withInitialDraws: count((x) => x.firstDraws > 0),
    withoutWarnings: count((x) => x.warnings?.length === 0),
    unsupported: count((x) => x.status === "unsupported"),
    errors: count((x) => x.status === "unexpected-error"),
  };
  console.log(suite.name, JSON.stringify(summary));
  results.push({ suite: suite.name, summary, rows });
}
const directory = new URL("../_build/reports/", import.meta.url);
mkdirSync(directory, { recursive: true });
writeFileSync(new URL("corpus.json", directory), JSON.stringify({ revision, results }, null, 2) + "\n");
if (failures.length) throw Error(failures.join("\n"));
