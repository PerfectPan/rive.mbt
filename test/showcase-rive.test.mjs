import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { createRiveStage } from "../app/showcase/rive-stage.mjs";
import { createRadio } from "../app/showcase/radio.mjs";

const BOARD_WIDTH = 800;
const BOARD_HEIGHT = 480;
const SKY_BYTES = readFileSync(new URL("../_build/lab/sky.riv", import.meta.url));
const RADIO_BYTES = readFileSync(new URL("../examples/radio.riv", import.meta.url));
const SAMPLE = { bytesBase64: SKY_BYTES.toString("base64") };

function semanticTabs(movie) {
  return movie.semanticNodes()
    .filter((node) =>
      node.role === 12 &&
      Array.isArray(node.actions) &&
      node.actions.includes("tap")
    )
    .map((node) => ({
      label: node.label,
      key: node.key,
      x: node.x,
      y: node.y,
      width: node.width,
      height: node.height,
    }));
}

const probe = new Movie(SKY_BYTES);
probe.select(0, -1, 0);
const MODES = semanticTabs(probe).map((tab) => tab.label);
const INITIAL_MODE = probe.vmGet("mode").enum_value;
probe.dispose();

function boardToClient(rect, boardX, boardY) {
  const scale = Math.min(rect.width / BOARD_WIDTH, rect.height / BOARD_HEIGHT);
  return {
    clientX: rect.left + rect.width / 2 + (boardX - BOARD_WIDTH / 2) * scale,
    clientY: rect.top + rect.height / 2 + (boardY - BOARD_HEIGHT / 2) * scale,
  };
}

function createHarness(width, height, rect) {
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext("2d");
  const target = new EventTarget();
  const counts = new Map();
  canvas.style = {};
  canvas.getBoundingClientRect = () => ({
    x: rect.left,
    y: rect.top,
    left: rect.left,
    top: rect.top,
    right: rect.left + rect.width,
    bottom: rect.top + rect.height,
    width: rect.width,
    height: rect.height,
  });
  canvas.addEventListener = (type, listener, options) => {
    counts.set(type, (counts.get(type) ?? 0) + 1);
    target.addEventListener(type, listener, options);
  };
  canvas.removeEventListener = (type, listener, options) => {
    const count = counts.get(type) ?? 0;
    if (count > 1) counts.set(type, count - 1);
    else counts.delete(type);
    target.removeEventListener(type, listener, options);
  };
  canvas.dispatchEvent = (event) => target.dispatchEvent(event);
  canvas.setPointerCapture = () => {};
  canvas.hasPointerCapture = () => false;
  canvas.releasePointerCapture = () => {};
  function pointer(type, boardX, boardY) {
    const event = new Event(type);
    Object.assign(event, boardToClient(rect, boardX, boardY), {
      isPrimary: true,
      button: 0,
      buttons: type === "pointerdown" ? 1 : 0,
      pointerId: 7,
    });
    canvas.dispatchEvent(event);
  }
  return {
    canvas,
    snapshot: () => Buffer.from(ctx.getImageData(0, 0, canvas.width, canvas.height).data),
    click(boardX, boardY) {
      pointer("pointerdown", boardX, boardY);
      pointer("pointerup", boardX, boardY);
    },
    listenerCount: () => [...counts.values()].reduce((total, count) => total + count, 0),
  };
}

function referenceSky(width, height) {
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext("2d");
  const movie = new Movie(SKY_BYTES);
  movie.select(0, -1, 0);
  const tabs = semanticTabs(movie);
  const draw = () => drawFrame(ctx, movie.board, movie.picture());
  draw();
  return {
    movie,
    tabs,
    draw,
    mode: () => movie.vmGet("mode").enum_value,
    snapshot: () => Buffer.from(ctx.getImageData(0, 0, canvas.width, canvas.height).data),
    tap(label) {
      const tab = tabs.find((item) => item.label === label);
      assert.ok(tab, `missing sky semantic tab ${label}`);
      assert.equal(movie.semanticAction(tab.key, "tap"), true);
    },
  };
}

function assertSamePixels(actual, expected, label) {
  if (Buffer.compare(actual, expected) === 0) return;
  let changed = 0;
  for (let i = 0; i < actual.length; i++) {
    if (actual[i] !== expected[i]) changed++;
  }
  assert.fail(`${label}: ${changed} of ${actual.length} channels differ from the runtime frame`);
}

function assertDifferentPixels(actual, previous, label) {
  assert.ok(Buffer.compare(actual, previous) !== 0, `${label}: frame pixels did not change`);
}

