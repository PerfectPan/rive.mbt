import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

// Two static poses, 2 s and 1 s long, and the transitions between them. Both
// durations are bound to the view model's `duration` number. The file authors
// 800 ms, which applies when no duration bind is present.
function toggled({
  initial = 500, percentage = false, flags, record = 447, property = 158, path = [0, 0],
  converters = [], converter,
} = {}) {
  const b = new Board("Animated", 240, 100, { 583: 0 });
  const { id } = b.rect(0, 40, 50, 24, 24, 0, "42b883");
  b.clip("First", 120, [[id, 13, [[0, 40]]]]);
  b.clip("Last", 60, [[id, 13, [[0, 200]]]]);
  b.add(53, { 55: "Toggle" });
  b.add(59, { 138: "go" });
  b.add(57);
  for (const i of [0, 1]) {
    b.add(61, { 149: i });
    b.add(65, { 151: 1 - i, 152: percentage ? 2 : 0, 158: percentage ? 80 : 800 });
    b.add(record, { 586: property, 587: flags, 588: path, 660: converter });
    b.add(71, { 155: 0, 156: i });
  }
  b.add(62);
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  return packBoards([b], [
    ...converters,
    [435, { 557: "Root" }],
    [431, { 557: "duration" }],
    [437, { 4: "First", 566: 0 }],
    [442, { 554: 0, 575: initial }],
  ]);
}

// Run a script and return x after each numeric step. `go` toggles the input,
// `set` writes the bound number and `reset` binds a new default instance.
function play(bytes, script) {
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    const seen = [];
    for (const cmd of script) {
      if (cmd === "reset") m.resetViewModel();
      else if (typeof cmd === "string") m.input(0, +cmd.slice(3));
      else if (Array.isArray(cmd)) m.vmSetNumber("duration", cmd[1]);
      else {
        const picture = m.picture(cmd);
        assert.deepEqual(m.picture(), picture);
        seen.push(picture.draws[0].transform.x);
      }
    }
    return seen;
  } finally {
    m.dispose();
  }
}

function checkPositions(actual, expected) {
  assert.equal(actual.length, expected.length);
  for (const [i, x] of actual.entries()) {
    assert.ok(Math.abs(x - expected[i]) < 0.002, `frame ${i}: ${x} vs ${expected[i]}`);
  }
}

test("a bound transition duration follows its view model number", () => {
  // Whole milliseconds replace the authored 800 ms, in both directions.
  assert.deepEqual(
    play(toggled(), [0, "go 1", 0, 0.125, 0.125, 0.125, 0.125, "go 0", 0, 0.125, 0.125, 0.125, 0.125]),
    [40, 40, 80, 120, 160, 200, 200, 160, 120, 80, 40],
  );
  // A zero or negative duration makes the transition immediate.
  for (const initial of [0, -2]) {
    assert.deepEqual(play(toggled({ initial }), [0, "go 1", 0, 0.125, "go 0", 0, 0.125]), [40, 200, 200, 40, 40]);
  }
  // A percentage is of the departing animation's duration: 25% of 2 s going
  // out and of 1 s coming back.
  assert.deepEqual(
    play(toggled({ initial: 25, percentage: true }), [0, "go 1", 0, 0.125, 0.125, 0.125, 0.125, "go 0", 0, 0.125, 0.125]),
    [40, 40, 80, 120, 160, 200, 200, 120, 40],
  );
  // 166.6 ms rounds to 167 ms.
  checkPositions(
    play(toggled({ initial: 166.6 }), [0, "go 1", 0.001, 0.001, ...Array(6).fill(0.04)]),
    [40, 40.958084, 41.916168, 80.239517, 118.56287, 156.88623, 195.20958, 200, 200],
  );
  // Each player reads its own instance.
  const short = new Movie(toggled()), long = new Movie(toggled());
  try {
    short.select(0, -1, 0);
    long.select(0, -1, 0);
    short.vmSetNumber("duration", 250);
    long.vmSetNumber("duration", 1000);
    short.input(0, 1);
    long.input(0, 1);
    assert.equal(short.picture(0.125).draws[0].transform.x, 120);
    assert.equal(long.picture(0.125).draws[0].transform.x, 60);
  } finally {
    short.dispose();
    long.dispose();
  }
});

