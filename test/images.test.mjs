import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame, hit } from "../packages/host/canvas.mjs";
import { ImageStore, inspectImageBytes } from "../packages/host/images.mjs";
import { compare, official } from "./reference.mjs";
import { mat, mul, skinProps, tendonProps, validPixels } from "./rig-helpers.mjs";

// Minimal .riv v7 writer supporting image assets, blobs and meshes for tests.
const STRINGS = new Set([4, 55, 138, 203]);
const COLORS = new Set([37, 38, 88]);
const BLOBS = new Set([212, 223, 359]);
const UNSIGNED = new Set([
  5, 23, 32, 40, 41, 48, 49, 50, 51, 53, 56, 57, 59, 60, 61, 62, 67, 68, 69,
  92, 93, 94, 95, 102, 103, 110, 111, 112, 113, 117, 125, 129, 141, 149, 151,
  152, 155, 156, 158, 160, 164, 165, 167, 168, 171, 173, 174, 175, 181, 196,
  197, 198, 201, 204, 206, 224, 225, 227, 228, 236, 237, 238, 298, 376, 536,
  672, 673, 895, 1073, 1074, 1075, 1076, 1077, 1078,
]);

function pushVaruint(out, n) {
  if (!Number.isSafeInteger(n) || n < 0 || n > 0xffffffff) throw Error("Invalid uint: " + n);
  do {
    const v = n & 127;
    n >>>= 7;
    out.push(n ? v | 128 : v);
  } while (n);
}

function encodeVaruints(values) {
  const out = [];
  for (const v of values) pushVaruint(out, v);
  return Uint8Array.from(out);
}

function encodeRiv(records) {
  const out = [82, 73, 86, 69, 7, 0, 0, 0];
  const buf = Buffer.alloc(4);
  for (const [kind, props] of records) {
    pushVaruint(out, kind);
    for (const [k, value] of Object.entries(props)) {
      if (value === undefined) continue;
      const id = Number(k);
      pushVaruint(out, id);
      if (STRINGS.has(id)) {
        const s = new TextEncoder().encode(value);
        pushVaruint(out, s.length);
        out.push(...s);
      } else if (BLOBS.has(id)) {
        const b = value instanceof Uint8Array ? value : Uint8Array.from(value);
        pushVaruint(out, b.length);
        for (let i = 0; i < b.length; i++) out.push(b[i]);
      } else if (UNSIGNED.has(id)) {
        pushVaruint(out, value);
      } else if (COLORS.has(id)) {
        buf.writeUInt32LE(value >>> 0);
        out.push(...buf);
      } else {
        buf.writeFloatLE(value);
        out.push(...buf);
      }
    }
    pushVaruint(out, 0);
  }
  return Uint8Array.from(out);
}

class MediaBoard {
  records = [];
  constructor(name, width, height, props = {}) {
    this.add(1, { 4: name, 7: width, 8: height, ...props });
  }
  add(kind, props = {}) {
    this.records.push([kind, props]);
    return this.records.length - 1;
  }
  rect(parent, x, y, w, h, argb, extra = {}) {
    const id = this.add(3, { 5: parent, 13: x, 14: y, ...extra });
    this.add(7, { 5: id, 20: w, 21: h });
    const fill = this.add(20, { 5: id });
    this.add(18, { 5: fill, 37: argb });
    return id;
  }
  clip(name, duration, tracks, loop = 1) {
    this.add(31, { 55: name, 56: 60, 57: duration, 59: loop });
    const grouped = new Map();
    for (const [id, prop, keys] of tracks) {
      if (!grouped.has(id)) grouped.set(id, []);
      grouped.get(id).push([prop, keys]);
    }
    for (const [id, entries] of grouped) {
      this.add(25, { 51: id });
      for (const [prop, keys] of entries) {
        this.add(26, { 53: prop });
        for (const [frame, value, mode = 1] of keys) {
          this.add(30, { 67: frame, 68: mode, 70: value });
        }
      }
    }
  }
}