function installAnimationFrames() {
  const savedRequest = globalThis.requestAnimationFrame;
  const savedCancel = globalThis.cancelAnimationFrame;
  const pending = new Map();
  let nextId = 1;
  let clock = 1000;
  globalThis.requestAnimationFrame = (callback) => {
    const id = nextId++;
    pending.set(id, callback);
    return id;
  };
  globalThis.cancelAnimationFrame = (id) => {
    pending.delete(id);
  };
  return {
    pending: () => pending.size,
    pump(steps, stepMs) {
      for (let i = 0; i < steps; i++) {
        clock += stepMs;
        const callbacks = [...pending.values()];
        pending.clear();
        for (const callback of callbacks) callback(clock);
      }
    },
    restore() {
      if (savedRequest === undefined) delete globalThis.requestAnimationFrame;
      else globalThis.requestAnimationFrame = savedRequest;
      if (savedCancel === undefined) delete globalThis.cancelAnimationFrame;
      else globalThis.cancelAnimationFrame = savedCancel;
    },
  };
}

test("showcase Rive stage taps real sky semantic modes and renders their runtime frames", async (t) => {
  assert.deepEqual(MODES, ["Dawn", "Day", "Night"]);
  assert.equal(INITIAL_MODE, "Dawn");
  const harness = createHarness(420, 252, { left: 0, top: 0, width: 420, height: 252 });
  const states = [];
  const statuses = [];
  let stage;
  let reference;
  t.after(() => {
    stage?.dispose();
    reference?.movie.dispose();
  });
  stage = await createRiveStage({
    canvas: harness.canvas,
    sample: SAMPLE,
    reduced: true,
    paused: true,
    onState: (state) => states.push(state),
    onStatus: (status) => statuses.push(status),
  });
  reference = referenceSky(420, 252);

  assert.deepEqual(statuses, [{ state: "ready" }]);
  assert.equal(stage.getState().mode, INITIAL_MODE);
  assert.equal(stage.getState().ready, true);
  assert.equal(stage.getState().playing, false);
  assert.equal(states.at(-1).mode, INITIAL_MODE);
  assert.equal(states.at(-1).ready, true);
  assert.ok(Array.isArray(states.at(-1).events));
  let previous = harness.snapshot();
  assertSamePixels(previous, reference.snapshot(), "initial Dawn frame");
  for (const label of ["Day", "Night", "Dawn"]) {
    const beforeMs = stage.getState().timeMs;
    assert.equal(stage.setMode(label), true);
    const settleMs = stage.getState().timeMs - beforeMs;
    assert.ok(settleMs >= 400 && settleMs <= 500, `${label} settle took ${settleMs} ms`);
    reference.tap(label);
    reference.movie.advance(settleMs / 1000);
    reference.draw();
    assert.equal(stage.getState().mode, label);
    assert.equal(stage.getState().mode, reference.mode());
    assert.equal(states.at(-1).mode, label);
    const frame = harness.snapshot();
    assertDifferentPixels(frame, previous, `${label} selection`);
    assertSamePixels(frame, reference.snapshot(), `${label} settled frame`);
    previous = frame;
  }
  const beforeInvalid = harness.snapshot();
  const stateBeforeInvalid = stage.getState();
  assert.equal(stage.setMode("Noon"), false);
  assert.equal(stage.getState().mode, stateBeforeInvalid.mode);
  assert.equal(stage.getState().timeMs, stateBeforeInvalid.timeMs);
  assertSamePixels(harness.snapshot(), beforeInvalid, "invalid mode");
});

test("showcase Rive stage pointer clicks hit real sky tabs under reduced motion", async (t) => {
  const frames = installAnimationFrames();
  const rect = { left: 37, top: 19, width: 420, height: 260 };
  const harness = createHarness(420, 252, rect);
  const states = [];
  const statuses = [];
  let stage;
  let reference;
  t.after(() => {
    stage?.dispose();
    reference?.movie.dispose();
    frames.restore();
  });
  stage = await createRiveStage({
    canvas: harness.canvas,
    sample: SAMPLE,
    reduced: true,
    paused: false,
    onState: (state) => states.push(state),
    onStatus: (status) => statuses.push(status),
  });
  reference = referenceSky(420, 252);

  assert.deepEqual(statuses, [{ state: "ready" }]);
  assert.equal(stage.getState().playing, false);
  let previous = harness.snapshot();
  assertSamePixels(previous, reference.snapshot(), "initial reduced frame");
  for (const label of ["Day", "Night", "Dawn"]) {
    const tab = reference.tabs.find((item) => item.label === label);
    assert.ok(tab, `missing sky semantic tab ${label}`);
    const boardX = tab.x + tab.width / 2;
    const boardY = tab.y + tab.height / 2;
    const beforeMs = stage.getState().timeMs;
    harness.click(boardX, boardY);
    const settleMs = stage.getState().timeMs - beforeMs;
    assert.ok(settleMs >= 400 && settleMs <= 500, `${label} pointer settle took ${settleMs} ms`);
    reference.movie.pointerDown(boardX, boardY, 0);
    assert.equal(reference.movie.pointerUp(boardX, boardY, 0), true);
    assert.equal(reference.mode(), label);
    reference.movie.advance(settleMs / 1000);
    reference.draw();
    assert.equal(stage.getState().mode, label);
    assert.equal(states.at(-1).mode, label);
    const frame = harness.snapshot();
    assertDifferentPixels(frame, previous, `${label} pointer selection`);
    assertSamePixels(frame, reference.snapshot(), `${label} pointer settled frame`);
    previous = frame;
    const settledAt = stage.getState().timeMs;
    frames.pump(10, 20);
    assert.equal(stage.getState().timeMs, settledAt, "reduced motion advanced while idle");
    assert.equal(stage.getState().playing, false);
  }
  assert.ok(harness.listenerCount() > 0);
  const lastTab = reference.tabs.find((item) => item.label === "Dawn");
  const lastPoint = [lastTab.x + lastTab.width / 2, lastTab.y + lastTab.height / 2];
  const lastState = stage.getState();
  stage.dispose();
  assert.equal(harness.listenerCount(), 0);
  assert.equal(stage.getState().ready, false);
  harness.click(lastPoint[0], lastPoint[1]);
  assert.equal(stage.getState().mode, lastState.mode);
  assert.equal(stage.getState().timeMs, lastState.timeMs);
  assert.equal(frames.pending(), 0);
});

