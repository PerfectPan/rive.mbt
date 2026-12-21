import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

const box = (p, id) => p.layouts.find(b => b.id === id);

function checkFrames(bytes, targets, measure) {
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    let step = 0;
    for (const [frame, ...expected] of targets) {
      // Why: interpolated layouts can change target while still moving.
      // One long step skips those transitions.
      for (; step < frame; step++) m.picture(0.016);
      const picture = m.picture();
      const values = measure(picture);
      assert.equal(values.length, expected.length);
      for (const [i, value] of values.entries()) {
        assert.ok(Math.abs(value - expected[i]) < 0.05,
          "frame " + frame + " got " + values + ", expected " + expected);
      }
      m.semanticNodes();
      m.focusBounds();
      assert.deepEqual(m.picture(), picture);
    }
  } finally {
    m.dispose();
  }
}

export function verifyBounds(load) {
  checkFrames(load("layout_animation_transition_test.riv"), [
    [0, 166.667, 333.333], [20, 113.963, 227.925],
    [35, 288.996, 577.993], [80, 249.979, 499.959],
  ], p => [box(p, 8).height, box(p, 16).y]);
  checkFrames(load("layout/layout_anim_bound.riv"), [
    [0, 450, 281.309, 48.133], [10, 429.382, 257.392, 60.091],
    [20, 334.902, 147.795, 114.890], [35, 250, 49.309, 164.133],
  ], p => [box(p, 3).width, box(p, 12).x, box(p, 12).y]);
}

export function verifyNested(load) {
  checkFrames(load("layout/layout_animation_nested.riv"), [
    [0, 500, 349, 10], [10, 467.361, 195.601, 58.418],
    [20, 419.408, 11.329, 116.580], [60, 227.408, 41.271, 271.778],
    [80, 200, 10, 331],
  ], p => [box(p, 3).width, box(p, 12).x, box(p, 12).y]);
  checkFrames(load("layout/layout_animation_component_list.riv"), [
    [0, 500, 349, 10], [10, 476.594, 276.092, 33.012],
    [20, 430.894, -7.669, 122.577], [60, 239.119, 57.759, 240.405],
    [80, 199.945, 9.940, 331.114],
  ], p => {
    const rows = p.draws.filter(d => d.id < 0);
    assert.equal(rows.length, 4);
    return [box(p, 2).width, rows[3].transform.x, rows[3].transform.y];
  });
}

export async function verifyPixels(load) {
  for (const file of ["layout_animation_transition_test.riv", "layout/layout_anim_bound.riv",
    "layout/layout_animation_nested.riv", "layout/layout_animation_component_list.riv"]) {
    const steps = [{ dt: 0 }, ...Array.from({ length: 80 }, () => ({ dt: 0.016 }))];
    const frames = await compare(load(file), { machine: 0, bind: true, steps });
    assert.equal(frames.length, steps.length);
    assertStrictPixels(file, frames);
  }
}

export function verifyMenu(load) {
  const m = new Movie(load("semantic/data_binding_lists_items.riv"));
  try {
    m.select(0, -1, 0);
    const settle = () => {
      for (let i = 0; i < 8; i++) m.picture(0.1);
    };
    settle();
    const items = () => m.semanticNodes().filter(n => n.role === 11);
    const before = items();
    assert.equal(before.length, 4);
    const list = m.semanticNodes().find(n => n.role === 10);
    const last = before.find(n => n.label === "Dino Planet");
    assert.ok(Math.abs(last.y - 316) < 0.05);
    assert.ok(m.vmListSwap("menu", 0, 3));
    settle();
    assert.ok(m.vmListRemove("menu", 1));
    m.picture(0);
    for (const y of [196, 197.285, 206.218, 211.825, 214.144, 215.304, 215.848, 216]) {
      const frame = m.picture(0.05);
      const box = frame.layouts.find(l => l.id === 26);
      const menu = m.semanticNodes().find(n => n.key === list.key);
      assert.ok(Math.abs(box.y - y) < 0.05);
      assert.ok(Math.abs(menu.y - box.y) < 0.01);
      assert.ok(Math.abs(menu.height - box.height) < 0.01);
      const rows = items();
      assert.equal(rows.length, 3);
      assert.ok(rows.every(n => n.parent_key === list.key));
      assert.ok(Math.abs(rows.find(n => n.key === last.key).y - y) < 0.05);
    }
  } finally {
    m.dispose();
  }
}
