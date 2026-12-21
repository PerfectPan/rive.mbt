import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";
import { compare } from "../reference.mjs";

// Pinned Image::meshHostWorldTransform samples from data_binding_images_test.cpp.
// The same 128 × 128 asset appears in three independently resizing boxes.
function check(picture, id, scaleX, scaleY, x, y) {
  const image = picture.draws.find(d => d.id === id && d.image);
  assert.ok(image, "missing image " + id);
  const m = image.transform;
  const actual = [m.a, m.b, m.c, m.d, m.x, m.y];
  const expected = [scaleX, 0, 0, scaleY, x, y];
  assert.ok(actual.every((v, i) => Math.abs(v - expected[i]) < 0.001), "image " + id + " at " + actual);
}

export async function verifyImageFit(load) {
  for (const name of ["image_fit_alignment", "image_fit_alignment_2"]) {
    const source = load(name + ".riv");
    assert.equal(source[5], 0);
    for (const minor of [0, 2]) {
      const bytes = new Uint8Array(source);
      bytes[5] = minor;
      const m = new Movie(bytes);
      try {
        m.select(0, -1, 0);
        const first = m.picture(0.1);
        assert.deepEqual(m.picture(), first);
        for (let i = 0; i < 60; i++) m.picture(0.016);
        const last = m.picture();
        const [sx, sy] = minor === 0 ? [1, 1] : [3.65, 3.72];
        if (name === "image_fit_alignment") {
          check(first, 3, sx * 1.065625, sy * 1.1125, 189.4, 265.3);
          check(last, 3, sx * 1.5625, sy * 0.78125, 94, 286.5);
          check(last, 7, sx * 0.78125, sy * 0.78125, 344, 286.5);
          check(last, 11, sx, sy, 566, 258.5);
        } else {
          check(first, 3, sx * 1.034375, sy * 1.034375, 183.8, 245);
          check(last, 8, sx * 1.125, sy * 1.125, 250, 192);
          check(last, 12, sx * 0.828125, sy * 0.828125, 351, 139);
          check(last, 20, sx * 0.828125, sy * 0.828125, 274, 255);
          // The first fixed strip of the sliced image remains 1/3 of the original width.
          const slice = last.draws.find(d => d.id === 20);
          const xs = slice.image.mesh.positions.map(([x]) => x).filter(x => x > 0);
          assert.ok(Math.abs(Math.min(...xs) * slice.transform.a - 128 / 3) < 0.001);
        }
      } finally {
        m.dispose();
      }
    }
  }
}

export async function verifyFitFrames(load) {
  const original = load("image_fit_alignment.riv");
  const modern = new Uint8Array(original);
  modern[5] = 2;
  const steps = [{ dt: 0.1 }, ...Array(60).fill({ dt: 0.016 })];
  for (const [name, bytes] of [
    ["original", original],
    ["7.2 copy", modern],
    ["alignment 3", load("image_fit_alignment_3.riv")],
    ["updated", load("image_fit_alignment_updated_test.riv")],
  ]) {
    const frames = await compare(bytes, { machine: 0, bind: true, steps });
    assertStrictPixels("image fit " + name, frames);
  }
}
