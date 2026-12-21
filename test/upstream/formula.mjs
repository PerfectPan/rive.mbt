import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const near = (actual, expected, tolerance, message) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${message}: ${actual} != ${expected}`);

// artboard-5 of data_binding_test.riv with `formula_input` = 1.1, as
// "Formula converter" in tests/unit_tests/runtime/data_binding_test.cpp
// lists the thirty result runs.
const results = [
  ["result-run-1", "11.1"], ["result-run-2", "0.11"], ["result-run-3", "-8.9"],
  ["result-run-4", "11"], ["result-run-5", "0.2"], ["result-run-6", "0.891207"],
  ["result-run-7", "0.453596"], ["result-run-8", "1.96476"],
  ["result-run-9", "1.460573"], ["result-run-10", "0.110223"],
  ["result-run-11", "0.10956"], ["result-run-12", "0.03665"],
  ["result-run-13", "1"], ["result-run-14", "-1.1"], ["result-run-15", "1"],
  ["result-run-16", "2"], ["result-run-17", "1"], ["result-run-18", "1.048809"],
  ["result-run-19", "1.21"], ["result-run-20", "3.004166"],
  ["result-run-21", "0.09531"], ["result-run-22", "1.546404"],
  ["result-run-23", "1"], ["result-run-24", "-9565.368164"],
  ["result-run-25", "1.11"], ["result-run-26", "1.557408"],
  ["result-run-27", "0.910958"], ["result-run-28", "0.1"],
  ["result-run-29", "14.993111"], ["result-run-30", "1"],
];

function verifyFormulaRuns(load) {
  const open = () => {
    const player = new Movie(load("data_binding_test.riv"));
    player.select(player.info.boards.findIndex((b) => b.name === "artboard-5"), -1, 0);
    return player;
  };
  const movie = open();
  const peer = open();
  try {
    const index = (name) => movie.board.text_runs.findIndex((r) => r.name === name);
    const texts = () => movie.textRunsByIds(movie.board.text_runs.map((r) => r.id));
    let seen = texts();
    for (const [name, result] of results) {
      assert.equal(seen[index(name)], result, name);
    }
    assert.ok(!movie.board.warnings.includes("DataConverter"));
    movie.picture(0);
    assert.deepEqual(texts(), seen);

    // The formulas read the input on every frame, each player its own.
    movie.vmSetNumber("formula_input", 42.5);
    movie.picture(0);
    seen = texts();
    for (const [name, result] of [
      ["result-run-1", "52.5"], ["result-run-2", "4.25"], ["result-run-3", "32.5"],
      ["result-run-4", "425"], ["result-run-16", "43"], ["result-run-19", "1806.25"],
    ]) {
      assert.equal(seen[index(name)], result, name);
    }
    assert.equal(peer.textRunsByIds([peer.board.text_runs[index("result-run-1")].id])[0], "11.1");
    movie.resetViewModel();
    movie.picture(0);
    assert.equal(texts()[index("result-run-1")], "11.1");
  } finally {
    movie.dispose();
    peer.dispose();
  }
}

// The available width of run 121 is `size3 * end3 - size3 * start3` through
// "trim_size_convert3", which is what lets the text break with the trimmed
// length of the shape.
function verifyBoundWidth(load) {
  const movie = new Movie(load("text_follow_path_shape_length.riv"));
  try {
    movie.select(0, -1, 0);
    movie.picture(0.1);
    for (const [key, value, width] of [
      ["size3", 500, 300], ["end3", 0.7, 250], ["start3", 0.4, 150], ["size3", 200, 60],
    ]) {
      movie.vmSetNumber(key, value);
      const frame = movie.picture(0);
      assert.deepEqual(movie.picture(), frame);
      near(frame.draws.find((d) => d.id === 121).text.width, width, 1e-3, key);
    }
  } finally {
    movie.dispose();
  }
}

// A change to an item updates the sum immediately. Each percentage eases
// from its own value, even for items whose only change is the denominator.
function verifyTotals(load) {
  const movie = new Movie(load("data_viz_demo.riv"));
  try {
    movie.select(0, -1, 0);
    const number = (path) => movie.vmGet(path).number;
    const percentages = () => [1, 2, 3, 4, 5, 6].map((i) => number(`item${i}/percentage`));
    const shares = (values, total) => values.map((value) => (value / total) * 100);
    const checkpoints = new Map([
      // Pinned C++ frames, including a zero step (52) and a second interruption (55).
      [40, [19.43463, 3.88693, 34.98233, 18.37456, 3.88693, 19.43463]],
      [52, [20.62877, 3.82931, 34.46383, 18.10221, 3.82931, 19.14657]],
      [55, [21.21922, 3.80584, 34.25254, 17.88736, 3.80584, 19.02919]],
      [79, [34.96291, 4.16363, 37.47268, 7.65923, 4.16363, 11.57791]],
    ]);
    let atRest = 0;
    let restFrames = 0;
    for (let frame = 0; frame < 126; frame++) {
      if (frame === 40) movie.vmSetNumber("item1/value", 100);
      if (frame === 52) movie.vmSetNumber("item4/value", 12.5);
      if (frame === 55) movie.vmSetNumber("item6/value", 10);
      const picture = movie.picture(frame === 0 || frame === 52 ? 0 : 1 / 60);
      const actual = percentages();
      if (checkpoints.has(frame)) {
        assert.deepEqual(movie.picture(), picture);
        checkpoints.get(frame).forEach((expected, i) =>
          near(actual[i], expected, 2e-3, `frame ${frame}, item ${i + 1}`));
      }
      const values = [1, 2, 3, 4, 5, 6].map((i) => number(`item${i}/value`));
      const total = number("totalValueItems");
      // The sum answers at once, without waiting for the item animation.
      near(total, values.reduce((sum, value) => sum + value, 0), 1e-3, "sum");
      near(
        number("totalPercentageItems"),
        actual.reduce((sum, share) => sum + share, 0),
        1e-3,
        "ratio",
      );
      // Before any edit and after settling, every share is its value over the sum.
      if (frame < 40 || frame > 109) {
        restFrames++;
        if (frame === 0) assert.equal(total, 283);
        if (frame === 125) assert.equal(total, 243.5);
        const expected = shares(values, total);
        actual.forEach((share, i) => {
          if (Math.abs(share - expected[i]) < 2e-3) atRest++;
        });
      }
    }
    assert.equal(restFrames, 56);
    assert.equal(atRest, 56 * 6);
    near(number("totalPercentageItems"), 100, 1e-4, "total share");
    [
      [100, 41.0677605], [11, 4.51745415], [99, 40.6570854],
      [12.5, 5.13347006], [11, 4.51745415], [10, 4.10677624],
    ].forEach(([value, share], i) => {
      near(number(`item${i + 1}/value`), value, 1e-4, `item${i + 1}/value`);
      near(percentages()[i], share, 1e-5, `item${i + 1}/percentage`);
    });
  } finally {
    movie.dispose();
  }
}

export function verifyFormula(load) {
  verifyFormulaRuns(load);
  verifyBoundWidth(load);
  verifyTotals(load);
}
