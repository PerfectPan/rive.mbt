import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { official } from "../reference.mjs";

function word(n) {
  const bytes = Buffer.alloc(4);
  bytes.writeUInt32LE(n);
  return bytes;
}

function change(kind, index, value) {
  const bytes = Buffer.alloc(6);
  bytes.set([kind, index]);
  bytes.writeFloatLE(value, 2);
  return bytes;
}

const connect = (id, mapping = 0) => Buffer.concat([Buffer.of(0), word(id), Buffer.of(mapping, 0, 0, 0)]);
const disconnect = id => Buffer.concat([Buffer.of(2), word(id)]);
const update = (id, ...changes) => Buffer.concat([Buffer.of(1), word(id), Buffer.of(changes.length), ...changes]);
const button = (index, value) => change(0, index, value);
const axis = (index, value) => change(1, index, value);
const batch = (...records) => Buffer.concat([word(2), ...records]);

function machine(bytes) {
  const m = new Movie(bytes);
  m.select(0, -1, 0);
  m.picture(0.016);
  m.picture(0.016);
  return m;
}

export async function verifyGamepads(load) {
  const bytes = load("listener_input_values.riv");
  const R = await official();
  const source = await R.load(bytes, undefined, false);
  const art = source.artboardByIndex(0);
  const state = new R.StateMachineInstance(art.stateMachineByIndex(0), art);
  const vm = source.defaultArtboardViewModel(art).defaultInstance();
  const m = machine(bytes);
  try {
    state.bindViewModelInstance(vm);
    state.advanceAndApply(0.016);
    state.advanceAndApply(0.016);
    assert.equal(m.vmGet("focused").boolean, true);
    m.pointerDown(120.4, 310);
    m.picture(0.016);
    assert.ok(Math.abs(m.vmGet("px").number - 120.4) < 0.0001);
    assert.equal(m.vmGet("py").number, 310);
    assert.equal(m.vmGet("pxText").text, "120");
    assert.equal(m.vmGet("skipped").boolean, false);
    m.pointerUp(120.4, 310);
    // Why: the axis listener reads a complete per-device snapshot. Only
    // "changed" follows the individual change that triggered the listener.
    const numbers = ["lx", "ly", "changed", "mapped", "southValue", "southNumber", "southRaw"];
    for (const data of [
      batch(connect(0), update(0, axis(0, 0.5))),
      batch(update(0, axis(1, -0.25))),
      batch(update(0, button(0, 0.49))),
      batch(update(0, button(0, 0.5))),
      batch(update(0, button(0, 1))),
      batch(update(0, button(0, 0))),
      batch(connect(1), update(1, axis(1, 0.25))),
      batch(update(0, axis(1, 1), axis(0, -0.75))),
    ]) {
      assert.ok(state.submitGamepadsFromBuffer(data));
      assert.ok(m.submitGamepadsFromBuffer(data));
      state.advanceAndApply(0.016);
      m.picture(0.016);
      for (const name of numbers) {
        assert.ok(Math.abs(vm.number(name).value - m.vmGet(name).number) < 0.0001, name);
      }
      assert.equal(m.vmGet("southPressed").boolean, vm.boolean("southPressed").value);
    }
    assert.equal(m.vmGet("southRaw").number, 5);
    for (const down of [true, false]) {
      assert.ok(m.keyInput(65, 0, down));
      assert.equal(m.vmGet("keyDown").boolean, down);
    }
    m.clearFocus();
    assert.equal(m.vmGet("focused").boolean, false);
    assert.ok(m.submitGamepadsFromBuffer(batch(update(0, button(0, 1)))));
    assert.equal(m.vmGet("southPressed").boolean, false);
    assert.ok(m.focusNext());
    assert.equal(m.vmGet("focused").boolean, true);
  } finally {
    m.dispose();
    state.delete();
    vm.delete();
    art.delete();
    source.delete();
  }

  const nav = machine(load("gamepad_inputs_test.riv"));
  try {
    assert.deepEqual(nav.focusBounds(), [0, 0, 500, 500]);
    assert.ok(nav.submitGamepadsFromBuffer(batch(connect(0), update(0, button(5, 1)))));
    assert.deepEqual(nav.focusBounds(), [0, 0, 500, 500]);
    for (const [index, top, bottom] of [[5, 0, 1], [5, 1, 2], [4, 0, 1], [4, 0, 3]]) {
      assert.ok(nav.submitGamepadsFromBuffer(batch(update(0, button(index, 0)))));
      nav.picture(0.016);
      const [x, y, right, end] = nav.focusBounds();
      assert.deepEqual([x, right], [0, 500]);
      assert.ok(Math.abs(y - top * 500 / 3) < 0.01 && Math.abs(end - bottom * 500 / 3) < 0.01);
    }
  } finally {
    nav.dispose();
  }

  const log = machine(load("gamepad_test.riv"));
  try {
    assert.ok(log.board.warnings.includes("ScriptedDrawable"));
    assert.equal(log.vmGet("gamepadLog").text, "-no-log-");
    assert.equal(log.vmGet("isFocused").boolean, false);
    assert.ok(log.focusNext());
    assert.equal(log.vmGet("isFocused").boolean, true);
    assert.ok(log.submitGamepadsFromBuffer(batch(connect(0), connect(1, 1))));
    for (const [id, record, expected] of [
      [0, button(0, 1), "south_a_pressed"], [0, button(0, 0), "south_a_released"],
      [0, button(1, 1), "east_b_pressed"], [0, axis(0, 0.5), "left_stick_x"],
      [1, button(1, 1), "left_stick_x"],
    ]) {
      assert.ok(log.submitGamepadsFromBuffer(batch(update(id, record))));
      assert.equal(log.vmGet("gamepadLog").text, expected);
    }
  } finally {
    log.dispose();
  }
}

