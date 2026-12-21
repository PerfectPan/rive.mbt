import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";
import { Movie } from "../../packages/host/runtime.mjs";

const ITEM_TRIGGER = "property of ItemVM/ItemTrigger";

// view_model_change_window_test.cpp uses repeated input pairs to distinguish
// a pending press from the nonzero count left by a previous frame.
export function verifyComponentWindow(load) {
  const m = new Movie(load("component_trigger_condition.riv"));
  try {
    assert.throws(() => m.fireComponentTrigger("Press"), /No active artboard/);
    m.select(0, -1, 0);
    const state = () => m.board.timelines[m.picture().clips[0]].name;
    const count = (name) => m.componentProp(name, 870);
    for (const [name, path] of [[null], ["Press", null], ["Press", 42], [["Press"]]]) {
      assert.throws(() => m.fireComponentTrigger(name, path), /name and path must be strings/);
    }
    assert.throws(() => m.fireComponentTrigger(""), /unknown component trigger/);
    assert.throws(() => m.fireComponentTrigger("Missing"), /unknown component trigger/);
    assert.throws(() => m.fireComponentTrigger("Triggers"), /not a component trigger/);
    assert.throws(() => m.fireComponentTrigger("Press", "Missing"), /unknown nested artboard path/);
    assert.deepEqual([state(), count("Press"), count("Release")], ["idle", 0, 0]);

    for (let round = 1; round <= 2; round++) {
      m.fireComponentTrigger("Press");
      assert.deepEqual([state(), count("Press")], ["idle", round]);
      m.picture(0.016);
      assert.equal(state(), "pressed");
      m.picture(0.016);
      assert.equal(state(), "pressed");
      m.fireComponentTrigger("Release");
      m.picture(0.016);
      assert.equal(state(), "idle");
      m.picture(0.016);
      assert.deepEqual([state(), count("Release")], ["idle", round]);
    }
    assert.deepEqual(m.board.warnings, []);
  } finally {
    m.dispose();
  }
}

export async function verifyBoundTrigger(load) {
  const bytes = load("custom_property_trigger.riv");
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    const counts = () => [m.componentProp("Trig", 870), m.vmGet(ITEM_TRIGGER).trigger_count];
    m.picture(0);
    assert.deepEqual(counts(), [0, 0]);
    assert.deepEqual(m.picture().clips, [1]);
    m.picture(0.016);
    assert.deepEqual(counts(), [1, 1]);
    assert.deepEqual(m.picture().clips, [0]);
    m.picture(0.016);
    assert.deepEqual(counts(), [1, 1]);

    m.vmTrigger(ITEM_TRIGGER);
    m.picture(0);
    assert.deepEqual(counts(), [2, 2]);
    m.resetViewModel();
    m.picture(0);
    assert.deepEqual(counts(), [2, 0]);
    m.fireComponentTrigger("Trig");
    m.picture(0.016);
    m.picture(0);
    assert.deepEqual(counts(), [3, 1]);
    m.vmTrigger(ITEM_TRIGGER);
    m.picture(0.016);
    assert.deepEqual(counts(), [4, 2]);

    // Direct timeline playback follows a different callback path from a layer.
    m.select(0, 1);
    m.picture(0.016);
    assert.deepEqual(counts(), [1, 1]);
    m.picture(0.5, true);
    m.picture(0.016);
    assert.deepEqual(counts(), [1, 1]);
    assert.deepEqual(m.events(), []);
    assert.deepEqual(m.board.warnings, []);
  } finally {
    m.dispose();
  }

  const steps = [{ dt: 0 }, { dt: 0.016 }, ...Array(6).fill({ dt: 0.16 })];
  assertStrictPixels("custom property trigger", await compare(bytes, { machine: 0, bind: true, steps }));
}
