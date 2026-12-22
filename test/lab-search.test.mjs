import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { checkpoint, difference } from "../packages/lab/compare.mjs";
import { explore } from "../packages/lab/explore.mjs";
import { numericProbes } from "../packages/lab/numbers.mjs";
import { search } from "../packages/lab/search.mjs";
import { observation, replay } from "../packages/lab/session.mjs";
import { locate } from "../packages/lab/selector.mjs";
import { MAX_STEPS } from "../packages/lab/trace.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { backend as engine } from "../tools/lab/backend.mjs";

function snapshot(overrides = {}) {
  return {
    nodes: [], focus: false, values: {}, events: [], inputs: [], ...overrides,
  };
}

function fakeBackend({
  runtime = "fake", sha256 = "a".repeat(64), width = 100, height = 100,
  inputs = [], capabilities = ["advance", "input", "act"],
  create = () => ({}), doStep = () => null, read = () => snapshot(),
}) {
  const stats = { opened: 0, disposed: 0, active: 0 };
  return {
    runtime, sha256, stats,
    async open() {
      stats.opened++;
      stats.active++;
      const state = create();
      let disposed = false;
      return {
        width, height, inputs, capabilities,
        read() { return read(state); },
        do(step) { return doStep(state, step); },
        dispose() {
          if (disposed) return;
          disposed = true;
          stats.disposed++;
          stats.active--;
        },
      };
    },
  };
}

function buttons(...labels) {
  return labels.map((label, i) => ({
    key: "b" + i, parentKey: null, role: 1, label,
    stateFlags: 0, traitFlags: 2, actions: ["tap"],
    x: 0, y: 0, width: 20, height: 20,
  }));
}

const gateLow = () => gateBytes(0.75);
const gateHigh = () => gateBytes(0.9);
const skyTrace = () => ({
  version: 1, watch: [{ path: "mode", kind: "enum" }], steps: [],
});
const radioBytes = () => new Uint8Array(readFileSync(new URL("../examples/radio.riv", import.meta.url)));

test("numeric boundaries expose gate thresholds, radio blend positions and Float32 neighbors", async () => {
  for (const runtime of ["moonbit", "official"]) {
    const low = await engine(runtime, gateLow());
    const high = await engine(runtime, gateHigh());
    const lowReport = await low.boundaries({ board: 0, machine: 0 });
    assert.deepEqual(lowReport.entries.map(({ input, value, kind }) => ({ input, value, kind })), [
      { input: 0, value: 0.75, kind: "condition" },
    ]);
    assert.equal(lowReport.truncated, false);
    const highReport = await high.boundaries({ board: 0, machine: 0 });
    assert.equal(highReport.entries[0].value, Math.fround(0.9));
  }
  const gate = await engine("moonbit", gateLow());
  const inputs = [
    { name: "progress", kind: "number", initial: 0 },
    { name: "submit", kind: "trigger", initial: 0 },
  ];
  const probes = await numericProbes([gate], { board: 0, machine: 0 }, inputs);
  const gateCandidates = probes.numbers.get(0);
  assert.ok(gateCandidates.has(Math.fround(0.75)));
  assert.ok(gateCandidates.has(0.75 - 2 ** -24));
  assert.ok(gateCandidates.has(0.75 + 2 ** -24));
  assert.ok(probes.hints.some(source => source.entries.some(entry =>
    entry.kind === "condition" && entry.value === Math.fround(0.75))));
  const radio = await engine("moonbit", radioBytes());
  const boundaries = await radio.boundaries({ board: 0, machine: 0 });
  assert.deepEqual(
    boundaries.entries.map(({ input, value, kind }) => ({ input, value, kind })),
    [
      { input: 0, value: 88, kind: "blend" },
      { input: 0, value: 98, kind: "blend" },
      { input: 0, value: 108, kind: "blend" },
    ],
  );
  const coverage = await search(radio, { version: 1, steps: [] }, {
    depth: 1, budget: 20, numbers: [{ index: 0, value: 93 }],
  });
  assert.equal(coverage.status, "sampled");
  const input = coverage.coverage.inputs.find(slot => slot.name === "MHz");
  assert.equal(input.attempted, true);
  assert.ok(input.values.includes(93));
  assert.ok(input.candidates.includes(88));
  assert.ok(input.candidates.includes(98));
  assert.ok(input.candidates.includes(108));
  assert.ok(input.candidates.includes(93));
  assert.ok(input.candidates.includes(88 - 2 ** -17));
  assert.ok(input.candidates.includes(88 + 2 ** -17));
});

