// Check import behavior against the native reference, then exercise every
// artboard and playback mode. Rendering comparisons run separately.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { corpus, revision } from "../test/upstream/snapshot.mjs";
import { Movie } from "../packages/host/runtime.mjs";

const reference = JSON.parse(readFileSync(new URL("../test/upstream/native-catalog.json", import.meta.url)));
assert.equal(reference.revision, revision, "Reference and fixtures must use the same revision");

function describe(board) {
  const animations = board.timelines.map((t) => t.name);
  const machines = board.machines.map((m) => m.name);
  // File::import synthesizes a machine for static boards. Preserve the raw
  // authored lists in the public API and normalize only for this comparison.
  if (!animations.length && !machines.length) machines.push("Auto Generated State Machine");
  return [board.name, Math.fround(board.width), Math.fround(board.height), animations, machines];
}

function checkPaths(paths) {
  for (const path of paths) {
    for (const segment of path.segments) {
      assert.ok(segment.every(Number.isFinite), "Invalid path coordinate");
    }
  }
}

function checkTransform({ a, b, c, d, x, y }) {
  assert.ok([a, b, c, d, x, y].every(Number.isFinite), "Invalid transform");
}

function checkPaints(paints) {
  for (const paint of paints) {
    if (paint.feather !== undefined) {
      const { strength, offset_x, offset_y, inner, local_offset } = paint.feather;
      assert.ok([strength, offset_x, offset_y].every(Number.isFinite) && strength >= 0, "Invalid feather");
      assert.equal(typeof local_offset, "boolean");
      assert.equal(typeof inner, "boolean");
      if (inner) assert.equal(paint.width, 0, "A stroke has no interior");
    }
    if (paint.stroke_transform !== undefined) {
      assert.ok(paint.width > 0 && Array.isArray(paint.paths), "Missing artboard-space stroke geometry");
      checkTransform(paint.stroke_transform);
    }
    if (paint.paths) checkPaths(paint.paths);
    assert.ok([paint.width, paint.opacity, ...paint.axis].every(Number.isFinite), "Invalid paint");
    assert.ok(paint.stops.every(s => Number.isFinite(s.offset)), "Invalid color stop");
  }
}

function checkText(text) {
  assert.ok([text.origin_x, text.origin_y, text.width, text.height, text.paragraph_spacing]
    .every(Number.isFinite), "Invalid text layout");
  for (const group of text.modifiers?.groups ?? []) {
    if (group.variations === undefined) continue;
    assert.ok(group.variations.length > 0, "Empty variation group");
    for (const { tag, value } of group.variations) {
      assert.ok(tag.length === 4 && Number.isFinite(value), "Invalid font variation");
    }
  }
  for (const style of text.styles) {
    assert.ok([style.font_size, style.line_height, style.letter_spacing, style.font_weight, style.font_slant]
      .every(Number.isFinite), "Invalid text metrics");
    assert.ok(style.axes.every(axis => Number.isFinite(axis.value)), "Invalid font axis");
    checkPaints(style.paints);
    if (style.background) checkPaints(style.background.paints);
    for (const decoration of style.decorations) checkPaints(decoration.paints);
  }
  for (const paragraph of text.paragraphs) {
    for (const line of paragraph.lines) {
      for (const { style } of line.segments) {
        assert.ok(Number.isInteger(style) && style >= 0 && style < text.styles.length,
          `Invalid text style index ${style} for ${text.styles.length} styles`);
      }
    }
  }
}

function checkDraws(draws) {
  for (const draw of draws) {
    checkTransform(draw.transform);
    assert.ok(Number.isFinite(draw.opacity), "Invalid opacity");
    checkPaths(draw.paths);
    for (const mask of draw.masks) checkPaths(mask.paths);
    checkPaints(draw.paints);
    if (draw.text) checkText(draw.text);
    if (draw.surface) checkDraws(draw.surface.draws);
    const mesh = draw.image?.mesh;
    if (mesh) {
      assert.equal(mesh.positions.length, mesh.uvs.length);
      assert.equal(mesh.triangles.length % 3, 0);
      for (const point of mesh.positions) assert.ok(point.every(Number.isFinite), "Invalid mesh vertex");
      for (const uv of mesh.uvs) assert.ok(uv.every(Number.isFinite), "Invalid texture coordinate");
      assert.ok(mesh.triangles.every((v) => Number.isInteger(v) && v >= 0 && v < mesh.positions.length));
    }
  }
}

