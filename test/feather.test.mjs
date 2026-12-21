import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame, hit } from "../packages/host/canvas.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

const IDENTITY = { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0 };
const BLACK = 0xff000000;

// A strength is two standard deviations, so 12 blurs with sigma 6. An edge on a
// pixel boundary gives about 119/86/36 at 0.5/2.5/6.5px outside and 255 minus
// that inside.
const EDGE = [119, 86, 36];
const TOLERANCE = 8;

function rect(x, y, w, h) {
  return [{ segments: [[x, y], [x + w, y], [x + w, y + h], [x, y + h]], closed: true }];
}

function feather(strength, extra = {}) {
  return { strength, offset_x: 0, offset_y: 0, inner: false, local_offset: false, ...extra };
}

function fill(argb, soft, extra = {}) {
  return { width: 0, opacity: 1, stops: [{ offset: 0, argb }], axis: [], evenodd: false, feather: soft, ...extra };
}

function shape(paints, paths, transform = IDENTITY, extra = {}) {
  return { id: 0, transform: { ...IDENTITY, ...transform }, masks: [], opacity: 1, paths, paints, ...extra };
}

function render(draws, size = 120, board = { width: size, height: size }) {
  const canvas = createCanvas(size, size);
  const ctx = canvas.getContext("2d");
  drawFrame(ctx, board, { draws });
  const pixel = (x, y) => {
    const [r, g, b, a] = ctx.getImageData(Math.round(x), Math.round(y), 1, 1).data;
    return [r, g, b, a];
  };
  return { ctx, size, pixel, alpha: (x, y) => pixel(x, y)[3] };
}

function near(actual, expected, label) {
  assert.ok(Math.abs(actual - expected) <= TOLERANCE, `${label}: expected ${expected}, got ${actual}`);
}

test("an outer feather softens a straight edge by half the strength", () => {
  const img = render([shape([fill(BLACK, feather(12, { local_offset: true }))], rect(60, 20, 40, 80))]);
  [59, 57, 53].forEach((x, i) => near(img.alpha(x, 60), EDGE[i], `outside ${x}`));
  [60, 62, 66].forEach((x, i) => near(img.alpha(x, 60), 255 - EDGE[i], `inside ${x}`));
  near(img.alpha(100, 60), EDGE[0], "the right edge softens alike");
  assert.equal(img.alpha(80, 60), 255, "the centre stays opaque");
  assert.equal(img.alpha(70, 1), 0, "nothing beyond three sigma");
  assert.deepEqual(img.pixel(62, 60).slice(0, 3), [0, 0, 0], "the blur keeps the paint colour");
});

// An inner feather is the inward bleed of everything outside the fill: a band
// along the inside of each edge, with nothing left in the middle.
test("an inner feather softens a band inside the unshifted fill and stops hard at its edge", () => {
  const img = render([shape([fill(BLACK, feather(12, { inner: true }))], rect(20, 20, 80, 80))]);
  assert.equal(img.alpha(19, 60), 0, "nothing outside the fill");
  [20, 22, 26].forEach((x, i) => near(img.alpha(x, 60), EDGE[i], `inside ${x}`));
  near(img.alpha(99, 60), EDGE[0], "the right edge fades alike");
  assert.equal(img.alpha(100, 60), 0);
  assert.equal(img.alpha(60, 60), 0, "the middle is left to what lies beneath");
  assert.equal(img.alpha(60, 19), 0, "the top edge stays hard outside");
  near(img.alpha(60, 20), EDGE[0], "and bleeds inside");
});

// The fill begins on canvas column `edge`; `far` pixels out the blur is 6.5px wide.
function assertEdgeAt(img, edge, y, far, label) {
  near(img.alpha(edge - 1, y), EDGE[0], `${label} outside`);
  near(img.alpha(edge, y), 255 - EDGE[0], `${label} inside`);
  near(img.alpha(edge - far, y), EDGE[2], `${label} reach`);
}

// The fill ends on canvas column `edge`.
function assertRightEdgeAt(img, edge, y, label) {
  near(img.alpha(edge, y), EDGE[0], `${label} outside`);
  near(img.alpha(edge - 1, y), 255 - EDGE[0], `${label} inside`);
  near(img.alpha(edge + 6, y), EDGE[2], `${label} reach`);
}