test("gate assets differ across both backends and bind independently replayable witnesses", async () => {
  for (const runtime of ["moonbit", "official"]) {
    const left = await engine(runtime, gateLow());
    const right = await engine(runtime, gateHigh());
    const trace = { version: 1, watch: [], steps: [] };
    const result = await search(left, trace, {
      right, depth: 2, budget: 64, reduceBudget: 64,
    });
    assert.equal(result.status, "different");
    assert.equal(result.first.field, "events");
    assert.deepEqual(result.first.left, ["Success"]);
    assert.deepEqual(result.first.right, []);
    assert.equal(result.reduced.minimal, true);
    assert.equal(result.reduced.first.field, result.first.field);
    assert.equal(result.reduced.first.op, result.first.op);
    assert.deepEqual(result.reduced.first.left, result.first.left);
    assert.deepEqual(result.reduced.first.right, result.first.right);
    assert.equal(result.reduced.trace.sha256, left.sha256);
    assert.equal(result.peerTrace.sha256, right.sha256);
    assert.deepEqual(result.reduced.trace.steps, result.peerTrace.steps);
    assert.equal(result.reduced.first.index, result.reduced.trace.steps.length);

    const leftSession = await replay(left, result.reduced.trace);
    const rightSession = await replay(right, result.peerTrace);
    try {
      const change = difference(
        observation(leftSession.driver.read()),
        observation(rightSession.driver.read()),
      );
      assert.ok(change);
      assert.equal(change.field, result.reduced.first.field);
      assert.deepEqual(change.left, result.reduced.first.left);
      assert.deepEqual(change.right, result.reduced.first.right);
    } finally {
      leftSession.dispose();
      rightSession.dispose();
    }
    await assert.rejects(replay(left, result.peerTrace), /SHA-256/);
    await assert.rejects(replay(right, result.reduced.trace), /SHA-256/);
    const repeated = await replay(left, result.reduced.trace);
    try {
      assert.deepEqual(repeated.driver.read().events, ["Success"]);
    } finally {
      repeated.dispose();
    }
  }
});

test("comparison quotes authored semantic value, hint and heading level exactly", () => {
  const raw = (...fields) => snapshot({
    nodes: fields.map((field, i) => ({ ...buttons("A", "B")[i], ...field })),
  });
  const seen = (...fields) => observation(raw(...fields));
  const at = label => [[{ role: 1, label, ordinal: 0 }], [{ role: 1, label, ordinal: 0 }]];
  // Empty, whitespace, case and non-ASCII text stay distinct, and a heading
  // level compares as a whole number without Float32 rounding.
  for (const [field, left, right] of [
    ["value", "", "25%"], ["value", "25%", "25 %"], ["value", "Dawn", "dawn"], ["value", "花🌙", "花"],
    ["hint", "", "装饰\n音量  "], ["headingLevel", 0, 2], ["headingLevel", 2 ** 24, 2 ** 24 + 1],
  ]) {
    assert.deepEqual(difference(seen({ [field]: left }), seen({ [field]: right })), {
      field: "nodes[0]." + field, left, right, targets: at("A"),
    });
  }

  // An adapter that does not report a field leaves it unknown, never empty or zero.
  for (const [field, authored] of [["value", ""], ["hint", "25%"], ["headingLevel", 0]]) {
    for (const older of [seen({}), seen({ [field]: undefined })]) {
      assert.equal(Object.hasOwn(older.nodes[0], field), false);
      assert.equal(difference(older, seen({ [field]: authored })), null);
      assert.equal(difference(seen({ [field]: authored }), older), null);
    }
  }

  // The earliest node wins, then identity and flags, then value, hint and level.
  const close = difference(seen({ hint: "old" }, { value: "1" }), seen({ hint: "new" }, { value: "2" }));
  assert.deepEqual([close.field, close.left, close.right], ["nodes[0].hint", "old", "new"]);
  const authored = { value: "1", hint: "h", headingLevel: 1 };
  const against = change => difference(seen(authored), seen({ ...authored, ...change }));
  for (const [change, field] of [
    [{ label: "B", value: "2" }, "nodes[0].label"],
    [{ stateFlags: 2, value: "2" }, "nodes[0].stateFlags"],
    [{ value: "2", hint: "i", headingLevel: 2 }, "nodes[0].value"],
    [{ hint: "i", headingLevel: 2 }, "nodes[0].hint"],
    [{ headingLevel: 2 }, "nodes[0].headingLevel"],
  ]) assert.equal(against(change).field, field);

  // Events still win, and a step that only compares events defers the text.
  const quiet = raw(authored), changed = raw({ ...authored, value: "2" });
  assert.equal(difference(observation(quiet), { ...observation(changed), events: ["tap"] }).field, "events");
  assert.equal(checkpoint(quiet, changed, { op: "act" }, false), null);
  assert.equal(checkpoint(quiet, changed, { op: "advance", seconds: 0 }, false).field, "nodes[0].value");
});

