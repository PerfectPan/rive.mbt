import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { aotRejection } from "../app/lab/error-copy.mjs";
import { compile } from "../packages/aot/compile.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function hidePaint(board, shape) {
  board.records[shape.color][1][41] = 0;
  return shape;
}

function pixel(data, width, x, y) {
  const at = (Math.round(y) * width + Math.round(x)) * 4;
  return Array.from(data.slice(at, at + 4));
}

async function referenceAndPixels(label, bytes) {
  const { createPlayer, info } = await moduleFor(bytes, { static: true });
  const p = createPlayer();
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctx = createCanvas(width, height).getContext("2d");
  let pixels = null;
  const samples = await compare(bytes, {
    board: info.board,
    steps: [{
      update(_, movie) { movie.selectStatic(info.board); },
      inspect({ pixels: expected }) {
        p.advance(0);
        p.draw(ctx);
        pixels = ctx.getImageData(0, 0, width, height).data;
        assert.ok(Buffer.from(pixels).equals(Buffer.from(expected)),
          `${label}: AOT pixels differ from the player`);
      },
    }],
  });
  assertStrictPixels(label, samples);
  p.dispose();
  return { width, height, pixels };
}

function intersectionBoard() {
  const b = new Board("Intersection", 160, 120);
  b.rect(0, 20, 110, 24, 16, 0, "2C6FB7");
  const owner = b.group("Owner", 0, 0);
  b.rect(owner, 80, 60, 160, 120, 0, "D9483B");
  const first = hidePaint(b, b.rect(0, 60, 60, 80, 80, 0, "00000000"));
  const second = hidePaint(b, b.oval(0, 90, 60, 80, 80, "00000000"));
  b.add(42, { 5: owner, 92: first.id });
  b.add(42, { 5: owner, 92: second.id });
  return b.bytes();
}

test("AOT fixed masks intersect in authored order and leave following siblings unclipped", async () => {
  const bytes = intersectionBoard();
  const { width, pixels } = await referenceAndPixels("mask intersection", bytes);
  const inside = pixel(pixels, width, 75, 60);
  assert.ok(inside[0] > 180 && inside[1] < 120 && inside[3] > 200, `expected red at intersection: ${inside}`);
  for (const [x, y] of [[30, 60], [120, 60]]) {
    const outside = pixel(pixels, width, x, y);
    assert.equal(outside[3], 0, `expected transparent outside the intersection at (${x},${y}): ${outside}`);
  }
  const sibling = pixel(pixels, width, 20, 110);
  assert.ok(sibling[2] > 140 && sibling[3] > 200, `expected unclipped sibling: ${sibling}`);
});

function nestedLayoutClips(depth) {
  const b = new Board("Layout intersection", 228, 162);
  let parent = 0;
  for (let i = 0; i < depth; i++) {
    const box = b.add(409, {
      5: parent, 7: i === 0 ? 125 : 146, 8: i === depth - 1 ? 72 : 124, 196: true,
    });
    b.records[box + 1][1][494] = b.add(420, { 5: box });
    parent = box;
  }
  b.path(parent, "FFAE33", [[-80, -60], [202, -60], [202, 149], [-80, 149]]);
  return b.bytes();
}

test("layout clips independently bound both axes and count towards the mask limit", async () => {
  // Why: if one box fits completely inside the other, dropping the outer
  // clip can leave the visible pixels unchanged.
  for (const depth of [2, 8]) {
    const { width, pixels } = await referenceAndPixels("layout intersection", nestedLayoutClips(depth));
    assert.deepEqual(pixel(pixels, width, 124, 71), [255, 174, 51, 255]);
    assert.equal(pixel(pixels, width, 125, 60)[3], 0);
    assert.equal(pixel(pixels, width, 100, 72)[3], 0);
  }
  await assert.rejects(compile(nestedLayoutClips(9), { static: true }), /clipping mask limit exceeded/);
});

