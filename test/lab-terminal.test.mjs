import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { createBackend } from "../packages/lab/session.mjs";
import { createTerminal } from "../packages/lab/terminal.mjs";
import { MAX_STEPS } from "../packages/lab/trace.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";

function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

function fakeBackend(runtime, {
  width = 100, height = 50,
  capabilities = ["advance", "input", "pointerMove", "pointerDown", "pointerUp"],
  open = null,
} = {}) {
  const state = {
    runtime, sha256: "a".repeat(64), width, height,
    log: [], draws: 0, disposed: 0, opened: 0, lastDriver: null,
    lastInput: 0,
  };
  function makeDriver(fail) {
    const driver = {
      width, height,
      inputs: [{ name: "value", kind: "number", initial: 0, range: [] }],
      capabilities,
      do(step) {
        if (fail) throw Error("Unsupported replay operation");
        if (step.op === "input") state.lastInput = step.value;
        state.log.push(step);
        return null;
      },
      read() {
        return {
          nodes: [], focus: false, values: {}, events: [], inputs: [state.lastInput],
        };
      },
      draw() { state.draws++; },
      dispose() { state.disposed++; },
    };
    state.lastDriver = driver;
    return driver;
  }
  const backend = {
    runtime, sha256: state.sha256,
    async open(trace) {
      state.opened++;
      if (trace.sha256 && trace.sha256 !== state.sha256) {
        throw Error("Trace asset SHA-256 mismatch");
      }
      return open ? open({ trace, makeDriver, state }) : makeDriver(false);
    },
  };
  return { backend, state, makeDriver };
}

test("terminal binding draws cells, applies v1 steps, resizes and resets", async t => {
  const bytes = skyBytes();
  const backend = await createBackend("moonbit", bytes);
  const terminal = await createTerminal({
    backend,
    trace: { version: 1, watch: [{ path: "mode", kind: "enum" }], steps: [] },
    createCanvas, cols: 40, rows: 10, background: 0x102030,
  });
  t.after(() => terminal.dispose());
  assert.equal(terminal.runtime, "moonbit");
  assert.deepEqual([terminal.cols, terminal.rows], [40, 10]);
  const initial = terminal.lines();
  assert.equal(initial.length, 10);
  for (const line of initial) {
    assert.ok(line.endsWith("\x1b[0m"));
    assert.ok(!line.includes("\n"));
  }
  assert.equal(terminal.trace().sha256, backend.sha256);
  terminal.dispatch({ op: "act", target: { role: 12, label: "Day" } });
  terminal.dispatch({ op: "advance", seconds: 0 });
  assert.equal(terminal.read().values.mode, "Day");
  assert.equal(terminal.position, 2);
  assert.notDeepEqual(terminal.lines(), initial);
  const beforeBad = terminal.position;
  assert.throws(() => terminal.dispatch({ op: "advance", seconds: -1 }), TypeError);
  assert.equal(terminal.position, beforeBad);
  assert.equal(terminal.trace().steps.length, beforeBad);

  terminal.resize(20, 5);
  assert.deepEqual([terminal.cols, terminal.rows], [20, 5]);
  assert.equal(terminal.lines().length, 5);
  assert.equal(terminal.cellToBoard(-1, 0), null);
  assert.equal(terminal.cellToBoard(20, 0), null);
  assert.equal(terminal.cellToBoard(0, 5), null);
  assert.equal(terminal.cellToBoard(10, 2).inside, true);

  await terminal.reset();
  assert.equal(terminal.read().values.mode, "Dawn");
  assert.equal(terminal.position, 0);
  assert.equal(terminal.trace().steps.length, 0);
  assert.equal(terminal.lines().length, 5);
});