test("initial differences, same files, incompatible inputs and replay failures stay distinct", async () => {
  const initial = mark => fakeBackend({
    sha256: mark ? "b".repeat(64) : "a".repeat(64),
    read: () => snapshot({ values: { mark } }),
  });
  const trace = { version: 1, watch: [{ path: "mark", kind: "boolean" }], steps: [] };
  const both = await search(initial(false), trace, {
    right: initial(true), depth: 0,
  });
  assert.equal(both.status, "different");
  assert.equal(both.first.index, 0);
  assert.equal(both.first.op, "initial");
  assert.equal(both.first.field, "values.mark");
  assert.deepEqual(both.reduced.trace.steps, []);
  assert.equal(both.reduced.first.index, 0);

  const sameBackend = await engine("moonbit", gateLow());
  const control = await search(sameBackend, { version: 1, watch: [], steps: [] }, {
    right: sameBackend, depth: 1, budget: 16,
  });
  assert.equal(control.status, "no-difference");
  assert.equal(control.limitedBy.includes("capabilities"), false);

  const left = fakeBackend({
    inputs: [{ name: "progress", kind: "number", initial: 0 }],
    read: () => snapshot({ inputs: [0] }),
  });
  const right = fakeBackend({
    inputs: [{ name: "threshold", kind: "number", initial: 0 }],
    read: () => snapshot({ inputs: [0] }),
  });
  await assert.rejects(
    search(left, { version: 1, steps: [] }, { right, depth: 0 }),
    error => error.code === "incompatible" && /Incompatible input/.test(error.message),
  );
  assert.equal(left.stats.active, 0);
  assert.equal(right.stats.active, 0);

  const onLeft = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ on: 0 }),
    doStep(state, step) {
      if (step.op === "input") state.on = step.value;
      return null;
    },
    read: state => snapshot({ inputs: [state.on] }),
  });
  const onRight = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance"],
    read: () => snapshot({ inputs: [0] }),
  });
  const capability = await search(onLeft, { version: 1, steps: [] }, {
    right: onRight, depth: 1, budget: 4,
  });
  assert.equal(capability.status, "inconclusive");
  assert.ok(capability.limitedBy.includes("capabilities"));
  assert.equal(capability.attempts, 0);
  assert.ok(capability.coverage.uncovered.items.some(item => item.reason === "capabilities"));
  assert.equal(onLeft.stats.active, 0);
  assert.equal(onRight.stats.active, 0);

  const broken = fakeBackend({
    doStep(state, step) {
      if (step.op === "advance") throw Error("boom");
      return null;
    },
  });
  await assert.rejects(
    search(broken, { version: 1, steps: [{ op: "advance", seconds: 0 }] }, { depth: 0 }),
    /Replay failed: left step 1 \(advance\): boom/,
  );
  assert.equal(broken.stats.active, 0);

  const failing = fakeBackend({
    inputs: [{ name: "flag", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    read: () => snapshot({ inputs: [0], values: { done: false } }),
    doStep(state, step) {
      if (step.op === "input") throw Error("no input");
      return null;
    },
  });
  const failed = await search(failing, {
    version: 1, watch: [{ path: "done", kind: "boolean" }], steps: [],
  }, {
    goal: { op: "expect", kind: "value", path: "done", equals: true },
    depth: 1, budget: 2,
  });
  assert.equal(failed.status, "inconclusive");
  assert.ok(failed.limitedBy.includes("replay"));
  assert.equal(failed.failures.length, 1);
  assert.match(failed.failures[0].error, /left step 1 .*no input/);
  assert.equal(failing.stats.active, 0);
});

