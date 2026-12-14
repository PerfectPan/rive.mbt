import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../web/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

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
