import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawBones, drawFrame, hit } from "../packages/host/canvas.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

function assertNear(actual, expected, tol = 1e-4) {
  assert.ok(Math.abs(actual - expected) <= tol, `expected ${expected} +/- ${tol}, got ${actual}`);
}

test("picture.bones is empty on boneless artboards and drawBones leaves canvas pixels unchanged", () => {
  const b = new Board("NoBones", 160, 120);
  b.rect(0, 80, 60, 100, 60, 8, "2563EB");
  const m = new Movie(b.bytes());
  m.select();
  const pic = m.picture();
  assert.deepEqual(pic.bones, []);

  const c1 = createCanvas(160, 120), c2 = createCanvas(160, 120);
  drawFrame(c1.getContext("2d"), m.board, pic);
  drawFrame(c2.getContext("2d"), m.board, pic);
  drawBones(c2.getContext("2d"), m.board, pic.bones);
  assert.deepEqual(
    c1.getContext("2d").getImageData(0, 0, 160, 120).data,
    c2.getContext("2d").getImageData(0, 0, 160, 120).data,
  );
});

test("picture.bones reflects animation, IK solve, artboard origin and keeps formal render and hit tests unaffected", async () => {
  const b = new Board("IKBones", 240, 200);
  // Artboard origin at (0.5, 0.5) => content (0, 0) lands at canvas (120, 100).
  b.records[1][1][11] = 0.5;
  b.records[1][1][12] = 0.5;
  // Dark water background + red/white band to verify overlay contrast on both.
  b.rect(0, 0, 0, 240, 200, 0, "0B1D33");
  const box = b.rect(0, 0, 0, 140, 60, 8, "FFFFFF");
  b.rect(0, 20, 0, 60, 40, 6, "E11D48");

  const root = b.add(41, { 5: 0, 90: -40, 91: 0, 89: 30, 15: 0 });
  const child = b.add(40, { 5: root, 89: 40, 15: 0 });
  const target = b.group("Target", 10, 0); // +50 from root (-40, 0) => exact 30-40-50 triangle!
  b.add(81, { 5: child, 172: 1.0, 173: target, 175: 1 });
  b.clip("MoveTarget", 60, [
    [target, 13, [[0, 10], [60, 60]]],
    [target, 14, [[0, 0], [60, -30]]],
  ], 0);

  const bytes = b.bytes();
  // Formal rendering (without debug overlay) still matches official pixels.
  validPixels(await compare(bytes, { clip: 0, steps: [{}, { dt: 0.5 }, { dt: 0.5 }] }));

  const m = new Movie(bytes);
  m.select(0, 0);
  const p0 = m.picture();
  assert.equal(p0.bones.length, 2);
  // Root starts at (-40 + 120, 0 + 100) = (80, 100), elbow at (80 + 18, 100 + 24) = (98, 124).
  assertNear(p0.bones[0].x, 80);
  assertNear(p0.bones[0].y, 100);
  assertNear(p0.bones[0].tip_x, 98);
  assertNear(p0.bones[0].tip_y, 124);
  // Child runs from elbow (98, 124) to IK target (10 + 120, 0 + 100) = (130, 100).
  assertNear(p0.bones[1].x, 98);
  assertNear(p0.bones[1].y, 124);
  assertNear(p0.bones[1].tip_x, 130);
  assertNear(p0.bones[1].tip_y, 100);

  // Advancing animation moves target and updates IK-solved bone endpoints.
  const p1 = m.picture(1.0, true);
  assert.ok(Math.hypot(p1.bones[1].tip_x - p0.bones[1].tip_x, p1.bones[1].tip_y - p0.bones[1].tip_y) > 20);

  // Separate debug layer changes pixels at bone locations when enabled, and restores exact pixels when off.
  const canvas = createCanvas(240, 200);
  const ctx = canvas.getContext("2d");
  drawFrame(ctx, m.board, p0);
  const offPixels = Uint8ClampedArray.from(ctx.getImageData(0, 0, 240, 200).data);

  // Hit test uses picture.draws only and works identically regardless of picture.bones.
  const targets = new Set([box.id]);
  assert.equal(hit(ctx, p0, targets, 120, 100), box.id);
  assert.equal(hit(ctx, p0, targets, 10, 10), -1);

  drawBones(ctx, m.board, p0.bones);
  const onPixels = Uint8ClampedArray.from(ctx.getImageData(0, 0, 240, 200).data);
  let changed = 0;
  for (let i = 0; i < offPixels.length; i += 4) {
    if (
      offPixels[i] !== onPixels[i] ||
      offPixels[i + 1] !== onPixels[i + 1] ||
      offPixels[i + 2] !== onPixels[i + 2]
    ) {
      changed++;
    }
  }
  assert.ok(changed > 100, `expected visible bone overlay pixels, got ${changed}`);

  // Turning overlay off (redrawing formal pass only) restores pixel-for-pixel equality.
  drawFrame(ctx, m.board, p0);
  const offAgain = ctx.getImageData(0, 0, 240, 200).data;
  assert.deepEqual(offAgain, offPixels);
});

