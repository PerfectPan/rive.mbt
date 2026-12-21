import assert from "node:assert/strict";
import test from "node:test";
import { Movie } from "../packages/host/runtime.mjs";
import { load } from "./upstream/snapshot.mjs";

test("advancing without drawing preserves zero-time delivery and the observable frame", () => {
  const bytes = load("state_transition_fire_trigger.riv");
  const headless = new Movie(bytes), visible = new Movie(bytes);
  try {
    assert.throws(() => headless.advance(0), /No active artboard/);
    assert.throws(() => headless.inputs(), /No active artboard/);
    for (const movie of [headless, visible]) movie.select(0, -1, 0);
    for (const dt of [1, 0, 0.016, 1, 0]) {
      headless.advance(dt);
      const frame = visible.picture(dt);
      assert.deepEqual(headless.events(), visible.events());
      assert.deepEqual(headless.inputs(), frame.inputs);
      assert.deepEqual(headless.picture(), frame);
    }
  } finally {
    headless.dispose();
    visible.dispose();
  }
});

test("a headless host can observe inputs between pointer events without releasing reports", () => {
  const m = new Movie(load("light_switch.riv"));
  try {
    m.select(0, -1, 0);
    const values = m.inputs();
    values[0] = 0;
    assert.deepEqual(m.inputs(), [1]);
    m.pointerDown(150, 258);
    assert.deepEqual(m.inputs(), [0]);
    m.advance(0);
    assert.deepEqual(m.inputs(), [0]);
  } finally {
    m.dispose();
  }
});
