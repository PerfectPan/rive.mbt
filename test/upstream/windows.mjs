import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

function open(bytes, board = 0) {
  const m = new Movie(bytes);
  m.select(board, -1, m.info.boards[board].machines.length ? 0 : -1);
  m.picture(0);
  m.picture(0);
  step(m, 4);
  return m;
}

function step(m, frames) {
  for (let i = 0; i < frames; i++) m.picture(0.016);
}

const labels = m => m.picture().draws.filter(d => d.text).map(d =>
  d.text.paragraphs.flatMap(p => p.lines).flatMap(l => l.segments).map(s => s.text).join(""));
const range = (start, count) => Array.from({ length: count }, (_, i) => String(start + i));
const positions = (m, name, axis) => m.picture().layouts.filter(b => b.name === name).map(b => b[axis]);

export function verifyWindows(load) {
  const bytes = load("component_list_virtualized.riv");
  for (const [dx, items, left] of [
    [-300, range(2, 6), -70], [160, ["18", "19", ...range(0, 4)], -50],
  ]) {
    const m = open(bytes);
    try {
      assert.ok(!m.board.warnings.includes("ScrollConstraint"));
      assert.ok(!m.board.warnings.includes("ArtboardComponentList"));
      assert.deepEqual(labels(m), range(0, 5));
      assert.ok(m.scroll(150, 100, dx, 0));
      step(m, 70);
      assert.deepEqual(labels(m), items);
      assert.deepEqual(positions(m, "ItemLayout", "x"), items.map((_, i) => left + i * 110));
      assert.deepEqual(m.picture(), m.picture());
    } finally {
      m.dispose();
    }
  }

  const grid = open(load("layout/layout_scroll_grid_virtualized.riv"));
  try {
    assert.deepEqual(labels(grid), range(0, 12));
    assert.ok(grid.scroll(150, 100, 0, -110));
    step(grid, 70);
    assert.deepEqual(labels(grid), range(4, 16));
    assert.deepEqual(positions(grid, "ItemLayout", "y"), [-10, 60, 130, 200].flatMap(y => Array(4).fill(y)));
  } finally {
    grid.dispose();
  }

  const clipped = open(load("component_list_clipped_viewport.riv"));
  try {
    const centers = () => clipped.picture().draws.filter(d => d.id === -1).map(d => d.transform.y);
    assert.deepEqual(centers(), [100, 160, 220, 280]);
    assert.ok(clipped.scroll(150, 130, 0, -50));
    step(clipped, 70);
    assert.deepEqual(centers(), [110, 170, 230, 290]);
  } finally {
    clipped.dispose();
  }

  const hidden = open(load("virtualized_list_display_none.riv"));
  try {
    const centers = () => hidden.picture().draws.filter(d => d.id < 0).map(d => d.transform.y);
    assert.deepEqual(centers(), [20, 60, 100, 140, 180]);
    assert.ok(hidden.scroll(120, 90, 0, -100));
    step(hidden, 10);
    const expected = [0, 40, 80, 120, 160, 200];
    assert.deepEqual(centers(), expected);
    hidden.vmSetBoolean("shown", false);
    step(hidden, 10);
    assert.deepEqual(centers(), []);
    hidden.vmSetBoolean("shown", true);
    step(hidden, 1);
    assert.deepEqual(centers(), expected);
    step(hidden, 9);
    assert.deepEqual(centers(), expected);
  } finally {
    hidden.dispose();
  }
}

export function verifyInfiniteSnap(load) {
  const bytes = load("layout/layout_scroll_snap.riv");
  // Why: every row has the same geometry. The labels distinguish a snap
  // across the end of the cycle from a clamp to the first or last item.
  for (const [dx, expected] of [[-2350, ["0", "1", "2", "3"]], [160, ["19", "0", "1", "2"]]]) {
    const m = open(bytes, 1);
    try {
      assert.ok(m.scroll(185, 50, dx, 0));
      step(m, 70);
      assert.deepEqual(labels(m), expected, `delta ${dx}`);
    } finally {
      m.dispose();
    }
  }
}

