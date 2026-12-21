import assert from "node:assert/strict";
import test from "node:test";
import { mutate } from "../packages/lab/mutations.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { backend as engine } from "../tools/lab/backend.mjs";

const openBackend = (bytes, trace = {}) => engine("moonbit", bytes, trace);
const emptyTrace = { version: 1, steps: [] };
const coarseGate = () => ({
  version: 1,
  steps: [
    { op: "input", index: 0, value: 1 },
    { op: "advance", seconds: 0 },
    { op: "input", index: 1, value: 1 },
    { op: "advance", seconds: 0 },
  ],
});

function thresholdBoard(name, machines) {
  const board = new Board(name, 160, 100);
  for (const thresholds of machines) {
    board.add(53, { 55: "Machine" });
    board.add(56, { 138: "progress" });
    board.add(57, { 138: "Layer" });
    board.add(61, {});
    board.add(65, { 151: 1, 158: 0 });
    for (const threshold of thresholds) {
      board.add(70, { 155: 0, 156: 3, 157: threshold });
    }
    board.add(61, {});
    board.add(62);
    board.add(63);
    board.add(65, { 151: 0 });
    board.add(64);
  }
  return board;
}

function defaultCondition() {
  const board = new Board("Default", 160, 100);
  board.add(53, { 55: "Machine" });
  board.add(56, { 138: "progress" });
  board.add(57, { 138: "Layer" });
  board.add(61, {});
  board.add(65, { 151: 1, 158: 0 });
  board.add(70, { 155: 0, 156: 3 });
  board.add(61, {});
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
  return board;
}

test("gate coarse trace misses the upward ULP and discovery returns a usable witness", async () => {
  const bytes = gateBytes(0.75);
  const missed = await mutate(bytes, [coarseGate()], { openBackend });
  assert.equal(missed.status, "missed");
  assert.equal(missed.sites.length, 1);
  assert.equal(missed.sites[0].input, 0);
  assert.equal(missed.sites[0].from, Math.fround(0.75));
  assert.equal(missed.sites[0].to, Math.fround(0.75 + 2 ** -24));
  assert.equal(missed.sites[0].status, "missed");
  assert.ok(missed.counts.trials > 0);
  assert.equal(Object.hasOwn(missed, "witness"), false);

  const discovered = await mutate(bytes, [coarseGate()], { openBackend, discover: true });
  assert.equal(discovered.status, "missed");
  assert.equal(discovered.sites[0].status, "missed");
  assert.ok(discovered.witness);
  assert.equal(discovered.discovery.found, true);
  assert.equal(discovered.witness.version, 1);
  assert.equal(discovered.witness.sha256, missed.sha256);
  assert.ok(discovered.witness.steps.length > 0);
  assert.equal(discovered.witnessSite.index, 0);
  assert.equal(discovered.witnessSite.from, missed.sites[0].from);

  const saved = JSON.parse(JSON.stringify(discovered.witness));
  const improved = await mutate(bytes, [saved], { openBackend });
  assert.equal(improved.status, "detected");
  assert.equal(improved.sites[0].status, "detected");
});

test("clipped discovery keeps the missed status without claiming a witness", async () => {
  const report = await mutate(gateBytes(0.75), [coarseGate()], {
    openBackend, discover: true, depth: 0, budget: 1,
  });
  assert.equal(report.status, "missed");
  assert.equal(Object.hasOwn(report, "witness"), false);
  assert.equal(report.discovery.found, false);
  assert.equal(report.discovery.cases.length, 1);
});

