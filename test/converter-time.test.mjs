import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

// One view model with `n` and `sink`, and four converters: 0 eases over a
// second, 1 over half a second, 2 is a group that runs 1 twice, and 3 eases
// what the custom property `out` writes to `sink`.
function easedBoard() {
  const b = new Board("Main", 200, 200, { 583: 0 });
  const assets = [
    [435, { 557: "vm" }],
    [431, { 557: "n" }],
    [431, { 557: "sink" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 5: 0, 554: 0, 575: 0 }],
    [442, { 5: 0, 554: 1, 575: 0 }],
    [534, { 662: "second", 756: 1.0 }],
    [534, { 662: "half", 756: 0.5 }],
    [499, { 662: "twice" }],
    [498, { 679: 1 }],
    [498, { 679: 1 }],
    [534, { 662: "write", 756: 1.0 }],
  ];
  const group = b.add(548, { 4: "Props", 5: 0 });
  const out = b.add(127, { 4: "out", 5: group, 243: 0 });
  const second = b.rect(0, 0, 10, 20, 20, 0, "ff0000").id;
  const twice = b.rect(0, 0, 100, 20, 20, 0, "00ff00").id;
  // Data binds take no component slots. Attach them in reverse order so
  // each insertion still addresses the original record.
  b.records.splice(twice + 2, 0, [447, { 586: 13, 588: [0, 0], 660: 2 }]);
  b.records.splice(second + 2, 0, [447, { 586: 13, 588: [0, 0], 660: 0 }]);
  b.records.splice(out + 2, 0, [447, { 586: 243, 587: 1, 588: [0, 1], 660: 3 }]);
  // `out` steps from 0 to 100 at frame 31 and stays there.
  b.clip("Step", 150, [[out, 243, [[0, 0, 0], [30, 0, 0], [31, 100, 0]]]]);
  return { bytes: packBoards([b], assets), second, twice };
}

const near = (actual, expected) =>
  assert.ok(Math.abs(actual - expected) < 0.001, JSON.stringify({ actual, expected }));

test("a group that uses one interpolator twice gives each item its own clock", () => {
  const { bytes, second, twice } = easedBoard();
  const m = new Movie(bytes);
  try {
    m.select(0);
    assert.deepEqual(m.board.warnings, []);
    const x = (p, id) => p.draws.find(d => d.id === id).transform.x;
    // The first frames with time take the value as it is.
    m.picture(1 / 60);
    m.picture(1 / 60);
    m.vmSetNumber("n", 100);
    const frames = [];
    for (let i = 0; i <= 61; i++) {
      const p = m.picture(1 / 60);
      assert.deepEqual(m.picture(), p);
      frames.push([x(p, second), x(p, twice)]);
    }
    // The frame that takes 100 shows the old value.
    assert.deepEqual(frames[0], [0, 0]);
    // The second item has only the first one's output to ease toward, so it
    // shows the old value once more and then a thirtieth of a thirtieth.
    near(frames[1][0], 100 / 60);
    assert.equal(frames[1][1], 0);
    near(frames[2][1], 100 / 900);
    near(frames[27][1], 30.037971);
    near(frames[59][1], 99.819351);
    // In float32, sixty steps are just short of one second.
    near(frames[60][0], 100);
    assert.equal(frames[60][1], 100);
    assert.deepEqual(frames[61], [100, 100]);
  } finally {
    m.dispose();
  }
});

test("a to-source interpolator eases what an animated property writes", () => {
  const m = new Movie(easedBoard().bytes);
  try {
    m.select(0, 0);
    assert.deepEqual(m.board.warnings, []);
    // Two frames first: they take a value without easing.
    m.picture(1 / 60);
    m.picture(1 / 60);
    const frames = [];
    for (let i = 0; i < 95; i++) {
      const p = m.picture(1 / 60);
      assert.deepEqual(m.picture(), p);
      frames.push([m.componentProp("out", 243), m.vmGet("sink").number]);
    }
    // `out` steps to 100; the write eases there over a second although `out`
    // does not change again.
    const start = frames.findIndex(([out]) => out === 100);
    assert.ok(start > 0 && frames[start - 1][0] === 0);
    assert.equal(frames[start][1], 0);
    near(frames[start + 1][1], 100 / 60);
    near(frames[start + 10][1], 100 / 6);
    near(frames[start + 59][1], 100 * 59 / 60);
    near(frames[start + 60][1], 100);
    assert.equal(frames[start + 61][1], 100);
    assert.equal(frames.at(-1)[1], 100);
  } finally {
    m.dispose();
  }
});

