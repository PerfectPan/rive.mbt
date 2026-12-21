import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";

function nestedControls(flags) {
  const boards = [], models = [];
  for (let i = 0; i < 3; i++) {
    const b = new Board("Board " + i, 100, 100, { 583: i });
    models.push([435, { 557: "Model " + i }], [431, { 557: "n" }],
      [437, { 4: "Default", 566: i }], [442, { 5: 0, 554: 0, 575: 12 }]);
    const buttons = [];
    if (i < 2) {
      const host = b.add(92, { 5: 0, 197: i + 1, 1014: true });
      b.add(95, { 5: host, 198: 0 });
      const model = b.add(437, { 5: host, 566: i + 1 });
      b.add(442, { 5: model, 554: 0, 575: 7 + i });
      b.add(447, { 586: 575, 587: i === 0 ? flags : 10, 588: [i, 0] });
    } else {
      for (const [xy, n] of [[30, 26], [70, 52]]) {
        const button = b.rect(0, xy, xy, 40, 40, 0, "ccbbaa");
        buttons.push([button.id, n]);
      }
    }
    b.add(53, { 55: "Drive" });
    b.add(57);
    b.add(63);
    for (const [target, n] of buttons) {
      b.add(114, { 224: target, 225: 6 });
      b.add(473, { 636: n });
      b.add(447, { 586: 636, 587: 1, 588: [i, 0] });
      b.add(487);
    }
    boards.push(b);
  }
  return packBoards(boards, models);
}

test("a grandchild writes through a two-way parent without replaying stale values", () => {
  // Why: Once stops the forward subscription. A later change originating in
  // the child can still reach the root. Clicking its unchanged value cannot.
  for (const [flags, initial, first, second, afterHost, last] of [
    [0, 12, 12, 12, 38, 38], // parent to child
    [1, 7, 26, 52, 38, 26], // child to parent
    [2, 7, 26, 52, 52, 26], // two-way, child first
    [10, 12, 26, 52, 52, 26], // two-way, parent first
    [5, 7, 26, 52, 38, 26], // child to parent, once
    [6, 7, 26, 52, 38, 26], // two-way, child first, once
    [14, 12, 26, 52, 38, 26], // two-way, parent first, once
  ]) {
    const m = new Movie(nestedControls(flags));
    try {
      m.select(0, -1, 0);
      const check = (n) => {
        assert.equal(m.vmGet("n").number, n, "flags=" + flags);
        m.picture(0.1);
        assert.equal(m.vmGet("n").number, n, "after advance, flags=" + flags);
      };
      const click = (xy) => {
        m.pointerDown(xy, xy);
        m.pointerUp(xy, xy);
      };
      check(initial);
      click(30);
      check(first);
      click(70);
      check(second);
      m.picture(0.25, true);
      check(second);
      m.vmSetNumber("n", 38);
      check(38);
      m.picture(0, true);
      check(38);
      click(70);
      check(afterHost);
      click(30);
      check(last);
    } finally {
      m.dispose();
    }
  }
});
