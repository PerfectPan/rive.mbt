import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { compare } from "../reference.mjs";

function close(actual, expected, tolerance = 0.5) {
  assert.ok(Math.abs(actual - expected) < tolerance, `${actual} vs ${expected}`);
}

function checkTitle({ picture, movie, fonts }, width, height, size) {
  const slot = picture.layouts.find(b => b.id === 5);
  const bar = picture.layouts.find(b => b.id === 13);
  close(slot.width, width, 2);
  close(slot.height, height);
  close(bar.y, height + 16);
  // The slot can legitimately keep the original height while the title shrinks.
  const context = createCanvas(1080, 713).getContext("2d");
  const sizes = [];
  context.fillText = () => sizes.push(parseFloat(context.font.match(/[\d.]+px/)[0]));
  drawFrame(context, movie.board, picture, fonts);
  assert.ok(sizes.length > 0);
  for (const actual of sizes) close(actual, size, 0.03);
  assert.deepEqual(movie.picture(), picture);
}

export async function verifyHug(load) {
  const bytes = Buffer.from(load("fit_font_size_hug_test.riv"));
  assert.deepEqual([...bytes.subarray(4, 6)], [7, 4]);
  const steps = [0, 0.016].map(dt => ({
    dt,
    inspect(frame) {
      checkTitle(frame, 1055.855, 292.81, 121);
    },
  }));
  const frames = await compare(bytes, { machine: 0, embeddedFonts: true, steps });
  for (const frame of frames) {
    assert.ok(frame.mean < 3 && frame.fraction < 0.06, JSON.stringify(frame));
  }
}

// Only the in-memory copy changes. The pinned file omits the default
// fitFontSizeResizesBox flag. Locate the title by its parent and overflow.
function titleVariant(original, minor, props = []) {
  const marker = Buffer.from([0x86, 1, 5, 5, 0x9f, 2, 5, 0x9d, 2]);
  const title = original.indexOf(marker);
  assert.ok(title >= 0 && title === original.lastIndexOf(marker));
  const at = title + 2;
  const copy = Buffer.concat([original.subarray(0, at), Buffer.from(props), original.subarray(at)]);
  copy[5] = minor;
  return copy;
}

export async function verifyHugVersions(load) {
  const original = load("fit_font_size_hug_test.riv");
  const disabled = [0xbb, 2, 0]; // fitFontSizeResizesBox = false
  const trimmed = [0x82, 8, 0x81, 2]; // cap line to alphabetic baseline
  for (const [minor, props, size] of [[2, [], 175], [3, [], 121], [4, disabled, 121]]) {
    await compare(titleVariant(original, minor, props), {
      machine: 0, embeddedFonts: true,
      steps: [{ inspect: frame => checkTitle(frame, 1064, 423.486, size) }],
    });
  }
  // Why: subtracting the trim again while fitting would make even a short
  // title shrink. Replacing the run must also invalidate its previous slot.
  await compare(titleVariant(original, 4, trimmed), {
    machine: 0, embeddedFonts: true,
    steps: [{ inspect({ movie, fonts }) {
      for (const [value, width, height, size] of [
        ["Ag", 228.064, 127.319, 175],
        ["A much longer sample title", 1056.275, 61.113, 84],
        ["Ag", 228.064, 127.319, 175],
      ]) {
        assert.ok(movie.setTextRunById(12, value));
        checkTitle({ movie, fonts, picture: movie.picture(0) }, width, height, size);
      }
    } }],
  });
}
