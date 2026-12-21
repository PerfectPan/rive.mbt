import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";

test("a discarded target, interleaved machine and duplicate out-of-order keys do not redirect a binding", () => {
  const b = new Board("Host", 200, 120, { 583: 0 });
  const id = b.rect(0, 0, 40, 20, 30, 0, "32dddd").id;
  for (const clip of [0, 1]) {
    b.add(31, { 55: "Time" + clip, 56: 60, 57: 60 });
    b.add(25, { 51: id });
    b.add(26, { 53: 14 });
    b.add(30, { 67: 0, 68: 1, 70: 123 });
    b.add(447, { 586: 70, 588: [0, 1 - clip] });
    b.add(30, { 67: 60, 68: 1, 69: 888, 70: 0 });
    b.add(25, { 51: id });
    b.add(26, { 53: 13 });
    b.add(30, { 67: 60, 68: 1, 70: 129 });
    b.add(30, { 67: 0, 68: 1, 70: 10 + clip });
    b.add(447, { 586: 70, 588: [0, clip] });
    if (clip === 0) {
      b.add(30, { 67: 0, 68: 1, 70: 15 });
      b.add(447, { 586: 70, 588: [0, 2] });
      b.add(53, { 55: "SM" });
      b.add(57);
      b.add(63);
    }
  }
  const movie = new Movie(packBoards([b], [
    [435, { 557: "VM" }], [431, { 557: "first" }], [431, { 557: "second" }],
    [431, { 557: "later" }],
    [437, { 4: "Default", 566: 0 }], [442, { 554: 0, 575: 23 }], [442, { 554: 1, 575: 77 }],
    [442, { 554: 2, 575: 150 }],
  ]));
  try {
    // Why: the first duplicate supplies the value at frame zero, but the
    // second is the left endpoint of the segment that follows.
    for (const [clip, first, middle] of [[0, 23, 139.5], [1, 77, 103]]) {
      movie.select(0, clip);
      const at = dt => movie.picture(dt).draws[0].transform;
      const start = at(0);
      assert.deepEqual([start.x, start.y], [first, 40]);
      assert.equal(at(0.5).x, middle);
    }
  } finally {
    movie.dispose();
  }
});

test("two named instances of one board keep same-named joysticks independent", () => {
  const child = new Board("Child", 200, 100);
  const dot = child.rect(0, 0, 20, 20, 20, 0, "44aaee", { 4: "dot" }).id;
  const horizontal = child.add(148, { 4: "stick", 5: 0, 301: 0 });
  const vertical = child.add(148, { 4: "stick", 5: 0, 301: 1 });
  child.clip("x", 60, [[dot, 13, [[0, 10], [60, 90]]]], 0);
  child.clip("y", 60, [[dot, 14, [[0, 20], [60, 80]]]], 0);
  const host = new Board("Host", 400, 100);
  host.add(92, { 4: "left", 5: 0, 197: 0 });
  host.add(92, { 4: "right", 5: 0, 13: 200, 197: 0 });
  const m = new Movie(packBoards([child, host]));
  try {
    m.select(1);
    const xy = path => [13, 14].map(id => m.componentProp("dot", id, path));
    assert.deepEqual(xy("left"), [50, 50]);
    assert.ok(m.setJoystick(horizontal, 1, 0, "left"));
    assert.deepEqual(xy("left"), [90, 50]);
    assert.ok(m.setJoystick(vertical, -1, 0, "left"));
    assert.deepEqual(xy("left"), [90, 20]);
    assert.deepEqual(xy("right"), [50, 50]);
    assert.equal(m.setJoystick(horizontal, 0, 0, "left/missing"), false);
    assert.deepEqual(xy("left"), [90, 20]);
    assert.ok(m.setJoystick(horizontal, -1, 0, "right"));
    m.picture(0);
    assert.deepEqual(xy("right"), [10, 50]);
    assert.deepEqual(xy("left"), [90, 20]);
  } finally {
    m.dispose();
  }
});
