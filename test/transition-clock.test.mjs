import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { Movie } from "../packages/host/runtime.mjs";

function chain({ gate = false, exit = 100, speed = 1, loop = 0 } = {}) {
  const b = new Board("Timing", 450, 90);
  const pad = b.rect(0, 30, 40, 20, 20, 0, "1199aa");
  const signals = ["First", "Second", "Third"].map(name => b.add(128, { 4: name, 5: 0 }));
  for (const [i, event] of signals.entries()) {
    const frames = i === 2 ? 60 : 10;
    const start = 30 + i * 100;
    b.clip("Step " + i, frames, [[pad.id, 13, [[0, start], [frames, start + frames]]]],
      i === 2 ? 0 : loop, { 58: i === 2 ? 1 : speed });
    b.add(25, { 51: event });
    b.add(26, { 53: 395 });
    b.add(171, { 67: 1 });
  }
  b.add(53, { 55: "Timing" });
  if (gate) b.add(59, { 138: "run" });
  b.add(57);
  b.add(63);
  b.add(65, { 151: 3 });
  b.add(64);
  b.add(62);
  for (let i = 0; i < 3; i++) {
    b.add(61, { 149: i });
    if (i === 2) break;
    b.add(65, { 151: 4 + i, 152: 12, 160: exit });
    if (gate) b.add(71, { 155: 0, 156: 0 });
  }
  return b.bytes();
}

function check(options, steps) {
  const m = new Movie(chain(options));
  try {
    m.select(0, -1, 0);
    for (const [dt, clip, x, ...events] of steps) {
      if (dt === "run") m.input(0, 1);
      const p = dt === "run" ? m.picture() : m.picture(dt);
      assert.deepEqual(p.clips, [clip]);
      const actual = p.draws.find(d => d.id === 1).transform.x;
      assert.ok(Math.abs(actual - x) < 0.001, actual + " vs " + x);
      assert.deepEqual(m.picture(), p);
      assert.deepEqual(m.takeEvents().map(e => e.name), events);
    }
  } finally {
    m.dispose();
  }
}

test("time remaining at a clip end advances the next pose and its callbacks once", () => {
  check({}, [[0.1, 0, 36, "First"], [0.1, 1, 132, "Second"],
    [0.1, 1, 138], [0.1, 2, 234, "Third"]]);
  check({}, [[0.36, 2, 231.6, "First", "Second", "Third"], [0, 2, 231.6], [0.016, 2, 232.56]]);
  check({ speed: 2 }, [[0.1, 1, 132, "First", "Second"], [0.1, 2, 232, "Third"]]);
});

test("an early exit or a previously finished clip contributes no extra time", () => {
  check({ speed: 0 }, [[0.35, 0, 30], [1, 0, 30]]);
  check({ exit: 50 }, [[0.1, 1, 130, "First"], [0.1, 2, 230, "Second"], [0.2, 2, 242, "Third"]]);
  check({ gate: true }, [[0.1, 0, 36, "First"], [0.23, 0, 40], [0.1, 0, 40],
    ["run", 1, 130], [0, 1, 130], [0.01, 1, 130.6], [0.02, 1, 131.8, "Second"]]);
});

test("a loop crossing its exit reports the tail and wrap before the incoming callbacks", () => {
  check({ loop: 1 }, [[0.36, 1, 131.6, "First", "First", "Second"],
    [0.17, 2, 231.8, "Second", "Third"], [0.1, 2, 237.8]]);
});

// Each clip loops every 250 ms. A blend can outlast the exit it was
// approaching. The next crossing then depends on which loop is playing.
function recurring({ tween = false, nested = false, inherited = false, speed = 1, percent = false }) {
  const board = new Board("Animated", 240, 100, { 583: 0 });
  const { id } = board.rect(0, 40, 50, 24, 24, 0, "42b883", { 4: "Mover" });
  for (const [i, x] of [40, 200].entries()) {
    board.clip("Clip " + i, 15, [[id, 13, [[0, x]]]], 1, { 58: speed });
  }
  board.add(53, { 55: "Alternate" });
  board.add(57);
  for (const i of [0, 1]) {
    board.add(61, { 149: i });
    board.add(65, { 151: 1 - i, 152: percent ? 12 : 4, 158: 800, 160: percent ? 50 : 250 });
    board.add(447, { 586: 158, 588: [0, 0], 660: tween ? 0 : undefined });
  }
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
  const assets = [
    [435, { 557: "Root" }], [431, { 557: "duration" }],
    [437, { 4: "Default", 566: 0 }], [442, { 554: 0, 575: 400 }],
  ];
  if (tween) assets.unshift([534, { 756: 0.5 }]);
  if (!nested) return packBoards([board], assets);

  const host = new Board("Host", 240, 150, { 583: inherited ? 0 : 1 });
  const values = [0, 50].map(y => {
    const child = host.add(92, { 5: 0, 197: 1, 1014: true, 14: y });
    host.add(95, { 5: child, 198: 0 });
    if (inherited) return;
    const model = host.add(437, { 5: child, 566: 0 });
    return host.add(442, { 5: model, 554: 0, 575: 400 });
  });
  host.add(53, { 55: "Main" });
  host.add(57);
  host.add(63);
  if (inherited) return packBoards([host, board], assets);
  // Insert the bind records last so the two local model slots stay stable.
  for (const i of [1, 0]) {
    host.records.splice(values[i] + 2, 0, [447, { 586: 575, 588: [1, i] }]);
  }
  return packBoards([host, board], [
    ...assets,
    [435, { 557: "Host" }], [431, { 557: "upper" }], [431, { 557: "lower" }],
    [437, { 4: "Default", 566: 1 }], [442, { 554: 0, 575: 400 }], [442, { 554: 1, 575: 400 }],
  ]);
}