function checkFrame(picture, board, machine) {
  const clipCount = board.timelines.length;
  const layers = machine?.layers ?? (clipCount ? 1 : 0);
  assert.equal(picture.inputs.length, machine?.inputs.length ?? 0, "Wrong input count");
  for (const values of [picture.clips, picture.frames, picture.rates]) {
    assert.equal(values.length, layers, "Wrong playback layer count");
  }
  const validClip = (n) => Number.isInteger(n) && n >= 0 && n < clipCount;
  assert.ok(picture.clips.every((n) => n === -1 || validClip(n)), "Invalid active clip");
  for (const values of [picture.frames, picture.rates, picture.inputs]) {
    assert.ok(values.every(Number.isFinite), "Invalid playback value");
  }
  for (const c of picture.contributions) {
    assert.ok(validClip(c.clip) && Number.isFinite(c.weight) && Number.isFinite(c.frame), "Invalid blend source");
  }
  checkDraws(picture.draws);
  for (const bone of picture.bones) {
    assert.ok([bone.x, bone.y, bone.tip_x, bone.tip_y].every(Number.isFinite), "Invalid bone");
  }
  for (const box of picture.layouts) {
    assert.ok([box.x, box.y, box.width, box.height].every(Number.isFinite), "Invalid layout box");
  }
}

function checkSemanticTree(nodes) {
  const seen = new Set();
  for (const node of nodes) {
    assert.ok(node.key && !seen.has(node.key), "Duplicate or empty semantic key");
    assert.ok(node.parent_key === "" || seen.has(node.parent_key), "Missing semantic parent");
    assert.ok([node.x, node.y, node.width, node.height].every(Number.isFinite), "Invalid semantic bounds");
    assert.ok(node.width >= 0 && node.height >= 0, "Negative semantic size");
    seen.add(node.key);
  }
}

function checkFocus(doc) {
  const bounds = doc.focusBounds();
  if (!doc.hasFocus()) {
    assert.equal(bounds, null, "Unfocused machine retained bounds");
    return;
  }
  assert.ok(doc.hasFocusNodes(), "Focus without a focus tree");
  if (bounds === null) return;
  assert.ok(bounds.length === 4 && bounds.every(Number.isFinite), "Invalid focus bounds");
  assert.ok(bounds[0] <= bounds[2] && bounds[1] <= bounds[3], "Inverted focus bounds");
}

function checkReadback(doc, frame) {
  const queued = doc.events();
  const nodes = doc.semanticNodes();
  checkSemanticTree(nodes);
  checkFocus(doc);
  assert.deepEqual(doc.picture(), frame, "Inspection changed the playback frame");
  assert.deepEqual(doc.semanticNodes(), nodes, "Inspection changed the semantic tree");
  assert.deepEqual(doc.events(), queued, "Inspection changed the event queue");
}