function groupMaskBoard() {
  const b = new Board("Group mask", 120, 100);
  b.rect(0, 60, 90, 30, 16, 0, "2C6FB7");
  const owner = b.group("Window", 0, 0);
  b.rect(owner, 20, 40, 40, 40, 0, "D9483B");
  b.oval(owner, 100, 40, 40, 40, "2A9D5C");
  const source = hidePaint(b, b.rect(0, 60, 40, 80, 80, 0, "00000000"));
  b.add(42, { 5: owner, 92: source.id });
  return b.bytes();
}

test("AOT group masks clip inherited children without clipping root siblings", async () => {
  const bytes = groupMaskBoard();
  const { width, pixels } = await referenceAndPixels("group mask", bytes);
  assert.ok(pixel(pixels, width, 30, 40)[0] > 180, "expected clipped red child inside the group mask");
  assert.equal(pixel(pixels, width, 10, 40)[3], 0, "expected red child clipped outside the mask");
  assert.ok(pixel(pixels, width, 90, 40)[1] > 120, "expected clipped green child inside the group mask");
  assert.equal(pixel(pixels, width, 110, 40)[3], 0, "expected green child clipped outside the mask");
  assert.ok(pixel(pixels, width, 60, 90)[2] > 140, "expected unclipped blue sibling");
});

function windingBytes(evenodd) {
  const b = new Board("Winding", 120, 120);
  const owner = b.group("Owner", 0, 0);
  b.rect(owner, 60, 60, 100, 100, 0, "D9483B");
  const source = b.add(3, { 5: 0, 13: 60, 14: 60 });
  b.add(7, { 5: source, 20: 80, 21: 80 });
  b.add(7, { 5: source, 20: 40, 21: 40 });
  const fill = b.paint(source, "00000000");
  b.records[fill][1][41] = 0;
  b.add(42, { 5: owner, 92: source, 93: evenodd ? 1 : 0 });
  return b.bytes();
}

test("AOT mask fill rules follow winding and even-odd holes", async () => {
  const nonzero = await referenceAndPixels("wind nonzero", windingBytes(false));
  assert.ok(pixel(nonzero.pixels, nonzero.width, 60, 60)[0] > 180, "expected nonzero center filled");
  assert.ok(pixel(nonzero.pixels, nonzero.width, 60, 30)[0] > 180, "expected nonzero outer band filled");
  const evenodd = await referenceAndPixels("wind evenodd", windingBytes(true));
  assert.equal(pixel(evenodd.pixels, evenodd.width, 60, 60)[3], 0, "expected even-odd center hole");
  assert.ok(pixel(evenodd.pixels, evenodd.width, 60, 30)[0] > 180, "expected even-odd outer band filled");
});

test("AOT masks preserve draw opacity", async () => {
  const b = new Board("Mask opacity", 120, 80);
  const owner = b.group("Owner", 0, 0, 0, { 18: 0.5 });
  b.rect(owner, 60, 40, 80, 60, 0, "D9483B");
  const source = hidePaint(b, b.rect(0, 60, 40, 80, 60, 0, "00000000"));
  b.add(42, { 5: owner, 92: source.id });
  const { width, pixels } = await referenceAndPixels("mask opacity", b.bytes());
  const [r, g, blue, a] = pixel(pixels, width, 60, 40);
  assert.ok(r > 150 && g < 120 && a > 90 && a < 170, `expected half-opacity red: ${[r, g, blue, a]}`);
});

