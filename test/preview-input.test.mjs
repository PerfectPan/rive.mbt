import test from "node:test";
import assert from "node:assert/strict";
import {
  boardBoundsToStageRect, collectSemanticActionItems, createSceneInputController,
  resolveGlobalShortcut,
} from "../app/preview/preview-input.mjs";
import {
  domEventToRiveKey, domEventToRiveModifiers, isBrowserShortcut,
} from "../packages/host/keyboard.mjs";

test("physical keys, shifted punctuation and left/right modifiers use Rive codes", () => {
  for (const [code, key, id] of [
    ["Space", " ", 32], ["KeyA", "a", 65], ["KeyZ", "Z", 90], ["KeyD", "∂", 68],
    ["Digit0", ")", 48], ["Digit9", "(", 57], ["Quote", '"', 39], ["Equal", "+", 61],
    ["Backquote", "~", 96], ["ArrowRight", "ArrowRight", 262], ["End", "End", 269],
    ["F1", "F1", 290], ["F25", "F25", 314], ["NumpadEnter", "Enter", 335],
    ["ControlLeft", "Control", 341], ["ControlRight", "Control", 345],
    ["", "a", 65], ["", "ArrowLeft", 263], ["", "Unidentified", 0], ["", "constructor", 0],
  ]) assert.equal(domEventToRiveKey({ code, key }), id, code || key);
  assert.equal(domEventToRiveKey({ key: "Meta", location: 2 }), 347);
  for (const [name, mask] of [["shiftKey", 1], ["ctrlKey", 2], ["altKey", 4], ["metaKey", 8]]) {
    assert.equal(domEventToRiveModifiers({ [name]: true }), mask);
  }
  assert.equal(domEventToRiveModifiers({ shiftKey: true, ctrlKey: true, altKey: true, metaKey: true }), 15);
});

test("browser navigation and form editing take precedence over scene and playback shortcuts", () => {
  for (const key of ["l", "r", "t", "w", "0", "+", "-"]) {
    assert.ok(isBrowserShortcut({ key, ctrlKey: true }));
    assert.ok(isBrowserShortcut({ key, metaKey: true }));
  }
  assert.ok(isBrowserShortcut({ key: "+", shiftKey: true, metaKey: true }));
  assert.ok(isBrowserShortcut({ key: "F5" }));
  assert.ok(isBrowserShortcut({ key: "ArrowLeft", altKey: true }));
  assert.equal(isBrowserShortcut({ key: "D", metaKey: true, shiftKey: true }), false);
  const form = { closest: () => true };
  for (const [key, action] of [[" ", "toggle-play"], ["ArrowLeft", "step-prev"], ["ArrowRight", "step-next"]]) {
    assert.equal(resolveGlobalShortcut({ key }), action);
    for (const extra of [{ target: form }, { isComposing: true }, { defaultPrevented: true }, { altKey: true }]) {
      assert.equal(resolveGlobalShortcut({ key, ...extra }), null);
    }
  }
});

test("leaving the canvas cancels a pending reveal before a focus node is mounted", () => {
  let cleared = 0;
  const movie = { hasFocus: () => false, clearFocus: () => cleared++ };
  const ctrl = createSceneInputController({ getMovie: () => movie });
  ctrl.focus({ byPointer: true });
  ctrl.blur();
  assert.equal(cleared, 1);
  assert.equal(ctrl.isActive(), false);
});

test("focus outline follows the contain transform and intersects the visible stage", () => {
  const box = (bounds, width, height) => boardBoundsToStageRect(bounds, { width, height }, 500, 500);
  assert.deepEqual(box([20, 30, 120, 80], 1200, 1000), { left: 140, top: 60, width: 200, height: 100 });
  assert.deepEqual(box([0, 0, 80, 80], 200, 300), { left: 0, top: 50, width: 32, height: 32 });
  assert.deepEqual(box([0, -200, 335, 47], 500, 500), { left: 0, top: 0, width: 335, height: 47 });
  for (const bounds of [null, [0, -10, 20, -1], [0, 0, Infinity, 8], [10, 0, 0, 10]]) {
    assert.equal(box(bounds, 500, 500), null);
  }
});

test("semantic controls keep labels as text and only expose known actions", () => {
  const node = { key: "1", label: "<b>label</b>", role: 5, actions: ["increase", "decrease", "future"] };
  const movie = { semanticNodes: () => [{ ...node, actions: [] }, node] };
  const controls = collectSemanticActionItems(movie);
  assert.equal(controls.length, 1);
  assert.equal(controls[0].label, node.label);
  assert.equal(controls[0].roleLabel, "滑块");
  assert.deepEqual(controls[0].actions, [
    { id: "increase", label: "增加" }, { id: "decrease", label: "减少" },
  ]);
});

test("a late blur releases the outgoing scene without clearing the replacement", () => {
  const log = [];
  const scene = name => ({ hasFocus: () => true, clearFocus: () => log.push(name) });
  let current = scene("old");
  const ctrl = createSceneInputController({ getMovie: () => current });
  ctrl.focus({ byPointer: true });
  current = scene("new");
  ctrl.blur();
  ctrl.blur();
  assert.deepEqual(log, ["old"]);
});