test("offsets move the soft edge in local or artboard space under scale and rotation", () => {
  const local = render([shape([fill(BLACK, feather(12, { offset_x: 10, local_offset: true }))], rect(60, 20, 40, 80))]);
  assertEdgeAt(local, 70, 60, 7, "local offset");
  assert.equal(local.alpha(50, 60), 0, "nothing stays at the unshifted place");

  const scaled = render([
    shape([fill(BLACK, feather(12, { offset_x: 10 }))], rect(30, 10, 20, 40), { a: 2, d: 2 }),
  ]);
  assertEdgeAt(scaled, 70, 60, 14, "shape scale");

  // The viewport scales the artboard: its offset and strength follow.
  const viewport = render(
    [shape([fill(BLACK, feather(12, { offset_x: 5 }))], rect(30, 10, 20, 40))],
    120, { width: 60, height: 60 },
  );
  assertEdgeAt(viewport, 70, 60, 14, "viewport scale");
  // A centred artboard moves by its letterboxing only, and still clips the halo.
  const moved = render(
    [shape([fill(BLACK, feather(12, { offset_x: 10 }))], rect(20, 10, 20, 40))],
    120, { width: 60, height: 120 },
  );
  assertRightEdgeAt(moved, 80, 30, "viewport origin");
  assert.equal(moved.alpha(40, 30), 0, "nothing stays where the fill was");
  assert.equal(moved.alpha(90, 30), 0, "nothing past the artboard");

  // A quarter turn maps the local top edge onto the right side of the canvas.
  const turned = { a: 0, b: 1, c: -1, d: 0 };
  const rotated = render([
    shape([fill(BLACK, feather(12, { offset_x: 10 }))], rect(20, -60, 60, 40), turned),
  ]);
  assertRightEdgeAt(rotated, 70, 40, "artboard offset ignores rotation");

  const localRotated = render([
    shape([fill(BLACK, feather(12, { offset_y: 10, local_offset: true }))], rect(20, -60, 60, 40), turned),
  ]);
  assertRightEdgeAt(localRotated, 50, 40, "a local offset turns with the shape");
});

test("zero and invalid strengths keep a hard edge and a stroke softens on both sides", () => {
  for (const strength of [0, -12, NaN, Infinity]) {
    const img = render([shape([fill(BLACK, feather(strength, { offset_x: 10, local_offset: true }))], rect(60, 20, 40, 80))]);
    assert.equal(img.alpha(70, 60), 255, `strength ${strength} inside`);
    assert.equal(img.alpha(69, 60), 0, `strength ${strength} outside`);
  }
  // Without a blur the inner band is only what the offset fill no longer covers.
  const inner = render([shape([fill(BLACK, feather(0, { offset_x: 10, inner: true }))], rect(20, 20, 80, 80))]);
  assert.equal(inner.alpha(19, 60), 0);
  assert.equal(inner.alpha(25, 60), 255);
  assert.equal(inner.alpha(60, 60), 0);

  const stroke = render([
    shape(
      [fill(BLACK, feather(12, { local_offset: true }), { width: 10 })],
      [{ segments: [[20, 60], [100, 60]], closed: false }],
    ),
  ]);
  near(stroke.alpha(60, 54), EDGE[0], "above the stroke");
  near(stroke.alpha(60, 65), EDGE[0], "below the stroke");
  // A short end is two corners away from its middle, so it softens less than a long edge.
  assert.ok(stroke.alpha(19, 60) > 60 && stroke.alpha(19, 60) < 90, `before the butt cap: ${stroke.alpha(19, 60)}`);
  assert.ok(stroke.alpha(20, 60) > 65 && stroke.alpha(20, 60) < 100, `inside the cap: ${stroke.alpha(20, 60)}`);
  // Ten pixels across is narrow for sigma 6, so the stroke no longer peaks opaque.
  assert.ok(stroke.alpha(60, 60) > 140, `the stroke peaks high: ${stroke.alpha(60, 60)}`);
  assert.equal(stroke.alpha(60, 85), 0);
});