export function verifyBatches(load) {
  const bytes = load("listener_input_values.riv");
  const m = machine(bytes), peer = machine(bytes);
  try {
    assert.ok(m.submitGamepadsFromBuffer(batch()));
    assert.ok(m.submitGamepadsFromBuffer(batch(disconnect(999))));
    assert.ok(m.submitGamepadsFromBuffer(batch(
      connect(10), connect(20), connect(30), update(10, axis(0, 0.25)), update(20, axis(1, 0.5)),
      disconnect(20), update(30, button(0, 1)),
    )));
    assert.equal(m.vmGet("lx").number, 0);
    assert.equal(m.vmGet("ly").number, 0.5);
    assert.equal(m.vmGet("southPressed").boolean, true);
    assert.equal(m.submitGamepadsFromBuffer(batch(update(20, button(0, 0)))), false);
    assert.ok(m.submitGamepadsFromBuffer(batch(connect(20), update(20, button(0, 0)))));
    assert.equal(m.vmGet("southPressed").boolean, false);
    const move = batch(update(10, axis(1, -0.5)));
    assert.ok(m.submitGamepadsFromBuffer(move));
    assert.equal(m.vmGet("lx").number, 0.25);
    assert.equal(m.vmGet("ly").number, -0.5);
    const before = m.vmProperties();
    for (const invalid of [
      [], null, new Uint8Array(), word(1), word(99), batch(Buffer.of(9)), move.subarray(0, -1),
      batch(connect(77), update(77, axis(0, 0.9)), update(888, button(0, 1))),
      batch(update(77, axis(0, 0.1))), batch(update(10, button(32, 1))), batch(update(10, axis(16, 1))),
      batch(update(10, axis(0, Infinity))), batch(update(10, button(0, NaN))),
    ]) assert.equal(m.submitGamepadsFromBuffer(invalid), false);
    assert.deepEqual(m.vmProperties(), before);
    assert.equal(peer.submitGamepadsFromBuffer(move), false);
    assert.ok(m.submitGamepadsFromBuffer(batch(connect(10), update(10, axis(1, 0.25)))));
    assert.equal(m.vmGet("lx").number, 0);
    m.select(0, -1, 0);
    assert.equal(m.submitGamepadsFromBuffer(move), false);
  } finally {
    m.dispose();
    peer.dispose();
  }
}
