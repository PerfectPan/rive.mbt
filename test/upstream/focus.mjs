import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";

function scene(bytes, board, check) {
  const m = new Movie(bytes);
  try {
    m.select(board, -1, 0);
    m.picture(0);
    check(m);
  } finally {
    m.dispose();
  }
}

function click(movie, x, y) {
  movie.pointerDown(x, y);
  movie.pointerUp(x, y);
  return movie.picture(0.016);
}

function checkBounds(m, expected) {
  const actual = m.focusBounds();
  assert.equal(actual?.length, 4);
  for (const [i, x] of expected.entries()) assert.ok(Math.abs(actual[i] - x) < 0.5, `bounds: ${actual}`);
}

export async function verifyFocus(load) {
  const bytes = load("focus_test.riv");
  scene(bytes, 0, m => {
    assert.ok(m.hasFocusNodes());
    assert.equal(m.hasFocus(), false);
    assert.deepEqual(m.picture(0.016).clips, [0]);
    assert.deepEqual(click(m, 55, 65).clips, [1]);
    assert.equal(m.hasFocus(), true);
    assert.deepEqual(click(m, 442, 65).clips, [2]);
    assert.equal(m.hasFocus(), false);
    scene(bytes, 0, other => {
      assert.ok(other.focusNext());
      assert.deepEqual(other.picture(0.016).clips, [1]);
      assert.deepEqual(m.picture().clips, [2]);
      assert.equal(other.focusNext(), false);
      assert.deepEqual(other.picture().clips, [2]);
      assert.ok(other.focusTarget(7));
      other.clearFocus();
      assert.equal(other.hasFocus(), false);
    });
  });
  const steps = [undefined, 55, 442].map(x => ({
    dt: 0.016,
    update(_, movie, state) {
      if (x === undefined) return;
      state.pointerDown(x, 65, 0);
      state.pointerUp(x, 65, 0);
      movie.pointerDown(x, 65);
      movie.pointerUp(x, 65);
    },
  }));
  for (const { mean, fraction } of await compare(bytes, { machine: 0, bind: true, steps })) {
    assert.ok(mean < 0.12 && fraction < 0.003, `${mean}, ${fraction}`);
  }

  const moving = load("focus_bounds_moving_host.riv");
  scene(moving, 1, m => {
    m.picture(0);
    checkBounds(m, [0, 0, 120, 80]);
    m.clearFocus();
    assert.equal(m.hasFocus(), false);
  });
  scene(moving, 0, m => {
    m.picture(0);
    checkBounds(m, [100, 100, 220, 180]);
    for (let i = 0; i < 30; i++) m.picture(1 / 60);
    checkBounds(m, [200, 130, 320, 210]);
  });
  const pads = load("gamepad_inputs_test.riv");
  for (const board of [1, 2]) scene(pads, board, m => {
    assert.equal(m.hasFocus(), false);
    click(m, 475, 475);
    checkBounds(m, [0, 500 / 3, 500, 1000 / 3]);
  });
  scene(pads, 3, m => {
    assert.deepEqual(m.picture().clips, [0]);
    assert.ok(m.focusNext());
    assert.deepEqual(m.picture(0.016).clips, [1]);
    checkBounds(m, [0, 0, 447, 203]);
  });
  scene(load("gamepad_test.riv"), 1, m => {
    assert.ok(m.board.warnings.includes("ScriptedDrawable"));
    assert.equal(m.hasFocus(), false);
    click(m, 400, 400);
    assert.ok(m.hasFocus());
  });
  scene(load("semantic/semantic_list_scroll_focus_fixed.riv"), 1, m => {
    assert.equal(m.vmGet("focussed").boolean, false);
    click(m, 100, 100);
    assert.equal(m.vmGet("focussed").boolean, true);
    checkBounds(m, [0, 0, 370, 247]);
    m.clearFocus();
    assert.equal(m.vmGet("focussed").boolean, false);
  });
}