test("a duration that changes rescales only the remaining mix", () => {
  // Shortened after 125 ms: the mix is a quarter done and the next step adds
  // half, instead of recomputing the elapsed 125 ms over the new duration.
  assert.deepEqual(
    play(toggled(), [0, "go 1", 0.125, ["set", 250], 0, 0.125, 0.125, "go 0", 0, 0.125, 0.125]),
    [40, 80, 80, 160, 200, 200, 120, 40],
  );
  assert.deepEqual(
    play(toggled({ initial: 250 }), [0, "go 1", 0.125, ["set", 500], 0, 0.125, 0.125, "go 0", 0, 0.125, 0.125, 0.125, 0.125]),
    [40, 120, 120, 160, 200, 200, 160, 120, 80, 40],
  );
  // Zero finishes the mix at the destination and makes the way back immediate.
  assert.deepEqual(
    play(toggled(), [0, "go 1", 0.125, ["set", 0], 0, 0.125, "go 0", 0, 0.125]),
    [40, 80, 200, 200, 40, 40],
  );
  // Restoring a positive duration also affects the way back.
  assert.deepEqual(
    play(toggled({ initial: 0 }), [0, "go 1", 0.125, ["set", 500], "go 0", 0, 0.125, 0.125, 0.125, 0.125]),
    [40, 200, 200, 160, 120, 80, 40],
  );
  // A new view model instance keeps the proportion already mixed and supplies
  // its own default duration to the rest.
  assert.deepEqual(
    play(toggled(), [0, ["set", 250], "go 1", 0.125, "reset", 0, 0.125, 0.125]),
    [40, 120, 120, 160, 200],
  );
  // A `Once` bind keeps the value it first read.
  assert.deepEqual(
    play(toggled({ flags: 4 }), [0, ["set", 250], "go 1", 0.125, 0.125, 0.125, 0.125]),
    [40, 80, 120, 160, 200],
  );
});

test("a duration bind that writes nothing leaves zero, and other properties stay authored", () => {
  const immediate = [0, "go 1", 0, 0.125];
  const expected = [40, 200, 200];
  // Toward the source only.
  assert.deepEqual(play(toggled({ flags: 1 }), immediate), expected);
  // A plain DataBind has no source path.
  assert.deepEqual(play(toggled({ record: 446 }), immediate), expected);
  // A path that does not resolve.
  assert.deepEqual(play(toggled({ path: [7, 0] }), immediate), expected);
  assert.deepEqual(play(toggled({ path: [] }), immediate), expected);
  // The exit time is bound instead, so the duration stays 800 ms.
  assert.deepEqual(play(toggled({ property: 160 }), immediate), [40, 40, 65]);
});

test("a duration changed mid-transition matches official pixels", async () => {
  const bytes = toggled();
  const change = (vm, movie) => {
    vm.number("duration").value = 250;
    movie.vmSetNumber("duration", 250);
  };
  assertStrictPixels("bound duration", await compare(bytes, {
    machine: 0,
    bind: true,
    steps: [{ dt: 0 }, { dt: 0.125, input: [0, 1] }, { dt: 0.125, update: change }, { dt: 0 }, { dt: 0.125 }, { dt: 0.125 }],
  }));
});

test("the duration binding advances its converter once per frame on each edge", async () => {
  const tween = [534, { 756: 0.5 }];
  const both = [[499, {}], [498, { 679: 1 }], [498, { 679: 2 }]];
  const add = [[536, {}], [545, {}], [541, {}], [543, { 777: 100 }]];
  const edits = { 4: 1000, 8: 200, 18: 600 };
  for (const [name, converters, expected] of [
    ["tween", [tween], [100, 117.3913, 181.81818, 57.691193]],
    ["tween then double", [...both, tween, [500, { 681: 2, 682: 2 }]], [70, 78.695648, 151.22519, 200]],
    ["add then tween", [...both, ...add, tween], [88, 102.28572, 185.18518, 96.545174]],
  ]) {
    const bytes = toggled({ initial: 400, converters, converter: 0 });
    const observed = [];
    const steps = Array.from({ length: 28 }, (_, i) => ({
      dt: i < 2 ? 0.016 : 0.05,
      input: i === 2 ? [0, 1] : i === 15 ? [0, 0] : undefined,
      update(vm, movie) {
        if (!(i in edits)) return;
        vm.number("duration").value = edits[i];
        movie.vmSetNumber("duration", edits[i]);
      },
      inspect({ movie, picture }) {
        if (!i) assert.deepEqual(movie.board.warnings, []);
        assert.deepEqual(movie.picture(), picture);
        if ([4, 5, 15, 19].includes(i)) observed.push(picture.draws[0].transform.x);
      },
    }));
    const metrics = await compare(bytes, { bind: true, machine: 0, steps });
    checkPositions(observed, expected);
    assertStrictPixels(name, metrics);
  }
});

test("duration bindings report converters that are missing or disabled", () => {
  for (const converters of [
    [],
    [[629, {}]],
    [[499, {}], [498, { 679: 1 }], [629, {}]],
  ]) {
    const movie = new Movie(toggled({ converters, converter: 0 }));
    try {
      movie.select(0, -1, 0);
      assert.ok(movie.board.warnings.includes("DataConverter"));
      movie.input(0, 1);
      assert.equal(movie.picture(0.125).draws[0].transform.x, 80);
    } finally {
      movie.dispose();
    }
  }
});
