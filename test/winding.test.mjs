import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { hit } from "../packages/host/canvas.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

const STRINGS = new Set([4, 55, 138]);
const COLORS = new Set([37, 38, 88]);
const UNSIGNED = new Set([
  5, 23, 32, 40, 41, 48, 49, 50, 51, 53, 56, 57, 59, 60, 61, 62, 67, 68, 69,
  92, 93, 94, 95, 117, 125, 128, 129, 141, 149, 151, 152, 155, 156, 158, 160,
  164, 181, 196, 224, 225, 227, 228, 236, 770,
]);
const BOOL_PROPS = new Set([32, 94, 164, 770]);

function encodeRecords(records) {
  const data = [82, 73, 86, 69, 7, 0, 0, 0];
  function uint(n) {
    if (!Number.isSafeInteger(n) || n < 0 || n > 0xffffffff) {
      throw Error("Invalid integer " + n);
    }
    do {
      const v = n & 127;
      n >>>= 7;
      data.push(n ? v | 128 : v);
    } while (n);
  }
  const buf = Buffer.alloc(4);
  for (const [kind, values] of records) {
    uint(kind);
    for (const [k, value] of Object.entries(values)) {
      if (value === undefined) continue;
      const id = Number(k);
      uint(id);
      if (STRINGS.has(id)) {
        const s = new TextEncoder().encode(value);
        uint(s.length);
        data.push(...s);
      } else if (UNSIGNED.has(id)) {
        uint(typeof value === "boolean" ? (value ? 1 : 0) : value);
      } else if (COLORS.has(id)) {
        buf.writeUInt32LE(value >>> 0);
        data.push(...buf);
      } else {
        buf.writeFloatLE(value);
        data.push(...buf);
      }
    }
    uint(0);
  }
  return Uint8Array.from(data);
}

function addClipWithBools(board, name, duration, tracks, loop = 0) {
  board.add(31, { 55: name, 56: 60, 57: duration, 59: loop });
  for (const [id, prop, keys] of tracks) {
    board.add(25, { 51: id });
    board.add(26, { 53: prop });
    for (const [frame, value] of keys) {
      if (BOOL_PROPS.has(prop)) {
        board.add(84, { 67: frame, 181: value ? 1 : 0 });
      } else {
        board.add(30, { 67: frame, 68: 1, 70: value });
      }
    }
  }
}

function contourWindings(contours) {
  const out = [];
  for (const c of contours) {
    const pts = c.segments.map((s) => (s.length === 6 ? [s[4], s[5]] : [s[0], s[1]]));
    if (pts.length > 2) {
      let area = 0;
      for (let i = 0; i < pts.length; i++) {
        const a = pts[i];
        const b = pts[(i + 1) % pts.length];
        area += a[0] * b[1] - b[0] * a[1];
      }
      out.push(area > 0 ? 1 : -1);
    }
  }
  return out;
}

