import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

// A v2 connect for device 0 followed by a single change to button 0.
const press = Uint8Array.of(
  2, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0,
  1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 128, 63,
);

test("an invalid filter never becomes a wildcard or disables valid siblings", () => {
  const max = 0xffffffff;
  for (const [kind, specs, fired] of [
    [17, [{ 1021: 99 }], 0], [17, [{ 1018: 99 }], 0],
    [17, [{ 1021: max }], 0], [17, [{ 1019: max }], 0],
    [15, [{ 971: 0x80000001, 972: 1 }], 0], [15, [{ 971: 65, 972: 1, 973: max }], 0],
    [17, [{ 1021: 99 }, { 1019: 0, 1020: 1 }], 1],
    [15, [{ 971: 0x80000001, 972: 1 }, { 971: 65, 972: 1 }], 1],
    [15, [{ 971: max, 972: 1 }], 1],
  ]) {
    const board = new Board("Filters", 100, 100);
    const target = board.group("Target");
    board.add(653, { 5: target });
    board.add(53, { 55: "Filtered" });
    board.add(59, { 138: "fired" });
    board.add(57);
    board.add(63);
    board.add(654, { 224: target });
    board.add(kind === 17 ? 973 : 665, { 965: kind });
    for (const spec of specs) board.add(kind === 17 ? 974 : 664, spec);
    board.add(117, { 227: 0, 228: 1 });
    const movie = new Movie(board.bytes());
    try {
      movie.select(0, -1, 0);
      assert.equal(movie.board.warnings.includes("Listener"), specs[0][971] !== max);
      assert.ok(movie.focusNext());
      if (kind === 17) assert.ok(movie.submitGamepadsFromBuffer(press));
      else assert.equal(movie.keyInput(65), !!fired);
      assert.deepEqual(movie.picture().inputs, [fired]);
    } finally {
      movie.dispose();
    }
  }
});

test("out-of-range input selectors cannot write a constant or alias button zero", () => {
  const board = new Board("Bad values", 100, 100, { 583: 0 });
  const target = board.group("Target");
  board.add(653, { 5: target });
  board.add(53, { 55: "Values" });
  board.add(57);
  board.add(63);
  board.add(654, { 224: target });
  board.add(973, { 965: 17 });
  board.add(974, { 1019: 0, 1020: 1 });
  board.add(472, { 634: true });
  board.add(447, { 586: 634, 587: 1, 588: [0, 0] });
  board.add(487, { 453: 0xffffffff });
  board.add(473);
  board.add(447, { 586: 636, 587: 1, 588: [0, 1] });
  board.add(487, { 453: 9, 454: 0xffffffff });
  const movie = new Movie(packBoards([board], [
    [435, { 557: "VM" }], [448, { 557: "badSource" }], [431, { 557: "badIndex" }],
    [437, { 566: 0 }], [449, { 554: 0 }], [442, { 554: 1, 575: 9 }],
  ]));
  try {
    movie.select(0, -1, 0);
    assert.ok(movie.board.warnings.includes("Listener"));
    assert.ok(movie.focusNext());
    assert.ok(movie.submitGamepadsFromBuffer(press));
    assert.equal(movie.vmGet("badSource").boolean, false);
    assert.equal(movie.vmGet("badIndex").number, 0);
  } finally {
    movie.dispose();
  }
});

test("capture owns a key through release while unhandled keys reach the parent", () => {
  const model = [
    [500, { 662: "Add one", 681: 1 }],
    [435, { 557: "VM" }],
    [431, { 557: "keyCount" }],
    [448, { 557: "lastKeyDown" }],
    [448, { 557: "isFocused" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 5: 0, 554: 0 }],
    [449, { 5: 0, 554: 1 }],
    [449, { 5: 0, 554: 2 }],
  ];
  const board = new Board("Key routing", 100, 100, { 583: 0 });
  const parent = board.group("Parent");
  board.add(653, { 5: parent, 1033: 6 });
  const child = board.group("Child", 0, 0, parent);
  board.add(653, { 5: child });
  board.add(53, { 55: "Keys" });
  board.add(59, { 138: "capturedX" });
  board.add(59, { 138: "bubbledSpace" });
  board.add(57);
  board.add(63);
  board.add(654, { 224: child });
  board.add(665, { 965: 15 });
  board.add(664, { 971: 65, 972: 5 });
  board.add(473);
  board.add(447, { 586: 636, 587: 1, 588: [0, 0] });
  board.add(447, { 586: 636, 588: [0, 0], 660: 0 });
  board.add(487);
  board.add(472);
  board.add(447, { 586: 634, 587: 1, 588: [0, 1] });
  board.add(487, { 453: 5 });
  board.add(654, { 224: child });
  for (const kind of [13, 14]) board.add(658, { 965: kind });
  board.add(472);
  board.add(447, { 586: 634, 587: 1, 588: [0, 2] });
  board.add(487, { 453: 7 });
  for (const [key, phase, input] of [[88, 1, 0], [32, 0, 1]]) {
    board.add(654, { 224: parent, 535: phase });
    board.add(665, { 965: 15 });
    board.add(664, { 971: key, 972: 1 });
    board.add(117, { 227: input, 228: 1 });
  }
  const m = new Movie(packBoards([board], model));
  try {
    m.select(0, -1, 0);
    assert.deepEqual(m.board.warnings, []);
    assert.ok(m.focusNext());
    assert.equal(m.vmGet("isFocused").boolean, true);
    assert.ok(m.keyInput(65));
    assert.equal(m.vmGet("keyCount").number, 1);
    assert.equal(m.vmGet("lastKeyDown").boolean, true);
    assert.equal(m.keyInput(65, 0, true, true), false);
    assert.equal(m.vmGet("keyCount").number, 1);
    assert.ok(m.keyInput(65, 0, false));
    assert.equal(m.vmGet("keyCount").number, 2);
    assert.equal(m.vmGet("lastKeyDown").boolean, false);
    assert.ok(m.keyInput(88));
    assert.deepEqual(m.picture().inputs, [1, 0]);
    // Why: changing Shift after the press bypasses the original key filter.
    // Only the captured press can claim the repeat and first release.
    assert.ok(m.keyInput(88, 1, true, true));
    assert.ok(m.keyInput(88, 1, false));
    assert.equal(m.keyInput(88, 1, false), false);
    assert.ok(m.keyInput(32));
    assert.deepEqual(m.picture().inputs, [1, 1]);
    m.clearFocus();
    assert.equal(m.vmGet("isFocused").boolean, false);
  } finally {
    m.dispose();
  }
});