test("a feather follows the paint's own contour, holes and masks", () => {
  // Trim and dash replace a paint's contour; the soft edge belongs to that contour.
  const trimmed = render([
    shape([fill(BLACK, feather(12, { local_offset: true }), { paths: rect(20, 20, 40, 80) })], rect(20, 20, 80, 80)),
  ]);
  near(trimmed.alpha(60, 60), EDGE[0], "edge of the replaced contour");
  assert.equal(trimmed.alpha(100, 60), 0, "the shape's own contour is not painted");

  // A ring with a hole, softened with sigma 3: each edge leaves a nine pixel band.
  const ring = render([
    shape(
      [fill(BLACK, feather(6, { inner: true }))],
      [
        ...rect(10, 10, 100, 100),
        { segments: [[45, 45], [45, 75], [75, 75], [75, 45]], closed: true },
      ],
    ),
  ]);
  assert.ok(ring.alpha(44, 60) > 100 && ring.alpha(44, 60) < 125, `an inner feather reaches a hole: ${ring.alpha(44, 60)}`);
  assert.equal(ring.alpha(45, 60), 0, "the hole stays empty");
  assert.equal(ring.alpha(27, 60), 0, "the ring is clear between both bands");
  assert.ok(ring.alpha(10, 60) > 100 && ring.alpha(10, 60) < 125, `its outer edge bleeds too: ${ring.alpha(10, 60)}`);
  assert.equal(ring.alpha(9, 60), 0);

  const masked = render([
    shape([fill(BLACK, feather(12, { local_offset: true }))], rect(20, 20, 80, 80), IDENTITY, {
      masks: [{ paths: rect(0, 0, 50, 120), evenodd: false }],
    }),
  ]);
  assert.equal(masked.alpha(49, 60), 255, "a mask cuts after the blur");
  assert.equal(masked.alpha(50, 60), 0);
});

test("gradients and opacity pass through a feather and later paints stay sharp", () => {
  const draws = [
    shape(
      [fill(BLACK, feather(12, { local_offset: true }), {
        opacity: 0.5,
        axis: [20, 60, 100, 60],
        stops: [{ offset: 0, argb: 0xffff0000 }, { offset: 1, argb: 0xff0000ff }],
      })],
      rect(20, 20, 80, 80),
    ),
    shape([fill(BLACK)], rect(80, 80, 20, 20)),
  ];
  const img = render(draws);
  const [r, g, b, a] = img.pixel(60, 40);
  near(a, 128, "paint opacity");
  assert.ok(r > 110 && r < 140 && b > 110 && b < 140 && g === 0, `gradient colour survives: ${[r, g, b, a]}`);
  const [r0, , b0] = img.pixel(30, 40);
  assert.ok(r0 > 210 && r0 < 235 && b0 > 20 && b0 < 45, `the gradient keeps its stops: ${[r0, b0]}`);
  // The later paint is sharp: opaque up to its edge, then only the earlier halo.
  assert.deepEqual(img.pixel(99, 90), [0, 0, 0, 255], "the next paint keeps a hard edge");
  assert.ok(img.alpha(100, 90) > 30 && img.alpha(100, 90) < 90, `then only the halo remains: ${img.alpha(100, 90)}`);
  assert.equal(img.ctx.filter, "none");
  assert.equal(img.ctx.globalAlpha, 1);
  assert.equal(img.ctx.globalCompositeOperation, "source-over");
  assert.ok(img.ctx.getTransform().isIdentity);
  // Reading a frame again leaves the same pixels.
  const again = render(draws);
  assert.deepEqual(again.pixel(57, 60), img.pixel(57, 60));
  assert.deepEqual(again.pixel(96, 96), img.pixel(96, 96));
});

test("extreme strengths, invalid offsets and unreachable paints stay bounded", () => {
  const huge = render([shape([fill(BLACK, feather(1e9))], rect(60, 20, 40, 80))]);
  assert.ok(huge.alpha(80, 60) <= 8, `a huge strength fades out: ${huge.alpha(80, 60)}`);
  const invalid = render([
    shape([fill(BLACK, feather(12, { offset_x: NaN, offset_y: Infinity, local_offset: true }))], rect(60, 20, 40, 80)),
  ]);
  near(invalid.alpha(59, 60), EDGE[0], "an invalid offset is none");
  assert.equal(render([shape([fill(BLACK, feather(12, { local_offset: true }))], rect(400, 400, 40, 80))]).alpha(60, 60), 0);
  const flat = render([
    shape([fill(BLACK, feather(12, { offset_x: 30 }))], rect(20, 20, 60, 60), { d: 0, y: 60 }),
  ]);
  assert.equal(flat.alpha(60, 60), 0, "a flat shape has no area to soften");
});

