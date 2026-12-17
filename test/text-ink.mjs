import assert from "node:assert/strict";

// The reference fills glyph outlines and the host rasterizes a font. In
// these fixtures only text is white. Check ink in both directions to catch
// a misplaced run even when it occupies very little of the full canvas.
export function assertTextPlacement({ canvas, referencePixels, pixels }, region) {
  const { width, height } = canvas;
  const [x0, y0, x1, y1] = region ?? [0, 0, width, height];
  function white(data, x, y) {
    const i = (y * width + x) * 4;
    return data[i] >= 128 && data[i + 1] >= 128 && data[i + 2] >= 128 && data[i + 3] >= 128;
  }
  function nearby(data, x, y) {
    for (let v = Math.max(y0, y - 2); v < Math.min(y1, y + 3); v++) {
      for (let u = Math.max(x0, x - 2); u < Math.min(x1, x + 3); u++) {
        if (white(data, u, v)) return true;
      }
    }
    return false;
  }
  function check(source, target, label) {
    let total = 0, missing = 0;
    for (let y = y0; y < y1; y++) {
      for (let x = x0; x < x1; x++) {
        if (!white(source, x, y)) continue;
        total++;
        if (!nearby(target, x, y)) missing++;
      }
    }
    assert.ok(total > 0, `${label} drew no text in ${region ?? "frame"}`);
    assert.ok(missing <= total * 0.01, `${label} ${missing}/${total} pixels more than 2px away in ${region ?? "frame"}`);
  }
  check(referencePixels, pixels, "reference");
  check(pixels, referencePixels, "host");
}
