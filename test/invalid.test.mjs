import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";

function minimalRect({ shapeBlend, paintBlend, trimMode } = {}) {
  const b = new Board("Test", 100, 100);
  const shape = b.add(3, { 5: 0, 13: 50, 14: 50, 23: shapeBlend });
  b.add(7, { 5: shape, 20: 40, 21: 40 });
  const fill = b.add(20, { 5: shape, 747: paintBlend });
  b.add(18, { 5: fill, 37: 0xffff0000 });
  if (trimMode !== undefined) b.add(47, { 5: fill, 117: trimMode ?? undefined });
  return b.bytes();
}

test("JS Movie enforces Drawable 23 and TrimPath 117 rejections while warning on unknown ShapePaint 747", () => {
  // Drawable 23 invalid enum (5, 127, 259, 0xffffffff) and TrimPath 117 invalid/omitted fail to load.
  for (const bad of [5, 127, 259, 0xffffffff]) {
    assert.throws(() => new Movie(minimalRect({ shapeBlend: bad })), /invalid blend mode/);
  }
  assert.throws(() => new Movie(minimalRect({ trimMode: null })), /invalid trim path mode/);
  assert.throws(() => new Movie(minimalRect({ trimMode: 3 })), /invalid trim path mode/);

  // ShapePaint 747: 127 inherits owner mode (14), unknown values (5, 255) still load with warning and fall back to 3.
  const inherited = new Movie(minimalRect({ shapeBlend: 14, paintBlend: 127 }));
  assert.deepEqual(inherited.info.boards[0].warnings, []);
  inherited.select(0);
  assert.equal(inherited.picture().draws[0].paints[0].blend, 14);
  inherited.dispose();

  for (const unknown of [0, 5, 29, 255]) {
    const m = new Movie(minimalRect({ shapeBlend: 14, paintBlend: unknown }));
    assert.ok(m.info.boards[0].warnings.includes("PaintBlendMode"));
    m.select(0);
    assert.equal(m.picture().draws[0].paints[0].blend, 3);
    m.dispose();
  }
});
