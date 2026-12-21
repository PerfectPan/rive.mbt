import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { mat, mul, pack, skinProps, tendonProps, validPixels } from "./rig-helpers.mjs";

test("single-bone IK (parentBoneCount=0) matches official pixels on root and non-root bones with animated strength", async () => {
  const b = new Board("SingleBoneIK", 320, 220);
  const rig = b.group("Rig", 50, 110, 0, { 15: 0.2, 16: 1.1, 17: 0.9 });
  const root = b.add(41, { 5: rig, 90: 10, 91: -15, 89: 75, 15: -0.3 });
  const child = b.add(40, { 5: root, 89: 65, 15: 0.8 });
  const target = b.group("Target", 240, 60);
  const ik = b.add(81, { 5: child, 172: 1.0, 173: target, 175: 0 });
  b.rect(root, 37.5, 0, 75, 14, 4, "3B82F6");
  b.rect(child, 32.5, 0, 65, 12, 4, "10B981");
  b.oval(target, 0, 0, 12, 12, "EF4444");

  b.clip("Aim", 60, [
    [root, 15, [[0, -0.3], [30, 0.45], [60, -0.3]]],
    [target, 13, [[0, 240], [20, 150], [40, 80], [60, 240]]],
    [target, 14, [[0, 60], [20, 180], [40, 40], [60, 60]]],
    [ik, 172, [[0, 1.0], [30, 0.35], [45, 0.0], [60, 1.0]]],
  ]);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.14 }, { dt: 0.21 }, { dt: 0.25 }, { dt: 0.28 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);

  // Repeated picture() observations at partial strength never accumulate rotation.
  m.select(0, 0);
  const p1 = m.picture(0.5, true);
  const p2 = m.picture();
  const p3 = m.picture();
  assert.deepEqual(p2.draws, p1.draws);
  assert.deepEqual(p3.draws, p1.draws);
});

test("two-bone IK with invertDirection, unreachable clamping, non-root chain and skinned mesh matches official pixels", async () => {
  for (const invert of [0, 1]) {
    const b = new Board("TwoBoneIK", 320, 240);
    const parentGroup = b.group("Parent", 25, 20, 0, { 15: 0.15 });
    const mGroup = mat(25, 20, 0.15);
    // RootBone -> upper Bone -> lower Bone; 2-bone IK constrains [upper, lower] (non-root chain!).
    const root = b.add(41, { 5: parentGroup, 90: 30, 91: 100, 89: 35, 15: -0.1 });
    const mRoot = mul(mGroup, mat(30, 100, -0.1));
    const upper = b.add(40, { 5: root, 89: 80, 15: 0.2 });
    const mUpper = mul(mRoot, mat(35, 0, 0.2));
    const lower = b.add(40, { 5: upper, 89: 70, 15: -0.3 });
    const mLower = mul(mUpper, mat(80, 0, -0.3));

    const target = b.group("Target", 200, 110);
    const ik = b.add(81, { 5: lower, 172: 1.0, 173: target, 174: invert, 175: 1 });

    // Skinned PointsPath bound to upper and lower bones (must deform AFTER IK).
    const shape = b.add(3, { 5: 0, 13: 15, 14: -10 });
    const path = b.add(16, { 5: shape, 32: 1 });
    const skin = b.add(43, skinProps(path, mUpper));
    b.add(44, tendonProps(skin, upper, mUpper)); // slot 1
    b.add(44, tendonProps(skin, lower, mLower)); // slot 2
    for (const [x, y, w, idx] of [
      [0, -14, pack(255), pack(1)],
      [80, -12, pack(128, 127), pack(1, 2)],
      [150, -8, pack(255), pack(2)],
      [150, 8, pack(255), pack(2)],
      [80, 12, pack(128, 127), pack(1, 2)],
      [0, 14, pack(255), pack(1)],
    ]) {
      const vid = b.add(5, { 5: path, 24: x, 25: y });
      b.add(45, { 5: vid, 102: w, 103: idx });
    }
    b.paint(shape, "6366F1");

    // Cross-chain dependency: a second 1-bone IK targeting a child of lower bone.
    const anchor = b.group("Anchor", 70, 0, lower);
    const pointer = b.add(41, { 5: 0, 90: 270, 91: 200, 89: 45 });
    b.add(81, { 5: pointer, 172: 1.0, 173: anchor, 175: 0 });
    b.rect(pointer, 22.5, 0, 45, 10, 3, "F59E0B");

    b.clip("Reach", 60, [
      // Sweep through reachable, far unreachable (>150), near unreachable (<10) and back.
      [target, 13, [[0, 200], [15, 310], [30, 92], [45, 160], [60, 200]]],
      [target, 14, [[0, 110], [15, 70], [30, 122], [45, 195], [60, 110]]],
      [ik, 172, [[0, 1.0], [20, 1.0], [35, 0.5], [60, 1.0]]],
      [root, 15, [[0, -0.1], [30, 0.25], [60, -0.1]]],
    ]);

    const bytes = b.bytes();
    validPixels(
      await compare(bytes, {
        clip: 0,
        steps: [{}, { dt: 0.12 }, { dt: 0.18 }, { dt: 0.25 }, { dt: 0.28 }],
      }),
    );
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
  }
});

test("zero-length 3-bone IK stays finite without warnings and invalid IK setups still warn", () => {
  const b = new Board("ZeroLengthLongIK", 160, 160);
  const b0 = b.add(41, { 5: 0, 90: 20, 91: 80, 89: 0 });
  const b1 = b.add(40, { 5: b0, 89: 0 });
  const b2 = b.add(40, { 5: b1, 89: 30 });
  const t = b.group("Target", 20, 80);
  b.add(81, { 5: b2, 173: t, 175: 2 });
  b.rect(b2, 15, 0, 30, 10, 0, "14B8A6");

  const m = new Movie(b.bytes());
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select();
  const pic = m.picture();
  assert.equal(pic.draws.length, 1);
  for (const seg of pic.draws[0].paths[0].segments) {
    for (const v of seg) assert.ok(Number.isFinite(v));
  }

  // Cyclic target parented under the constrained bone still warns and skips cleanly.
  const bad = new Board("CyclicIK", 160, 160);
  const root = bad.add(41, { 5: 0, 90: 20, 91: 80, 89: 40 });
  const childTarget = bad.group("ChildTarget", 30, 0, root);
  bad.add(81, { 5: root, 173: childTarget, 175: 0 });
  bad.rect(root, 20, 0, 40, 10, 0, "14B8A6");
  const mBad = new Movie(bad.bytes());
  assert.ok(mBad.info.boards[0].warnings.includes("IKConstraint"));
  mBad.select();
  assert.equal(mBad.picture().draws.length, 1);
});