export function verifyWindowFocus(load) {
  const bytes = load("virtualized_focus_rows.riv");
  const m = open(bytes);
  try {
    const active = () => Array.from({ length: 20 }, (_, i) => i)
      .filter(i => m.vmGet(`items/${i}/focused`)?.boolean);
    assert.deepEqual(positions(m, "Target", "y"), [0, 50, 100, 150]);
    for (let i = 0; i < 4; i++) assert.ok(m.focusNext());
    step(m, 4);
    assert.deepEqual(active(), [3]);
    // Why: rows 5 and 6 are labels. A second Tab before row 4 arrives
    // should advance to row 7, bypassing both labels.
    assert.ok(m.focusNext());
    assert.ok(m.focusNext());
    step(m, 60);
    assert.deepEqual(active(), [7]);
    assert.deepEqual(m.focusBounds(), [0, 150, 200, 200]);
    assert.ok(m.scroll(80, 80, 0, 500));
    step(m, 60);
    assert.equal(m.hasFocus(), false);
    assert.deepEqual(active(), []);
    assert.ok(m.focusPrevious());
    step(m, 60);
    assert.deepEqual(active(), [19]);
    assert.deepEqual(m.focusBounds(), [0, 150, 200, 200]);
  } finally {
    m.dispose();
  }
  const grid = open(bytes, 5);
  try {
    // The fourth column has no horizontal scroll path into the viewport.
    assert.equal(positions(grid, "Target", "x").length, 12);
    for (let i = 0; i < 6; i++) assert.ok(grid.focusNext());
    step(grid, 60);
    assert.deepEqual(grid.focusBounds(), [200, 50, 300, 100]);
    grid.clearFocus();
    assert.ok(grid.focusPrevious());
    step(grid, 60);
    assert.deepEqual(grid.focusBounds(), [200, 150, 300, 200]);
  } finally {
    grid.dispose();
  }
}

export function verifyNestedWindows(load) {
  const bytes = load("virtualized_focus_rows.riv");
  const m = open(bytes, 3);
  try {
    const viewports = () => positions(m, "Viewport", "y");
    assert.deepEqual(viewports(), [0, 0, 100]);
    assert.ok(m.scroll(80, 80, 0, -50));
    step(m, 70);
    assert.deepEqual(viewports(), [0, 0, 100], "inner view receives the wheel first");
    assert.ok(m.scroll(80, 80, 0, -300));
    step(m, 70);
    assert.deepEqual(viewports(), [0, 0, 100], "the inner view reaches its edge");
    assert.ok(m.scroll(80, 80, 0, -200));
    step(m, 70);
    assert.ok(m.focusNext());
    step(m, 60);
    assert.equal(m.vmGet("groups/0/items/0/focused").boolean, true);
  } finally {
    m.dispose();
  }
}

export function verifyRapidFocus(load) {
  const m = open(load("virtualized_focus_rows.riv"), 3);
  try {
    for (let i = 0; i < 6; i++) assert.ok(m.focusNext());
    step(m, 60);
    assert.deepEqual(m.focusBounds(), [0, 50, 200, 100]);
    assert.equal(m.vmGet("groups/0/items/5/focused").boolean, true);
    assert.ok(m.focusNext());
    step(m, 70);
    assert.equal(m.vmGet("groups/0/items/5/focused").boolean, false);
    assert.equal(m.vmGet("groups/1/items/0/focused").boolean, true);
    m.clearFocus();
    assert.ok(m.focusPrevious());
    step(m, 90);
    assert.equal(m.vmGet("groups/5/items/5/focused").boolean, true);
  } finally {
    m.dispose();
  }
}

