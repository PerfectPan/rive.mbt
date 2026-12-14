import assert from "node:assert/strict";

export const assertStrictPixels = (label, samples) => {
  for (const [i, sample] of samples.entries()) {
    assert.ok(
      sample.mean < 0.12 && sample.fraction < 0.003,
      `${label} frame ${i}: mean=${sample.mean.toFixed(6)}, fraction=${sample.fraction.toFixed(6)}`,
    );
  }
};

export function addLayoutBox(board, parent, name, {
  width = 0,
  height = 0,
  clip = false,
  fill,
  stroke,
  fracW,
  fracH,
  flags,
  style = {},
} = {}) {
  const id = board.add(409, {
    4: name,
    5: parent,
    7: width,
    8: height,
    196: clip,
    706: fracW,
    707: fracH,
    129: flags,
  });
  const sid = board.add(420, { 5: id, ...style });
  board.records[id + 1][1][494] = sid;
  if (fill) board.paint(id, fill);
  if (stroke) board.paint(id, stroke[0], stroke[1]);
  return { id, sid };
}