function packRiv(boards, assets = []) {
  const records = [[23, {}]];
  for (const b of boards) records.push(...b.records);
  for (const a of assets) {
    const props = { 203: a.name ?? "", 204: a.assetId ?? 0 };
    if (a.kind === 105) {
      if (a.width != null) props[208] = a.width;
      if (a.height != null) props[207] = a.height;
    }
    records.push([a.kind, props]);
    if (a.bytes && a.bytes.length > 0) {
      records.push([106, { 212: a.bytes }]);
    }
  }
  return encodeRiv(records);
}

// Generate small 4-quadrant test images (red TL, green TR, blue BL, yellow BR).
function makeQuadrantImage(format = "png", size = 32) {
  const c = createCanvas(size, size);
  const ctx = c.getContext("2d");
  const half = size / 2;
  ctx.fillStyle = "#ff0000";
  ctx.fillRect(0, 0, half, half);
  ctx.fillStyle = "#00ff00";
  ctx.fillRect(half, 0, half, half);
  ctx.fillStyle = "#0000ff";
  ctx.fillRect(0, half, half, half);
  ctx.fillStyle = "#ffff00";
  ctx.fillRect(half, half, half, half);
  return { canvas: c, bytes: new Uint8Array(c.encodeSync(format)) };
}

function makeSolidImage(color, format = "png", size = 16) {
  const c = createCanvas(size, size);
  const ctx = c.getContext("2d");
  ctx.fillStyle = color;
  ctx.fillRect(0, 0, size, size);
  return { canvas: c, bytes: new Uint8Array(c.encodeSync(format)) };
}

function pixelAt(canvas, x, y) {
  const d = canvas.getContext("2d").getImageData(x, y, 1, 1).data;
  return [d[0], d[1], d[2], d[3]];
}

test("embedded PNG/JPEG/WebP, global asset slots, draw order, origin, opacity, clip and nesting match official pixels", async () => {
  await official();
  const png = makeQuadrantImage("png", 32);
  const jpg = makeSolidImage("#20b040", "jpeg", 24);
  const webp = makeSolidImage("#3060f0", "webp", 24);

  // Child artboard (index 1) has WebP image (slot 4) with non-default origin & clip.
  const child = new MediaBoard("Badge", 60, 60);
  child.add(100, { 5: 0, 13: 30, 14: 30, 15: 0.2, 18: 0.85, 206: 4, 380: 0.25, 381: 0.75 });

  // Root artboard (index 0): Shape behind Image behind Shape, plus clipped JPEG and nested child.
  const root = new MediaBoard("Main", 200, 140);
  const topShape = root.rect(0, 75, 45, 22, 22, 0xff222222); // drawn last (on top)
  const clipMask = root.rect(0, 150, 50, 20, 20, 0x00000000); // transparent clip source
  const jpgNode = root.add(100, { 5: 0, 13: 150, 14: 50, 16: 1.5, 17: 1.5, 206: 3 });
  root.add(42, { 5: jpgNode, 92: clipMask, 94: 1 });
  const pngNode = root.add(100, { 5: 0, 13: 55, 14: 55, 15: 0.25, 16: 1.4, 17: 1.2, 18: 0.9, 206: 2, 380: 0.5, 381: 0.5 });
  root.add(92, { 5: 0, 13: 110, 14: 95, 18: 0.8, 197: 1 }); // NestedArtboard -> Badge
  root.rect(0, 55, 55, 70, 70, 0xffeeeeee); // drawn first (behind)
  root.clip("Move", 60, [
    [pngNode, 13, [[0, 55], [60, 75]]],
    [topShape, 14, [[0, 45], [60, 65]]],
  ], 1);

  const bytes = packRiv([root, child], [
    { kind: 141, name: "inter.ttf", assetId: 1, bytes: new Uint8Array([1, 2, 3, 4]) }, // slot 0 (non-image)
    { kind: 406, name: "beep.wav", assetId: 2, bytes: new Uint8Array([5, 6]) },        // slot 1 (non-image)
    { kind: 105, name: "quad.png", assetId: 10, width: 32, height: 32, bytes: png.bytes },  // slot 2
    { kind: 105, name: "green.jpg", assetId: 11, width: 24, height: 24, bytes: jpg.bytes }, // slot 3
    { kind: 105, name: "blue.webp", assetId: 12, width: 24, height: 24, bytes: webp.bytes }, // slot 4
  ]);

  validPixels(await compare(bytes, { clip: 0, steps: [{}, { dt: 0.5 }] }));

  // Verify actual drawn colors and hit testing on our renderer.
  const movie = new Movie(bytes);
  await movie.ready();
  assert.deepEqual(movie.imageIssues(), []);
  assert.equal(movie.info.assets.length, 5);
  assert.equal(movie.info.assets[2].bytes, png.bytes.length);
  movie.select(0, 0, -1);
  const pic = movie.picture(0, true);
  const canvas = createCanvas(200, 140);
  drawFrame(canvas.getContext("2d"), movie.board, pic);

  // Clipped JPEG inside (150, 50) is green; outside the 20x20 clip mask at (165, 50) stays empty.
  const insideClip = pixelAt(canvas, 150, 50);
  assert.ok(insideClip[1] > 140 && insideClip[0] < 80, `expected green inside clip, got ${insideClip}`);
  const outsideClip = pixelAt(canvas, 165, 50);
  assert.equal(outsideClip[3], 0, `expected clipped-out alpha 0, got ${outsideClip}`);

  // Nested WebP renders blue pixels inside nested artboard bounds.
  const nestedPx = pixelAt(canvas, 145, 118);
  assert.ok(nestedPx[2] > 160 && nestedPx[3] > 150, `expected blue nested WebP, got ${nestedPx}`);

  // Hit test respects clip mask on Image.
  const targets = new Set([jpgNode]);
  assert.equal(hit(canvas.getContext("2d"), pic, targets, 150, 50), jpgNode);
  assert.equal(hit(canvas.getContext("2d"), pic, targets, 165, 50), -1);
  movie.dispose();
});

