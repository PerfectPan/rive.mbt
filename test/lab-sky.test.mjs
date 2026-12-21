import assert from "node:assert/strict";
import test from "node:test";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

const modes = ["Dawn", "Day", "Night"];
// Starting at Dawn, visit each directed pair once, including the three self-taps.
const route = ["Dawn", "Day", "Day", "Night", "Night", "Day", "Dawn", "Night", "Dawn"];

test("Alpine Lake exposes the same three selectable skies to both runtimes", async () => {
  const bytes = checkedBytes(skyBytes());
  assert.deepEqual(bytes, skyBytes());
  const official = new Map();
  let state, mode;
  function check(expected, { movie, canvas }) {
    const ctx = canvas.getContext("2d");
    const diff = state.drainSemanticsDiff();
    if (diff) {
      assert.deepEqual(diff.removed, []);
      for (const node of [...diff.added, ...diff.updatedSemantic]) official.set(node.label, node);
    }
    const tabs = movie.semanticNodes();
    assert.deepEqual([...official.keys()], modes);
    assert.deepEqual(tabs.map(t => t.label), modes);
    assert.equal(mode.value, expected);
    assert.equal(movie.vmGet("mode").enum_value, expected);
    for (const tab of tabs) {
      const node = official.get(tab.label);
      assert.equal(tab.role, 12);
      assert.equal(node.role, 12);
      assert.deepEqual(tab.actions, ["tap"]);
      assert.equal(tab.selected, tab.label === expected);
      assert.equal(Boolean(node.stateFlags & 2), tab.selected);
      assert.deepEqual([node.minX, node.minY, node.maxX, node.maxY],
        [tab.x, tab.y, tab.x + tab.width, tab.y + tab.height]);
      const background = ctx.getImageData(tab.x + 16, tab.y + tab.height / 2, 1, 1).data;
      assert.equal(background[0] > 180, tab.selected, tab.label + " highlight");
    }
    const [r, g, b, a] = ctx.getImageData(400, 20, 1, 1).data;
    assert.equal(a, 255);
    assert.equal(r > b ? "Dawn" : g > 120 ? "Day" : "Night", expected);
  }
  const steps = [{
    dt: 0,
    update(vm, movie, machine) {
      state = machine;
      mode = vm.enum("mode");
      state.enableSemantics();
      assert.deepEqual(movie.board.warnings, []);
      assert.deepEqual(movie.info.assets, []);
      assert.deepEqual(movie.info.fonts, []);
    },
    inspect: frame => check("Dawn", frame),
  }];
  for (const method of ["pointer", "semantic"]) {
    for (const label of route) {
      steps.push({
        dt: 0,
        update(_, movie) {
          const tab = movie.semanticNodes().find(t => t.label === label);
          const node = official.get(label);
          if (method === "semantic") {
            state.fireSemanticAction(node.id, 0);
            assert.equal(movie.semanticAction(tab.key, "tap"), true);
          } else {
            const x = tab.x + tab.width / 2, y = tab.y + tab.height / 2;
            state.pointerDown(x, y, 0);
            movie.pointerDown(x, y);
            state.pointerUp(x, y, 0);
            assert.equal(movie.pointerUp(x, y), true);
          }
        },
        inspect: frame => check(label, frame),
      });
    }
  }
  // A fixed point on the mast sees the ivory sail after two seconds and
  // the dark mast again at the end of the eight-second loop.
  for (const [dt, sail] of [[0, false], [2, true], [6, false]]) {
    steps.push({ dt, inspect(frame) {
      check("Dawn", frame);
      const pixel = frame.canvas.getContext("2d").getImageData(522, 280, 1, 1).data;
      assert.equal(pixel[0] > 180, sail);
    } });
  }
  validPixels(await compare(bytes, { machine: 0, bind: true, steps }));
});
