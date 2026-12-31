import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { aotRejection } from "../app/lab/error-copy.mjs";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { tideBytes } from "../tools/artboards/tide.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

test("numeric Solo errors point to the index and keep the original diagnostic", () => {
  const message = aotRejection("invalid Solo number default");
  assert.match(message, /序号.*整数/);
  assert.ok(message.includes("invalid Solo number default"));
  assert.doesNotMatch(message, /字符串/);
});

test("Tide moves the chosen glow between bells without recoloring the water", async () => {
  const bytes = checkedBytes(tideBytes());
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const player = createPlayer();
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  const pixel = (x, y) => Array.from(ctx.getImageData(x, y, 1, 1).data);
  const samples = [];
  const steps = [
    {},
    { color: 0x80ffcc44 },
    { index: 1 },
    { color: 0x00ffcc44 },
  ].map(({ color, index }) => ({
    dt: 0,
    update(vm, movie) {
      if (color !== undefined) {
        vm.color("荧光").value = color;
        movie.vmSetColor("荧光", color);
        player.vmSetColor("荧光", color);
      }
      if (index !== undefined) {
        vm.number("水母").value = index;
        movie.vmSetNumber("水母", index);
        player.vmSetNumber("水母", index);
      }
      player.advance(0);
    },
    inspect({ pixels }) {
      player.draw(ctx);
      const actual = ctx.getImageData(0, 0, info.width, info.height).data;
      assert.ok(Buffer.from(actual).equals(Buffer.from(pixels)));
      samples.push({ left: pixel(245, 161), right: pixel(596, 148), water: pixel(432, 248) });
    },
  }));
  try {
    assertStrictPixels("Tide", await compare(bytes, { machine: 0, bind: true, steps }));
    const [initial, tinted, moved, off] = samples;
    assert.notDeepEqual(tinted.left, initial.left);
    assert.deepEqual(tinted.right, initial.right);
    assert.deepEqual(moved.left, off.left);
    assert.notDeepEqual(moved.right, off.right);
    assert.deepEqual(initial.right, off.right);
    for (const sample of samples) assert.deepEqual(sample.water, initial.water);
  } finally {
    player.dispose();
  }
});
