import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function loopingScene(speed = 2) {
  const board = new Board("Clock", 320, 90);
  const cursor = board.rect(0, 24, 45, 24, 24, 4, "ff8131");
  const group = board.add(548, { 5: 0 });
  const fire = board.add(613, { 4: "Fire", 5: group });
  board.clip("Drive", 120, [[cursor.id, 13, [[0, 24], [120, 296]]]], 1, { 58: speed });
  board.add(25, { 51: fire });
  board.add(26, { 53: 869 });
  for (const frame of [0, 24, 30, 60, 90, 120]) board.add(171, { 67: frame });
  board.add(53, { 55: "Machine" });
  board.add(57);
  board.add(63);
  board.add(65, { 151: 3 });
  board.add(62);
  board.add(64);
  board.add(61, { 149: 0 });
  return board;
}

// In the native runtime both the closing key and the next opening key
// belong to the step that moves the square back to the left.
for (const mode of ["clip", "machine"]) {
  test("the " + mode + " wraps its picture and callbacks together at double speed", async () => {
    const bytes = loopingScene().bytes();
    for (const [dt, last, count, after] of [[1 / 60, 60, 5, 28.53326], [0.016, 125, 11, 28.35155]]) {
      const observed = [];
      const steps = Array.from({ length: last + 1 }, (_, i) => ({
        dt,
        inspect({ movie, picture }) {
          if (i + 1 < last) return;
          const x = picture.draws.find(d => d.id === 1).transform.x;
          observed.push([x, movie.componentProp("Fire", 870)]);
          assert.deepEqual(movie.picture(), picture);
        },
      }));
      const frames = await compare(bytes, { [mode]: 0, steps });
      assert.deepEqual(observed.map(([, fires]) => fires), [count, count + 2]);
      assert.ok(Math.abs(observed[0][0] - 296) < 0.001);
      assert.ok(Math.abs(observed[1][0] - after) < 0.001);
      assertStrictPixels(mode, frames);
    }
  });
}

test("a nested timeline reverses without wrapping its picture before its callbacks", async () => {
  const host = new Board("Parent", 320, 90);
  const slot = host.add(92, { 4: "Child", 5: 0, 197: 1 });
  host.add(96, { 5: slot, 198: 0, 201: 1 });
  const bytes = packBoards([host, loopingScene(-2)]);
  const counts = [];
  const steps = Array.from({ length: 61 }, (_, i) => ({
    dt: 1 / 60,
    inspect({ movie }) {
      if (i >= 59) counts.push(movie.componentProp("Fire", 870, "Child"));
    },
  }));
  assertStrictPixels("nested reverse", await compare(bytes, { steps }));
  assert.deepEqual(counts, [5, 7]);
});

test("a late remap replays the following pose without moving its clock or firing twice", () => {
  const models = [
    [435, { 557: "Input" }], [431, { 557: "t" }],
    [437, { 4: "Default", 566: 0 }], [442, { 5: 0, 554: 0 }],
  ];
  const host = new Board("Parent", 320, 90, { 583: 0 });
  const slot = host.add(92, { 4: "Child", 5: 0, 197: 1 });
  host.add(98, { 5: slot, 198: 0 });
  host.add(447, { 586: 202, 588: [0, 0] });
  host.add(96, { 5: slot, 198: 0, 201: 1 });
  host.add(53, { 55: "Machine" });
  host.add(57);
  host.add(63);
  const m = new Movie(packBoards([host, loopingScene()], models));
  try {
    m.select(0, -1, 0);
    const fires = () => m.componentProp("Fire", 870, "Child");
    for (let step = 1; step <= 61; step++) {
      m.vmSetNumber("t", step % 2 * 0.5);
      const frame = m.picture(1 / 60);
      if (step === 60) {
        assert.ok(Math.abs(frame.draws[0].transform.x - 296) < 0.001);
        assert.equal(fires(), 5);
      }
    }
    assert.equal(fires(), 7);
    m.picture(0.8, true);
    assert.equal(fires(), 7);
    assert.deepEqual(m.events(), []);
  } finally {
    m.dispose();
  }
});
