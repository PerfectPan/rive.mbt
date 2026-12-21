import assert from "node:assert/strict";
import test from "node:test";
import { createBackend, replay } from "../packages/lab/session.mjs";
import { compare } from "../packages/lab/compare.mjs";
import { locate, selectorFor } from "../packages/lab/selector.mjs";
import { MAX_STEPS, parseTrace } from "../packages/lab/trace.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { load } from "./upstream/snapshot.mjs";

const R = await nodeOfficial();
const engine = (name, bytes) => createBackend(name, bytes, { official: R });
const advance = seconds => ({ op: "advance", seconds });
const tap = label => ({ op: "act", target: { role: 12, label } });
const sky = {
  version: 1, watch: [{ path: "mode", kind: "enum" }],
  steps: [tap("Day"), advance(0), tap("Night"), advance(0)],
};

test("the same recording can branch at a logical step and switch runtimes", async t => {
  const bytes = skyBytes();
  const a = await engine("moonbit", bytes), b = await engine("official", bytes);
  bytes.fill(0);
  const live = await replay(a, sky);
  t.after(() => live.dispose());
  const trace = live.trace();
  assert.equal(trace.sha256, b.sha256);
  const fork = await replay(b, trace, { until: 2 });
  t.after(() => fork.dispose());
  assert.equal(fork.driver.read().values.mode, "Day");
  const read = fork.driver.read();
  assert.equal(fork.record({ op: "observe" }), null);
  assert.deepEqual(fork.driver.read(), read);
  fork.record(tap("Dawn"));
  fork.record(advance(0));
  fork.record({ op: "expect", kind: "selected", target: { label: "Dawn" }, equals: true });
  assert.equal(fork.driver.read().values.mode, "Dawn");
  assert.equal(live.driver.read().values.mode, "Night");
  assert.deepEqual(live.trace(), trace);
  const saved = fork.trace();
  saved.steps.pop();
  assert.equal(fork.trace().steps.length, 6);
  assert.equal((await compare(a, b, trace)).equal, true);
  assert.equal((await compare(a, b, fork.trace(), { bounds: .02 })).equal, true);
  assert.equal((await compare(a, b, trace, { everyStep: true })).first.index, 1);
  await assert.rejects(replay(b, { ...trace, sha256: "0".repeat(64) }), /SHA-256/);
  await assert.rejects(replay(a, trace, { until: 99 }), /position/);
  await assert.rejects(replay(a, { ...trace, steps: [tap("Lost")] }), /Step 1.*Missing/);
});

test("typed input and focus replay without a semantic tree", async t => {
  const bytes = load("text_input_tray.riv");
  const plan = {
    version: 1, board: 3,
    watch: ["first", "second"].map(path => ({ path, kind: "string" })),
    steps: [
      { op: "focusNext" }, { op: "expect", kind: "focus", equals: true },
      { op: "text", text: "Moon 🌙" }, { op: "key", key: 259 }, { op: "text", text: "汉" },
      advance(.016), { op: "focusNext" }, { op: "text", text: "Hello" }, advance(0),
      { op: "expect", kind: "value", path: "first", equals: "Moon 汉" },
    ],
  };
  for (const runtime of ["moonbit", "official"]) {
    const session = await replay(await engine(runtime, bytes), plan);
    t.after(() => session.dispose());
    const snapshot = session.driver.read();
    assert.deepEqual(snapshot.nodes, []);
    assert.deepEqual(snapshot.values, { first: "Moon 汉", second: "Hello" });
    assert.throws(() => session.record({ op: "expect", kind: "focus", equals: false }), /Expected/);
    assert.equal(session.trace().steps.length, plan.steps.length);
  }
});

test("a removed semantic handle cannot address a returning node; its selector can", async t => {
  const bytes = load("semantic/nested_collapse.riv");
  for (const runtime of ["moonbit", "official"]) {
    const session = await replay(await engine(runtime, bytes), { version: 1, steps: [] });
    t.after(() => session.dispose());
    const nodes = session.driver.read().nodes;
    const node = locate(nodes, { label: "Outer" });
    const target = selectorFor(nodes, node);
    for (const equals of [false, true]) {
      session.record({ op: "act", target: { label: "Hide or show" } });
      session.record(advance(0));
      session.record({ op: "expect", kind: "visible", target, equals });
    }
    assert.throws(() => session.driver.do({ op: "act", key: node.key, action: "tap" }), /stale/);
    assert.notEqual(locate(session.driver.read().nodes, target).key, node.key);
  }
});

test("repeated labels require enough ancestry or an explicit occurrence", () => {
  const group = (key, label) => ({ key, role: 9, label, parentKey: null });
  const item = (key, parentKey) => ({ key, parentKey, label: "Edit", role: 1 });
  const nodes = [group("a", "First"), item("1", "a"), group("b", "Second"), item("2", "b"), item("3", "b")];
  assert.throws(() => locate(nodes, { label: "Edit" }), /Ambiguous/);
  for (const n of nodes) assert.equal(locate(nodes, selectorFor(nodes, n)), n);
  assert.equal(selectorFor(nodes, nodes.at(-1)).occurrence, 1);
});

