import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

// The upper box blends two poses by position. The lower one blends a moving
// clip directly. Both drivers refer to the same converter definition.
function blended(converters, flags) {
  const board = new Board("VM blend", 210, 120, { 583: 0 });
  const a = board.rect(0, 30, 35, 28, 28, 0, "22c55e", { 4: "Position" }).id;
  const b = board.rect(0, 30, 85, 28, 28, 0, "f59e0b", { 4: "Weight" }).id;
  board.clip("Left", 60, [[a, 13, [[0, 30, 0]]]]);
  board.clip("Right", 60, [[a, 13, [[0, 170, 0]]]]);
  board.clip("Moving", 60, [[b, 13, [[0, 170], [30, 30], [60, 170]]]]);
  board.add(53, { 55: "SM" });
  for (const i of [0, 1]) {
    board.add(57);
    if (i) board.add(73);
    board.add(473);
    board.add(447, { 586: 636, 587: flags, 588: [0, i], 660: 0 });
    if (i) {
      board.add(77, { 165: 2, 298: 2 });
    } else {
      board.add(528);
      board.add(75, { 165: 0, 166: 0 });
      board.add(75, { 165: 1, 166: 100 });
    }
    board.add(62);
    board.add(63);
    board.add(65, { 151: 0 });
    board.add(64);
  }
  return packBoards([board], [
    ...converters,
    [435, { 557: "Drive" }],
    [431, { 557: "pos" }], [431, { 557: "mix" }], [431, { 557: "duration" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 25 }], [442, { 554: 1, 575: 0 }], [442, { 554: 2, 575: 0.5 }],
  ]);
}

test("one-dimensional and direct blend drivers retain separate converter progress", async () => {
  const tween = [534, { 756: 0.25 }];
  const item = [498, { 679: 1 }];
  const edits = {
    10: { pos: 75, mix: 25 }, 16: { pos: 100 }, 22: { mix: 100 },
    37: { duration: 0.125 }, 39: { pos: 0, mix: 0 }, 45: { pos: 50 },
    66: { duration: 0 }, 67: { mix: 100, pos: 10 },
  };
  for (const [name, records, flags] of [
    ["linear", [tween]],
    ["twice", [[499, {}], item, item, tween]],
    ["once", [tween], 4],
    ["live parameter", [tween, [447, { 586: 756, 588: [0, 2] }]]],
    ["once with live duration", [tween, [447, { 586: 756, 588: [0, 2] }]], 4],
    ["fixed parameter", [tween, [447, { 586: 756, 587: 4, 588: [0, 2] }]]],
    ["once on both", [tween, [447, { 586: 756, 587: 4, 588: [0, 2] }]], 4],
  ]) {
    const steps = Array.from({ length: 75 }, (_, i) => ({
      dt: 1 / 60,
      update(vm, movie) {
        for (const [key, value] of Object.entries(edits[i] ?? {})) {
          vm.number(key).value = value;
          movie.vmSetNumber(key, value);
        }
      },
      inspect({ art, movie, picture }) {
        if (!i) assert.deepEqual(movie.board.warnings, []);
        assert.deepEqual(movie.picture(), picture);
        for (const [shape, id] of [["Position", 1], ["Weight", 5]]) {
          const at = art.transformComponent(shape).worldTransform();
          const x = at.tx;
          at.delete();
          const got = picture.draws.find(d => d.id === id).transform.x;
          assert.ok(Math.abs(got - x) < 0.002, `${name} ${shape} at ${i}: ${got} vs ${x}`);
        }
      },
    }));
    const frames = await compare(blended(records, flags), { machine: 0, bind: true, steps });
    assertStrictPixels(name, frames);
  }
});

test("a broken blend driver keeps its converter diagnostic", () => {
  for (const records of [[], [[499, {}], [498, { 679: 1 }], [629, {}]]]) {
    const movie = new Movie(blended(records));
    try {
      movie.select(0, -1, 0);
      assert.ok(movie.board.warnings.includes("DataConverter"));
      assert.ok(movie.picture(0.1).draws.every(d => Number.isFinite(d.transform.x)));
    } finally {
      movie.dispose();
    }
  }
});
