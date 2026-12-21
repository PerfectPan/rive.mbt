import test from "node:test";
import assert from "node:assert/strict";
import {Board,packBoards} from "../tools/artboards/format.mjs";
import {Movie} from "../packages/host/runtime.mjs";
import {compare} from "./reference.mjs";
import {addLayoutBox,assertStrictPixels} from "./layout-fixtures.mjs";

function cards(virtual, buffer, path) {
  const host = new Board("Host", 160, 120, { 583: 1 });
  host.records[1][1][494] = host.add(420, { 5: 0 });
  host.paint(0, "efefef");
  const view = addLayoutBox(host, 0, "Viewport", { width: 160, height: 120, clip: true });
  const content = addLayoutBox(host, view.id, "Content", {
    width: 160, height: 120, style: { 598: 0, 607: 1, 608: 3, 656: 2 },
  });
  host.add(521, { 5: content.id, 850: virtual, 221: buffer });
  const line = host.add(3, { 5: 0 });
  const contour = host.add(16, { 5: line, 32: 0 });
  host.add(5, { 5: contour, 24: 10, 25: 20 });
  host.add(5, { 5: contour, 24: 100, 25: 160 });
  const list = host.add(559, { 4: "Rows", 5: content.id });
  host.add(447, { 586: 800, 588: [1, 0], 660: 0 });
  if (path) host.add(625, { 5: list, 173: line });
  else host.add(606, { 5: list, 862: 1, 860: 30 });
  const row = new Board("Card", 60, 20, { 583: 0 });
  row.records[1][1][494] = row.add(420, { 5: 0 });
  row.paint(0, "ef804d");
  const slot = addLayoutBox(row, 0, "Target", { width: 32, height: 18, fill: "5b3635" });
  row.add(653, { 5: slot.id, 1033: 7 });
  row.add(668, { 5: slot.id, 982: 11, 983: "Item" });
  for (const b of [host, row]) {
    b.add(53, { 55: "SM" });
    b.add(57);
    b.add(63);
  }
  return packBoards([host, row], [
    [568, { 662: "Count", 816: 0 }], [435, { 557: "Row" }], [437, { 4: "Default", 566: 0 }],
    [435, { 557: "Host" }], [431, { 557: "count" }], [437, { 4: "Default", 566: 1 }],
    [442, { 554: 0, 575: 20 }],
  ]);
}

for (const [virtual, buffer, path, count, x, y] of [
  [false, 0, true, 20, 10, 20], [true, 0, true, 6, 0, 0],
  [true, 1, true, 7, 0, 0], [true, 0, false, 4, 0, 0],
]) {
  test(`list placement with virtualization=${virtual}, buffer=${buffer}, path=${path}`, async () => {
    const bytes = cards(virtual, buffer, path);
    const m = new Movie(bytes);
    try {
      m.select(0, -1, 0);
      const drawn = m.picture(0.064).draws.filter(d => d.paints[0]?.stops[0]?.argb === 0xffef804d);
      assert.equal(drawn.length, count);
      const t = drawn[0].transform;
      assert.deepEqual([t.x, t.y], [x, y]);
      if (virtual) {
        assert.deepEqual([t.a, t.b, t.c, t.d], [1, 0, 0, 1]);
        assert.deepEqual(drawn[0].paths[0].segments[2], path ? [60, 20] : [160, 30]);
        assert.ok(m.focusNext());
        assert.deepEqual(m.focusBounds(), [0, 0, 32, 18]);
        assert.equal(m.semanticNodes()[0].y, 0);
      }
      assertStrictPixels("list placement", await compare(bytes, {
        bind: true, machine: 0,
        steps: [{ dt: 0.064 }, { dt: 0.016, update(_, movie, state) {
          state.pointerScroll(65, 40, 0, -90, 1, false, 0, 0);
          assert.ok(movie.scroll(65, 40, 0, -90));
        } }, { dt: 0.25 }],
      }));
    } finally {
      m.dispose();
    }
  });
}
