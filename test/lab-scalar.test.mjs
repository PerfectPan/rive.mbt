import assert from "node:assert/strict";
import test from "node:test";
import { compare } from "../packages/lab/compare.mjs";
import { createBackend, replay } from "../packages/lab/session.mjs";
import {
  argbToCss,
  assetDigest,
  cssToArgb,
  isColorCss,
  parseStep,
  parseTrace,
  sameValue,
} from "../packages/lab/trace.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { load } from "./upstream/snapshot.mjs";

const R = await nodeOfficial();
const engine = (runtime, bytes, options = {}) =>
  createBackend(runtime, bytes, { official: R, ...options });
const zero = { op: "advance", seconds: 0 };

test("color traces use exact canonical CSS and reject noncanonical values", () => {
  const field = { path: "col", kind: "color" };
  for (const value of ["#00000000", "#00000001", "#11223380", "#ffffffff"]) {
    assert.equal(isColorCss(value), true);
    assert.equal(parseStep({ op: "set", ...field, value }).value, value);
    const trace = parseTrace({
      version: 1, watch: [field],
      steps: [
        { op: "set", ...field, value },
        { op: "expect", kind: "value", path: field.path, equals: value },
      ],
    });
    assert.equal(trace.steps[1].equals, value);
  }
  for (const value of ["#00000000", "#00000001", "#11223380", "#ffffffff"]) {
    assert.equal(argbToCss(cssToArgb(value)), value);
  }
  assert.equal(argbToCss(0xff101566), "#101566ff");
  assert.equal(argbToCss(0x8044aa22), "#44aa2280");
  assert.equal(argbToCss(0x01000000), "#00000001");
  assert.equal(argbToCss(0), "#00000000");
  assert.equal(argbToCss(1), "#00000100");
  assert.equal(argbToCss(0xffffffff), "#ffffffff");
  assert.equal(cssToArgb("#44aa2280"), 0x8044aa22);
  assert.equal(cssToArgb("#00000001"), 0x01000000);
  assert.equal(cssToArgb("#ffffffff"), 0xffffffff);
  for (const value of [-1, 0x100000000, 1.5, NaN, Infinity, "0", null, undefined]) {
    assert.throws(() => argbToCss(value), RangeError);
  }
  for (const value of [
    "#FF0000FF", "#ff0000", "#fff", "#ff0000fff", "#gg0000ff", 0xff0000ff, null, undefined,
  ]) {
    assert.equal(isColorCss(value), false);
    assert.throws(() => cssToArgb(value), RangeError);
  }
  for (const value of ["#FF0000FF", "#ff0000", "#fff", "#ff0000fff", 0xff0000ff]) {
    assert.throws(() => parseStep({ op: "set", ...field, value }), TypeError);
  }
  for (const equals of ["#FF0000FF", "#ff0000", 0xff0000ff, true]) {
    assert.throws(() => parseTrace({
      version: 1, watch: [field],
      steps: [{ op: "expect", kind: "value", path: field.path, equals }],
    }), TypeError);
  }
  assert.equal(sameValue("#11223380", "#11223380"), true);
  assert.equal(sameValue("#11223380", "#11223381"), false);
  assert.equal(sameValue("#11223380", "#11223480"), false);
  assert.equal(sameValue("#11223380", 0x80112233), false);
});