test("reach waits for settled non-event witnesses, honors prefix endpoints and keeps events", async () => {
  for (const runtime of ["moonbit", "official"]) {
    const backend = await engine(runtime, skyBytes());
    const goal = {
      op: "expect", kind: "selected", target: { label: "Night" }, equals: true,
    };
    const result = await search(backend, skyTrace(), { goal, depth: 1, budget: 32 });
    assert.equal(result.status, "reached");
    assert.equal(result.trace.steps.at(-1).op, "advance");
    const session = await replay(backend, result.trace);
    try {
      assert.equal(session.driver.read().values.mode, "Night");
      assert.equal(
        Boolean(locate(session.driver.read().nodes, { label: "Night" }).stateFlags & 2),
        true,
      );
    } finally {
      session.dispose();
    }
    if (runtime === "moonbit") {
      const peer = await engine("official", skyBytes());
      const replayed = await replay(peer, result.trace);
      try {
        assert.equal(replayed.driver.read().values.mode, "Night");
      } finally {
        replayed.dispose();
      }
    }
    const prefix = [
      { op: "act", action: "tap", target: { role: 12, label: "Day" } },
      { op: "advance", seconds: 0 },
    ];
    const prefixed = await search(backend, { ...skyTrace(), steps: prefix }, {
      goal, depth: 1, budget: 32,
    });
    assert.equal(prefixed.status, "reached");
    assert.deepEqual(prefixed.trace.steps.slice(0, prefix.length), prefix);
    for (const steps of [[{ op: "observe" }], [
      { op: "observe" },
      { op: "expect", kind: "selected", target: { label: "Dawn" }, equals: true },
    ]]) {
      const dawnGoal = {
        op: "expect", kind: "selected", target: { label: "Dawn" }, equals: true,
      };
      const endpoint = await search(backend, { ...skyTrace(), steps }, {
        goal: dawnGoal, depth: 0,
      });
      assert.equal(endpoint.status, "reached");
      assert.deepEqual(endpoint.trace.steps, steps);
    }
  }

  const pulse = fakeBackend({
    inputs: [{ name: "fire", kind: "trigger", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ events: [] }),
    doStep(state, step) {
      if (step.op === "input") state.events = ["pulse"];
      if (step.op === "advance") state.events = [];
      return null;
    },
    read: state => snapshot({ inputs: [null], events: [...state.events] }),
  });
  const transient = await search(pulse, { version: 1, watch: [], steps: [] }, {
    goal: { kind: "event", name: "pulse", equals: true },
    depth: 1, budget: 4,
  });
  assert.equal(transient.status, "reached");
  assert.deepEqual(transient.trace.steps.map(step => step.op), ["input"]);
  const pulseSession = await replay(pulse, transient.trace);
  try {
    assert.deepEqual(pulseSession.driver.read().events, ["pulse"]);
  } finally {
    pulseSession.dispose();
  }

  const deferred = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ on: false, pending: false }),
    doStep(state, step) {
      if (step.op === "input") state.pending = step.value === 1;
      if (step.op === "advance") state.on = state.pending;
      return null;
    },
    read: state => snapshot({ inputs: [state.on ? 1 : 0], values: { on: state.on } }),
  });
  const settled = await search(deferred, {
    version: 1, watch: [{ path: "on", kind: "boolean" }], steps: [],
  }, {
    goal: { kind: "value", path: "on", equals: true },
    depth: 1, budget: 4,
  });
  assert.equal(settled.status, "reached");
  assert.deepEqual(settled.trace.steps.map(step => step.op), ["input", "advance"]);
  assert.equal(settled.trace.steps[1].seconds, 0);
});

test("search keeps hidden histories that share one visible snapshot", async () => {
  const hidden = fakeBackend({
    capabilities: ["advance", "act"],
    create: () => ({ hidden: null, events: [] }),
    read: state => snapshot({ nodes: buttons("A", "B"), events: [...state.events] }),
    doStep(state, step) {
      if (step.op === "act") {
        state.hidden = step.key;
        state.events = [];
      } else if (step.op === "advance") {
        state.events = step.seconds > 0 && state.hidden === "b1" ? ["secret"] : [];
      }
      return null;
    },
  });
  const result = await search(hidden, { version: 1, steps: [] }, {
    goal: { op: "expect", kind: "event", name: "secret", equals: true },
    depth: 2, budget: 32, waits: [1],
  });
  assert.equal(result.status, "reached");
  assert.deepEqual(result.trace.steps.map(step => step.op), ["act", "advance", "advance"]);
  const session = await replay(hidden, result.trace);
  try {
    assert.deepEqual(session.driver.read().events, ["secret"]);
  } finally {
    session.dispose();
  }
});