export function verifyTraversal(load) {
  scene(load("focus_traversal.riv"), 0, m => {
    const boxes = [[0, 0, 250, 70], [250, 0, 500, 70], [0, 70, 250, 140], [250, 70, 500, 140]];
    assert.equal(m.focusBounds(), null);
    for (const [event, index] of [
      ["Next", 0], ["Prev", -1], ["Prev", 3], ["Up", 1], ["Left", 0], ["Down", 2], ["Right", 3],
    ]) {
      m.vmTrigger("on" + event);
      m.picture(0.016);
      assert.deepEqual(m.focusBounds(), boxes[index] ?? null, event);
      assert.equal(m.hasFocus(), index !== -1);
    }
    m.clearFocus();
    for (const box of boxes) {
      assert.ok(m.focusNext());
      assert.deepEqual(m.focusBounds(), box);
    }
    assert.equal(m.focusNext(), false);
    for (const box of boxes.reverse()) {
      assert.ok(m.focusPrevious());
      assert.deepEqual(m.focusBounds(), box);
    }
    assert.equal(m.focusPrevious(), false);
  });
  const tree = load("focus_traversal_test.riv");
  scene(tree, 0, m => {
    assert.ok(m.focusNext());
    checkBounds(m, [20, 20, 480, 135]);
    assert.equal(m.picture(0.016).clips[0], 3);
    m.clearFocus();
    assert.equal(m.picture(0.016).clips[0], 1);
    // A non-traversable leaf can still receive a click. Disabling focus
    // altogether keeps that click from taking focus away from its sibling.
    for (const child of ["child1", "child2"]) m.vmSetBoolean(`node/${child}/focusable`, true);
    m.vmSetBoolean("node/child1/traversable", false);
    m.vmSetBoolean("node/child2/traversable", true);
    m.picture(0.016);
    assert.ok(m.focusNext() && m.focusNext());
    checkBounds(m, [20, 20, 480, 77.5]);
    click(m, 250, 106);
    checkBounds(m, [20, 77.5, 480, 135]);
    m.vmSetBoolean("node/child1/focusable", false);
    m.picture(0.016);
    m.clearFocus();
    assert.ok(m.focusNext() && m.focusNext());
    click(m, 250, 106);
    checkBounds(m, [20, 20, 480, 77.5]);
    m.vmSetBoolean("node/child1/focusable", true);
    m.vmSetBoolean("node/child1/traversable", true);
    m.picture(0.016);
    assert.ok(m.focusNext());
    checkBounds(m, [20, 77.5, 480, 135]);
    assert.ok(m.focusPrevious());
    checkBounds(m, [20, 20, 480, 77.5]);
  });
  scene(tree, 1, m => {
    assert.deepEqual(m.picture().clips, [0]);
    assert.ok(m.focusNext());
    assert.deepEqual(m.picture(0.016).clips, [1]);
    checkBounds(m, [0, 0, 235, 235]);
  });
  scene(tree, 2, m => {
    assert.equal(m.focusNext(), false);
    m.vmSetBoolean("focusable", true);
    m.picture(0);
    assert.deepEqual(click(m, 50, 50).clips, [1]);
    checkBounds(m, [0, 0, 186, 102]);
  });
  scene(load("focus_collapsing.riv"), 0, m => {
    assert.ok(m.focusNext());
    const first = m.focusBounds();
    assert.ok(m.focusNext());
    const second = m.focusBounds();
    assert.notDeepEqual(first, second);
    m.vmSetNumber("opacity", 0);
    m.picture(0.016);
    assert.equal(m.hasFocus(), false);
    assert.equal(m.focusBounds(), null);
    m.vmSetNumber("opacity", 1);
    m.picture(0.016);
    assert.ok(m.focusNext() && m.focusNext());
    assert.deepEqual(m.focusBounds(), second);
    m.vmSetBoolean("isMainLayout2Visible", false);
    m.picture(0.016);
    m.clearFocus();
    assert.ok(m.focusNext() && m.focusNext());
    assert.equal(m.focusNext(), false);
  });
}

