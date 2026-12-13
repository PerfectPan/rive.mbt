import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../web/runtime.mjs";
import { drawFrame, hit } from "../web/canvas.mjs";
import { compare, official } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

const STRINGS = new Set([4, 55, 138]);
const COLORS = new Set([37, 38, 88]);
const UNSIGNED = new Set([
  5, 23, 32, 40, 41, 48, 49, 50, 51, 53, 56, 57, 59, 60, 61, 62, 67, 68, 69,
  92, 93, 94, 95, 117, 119, 120, 121, 122, 125, 129, 181, 196, 197, 198, 201,
  236, 376, 691, 693,
]);
const BOOL_PROPS = new Set([94, 201, 691, 693]);
const ID_PROPS = new Set([121]);

function pushVaruint(out, n) {
  if (!Number.isSafeInteger(n) || n < 0 || n > 0xffffffff) throw Error("Invalid uint: " + n);
  do {
    const v = n & 127;
    n >>>= 7;
    out.push(n ? v | 128 : v);
  } while (n);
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

class PaintBoard {
  records = [];
  constructor(name, width, height, props = {}) {
    this.add(1, { 4: name, 7: width, 8: height, ...props });
  }
  add(kind, props = {}) {
    this.records.push([kind, props]);
    return this.records.length - 1;
  }
  rect(parent, x, y, w, h, argb, stroke = 0, extra = {}) {
    const id = this.add(3, { 5: parent, 13: x, 14: y, ...extra });
    this.add(7, { 5: id, 20: w, 21: h });
    const paint = stroke
      ? this.add(24, { 5: id, 47: stroke, 48: 0, 49: 0 })
      : this.add(20, { 5: id });
    this.add(18, { 5: paint, 37: argb });
    return { id, paint };
  }
  clip(name, duration, tracks, loop = 0) {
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
          if (ID_PROPS.has(prop)) {
            this.add(50, { 67: frame, 122: value >>> 0 });
          } else if (BOOL_PROPS.has(prop)) {
            this.add(84, { 67: frame, 181: value ? 1 : 0 });
          } else {
            this.add(30, { 67: frame, 68: mode, 70: value });
          }
        }
      }
    }
  }
  bytes() {
    return encodeRiv([[23, {}], ...this.records]);
  }
}

function packAll(boards) {
  const records = [[23, {}]];
  for (const b of boards) records.push(...b.records);
  return encodeRiv(records);
}

test("animated DrawRules/DrawTarget reorders shapes and updates hit testing accurately", async () => {
  await official();
  const b = new PaintBoard("DrawOrder", 160, 120);
  // Default reverse draw order: green(bottom) -> blue(middle) -> red(top)
  const red = b.rect(0, 70, 60, 60, 60, 0xffe53935);
  const blue = b.rect(0, 85, 60, 60, 60, 0xff1e88e5);
  const greenGroup = b.add(2, { 5: 0 });
  const green = b.rect(greenGroup, 95, 60, 60, 60, 0xff43a047);

  // DrawRules on greenGroup: t1 places green BEFORE red (above red!), t2 places green AFTER blue (behind blue)
  const rules = b.add(49, { 5: greenGroup, 121: 0xffffffff });
  const tBeforeRed = b.add(48, { 5: rules, 119: red.id, 120: 0 }); // before red -> drawn on top of red!
  const tAfterBlue = b.add(48, { 5: rules, 119: blue.id, 120: 1 }); // after blue -> drawn behind blue
  b.clip("Shuffle", 60, [
    [rules, 121, [
      [0, 0xffffffff],    // normal: green behind blue behind red
      [20, tBeforeRed],   // green moves on top of red
      [40, tAfterBlue],   // green moves behind blue (still behind red)
    ]],
  ], 0);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, { clip: 0, steps: [{}, { dt: 0.4 }, { dt: 0.4 }] }),
  );

  // Hit testing reflects the reordered z-order at overlap point (80, 60).
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, 0, -1);
  const ctx = createCanvas(160, 120).getContext("2d");
  const targets = new Set([red.id, blue.id, green.id]);
  assert.equal(hit(ctx, m.picture(0, true), targets, 80, 60), red.id);
  assert.equal(hit(ctx, m.picture(0.4, true), targets, 80, 60), green.id);
  assert.equal(hit(ctx, m.picture(0.8, true), targets, 80, 60), red.id);
  m.dispose();
});

test("group ClippingShape inherited across nodes, nested artboards, bones and reordered shapes matches official pixels and hit tests", async () => {
  await official();
  // Child artboard (index 1) has a large yellow square that gets clipped by parent group mask
  const child = new PaintBoard("Child", 80, 80);
  child.rect(0, 40, 40, 80, 80, 0xfffbc02d);

  // Root artboard (index 0)
  const root = new PaintBoard("GroupClip", 200, 140);
  // Bone drives a group clip source containing two shapes!
  const bone = root.add(41, { 5: 0, 89: 40, 90: 70, 91: 70, 15: 0 });
  const clipSourceGroup = root.add(2, { 5: bone });
  root.rect(clipSourceGroup, -10, 0, 50, 50, 0x00000000);
  root.rect(clipSourceGroup, 35, 0, 40, 40, 0x00000000);

  // Anchor shape outside the group
  const anchor = root.rect(0, 30, 30, 30, 30, 0xff263238);

  // Clipped group holds a Shape (which is ALSO reordered via DrawRules!) and a NestedArtboard
  const clippedGroup = root.add(2, { 5: 0 });
  const clipComp = root.add(42, { 5: clippedGroup, 92: clipSourceGroup, 93: 0, 94: 1 });
  const memberShape = root.rect(clippedGroup, 80, 70, 140, 100, 0xffe53935);
  root.add(92, { 5: clippedGroup, 13: 75, 14: 35, 197: 1 });
  // Reorder memberShape before anchor, outside clippedGroup's normal draw order — must keep group mask!
  const rules = root.add(49, { 5: memberShape.id, 121: 0xffffffff });
  const target = root.add(48, { 5: rules, 119: anchor.id, 120: 0 });
  root.clip("Anim", 60, [
    [rules, 121, [[0, target]]],
    [bone, 15, [[0, 0], [30, 0.5], [60, 0]]],
    [clipComp, 94, [[0, 1], [45, 0], [60, 1]]],
  ], 0);

  const bytes = packAll([root, child]);
  validPixels(
    await compare(bytes, { clip: 0, steps: [{}, { dt: 0.25 }, { dt: 0.25 }, { dt: 0.35 }] }),
  );

  // Verify no GroupClip warning and hit testing obeys the ancestor group clip mask.
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, 0, -1);
  const ctx = createCanvas(200, 140).getContext("2d");
  const p0 = m.picture(0, true);
  // (60, 70) is inside bone-positioned clipSourceGroup; (15, 70) is inside memberShape but outside clip mask.
  assert.equal(hit(ctx, p0, new Set([memberShape.id]), 60, 70), memberShape.id);
  assert.equal(hit(ctx, p0, new Set([memberShape.id]), 15, 70), -1);
  // At t=0.8s (frame 48), clip is hidden (isVisible=0) so (15, 70) is now hittable!
  assert.equal(hit(ctx, m.picture(0.8, true), new Set([memberShape.id]), 15, 70), memberShape.id);
  m.dispose();
});
