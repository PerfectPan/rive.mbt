import assert from "node:assert/strict";
import test from "node:test";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

const value = (x) => [543, { 777: x }];
const input = [545, {}];
const operation = (type) => [541, { 775: type }];
const call = (type) => [542, { 776: type }];
const open = [544, {}];
const close = [540, {}];
const separator = [538, {}];
const add = operation(0);
const subtract = operation(1);
const multiply = operation(2);
const divide = operation(3);
const modulo = operation(4);
// A formula's value token, then the bind through which it reads `path`.
const bound = (path, converter) => [
  [543, {}], [447, { 586: 777, 588: path, 660: converter }],
];

// Converter IDs count definitions, excluding their tokens and bindings.
function file() {
  const records = [];
  let count = 0;
  return {
    records,
    converter(record) {
      records.push(record);
      return count++;
    },
  };
}

const formula = (f, tokens) => {
  const id = f.converter([536, {}]);
  for (const token of tokens) f.records.push(token);
  return id;
};
const group = (f, ...items) => {
  const id = f.converter([499, {}]);
  for (const item of items) f.records.push([498, { 679: item }]);
  return id;
};
const plus1 = (f) => formula(f, [input, add, value(1)]);

// `value` starts at 4, `a` at 3 and `b` at 1.
function model() {
  return [
    [435, { 557: "VM" }], [431, { 557: "value" }], [431, { 557: "a" }], [431, { 557: "b" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 4 }], [442, { 554: 1, 575: 3 }], [442, { 554: 2, 575: 1 }],
  ];
}

// A board with one red square per entry, at `x`, whose x reads `path` through
// `converter`. A bind record is written right after the object it is on and
// takes no component slot, so the shapes are the ids 1, 5, 9, ... and the ids
// of what follows a bind are counted here.
function player(f, ...squares) {
  const board = new Board("Main", 400, 100, { 583: 0 });
  let shape = 1;
  for (const { converter, flags = 0, path = [0, 0], x = 1 } of squares) {
    board.add(3, { 5: 0, 13: x, 14: 50 });
    board.add(447, { 586: 13, 587: flags, 588: path, 660: converter });
    board.add(20, { 5: shape });
    board.add(7, { 5: shape, 20: 10, 21: 10 });
    board.add(18, { 5: shape + 1, 37: 0xff000000 });
    shape += 4;
  }
  const movie = new Movie(packBoards([board], [...f.records, ...model()]));
  movie.select(0);
  return movie;
}
const x = (movie, square = 0) => movie.picture(0).draws.find((d) => d.id === 1 + 4 * square).transform.x;
const xs = (movie) => [0, 1, 2].map((square) => x(movie, square));
// What a formula answers for an input, as the pinned runtime printed it.
const matches = (actual, expected) =>
  Math.abs(actual - expected) <= Math.max(1e-5, Math.abs(expected) * 2e-6);

// A player with one square per formula, each bound to its own converter.
const boardOf = (formulas) => {
  const f = file();
  return player(f, ...formulas.map((tokens) => ({ converter: formula(f, tokens) })));
};

test("formula tokens read from the file stream evaluate as the pinned runtime does", () => {
  // What tells the records apart: the operation and function keys, the
  // parenthesis and separator records that carry no property, the order of a
  // call's arguments, and a value token with no value, without which it is 1.
  // The arithmetic itself is covered beside the evaluator.
  const cases = [
    ["1 + input * 2", [value(1), add, input, multiply, value(2)], [9, -23.5, 0.5]],
    ["(1 + input) * 2", [open, value(1), add, input, close, multiply, value(2)], [10, -22.5, 1.5]],
    ["input % 3", [input, modulo, value(3)], [1, 2.75, 2.75]],
    ["min(max(input, 2), 10) + round(2.6)", [call(0), call(1), input, separator, value(2), close, separator, value(10), close, add, call(2), value(2.6), close], [7, 5, 5]],
    ["pow(input, 2)", [call(6), input, separator, value(2), close], [16, 150.0625, 0.0625]],
    ["atan2(input, 2)", [call(15), input, separator, value(2), close], [1.1071488, -1.4089589, -0.124355]],
    ["ceil(input)", [call(3), input, close], [4, -12, 0]],
    ["input + value", [input, add, value(undefined)], [5, -11.25, 0.75]],
    ["value(-1) * input", [value(-1), multiply, input], [-4, 12.25, 0.25]],
  ];
  const movie = boardOf(cases.map(([, tokens]) => tokens));
  try {
    for (const [i, at] of [4, -12.25, -0.25].entries()) {
      if (i) movie.vmSetNumber("value", at);
      const frame = movie.picture(0);
      cases.forEach(([name, , expected], square) =>
        assert.ok(matches(x(movie, square), expected[i]), `${name}(${at}) = ${x(movie, square)}, not ${expected[i]}`));
      assert.deepEqual(movie.picture(), frame);
    }
    assert.deepEqual(movie.board.warnings, []);
  } finally {
    movie.dispose();
  }
});

