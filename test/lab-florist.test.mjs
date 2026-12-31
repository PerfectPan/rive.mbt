import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { floristBytes } from "../tools/artboards/florist.mjs";
import { moduleFor } from "./aot-fixtures.mjs";

test("florist lights and accepts only the window selected by the timeline", async t => {
  const { createPlayer, info } = await moduleFor(floristBytes(), { machine: 0 });
  const p = createPlayer();
  t.after(() => p.dispose());
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  const glass = x => [...ctx.getImageData(x + 40, 234, 1, 1).data];
  assert.equal(info.hover, true);
  p.advance(.2);
  p.draw(ctx);
  const lit = glass(177), unlit = glass(299);
  assert.notDeepEqual(lit, unlit);
  for (const x of [177, 421, 299, 543, 177]) {
    p.draw(ctx);
    for (const other of [177, 299, 421, 543]) {
      if (other === x) continue;
      assert.deepEqual(glass(other), unlit);
      assert.equal(p.pointerMove(other, 247), false);
    }
    assert.deepEqual(glass(x), lit);
    assert.equal(p.pointerMove(x, 247), true);
    assert.deepEqual(p.current().inputs, [1]);
    p.draw(ctx);
    assert.notDeepEqual(glass(x), lit);
    assert.notDeepEqual(glass(x), unlit);
    assert.equal(p.pointerExit(-1, -1), true);
    assert.deepEqual(p.current().inputs, [0]);
    p.advance(1.5);
  }
});
