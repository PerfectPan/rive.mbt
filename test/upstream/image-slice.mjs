import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../../packages/host/runtime.mjs";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { official } from "../reference.mjs";

const targets = ["Direct", "Group", "Meshed", "Sliced", "Hidden", "Transparent"];

function press(m, x, y) {
  m.pointerDown(x, y);
  m.pointerUp(x, y);
  const inputs = m.picture(0).inputs;
  inputs.forEach((value, i) => { if (value) m.input(i, 0); });
  return inputs;
}

// image_listener_test.cpp puts a 100 × 100 image in each column. Compare
// the same scene on either side of the image pointer-target version gate.
export async function verify(load) {
  await official();
  const bytes = load("image_listener_targets.riv");
  assert.equal(bytes[5], 5);
  for (const minor of [5, 4]) {
    const copy = new Uint8Array(bytes);
    copy[5] = minor;
    const m = new Movie(copy);
    try {
      await m.ready();
      m.select(0, -1, 0);
      assert.deepEqual(m.machine.inputs.map(input => input.name), targets);
      const totals = targets.map(() => 0);
      for (let y = 0.5; y < 100; y += 5) {
        for (let x = 0.5; x < 600; x += 5) {
          press(m, x, y).forEach((hit, i) => { totals[i] += hit; });
        }
      }
      if (minor === 4) {
        assert.deepEqual(totals, [0, 0, 0, 0, 0, 0]);
        continue;
      }
      // The mesh includes its diagonal. A transparent image still takes hits.
      assert.deepEqual(totals, [400, 400, 210, 300, 0, 400]);
      for (const [x, y, name] of [
        [50, 50, "Direct"], [150, 50, "Group"], [210, 90, "Meshed"], [290, 10],
        [305, 5, "Sliced"], [324, 50, "Sliced"], [376, 50, "Sliced"], [350, 24, "Sliced"], [350, 76, "Sliced"],
        [326, 50], [374, 50], [350, 26], [350, 74], [350, 50], [450, 50], [550, 50, "Transparent"],
      ]) {
        assert.deepEqual(press(m, x, y), targets.map(n => Number(n === name)), "press at " + [x, y]);
      }
      checkPixels(m);
      assert.deepEqual(m.board.warnings, []);
    } finally {
      m.dispose();
    }
  }
}

function checkPixels(m) {
  const picture = m.picture();
  const draws = new Map(picture.draws.map(d => [d.id, d]));
  assert.deepEqual([...draws.keys()].sort((a, b) => a - b), [0, 4, 6, 7, 12]);
  assert.equal(draws.get(4).image.mesh, undefined);
  assert.equal(draws.get(7).image.mesh.triangles.length, 3);
  assert.equal(draws.get(12).image.mesh.triangles.length, 8 * 6);

  const source = createCanvas(100, 100).getContext("2d");
  source.drawImage(m.images.get(0), 0, 0);
  const frame = createCanvas(600, 100).getContext("2d");
  drawFrame(frame, m.board, picture);
  const pixel = (ctx, x, y) => [...ctx.getImageData(x, y, 1, 1).data];
  const bg = [22, 24, 29, 255];
  for (const y of [5, 26, 50, 72, 94]) {
    for (const x of [5, 26, 50, 72, 94]) {
      const color = pixel(source, x, y);
      const hole = x >= 25 && x < 75 && y >= 25 && y < 75;
      assert.deepEqual(pixel(frame, x, y), color);
      assert.deepEqual(pixel(frame, 300 + x, y), hole ? bg : color);
      if (x !== y) assert.deepEqual(pixel(frame, 200 + x, y), x < y ? color : bg);
    }
    assert.deepEqual(pixel(frame, 450, y), bg);
    assert.deepEqual(pixel(frame, 550, y), bg);
  }
}