test("cell centres follow contain letterboxing and clicks record the mapped pointer path", async t => {
  const { backend, state } = fakeBackend("moonbit");
  const host = createCanvas(1, 1);
  const terminal = await createTerminal({
    backend,
    trace: { version: 1, steps: [] },
    canvas: host,
    cols: 10, rows: 5,
  });
  t.after(() => terminal.dispose());
  assert.deepEqual([host.width, host.height], [10, 10]);
  // 10x10 canvas for a 100x50 board: scale .1, vertical letterbox from y=2.5.
  assert.equal(terminal.cellToBoard(0, 0).inside, false);
  assert.ok(terminal.cellToBoard(0, 0).y < 0);
  assert.deepEqual(
    [terminal.cellToBoard(0, 1).x, terminal.cellToBoard(0, 1).y, terminal.cellToBoard(0, 1).inside],
    [5, 5, true],
  );
  assert.equal(terminal.cellToBoard(9, 3).x, 95);
  assert.equal(terminal.cellToBoard(9, 3).y, 45);
  assert.equal(terminal.cellToBoard(9, 3).inside, true);
  assert.equal(terminal.cellToBoard(0, 4).inside, false);
  assert.ok(terminal.cellToBoard(0, 4).y > 50);
  assert.equal(terminal.cellToBoard(10, 0), null);
  assert.equal(terminal.cellToBoard(0, -1), null);
  assert.equal(terminal.cellToBoard(1.5, 0), null);

  assert.equal(terminal.click(0, 0), false);
  assert.equal(state.log.length, 0);
  assert.equal(terminal.click(0, 1, { button: 2, hold: 20 }), true);
  assert.deepEqual(state.log.map(step => step.op), [
    "pointerMove", "pointerDown", "advance", "pointerUp", "advance",
  ]);
  assert.equal(state.log[0].x, 5);
  assert.equal(state.log[0].y, 5);
  assert.equal(state.log[1].button, 2);
  assert.ok(Math.abs(state.log[2].seconds - 0.02) < 1e-12);
  assert.equal(state.log[3].button, 2);
  const trace = terminal.trace();
  assert.equal(trace.steps.length, 5);
  assert.ok(Math.abs(trace.steps[2].seconds - 0.02) < 1e-12);

  // A host canvas is resized in place and reading cells draws again.
  assert.equal(state.lastDriver.width, 100);
  terminal.resize(6, 3);
  assert.deepEqual([host.width, host.height], [6, 6]);
  const drawsBefore = state.draws;
  assert.equal(terminal.lines().length, 3);
  assert.ok(state.draws > drawsBefore);
  assert.equal(terminal.cellToBoard(0, 0).inside, false);
  assert.equal(terminal.cellToBoard(6, 0), null);
});

test("a click that would exceed the recording is rejected without a partial press", async t => {
  const { backend, state } = fakeBackend("moonbit");
  const steps = Array.from({ length: MAX_STEPS - 2 }, () => ({ op: "observe" }));
  const terminal = await createTerminal({
    backend,
    trace: { version: 1, steps },
    createCanvas, cols: 10, rows: 5,
  });
  t.after(() => terminal.dispose());
  assert.equal(terminal.position, MAX_STEPS - 2);
  assert.throws(() => terminal.click(0, 1), /Recording is full/);
  assert.equal(terminal.position, MAX_STEPS - 2);
  assert.equal(terminal.trace().steps.length, MAX_STEPS - 2);
  assert.equal(state.log.length, 0);
  terminal.dispatch({ op: "observe" });
  assert.equal(terminal.position, MAX_STEPS - 1);
  assert.throws(() => terminal.click(0, 1), /Recording is full/);
  assert.equal(terminal.position, MAX_STEPS - 1);
  assert.equal(terminal.trace().steps.length, MAX_STEPS - 1);
  assert.equal(state.log.length, 0);
});

