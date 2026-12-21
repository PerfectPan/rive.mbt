import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

export async function verifyAlignment(load) {
  const bytes = load("align_target.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    for (const board of [2, 1, 0]) {
      const path = board === 0 ? "child" : "";
      const [dx, dy] = board === 0 ? [126, 52.5] : [0, 0];
      const offset = board === 2 ? 0 : 50;
      const pose = p => [p.componentProp("circle", 13, path), p.componentProp("circle", 14, path)];
      const reset = p => {
        p.select(board, -1, 0);
        p.picture(0);
        p.picture(0);
      };
      reset(m);
      reset(peer);
      // Why: the inactive board also carries a trigger action with no
      // corresponding state-machine input. Its diagnostic must survive.
      assert.equal(m.board.warnings.includes("Listener"), board === 2);
      assert.deepEqual(pose(m), [100, 100]);
      m.pointerMove(dx + 100, dy + 50);
      assert.deepEqual(pose(m), [100, 50 + offset]);
      m.pointerMove(dx + 100, dy + 51);
      m.picture(1);
      assert.deepEqual(pose(m), [100, 51 + offset]);
      m.pointerMove(dx + 150, dy + 90);
      assert.deepEqual(pose(m), [150, 90 + offset]);
      assert.deepEqual(m.picture().draws, m.picture().draws);
      assert.deepEqual(pose(peer), [100, 100]);

      reset(m);
      m.pointerDown(dx + 50, dy + 90);
      m.pointerMove(dx + 70, dy + 120);
      assert.deepEqual(pose(m), board === 2 ? [70, 120] : [120, 130]);
      m.pointerUp(dx + 70, dy + 120);

      reset(m);
      m.pointerMove(dx + 280, dy + 180);
      m.pointerMove(dx + 299, dy + 201);
      m.pointerMove(dx - 5, dy - 5);
      m.pointerMove(dx + 103, dy + 100);
      assert.deepEqual(pose(m), board === 2 ? [103, 100] : [119, 121]);
      m.pointerMove(dx + 110, dy + 115);
      assert.deepEqual(pose(m), board === 2 ? [110, 115] : [126, 136]);
    }
  } finally {
    m.dispose();
    peer.dispose();
  }

  const steps = [[100, 50], [100, 51], [150, 90]].map(([x, y]) => ({
    dt: 0.016,
    update(_, player, sm) {
      sm.pointerMove(x, y, 0);
      player.pointerMove(x, y);
    },
  }));
  assertStrictPixels("align target", await compare(bytes, { board: 2, machine: 0, steps }));
}
