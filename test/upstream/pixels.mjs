import assert from "node:assert/strict";

export function makeCanvas(width, height) {
  const canvas = globalThis.document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

export function validPixels(results, label) {
  for (const [i, s] of results.entries()) {
    assert.ok(
      s.mean < 0.12 && s.fraction < 0.003,
      `${label} frame ${i}: ${JSON.stringify(s)}`,
    );
  }
}
