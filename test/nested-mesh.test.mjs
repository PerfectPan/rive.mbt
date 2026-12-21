import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";

function quad(board, host, { indices = [0, 1, 2, 0, 2, 3], shift = 0 } = {}) {
  const mesh = board.add(109, { 5: host, 223: indices });
  return [[0, 0], [1, 0], [1, 1], [0, 1]].map(([u, v]) =>
    board.add(108, { 5: mesh, 24: 100 * u + shift * v, 25: 100 * v, 215: u, 216: v })
  );
}

function pixel(ctx, x, y) {
  return Array.from(ctx.getImageData(x, y, 1, 1).data);
}

test("a moving mesh samples and hits the same child after a seek", () => {
  const parent = new Board("Parent", 240, 160);
  const child = new Board("Child", 100, 100, { 11: 0.5, 12: 0.5 });
  const id = parent.add(92, { 4: "Slot", 5: 0, 13: 20, 14: 20, 197: 1 });
  parent.add(95, { 5: id, 198: 0 });
  const [, , right, left] = quad(parent, id);
  parent.clip("Skew", 60, [
    [right, 24, [[0, 100], [60, 200]]],
    [left, 24, [[0, 0], [60, 100]]],
  ], 0);
  const button = child.rect(0, -25, 0, 50, 100, 0, "00ff00");
  child.rect(0, 25, 0, 50, 100, 0, "ff0000");
  child.add(53, { 55: "SM" });
  child.add(59, { 138: "Left" });
  child.add(57);
  child.add(63);
  child.add(654, { 224: button.id });
  child.add(658, { 965: 2 });
  child.add(117, { 227: 0 });
  const m = new Movie(packBoards([parent, child]));
  const ctx = createCanvas(240, 160).getContext("2d");
  try {
    m.select(0, 0);
    for (const [time, inside] of [[0, false], [1, true], [0.25, false]]) {
      const picture = m.picture(time, true);
      drawFrame(ctx, m.board, picture);
      assert.deepEqual(pixel(ctx, 90, 70), inside ? [0, 255, 0, 255] : [255, 0, 0, 255]);
      assert.deepEqual(m.picture(), picture);
      m.pointerDown(90, 70);
      assert.equal(m.nestedInput("Slot", "Left"), Number(inside));
      m.pointerUp(90, 70);
    }
  } finally {
    m.dispose();
  }
});

test("nested surfaces share the image store, retain parent clips and composite opacity once", async () => {
  const host = new Board("Host", 200, 160);
  const mask = host.rect(0, 65, 70, 90, 100, 0, "00000000");
  const outer = host.add(92, { 5: 0, 13: 20, 14: 20, 18: 0.5, 197: 1 });
  host.add(42, { 5: outer, 92: mask.id, 94: 1 });
  quad(host, outer, { shift: 40 });
  const panel = new Board("Panel", 100, 100);
  const inner = panel.add(92, { 5: 0, 197: 2 });
  quad(panel, inner);
  const tile = new Board("Tile", 100, 100);
  tile.add(100, { 5: 0, 13: 50, 14: 50, 206: 0 });
  tile.rect(0, 50, 50, 100, 100, 0, "ff0000");
  const bitmap = createCanvas(100, 100);
  const src = bitmap.getContext("2d");
  src.fillStyle = "#0000ff";
  src.fillRect(0, 0, 100, 100);
  const assets = [[105, { 203: "tile.png", 204: 1, 207: 100, 208: 100 }]];
  const m = new Movie(packBoards([host, panel, tile], assets));
  try {
    m.select(0);
    await m.setImage(0, bitmap);
    const ctx = createCanvas(200, 160).getContext("2d");
    const picture = m.picture();
    drawFrame(ctx, m.board, picture);
    assert.deepEqual(pixel(ctx, 60, 70), [0, 0, 255, 128]);
    assert.equal(pixel(ctx, 30, 70)[3], 0);
    assert.equal(pixel(ctx, 120, 70)[3], 0);
  } finally {
    m.dispose();
  }
});

test("only rejected meshes fall back to the plain child", () => {
  for (const [indices, width, rejected] of [
    [[0, 1, 5], 100, true], // no such vertex
    [[0, 1, 128], 100, true], // truncated index
    [[0, 0, 1], 100, false], // collapsed triangle
    [[0, 1, 2], 0, false], // no source area
  ]) {
    const parent = new Board("Parent", 100, 100);
    const child = new Board("Child", width, 100);
    child.rect(0, 50, 50, 100, 100, 0, "ff0000");
    const id = parent.add(92, { 5: 0, 197: 1 });
    quad(parent, id, { indices });
    const m = new Movie(packBoards([parent, child]));
    try {
      m.select(0);
      const ctx = createCanvas(100, 100).getContext("2d");
      drawFrame(ctx, m.board, m.picture());
      assert.equal(m.board.warnings.includes("Mesh"), rejected);
      assert.equal(pixel(ctx, 25, 25)[3], rejected ? 255 : 0);
    } finally {
      m.dispose();
    }
  }
});

