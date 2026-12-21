import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";

function pathList(moving) {
  const host = new Board("Host", 160, 120, { 583: 1 });
  host.add(420, { 5: 0 });
  const view = addLayoutBox(host, 0, "View", { width: 160, height: 120, clip: true });
  const content = addLayoutBox(host, view.id, "Content", { width: 160, height: 320, style: { 598: 0 } });
  host.add(521, { 5: content.id });
  const parent = moving ? addLayoutBox(host, content.id, "Line", { width: 160, height: 10 }).id : 0;
  const line = host.path(parent, "272727", [[10, 170], [110, 170]], 1);
  const list = host.add(559, { 4: "Rows", 5: content.id });
  host.add(447, { 586: 800, 588: [1, 0], 660: 0 });
  host.add(625, { 5: list, 173: line.id });
  const row = new Board("Row", 32, 20, { 583: 0 });
  row.add(420, { 5: 0 });
  const box = addLayoutBox(row, 0, "Target", { width: 32, height: 20, fill: "ff2255" });
  row.add(653, { 5: box.id, 1033: 7 });
  row.add(668, { 5: box.id, 982: 11, 983: "Row" });
  for (const b of [host, row]) {
    b.add(53, { 55: "Interact" });
    b.add(57);
    b.add(63);
  }
  return packBoards([host, row], [
    [568, { 662: "Count", 816: 0 }],
    [435, { 557: "Row" }], [437, { 4: "Default", 566: 0 }],
    [435, { 557: "Host" }], [431, { 557: "count" }], [437, { 4: "Default", 566: 1 }],
    [442, { 554: 0, 575: 2 }],
  ]);
}

test("revealing a row along a path uses its constrained position", () => {
  for (const moving of [false, true]) {
    const m = new Movie(pathList(moving));
    try {
      m.select(0, -1, 0);
      m.picture(0);
      m.picture(0);
      assert.deepEqual(m.semanticNodes().map(n => n.y), [170, 170]);
      assert.ok(m.focusNext());
      for (let i = 0; i < 4; i++) m.picture(0.016);
      // Why: revealing the row shifts its host up by 70. A path inside a
      // scrolling child also moves by 70 before its points are sampled.
      const y = moving ? 30 : 100;
      assert.deepEqual(m.focusBounds(), [10, y, 42, y + 20]);
      assert.deepEqual(m.semanticNodes().map(n => n.y), [y, y]);
      assert.deepEqual(m.picture().layouts.filter(b => b.name === "Target").map(b => b.y), [y, y]);
      if (moving) {
        assert.ok(m.focusNext());
        assert.deepEqual(m.focusBounds(), [110, 30, 142, 50]);
      }
    } finally {
      m.dispose();
    }
  }
});