test("host external overrides, async redraw while paused, missing/corrupt/bomb defenses and instance isolation", async () => {
  await official();
  const red = makeSolidImage("#e01010", "png", 16);
  const blue = makeSolidImage("#1030e0", "png", 16);

  const b = new MediaBoard("External", 64, 64);
  b.add(100, { 5: 0, 13: 16, 14: 32, 206: 0, 380: 0.5, 381: 0.5 }); // embedded
  b.add(100, { 5: 0, 13: 48, 14: 32, 206: 1, 380: 0.5, 381: 0.5 }); // referenced (out of band)
  const bytes = packRiv([b], [
    { kind: 105, name: "a.png", assetId: 100, width: 16, height: 16, bytes: red.bytes },
    { kind: 105, name: "b.png", assetId: 101, width: 16, height: 16, bytes: new Uint8Array(0) },
  ]);

  // 1) Host override takes priority on slot 0 and deferred async promise updates slot 1 while paused.
  let resolveDeferred;
  const deferred = new Promise((r) => { resolveDeferred = r; });
  let updates = 0;
  const m1 = new Movie(bytes, {
    images: { 0: blue.canvas, 1: deferred },
    onImageReady: () => { updates++; },
  });
  m1.select();
  const pic1 = m1.picture(); // static / paused frame 0
  const c1 = createCanvas(64, 64);
  drawFrame(c1.getContext("2d"), m1.board, pic1);
  // Slot 0 immediately drew blue override (not embedded red), slot 1 still empty.
  assert.ok(pixelAt(c1, 16, 32)[2] > 200);
  assert.equal(pixelAt(c1, 48, 32)[3], 0);

  // Resolve async image for slot 1 -> notifies paused host to redraw the same frame.
  resolveDeferred(red.bytes);
  await m1.ready();
  assert.ok(updates >= 1);
  drawFrame(c1.getContext("2d"), m1.board, pic1);
  assert.ok(pixelAt(c1, 48, 32)[0] > 200);

  // 2) Second Movie instance stays completely isolated: slot 0 is embedded red, slot 1 reports missing.
  const m2 = new Movie(bytes);
  await m2.ready();
  assert.deepEqual(m2.imageIssues(), [{ id: 1, name: "b.png", state: "missing", error: "missing" }]);
  m2.select();
  const c2 = createCanvas(64, 64);
  drawFrame(c2.getContext("2d"), m2.board, m2.picture());
  assert.ok(pixelAt(c2, 16, 32)[0] > 200);
  assert.equal(pixelAt(c2, 48, 32)[3], 0);

  // 3) Stale async resolution never overwrites newer override or triggers redraw after dispose.
  let resolveStale;
  const stalePromise = new Promise((r) => { resolveStale = r; });
  let staleNotified = 0;
  m2.onImageUpdate(() => { staleNotified++; });
  m2.setImage(1, stalePromise);
  m2.setImage(1, blue.canvas); // supersedes stalePromise immediately
  staleNotified = 0;
  resolveStale(red.bytes);
  await new Promise((r) => setTimeout(r, 20));
  assert.equal(staleNotified, 0);
  assert.equal(m2.images.get(1), blue.canvas);

  // 4) No network URLs allowed.
  assert.throws(() => m2.setImage(1, "https://example.com/x.png"), /URL image sources are disabled/);

  // 5) Pixel-bomb PNG header (20000x20000) and corrupt bytes rejected before decoding; readBytes called once.
  const bombPng = new Uint8Array(red.bytes);
  const view = new DataView(bombPng.buffer);
  view.setUint32(16, 20000, false);
  view.setUint32(20, 20000, false);
  assert.equal(inspectImageBytes(bombPng).width, 20000);

  let readCalls = 0;
  const store = new ImageStore(
    [
      { asset_id: 1, name: "bomb.png", image: true, width: 20000, height: 20000, bytes: bombPng.length },
      { asset_id: 2, name: "bad.png", image: true, width: 16, height: 16, bytes: 16 },
      { asset_id: 3, name: "ok.png", image: true, width: 16, height: 16, bytes: red.bytes.length },
    ],
    (id) => {
      readCalls++;
      if (id === 0) return bombPng;
      if (id === 1) return new Uint8Array(16).fill(0x42);
      return red.bytes;
    },
  );
  await store.ready();
  assert.equal(readCalls, 3); // read exactly once per image at load time
  assert.equal(store.status(0).error, "oversize-dimensions");
  assert.equal(store.status(1).error, "unsupported-format");
  assert.equal(store.status(2).state, "ready");
  const bmp = store.get(2);
  assert.equal(store.get(2), bmp); // no duplicate decode on repeated reads
  store.dispose();
  assert.equal(store.get(2), null);
  m1.dispose();
  m2.dispose();
});