test("wrong digests, invalid expectations and a failed variant are not detections", async () => {
  const digest = await mutate(gateBytes(0.75), [{
    version: 1, sha256: "0".repeat(64), steps: [],
  }], { openBackend });
  assert.equal(digest.status, "inconclusive");
  assert.ok(digest.failures.some(failure =>
    failure.scope === "baseline" && failure.type === "sha"));
  assert.equal(digest.sites.every(site => site.status === "inconclusive"), true);

  const expectation = await mutate(thresholdBoard("Check", [[0.5]]).bytes(), [{
    version: 1, steps: [{ op: "expect", kind: "focus", equals: true }],
  }], { openBackend });
  assert.equal(expectation.status, "inconclusive");
  assert.equal(expectation.counts.trials, 0);
  assert.equal(expectation.sites[0].status, "inconclusive");
  assert.ok(expectation.failures.some(failure =>
    failure.scope === "baseline" && failure.type === "assertion"));

  const bytes = thresholdBoard("Broken", [[0.5]]).bytes();
  const original = Uint8Array.from(bytes);
  const failingOpen = async (candidate, trace) => {
    if (candidate.length !== original.length ||
      candidate.some((byte, index) => byte !== original[index])) {
      throw Error("mutant load failed");
    }
    return engine("moonbit", candidate, trace);
  };
  const failed = await mutate(bytes, [emptyTrace], { openBackend: failingOpen });
  assert.equal(failed.status, "inconclusive");
  assert.equal(failed.sites.length, 1);
  assert.equal(failed.sites[0].status, "inconclusive");
  assert.equal(failed.counts.detected, 0);
  assert.equal(failed.counts.missed, 0);
  assert.ok(failed.failures.some(failure =>
    failure.scope === "trial" && failure.type === "load" &&
    /mutant load failed/.test(failure.error)));

  const failedBaseline = await mutate(bytes, [emptyTrace], {
    openBackend: async () => { throw Error("asset load failed"); },
  });
  assert.equal(failedBaseline.status, "inconclusive");
  assert.ok(failedBaseline.sites.length <= 1);
  assert.equal(failedBaseline.sites[0].status, "inconclusive");
  assert.equal(failedBaseline.counts.trials, 0);
  assert.ok(failedBaseline.failures.some(failure =>
    failure.scope === "baseline" && failure.type === "load" &&
    /asset load failed/.test(failure.error)));
});

test("site limits cap site rows and count untested sites separately", async () => {
  const board = thresholdBoard("Clipped", [[0.25, 0.5, 0.75, 1, 1.25]]);
  const clipped = await mutate(board.bytes(), [emptyTrace], { openBackend, limit: 2 });
  assert.equal(clipped.status, "inconclusive");
  assert.equal(clipped.sites.length, 2);
  assert.ok(clipped.sites.every(site => site.status === "missed"));
  assert.equal(clipped.counts.eligible, 5);
  assert.equal(clipped.counts.tested, 2);
  assert.equal(clipped.counts.untested, 3);
  assert.ok(clipped.limits.includes("limit"));

  const failed = await mutate(board.bytes(), [emptyTrace], {
    openBackend: async () => { throw Error("baseline load failed"); }, limit: 2,
  });
  assert.equal(failed.status, "inconclusive");
  assert.equal(failed.sites.length, 2);
  assert.ok(failed.sites.every(site => site.status === "inconclusive"));
  assert.equal(failed.counts.untested, 3);

  const single = await mutate(thresholdBoard("Pair", [[0.25, 0.5]]).bytes(),
    [emptyTrace], { openBackend, limit: 1 });
  assert.equal(single.status, "inconclusive");
  assert.equal(single.sites.length, 1);
  assert.equal(single.sites[0].status, "missed");
  assert.equal(single.counts.untested, 1);
  assert.ok(single.limits.includes("limit"));

  const failedSingle = await mutate(thresholdBoard("Pair", [[0.25, 0.5]]).bytes(),
    [emptyTrace], {
      openBackend: async () => { throw Error("baseline load failed"); }, limit: 1,
    });
  assert.equal(failedSingle.status, "inconclusive");
  assert.equal(failedSingle.sites.length, 1);
  assert.equal(failedSingle.sites[0].status, "inconclusive");
  assert.equal(failedSingle.counts.untested, 1);
  assert.ok(failedSingle.limits.includes("limit"));

  const bytes = packBoards([
    thresholdBoard("First", [[0.25]]),
    thresholdBoard("Second", [[0.5], [0.75]]),
  ]);
  const selected = await mutate(bytes, [{
    version: 1, board: 1, machine: 1, steps: [],
  }], { openBackend, limit: 4 });
  assert.equal(selected.selection.board, 1);
  assert.equal(selected.selection.machine, 1);
  assert.equal(selected.sites.length, 1);
  assert.equal(selected.sites[0].from, Math.fround(0.75));
  assert.equal(selected.status, "missed");
});

test("no eligible condition is no-sites and implicit defaults are not edited", async () => {
  const empty = await mutate(thresholdBoard("Empty", [[]]).bytes(),
    [emptyTrace], { openBackend });
  assert.equal(empty.status, "no-sites");
  assert.equal(empty.sites.length, 0);

  const implicit = await mutate(defaultCondition().bytes(),
    [emptyTrace], { openBackend });
  assert.equal(implicit.status, "no-sites");
  assert.equal(implicit.sites.length, 0);
  assert.equal(implicit.omitted.implicitDefault, 1);
});