function loopSteps(count, edits, inspect) {
  return Array.from({ length: count }, (_, frame) => ({
    dt: 0.05,
    update(vm, movie) {
      for (const [key, value] of Object.entries(edits[frame] ?? {})) {
        vm.number(key).value = value;
        movie.vmSetNumber(key, value);
      }
    },
    inspect({ art, movie, picture }) {
      assert.deepEqual(movie.picture(), picture);
      inspect(art, picture, frame);
    },
  }));
}

test("a protected mix can miss a loop exit and wait for the next one", async () => {
  const edits = { 3: { duration: 1000 }, 12: { duration: 0 }, 22: { duration: 300 }, 32: { duration: 900 } };
  for (const [options, changes] of [
    [{}, edits], [{ tween: true }, edits],
    [{ speed: 2 }, {}], [{ percent: true }, {}],
  ]) {
    const steps = loopSteps(44, changes, (art, picture, frame) => {
      const transform = art.transformComponent("Mover").worldTransform();
      const expected = transform.tx;
      transform.delete();
      const actual = picture.draws[0].transform.x;
      assert.ok(Math.abs(actual - expected) < 0.002, `frame ${frame}: ${actual} vs ${expected}`);
    });
    const frames = await compare(recurring(options), { bind: true, machine: 0, steps });
    assertStrictPixels("loop exit", frames);
  }
});

const localEdits = {
  4: { upper: 1000 }, 8: { lower: 0 }, 14: { upper: 200 },
  20: { lower: 900 }, 30: { upper: 700 },
};

test("nested copies of a loop use their own duration and exit clock", async () => {
  for (const tween of [false, true]) {
    const steps = loopSteps(40, localEdits, (_, picture, frame) => {
      const boxes = [...picture.draws].sort((a, b) => a.transform.y - b.transform.y);
      assert.equal(boxes.length, 2);
      if (frame === 8) {
        const [upper, lower] = boxes.map(d => d.transform.x);
        assert.ok(Math.abs(upper - (tween ? 106.56902 : 72)) < 0.002);
        assert.ok(Math.abs(lower - 120) < 0.002);
      }
    });
    const bytes = recurring({ tween, nested: true });
    assertStrictPixels("nested loop exit", await compare(bytes, { bind: true, machine: 0, steps }));
  }
});

test("an inherited duration reaches both children without a local model write", async () => {
  const edits = { 3: { duration: 1000 }, 12: { duration: 0 } };
  const steps = loopSteps(16, edits, (_, picture, i) => {
    if (i === 12) {
      assert.deepEqual(picture.draws.map(box => box.transform.x), [200, 200]);
    }
  });
  const bytes = recurring({ nested: true, inherited: true });
  assertStrictPixels("inherited duration", await compare(bytes, { bind: true, machine: 0, steps }));
});

test("rebinding while nested durations are changing preserves the running mixes", () => {
  // Pinned C++ positions immediately after a rebind and a subsequent step.
  const expected = new Map([
    [19, [200, 200]], [20, [187.73007, 200]],
    [31, [80, 117.60735]], [32, [98.604652, 108.71846]],
  ]);
  const movie = new Movie(recurring({ nested: true, tween: true }));
  try {
    movie.select(0, -1, 0);
    for (let i = 0; i <= 32; i++) {
      if (i === 18 || i === 31) movie.resetViewModel();
      for (const [key, value] of Object.entries(localEdits[i] ?? {})) movie.vmSetNumber(key, value);
      const frame = movie.picture(0.05);
      if (!expected.has(i)) continue;
      assert.deepEqual(movie.picture(), frame);
      const boxes = [...frame.draws].sort((a, b) => a.transform.y - b.transform.y);
      assert.equal(boxes.length, 2);
      for (const [index, x] of expected.get(i).entries()) {
        const actual = boxes[index].transform.x;
        assert.ok(Math.abs(actual - x) < 0.002, `frame ${i}, row ${index}: ${actual} vs ${x}`);
      }
    }
  } finally {
    movie.dispose();
  }
});
