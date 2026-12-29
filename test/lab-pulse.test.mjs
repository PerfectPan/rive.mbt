import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import test from "node:test";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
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
  const { info, createPlayer } = await moduleFor(bytes, { board: 0, machine: 0 });
  for (const [seconds, width, method, expected] of [
    [1.48, 1.6, "pointer", "pulse"],
    [1.50, 0, "pointer", "none"],
    [1.52, 1.6, "pointer", "pulse"],
    [1.50, 0, "tap", "pulse"],
  ]) {
    let value, state, x, y;
    const p = createPlayer();
    const canvas = createCanvas(info.width, info.height);
    const ctx = canvas.getContext("2d");
    function sameAot(frame) {
      const [movieNode] = frame.movie.semanticNodes();
      const [node] = p.semanticNodes();
      assert.equal(p.vmGet("lastPressed"), frame.movie.vmGet("lastPressed").text);
      assert.deepEqual([node.role, node.label, node.actions],
        [movieNode.role, movieNode.label, movieNode.actions]);
      for (const key of ["x", "y", "width", "height"]) {
        assert.ok(Math.abs(node[key] - movieNode[key]) < .001,
          `${seconds} ${method} ${key}: ${node[key]} vs ${movieNode[key]}`);
      }
      p.draw(ctx);
      const pixels = ctx.getImageData(0, 0, info.width, info.height).data;
      assert.ok(Buffer.from(pixels).equals(Buffer.from(frame.pixels)),
        `${seconds} ${method} pixels`);
      assert.equal(hasMintRing(pixels), hasMintRing(frame.pixels));
    }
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
      inspect(frame) {
        p.advance(seconds);
        check(frame, "none");
        sameAot(frame);
      },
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
        const [aot] = p.semanticNodes();
        assert.ok(Math.abs(aot.width - width) < .001);
        assert.ok(Math.abs(aot.x + aot.width / 2 - x) < .001);
        assert.ok(Math.abs(aot.y + aot.height / 2 - y) < .001);
        if (method === "tap") {
          state.fireSemanticAction(node.id, 0);
          assert.equal(movie.semanticAction(button.key, "tap"), true);
          assert.equal(p.semanticAction(aot.key, "tap"), true);
        } else {
          state.pointerMove(x, y, 0);
          movie.pointerMove(x, y);
          p.pointerMove(x, y);
          state.pointerDown(x, y, 0);
          assert.equal(movie.pointerDown(x, y), false);
          assert.equal(p.pointerDown(x, y), false);
        }
      },
      inspect(frame) {
        p.advance(0);
        sameAot(frame);
      },
    }];
    if (method === "pointer") steps.push({
      dt: 0,
      update(_, movie) {
        state.pointerUp(x, y, 0);
        const expectedHit = expected === "pulse";
        assert.equal(movie.pointerUp(x, y), expectedHit);
        assert.equal(p.pointerUp(x, y), expectedHit);
      },
      inspect(frame) {
        p.advance(0);
        sameAot(frame);
      },
    });
    steps.push({
      dt: .016,
      inspect(frame) {
        p.advance(.016);
        check(frame, expected);
        sameAot(frame);
      },
    });
    validPixels(await compare(bytes, { bind: true, machine: 0, steps }));
    p.dispose();
  }
});