test("a reduction must keep the original immediate report and reproduce from scratch", async () => {
  const bytes = load("click_event.riv");
  const a = await engine("moonbit", bytes), b = await engine("official", bytes);
  const plan = { version: 1, steps: [
    advance(.1), { op: "pointerMove", x: 5, y: 5 }, advance(.2),
    { op: "pointerDown", x: 75, y: 75 }, { op: "pointerUp", x: 75, y: 75 },
    advance(0),
  ] };
  assert.equal((await compare(a, b, plan)).equal, true);
  const muted = {
    runtime: "no-events",
    async open(config) {
      const d = await b.open(config);
      return { ...d, read() { return { ...d.read(), events: [] }; } };
    },
  };
  const { first, reduced } = await compare(a, muted, plan, { shrink: true });
  assert.equal(first.index, 5);
  assert.equal(first.field, "events");
  assert.deepEqual(first.left, ["ev"]);
  assert.deepEqual(first.right, []);
  assert.equal(reduced.minimal, true);
  assert.deepEqual(reduced.trace.steps.map(s => s.op), ["pointerDown", "pointerUp"]);
  assert.equal(reduced.first.index, 2);
  const limited = await compare(a, muted, plan, { shrink: true, budget: 1 });
  assert.equal(limited.reduced.minimal, false);
  assert.equal(limited.reduced.attempts, 1);
});

test("strict trace validation rejects invalid input before any backends run", () => {
  for (const bad of [
    { version: 2 }, { source: "x" }, { clip: 0, machine: 0 },
    { steps: [{ op: "advance", seconds: -1 }] },
    { steps: [{ op: "pointerUp", x: 0, y: NaN }] },
    { steps: [{ op: "text", text: "a".repeat(4097) }] },
    { steps: [{ op: "input", index: 1, value: Infinity }] },
    { steps: [{ op: "set", kind: "boolean", path: "on", value: 1 }] },
    { steps: [{ op: "act", key: "obsolete", target: { label: "Test" } }] },
    { steps: [{ op: "unknown" }] },
    { watch: [...sky.watch, ...sky.watch] },
    { steps: Array(MAX_STEPS + 1).fill(advance(.1)) },
  ]) assert.throws(() => parseTrace({ ...sky, ...bad }), TypeError);
  assert.equal(parseTrace({ version: 1, clip: 0, steps: [] }).machine, -1);
});

test("the same numeric assertion covers a Web SDK Float32 without conflating other values", async () => {
  const field = { path: "num_condition", kind: "number" };
  const trace = { version: 1, watch: [field], steps: [
    { op: "set", ...field, value: .1 },
    { op: "expect", kind: "value", path: field.path, equals: .1 },
  ] };
  const bytes = load("viewmodel_based_condition.riv");
  const a = await engine("moonbit", bytes), b = await engine("official", bytes);
  assert.equal((await compare(a, b, trace)).equal, true);
  for (const equals of [false, "0.1", .10000025]) {
    const steps = [trace.steps[0], { ...trace.steps[1], equals }];
    await assert.rejects(replay(b, { ...trace, steps }), /Expected/);
  }
});

test("shrinking cannot move a discrepancy to an identically named control on another page", async () => {
  const fixture = mark => ({
    runtime: mark ? "marked" : "plain",
    open() {
      let page = "A", selected = false;
      return {
        do(step) {
          if (step.op === "set") page = step.value;
          if (step.op === "advance") selected = mark;
        },
        read() {
          return {
            inputs: [], values: {}, focus: false, events: [],
            nodes: [
              { key: "p", parentKey: null, role: 9, label: page, stateFlags: 0, traitFlags: 0 },
              { key: "e", parentKey: "p", role: 12, label: "Edit", stateFlags: selected ? 2 : 0, traitFlags: 2 },
            ],
          };
        },
        dispose() {},
      };
    },
  });
  const change = { op: "set", path: "page", kind: "string", value: "B" };
  const input = { version: 1, steps: [{ op: "observe" }, change, advance(0)] };
  const result = await compare(fixture(false), fixture(true), input, { shrink: true });
  assert.deepEqual(result.reduced.trace.steps, [change, advance(0)]);
});

test("a named focus request targets a row without sending it a tap", async t => {
  const bytes = load("semantic/semantic_list_scroll_focus_fixed.riv");
  const target = { role: 11, label: "Element 5" };
  const trace = { version: 1, steps: [
    { op: "focus", target }, advance(.016),
    { op: "expect", kind: "focused", target, equals: true },
  ] };
  const a = await engine("moonbit", bytes), b = await engine("official", bytes);
  assert.equal((await compare(a, b, trace)).equal, true);
  const live = await replay(a, trace);
  t.after(() => live.dispose());
  const item = locate(live.driver.read().nodes, target);
  assert.deepEqual(item.actions, []);
  assert.throws(() => live.record({ op: "act", target }), /Unavailable/);
});