test("independent nested artboard instances emit separate transformed and animated bone endpoints", () => {
  // Child artboard (index 1): 2-bone skeleton with an animated rotation clip.
  const child = new Board("Fish", 120, 80);
  const r = child.add(41, { 5: 0, 90: 0, 91: 0, 89: 40, 15: 0 });
  const tail = child.add(40, { 5: r, 89: 30, 15: 0 });
  child.rect(r, 20, 0, 40, 12, 4, "EF4444");
  child.rect(tail, 15, 0, 30, 10, 4, "FFFFFF");
  child.clip("Swim", 60, [[tail, 15, [[0, 0], [30, Math.PI / 2], [60, 0]]]], 1);

  // Root artboard (index 0): two NestedArtboard instances of Fish with different transforms & speeds.
  const root = new Board("Pond", 320, 200);
  root.rect(0, 160, 100, 320, 200, 0, "0F2942");
  // Instance A at (60, 60), scale (1, 1), rotation 0, playing Swim at speed 1.
  const instA = root.add(92, { 5: 0, 13: 60, 14: 60, 197: 1 });
  root.add(96, { 5: instA, 198: 0, 199: 1, 201: 1 });
  // Instance B at (260, 140), mirrored scaleX = -1.5, scaleY = 1.5, rotated +pi/2, paused at frame 0.
  const instB = root.add(92, {
    5: 0,
    13: 260,
    14: 140,
    15: Math.PI / 2,
    16: -1.5,
    17: 1.5,
    197: 1,
  });
  root.add(96, { 5: instB, 198: 0, 199: 1, 201: 0 });

  const bytes = packBoards([root, child]);
  const m = new Movie(bytes);
  m.select(0);
  const p0 = m.picture();
  // Root has 0 direct bones, each nested instance contributes 2 bones => 4 bones total.
  assert.equal(p0.bones.length, 4);

  // Advance 0.5s: Instance A's tail bends +pi/2 while Instance B stays paused at angle 0.
  const pHalf = m.picture(0.5);
  assert.equal(pHalf.bones.length, 4);

  // Display order walks high-to-low component IDs, so Instance B (higher ID) is emitted before Instance A.
  const [bRoot, bTail, aRoot, aTail] = pHalf.bones;

  // Instance B: origin (260, 140), rot +pi/2, scaleX = -1.5 => local +X maps to world (0, -1.5).
  assertNear(bRoot.x, 260);
  assertNear(bRoot.y, 140);
  assertNear(bRoot.tip_x, 260);
  assertNear(bRoot.tip_y, 140 - 40 * 1.5);
  assertNear(bTail.x, 260);
  assertNear(bTail.y, 80);
  assertNear(bTail.tip_x, 260);
  assertNear(bTail.tip_y, 80 - 30 * 1.5);

  // Instance A: origin (60, 60), root (60,60)->(100,60), tail rotated +pi/2 => (100,60)->(100,90).
  assertNear(aRoot.x, 60);
  assertNear(aRoot.y, 60);
  assertNear(aRoot.tip_x, 100);
  assertNear(aRoot.tip_y, 60);
  assertNear(aTail.x, 100);
  assertNear(aTail.y, 60);
  assertNear(aTail.tip_x, 100);
  assertNear(aTail.tip_y, 90);
});