test("players of one file ease independently", () => {
  const { bytes, second } = easedBoard();
  const a = new Movie(bytes);
  const b = new Movie(bytes);
  try {
    for (const m of [a, b]) {
      m.select(0);
      m.picture(1 / 60);
      m.picture(1 / 60);
    }
    a.vmSetNumber("n", 100);
    b.vmSetNumber("n", -100);
    const x = (m, dt) => m.picture(dt).draws.find(d => d.id === second).transform.x;
    assert.equal(x(a, 1 / 60), 0);
    assert.equal(x(b, 1 / 60), 0);
    near(x(a, 1 / 60), 100 / 60);
    near(x(b, 1 / 60), -100 / 60);
    for (let i = 0; i < 58; i++) {
      x(a, 1 / 60);
      x(b, 1 / 60);
    }
    near(x(a, 1 / 60), 100);
    near(x(b, 1 / 60), -100);
    assert.deepEqual([x(a, 1 / 60), x(b, 1 / 60)], [100, -100]);
  } finally {
    a.dispose();
    b.dispose();
  }
});

test("seeking the timeline does not spend time on a bound tween", () => {
  const { bytes, second, twice } = easedBoard();
  const movie = new Movie(bytes);
  try {
    movie.select(0);
    const read = picture => [second, twice].map(id =>
      picture.draws.find(d => d.id === id).transform.x);
    movie.picture(0.05);
    movie.picture(0.05);
    movie.vmSetNumber("n", 100);
    assert.deepEqual(read(movie.picture(0)), [0, 0]);
    assert.deepEqual(read(movie.picture(0.25)), [25, 0]);
    for (const position of [0.77, 0, 0.17]) {
      assert.deepEqual(read(movie.picture(position, true)), [25, 0]);
      assert.deepEqual(read(movie.picture()), [25, 0]);
    }
    assert.deepEqual(read(movie.picture(0)), [25, 0]);
    assert.deepEqual(read(movie.picture(0.25)), [50, 25]);
    assert.deepEqual(read(movie.picture(0.125)), [62.5, 43.75]);
  } finally {
    movie.dispose();
  }
});

function boundPosition(converters) {
  const board = new Board("Value", 270, 100, { 583: 0 });
  const { id } = board.rect(0, 20, 50, 12, 12, 0, "34995c");
  board.records.splice(id + 2, 0, [447, { 586: 13, 588: [0, 0], 660: 0 }]);
  return packBoards([board], [
    ...converters,
    [435, { 557: "Main" }], [431, { 557: "v" }], [431, { 557: "t" }],
    [437, { 4: "First", 566: 0 }], [442, { 554: 0, 575: 20 }], [442, { 554: 1, 575: 0.5 }],
  ]);
}

test("converter parameters retain their own tween and once state", async () => {
  const tween = [534, { 756: 0.25 }];
  const bind = (key, converter, flags) =>
    [447, { 586: key, 587: flags, 588: [0, 1], 660: converter }];
  const scale = [500, { 681: 2, 682: 2 }];
  const formula = [[536, {}], [545, {}], [541, {}], [543, {}]];
  // t supplies the duration, the multiplication factor or the addend.
  const cases = [
    ["bound duration", [tween, bind(756)], 60, 80, 30],
    ["fixed duration", [tween, bind(756, undefined, 4)], 80, 90, 60],
    ["eased duration", [tween, bind(756, 1), tween], 80, 80, 30],
    ["eased multiplier", [scale, bind(681, 1), tween], 37.5, 15, 0],
    ["eased addend", [...formula, bind(777, 1), tween], 100.375, 60.25, 30],
  ];
  // At step 4 the new duration equals the elapsed time. At step 12 a
  // nested parameter reaches zero on the same step as the primary edit.
  const edits = { 2: ["v", 100], 4: ["t", 0.25], 6: ["v", 60], 10: ["t", 0], 12: ["v", 30] };
  for (const [name, records, afterEdit, afterRetarget, afterZero] of cases) {
    const steps = Array.from({ length: 14 }, (_, i) => ({
      dt: 0.125,
      update(vm, movie) {
        if (!edits[i]) return;
        const [key, value] = edits[i];
        vm.number(key).value = value;
        movie.vmSetNumber(key, value);
      },
      inspect({ movie, picture }) {
        if (!i) assert.deepEqual(movie.board.warnings, [], name);
        assert.deepEqual(movie.picture(), picture);
        const x = picture.draws[0].transform.x;
        if (i === 5) near(x, afterEdit);
        if (i === 7) near(x, afterRetarget);
        if (i === 12) near(x, afterZero);
      },
    }));
    assertStrictPixels(name, await compare(boundPosition(records), { bind: true, steps }));
  }
});