test("direct color replay keeps exact low bits across all three runtimes", async t => {
  const bytes = load("scripted_color.riv");
  const sha256 = await assetDigest(bytes);
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const field = { path: "colorProp", kind: "color" };
  const set = value => ({ op: "set", ...field, value });
  const expect = value => ({ op: "expect", kind: "value", path: field.path, equals: value });
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [field],
    steps: [
      expect("#101566ff"),
      set("#445566ff"), zero, expect("#445566ff"),
      set("#00000000"), zero, expect("#00000000"),
      set("#00000001"), zero, expect("#00000001"),
      set("#ffaa1180"), zero, expect("#ffaa1180"),
      set("#11223380"), zero, expect("#11223380"),
      set("#11223381"), zero, expect("#11223381"),
      set("#11223480"), zero, expect("#11223480"),
      set("#ffffffff"), zero, expect("#ffffffff"),
    ],
  };
  const backends = {
    moonbit: await engine("moonbit", bytes),
    official: await engine("official", bytes),
    aot: await engine("aot", bytes, { compiled: { module, sha256 } }),
  };
  for (const [runtime, backend] of Object.entries(backends)) {
    const session = await replay(backend, trace);
    t.after(() => session.dispose());
    assert.equal(session.driver.read().values.colorProp, "#ffffffff", runtime);
    assert.throws(
      () => session.record({ op: "set", kind: "color", path: "missing", value: "#00000000" }),
      /missing/,
      runtime,
    );
    assert.throws(
      () => session.record({ op: "set", kind: "number", path: field.path, value: 1 }),
      /colorProp/,
      runtime,
    );
    assert.throws(
      () => session.record({ op: "set", kind: "color", path: field.path, value: "#FFAA1180" }),
      TypeError,
      runtime,
    );
    assert.throws(
      () => session.driver.do({ op: "set", kind: "color", path: field.path, value: "#FFAA1180" }),
      RangeError,
      runtime,
    );
    const before = session.trace().steps.length;
    session.record(set("#ffffff00"));
    assert.equal(session.trace().steps.length, before + 1, runtime);
    assert.equal(session.driver.read().values.colorProp, "#ffffff00", runtime);
    assert.equal(session.trace().steps.at(-1).op, "set", runtime);

    const left = await replay(backend, trace, { until: 2 });
    const right = await replay(backend, trace, { until: 2 });
    try {
      assert.equal(left.driver.read().values.colorProp, "#445566ff", runtime);
      left.record(set("#11223381"));
      assert.equal(left.driver.read().values.colorProp, "#11223381", runtime);
      assert.equal(right.driver.read().values.colorProp, "#445566ff", runtime);
    } finally {
      left.dispose();
      right.dispose();
    }
  }
  const comparisonTrace = structuredClone(trace);
  for (const peer of ["official", "aot"]) {
    assert.equal((await compare(backends.moonbit, backends[peer], comparisonTrace)).equal, true, peer);
  }
  assert.equal((await compare(backends.official, backends.aot, comparisonTrace)).equal, true);

  const disposed = await replay(backends.aot, comparisonTrace);
  disposed.dispose();
  disposed.dispose();
  for (const call of [
    () => disposed.driver.read(),
    () => disposed.driver.do(zero),
    () => disposed.driver.draw(),
  ]) {
    assert.throws(call, /disposed/);
  }
});

test("collapsable color and Solo number controls replay across all three runtimes", async t => {
  const bytes = load("collapsable_data_binding.riv");
  const sha256 = await assetDigest(bytes);
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const color = { path: "col", kind: "color" };
  const number = { path: "soloIndex", kind: "number" };
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [color, number],
    steps: [
      { op: "expect", kind: "value", path: "col", equals: "#000000ff" },
      { op: "expect", kind: "value", path: "soloIndex", equals: 0 },
      { op: "set", ...color, value: "#44aa2280" }, zero,
      { op: "expect", kind: "value", path: "col", equals: "#44aa2280" },
      { op: "set", ...number, value: 1 }, zero,
      { op: "expect", kind: "value", path: "soloIndex", equals: 1 },
      { op: "set", ...color, value: "#00000001" }, zero,
      { op: "expect", kind: "value", path: "col", equals: "#00000001" },
      { op: "set", ...number, value: 0 }, zero,
      { op: "expect", kind: "value", path: "soloIndex", equals: 0 },
    ],
  };
  const backends = {
    moonbit: await engine("moonbit", bytes),
    official: await engine("official", bytes),
    aot: await engine("aot", bytes, { compiled: { module, sha256 } }),
  };
  for (const [runtime, backend] of Object.entries(backends)) {
    const session = await replay(backend, trace);
    t.after(() => session.dispose());
    assert.deepEqual(session.driver.read().values, {
      col: "#00000001", soloIndex: 0,
    }, runtime);
    assert.throws(
      () => session.record({ op: "set", kind: "color", path: "soloIndex", value: "#000000ff" }),
      /soloIndex/,
      runtime,
    );
    assert.throws(
      () => session.record({ op: "set", kind: "number", path: "col", value: 0 }),
      /col/,
      runtime,
    );
  }
  const compiled = await backends.aot.open(parseTrace(trace));
  try {
    assert.deepEqual(compiled.colorPaths, ["col"]);
    assert.deepEqual(compiled.numberPaths, ["soloIndex"]);
    assert.deepEqual(compiled.numberOptions, { soloIndex: 2 });
    assert.ok(compiled.capabilities.includes("set"));
  } finally {
    compiled.dispose();
  }
  const comparisonTrace = structuredClone(trace);
  for (const peer of ["official", "aot"]) {
    assert.equal((await compare(backends.moonbit, backends[peer], comparisonTrace)).equal, true, peer);
  }
  assert.equal((await compare(backends.official, backends.aot, comparisonTrace)).equal, true);
});