test("AOT empty ViewModel header is accepted only with a complete model declaration", async () => {
  const build = (editAssets = () => {}, editBoard = () => {}) => {
    const b = new Board("Empty model", 120, 80, { 583: 0 });
    const group = b.group("Owner", 0, 0);
    b.rect(group, 60, 40, 80, 60, 0, "D97861");
    const shape = hidePaint(b, b.rect(0, 60, 40, 60, 60, 8, "00000000"));
    b.add(42, { 5: group, 92: shape.id });
    editBoard(b);
    const assets = [[435, { 557: "Scene" }], [437, { 4: "Ink", 566: 0 }]];
    editAssets(assets);
    return packBoards([b], assets);
  };
  await referenceAndPixels("empty model", build());
  for (const [editAssets, editBoard, pattern] of [
    [() => {}, b => { b.records[1][1][583] = 1; }, /invalid ViewModel reference/],
    [() => {}, b => { delete b.records[1][1][583]; }, /invalid ViewModel reference/],
    [assets => { assets[1][1][566] = 1; }, () => {}, /ViewModel instance reference/],
    [assets => { assets[1][1][4] = ""; }, () => {}, /invalid model instance name/],
    [assets => { assets[0][1][557] = "A/B"; }, () => {}, /invalid model name/],
    [assets => { assets[0][1][5] = 0; }, () => {}, /unsupported property 5 on ViewModel/],
    [assets => { assets[1][1][5] = 0; }, () => {}, /unsupported property 5 on ViewModelInstance/],
    [assets => { assets.push([435, { 557: "Other" }]); }, () => {}, /unsupported record 435/],
    [assets => { assets.splice(1, 0, [448, { 557: "x" }]); }, () => {}, /unsupported record 435 ViewModel/],
    [assets => { assets.reverse(); }, () => {}, /unsupported record 437/],
  ]) {
    await assert.rejects(compile(build(editAssets, editBoard), { static: true }), pattern);
  }
  const bound = build(undefined, b => {
    b.add(447, { 586: 37, 588: new Uint8Array([0, 0]) });
  });
  await assert.rejects(compile(bound, { static: true }), /unsupported record 447/);
});

function fanoutBytes(count, kind = "rect") {
  const b = new Board("Fan", 240, 160);
  const owner = b.group("Tiles", 0, 0);
  const source = kind === "star"
    ? hidePaint(b, b.shape(0, 120, 80, "5CAEAA", 52, { 20: 160, 21: 120, 125: 512, 127: .6 }))
    : hidePaint(b, b.rect(0, 120, 80, 160, 120, 12, "5CAEAA"));
  b.add(42, { 5: owner, 92: source.id });
  for (let i = 0; i < count; i++) {
    b.rect(owner, 10 + (i % 16) * 14, 10 + Math.floor(i / 16) * 12,
      10, 8, 2, i % 2 ? "EFB871" : "92DBD2");
  }
  return b.bytes();
}

test("AOT allows a simple source over many targets and rejects a complex source", async () => {
  await compile(fanoutBytes(128), { static: true });
  await assert.rejects(compile(fanoutBytes(68, "star"), { static: true }),
    /geometry limit exceeded/);
});

function baseMask() {
  const b = new Board("Malformed mask", 120, 80);
  const owner = b.group("Owner", 0, 0);
  const target = b.rect(owner, 60, 40, 80, 60, 0, "D97861");
  const source = hidePaint(b, b.rect(0, 60, 40, 60, 60, 8, "00000000"));
  const mask = b.add(42, { 5: owner, 92: source.id });
  return { b, owner, target, source, mask };
}

test("Lab explains unsupported mask motion and cycles while retaining the compiler reason", () => {
  for (const [reason, hint] of [
    ["animated clipping source is unsupported", /固定遮罩.*关键帧/],
    ["cyclic clipping masks", /遮罩.*循环引用/],
  ]) {
    const message = aotRejection(reason);
    assert.match(message, hint);
    assert.ok(message.includes(reason));
  }
});