function slicedImage(board, props, mode, stops = [10, 30]) {
  const image = board.add(100, { 5: 0, 206: 0, ...props });
  const slicer = board.add(493, { 5: image });
  for (const axis of [495, 494]) {
    for (const offset of stops) board.add(axis, { 5: slicer, 675: offset });
  }
  board.add(491, { 5: slicer, 672: 4, 673: mode });
  return image;
}

test("sliced quadrants keep fixed corners, repeat the center and mirror the hole", async () => {
  await official();
  const { bytes } = makeQuadrantImage("png", 40);
  const board = new MediaBoard("Slices", 320, 160);
  const hole = slicedImage(board, { 13: 60, 14: 40, 16: 3, 17: 2 }, 2);
  const tiles = slicedImage(board, { 13: 240, 14: 40, 16: 3, 17: 2 }, 1);
  const mirror = slicedImage(board, { 13: 60, 14: 120, 16: -3, 17: 2 }, 2);
  const movie = new Movie(packRiv([board], [{ kind: 105, width: 40, height: 40, bytes }]));
  try {
    await movie.ready();
    movie.select(0);
    const picture = movie.picture();
    const canvas = createCanvas(320, 160);
    const ctx = canvas.getContext("2d");
    drawFrame(ctx, movie.board, picture);
    const ids = new Set([hole, tiles, mirror]);
    const red = [255, 0, 0, 255], green = [0, 255, 0, 255];
    const blue = [0, 0, 255, 255], yellow = [255, 255, 0, 255];
    const check = (x, y, color, id) => {
      assert.deepEqual(pixelAt(canvas, x, y), color, "pixel at " + [x, y]);
      assert.equal(hit(ctx, picture, ids, x, y), id, "hit at " + [x, y]);
    };
    check(4, 4, red, hole);
    check(116, 76, yellow, hole);
    check(5, 85, green, mirror);
    check(115, 155, blue, mirror);
    for (const y of [40, 120]) check(60, y, [0, 0, 0, 0], -1);
    // Five by three 20-pixel tiles fill the area between the fixed borders.
    for (let x = 190; x < 290; x += 20) {
      for (let y = 10; y < 70; y += 20) {
        check(x + 4, y + 4, red, tiles);
        check(x + 16, y + 4, green, tiles);
        check(x + 4, y + 16, blue, tiles);
        check(x + 16, y + 16, yellow, tiles);
      }
    }
  } finally {
    movie.dispose();
  }
});

