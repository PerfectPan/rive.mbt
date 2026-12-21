import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";

function form(editor = false) {
  const host = new Board("Host", 100, 120, { 583: 1 });
  host.add(420, { 5: 0 });
  const view = addLayoutBox(host, 0, "View", { width: 100, height: 120, style: { 606: true } });
  const content = addLayoutBox(host, view.id, "Content", {
    width: 100, height: 120, style: { 598: 0, 607: 1, 608: 3, 656: 2 },
  });
  host.add(521, { 5: content.id });
  host.add(559, { 4: "Fields", 5: content.id });
  host.add(447, { 586: 800, 588: [1, 0] });

  const row = new Board("Row", 100, 80, { 583: 0 });
  row.add(420, { 5: 0 });
  const box = addLayoutBox(row, 0, "Choice", { width: 100, height: 80 });
  const target = editor ? row.add(569, { 4: "Field", 5: box.id }) : box.id;
  if (editor) row.add(447, { 586: 817, 587: 2, 588: [0, 0] });
  row.add(653, { 5: target, 1033: 7 });
  row.add(668, { 5: target, 982: 11, 983: "Option" });
  for (const b of [host, row]) {
    b.add(53, { 55: "SM" });
    b.add(57);
    b.add(63);
  }
  row.add(654, { 224: target });
  row.add(666, { 965: 8 });
  if (editor) {
    row.add(665, { 965: 15 });
  } else {
    row.add(471);
    row.add(447, { 586: 635, 587: 1, 588: [0, 0] });
    row.add(487, { 453: 6 });
  }
  row.add(654, { 224: target });
  row.add(973, { 965: 17 });
  row.add(974, { 1019: 0, 1020: 1 });
  row.add(472, { 634: true });
  row.add(447, { 586: 634, 587: 1, 588: [0, 1] });
  row.add(487);

  return new Movie(packBoards([host, row], [
    [435, { 557: "Row" }], [443, { 557: "value" }], [448, { 557: "pressed" }],
    [437, { 4: "Default", 566: 0 }], [433, { 554: 0, 561: "original" }], [449, { 554: 1 }],
    [435, { 557: "Host" }], [434, { 557: "rows" }],
    [437, { 4: "Default", 566: 1 }], [441, { 554: 0 }],
  ]));
}

function fill(m, count) {
  m.select(0, -1, 0);
  assert.deepEqual(m.info.boards.map(b => b.warnings), [[], []]);
  for (let i = 0; i < count; i++) assert.ok(m.vmListInsert("rows", i, "Row"));
  m.picture(0.016);
}

test("focus reveals a list row and the gamepad activates only that placement", () => {
  const m = form();
  try {
    fill(m, 4);
    for (const [i, y] of [0, 40, 40, 40].entries()) {
      assert.ok(m.focusNext());
      assert.deepEqual(m.focusBounds(), [0, y, 100, y + 80]);
      const nodes = m.semanticNodes().filter(n => n.state_flags & 128);
      assert.equal(nodes.length, 1);
      assert.equal(nodes[0].y, y);
      assert.equal(m.picture().layouts.filter(b => b.name === "Choice")[i].y, y);
    }
    assert.ok(m.focusPrevious());
    assert.deepEqual(m.focusBounds(), [0, 0, 100, 80]);
    // A v2 connection and a press of button zero on the same device.
    const press = Uint8Array.of(
      2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 128, 63,
    );
    assert.ok(m.submitGamepadsFromBuffer(press));
    assert.deepEqual([0, 1, 2, 3].map(i => m.vmGet(`rows/${i}/pressed`).boolean),
      [false, false, true, false]);
  } finally {
    m.dispose();
  }
});

for (const editor of [false, true]) {
  test(`a row's ${editor ? "editor" : "text listener"} follows a swap and loses focus on replacement`, () => {
    const m = form(editor);
    try {
      fill(m, 2);
      const values = () => [0, 1].map(i => m.vmGet(`rows/${i}/value`).text);
      assert.deepEqual(values(), ["original", "original"]);
      assert.ok(m.focusNext());
      assert.ok(m.focusNext());
      assert.equal(m.textInput("Hi🐬"), editor);
      m.picture(0.016);
      assert.deepEqual(values(), ["original", "Hi🐬"]);
      assert.ok(m.vmListSwap("rows", 0, 1));
      m.picture(0);
      if (editor) assert.ok(m.keyInput(259));
      else assert.equal(m.textInput("Hi"), false);
      m.picture(0.016);
      assert.deepEqual(values(), ["Hi", "original"]);
      assert.ok(m.vmListRemove("rows", 0));
      assert.ok(m.vmListInsert("rows", 0, "Row"));
      m.picture(0);
      assert.equal(m.hasFocus(), false);
      assert.equal(m.textInput("unexpected"), false);
      assert.deepEqual(values(), ["original", "original"]);
    } finally {
      m.dispose();
    }
  });
}