test("an incomplete or malformed formula passes its input through", () => {
  // An operation without its second value, nothing, two values with none, an
  // unmatched or an empty parenthesis.
  const passes = [[input, add], [], [input, input], [input, close], [open, close]];
  const movie = boardOf(passes);
  try {
    assert.deepEqual([0, 1, 2, 3, 4].map((square) => x(movie, square)), [4, 4, 4, 4, 4]);
    movie.vmSetNumber("value", -2);
    assert.deepEqual([0, 1, 2, 3, 4].map((square) => x(movie, square)), [-2, -2, -2, -2, -2]);
    assert.deepEqual(movie.board.warnings, []);
  } finally {
    movie.dispose();
  }
  // A call or parenthesis that is never closed keeps what it grouped. A call
  // of two values that has only one left answers 0.
  const kept = boardOf([
    [open, input, add, value(2)],
    [call(1), input, separator, value(2)],
    [call(6), input],
    [call(15), value(3)],
  ]);
  try {
    assert.deepEqual([0, 1, 2, 3].map((square) => x(kept, square)), [6, 4, 0, 0]);
  } finally {
    kept.dispose();
  }
});

test("formula values bound to view model properties follow them in each player and both directions", () => {
  // 0: input * a - input * b. 1: (0 + a) + (0 + b) + input.
  // 2: input + value * 10, the value read through converter 3.
  const f = file();
  const difference = formula(f, [
    input, multiply, ...bound([0, 1]), subtract, input, multiply, ...bound([0, 2]),
  ]);
  const sum = formula(f, [...bound([0, 1]), add, ...bound([0, 2]), add, input]);
  const through = formula(f, [input, add, ...bound([0, 0], 3)]);
  f.converter([500, { 681: 10, 682: 2 }]);
  const movie = player(
    f, { converter: difference }, { converter: sum, x: 2 }, { converter: through, x: 3 },
  );
  const peer = player(f, { converter: difference });
  try {
    assert.deepEqual(xs(movie), [8, 8, 44]);
    movie.vmSetNumber("value", -12.25);
    assert.deepEqual(xs(movie), [-24.5, -8.25, -134.75]);
    movie.vmSetNumber("value", 101);
    assert.deepEqual(xs(movie), [202, 105, 1111]);
    // The bound values are read again on every frame.
    movie.vmSetNumber("a", 1.5);
    assert.deepEqual(xs(movie), [50.5, 103.5, 1111]);
    movie.vmSetNumber("b", -5);
    assert.deepEqual(xs(movie), [656.5, 97.5, 1111]);
    assert.deepEqual(movie.board.warnings, []);
    // The other player reads the a and b of its own instance.
    peer.vmSetNumber("value", 101);
    assert.equal(x(peer), 202);
  } finally {
    movie.dispose();
    peer.dispose();
  }

  // A bind that writes to the source runs the same formula. x + 10 reaches
  // the property, from the x of each player.
  const g = file();
  const plus10 = formula(g, [input, add, value(10)]);
  const five = player(g, { converter: plus10, flags: 1, x: 5 });
  const seven = player(g, { converter: plus10, flags: 1, x: 7 });
  try {
    assert.equal(five.vmGet("value").number, 15);
    assert.equal(seven.vmGet("value").number, 17);
    // Reading again does not add once more.
    five.picture(0);
    assert.equal(five.vmGet("value").number, 15);
  } finally {
    five.dispose();
    seven.dispose();
  }
});

test("an operation and a range mapper read the value their own bind writes", () => {
  // 0: input + a. 1: [0, a] of the input, as a share of 100. 2: both.
  const f = file();
  const operation = f.converter([500, { 682: 0 }]);
  f.records.push([447, { 586: 681, 588: [0, 1] }]);
  const share = f.converter([519, { 716: 0, 718: 0, 719: 100 }]);
  f.records.push([447, { 586: 717, 588: [0, 1] }]);
  const both = group(f, operation, share);
  const movie = player(f, { converter: operation }, { converter: share, x: 2 }, { converter: both, x: 3 });
  try {
    const near = (actual, expected) => assert.ok(matches(actual, expected), `${actual} != ${expected}`);
    const read = () => {
      const [a, b, c] = xs(movie);
      near(a, 7);
      near(b, 100 * 4 / 3);
      near(c, 100 * 7 / 3);
    };
    read();
    movie.vmSetNumber("a", 8);
    near(xs(movie)[0], 12);
    near(xs(movie)[1], 50);
    near(xs(movie)[2], 150);
    movie.vmSetNumber("a", 0.25);
    near(xs(movie)[0], 4.25);
    near(xs(movie)[1], 1600);
    near(xs(movie)[2], 1700);
    assert.deepEqual(movie.board.warnings, []);
  } finally {
    movie.dispose();
  }
  // Written back to the source, the operation reads the same bound value.
  const g = file();
  const back = g.converter([500, { 682: 0 }]);
  g.records.push([447, { 586: 681, 588: [0, 1] }]);
  const source = player(g, { converter: back, flags: 1, x: 5 });
  try {
    assert.equal(source.vmGet("value").number, 8);
  } finally {
    source.dispose();
  }
});