test("coincident slice axes stretch one texture coordinate across a visible center", async () => {
  await official();
  const { bytes } = makeQuadrantImage();
  for (const filter of [1, 2]) {
    const board = new MediaBoard("Slice", 80, 80);
    const image = slicedImage(board, { 13: 40, 14: 40, 16: 2, 17: 2, 1076: filter }, 0, [16, 16]);
    const movie = new Movie(packRiv([board], [{ kind: 105, width: 32, height: 32, bytes }]));
    try {
      await movie.ready();
      movie.select(0);
      const frame = movie.picture();
      const canvas = createCanvas(80, 80);
      const ctx = canvas.getContext("2d");
      drawFrame(ctx, movie.board, frame);
      // Linear filtering averages the four adjacent texels. Nearest picks yellow.
      const expected = filter === 1 ? [128, 128, 64, 255] : [255, 255, 0, 255];
      for (const x of [26, 40, 54]) {
        const pixel = pixelAt(canvas, x, 37);
        assert.equal(hit(ctx, frame, new Set([image]), x, 37), image);
        assert.ok(pixel.every((v, i) => Math.abs(v - expected[i]) <= 1), "filter " + filter + " got " + pixel);
      }
    } finally {
      movie.dispose();
    }
  }
});

test("mesh vertex animation, skinned bone deformation, nested mesh transform and degenerate triangles", async () => {
  await official();
  const quad = makeQuadrantImage("png", 64);

  // Build child artboard with an animated unskinned mesh + degenerate triangle.
  const child = new MediaBoard("MeshChild", 100, 100);
  const img = child.add(100, { 5: 0, 13: 50, 14: 50, 206: 0 });
  // 4 corners + 1 collinear vertex for a degenerate triangle [0,1,4] that must be skipped safely.
  const mesh = child.add(109, { 5: img, 223: encodeVaruints([0, 1, 2, 0, 2, 3, 0, 1, 4]) });
  const v0 = child.add(111, { 5: mesh, 24: -40, 25: -40, 215: 0, 216: 0 }); // TL red
  const v1 = child.add(111, { 5: mesh, 24: 40, 25: -40, 215: 1, 216: 0 });  // TR green
  const v2 = child.add(111, { 5: mesh, 24: 40, 25: 40, 215: 1, 216: 1 });   // BR yellow
  const v3 = child.add(111, { 5: mesh, 24: -40, 25: 40, 215: 0, 216: 1 });  // BL blue
  child.add(108, { 5: mesh, 24: 0, 25: -40, 215: 0.5, 216: 0 });            // collinear with v0,v1
  child.clip("Stretch", 60, [
    [v1, 24, [[0, 40], [60, 0]]], // pull green corner left across the top edge
    [v2, 24, [[0, 40], [60, 0]]],
  ], 0);

  // Root artboard (0): skinned mesh bound to a rotating bone + nested MeshChild.
  const root = new MediaBoard("MeshRoot", 240, 140);
  const mRoot = mat(60, 70, 0);
  const bone = root.add(41, { 5: 0, 89: 50, 90: 60, 91: 70, 15: 0 });
  const skImg = root.add(100, { 5: 0, 13: 0, 14: 0, 206: 0 });
  const skMesh = root.add(109, { 5: skImg, 223: encodeVaruints([0, 1, 2, 0, 2, 3]) });
  const skin = root.add(43, skinProps(skMesh, mat(0, 0, 0)));
  root.add(44, tendonProps(skin, bone, mRoot)); // bone slot 1

  const corners = [
    [20, 30, 0, 0],   // TL red
    [100, 30, 1, 0],  // TR green
    [100, 110, 1, 1], // BR yellow
    [20, 110, 0, 1],  // BL blue
  ];
  for (const [x, y, u, v] of corners) {
    const vid = root.add(111, { 5: skMesh, 24: x, 25: y, 215: u, 216: v });
    root.add(45, { 5: vid, 102: 255, 103: 1 });
  }
  // Host nested MeshChild (100x100, origin 0,0) at (150, 30), scaled 0.8 -> spans [150..230] x [30..110].
  // Mesh center (50, 50) lands at (190, 70), TR green quadrant at [190..222] x [38..70].
  const nestedHost = root.add(92, { 5: 0, 13: 150, 14: 30, 16: 0.8, 17: 0.8, 197: 1 });
  root.add(96, { 5: nestedHost, 198: 0, 201: 1 }); // NestedSimpleAnimation playing Stretch
  root.clip("RotateBone", 60, [
    [bone, 15, [[0, 0], [60, Math.PI / 2]]], // 90 deg CW: TL red -> TR, TR green -> BR
  ], 0);

  const bytes = packRiv([root, child], [
    { kind: 105, name: "quad.png", assetId: 1, width: 64, height: 64, bytes: quad.bytes },
  ]);

  const movie = new Movie(bytes);
  await movie.ready();
  assert.deepEqual(movie.info.boards[0].warnings, []);
  assert.deepEqual(movie.info.boards[1].warnings, []);
  movie.select(0, 0, -1);

  const c = createCanvas(240, 140);
  const ctx = c.getContext("2d");

  // Frame 0 (rot=0): TL(40, 50) is red, TR(80, 50) is green, nested child TR(205, 55) is green.
  const p0 = movie.picture(0, true);
  drawFrame(ctx, movie.board, p0);
  const tl0 = pixelAt(c, 40, 50);
  const tr0 = pixelAt(c, 80, 50);
  assert.ok(tl0[0] > 200 && tl0[1] < 40 && tl0[2] < 40, `t=0 TL should be red, got ${tl0}`);
  assert.ok(tr0[1] > 200 && tr0[0] < 40 && tr0[2] < 40, `t=0 TR should be green, got ${tr0}`);
  const nestedTr0 = pixelAt(c, 205, 55);
  assert.ok(nestedTr0[1] > 200 && nestedTr0[0] < 40, `t=0 nested TR should be green, got ${nestedTr0}`);

  // Hit test hits inside skinned mesh and misses outside.
  assert.equal(hit(ctx, p0, new Set([skImg]), 40, 50), skImg);
  assert.equal(hit(ctx, p0, new Set([skImg]), 5, 5), -1);

  // Frame 60 (1.0s, rot=+pi/2 CW): TL red moved to TR(80, 50), BL blue moved to TL(40, 50),
  // and nested MeshChild right edge collapsed to x=190 so (205, 55) is now empty!
  const p1 = movie.picture(1.0, true);
  drawFrame(ctx, movie.board, p1);
  const tl1 = pixelAt(c, 40, 50);
  const tr1 = pixelAt(c, 80, 50);
  assert.ok(tl1[2] > 200 && tl1[0] < 40, `t=1 TL should now be blue after +90deg bone rotation, got ${tl1}`);
  assert.ok(tr1[0] > 200 && tr1[1] < 40, `t=1 TR should now be red after +90deg bone rotation, got ${tr1}`);
  const nestedTr1 = pixelAt(c, 205, 55);
  assert.equal(nestedTr1[3], 0, `t=1 nested TR should be empty after vertex animation, got ${nestedTr1}`);

  movie.dispose();
});

test("images and fonts share the same file asset order even after artboards", () => {
  const font = Uint8Array.of(0x4f, 0x54, 0x54, 0x4f);
  const file = packRiv([new MediaBoard("Page", 10, 10)], [
    { kind: 649, name: "opaque", bytes: Uint8Array.of(7) },
    { kind: 105, name: "external", width: 1, height: 1 },
    { kind: 141, name: "embedded", assetId: 0xfedcba98, bytes: font },
  ]);
  const m = new Movie(file);
  assert.equal(m.info.assets[1].image, true);
  assert.equal(m.info.fonts[0].index, 2);
  assert.equal(m.info.fonts[0].asset_id, 0xfedcba98);
  assert.equal(m.info.assets[2].asset_id, m.info.fonts[0].asset_id);
  assert.deepEqual([...m.fontBytes(2)], [...font]);
  assert.equal(m.fontBytes(1).length, 0);
  m.dispose();
});
