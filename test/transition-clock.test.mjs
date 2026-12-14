import assert from "node:assert/strict";
import test from "node:test";
import { Board } from "../tools/artboards/format.mjs";
import { Movie } from "../web/runtime.mjs";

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
