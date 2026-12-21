import assert from "node:assert/strict";
import test from "node:test";
import { createBackend, replay } from "../packages/lab/session.mjs";
import { explore, sweep } from "../packages/lab/explore.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { load } from "./upstream/snapshot.mjs";

const official = await nodeOfficial();
const two = data => Promise.all(["official", "moonbit"].map(r => createBackend(r, data, { official })));

test("bounded search derives three states and every pointer and semantic edge from the file", async () => {
  const trace = { version: 1, steps: [], watch: [{ path: "mode", kind: "enum" }] };
  for (const engine of await two(skyBytes())) {
    const report = await explore(engine, trace);
    assert.deepEqual(report.limitedBy, []);
    assert.deepEqual(report.states.map(s => s.state.values.mode), ["Dawn", "Day", "Night"]);
    assert.equal(report.edges.length, 18);
    assert.ok(report.edges.every(e => e.selected));
    assert.equal(report.edges.filter(e => e.change).length, 12);
    for (const state of report.states) {
      const session = await replay(engine, { ...trace, steps: state.steps });
      try { assert.deepEqual(session.driver.read().values, state.state.values); }
      finally { session.dispose(); }
    }
    const limited = await explore(engine, trace, { budget: 2, maxStates: 1 });
    assert.equal(limited.edges.length, 2);
    assert.ok(limited.limitedBy.includes("budget"));
  }
});

test("exploration can also exercise authored boolean inputs and coordinates without a tree", async () => {
  const engine = await createBackend("moonbit", load("light_switch.riv"));
  const report = await explore(engine, { version: 1, steps: [] }, { grid: 1 });
  assert.deepEqual(report.states.map(s => s.state.inputs), [[1], [0]]);
  assert.ok(report.edges.some(e => e.via === "input" && e.change));
  assert.ok(report.edges.some(e => e.via === "grid"));
  await assert.rejects(explore(engine, { version: 1, steps: [] }, { budget: 1e6 }), /budget/);
});

test("each temporal sample has its own clock, a common physical point and a replayable trace", async () => {
  const [a, b] = await two(pulseBytes());
  const trace = { version: 1, watch: [{ path: "lastPressed", kind: "string" }], steps: [] };
  const target = { label: "Pulse", role: 1 };
  const { samples } = await sweep(a, b, trace, target, { start: 1480, end: 1520, interval: 10 });
  assert.deepEqual(samples.map(x => x.ms), [1480, 1490, 1500, 1510, 1520]);
  assert.equal(samples[0].left.lastPressed, "pulse");
  assert.equal(samples[2].width, 0);
  assert.equal(samples[2].right.lastPressed, "none");
  assert.equal(samples[4].right.lastPressed, "pulse");
  for (const sample of samples) {
    const instance = await replay(b, { ...trace, steps: sample.steps });
    try { assert.deepEqual(instance.driver.read().values, sample.right); }
    finally { instance.dispose(); }
  }
  const control = await sweep(a, a, trace, target, { start: 1490, end: 1510, interval: 10 });
  assert.ok(control.samples.every(s => !s.change));
  await assert.rejects(sweep(a, b, trace, target, { end: 999999 }), /samples/);
});

test("semantic probes can still select a zero-area button", async () => {
  const [a, b] = await two(pulseBytes());
  const trace = { version: 1, watch: [{ path: "lastPressed", kind: "string" }], steps: [] };
  const target = { label: "Pulse" };
  const { samples: [sample] } = await sweep(a, b, trace, target, { via: "semantic", start: 1500, end: 1500 });
  assert.equal(sample.width, 0);
  assert.equal(sample.left.lastPressed, "pulse");
  assert.equal(sample.change, null);
  assert.equal(sample.steps[1].op, "act");
  await assert.rejects(sweep(a, b, trace, target, { via: "semantic", hold: 16 }), /hold/);
});
