import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function scrollColumn(name, height = 100, scroll = {}) {
  const board = new Board(name, 100, height);
  board.add(420, { 5: 0 });
  const view = addLayoutBox(board, 0, "View", {
    width: 100, height, style: { 606: true, 607: 1, 608: 1 },
  });
  const content = addLayoutBox(board, view.id, "Content", {
    width: 100, height, style: { 598: 0, 607: 1, 608: 3, 656: 2 },
  });
  board.add(521, { 5: content.id, ...scroll });
  return [board, content.id];
}

function focusableRow(board, parent, height = 80) {
  const { id } = addLayoutBox(board, parent, "Row", {
    width: 100, height, style: { 607: 1, 608: 1 },
  });
  board.add(653, { 5: id, 1033: 7 });
  return id;
}

test("focus follows one nested instance while its siblings move through a viewport", () => {
  const child = new Board("Row", 100, 80);
  child.add(420, { 5: 0, 607: 3, 608: 3, 655: 1, 656: 1 });
  child.add(668, { 5: focusableRow(child, 0), 982: 11, 983: "Item" });
  const [root, content] = scrollColumn("Root", 120);
  for (const name of ["A", "B", "C"]) root.add(452, { 4: name, 5: content, 197: 1, 667: 1 });
  const m = new Movie(packBoards([root, child]));
  try {
    m.select(0);
    m.picture(0);
    for (const [row, offset, y, next] of [
      [0, 0, 0, true], [1, -40, 40, true], [2, -120, 40, true],
      [1, -80, 0, false], [0, 0, 0, false],
    ]) {
      assert.ok(next ? m.focusNext() : m.focusPrevious());
      assert.deepEqual(m.focusBounds(), [0, y, 100, y + 80]);
      const nodes = m.semanticNodes();
      assert.deepEqual(nodes.map(n => n.y), [offset, offset + 80, offset + 160]);
      assert.deepEqual(nodes.filter(n => n.state_flags & 128), [nodes[row]]);
    }
  } finally {
    m.dispose();
  }
});

test("an outer scroll view reveals the inner target after accounting for the inner shift", () => {
  const [child, inner] = scrollColumn("Inner");
  focusableRow(child, inner);
  focusableRow(child, inner);
  const last = focusableRow(child, inner);
  const [root, outer] = scrollColumn("Outer");
  focusableRow(root, outer, 100);
  root.add(452, { 4: "Inner", 5: outer, 197: 1, 667: 1 });
  const m = new Movie(packBoards([root, child]));
  try {
    m.select(0);
    m.picture(0);
    assert.ok(m.focusTarget(last, "Inner"));
    assert.deepEqual(m.focusBounds(), [0, 20, 100, 100]);
  } finally {
    m.dispose();
  }
});

test("focus reveal uses the referenced physics object", () => {
  // Why: a physics type value alone does not instantiate a backboard object.
  // The reference treats it like a scroll with no physics object.
  for (const [scroll, assets, top] of [
    [{}, [], 20], [{ 727: 1 }, [], 20],
    [{ 726: 0 }, [[524, {}]], 80], [{ 726: 0 }, [[525, {}]], 65.6],
  ]) {
    const [board, content] = scrollColumn("Physics", 100, scroll);
    focusableRow(board, content);
    const target = focusableRow(board, content);
    const m = new Movie(packBoards([board], assets));
    try {
      m.select(0);
      assert.ok(m.focusTarget(target));
      m.picture(0.016);
      assert.ok(Math.abs(m.focusBounds()[1] - top) < 0.01, JSON.stringify({ scroll, assets }));
      if (top === 80) {
        assert.ok(m.scroll(50, 50, 0, -90));
        assert.deepEqual(m.focusBounds(), [0, 20, 100, 100]);
      }
    } finally {
      m.dispose();
    }
  }
});

async function checkParticipant(grouped) {
  const [b, rows] = scrollColumn("Slots");
  b.paint(0, "0f172a");
  const group = grouped ? b.group("Wrapper", 0, 0, rows) : rows;
  const shape = b.rect(group, 0, 0, 10, 10, 0, "f97316", { 4: "Row" });
  b.add(1066, { 5: shape.id, 1066: 100, 1067: 100 });
  b.add(668, { 5: shape.id, 982: 1, 983: "Orange" });
  addLayoutBox(b, rows, "End", { width: 100, height: 200 });
  b.add(53, { 55: "Hit" });
  b.add(59, { 138: "rowHit", 141: 0 });
  b.add(57);
  b.add(63);
  b.add(114, { 224: shape.id, 225: 2 });
  b.add(117, { 227: 0, 228: 1 });
  const bytes = b.bytes();
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    m.picture(0);
    assert.ok(m.scroll(50, 50, 0, -50));
    const { draws, layouts } = m.picture();
    // Why: layout sees through a group, but ScrollConstraint registers only
    // its direct providers. The next layout box must move in either case.
    const y = grouped ? 0 : -50;
    assert.equal(layouts.find(b => b.name === "End").y, 50);
    assert.equal(draws.find(d => d.id === shape.id).transform.y, y + 50);
    assert.equal(m.semanticNodes().find(n => n.label === "Orange").y, y);
    assert.equal(m.pointerDown(50, 75), grouped);
    m.pointerUp(50, 75);
    assert.equal(m.pointerDown(50, 25), true);
    assert.equal(layouts.find(b => b.id === shape.id).y, y);
    assertStrictPixels("wrapper", await compare(bytes, {
      machine: 0, steps: [{ dt: 0 }, { dt: 0, update(_, movie, sm) {
        assert.notEqual(sm.pointerScroll(50, 50, 0, -50, 1, false, 0, 0), 0);
        assert.ok(movie.scroll(50, 50, 0, -50));
      } }],
    }));
  } finally {
    m.dispose();
  }
}

test("direct and grouped participants share scroll coordinates with drawing and hits", async () => {
  await checkParticipant(false);
  await checkParticipant(true);
});

test("wheel input, focus and semantics include the natural size of an image", () => {
  const [b, content] = scrollColumn("Photo");
  const image = b.add(100, { 4: "Image", 5: content, 206: 0, 974: 1 });
  b.add(1066, { 5: image, 451: true, 655: 2, 656: 2 });
  const bottom = focusableRow(b, content, 20);
  b.add(668, { 5: bottom, 982: 1, 983: "Bottom" });
  const png = createCanvas(100, 180).toBuffer("image/png");
  const m = new Movie(packBoards([b], [
    [105, { 203: "photo.png", 204: 1, 208: 100, 207: 180 }],
    [106, { 212: png }],
  ]));
  try {
    m.select(0);
    const slot = id => m.picture().layouts.find(l => l.id === id);
    assert.equal(slot(content).height, 200);
    assert.ok(m.scroll(50, 50, 0, -50));
    assert.equal(slot(image).y, -50);
    assert.equal(slot(bottom).y, 130);
    assert.ok(m.focusNext());
    assert.deepEqual(m.focusBounds(), [0, 80, 100, 100]);
    assert.equal(m.semanticNodes().find(n => n.label === "Bottom").y, 80);
    assert.equal(slot(image).y, -100);
  } finally {
    m.dispose();
  }
});