test("a world offset follows the child artboard while the hit area stays on the shape", () => {
  const root = new Board("Root", 240, 200);
  const child = new Board("Icon", 100, 80, { 196: false });
  root.add(92, { 5: 0, 13: 160, 14: 10, 15: Math.PI / 2, 16: 2, 17: 2, 197: 1 });
  const tile = child.add(3, { 5: 0, 13: 30, 14: 20, 16: 0.5 });
  child.add(7, { 5: tile, 20: 20, 21: 10 });
  const paint = child.add(20, { 5: tile });
  child.add(18, { 5: paint, 37: BLACK });
  child.add(533, { 5: paint, 749: 0, 750: 20 });
  const m = new Movie(packBoards([root, child]));
  try {
    m.select(0);
    const frame = m.picture();
    const [draw] = frame.draws;
    const fx = draw.paints[0].feather;
    assert.ok(fx);
    assert.ok(Math.abs(fx.offset_x) < 0.001 && Math.abs(fx.offset_y - 40) < 0.001);
    const ctx = createCanvas(240, 200).getContext("2d");
    drawFrame(ctx, m.board, frame);
    assert.equal(ctx.getImageData(120, 110, 1, 1).data[3], 255);
    assert.equal(ctx.getImageData(120, 70, 1, 1).data[3], 0);
    // A nested draw has ID -1. Give just this copy a host target.
    const target = { ...frame, draws: [{ ...draw, id: 7 }] };
    assert.equal(hit(ctx, target, new Set([7]), 120, 70), 7);
    assert.equal(hit(ctx, target, new Set([7]), 120, 110), -1);
  } finally {
    m.dispose();
  }
});

test("an animated feather switches sides on time and cannot change another player", () => {
  const b = new Board("Animated", 120, 120);
  const tile = b.add(3, { 5: 0, 13: 60, 14: 60 });
  b.add(7, { 5: tile, 20: 60, 21: 60 });
  const paint = b.add(20, { 5: tile });
  b.add(18, { 5: paint, 37: BLACK });
  const id = b.add(533, { 5: paint, 748: 1, 752: false });
  b.clip("Step", 60, [
    [id, 749, [[0, 6], [30, 18]]], [id, 750, [[0, 0], [30, 4]]],
    [id, 752, [[0, false], [30, true]]],
  ], 0);
  const m = new Movie(b.bytes()), peer = new Movie(b.bytes());
  try {
    m.select(0, 0);
    peer.select(0, 0);
    const soft = frame => frame.draws[0].paints[0].feather;
    const original = m.picture();
    assert.deepEqual(soft(original), feather(6, { local_offset: true }));
    assert.deepEqual(soft(m.picture(0.25)), feather(12, { offset_x: 2, local_offset: true }));
    const inside = m.picture(0.25);
    assert.deepEqual(soft(inside), feather(18, { offset_x: 4, inner: true, local_offset: true }));
    assert.deepEqual(m.picture(), inside);
    assert.deepEqual(peer.picture(), original);
    assert.deepEqual(soft(m.picture(0, true)), soft(original));
  } finally {
    m.dispose();
    peer.dispose();
  }
});

test("a canvas without filter support draws the base paint", () => {
  const ctx = createCanvas(120, 120).getContext("2d");
  Object.defineProperty(ctx, "filter", { value: undefined });
  const draws = [shape([fill(BLACK, feather(12, { inner: true }))], rect(20, 20, 80, 80))];
  drawFrame(ctx, { width: 120, height: 120 }, { draws });
  assert.equal(ctx.getImageData(60, 60, 1, 1).data[3], 255);
  assert.equal(ctx.getImageData(19, 60, 1, 1).data[3], 0);
});

function textAlpha(kind, inner, shift = 0) {
  const b = new Board("Text", 360, 110);
  const text = b.add(134, { 5: 0, 13: 40, 14: 15 });
  const style = b.add(137, { 5: text, 274: 40 });
  let owner = style;
  if (kind === "background") owner = b.add(1069, { 5: style });
  if (kind === "underline") owner = b.add(207, { 5: style, 1149: 0, 1150: 6 });
  const paint = b.add(20, { 5: owner });
  b.add(18, { 5: paint, 37: BLACK });
  if (inner !== undefined) b.add(533, { 5: paint, 749: 12, 752: inner });
  if (shift) {
    const group = b.add(159, { 5: text, 335: 4, 322: shift });
    b.add(158, { 5: group });
  }
  b.add(135, { 5: text, 272: style, 268: "Hello world" });
  const m = new Movie(b.bytes());
  try {
    m.select(0);
    const ctx = createCanvas(360, 110).getContext("2d");
    drawFrame(ctx, m.board, m.picture());
    const data = ctx.getImageData(0, 0, 360, 110).data;
    return data.filter((_, i) => i % 4 === 3);
  } finally {
    m.dispose();
  }
}