export function verifyRecycling(load) {
  const bytes = load("virtualized_row_hover_exit.riv");
  const m = open(bytes), peer = open(bytes);
  try {
    const flags = (i, ...names) => names.map(name => m.vmGet(`virtualItems/${i}/${name}`).boolean);
    m.pointerMove(120, 30);
    step(m, 1);
    m.pointerDown(120, 30);
    step(m, 1);
    assert.deepEqual(flags(0, "hover", "badgeHover", "pressed"), [true, true, true]);
    assert.deepEqual(m.picture().clips, [0]);
    assert.ok(m.scroll(120, 30, 0, -900));
    step(m, 10);
    assert.deepEqual(flags(0, "hover", "badgeHover"), [false, false]);
    assert.deepEqual(flags(0, "leftEvent", "badgeLeftEvent", "badgeSawLeft"), [true, true, true]);
    assert.deepEqual(m.picture().clips, [1]);
    m.pointerMove(120, 31);
    m.pointerUp(120, 31);
    step(m, 2);
    assert.deepEqual(flags(15, "hover", "badgeHover", "pressed"), [true, true, false]);
    assert.deepEqual(m.picture().clips, [1]);
    assert.equal(peer.vmGet("virtualItems/0/pressed").boolean, false);
    assert.deepEqual(peer.picture().clips, [0]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

export function verifyPendingFocus(load) {
  const m = open(load("virtualized_focus_rows.riv"));
  try {
    for (const action of ["cancel", "swap", "replace"]) {
      m.select(0, -1, 0);
      step(m, 4);
      assert.ok(m.focusPrevious());
      assert.equal(m.hasFocus(), false, "the last row has not been mounted");
      if (action === "cancel") {
        m.clearFocus();
      } else if (action === "swap") {
        assert.ok(m.vmListSwap("items", 18, 19));
      } else {
        assert.ok(m.vmListRemove("items", 19));
        assert.ok(m.vmListInsert("items", 19, "Item", "V19"));
      }
      step(m, 90);
      assert.equal(m.hasFocus(), action === "swap", action);
      assert.equal(m.vmGet("items/19/focused").boolean, false, action);
      assert.equal(m.vmGet("items/18/focused").boolean, action === "swap", action);
      assert.deepEqual(m.focusBounds(), action === "swap" ? [0, 100, 200, 150] : null);
    }
  } finally {
    m.dispose();
  }
}

export async function verifyWindowPixels(load) {
  for (const [file, board, x, y, dy] of [
    ["virtualized_focus_rows", 0, 80, 80, -50],
    ["virtualized_focus_rows", 5, 80, 80, -100],
    ["virtualized_list_display_none", 0, 120, 90, -100],
    ["virtualized_row_hover_exit", 0, 120, 30, -900],
    ["layout/layout_scroll_snap_padding", 1, 120, 125, -250],
  ]) {
    const samples = await compare(load(file + ".riv"), {
      board, machine: 0, bind: true,
      steps: [{ dt: 0.016 }, { dt: 0.016, update(_, movie, state) {
        assert.notEqual(state.pointerScroll(x, y, 0, dy, 1, false, 0, 0), 0);
        assert.ok(movie.scroll(x, y, 0, dy));
      } }, { dt: 0.25 }],
    });
    assertStrictPixels(file, samples);
  }
}

export function verifyPooledFocus(load) {
  const m = open(load("virtualized_focus_rows.riv"), 3);
  try {
    // Why: the first items in a newly mounted group and in a reused group
    // settle at different offsets even when both focus the right model.
    const y = [];
    for (let i = 0; i < 21; i++) {
      assert.ok(m.focusNext());
      step(m, 6);
      m.picture(0.1);
      m.picture(0.1);
      const path = `groups/${Math.floor(i / 6)}/items/${i % 6}/focused`;
      assert.equal(m.vmGet(path).boolean, true, path);
      y.push(m.focusBounds()[1]);
    }
    assert.deepEqual(y.slice(6, 10), [100, 150, 150, 112]);
    assert.deepEqual(y.slice(16), [112, 112, 162, 150, 112]);
  } finally {
    m.dispose();
  }
}
