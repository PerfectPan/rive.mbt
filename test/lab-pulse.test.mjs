import assert from "node:assert/strict";
import test from "node:test";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

function hasMintRing(pixels) {
  for (let i = 0; i < pixels.length; i += 4) {
    if (pixels[i] < 140 && pixels[i + 1] > 220 && pixels[i + 2] < 210) return true;
  }
  return false;
}

test("Pulse pointer hits follow the shrinking rectangle while tap survives zero area", async () => {
  const bytes = checkedBytes(pulseBytes());
  assert.deepEqual(bytes, pulseBytes());
  for (const [seconds, width, method, expected] of [
    [1.48, 1.6, "pointer", "pulse"],
    [1.50, 0, "pointer", "none"],
    [1.52, 1.6, "pointer", "pulse"],
    [1.50, 0, "tap", "pulse"],
  ]) {
    let value, state, x, y;
    function check({ movie, pixels }, name) {
      assert.equal(movie.vmGet("lastPressed").text, name);
      assert.equal(value.value, name);
      assert.equal(hasMintRing(pixels), name === "pulse");
    }
    const steps = [{
      dt: seconds,
      update(vm, movie, machine) {
        value = vm.string("lastPressed");
        state = machine;
        state.enableSemantics();
        assert.deepEqual(movie.board.warnings, []);
      },
      inspect: frame => check(frame, "none"),
    }, {
      dt: 0,
      update(_, movie) {
        const [button] = movie.semanticNodes();
        const [node] = state.drainSemanticsDiff().added;
        assert.deepEqual([button.label, button.role, button.actions], ["Pulse", 1, ["tap"]]);
        assert.deepEqual([node.label, node.role], ["Pulse", 1]);
        for (const w of [button.width, node.maxX - node.minX]) assert.ok(Math.abs(w - width) < .001);
        x = (node.minX + node.maxX) / 2;
        y = (node.minY + node.maxY) / 2;
        assert.ok(Math.abs(x - (button.x + button.width / 2)) < .001);
        assert.ok(Math.abs(y - (button.y + button.height / 2)) < .001);
        if (method === "tap") {
          state.fireSemanticAction(node.id, 0);
          assert.equal(movie.semanticAction(button.key, "tap"), true);
        } else {
          state.pointerMove(x, y, 0);
          movie.pointerMove(x, y);
          state.pointerDown(x, y, 0);
          movie.pointerDown(x, y);
        }
      },
    }];
    if (method === "pointer") steps.push({
      dt: 0,
      update(_, movie) {
        state.pointerUp(x, y, 0);
        movie.pointerUp(x, y);
      },
    });
    steps.push({ dt: .016, inspect: frame => check(frame, expected) });
    validPixels(await compare(bytes, { bind: true, machine: 0, steps }));
  }
});
