import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function tracker(preserve, sx, angle) {
  const b = new Board("Tracker", 240, 200, { 11: 0.2, 12: 0.2 });
  const area = b.rect(0, 120, 100, 240, 200, 0, "1f2937");
  const parent = b.group("Transform", 36, 70, 0, { 15: angle, 16: sx, 17: 1.5 });
  const target = b.rect(parent, 8, 6, 16, 10, 0, "3b82f6", { 4: "Handle" });
  b.add(53, { 55: "Motion" });
  b.add(57);
  b.add(63);
  b.add(114, { 224: area.id, 225: 4 });
  b.add(126, { 240: target.id, 541: preserve });
  return [b.bytes(), target.id];
}

test("pointer alignment uses the parent inverse and applies the artboard origin once", async () => {
  for (const preserve of [false, true]) {
    for (const [scale, angle] of [[2, 0], [-0.5, Math.PI / 2], [0, 0.5]]) {
      const [bytes, targetId] = tracker(preserve, scale, angle);
      const m = new Movie(bytes);
      try {
        m.select(0, -1, 0);
        const local = () => [13, 14].map(id => m.componentProp("Handle", id));
        const world = () => m.picture().draws.find(d => d.id === targetId).transform;
        const start = world();
        m.pointerMove(80, 100);
        m.pointerMove(120, 130);
        if (scale === 0) {
          assert.deepEqual(local(), [8, 6]);
        } else {
          const expected = preserve ? [start.x + 40, start.y + 30] : [120, 130];
          const { x, y } = world();
          assert.ok(Math.abs(x - expected[0]) < 0.002 && Math.abs(y - expected[1]) < 0.002);
        }
        const before = local();
        for (const n of [NaN, Infinity, -Infinity]) m.pointerMove(n, 100);
        assert.deepEqual(local(), before);
      } finally {
        m.dispose();
      }
      const steps = [[80, 100], [120, 130]].map(([x, y]) => ({
        dt: 0.016,
        update(_, movie, sm) {
          sm.pointerMove(x, y, 0);
          movie.pointerMove(x, y);
        },
      }));
      assertStrictPixels("transformed target", await compare(bytes, { machine: 0, steps }));
    }
  }
});