function thresholdBoard(converters, flags) {
  const board = new Board("Gate", 240, 100, { 583: 0 });
  const { id } = board.rect(0, 40, 50, 24, 24, 0, "42b883");
  board.clip("Left", 60, [[id, 13, [[0, 40]]]]);
  board.clip("Right", 60, [[id, 13, [[0, 200]]]]);
  board.add(53, { 55: "Gate" });
  board.add(57);
  for (const i of [0, 1]) {
    board.add(61, { 149: i });
    board.add(65, { 151: 1 - i });
    board.add(482, { 650: i === 0 ? 3 : 4 });
    board.add(473);
    board.add(447, { 586: 636, 587: flags, 588: [0, 0], 660: 0 });
    board.add(479);
    board.add(484, { 652: 50 });
  }
  board.add(62);
  board.add(64);
  board.add(63);
  board.add(65, { 151: 0 });
  return packBoards([board], [
    ...converters,
    [435, { 557: "Root" }], [431, { 557: "n" }], [431, { 557: "duration" }],
    [437, { 4: "First", 566: 0 }], [442, { 554: 0, 575: 10 }], [442, { 554: 1, 575: 0.5 }],
  ]);
}

test("inactive conditions keep advancing each step of a converter group", async () => {
  const edits = {
    10: 90, 19: 0, 23: 80, 27: 10, 40: 90, 60: 10, 83: 100, 87: 42,
    93: 70, 103: 40, 125: 100, 142: 12, 160: 60, 177: 32, 192: 82,
  };
  const tween = [534, { 756: 0.25 }];
  const item = [498, { 679: 1 }];
  const duration = (flags, converter) =>
    [447, { 586: 756, 587: flags, 588: [0, 1], 660: converter }];
  const times = {
    9: 0.25, 14: 0, 21: 0.5, 32: 0.125, 48: 0.5, 59: 0, 68: 1,
    110: 0.125, 141: 0, 143: 0.25, 165: 0.5, 189: 0, 209: 0.125,
  };
  for (const [records, changes, flags, length = 80] of [
    [[[499, {}], item, tween], [17, 27, 47, 67]],
    [[[499, {}], item, item, tween], [55, 76]],
    // Once drops a subscription to the primary input. A change to a
    // separately bound duration can still cause a new evaluation.
    [[tween], [], 4],
    [[tween, duration(0)], [14, 32, 59, 110, 141, 151, 209], 4, 215],
    [[[499, {}], item, item, tween, duration(0)], [14, 37, 59, 114, 141, 161, 210], 4, 215],
    [[tween, duration(0)], [14, 19, 43, 60]],
    [[[499, {}], item, tween, duration(4)], [53, 75]],
    [[tween, duration(0, 1), tween], [18, 28, 45, 67, 78]],
  ]) {
    const seen = [];
    let previous = 0;
    const steps = Array.from({ length }, (_, frame) => ({
      dt: 1 / 60,
      update(vm, movie) {
        if (frame in edits) {
          vm.number("n").value = edits[frame];
          movie.vmSetNumber("n", edits[frame]);
        }
        if (frame in times) {
          vm.number("duration").value = times[frame];
          movie.vmSetNumber("duration", times[frame]);
        }
      },
      inspect({ picture }) {
        if (picture.clips[0] !== previous) seen.push(frame);
        previous = picture.clips[0];
      },
    }));
    const frames = await compare(thresholdBoard(records, flags), { machine: 0, bind: true, steps });
    assert.deepEqual(seen, changes);
    assertStrictPixels("gated transitions", frames);
  }
});

test("nested conversion failures stay visible on properties and conditions", () => {
  const tween = [534, { 756: 0.25 }];
  const seconds = [447, { 586: 756, 588: [0, 1], 660: 1 }];
  for (const bytes of [
    boundPosition([tween, seconds]),
    boundPosition([tween, seconds, [629, {}]]),
    thresholdBoard([]),
    thresholdBoard([[499, {}], [498, { 679: 1 }], [629, {}]]),
  ]) {
    const movie = new Movie(bytes);
    try {
      movie.select(0, -1, movie.info.boards[0].machines.length ? 0 : -1);
      assert.ok(movie.board.warnings.includes("DataConverter"));
      assert.ok(Number.isFinite(movie.picture(0.1).draws[0].transform.x));
    } finally {
      movie.dispose();
    }
  }
});