test("AOT rejects malformed, animated, cyclic and over-budget masks before emission", async () => {
  for (const [field, value, pattern] of [
    [5, undefined, /invalid clipping owner/],
    [5, 0, /invalid clipping owner/],
    [5, 999, /invalid clipping hierarchy/],
    [92, undefined, /clipping requires a shape source/],
    [92, 0, /clipping requires a shape source/],
    [92, 999, /clipping requires a shape source/],
    [93, 3, /invalid clipping fill rule/],
    [94, 0, /unsupported hidden clipping shape/],
  ]) {
    const ctx = baseMask();
    const props = ctx.b.records[ctx.mask + 1][1];
    if (value === undefined) delete props[field];
    else props[field] = value;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), pattern);
  }
  {
    const ctx = baseMask();
    ctx.b.records[ctx.mask + 1][1][92] = ctx.source.path;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /clipping requires a shape source/);
  }
  {
    const ctx = baseMask();
    ctx.b.records[ctx.mask + 1][1][5] = ctx.source.path;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /unsupported clipping owner/);
  }
  {
    const ctx = baseMask();
    ctx.b.records[ctx.source.id + 1][1][5] = ctx.owner;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /invalid clipping hierarchy/);
  }
  {
    const ctx = baseMask();
    ctx.b.records[ctx.source.id + 1][1][5] = ctx.source.id;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /invalid clipping hierarchy/);
  }
  for (const [tracks, pattern] of [
    [ctx => [[ctx.source.id, 13, [[0, 10], [60, 30]]]], /animated clipping source is unsupported/],
    [ctx => [[ctx.source.path, 20, [[0, 10], [60, 30]]]], /animated clipping source is unsupported/],
  ]) {
    const ctx = baseMask();
    ctx.b.clip("Move", 60, tracks(ctx));
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), pattern);
  }
  {
    const ctx = baseMask();
    const parent = ctx.b.group("Source parent", 0, 0);
    ctx.b.records[ctx.source.id + 1][1][5] = parent;
    ctx.b.clip("Move", 60, [[parent, 13, [[0, 4], [30, 12]]]]);
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /animated clipping source is unsupported/);
  }
  {
    const ctx = baseMask();
    ctx.b.trim(ctx.source, .2, .9);
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /unsupported clipping source/);
  }
  {
    const ctx = baseMask();
    const empty = ctx.b.group("Empty", 0, 0);
    ctx.b.add(42, { 5: empty, 92: ctx.source.id });
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /clipping shape has no display target/);
  }
  {
    const ctx = baseMask();
    const witness = ctx.b.rect(0, 110, 70, 10, 10, 0, "F2874C");
    ctx.b.records[witness.color][1][41] = 0;
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /unsupported invisible or non-scaling paint/);
  }
  {
    const ctx = baseMask();
    for (let i = 0; i < 8; i++) ctx.b.add(42, { 5: ctx.owner, 92: ctx.source.id });
    await assert.rejects(compile(ctx.b.bytes(), { static: true }), /clipping mask limit exceeded/);
  }
  {
    const b = new Board("Contours", 120, 80);
    const owner = b.group("Owner", 0, 0);
    b.rect(owner, 60, 40, 60, 40, 0, "D97861");
    const source = b.add(3, { 5: 0, 13: 60, 14: 40 });
    for (let i = 0; i < 33; i++) b.add(7, { 5: source, 20: 10, 21: 10 });
    const fill = b.paint(source, "00000000");
    b.records[fill][1][41] = 0;
    b.add(42, { 5: owner, 92: source });
    await assert.rejects(compile(b.bytes(), { static: true }), /clipping source contour limit exceeded/);
  }
  for (const count of [2, 4]) {
    const b = new Board("Cycle", 150, 110);
    const owners = Array.from({ length: count }, () => b.group("g", 0, 0));
    const shapes = owners.map((parent, i) => b.rect(parent, 20 + i * 30, 60, 40, 40, 2, "D97861").id);
    for (let i = 0; i < count; i++) {
      b.add(42, { 5: owners[i], 92: shapes[(i + 1) % count] });
    }
    await assert.rejects(compile(b.bytes(), { static: true }), /cyclic clipping masks/);
  }
});