test("threshold extremes and signed zero select one finite adjacent Float32", async () => {
  const maximum = 3.4028234663852886e38;
  const extreme = await mutate(thresholdBoard("Extreme", [[maximum]]).bytes(),
    [emptyTrace], { openBackend });
  assert.ok(extreme.sites.length === 1);
  assert.equal(extreme.sites[0].from, Math.fround(maximum));
  assert.equal(Number.isFinite(extreme.sites[0].to), true);
  assert.ok(extreme.sites[0].to < extreme.sites[0].from);
  assert.equal(extreme.sites[0].status, "missed");

  const zero = await mutate(thresholdBoard("Zero", [[-0]]).bytes(),
    [emptyTrace], { openBackend });
  assert.equal(zero.sites[0].from, 0);
  assert.equal(zero.sites[0].to, 2 ** -149);
  assert.equal(zero.sites[0].status, "missed");

  const negative = await mutate(thresholdBoard("Negative", [[-(2 ** -149)]]).bytes(),
    [emptyTrace], { openBackend });
  assert.ok(Object.is(negative.sites[0].to, -0));
  assert.equal(negative.sites[0].status, "missed");
});

test("a variant runtime change is inconclusive before comparison or discovery", async () => {
  const bytes = gateBytes(0.75);
  let calls = 0;
  const switching = async (candidate, trace) => {
    calls++;
    return engine(calls === 1 ? "moonbit" : "official", candidate, trace);
  };
  const trial = await mutate(bytes, [coarseGate()], {
    openBackend: switching, discover: true,
  });
  assert.equal(trial.status, "inconclusive");
  assert.equal(trial.sites.length, 1);
  assert.equal(trial.sites[0].status, "inconclusive");
  assert.equal(trial.sites[0].reason, "runtime");
  assert.equal(trial.counts.detected, 0);
  assert.equal(Object.hasOwn(trial, "witness"), false);
  assert.ok(trial.failures.some(failure =>
    failure.scope === "trial" && failure.type === "runtime"));

  let discoveryCalls = 0;
  const discoverySwitch = async (candidate, trace) => {
    discoveryCalls++;
    return engine(discoveryCalls <= 2 ? "moonbit" : "official", candidate, trace);
  };
  const discovery = await mutate(bytes, [coarseGate()], {
    openBackend: discoverySwitch, discover: true,
  });
  assert.equal(discovery.status, "inconclusive");
  assert.equal(discovery.counts.missed, 1);
  assert.equal(discovery.discovery.found, false);
  assert.equal(discovery.discovery.cases[0].status, "inconclusive");
  assert.equal(Object.hasOwn(discovery, "witness"), false);
  assert.ok(discovery.failures.some(failure =>
    failure.scope === "discovery" && failure.type === "runtime"));
});

test("abort during the last trial step preserves reason and disposes drivers", async () => {
  const bytes = gateBytes(0.75);
  const originalBytes = Uint8Array.from(bytes);
  const controller = new AbortController();
  const reason = Error("stop mutation");
  const stats = { opened: 0, disposed: 0, active: 0 };
  let calls = 0;
  const tracked = async (candidate, trace) => {
    calls++;
    const variant = calls > 1 &&
      (candidate.length !== originalBytes.length ||
        candidate.some((byte, index) => byte !== originalBytes[index]));
    const inner = await engine("moonbit", candidate, trace);
    return {
      ...inner,
      async open(t, canvas) {
        const driver = await inner.open(t, canvas);
        stats.opened++;
        stats.active++;
        let closed = false, steps = 0;
        return {
          ...driver,
          do(step) {
            const result = driver.do(step);
            steps++;
            if (variant && steps === 4 && !controller.signal.aborted) {
              controller.abort(reason);
            }
            return result;
          },
          dispose() {
            if (closed) return;
            closed = true;
            stats.disposed++;
            stats.active--;
            driver.dispose();
          },
        };
      },
    };
  };
  await assert.rejects(
    mutate(bytes, [coarseGate()], {
      openBackend: tracked, signal: controller.signal,
    }),
    error => error === reason,
  );
  assert.equal(controller.signal.aborted, true);
  assert.ok(stats.opened > 0);
  assert.equal(stats.active, 0);
  assert.equal(stats.disposed, stats.opened);
});

test("Buffer views and surrounding sentinels stay unchanged during mutation", async () => {
  const bytes = gateBytes(0.75);
  const padded = Buffer.alloc(bytes.length + 2, 0xa5);
  padded[0] = 0x5a;
  padded.set(bytes, 1);
  padded[padded.length - 1] = 0x5b;
  const sentinel = Buffer.from(padded);
  const view = padded.subarray(1, 1 + bytes.length);
  const report = await mutate(view, [coarseGate()], {
    openBackend, discover: true,
  });
  assert.equal(report.status, "missed");
  assert.deepEqual(padded, sentinel);
  assert.deepEqual([...view], [...bytes]);
});