test("goal and diff verification reject unstable replays at a different endpoint", async () => {
  const unstableTrigger = firstOnlyFrom => {
    let opens = 0;
    return fakeBackend({
      inputs: [{ name: "fire", kind: "trigger", initial: 0 }],
      capabilities: ["advance", "input"],
      create: () => ({ id: ++opens, triggers: 0, events: [] }),
      doStep(state, step) {
        if (step.op === "input") {
          state.triggers++;
          if (state.id < firstOnlyFrom) {
            state.events = state.triggers === 2 ? ["Clicked"] : [];
          } else {
            state.events = state.triggers === 1 ? ["Clicked"] : [];
          }
          return null;
        }
        if (step.op === "advance") state.events = [];
        return null;
      },
      read: state => snapshot({ inputs: [null], events: [...state.events] }),
    });
  };
  const goalBackend = unstableTrigger(4);
  await assert.rejects(
    search(goalBackend, { version: 1, watch: [], steps: [] }, {
      goal: { op: "expect", kind: "event", name: "Clicked", equals: true },
      depth: 2, budget: 4,
    }),
    /Goal did not repeat at the same endpoint/,
  );
  assert.equal(goalBackend.stats.active, 0);

  const left = unstableTrigger(5);
  const right = fakeBackend({
    inputs: [{ name: "fire", kind: "trigger", initial: 0 }],
    capabilities: ["advance", "input"],
    read: () => snapshot({ inputs: [null] }),
  });
  await assert.rejects(
    search(left, { version: 1, watch: [], steps: [] }, {
      right, depth: 2, budget: 4, reduceBudget: 1,
    }),
    /difference was not repeatable at the same endpoint/,
  );
  assert.equal(left.stats.active, 0);
  assert.equal(right.stats.active, 0);
});

test("coverage counts only new action steps and separates echoes from raw changes", async () => {
  const echo = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ on: 0 }),
    doStep(state, step) {
      if (step.op === "input") state.on = step.value;
      return null;
    },
    read: state => snapshot({ inputs: [state.on] }),
  });
  const echoed = await search(echo, { version: 1, steps: [] }, { depth: 2, budget: 8 });
  assert.equal(echoed.status, "sampled");
  assert.equal(echoed.attempts, 2);
  assert.equal(echoed.coverage.writeEchoes, 2);
  assert.equal(echoed.coverage.rawChanges, 0);

  const trigger = fakeBackend({
    inputs: [{ name: "fire", kind: "trigger", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ fired: false }),
    doStep(state, step) {
      if (step.op === "input") state.fired = true;
      return null;
    },
    read: state => snapshot({ inputs: [null], events: state.fired ? ["fired"] : [] }),
  });
  const triggered = await search(trigger, { version: 1, steps: [] }, { depth: 1, budget: 4 });
  assert.equal(triggered.status, "sampled");
  assert.equal(triggered.coverage.writeEchoes, 0);
  assert.ok(triggered.coverage.rawChanges >= 1);
  assert.ok(triggered.coverage.events.includes("fired"));

  const gate = await engine("moonbit", gateLow());
  const bounded = await search(gate, { version: 1, steps: [] }, { depth: 2, budget: 1 });
  assert.equal(bounded.status, "sampled");
  assert.equal(bounded.attempts, 1);
  assert.ok(bounded.limitedBy.includes("budget"));
  assert.ok(bounded.coverage.uncovered.count > 0);
  assert.ok(bounded.coverage.uncovered.items.some(item => item.reason === "budget"));
  const progress = bounded.coverage.inputs.find(slot => slot.name === "progress");
  const submit = bounded.coverage.inputs.find(slot => slot.name === "submit");
  assert.equal(progress.attempted, true);
  assert.equal(submit.attempted, false);
  assert.ok(progress.values.length > 0);
  assert.ok(progress.candidates.length > progress.values.length);
  assert.equal(bounded.coverage.complete, false);
  assert.deepEqual(bounded.coverage.limits, bounded.limitedBy);
});

