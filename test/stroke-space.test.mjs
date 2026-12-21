import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { drawFrame, hit } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

function tile({ nested = false, effect, interactive = false } = {}) {
  const root = new Board("Root", 400, 260);
  const board = nested ? new Board("Nested", 240, 180) : root;
  if (nested) {
    root.add(92, { 5: 0, 13: 55, 14: 24, 15: 0.4, 16: 1.23, 17: 1.23, 197: 1 });
  }
  const id = board.add(3, { 5: 0, 13: nested ? 100 : 190, 14: nested ? 82 : 120, 16: 2, 17: 0.4 });
  board.add(7, { 5: id, 20: 120, 21: 100 });
  const pen = board.add(24, { 5: id, 47: 10, 48: 1, 49: 1, 50: 0 });
  if (effect === "gradient") {
    const gradient = board.add(22, { 5: pen, 42: -50, 34: 50 });
    board.add(19, { 5: gradient, 38: 0xffd52211, 39: 0 });
    board.add(19, { 5: gradient, 38: 0xff12a5f8, 39: 1 });
  } else {
    board.add(18, { 5: pen, 37: 0xff189aef });
  }
  if (effect === "trim") board.add(47, { 5: pen, 114: 0.05, 115: 0.62, 117: 1 });
  if (effect === "dash") {
    const dash = board.add(506, { 5: pen });
    for (const length of [16, 7]) board.add(507, { 5: dash, 692: length });
  }
  if (interactive) {
    board.add(53, { 55: "Touch" });
    board.add(59, { 138: "pressed" });
    board.add(57);
    board.add(63);
    board.add(62);
    board.add(64);
    board.add(654, { 224: id });
    board.add(658, { 965: 2 });
    board.add(117, { 227: 0 });
  } else {
    // This stroke still uses the original local outline and transform.
    board.paint(id, "d94f68", 2);
  }
  return { bytes: packBoards(nested ? [root, board] : [root]), id };
}

test("non-scaling strokes measure their dash, trim and gradient after the shape transform", async () => {
  for (const effect of ["gradient", "trim", "dash"]) {
    const { bytes } = tile({ effect });
    const steps = [{ inspect({ picture }) {
      const [stroke, local] = picture.draws[0].paints;
      assert.equal(stroke.width, 10);
      assert.deepEqual(stroke.stroke_transform, { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 });
      assert.ok(stroke.paths.length);
      assert.equal(local.stroke_transform, undefined);
      assert.equal(local.paths, undefined);
      if (effect === "gradient") assert.deepEqual(stroke.axis, [90, 120, 290, 120]);
    } }];
    assertStrictPixels(effect, await compare(bytes, { steps }));
  }
});

test("a stroke keeps the enclosing artboard's rotation and scale", async () => {
  const { bytes } = tile({ nested: true });
  assertStrictPixels("nested stroke", await compare(bytes, { steps: [{}] }));
});

test("a compressed shape has a ten-unit stroke on both axes for drawing and both hit paths", () => {
  const { bytes, id } = tile({ interactive: true });
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    const ctx = createCanvas(400, 260).getContext("2d");
    const picture = m.picture();
    drawFrame(ctx, m.board, picture);
    // Left and top edges are at x=70 and y=100. A point four units
    // away belongs to the stroke, one seven units away does not.
    for (const [x, y, inside] of [
      [66, 120, true], [63, 120, false], [190, 96, true], [190, 93, false], [190, 120, false],
    ]) {
      assert.equal(ctx.getImageData(x, y, 1, 1).data[3], inside ? 255 : 0);
      assert.equal(hit(ctx, picture, new Set([id]), x, y), inside ? id : -1);
      m.input(0, 0);
      m.pointerDown(x, y);
      m.pointerUp(x, y);
      assert.equal(Boolean(m.picture(0).inputs[0]), inside);
    }
  } finally {
    m.dispose();
  }
});
