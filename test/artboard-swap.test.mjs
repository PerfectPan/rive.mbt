import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";

// A click changes only the active view model. No binding writes it back
// to the parent, so a newly allocated model cannot recover the clicked value.
function buttons(local) {
  const models = [
    [435, { 557: "Host" }], [598, { 557: "item" }], [437, { 4: "Default", 566: 0 }], [599, { 5: 0, 554: 0 }],
    [435, { 557: "A" }], [431, { 557: "count" }], [437, { 4: "Default", 566: 1 }], [442, { 5: 0, 554: 0, 575: 3 }],
    [435, { 557: "B" }], [437, { 4: "Default", 566: 2 }],
  ];
  const root = new Board("Main", 120, 120, { 583: 0 });
  const slot = root.add(92, { 4: "Slot", 5: 0, 197: 1, 1014: true });
  root.add(447, { 586: 197, 588: [0, 0] });
  if (local) {
    // The binding record occupies no component slot.
    root.add(437, { 5: slot, 566: 1 });
    root.add(442, { 5: slot + 1, 554: 0, 575: 5 });
  }
  root.add(53, { 55: "Host" });
  root.add(57);
  root.add(63);

  function button(name, model) {
    const board = new Board(name, 100, 100, { 583: model });
    const rect = board.rect(0, 50, 50, 90, 90, 0, "aa3311");
    board.add(127, { 5: 0, 4: "Value", 243: 1 });
    if (model === 1) board.add(447, { 586: 243, 588: [1, 0] });
    board.add(53, { 55: "Drive" });
    board.add(57);
    board.add(63);
    if (model === 1) {
      board.add(114, { 224: rect.id, 225: 6 });
      board.add(473, { 636: 8 });
      board.add(447, { 586: 636, 587: 1, 588: [1, 0] });
      board.add(487);
    }
    return board;
  }
  return packBoards([root, button("ChildA", 1), button("ChildB", 2), button("OtherA", 1)], models);
}

test("a slot keeps its local model across incompatible and empty sources but releases owned defaults", () => {
  for (const local of [true, false]) {
    const m = new Movie(buttons(local));
    try {
      m.select(0, -1, 0);
      const values = [];
      for (const action of [1, "click", 3, 1, 2, 1, "click", -1, 1, 2, 3]) {
        if (action === "click") {
          m.pointerDown(40, 40);
          m.pointerUp(40, 40);
        } else {
          m.vmSetArtboard("item", action);
        }
        m.picture(values.length === 0 ? 0 : 0.016);
        values.push(m.componentProp("Value", 243, "Slot"));
      }
      assert.deepEqual(values, local
        ? [5, 8, 8, 8, 1, 8, 8, null, 8, 1, 8]
        : [3, 8, 8, 8, 1, 3, 8, null, 3, 1, 3]);
    } finally {
      m.dispose();
    }
  }
});
