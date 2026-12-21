// Fixed pixel comparisons against the official Canvas runtime. The upstream
// fixtures live outside the player and never enter the browser bundle.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { load } from "../test/upstream/snapshot.mjs";
import { compare, official } from "../test/reference.mjs";
import { Movie } from "../packages/host/runtime.mjs";

const hash = JSON.parse(readFileSync(new URL("../test/upstream-hashes.json", import.meta.url)));
const dir = process.argv[2];

function sweep(values) {
  return values.map((v) => ({ dt: .115, input: v == null ? undefined : [0, v] }));
}
const scenarios = {
  trim_path_linear: [{ clip: 0 }],
  advance_blend_mode: [{ board: 2, clip: 0 }, { board: 3, clip: 1 }, {
    board: 3,
    machine: 0,
    steps: sweep([null, 0, 70, 34, 100, 2]),
  }],
  animation_reset_cases: [{ clip: 5 }, { board: 1, clip: 1 }, {
    machine: 0,
    steps: [{}, { dt: .22, input: [2, 1] }, { dt: .1, input: [3, 60] }, { dt: .1, input: [1, 1] }, {
      dt: .1,
      input: [3, 100],
    }, { dt: .18, input: [0, 1] }],
  }],
  ball_test: [{ board: 0, clip: 0 }, { board: 1, clip: 0 }, { board: 2, clip: 0 }, { board: 3, clip: 0 }],
  blend_test: [{ clip: 1 }, { clip: 2 }, { clip: 3 }, {
    machine: 0,
    steps: sweep([null, 0, 35, 60, 80, 35, 40, 85]),
  }, { machine: 1, steps: sweep([null, 0, 35, 60, 80, 35, 40, 85, 0, 60, 90, 40, 5, 90]) }],
  circle_clips: [{ clip: 0 }],
  complex_ik_dependency: [{}],
  fix_rectangle: [{ clip: 0 }],
  light_switch: [{ machine: 0 }],
  multiple_state_machines: [{ machine: 0 }, { machine: 1 }],
  nested_artboard_opacity: [{ steps: [{}] }],
  nested_artboard_origin_override_test: [{ board: 0, machine: 0 }],
  nested_artboard_quantize_and_speed: [{
    board: 2,
    machine: 0,
    steps: [{}, { dt: .086 }, { dt: .086 }, { dt: .16 }, { dt: .25 }, { dt: .4 }],
  }],
  oneshotblend: [{ clip: 0 }, { clip: 1 }, {
    machine: 0,
    steps: sweep([null, null, 0, 23, 50, 95, 100, 130, -20]),
  }],
  shapetest: [{}],
  state_machine_transition: [{ clip: 0 }, { clip: 1 }],
  state_machine_triggers: [{ clip: 0 }],
  two_bone_ik: [{ clip: 0 }],
};
for (const [name, configs] of Object.entries(scenarios)) {
  assert.ok(Object.hasOwn(hash, name), `Unpinned rendering scenario: ${name}.riv`);
  assert.ok(configs.length > 0, `No rendering scenarios for ${name}.riv`);
}
const R = await official();
let artboards = 0, comparedFiles = 0, frames = 0, worst = 0, largest = 0;
for (const [name, digest] of Object.entries(hash)) {
  const file = name + ".riv";
  const data = dir ? readFileSync(join(dir, file)) : load(file);
  assert.equal(createHash("sha256").update(data).digest("hex"), digest, file);
  const m = new Movie(data);
  const source = await R.load(new Uint8Array(data), undefined, false);
  assert.equal(m.info.boards.length, source.artboardCount(), file);
  for (const [i, b] of m.info.boards.entries()) {
    const reference = source.artboardByIndex(i);
    assert.equal(b.name, reference.name, file);
    assert.equal(b.timelines.length, reference.animationCount(), file);
    assert.equal(b.machines.length || (b.timelines.length ? 0 : 1), reference.stateMachineCount(), file);
    reference.delete();
    artboards++;
  }
  source.delete();
  const before = frames;
  for (const config of scenarios[name] || []) {
    const steps = config.steps ?? [{}, { dt: .16 }, { dt: .1 }, { dt: .22 }, { dt: .55 }];
    assert.ok(steps.length > 0, `Empty rendering scenario for ${file}`);
    if (name === "light_switch") steps[2].input = [0, 0];
    const result = await compare(data, { ...config, steps });
    assert.equal(result.length, steps.length, `Missing rendered frames for ${file}`);
    for (const [i, s] of result.entries()) {
      assert.ok(s.mean < .12 && s.fraction < .003, JSON.stringify({ file, ...config, i, ...s }));
      worst = Math.max(s.mean, worst);
      largest = Math.max(s.fraction, largest);
      frames++;
    }
  }
  if (name === "light_switch") {
    m.select(0, -1, 0);
    assert.deepEqual(m.picture().inputs, [1]);
    assert.ok(m.pointer(1, 2));
    assert.deepEqual(m.picture(.25).inputs, [0]);
    assert.deepEqual(m.picture().clips, [0]);
  }
  if (frames > before) comparedFiles++;
  console.log(file, frames > before ? "metadata + selected frames" : "metadata only");
}
assert.ok(comparedFiles >= 18 && frames >= 180, `Reduced rendering coverage: ${comparedFiles} files, ${frames} frames`);
console.log(
  JSON.stringify({
    files: Object.keys(hash).length,
    artboards,
    comparedFiles,
    frames,
    meanMax: worst,
    above8Max: largest,
  }),
);
