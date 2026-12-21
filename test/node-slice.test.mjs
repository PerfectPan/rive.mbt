import assert from "node:assert/strict";
import test from "node:test";
import { Board } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function slice(board, parent, props) {
  const id = board.add(508, { 5: parent, 697: 100, 698: 80, 699: 185, 700: 135, ...props });
  for (const [kind, position] of [[495, 20], [495, 70], [494, 13], [494, 63]]) {
    board.add(kind, { 5: id, 675: position });
  }
  return id;
}

function target(board, id) {
  board.add(668, { 5: id, 982: 1, 983: "Select" });
  board.add(53, { 55: "Tap" });
  board.add(59, { 138: "Hit" });
  board.add(57);
  board.add(63);
  board.add(114, { 224: id, 225: 2 });
  board.add(117, { 227: 0, 228: 1 });
}

function hit(m, x, y) {
  m.pointerDown(x, y);
  m.pointerUp(x, y);
  const pressed = m.picture(0).inputs[0];
  m.input(0, 0);
  return pressed === 1;
}

test("the nearest sliced node determines the pointer target and semantic bounds", () => {
  for (const width of [185, 0, -160]) {
    const b = new Board("Nested", 340, 240);
    const outer = slice(b, 0, { 699: 260 });
    const left = width < 0 ? 235 : 58;
    const node = slice(b, outer, { 13: left, 14: 36, 699: width });
    const shape = b.shape(node, 50, 40, "aa0000", 8, { 20: 100, 21: 80 });
    target(b, shape.id);
    const m = new Movie(b.bytes());
    try {
      m.select(0, -1, 0);
      if (width === 0) {
        assert.equal(hit(m, left, 85), false);
        continue;
      }
      const [button] = m.semanticNodes();
      assert.deepEqual([button.x, button.y, button.width, button.height],
        [left + Math.min(0, width), 36, Math.abs(width), 135]);
      assert.equal(hit(m, width > 0 ? 205 : 95, 155), true);
      assert.equal(hit(m, width > 0 ? 80 : 265, 95), false);
    } finally {
      m.dispose();
    }
  }
});

test("a rotated cubic uses the current slice stops for pixels and hit testing", async () => {
  const b = new Board("Curve", 340, 250);
  const node = slice(b, 0, { 13: 58, 14: 36, 15: 0.3 });
  const curve = b.path(node, "ab4981", [[0, 45], [0, -25, 80, 8, 100, 25], [106, 80, 39, 80, 0, 45]]);
  b.clip("Stretch", 60, [[node, 699, [[0, 185], [60, 105]]], [node + 1, 675, [[0, 20], [60, 55]]]], 2);
  target(b, curve.id);
  const bytes = b.bytes();
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    // A coarse approximation misses these points on the inside of the curve.
    assert.equal(hit(m, 63.372, 73.716), true);
    assert.equal(hit(m, 135.372, 181.716), true);
  } finally {
    m.dispose();
  }
  assertStrictPixels("curve", await compare(bytes, {
    clip: 0, steps: [0, 0.125, 0.375, 0.5, 0.125].map(dt => ({ dt })),
  }));
});

test("a layout-sized slice clips the same region that accepts presses", async () => {
  const b = new Board("Clip", 340, 240);
  const box = addLayoutBox(b, 0, "Box", { width: 185, height: 135 });
  const node = slice(b, box.id, { 13: 11, 14: 11, 699: 100, 700: 80 });
  const mask = b.add(3, { 5: node, 13: 50, 14: 40 });
  b.add(8, { 5: mask, 20: 100, 21: 80 });
  const surface = b.rect(0, 170, 120, 340, 240, 0, "cb453c");
  b.add(42, { 5: surface.id, 92: node, 94: 1 });
  target(b, surface.id);
  const bytes = b.bytes();
  assertStrictPixels("mask", await compare(bytes, {
    machine: 0,
    steps: [{ dt: 0, inspect({ movie, picture }) {
      const draw = picture.draws.find(d => d.id === surface.id);
      assert.deepEqual(draw.masks[0].paths[0].segments, [[112, 11], [196, 146], [11, 146]]);
      assert.equal(hit(movie, 175, 135), true);
      assert.equal(hit(movie, 240, 120), false);
    } }],
  }));
});

test("a follower measures the deformed path when bound to the path or its shape", async () => {
  for (const key of ["path", "id"]) {
    const b = new Board("Route", 300, 160);
    const node = slice(b, 0, { 13: 17, 14: 23, 699: 180, 700: 80 });
    const route = b.path(node, "177693", [[0, 45], [100, 45]], 1);
    const marker = b.rect(0, 12, 12, 20, 18, 0, "ea3653");
    b.add(165, { 5: marker.id, 173: route[key], 172: 1, 363: 0.5 });
    assertStrictPixels(key, await compare(b.bytes(), {
      steps: [{ dt: 0, inspect({ picture }) {
        const { x, y } = picture.draws.find(d => d.id === marker.id).transform;
        assert.deepEqual([x, y], [107, 68]);
      } }],
    }));
  }
});