export function verifyKeys(load) {
  const bytes = load("keyboard_listener.riv");
  scene(bytes, 0, m => {
    assert.equal(m.keyInput(32, 0, false), false);
    assert.ok(m.focusNext());
    assert.equal(m.vmGet("isMainFocused").boolean, true);
    for (const key of [NaN, Infinity, "", "65", null, undefined, 65.5, 0, -1, 65536]) {
      assert.equal(m.keyInput(key), false);
    }
    for (const mask of [-1, 16, 256, 2 ** 32, NaN, 1.5, "0", null]) assert.equal(m.keyInput(65, mask), false);
    for (const flag of [1, "true", null]) {
      assert.equal(m.keyInput(65, 0, flag), false);
      assert.equal(m.keyInput(65, 0, true, flag), false);
    }
    for (const args of [[""], [NaN], [1.5], [-1], [2 ** 31], [99999], [15, null], [15, 123], [15, "missing"]]) {
      assert.equal(m.focusTarget(...args), false);
    }
    assert.equal(m.vmGet("isMainFocused").boolean, true);
    assert.equal(m.vmGet("hasKeyPressed").boolean, false);
    assert.equal(m.keyInput(32, 0, false), true);
    assert.equal(m.vmGet("hasKeyPressed").boolean, true);
    m.clearFocus();
    assert.equal(m.vmGet("isMainFocused").boolean, false);
    assert.equal(m.keyInput(32, 0, false), false);
  });
  scene(bytes, 3, m => {
    assert.ok(m.board.warnings.includes("Listener"));
    assert.equal(m.keyInput(65), false);
    assert.ok(m.focusNext());
    assert.equal(m.vmGet("isFocused").boolean, true);
    for (const [key, mask, pressed, repeat, expected] of [
      [65, 0, true, false, true], [65, 0, true, true, false], [65, 0, false, false, true],
      [65, 1, true, false, false], [66, 0, true, false, false], [66, 0, false, false, true],
      [66, 0, true, true, true], [68, 0, true, false, false], [68, 9, true, false, true],
      [67, 9, true, false, false], [67, 1, true, false, true], [69, 0, false, false, false],
      [69, 0, true, true, false], [69, 0, true, false, false], [88, 1, true, false, false],
    ]) assert.equal(m.keyInput(key, mask, pressed, repeat), expected, `key ${key} mask ${mask}`);
  });
  scene(load("animascript_input_keyboard.riv"), 1, m => {
    assert.ok(m.info.boards[0].warnings.includes("ScriptedLayout"));
    assert.equal(m.focusNext(), false);
    assert.equal(m.keyInput(262), false);
    assert.ok(m.focusTarget(1));
    assert.equal(m.keyInput(262), true);
    assert.equal(m.keyInput(263), false);
    m.clearFocus();
    assert.equal(m.keyInput(262), false);
  });
  scene(load("scripted_listener_context.riv"), 0, m => {
    assert.ok(m.board.warnings.includes("Listener"));
    assert.ok(m.focusNext());
    assert.equal(m.keyInput(65), false);
    assert.equal(m.keyInput(65, 0, false), true);
    assert.equal(m.keyInput(66), false);
    assert.equal(m.keyInput(66, 9), true);
    assert.equal(m.vmGet("keyInput").text, "Initial value");
    assert.equal(m.vmGet("isFocus").boolean, false);
  });
}

export function verifyFieldFocus(load) {
  scene(load("text_input_event.riv"), 0, m => {
    assert.ok(m.focusNext());
    assert.equal(m.vmGet("isFocused").boolean, true);
    assert.equal(m.keyInput(66), false);
    assert.equal(m.vmGet("hasKeyed").boolean, false);
    assert.equal(m.keyInput(65), true);
    assert.equal(m.vmGet("hasKeyed").boolean, true);
    assert.equal(m.vmGet("hasTexted").boolean, false);
    assert.equal(m.focusNext(), false);
    assert.equal(m.vmGet("isFocused").boolean, false);
    assert.equal(m.keyInput(65), false);
  });
  scene(load("text_input.riv"), 1, m => {
    assert.equal(m.hasFocus(), false);
    click(m, 90, 22);
    assert.ok(m.hasFocus());
  });
  const tray = load("text_input_tray.riv");
  for (const board of [0, 1, 2, 3]) scene(tray, board, m => {
    const fields = m.picture().layouts.filter(l => l.name.endsWith(" Field"));
    assert.equal(fields.length, board === 3 ? 2 : 1);
    for (const field of fields) {
      assert.equal(m.hasFocus(), false);
      click(m, field.x + field.width / 2, field.y + field.height / 2);
      assert.ok(m.hasFocus());
      m.clearFocus();
    }
  });
  const captured = load("capture_listeners.riv");
  scene(captured, 0, m => {
    click(m, 100, 44);
    assert.ok(m.hasFocus());
    assert.equal(m.keyInput(257), true);
    assert.equal(m.nestedInput("Field A", "fieldEnter"), 1);
    assert.equal(m.nestedInput("Field B", "fieldEnter"), 0);
  });
  scene(captured, 1, m => {
    assert.ok(m.focusNext());
    assert.equal(m.keyInput(257), true);
    assert.equal(m.picture().inputs[1], 1);
  });
}