function inspect(doc) {
  const unavailable = [];
  const boards = doc.info.boards;
  const warnings = new Set();
  let machines = 0, supportedMachines = 0, timelines = 0, frames = 0, firstDraws = 0;
  for (const [index, board] of boards.entries()) {
    for (const warning of board.warnings) warnings.add(warning);
    const initial = board.machines.findIndex((m) => !m.unsupported);
    function testMode(clip, machine) {
      try {
        doc.select(index, clip, machine);
        if (machine >= 0) checkSemanticTree(doc.semanticNodes());
        // Observation, a zero-duration state transition and a timed advance
        // take distinct paths through the runtime.
        for (const dt of [undefined, 0, 0.123]) {
          const frame = doc.picture(dt);
          checkFrame(frame, board, board.machines[machine]);
          if (machine >= 0) {
            if (dt > 0) checkReadback(doc, frame);
            else checkFocus(doc);
          }
          frames++;
          if (index === 0 && dt === undefined && machine === initial &&
              clip === (initial < 0 && board.timelines.length ? 0 : -1)) {
            firstDraws = frame.draws.length;
          }
        }
      } catch (e) {
        throw new Error(`board ${index}, clip ${clip}, machine ${machine}: ${e.message}`, { cause: e });
      }
    }
    testMode(-1, -1);
    for (const clip of board.timelines.keys()) {
      testMode(clip, -1);
      timelines++;
    }
    for (const [i, machine] of board.machines.entries()) {
      machines++;
      if (machine.unsupported) {
        unavailable.push([index, i, machine.unsupported]);
        warnings.add("SM:" + machine.unsupported);
        assert.throws(() => doc.select(index, -1, i), /unsupported state machine/);
        assert.equal(doc.board, board);
      } else {
        testMode(-1, i);
        supportedMachines++;
      }
    }
  }
  return {
    status: "loaded", boards: boards.length, timelines, machines, supportedMachines,
    frames, firstDraws, unavailable, warnings: [...warnings].sort(),
  };
}

const directory = new URL("../_build/reports/", import.meta.url);
mkdirSync(directory, { recursive: true });
const results = [];
const failures = [];
for (const suite of corpus()) {
  const expected = reference.suites[suite.name];
  const catalog = [];
  const rows = [];
  for (const file of suite.files) {
    try {
      const bytes = suite.read(file);
      if (expected.malformed.includes(file)) {
        assert.throws(() => new Movie(bytes), /invalid blend mode/i, "Expected a malformed file rejection");
        catalog.push([file, null]);
        rows.push({ file, status: "rejected-as-expected" });
        continue;
      }
      const doc = new Movie(bytes);
      try {
        catalog.push([file, doc.info.boards.map(describe)]);
        rows.push({ file, ...inspect(doc) });
      } finally {
        doc.dispose();
      }
    } catch (error) {
      rows.push({ file, status: "unexpected-error", reason: error.message });
      failures.push(suite.name + "/" + file + " " + error.message);
    }
  }
  const json = JSON.stringify(catalog);
  writeFileSync(new URL("moonbit-" + suite.name + ".json", directory), json);
  const matches = createHash("sha256").update(json).digest("hex") === expected.sha256;
  if (!matches) failures.push(suite.name + " import metadata differs from the native catalog");
  const count = (pred) => rows.filter(pred).length;
  const sum = (field) => rows.reduce((n, row) => n + (row[field] ?? 0), 0);
  const summary = {
    files: rows.length,
    loaded: count((x) => x.status === "loaded"),
    rejectedAsExpected: count((x) => x.status === "rejected-as-expected"),
    metadataMatches: matches,
    boards: sum("boards"),
    timelines: sum("timelines"),
    supportedMachines: sum("supportedMachines"),
    unsupportedMachines: sum("machines") - sum("supportedMachines"),
    frames: sum("frames"),
    withInitialDraws: count((x) => x.firstDraws > 0),
    withoutWarnings: count((x) => x.warnings?.length === 0),
    errors: count((x) => x.status === "unexpected-error"),
  };
  console.log(suite.name, JSON.stringify(summary));
  results.push({ suite: suite.name, summary, rows });
}
writeFileSync(new URL("corpus.json", directory), JSON.stringify({ revision, results }, null, 2) + "\n");
if (failures.length) throw Error(failures.join("\n"));

// A rejection must not silently remove a machine from the playback tests.
// The list records limitations of this player, separate from native validity.
const known = JSON.parse(readFileSync(new URL("../test/upstream/unsupported-machines.json", import.meta.url)));
const observed = results.flatMap(({ suite, rows }) =>
  rows.flatMap((row) => (row.unavailable ?? []).map((reason) => [suite, row.file, ...reason]))
);
assert.deepEqual(observed, known, "Unexpected change in state machine availability");
