import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame, hit } from "../packages/host/canvas.mjs";
import { compare } from "./reference.mjs";
import { official } from "./official-runtime.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

function image(name, id, w, h, color) {
  const ctx = createCanvas(w, h).getContext("2d");
  ctx.fillStyle = color;
  ctx.fillRect(0, 0, w, h);
  return [[105, { 203: name, 204: id, 207: h, 208: w }], [106, { 212: ctx.canvas.toBuffer("image/png") }]];
}
const small = image("Small", 122, 28, 36, "#ea552d");
const large = image("Large", 321, 76, 52, "#22a885");
const assets = [...small, [141, { 203: "Font", 204: 234 }], ...large];

// Two consumers of the same property. The left image can also have a
// reverse binding. The right image always reflects the current model.
function cards({ flags = 0, initial = 2, masked = false, wrongSource = false, literal = null } = {}) {
  const b = new Board("Cards", 340, 220, { 583: 0 });
  b.paint(0, "192435");
  const button = literal !== null ? b.rect(0, 60, 185, 42, 28, 0, "3333ff") : null;
  const right = b.add(100, { 4: "Right", 5: 0, 13: 264, 14: 95, 206: 0 });
  const left = b.add(100, { 4: "Left", 5: 0, 13: 114, 14: 105, 206: 0 });
  if (masked) {
    const mask = b.rect(0, 100, 95, 44, 62, 0, "00000000");
    b.add(42, { 5: left, 92: mask.id, 94: 1 });
  }
  b.add(668, { 5: left, 982: 1, 983: "Photo" });
  // Bind records attach to an image but occupy no component slot.
  b.records.splice(left + 2, 0, [447, { 586: 206, 587: flags, 588: [0, wrongSource ? 1 : 0] }]);
  b.records.splice(right + 2, 0, [447, { 586: 206, 588: [0, 0] }]);
  b.add(53, { 55: "Drive" });
  b.add(59, { 138: "Pressed" });
  b.add(57);
  b.add(63);
  b.add(62);
  b.add(64);
  b.add(654, { 224: left });
  b.add(658, { 965: 2 });
  b.add(117, { 227: 0 });
  if (button) {
    b.add(114, { 224: button.id, 225: 6 });
    b.add(588, { 823: literal });
    b.add(447, { 586: 823, 587: 1, 588: [0, 0] });
    b.add(487);
  }
  const bytes = packBoards([b], [
    ...assets, [435, { 557: "Cards" }], [585, { 557: "photo" }], [431, { 557: "count" }],
    [437, { 4: "Default", 566: 0 }], [587, { 554: 0, 824: initial }], [442, { 554: 1, 575: 2 }],
  ]);
  bytes[5] = 5;
  return { bytes, left };
}

function shown(frame) {
  return frame.draws.filter(d => d.image).map(d => d.image.asset);
}

test("a two-way image can display the model image while reporting its authored slot", async () => {
  for (const [flags, initial, edited] of [
    [0, [2, 2], [0, 0]], [2, [0, 0], [0, 0]], [4, [2, 2], [2, 0]],
    [10, [2, 0], [0, 0]], [14, [2, 0], [2, 0]],
  ]) {
    const { bytes } = cards({ flags, literal: 0 });
    const steps = [
      { inspect({ picture }) { assert.deepEqual(shown(picture), initial); } },
      {
        update(_vm, m, state) {
          state.pointerDown(60, 185, 0);
          state.pointerUp(60, 185, 0);
          m.pointerDown(60, 185);
          m.pointerUp(60, 185);
        },
        inspect({ picture }) { assert.deepEqual(shown(picture), edited); },
      },
    ];
    assertStrictPixels("direction " + flags, await compare(bytes, { machine: 0, bind: true, steps }));
  }
});

test("an image listener distinguishes slot zero, other assets and the empty ID", () => {
  // The left image displays 2 but has written 0 back to the model. Repeating
  // the file ID is inert. Applying the same ID via a listener refreshes it.
  for (const [literal, expected, slot] of [
    [0, [0, 0], 0], [1, [2, 0], 0], [90, [2, 0], 0], [0xffffffff, [], undefined],
  ]) {
    const m = new Movie(cards({ flags: 10, literal }).bytes);
    try {
      m.select(0, -1, 0);
      assert.deepEqual(shown(m.picture(0)), [2, 0]);
      assert.equal(m.vmGet("photo").image, 0);
      m.vmSetImage("photo", 0);
      assert.deepEqual(shown(m.picture(0.1)), [2, 0]);
      m.pointerDown(60, 185);
      m.pointerUp(60, 185);
      assert.deepEqual(shown(m.picture(0)), expected);
      assert.equal(m.vmGet("photo").image, slot);
    } finally {
      m.dispose();
    }
  }
});

