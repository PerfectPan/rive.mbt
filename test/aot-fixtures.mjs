import assert from "node:assert/strict";
import { compile } from "../packages/aot/compile.mjs";
import { Board, rgb } from "../tools/artboards/format.mjs";

export async function moduleFor(bytes, options) {
  const { code, info } = await compile(bytes, options);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

export const rejectsBoard = (board, matcher, options) =>
  assert.rejects(compile(board.bytes(), options), matcher);

export function strokeBoard({
  width, keys, duration = 24, loop = 1, fill = false, slot = false, nonScaling = false,
} = {}) {
  const b = new Board("Stroke", 140, 100);
  b.rect(0, 0, 0, 140, 100, 0, "F4F4F4");
  const shape = b.add(3, { 5: 0, 13: 20, 14: 20 });
  const path = b.add(16, { 5: shape, 32: 0 });
  b.add(5, { 5: path, 24: 0, 25: 0 });
  b.add(5, { 5: path, 24: 80, 25: 40 });
  b.add(5, { 5: path, 24: 20, 25: 70 });
  if (slot) b.add(9, { 5: shape });
  let fillId = -1;
  if (fill) {
    fillId = b.add(20, { 5: shape });
    b.add(18, { 5: fillId, 37: rgb("88CCAA") });
  }
  const props = { 5: shape, 48: 1, 49: 1 };
  if (width !== undefined) props[47] = width;
  if (nonScaling) props[50] = 0;
  const stroke = b.add(24, props);
  b.add(18, { 5: stroke, 37: rgb("3366CC") });
  if (keys) b.clip("Width", duration, [[stroke, 47, keys]], loop);
  return { b, shape, stroke, fillId };
}