test("a group shares one budget and cuts a path that returns to it", () => {
  const run = (build) => {
    const f = file();
    const movie = player(f, { converter: build(f) });
    try {
      const frame = movie.picture(0);
      const result = x(movie);
      assert.deepEqual(movie.picture(), frame);
      assert.deepEqual(movie.board.warnings, []);
      return result;
    } finally {
      movie.dispose();
    }
  };
  assert.equal(run((f) => group(f, plus1(f), plus1(f), plus1(f))), 7);
  // A group that lists itself adds once: by the time it meets itself it is
  // already being evaluated. Without the cut every level up to the converter
  // depth would add.
  assert.equal(run((f) => {
    const id = plus1(f);
    const loop = group(f, id);
    f.records.push([498, { 679: loop }]);
    return loop;
  }), 5);
  assert.equal(run((f) => {
    const inner = plus1(f);
    const cycle = f.converter([499, {}]);
    f.records.push([498, { 679: cycle }], [498, { 679: inner }]);
    return cycle;
  }), 5);
  // Sixteen nested groups still reach the formula. One more is past the
  // converter depth, so what it passes down is left as it is.
  const nested = (layers) => (f) => {
    let id = plus1(f);
    for (let i = 0; i < layers; i++) id = group(f, id);
    return id;
  };
  assert.equal(run(nested(16)), 5);
  assert.equal(run(nested(17)), 4);
  assert.equal(run(nested(200)), 4);
  // A long expression keeps all of its steps: a sum of sixty thousand inputs.
  const sum = [];
  for (let i = 0; i < 60000; i++) sum.push(input, add);
  sum.push(input);
  assert.equal(run((f) => group(f, formula(f, sum))), 240004);
});

test("groups that fan out on every level stop at the shared budget", () => {
  // Why: a depth cap alone would allow 4^16 increments. No one branch
  // should consume a separate budget from the other branches.
  const f = file();
  let top = plus1(f);
  for (let level = 0; level < 16; level++) top = group(f, top, top, top, top);
  const movie = player(f, { converter: top });
  try {
    const first = x(movie);
    assert.ok(first > 4 && first <= 4 + 128, String(first));
    assert.equal(x(movie), first);
    assert.deepEqual(movie.board.warnings, []);
  } finally {
    movie.dispose();
  }
});

test("a group reports a missing or unsupported member and still runs the rest", () => {
  const warning = (build) => {
    const f = file();
    const movie = player(f, { converter: build(f) });
    try {
      return [movie.board.warnings.includes("DataConverter"), x(movie)];
    } finally {
      movie.dispose();
    }
  };
  const after = (...members) => (f) => group(f, plus1(f), ...members.map((m) => (typeof m === "function" ? m(f) : m)));
  // Supported converters around a formula, and a group that leads back to
  // itself, are no defect.
  assert.deepEqual(warning(after((f) => f.converter([500, { 681: 1, 682: 0 }]))), [false, 6]);
  assert.deepEqual(warning((f) => group(f, group(f, plus1(f)))), [false, 5]);
  // A disabled script inside a group keeps the diagnostic even when
  // another member of the group produced a usable value.
  const disabled = (f) => f.converter([629, {}]);
  assert.deepEqual(warning(after(disabled)), [true, 5]);
  assert.deepEqual(warning((f) => group(f, group(f, plus1(f)), disabled(f))), [true, 5]);
  assert.deepEqual(warning(after(9)), [true, 5]);
  // A formula that calls random cannot be reproduced.
  const random = (f) => formula(f, [call(16), input, close]);
  assert.deepEqual(warning(random), [true, 4]);
  assert.deepEqual(warning((f) => group(f, random(f))), [true, 4]);
});

test("results outside the float range and unknown steps leave a finite value", () => {
  // 0: input / 0. 1: sqrt(-1). 2: input and input under an operation the
  // runtime does not know, which answers 0.
  const f = file();
  const over = formula(f, [input, divide, value(0)]);
  const gap = formula(f, [call(5), value(-1), close]);
  const unknown = formula(f, [input, operation(77), input]);
  const movie = player(f, { converter: over }, { converter: gap, x: 2 }, { converter: unknown, x: 3 });
  try {
    // What is not a number is not written: the authored x stays.
    assert.deepEqual(xs(movie), [1, 2, 0]);
    movie.vmSetNumber("value", 0);
    assert.deepEqual(xs(movie), [1, 2, 0]);
    assert.deepEqual(movie.board.warnings, []);
  } finally {
    movie.dispose();
  }
});
