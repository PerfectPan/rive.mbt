import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

function checkRows(m, firstY, focused) {
  const rows = m.semanticNodes().filter(n => n.role === 11);
  assert.equal(rows.length, 5);
  assert.equal(m.hasFocus(), focused !== null);
  const pic = m.picture();
  for (const [i, row] of rows.entries()) {
    const y = firstY + i * 267;
    assert.equal(row.label, "Element " + (i + 1));
    assert.equal((row.state_flags & 128) !== 0, focused === i + 1, row.label);
    assert.ok(Math.abs(row.y - y) < 0.05, `${row.label} at ${row.y}, expected ${y}`);
    assert.ok(Math.abs(row.x) < 0.05 && Math.abs(row.width - 335) < 0.05 && Math.abs(row.height - 247) < 0.05);
    const host = pic.layouts.find(b => b.id === 8 + i * 2);
    assert.ok(Math.abs(host.y - row.y) < 0.05, row.label);
    if (focused === i + 1) {
      const [x, top, right, bottom] = m.focusBounds();
      assert.deepEqual([x, right], [0, 335]);
      assert.ok(Math.abs(top - y) < 0.05 && Math.abs(bottom - y - 247) < 0.05);
    }
  }
  if (focused === null) assert.equal(m.focusBounds(), null);
  assert.deepEqual(m.semanticNodes().filter(n => n.role === 11), rows);
}

function step(m, frames) {
  for (let i = 0; i < frames; i++) m.picture(0.016);
}

export function verifyReveal(load) {
  const bytes = load("semantic/semantic_list_scroll_focus_fixed.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  function reset() {
    m.select(0, -1, 0);
    m.picture(0);
    m.picture(0);
  }
  try {
    reset();
    peer.select(0, -1, 0);
    peer.picture(0);
    assert.ok(m.focusNext());
    checkRows(m, 0, 1);
    assert.equal(m.semanticNodes().find(n => n.role === 10).height, 1315);
    assert.ok(m.scroll(150, 150, 0, -200));
    checkRows(m, -200, 1);
    checkRows(peer, 0, null);
    step(m, 1);
    checkRows(m, -200, 1);
    step(m, 29);
    checkRows(m, -264.497, 1);
    step(m, 30);
    m.clearFocus();
    checkRows(m, -267, null);

    reset();
    checkRows(m, 0, null);
    for (const [move, target, frames, offset] of [
      ["focusNext", 1, 1, 0], ["focusNext", 2, 1, 0],
      ["focusNext", 3, 1, -64.08], [null, 3, 60, -267],
      ["focusNext", 4, 60, -534], ["focusNext", 5, 60, -578],
      ["focusPrevious", 4, 60, -578],
    ]) {
      if (move) assert.ok(m[move]());
      step(m, frames);
      checkRows(m, offset, target);
    }

    reset();
    assert.ok(m.focusPrevious());
    step(m, 1);
    checkRows(m, -192.24, 5);
    step(m, 59);
    checkRows(m, -578, 5);
    // Why: the last snap point is -801 while the visible edge is -578.
    // A small reverse delta alone cannot bring the target back in range.
    assert.equal(m.scroll(150, 150, 0, 110), false);
    checkRows(m, -578, 5);
    assert.ok(m.scroll(150, 150, 0, 250));
    checkRows(m, -551, 5);
    step(m, 60);
    checkRows(m, -534, 5);

    reset();
    for (let i = 0; i < 3; i++) assert.ok(m.focusNext());
    step(m, 1);
    checkRows(m, -64.08, 3);
    assert.ok(m.scroll(150, 150, 0, 110));
    checkRows(m, 0, 3);
    step(m, 60);
    checkRows(m, 0, 3);

    reset();
    m.pointerDown(150, 100);
    m.pointerUp(150, 100);
    checkRows(m, 0, 1);
    m.pointerDown(150, 400);
    assert.ok(m.pointerMove(150, 250));
    checkRows(m, -150, 1);
    m.pointerUp(150, 250);
    m.select(1, -1, 0);
    m.picture(0);
    assert.equal(m.hasFocus(), false);
    assert.ok(m.focusNext());
    assert.deepEqual(m.focusBounds(), [0, 0, 370, 247]);
    reset();
    checkRows(m, 0, null);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

export function verifyFocusVisibility(load) {
  const m = new Movie(load("semantic/nested_collapse.riv"));
  try {
    const focused = () => m.semanticNodes().filter(n => n.state_flags & 128).map(n => n.label);
    for (const [stops, label, survives] of [[1, "Hide or show", true], [2, "Middle", false]]) {
      m.select(0, -1, 0);
      m.picture(0);
      for (let i = 0; i < stops; i++) assert.ok(m.focusNext());
      assert.deepEqual(focused(), [label]);
      for (const visible of [false, true]) {
        m.vmSetBoolean("visible", visible);
        m.picture(0.016);
        assert.equal(m.hasFocus(), survives);
        assert.deepEqual(focused(), survives ? [label] : []);
      }
    }
  } finally {
    m.dispose();
  }
}
