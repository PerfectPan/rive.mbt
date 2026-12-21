import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

test("NestedArtboardLayout and clipped LayoutComponent synchronize hit coordinates with rendered layout", () => {
  // Child board (index 1): 100x100 with a full-bleed layout box that sets bool input 0 on pointerDown.
  const child = new Board("ChildBtn", 100, 100);
  const childLayout = child.add(409, { 5: 0, 7: 100, 8: 100 });
  child.add(420, { 5: childLayout, 655: 1, 656: 1, 597: 1 }); // fill width & height
  child.add(53, { 55: "ChildSM" });
  child.add(59, { 138: "pressed", 141: 0 });
  child.add(57);
  child.add(63);
  child.add(114, { 224: childLayout, 225: 2 }); // pointerDown on childLayout
  child.add(117, { 227: 0, 228: 1 });           // pressed = true

  // Host board (index 0): 300x200 with a clipped row LayoutComponent at (100, 40, 120x80)
  // containing a spacer (40x80) and a NestedArtboardLayout (452, 80x80 -> positioned at x=140..220, y=40..120).
  const host = new Board("Host", 300, 200);
  const row = host.add(409, { 5: 0, 7: 120, 8: 80, 196: 1 }); // clip = true
  host.add(420, {
    5: row,
    597: 2, // absolute
    598: 2, // row
    516: 100,
    621: 1, // pos_l = 100 pt
    518: 40,
    623: 1, // pos_t = 40 pt
  });
  const spacer = host.add(409, { 5: row, 7: 40, 8: 80 });
  host.add(420, { 5: spacer });
  const nested = host.add(452, {
    4: "Btn",
    5: row,
    197: 1,
    663: 80,
    665: 1,
    667: 1, // fill remaining 80px width
    664: 80,
    666: 1,
    668: 0, // fixed 80px height
  });
  host.add(95, { 5: nested, 198: 0 }); // NestedStateMachine
  host.add(53, { 55: "HostSM" });
  host.add(57);
  host.add(63);

  const m = new Movie(packBoards([host, child]));
  m.select(0, -1, 0);
  const pic = m.picture(0);
  const btnLayout = pic.layouts.find((l) => l.name === "Btn");
  assert.ok(btnLayout, "expected Btn NestedArtboardLayout in picture.layouts");
  assert.equal(Math.round(btnLayout.x), 140);
  assert.equal(Math.round(btnLayout.y), 40);
  assert.equal(Math.round(btnLayout.width), 80);
  assert.equal(Math.round(btnLayout.height), 80);

  // Clicking on the spacer (110, 80) or outside clip (250, 80) must NOT hit child button.
  assert.equal(m.pointerDown(110, 80), false);
  assert.equal(m.pointerDown(250, 80), false);
  assert.equal(m.nestedInput("Btn", "pressed"), 0);
  assert.deepEqual(m.events(), []);

  // Clicking inside the laid-out NestedArtboardLayout (180, 80) hits the child layout button!
  assert.equal(m.pointerDown(180, 80), true);
  assert.equal(m.nestedInput("Btn", "pressed"), 1);
  m.dispose();
});