test("backend switching replays the recording, keeps operations sent while opening and retains the old instance on failure", async t => {
  const a = fakeBackend("moonbit");
  const opened = deferred();
  const ready = deferred();
  const b = fakeBackend("official", {
    async open({ trace, makeDriver, state }) {
      state.seenTrace = trace;
      opened.resolve();
      await ready.promise;
      return makeDriver(false);
    },
  });
  const terminal = await createTerminal({
    backend: a.backend,
    trace: { version: 1, steps: [{ op: "input", index: 0, value: 1 }] },
    createCanvas, cols: 10, rows: 5,
    openBackend: async runtime => {
      assert.equal(runtime, "official");
      return b.backend;
    },
  });
  t.after(() => terminal.dispose());
  assert.deepEqual(a.state.log, [{ op: "input", index: 0, value: 1 }]);
  const switching = terminal.switchBackend("official");
  await opened.promise;
  // This step is recorded on the old instance while the new backend opens.
  terminal.dispatch({ op: "input", index: 0, value: 2 });
  assert.equal(terminal.position, 2);
  ready.resolve();
  assert.equal(await switching, "official");
  assert.equal(terminal.runtime, "official");
  assert.equal(terminal.position, 2);
  assert.equal(a.state.disposed, 1);
  assert.deepEqual(b.state.log, [
    { op: "input", index: 0, value: 1 },
    { op: "input", index: 0, value: 2 },
  ]);
  assert.equal(terminal.trace().steps.length, 2);

  const d = fakeBackend("moonbit");
  const c = fakeBackend("aot", { open: ({ makeDriver }) => makeDriver(true) });
  const failing = await createTerminal({
    backend: d.backend,
    trace: { version: 1, steps: [{ op: "input", index: 0, value: 7 }] },
    createCanvas, cols: 10, rows: 5,
    openBackend: async () => c.backend,
  });
  t.after(() => failing.dispose());
  assert.equal(failing.position, 1);
  assert.equal(d.state.log.length, 1);
  await assert.rejects(failing.switchBackend("aot"), /Unsupported replay operation/);
  assert.equal(failing.runtime, "moonbit");
  assert.equal(failing.position, 1);
  assert.equal(failing.trace().steps.length, 1);
  assert.equal(c.state.opened, 1);
  assert.equal(c.state.disposed, 1);
  assert.equal(d.state.disposed, 0);
  failing.dispatch({ op: "input", index: 0, value: 9 });
  assert.equal(failing.position, 2);
  assert.equal(failing.trace().steps.length, 2);
  assert.equal(d.state.log.length, 2);
  assert.equal(failing.read().inputs[0], 9);
});

test("--once emits one truecolor frame without cursor movement and refuses to overwrite a saved trace", t => {
  const dir = mkdtempSync(join(tmpdir(), "rive-terminal-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const saved = join(dir, "once.json");
  const script = `
    import { createBackend } from ${JSON.stringify(new URL("../packages/lab/session.mjs", import.meta.url).href)};
    import { skyBytes } from ${JSON.stringify(new URL("../tools/artboards/sky.mjs", import.meta.url).href)};
    import { runTerminal } from ${JSON.stringify(new URL("../tools/lab/terminal.mjs", import.meta.url).href)};
    const bytes = skyBytes();
    const left = await createBackend("moonbit", bytes);
    const trace = { version: 1, watch: [{ path: "mode", kind: "enum" }], steps: [], sha256: left.sha256 };
    await runTerminal({
      left, trace, flags: { once: true, cols: 8, rows: 4, save: ${JSON.stringify(saved)} },
      openBackend: async () => left,
    });
  `;
  const run = () => spawnSync(process.execPath, ["--input-type=module", "-e", script], {
    encoding: "utf8", env: process.env,
  });
  const first = run();
  assert.equal(first.status, 0, first.stderr);
  assert.ok(!/\x1b\[[0-9;?]*[HJ]/.test(first.stdout), "once output must not move the cursor");
  const lines = first.stdout.trimEnd().split("\n");
  assert.equal(lines.length, 4);
  for (const line of lines) assert.ok(line.endsWith("\x1b[0m"));
  assert.equal(existsSync(saved), true);
  const trace = JSON.parse(readFileSync(saved, "utf8"));
  assert.equal(trace.version, 1);
  assert.deepEqual(trace.steps, []);
  assert.match(trace.sha256, /^[0-9a-f]{64}$/);
  const before = readFileSync(saved, "utf8");
  const second = run();
  assert.notEqual(second.status, 0);
  assert.match(second.stderr, /EEXIST/);
  assert.equal(readFileSync(saved, "utf8"), before);
  assert.equal(second.stdout, "");
});