test("showcase Rive stage stops ambient frames when paused and settles a pointer mode change once", async (t) => {
  const frames = installAnimationFrames();
  const rect = { left: 12, top: 8, width: 420, height: 252 };
  const harness = createHarness(420, 252, rect);
  const states = [];
  const statuses = [];
  let stage;
  let reference;
  t.after(() => {
    stage?.dispose();
    reference?.movie.dispose();
    frames.restore();
  });
  stage = await createRiveStage({
    canvas: harness.canvas,
    sample: SAMPLE,
    reduced: false,
    paused: false,
    onState: (state) => states.push(state),
    onStatus: (status) => statuses.push(status),
  });
  reference = referenceSky(420, 252);

  assert.deepEqual(statuses, [{ state: "ready" }]);
  assert.equal(stage.getState().playing, true);
  assert.equal(frames.pending(), 1);
  const startedAt = stage.getState().timeMs;
  frames.pump(6, 20);
  const runningAt = stage.getState().timeMs;
  assert.ok(runningAt > startedAt, "ambient frames did not advance runtime time");
  assert.equal(stage.getState().playing, true);

  stage.setPaused(true);
  assert.equal(stage.getState().playing, false);
  const pausedAt = stage.getState().timeMs;
  frames.pump(20, 25);
  assert.equal(stage.getState().timeMs, pausedAt, "paused stage kept advancing");
  const heldFrame = harness.snapshot();

  const tab = reference.tabs.find((item) => item.label === "Day");
  assert.ok(tab, "missing sky Day tab");
  harness.click(tab.x + tab.width / 2, tab.y + tab.height / 2);
  const clicked = stage.getState();
  assert.equal(clicked.mode, "Day");
  const settleMs = clicked.timeMs - pausedAt;
  assert.ok(settleMs >= 400 && settleMs <= 500, `paused click settle took ${settleMs} ms`);
  assertDifferentPixels(harness.snapshot(), heldFrame, "paused pointer selection");
  const dayFrame = harness.snapshot();
  frames.pump(20, 25);
  assert.equal(stage.getState().timeMs, clicked.timeMs, "paused stage kept advancing after settle");
  assertSamePixels(harness.snapshot(), dayFrame, "paused settled frame");

  stage.setPaused(false);
  assert.equal(stage.getState().playing, true);
  assert.ok(frames.pending() >= 1);
  const resumedAt = stage.getState().timeMs;
  frames.pump(6, 20);
  assert.ok(stage.getState().timeMs > resumedAt, "resumed stage did not advance");
  stage.setPaused(true);
  const heldAt = stage.getState().timeMs;
  frames.pump(10, 20);
  assert.equal(stage.getState().timeMs, heldAt, "pause did not stop resumed frames");
  assert.equal(states.at(-1).mode, "Day");

  stage.dispose();
  assert.equal(frames.pending(), 0);
  assert.equal(harness.listenerCount(), 0);
});

test("showcase radio redraws the real sample for each tuned frequency", (t) => {
  const canvas = createCanvas(960, 600);
  const referenceCanvas = createCanvas(960, 600);
  const ctx = canvas.getContext("2d");
  const referenceCtx = referenceCanvas.getContext("2d");
  const reference = new Movie(RADIO_BYTES);
  reference.select(0, -1, 0);
  t.after(() => reference.dispose());
  const radio = createRadio(canvas, RADIO_BYTES.toString("base64"));
  t.after(() => radio.dispose());
  const snapshot = (context) => Buffer.from(context.getImageData(0, 0, 960, 600).data);
  const tuneReference = (mhz) => {
    reference.input(0, mhz);
    reference.advance(1 / 60);
    drawFrame(referenceCtx, reference.board, reference.picture());
  };

  radio.tune(93);
  tuneReference(93);
  const first = snapshot(ctx);
  assertSamePixels(first, snapshot(referenceCtx), "tuned 93 MHz frame");

  radio.tune(104);
  tuneReference(104);
  const second = snapshot(ctx);
  assertSamePixels(second, snapshot(referenceCtx), "tuned 104 MHz frame");
  assertDifferentPixels(second, first, "tuning frequency");
});
