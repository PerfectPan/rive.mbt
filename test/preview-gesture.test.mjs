import assert from "node:assert/strict";
import test from "node:test";
import {
  TOUCH_SLOP,
  allowsBoardWheel,
  touchIntent,
  touchReleaseIsTap,
} from "../app/preview/gesture.mjs";

test("touch pan is classified before entering the scene", () => {
  const start = { clientX: 100, clientY: 100 };
  assert.equal(touchIntent(start, { clientX: 101, clientY: 102 }), "pending");
  assert.equal(touchIntent(start, { clientX: 120, clientY: 100 }), "horizontal");
  assert.equal(touchIntent(start, { clientX: 100, clientY: 130 }), "vertical");
  assert.equal(touchIntent(start, { clientX: 110, clientY: 110 }), "vertical");
  assert.equal(touchIntent(start, { clientX: NaN, clientY: 100 }), "pending");
});

test("a fast vertical release is not treated as a tap", () => {
  const start = { clientX: 50, clientY: 50 };
  assert.equal(touchReleaseIsTap(start, { clientX: 52, clientY: 55 }), true);
  assert.equal(touchReleaseIsTap(start, { clientX: 50, clientY: 50 + TOUCH_SLOP + 1 }), false);
  assert.equal(touchReleaseIsTap(start, { clientX: 50 + TOUCH_SLOP + 1, clientY: 50 }), false);
  assert.equal(touchReleaseIsTap(start, { clientX: Infinity, clientY: 50 }), false);
});

test("only Alt/Option + wheel without browser chords reaches the board", () => {
  assert.equal(allowsBoardWheel({ altKey: true }), true);
  assert.equal(allowsBoardWheel({ altKey: false }), false);
  assert.equal(allowsBoardWheel({}), false);
  assert.equal(allowsBoardWheel({ altKey: true, ctrlKey: true }), false);
  assert.equal(allowsBoardWheel({ altKey: true, metaKey: true }), false);
  assert.equal(allowsBoardWheel(null), false);
});
