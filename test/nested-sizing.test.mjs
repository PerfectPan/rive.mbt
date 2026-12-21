import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";

function pair(row, parentScale, instanceScale) {
  const child = new Board("Card", 63, 41);
  const style = child.add(420, { 5: 0, 655: 1, 656: 1, 607: 3, 608: 3 });
  child.records[1][1][494] = style;
  addLayoutBox(child, 0, "Marker", { width: 23, height: 17 });

  const host = new Board("Root", 260, 270);
  const direction = row ? 2 : 0;
  const root = host.add(420, { 5: 0, 598: direction });
  host.records[1][1][494] = root;
  const axis = scale => row ? { 655: scale, 607: 3 } : { 656: scale, 608: 3 };
  const wrapper = addLayoutBox(host, 0, "Box", {
    width: 234, height: 232, style: { 598: direction, ...axis(parentScale) },
  });
  for (const name of ["A", "B"]) {
    host.add(452, {
      4: name, 5: wrapper.id, 197: 1,
      667: row ? instanceScale : 1,
      668: row ? 1 : instanceScale,
    });
  }
  addLayoutBox(host, 0, "End", { width: 50, height: 50, style: axis(1) });
  return packBoards([host, child]);
}

test("a nested instance defaults to fixed size even when its artboard fills", () => {
  // Why: a fill instance contributes its child's content to the parent flex
  // basis. A missing scale override contributes the authored dimension.
  for (const [row, parent, scale, extent, size] of [
    [false, 2, undefined, 82, 41], [false, 2, 1, 34, 17],
    [false, 1, undefined, 176, 41], [false, 1, 1, 152, 76],
    [true, 2, undefined, 126, 63], [true, 2, 1, 46, 23],
    [true, 1, undefined, 193, 63], [true, 1, 1, 153, 76.5],
  ]) {
    const m = new Movie(pair(row, parent, scale));
    try {
      m.select(0);
      const boxes = m.picture(0).layouts;
      const box = name => boxes.find(b => b.name === name);
      const length = row ? "width" : "height";
      const start = row ? "x" : "y";
      assert.equal(box("Box")[length], extent);
      assert.equal(box("End")[start], extent);
      assert.equal(box("A")[length], size);
      assert.equal(box("B")[start], size);
      assert.equal(box("B")[length], size);
    } finally {
      m.dispose();
    }
  }
});
