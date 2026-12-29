import assert from "node:assert/strict";
import { compile } from "../packages/aot/compile.mjs";
import { Board, rgb, stored, write } from "../tools/artboards/format.mjs";

export async function moduleFor(bytes, options) {
  const { code, info } = await compile(bytes, options);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

export const rejectsBoard = (board, matcher, options) =>
  assert.rejects(compile(board.bytes(), options), matcher);

export function soloBoard({
  name = "Solo", width = 160, height = 100, keys = false, machine = false, setup = () => {},
} = {}) {
  const b = new Board(name, width, height);
  const solo = b.add(147, { 4: "Solo", 5: 0, 13: 20, 14: 20 });
  const first = b.rect(solo, 10, 10, 20, 20, 0, "CC3333");
  const second = b.rect(solo, 40, 10, 20, 20, 0, "33CC66");
  const third = b.rect(solo, 70, 10, 20, 20, 0, "3366CC");
  b.records[solo + 1][1][296] = third.id;
  if (keys) {
    b.add(31, { 55: "Timeline 1" });
    b.add(25, { 51: solo });
    b.add(26, { 53: 296 });
    b.add(50, { 67: 0, 122: first.id });
    b.add(50, { 67: 12, 122: second.id });
    b.add(50, { 67: 30, 122: third.id });
  }
  if (machine) {
    b.add(53, { 55: "Machine" });
    b.add(57, { 138: "Layer" });
    b.add(64);
    b.add(63);
    b.add(65, { 151: 2 });
    b.add(61, { 149: 0 });
    b.add(62);
  }
  setup(b, { solo, first, second, third });
  return b;
}

export function soloBytes(board) {
  return write(board.records, id => id === 122 ? "uint" : stored(id));
}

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