test("legacy explore skips numeric inputs and grid capabilities are reported in both orientations", async () => {
  const radio = await engine("moonbit", radioBytes());
  const legacy = await explore(radio, { version: 1, steps: [] }, {
    depth: 1, budget: 8, grid: 1,
  });
  assert.ok(legacy.edges.every(edge => edge.via !== "input"));
  assert.ok(legacy.edges.every(edge => !("effect" in edge) && !("echo" in edge)));

  const noPointer = () => fakeBackend({
    capabilities: ["advance"],
    read: () => snapshot(),
  });
  const withPointer = () => fakeBackend({
    capabilities: ["advance", "pointerMove", "pointerDown", "pointerUp"],
    read: () => snapshot(),
  });
  for (const [left, right] of [
    [noPointer(), withPointer()],
    [withPointer(), noPointer()],
  ]) {
    const result = await search(left, { version: 1, steps: [] }, {
      right, depth: 1, budget: 8, grid: 2,
    });
    assert.equal(result.status, "inconclusive");
    assert.ok(result.limitedBy.includes("capabilities"));
    assert.equal(result.attempts, 0);
    assert.ok(result.coverage.uncovered.items.some(item => item.reason === "capabilities"));
    assert.equal(left.stats.active, 0);
    assert.equal(right.stats.active, 0);
  }
  const coverage = await search(noPointer(), { version: 1, steps: [] }, {
    depth: 1, budget: 8, grid: 2,
  });
  assert.equal(coverage.status, "sampled");
  assert.ok(coverage.limitedBy.includes("capabilities"));
  assert.ok(coverage.coverage.uncovered.items.some(item => item.reason === "capabilities"));

  for (const [depth, grid] of [[0, 2], [1, 0]]) {
    const unlimited = await search(noPointer(), { version: 1, steps: [] }, {
      depth, budget: 8, grid,
    });
    assert.equal(unlimited.limitedBy.includes("capabilities"), false);
  }
});

test("invalid options, large prefixes and aborts stay bounded and release instances", async () => {
  const gate = await engine("moonbit", gateLow());
  const trace = { version: 1, steps: [] };
  for (const numbers of [
    [{ index: 1, value: 1 }], [{ index: -1, value: 0 }],
    [{ index: 0, value: NaN }], [{ index: 0, value: Infinity }],
    [{ index: 0, value: 1e300 }],
  ]) {
    await assert.rejects(
      search(gate, trace, { depth: 0, numbers }),
      /numeric input|finite Float32/,
    );
  }
  for (const waits of [[0], [60001], [1.5], [1, 0]]) {
    await assert.rejects(search(gate, trace, { depth: 0, waits }), /wait/);
  }
  await assert.rejects(search(gate, trace, { depth: 0, bounds: -1 }), /bounds/);
  await assert.rejects(search(gate, trace, { depth: 0, bounds: NaN }), /bounds/);

  const long = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    read: () => snapshot({ inputs: [0] }),
  });
  const longTrace = {
    version: 1, steps: Array(MAX_STEPS).fill({ op: "advance", seconds: 0 }),
  };
  const bounded = await search(long, longTrace, { depth: 1, budget: 2 });
  assert.equal(bounded.status, "sampled");
  assert.equal(bounded.attempts, 0);
  assert.ok(bounded.limitedBy.includes("steps"));
  assert.equal(long.stats.opened, 1);
  assert.equal(long.stats.active, 0);

  const controller = new AbortController();
  const aborted = fakeBackend({
    inputs: [{ name: "on", kind: "boolean", initial: 0 }],
    capabilities: ["advance", "input"],
    create: () => ({ on: 0 }),
    doStep(state, step) {
      if (step.op === "advance") controller.abort();
      return null;
    },
    read: state => snapshot({ inputs: [state.on] }),
  });
  await assert.rejects(
    search(aborted, { version: 1, steps: [] }, {
      depth: 1, budget: 4, signal: controller.signal,
    }),
    /abort/i,
  );
  assert.equal(aborted.stats.active, 0);
});

test("AOT reach uses a settled witness", async () => {
  const backend = await engine("aot", skyBytes(), { board: 0, machine: 0, clip: -1 });
  const result = await search(backend, skyTrace(), {
    goal: { op: "expect", kind: "selected", target: { label: "Night" }, equals: true },
    depth: 1, budget: 16,
  });
  assert.equal(result.status, "reached");
  assert.equal(result.trace.steps.at(-1).op, "advance");
  const session = await replay(backend, result.trace);
  try {
    assert.equal(session.driver.read().values.mode, "Night");
  } finally {
    session.dispose();
  }
});