test("ClockwiseFill handles CW/CCW paths, animated isHole, curves, open paths and unreversed stroked TrimPath with matching canvas/MoonBit hits", async () => {
  const b = new Board("ClockwiseFillFeatures", 320, 220);

  // Shape 1 (left): outer CW rect + CCW solid + CW animated hole + cubic oval hole + trimmed stroke!
  const s1 = b.add(3, { 5: 0, 13: 90, 14: 110 });
  // Outer CW rect [-70..70, -80..80] -> world [20..160, 30..190]
  b.add(7, { 5: s1, 20: 140, 21: 160, 31: 10 });
  // CCW solid square [-55..-15, -60..-20] -> world [35..75, 50..90]
  const ccwSolid = b.add(16, { 5: s1, 32: 1, 128: 2 });
  for (const [x, y] of [[-55, -60], [-55, -20], [-15, -20], [-15, -60]]) {
    b.add(5, { 5: ccwSolid, 24: x, 25: y });
  }
  // CW square with animated isHole [10..55, -60..-15] -> world [100..145, 50..95]
  const animHole = b.add(16, { 5: s1, 32: 1, 770: 1 });
  for (const [x, y] of [[10, -60], [55, -60], [55, -15], [10, -15]]) {
    b.add(5, { 5: animHole, 24: x, 25: y });
  }
  // Cubic oval hole [-45..5, 10..60] -> world [45..95, 120..170]
  b.add(4, { 5: s1, 13: -20, 14: 35, 20: 50, 21: 50, 770: 1 });
  // Open CW triangle hole [15..55, 15..55] -> world [105..145, 125..165]
  const openHole = b.add(16, { 5: s1, 32: 0, 770: 1 });
  for (const [x, y] of [[15, 15], [55, 15], [55, 55]]) {
    b.add(5, { 5: openHole, 24: x, 25: y });
  }
  const f1 = b.add(20, { 5: s1, 40: 2 });
  b.add(18, { 5: f1, 37: 0xff2563eb });
  // Trimmed stroke on same shape: must stay forward (not reversed by clockwise fill)
  const st1 = b.add(24, { 5: s1, 47: 4, 48: 1, 49: 1 });
  b.add(18, { 5: st1, 37: 0xff0f172a });
  b.add(47, { 5: st1, 114: 0.0, 115: 0.45, 116: 0.0, 117: 2 });

  // Shape 2 (right): mirrored group (scaleX=-1) with clockwise fill + clockwise clip source!
  const mirrorGroup = b.group("MirrorGroup", 240, 110, 0, { 16: -1 });
  const clipSrc = b.add(3, { 5: mirrorGroup });
  b.add(7, { 5: clipSrc, 20: 110, 21: 120 });
  // Cubic curved hole (detached handles) inside mirrored source
  const curvedHole = b.add(16, { 5: clipSrc, 32: 1, 770: 1 });
  b.add(6, { 5: curvedHole, 24: 0, 25: -30, 84: Math.PI, 85: 18, 86: 0, 87: 18 });
  b.add(6, { 5: curvedHole, 24: 30, 25: 0, 84: -Math.PI / 2, 85: 18, 86: Math.PI / 2, 87: 18 });
  b.add(6, { 5: curvedHole, 24: 0, 25: 30, 84: 0, 85: 18, 86: Math.PI, 87: 18 });
  b.add(6, { 5: curvedHole, 24: -30, 25: 0, 84: Math.PI / 2, 85: 18, 86: -Math.PI / 2, 87: 18 });
  const clipSrcFill = b.add(20, { 5: clipSrc, 40: 2 });
  b.add(18, { 5: clipSrcFill, 37: 0x00000000 });

  const clipped = b.rect(0, 240, 110, 130, 140, 0, "10B981");
  b.add(42, { 5: clipped.id, 92: clipSrc, 93: 2, 94: 1 });

  // Timeline animates animHole.isHole (770): true at frame 0, false at frame 30
  addClipWithBools(b, "ToggleHole", 60, [
    [animHole, 770, [[0, 1], [30, 0]]],
  ]);

  // State machine with click listeners on s1 and clipped to verify MoonBit pointer hits match canvas hits!
  b.add(53, { 4: "SM" });
  b.add(59, { 4: "HitS1", 141: 0 });
  b.add(59, { 4: "HitClipped", 141: 0 });
  b.add(57, { 4: "Layer" });
  b.add(63, {});
  b.add(65, { 151: 1, 158: 0 });
  b.add(61, { 149: 0 });
  b.add(114, { 224: s1, 225: 6 });
  b.add(117, { 227: 0, 228: 1 });
  b.add(114, { 224: clipped.id, 225: 6 });
  b.add(117, { 227: 1, 228: 1 });

  const bytes = encodeRecords(b.records);
  validPixels(
    await compare(bytes, {
      machine: 0,
      steps: [{ dt: 0 }, { dt: 0.6 }],
    }),
  );

  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, -1, 0);
  const ctx = createCanvas(320, 220).getContext("2d");
  const targets = new Set([s1, clipped.id]);

  // At t=0: animHole is a hole, cubic oval is a hole, open triangle is a hole, mirrored curved hole is a hole.
  const p0 = m.picture(0);
  const drawS1 = p0.draws.find((d) => d.id === s1);
  assert.deepEqual(contourWindings(drawS1.paints[0].paths), [1, 1, -1, -1, -1]);
  const drawClipped = p0.draws.find((d) => d.id === clipped.id);
  assert.deepEqual(contourWindings(drawClipped.masks[0].paths), [1, -1]);

  // Canvas hit() checks at t=0:
  assert.equal(hit(ctx, p0, targets, 55, 70), s1); // inside CCW solid -> HIT
  assert.equal(hit(ctx, p0, targets, 122, 72), -1); // inside animHole -> MISS
  assert.equal(hit(ctx, p0, targets, 70, 145), -1); // inside cubic oval hole -> MISS
  assert.equal(hit(ctx, p0, targets, 138, 132), -1); // inside open triangle hole -> MISS
  assert.equal(hit(ctx, p0, targets, 240, 110), -1); // inside mirrored curved clip hole -> MISS
  assert.equal(hit(ctx, p0, targets, 200, 110), clipped.id); // inside mirrored clip solid -> HIT

  // MoonBit pointerDown/pointerUp hit consistency: clicking inside holes does NOT trigger click listeners!
  const click = (x, y) => {
    m.pointerDown(x, y);
    m.pointerUp(x, y);
  };
  click(122, 72);
  click(70, 145);
  click(138, 132);
  click(240, 110);
  assert.deepEqual(m.picture().inputs, [0, 0]);

  // Advance to t=0.6s: animHole.isHole flips to false -> (122, 72) is now SOLID & HIT in BOTH canvas and MoonBit!
  const p1 = m.picture(0.6);
  const drawS1After = p1.draws.find((d) => d.id === s1);
  assert.deepEqual(contourWindings(drawS1After.paints[0].paths), [1, 1, 1, -1, -1]);
  assert.equal(hit(ctx, p1, targets, 122, 72), s1);
  click(122, 72);
  click(200, 110);
  assert.deepEqual(m.picture().inputs, [1, 1]);
  m.dispose();
});

test("unknown fillRule > 2 emits honest FillRule warning without crashing", () => {
  const b = new Board("BadFillRule", 100, 100);
  const s = b.add(3, { 5: 0, 13: 50, 14: 50 });
  b.add(7, { 5: s, 20: 40, 21: 40 });
  const fill = b.add(20, { 5: s, 40: 3 });
  b.add(18, { 5: fill, 37: 0xffef4444 });
  const m = new Movie(encodeRecords(b.records));
  assert.ok(m.info.boards[0].warnings.includes("FillRule"));
  m.select();
  assert.equal(m.picture().draws.length, 1);
  m.dispose();
});