test("a reverse-first image starts each model from its authored slot", () => {
  const m = new Movie(cards({ flags: 2 }).bytes);
  try {
    m.select(0, -1, 0);
    assert.deepEqual(shown(m.picture(0)), [0, 0]);
    assert.equal(m.vmGet("photo").image, 0);
    m.vmSetImage("photo", 2);
    assert.deepEqual(shown(m.picture(0)), [2, 2]);
    m.resetViewModel();
    assert.deepEqual(shown(m.picture(0)), [0, 0]);
    assert.equal(m.vmGet("photo").image, 0);
  } finally {
    m.dispose();
  }
});

test("replacing an image updates its visible pixels, semantic bounds and pointer area", async () => {
  const { bytes, left } = cards();
  await official();
  const m = new Movie(bytes);
  try {
    await m.ready();
    m.select(0, -1, 0);
    const ctx = createCanvas(340, 220).getContext("2d");
    for (const [index, width, rgba] of [
      [undefined, 76, [34, 168, 133, 255]], [0, 28, [25, 36, 53, 255]],
      [null, 0, [25, 36, 53, 255]], [2, 76, [34, 168, 133, 255]],
    ]) {
      if (index !== undefined) m.vmSetImage("photo", index);
      const picture = m.picture(0);
      assert.equal(m.semanticNodes()[0].width, width);
      drawFrame(ctx, m.board, picture);
      assert.deepEqual([...ctx.getImageData(88, 104, 1, 1).data], rgba);
      for (const [x, inside] of [[88, width === 76], [114, width !== 0]]) {
        assert.equal(hit(ctx, picture, new Set([left]), x, 104), inside ? left : -1);
        m.input(0, 0);
        m.pointerDown(x, 104);
        m.pointerUp(x, 104);
        assert.equal(Boolean(m.picture(0).inputs[0]), inside);
      }
    }
  } finally {
    m.dispose();
  }
});

test("a bound image keeps the host's clip on both drawing and hit testing", async () => {
  const { bytes, left } = cards({ masked: true });
  await official();
  const m = new Movie(bytes);
  try {
    await m.ready();
    m.select(0, -1, 0);
    const ctx = createCanvas(340, 220).getContext("2d");
    const picture = m.picture(0);
    drawFrame(ctx, m.board, picture);
    for (const [x, inside] of [[114, true], [151, false]]) {
      assert.equal(hit(ctx, picture, new Set([left]), x, 105), inside ? left : -1);
      assert.equal(ctx.getImageData(x, 105, 1, 1).data[1], inside ? 168 : 36);
      m.input(0, 0);
      m.pointerDown(x, 105);
      m.pointerUp(x, 105);
      assert.equal(Boolean(m.picture(0).inputs[0]), inside);
    }
  } finally {
    m.dispose();
  }
});

test("an invalid image slot never aliases a font, a number, or slot zero", () => {
  for (const initial of [1, 50, 0xffffffff]) {
    const m = new Movie(cards({ initial }).bytes);
    try {
      m.select(0, -1, 0);
      assert.deepEqual(shown(m.picture(0)), []);
      assert.equal("image" in m.vmGet("photo"), false);
      m.vmSetImage("photo", 0);
      for (const bad of [1, -1, 99, 0x100000000, NaN, Infinity, undefined, "0", false]) {
        assert.throws(() => m.vmSetImage("photo", bad));
      }
      assert.throws(() => m.vmSetImage("count", 0));
      assert.throws(() => m.vmSetNumber("photo", 2));
      assert.equal(m.vmGet("photo").image, 0);
      assert.deepEqual(shown(m.picture(0)), [0, 0]);
    } finally {
      m.dispose();
    }
  }
  for (const [flags, count] of [[0, 2], [2, 0], [10, 2]]) {
    const m = new Movie(cards({ wrongSource: true, flags }).bytes);
    try {
      m.select(0, -1, 0);
      assert.deepEqual(shown(m.picture(0)), [0, 2]);
      assert.equal(m.vmGet("count").number, count);
    } finally {
      m.dispose();
    }
  }
});
