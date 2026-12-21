import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function wrappedCards(row, outer, nested, count, spacing) {
  const padding = spacing ? { 512: 8, 513: 12, 514: 6, 515: 4, 617: 1, 618: 1, 619: 1, 620: 1 } : {};
  const margin = spacing ? { 508: 3, 509: 1, 510: 2, 511: 1, 613: 1, 614: 1, 615: 1, 616: 1 } : {};
  const host = new Board("Host", 300, 260);
  const card = new Board("Card", 112, 70);
  card.paint(0, "eff6ff");
  host.paint(0, "0f172a");
  const direction = row ? 0 : 2;
  card.records[1][1][494] = card.add(420, { 5: 0 });
  host.records[1][1][494] = host.add(420, { 5: 0, 598: direction });
  const axes = (w, h) => ({ 607: w ? 3 : 1, 608: h ? 3 : 1, 655: w, 656: h });
  const parent = addLayoutBox(host, 0, "Parent", {
    width: 300, height: 260,
    style: { 598: direction, ...axes(row ? outer : 2, row ? 2 : outer) },
  });
  const list = addLayoutBox(host, parent.id, "List", {
    style: {
      ...padding, 598: row ? 2 : 0, 604: spacing === "reverse" ? 2 : 1, 498: 10, 625: 1, 499: 8, 626: 1,
      632: 1, ...axes(row ? 1 : 2, row ? 2 : 1),
    },
  });
  for (let i = 0; i < count; i++) {
    const item = addLayoutBox(host, list.id, "Item" + i, {
      width: 112, height: 70,
      fill: nested ? undefined : ["3377ee", "f97733", "81cc44"][i % 3],
      style: { ...margin, ...(nested ? axes(2, 2) : axes(0, 0)) },
    });
    if (nested) host.add(452, { 4: "Child" + i, 5: item.id, 197: 1 });
  }
  return packBoards([host, card]);
}

test("content-sized flex parents include every wrapped line and cross-axis gap", async () => {
  for (const nested of [false, true]) {
    for (const [row, outer, count, width, height, x, y, spacing] of [
      [true, 2, 2, 234, 70, 122, 0],
      [true, 0, 3, 300, 148, 94, 78],
      [true, 2, 5, 300, 226, 94, 156],
      [false, 2, 3, 112, 226, 0, 156],
      [false, 1, 5, 234, 260, 122, 78],
      [false, 2, 5, 234, 260, 122, 78],
      [true, 2, 5, 300, 245, 93, 5, "reverse"],
      [false, 2, 5, 262, 260, 136, 89, "normal"],
      [false, 2, 5, 262, 260, 14, 89, "reverse"],
    ]) {
      const data = wrappedCards(row, outer, nested, count, spacing);
      const m = new Movie(data);
      const tag = JSON.stringify({ row, outer, count, nested, spacing });
      try {
        m.select(0);
        const boxes = m.picture(0).layouts;
        const box = name => boxes.find(b => b.name === name);
        for (const name of ["List", "Parent"]) {
          assert.deepEqual([box(name).width, box(name).height], [width, height], tag);
        }
        const last = box("Item" + (count - 1));
        assert.deepEqual([last.x, last.y, last.width, last.height], [x, y, 112, 70], tag);
        assertStrictPixels(tag, await compare(data));
      } finally {
        m.dispose();
      }
    }
  }
});

function withRail(row, count) {
  const board = new Board("Rows", row ? 420 : 300, row ? count * 160 : 420);
  board.records[1][1][494] = board.add(420, { 5: 0, 598: row ? 0 : 2 });
  const size = (main, cross) => row ? { width: main, height: cross } : { width: cross, height: main };
  const flex = { 607: 3, 608: 3, 655: row ? 1 : 2, 656: row ? 2 : 1, 598: row ? 2 : 0 };
  for (let i = 0; i < count; i++) {
    const parent = addLayoutBox(board, 0, "Parent", { style: flex, fill: "384067" });
    addLayoutBox(board, parent.id, "Rail", { ...size(120, 40), fill: "218860" });
    if (count > 1) addLayoutBox(board, parent.id, "Spacer", {
      ...size(0, 40), fracW: 1, style: { 607: 3, 655: 1 },
    });
    const wrap = addLayoutBox(board, parent.id, "List", {
      fracW: 1, fracH: 1,
      style: { ...flex, 604: 1, 498: row ? 10 : 8, 499: row ? 8 : 10, 625: 1, 626: 1 },
    });
    for (let j = 0; j < 3; j++) {
      addLayoutBox(board, wrap.id, "Card", { ...size(112, 70), fill: "c8e2b6" });
    }
  }
  if (count === 1) addLayoutBox(board, 0, "After", { ...size(120, 12), fill: "f82378" });
  return board.bytes();
}

test("a fixed sibling reduces the line length before the parent measures the wrapped child", async () => {
  for (const row of [true, false]) {
    const bytes = withRail(row, 1);
    const m = new Movie(bytes);
    try {
      m.select(0);
      const boxes = m.picture().layouts;
      const box = name => boxes.find(b => b.name === name);
      assert.equal(box("List")[row ? "width" : "height"], 300);
      assert.equal(box("Parent")[row ? "height" : "width"], 148);
      assert.equal(box("After")[row ? "y" : "x"], 148);
      assertStrictPixels("wrapped child with a rail", await compare(bytes));
    } finally {
      m.dispose();
    }
  }
});

test("repeated independent rows keep their measured height throughout the board", () => {
  const m = new Movie(withRail(true, 70));
  try {
    m.select(0);
    const rows = m.picture().layouts.filter(b => b.name === "Parent");
    assert.equal(rows.length, 70);
    for (const [i, box] of rows.entries()) {
      assert.deepEqual([box.y, box.height], [i * 148, 148], "row " + i);
    }
  } finally {
    m.dispose();
  }
});