test("a partial mesh samples its actual triangles and reports out-of-range UVs", () => {
  const parent = new Board("Host", 100, 100);
  const child = new Board("Panel", 100, 100);
  child.paint(0, "ff0000");
  const id = parent.add(92, { 5: 0, 197: 1 });
  const [, , corner] = quad(parent, id, { indices: [0, 1, 2, 0, 1, 3] });
  for (const u of [1, 1.5]) {
    parent.records[corner + 1][1][215] = u;
    const m = new Movie(packBoards([parent, child]));
    try {
      m.select(0);
      const ctx = createCanvas(100, 100).getContext("2d");
      drawFrame(ctx, m.board, m.picture());
      assert.equal(pixel(ctx, 50, 90)[3], 0);
      assert.equal(pixel(ctx, 25, 10)[3], 255);
      assert.equal(m.board.warnings.includes("MeshUV"), u > 1);
    } finally {
      m.dispose();
    }
  }
});

test("a surface under a transformed parent keeps debug geometry in root coordinates", () => {
  const root = new Board("Root", 400, 400, { 11: 0.125, 12: 0.125 });
  root.add(92, { 5: 0, 13: 15, 14: 45, 16: 1.5, 17: 1.25, 197: 1 });
  const holder = new Board("Holder", 100, 100);
  const id = holder.add(92, { 5: 0, 13: 10, 14: 6, 197: 2 });
  quad(holder, id, { shift: 40 });
  const panel = new Board("Panel", 100, 100, { 11: 0.25, 12: 0.25 });
  panel.add(409, { 4: "Box", 5: 0, 7: 50, 8: 60, 494: 2 });
  panel.add(420, { 5: 1, 613: 1, 614: 1 });
  panel.add(41, { 4: "Joint", 5: 0, 89: 10, 90: 25, 91: 25 });
  panel.rect(0, 25, 25, 100, 100, 0, "1122ff");
  const m = new Movie(packBoards([root, holder, panel]));
  try {
    m.select(0);
    const { bones, layouts, draws } = m.picture();
    assert.ok(draws[0].surface);
    assert.deepEqual(bones, [{ x: 117.5, y: 133.75, tip_x: 132.5, tip_y: 133.75 }]);
    assert.deepEqual(layouts, [{ id: -1, name: "Box", x: 42.5, y: 71.25, width: 50, height: 60 }]);
  } finally {
    m.dispose();
  }
});

test("large sibling surfaces share bounded scratch space without retaining earlier pixels", () => {
  const parent = new Board("Parent", 200, 100);
  for (const [x, artboard] of [[100, 2], [0, 1]]) {
    const id = parent.add(92, { 5: 0, 13: x, 197: artboard });
    quad(parent, id);
  }
  const filled = new Board("Filled", 65536, 65536);
  filled.paint(0, "00ff00");
  const half = new Board("Half", 65536, 65536);
  half.rect(0, 16384, 32768, 32768, 65536, 0, "ff0000");
  const m = new Movie(packBoards([parent, filled, half]));
  const allocated = [];
  const previous = globalThis.OffscreenCanvas;
  globalThis.OffscreenCanvas = function (w, h) {
    allocated.push([w, h]);
    if (w > 2048 || h > 2048) throw Error("oversized layer");
    return createCanvas(w, h);
  };
  try {
    m.select(0);
    const ctx = createCanvas(200, 100).getContext("2d");
    drawFrame(ctx, m.board, m.picture());
    assert.deepEqual(allocated, [[2048, 2048]]);
    assert.deepEqual(pixel(ctx, 40, 70), [0, 255, 0, 255]);
    assert.deepEqual(pixel(ctx, 120, 70), [255, 0, 0, 255]);
    assert.equal(pixel(ctx, 180, 70)[3], 0);
  } finally {
    if (previous === undefined) delete globalThis.OffscreenCanvas;
    else globalThis.OffscreenCanvas = previous;
    m.dispose();
  }
});

test("a chain at the nesting limit still composites the last child", () => {
  const boards = Array.from({ length: 17 }, (_, i) => new Board("Layer" + i, 100, 100));
  for (const [i, board] of boards.entries()) {
    if (i === 16) board.paint(0, "ff0000");
    else quad(board, board.add(92, { 5: 0, 197: i + 1 }));
  }
  const m = new Movie(packBoards(boards));
  try {
    m.select(0);
    const ctx = createCanvas(100, 100).getContext("2d");
    const frame = m.picture();
    let draw = frame.draws[0];
    for (let i = 0; i < 16; i++) {
      assert.ok(draw.surface, `expected surface at depth ${i + 1}`);
      draw = draw.surface.draws[0];
    }
    assert.equal(Object.hasOwn(draw, "surface"), false);
    drawFrame(ctx, m.board, frame);
    assert.deepEqual(pixel(ctx, 50, 50), [255, 0, 0, 255]);
  } finally {
    m.dispose();
  }
});