test("outer glyph feathers spread across the run while inner ones stay within its ink", () => {
  const plain = textAlpha("glyph");
  const outer = textAlpha("glyph", false);
  const inner = textAlpha("glyph", true);
  let halo = 0, original = 0, remaining = 0;
  for (let i = 0; i < plain.length; i++) {
    if (!plain[i] && outer[i] > 20) halo++;
    assert.ok(inner[i] <= plain[i] + 2);
    original += plain[i];
    remaining += inner[i];
  }
  assert.ok(halo > 300 && original > 20000);
  const first = plain.findIndex(a => a > 0), last = plain.findLastIndex(a => a > 0);
  assert.ok(outer.findIndex(a => a > 8) >= first - 19 * 360);
  assert.ok(outer.findLastIndex(a => a > 8) <= last + 19 * 360);
  assert.ok(remaining > 0.2 * original && remaining < 0.9 * original);
});

test("a background and an underline feather along their own contours", () => {
  for (const kind of ["background", "underline"]) {
    const solid = textAlpha(kind);
    const outer = textAlpha(kind, false);
    const inner = textAlpha(kind, true);
    const first = solid.findIndex(a => a === 255);
    const last = solid.findLastIndex(a => a === 255);
    assert.ok(first > 0 && last > first, kind);
    const midRow = Math.floor((Math.floor(first / 360) + Math.floor(last / 360)) / 2);
    const left = midRow * 360 + first % 360;
    assert.equal(solid[left - 2], 0);
    assert.equal(solid[left], 255);
    assert.ok(outer[left - 2] > 20 && outer[left - 2] < 140);
    assert.equal(inner[left - 2], 0);
    assert.ok(inner[left] > (kind === "underline" ? 170 : 90));
    if (kind === "background") assert.equal(inner[left + 35], 0);
  }
});

test("a glyph translated beyond the original line still gets its soft edge", () => {
  const shifted = textAlpha("glyph", false, 180);
  const original = textAlpha("glyph", false);
  const sharp = textAlpha("glyph", undefined, 180);
  let halo = 0;
  for (let y = 0; y < 110; y++) {
    for (let x = 0; x < 180; x++) {
      const i = y * 360 + x;
      if (shifted[i + 180] > 20 && sharp[i + 180] === 0) halo++;
      assert.equal(shifted[i], 0);
      assert.ok(Math.abs(shifted[i + 180] - original[i]) <= 1);
    }
  }
  assert.ok(halo > 100);
});

test("large glyphs share bounded layers, including the inner mask", () => {
  const b = new Board("Wide", 4096, 160);
  for (const y of [8, 78]) {
    const id = b.add(134, { 5: 0, 13: 20, 14: y });
    const style = b.add(137, { 5: id, 274: 40 });
    const paint = b.add(20, { 5: style });
    b.add(18, { 5: paint, 37: BLACK });
    b.add(533, { 5: paint, 749: 10, 752: true });
    b.add(135, { 5: id, 272: style, 268: "W".repeat(160) });
  }
  const m = new Movie(b.bytes());
  const layers = [], previous = globalThis.OffscreenCanvas;
  globalThis.OffscreenCanvas = function (width, height) {
    assert.ok(width <= 2048 && height <= 2048);
    const layer = createCanvas(width, height);
    layers.push(layer);
    return layer;
  };
  try {
    m.select(0);
    const ctx = createCanvas(4096, 160).getContext("2d");
    drawFrame(ctx, m.board, m.picture());
    assert.equal(layers.length, 2);
    assert.ok(layers.every(layer => layer.width <= 2048 && layer.height <= 2048));
    for (const y of [8, 78]) {
      const data = ctx.getImageData(2700, y, 800, 60).data;
      assert.ok(data.some((v, i) => i % 4 === 3 && v > 48));
    }
  } finally {
    if (previous === undefined) delete globalThis.OffscreenCanvas;
    else globalThis.OffscreenCanvas = previous;
    m.dispose();
  }
});
