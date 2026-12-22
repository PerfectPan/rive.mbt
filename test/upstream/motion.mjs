import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { encode } from "../riv-writer.mjs";
import { validPixels } from "../rig-helpers.mjs";
import { findByName, near, numProp, parseArtboard0, patchProps, authoredWorld } from "./components.mjs";

function decomposeMat(t) {
  const rotation = Math.atan2(t.b, t.a);
  const denom = t.a * t.a + t.b * t.b;
  const scaleX = Math.sqrt(denom);
  const scaleY = scaleX === 0 ? 0 : (t.a * t.d - t.c * t.b) / scaleX;
  return { x: t.x, y: t.y, rotation, scaleX, scaleY };
}

// Adds a filled marker shape under each parent so an invisible node's
// transform can be read from the drawn picture. Each marker takes four ids:
// shape, rectangle, fill and color.
function appendMarkerShapes(bytes, parentIds) {
  const { components, componentsEnd } = parseArtboard0(bytes);
  const colors = [0xffef4444, 0xff3b82f6, 0xff10b981, 0xfff59e0b];
  const records = [];
  const shapeIds = parentIds.map((parent, i) => {
    const shape = components.length + i * 4;
    records.push(
      [3, { 5: parent }],
      [7, { 5: shape, 20: 36, 21: 10 }],
      [20, { 5: shape }],
      [18, { 5: shape + 2, 37: colors[i % colors.length] }],
    );
    return shape;
  });
  const head = bytes.subarray(0, componentsEnd);
  const tail = bytes.subarray(componentsEnd);
  // The file header is not repeated inside the artboard.
  const extra = encode(records).subarray(8);
  const out = new Uint8Array(head.length + extra.length + tail.length);
  out.set(head);
  out.set(extra, head.length);
  out.set(tail, head.length + extra.length);
  return { bytes: out, shapeIds };
}

function findDraw(pic, id) {
  const draw = pic.draws.find((d) => d.id === id);
  assert.ok(draw, `missing draw for component id ${id}`);
  return draw;
}

export async function verify(load) {
  // 1. translation_constraint_test.cpp
  {
    const bytes = load("translation_constraint.riv");
    const { components } = parseArtboard0(bytes);
    const target = findByName(components, "target");
    const rect = findByName(components, "rect");
    const targetW = authoredWorld(components, target.id);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    const draw = findDraw(pic, rect.id);
    near(draw.transform.x, targetW[4], 1e-4, "translation_constraint x");
    near(draw.transform.y, targetW[5], 1e-4, "translation_constraint y");
    validPixels(await compare(bytes, { steps: [{}] }));
  }

  // 2. rotation_constraint_test.cpp (world transform)
  {
    const bytes = load("rotation_constraint.riv");
    const { components } = parseArtboard0(bytes);
    const target = findByName(components, "target");
    const rect = findByName(components, "rect");
    const targetW = authoredWorld(components, target.id);
    const targetRot = Math.atan2(targetW[1], targetW[0]);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    const draw = findDraw(pic, rect.id);
    near(decomposeMat(draw.transform).rotation, targetRot, 1e-4, "rotation_constraint rot");
    validPixels(await compare(bytes, { steps: [{}] }));
  }

  // 3. rotation_constraint_test.cpp (rotation_constraint_wrap.riv — invisible nodes probed via marker shapes)
  {
    const raw = load("rotation_constraint_wrap.riv");
    const mRaw = new Movie(raw);
    assert.deepEqual(mRaw.info.boards[0].warnings, []);

    const { components } = parseArtboard0(raw);
    const names = [
      "min_at_half_turn",
      "range_across_half_turn",
      "max_zero_clamped",
      "max_zero_free",
    ];
    const nodeIds = names.map((name) => findByName(components, name).id);
    const { bytes, shapeIds } = appendMarkerShapes(raw, nodeIds);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    const rots = shapeIds.map((sid) => decomposeMat(findDraw(pic, sid).transform).rotation);

    near(Math.abs(rots[0]), Math.PI, 1e-4, "min_at_half_turn");
    near(rots[1], -2.7925268, 1e-4, "range_across_half_turn");
    near(rots[2], 0.0, 1e-4, "max_zero_clamped");
    near(rots[3], -2.5, 1e-4, "max_zero_free");
    validPixels(await compare(bytes, { steps: [{}] }));
  }

  // 4. scale_constraint_test.cpp
  {
    const bytes = load("scale_constraint.riv");
    const { components } = parseArtboard0(bytes);
    const target = findByName(components, "target");
    const rect = findByName(components, "rect");
    const targetW = authoredWorld(components, target.id);
    const tComp = decomposeMat({
      a: targetW[0], b: targetW[1], c: targetW[2], d: targetW[3], x: targetW[4], y: targetW[5],
    });

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    const rComp = decomposeMat(findDraw(pic, rect.id).transform);
    near(rComp.scaleX, tComp.scaleX, 1e-4, "scale_constraint scaleX");
    near(rComp.scaleY, tComp.scaleY, 1e-4, "scale_constraint scaleY");
    validPixels(await compare(bytes, { steps: [{}] }));
  }

  // 5. transform_constraint_test.cpp
  {
    const bytes = load("transform_constraint.riv");
    const { components } = parseArtboard0(bytes);
    const target = findByName(components, "Target");
    const rect = findByName(components, "Rectangle");
    const targetW = authoredWorld(components, target.id);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    const t = findDraw(pic, rect.id).transform;
    near(t.a, targetW[0], 1e-4, "transform_constraint a");
    near(t.b, targetW[1], 1e-4, "transform_constraint b");
    near(t.c, targetW[2], 1e-4, "transform_constraint c");
    near(t.d, targetW[3], 1e-4, "transform_constraint d");
    near(t.x, targetW[4], 1e-4, "transform_constraint x");
    near(t.y, targetW[5], 1e-4, "transform_constraint y");
    validPixels(await compare(bytes, { steps: [{}] }));
  }

  // 6. distance_constraint_test.cpp (default + B=(259.31, 137.87) => A≈(259.28088, 62.87000))
  {
    const raw = load("distance_constraint.riv");
    const { components } = parseArtboard0(raw);
    const a = findByName(components, "A");
    const b = findByName(components, "B");
    const distC = components.find((c) => c.kind === 82 && c.parent === a.id);
    assert.ok(distC, "missing DistanceConstraint on A");
    assert.equal(numProp(distC, 178, 0), 1, "expected Further modeValue == 1");

    const mRaw = new Movie(raw);
    assert.deepEqual(mRaw.info.boards[0].warnings, []);
    validPixels(await compare(raw, { clip: 0, steps: [{}] }));

    const patched = patchProps(raw, [
      { obj: b, key: 13, value: 259.31 },
      { obj: b, key: 14, value: 137.87 },
    ]);
    const mPatched = new Movie(patched);
    assert.deepEqual(mPatched.info.boards[0].warnings, []);
    mPatched.select();
    const drawA = findDraw(mPatched.picture(0, true), a.id);
    const err = Math.hypot(
      drawA.transform.x - 259.2808837890625,
      drawA.transform.y - 62.87000274658203,
    );
    assert.ok(err < 0.001, `distance_constraint A error ${err} >= 0.001`);
    validPixels(await compare(patched, { steps: [{}] }));
  }

  // 7. ik_test.cpp (two_bone_ik.riv — t=0, t=1, repeated seek stability and official pixels)
  {
    const bytes = load("two_bone_ik.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, 0);

    function assertBonePose(bn, expX, expY, expCos, expSin, label) {
      near(bn.x, expX, 1e-2, `${label} x`);
      near(bn.y, expY, 1e-2, `${label} y`);
      const dx = bn.tip_x - bn.x;
      const dy = bn.tip_y - bn.y;
      const len = Math.hypot(dx, dy);
      assert.ok(len > 1, `${label} bone length`);
      near(dx / len, expCos, 1e-3, `${label} cos`);
      near(dy / len, expSin, 1e-3, `${label} sin`);
    }

    for (let iter = 0; iter < 10; iter++) {
      const p0 = m.picture(0.0, true);
      assert.equal(p0.bones.length, 2);
      assertBonePose(p0.bones[0], 26.015255, 475.214966, 0.116322, -0.993212, "two_bone_ik t=0 boneA");
      assertBonePose(p0.bones[1], 64.315681, 148.188354, 0.974072, 0.226240, "two_bone_ik t=0 boneB");
      near(p0.bones[1].tip_x, 296.0, 0.1, "two_bone_ik t=0 tip x");
      near(p0.bones[1].tip_y, 202.0, 0.1, "two_bone_ik t=0 tip y");

      const p1 = m.picture(1.0, true);
      assertBonePose(p1.bones[0], 26.015255, 475.214966, 0.650280, -0.759695, "two_bone_ik t=1 boneA");
      assertBonePose(p1.bones[1], 240.127563, 225.076477, 0.882368, 0.470560, "two_bone_ik t=1 boneB");
      near(p1.bones[1].tip_x, 450.0, 0.1, "two_bone_ik t=1 tip x");
      near(p1.bones[1].tip_y, 337.0, 0.1, "two_bone_ik t=1 tip y");
    }
    validPixels(
      await compare(bytes, {
        clip: 0,
        steps: [{}, { dt: 0.25 }, { dt: 0.5 }, { dt: 0.25 }],
      }),
    );
  }

  // 8. ik_constraint_stacking_test.cpp — ik_stacked_constraints.riv
  {
    const raw = load("ik_stacked_constraints.riv");
    const { components } = parseArtboard0(raw);
    const root = findByName(components, "Root Bone");
    const tip = findByName(components, "Bone 1");
    const ikTarget = findByName(components, "IK Target");
    const targetW = authoredWorld(components, ikTarget.id);

    const m = new Movie(raw);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    assert.equal(pic.bones.length, 2);
    const d0 = Math.hypot(pic.bones[1].tip_x - targetW[4], pic.bones[1].tip_y - targetW[5]);
    assert.ok(d0 < 0.5, `ik_stacked_constraints initial tip error ${d0}`);

    const moved = patchProps(raw, [
      { obj: ikTarget, key: 13, value: 300.0 },
      { obj: ikTarget, key: 14, value: 160.0 },
    ]);
    const mMoved = new Movie(moved);
    mMoved.select();
    const picMoved = mMoved.picture(0, true);
    const d1 = Math.hypot(picMoved.bones[1].tip_x - 300.0, picMoved.bones[1].tip_y - 160.0);
    assert.ok(d1 < 0.5, `ik_stacked_constraints moved tip error ${d1}`);

    const marked = appendMarkerShapes(moved, [root.id, tip.id]);
    validPixels(await compare(marked.bytes, { steps: [{}] }));
  }

  // 9. ik_constraint_stacking_test.cpp — ik_over_rotation_constraint.riv
  {
    const raw = load("ik_over_rotation_constraint.riv");
    const { components } = parseArtboard0(raw);
    const root = findByName(components, "Root Bone");
    const tip = findByName(components, "Bone 1");

    const m = new Movie(raw);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    assert.equal(pic.bones.length, 2);
    const angle = Math.atan2(
      pic.bones[0].tip_y - pic.bones[0].y,
      pic.bones[0].tip_x - pic.bones[0].x,
    );
    near(angle, 0.7853982, 0.001, "ik_over_rotation_constraint root angle");

    const marked = appendMarkerShapes(raw, [root.id, tip.id]);
    validPixels(await compare(marked.bytes, { steps: [{}] }));
  }

  // 10. ik_over_distance_constraint_test.cpp — ik_over_distance_constraint.riv
  {
    const raw = load("ik_over_distance_constraint.riv");
    const { components } = parseArtboard0(raw);
    const main = findByName(components, "main");
    const root = findByName(components, "Root Bone");
    const tip = findByName(components, "Bone 1");
    const distTarget = findByName(components, "Distance Target");
    const ikTarget = findByName(components, "IK Target");
    const distW = authoredWorld(components, distTarget.id);
    const ikW = authoredWorld(components, ikTarget.id);

    const m = new Movie(raw);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    assert.equal(pic.bones.length, 2);
    const pinDist0 = Math.hypot(pic.bones[0].x - distW[4], pic.bones[0].y - distW[5]);
    near(pinDist0, 1.0, 0.001, "ik_over_distance_constraint initial pin distance");
    const tipDist0 = Math.hypot(pic.bones[1].tip_x - ikW[4], pic.bones[1].tip_y - ikW[5]);
    assert.ok(tipDist0 < 0.5, `ik_over_distance_constraint tip error ${tipDist0}`);

    const beforeX = pic.bones[0].x;
    const beforeY = pic.bones[0].y;
    const moved = patchProps(raw, [
      { obj: main, key: 13, value: numProp(main, 13, 0) + 100.0 },
    ]);
    const mMoved = new Movie(moved);
    mMoved.select();
    const picMoved = mMoved.picture(0, true);
    const pinDist1 = Math.hypot(picMoved.bones[0].x - distW[4], picMoved.bones[0].y - distW[5]);
    near(pinDist1, 1.0, 0.001, "ik_over_distance_constraint moved pin distance");
    const drift = Math.hypot(picMoved.bones[0].x - beforeX, picMoved.bones[0].y - beforeY);
    assert.ok(drift < 2.0, `ik_over_distance_constraint root drift ${drift}`);

    const marked = appendMarkerShapes(moved, [root.id, tip.id]);
    validPixels(await compare(marked.bytes, { steps: [{}] }));
  }

  // 11. ik_constraint_test.cpp — complex_ik_dependency.riv & ik_anim_test.riv
  {
    const complexBytes = load("complex_ik_dependency.riv");
    const mComplex = new Movie(complexBytes);
    assert.deepEqual(mComplex.info.boards[0].warnings, []);
    mComplex.select();
    assert.equal(mComplex.picture(0, true).bones.length, 3);
    validPixels(await compare(complexBytes, { steps: [{}] }));

    const animBytes = load("ik_anim_test.riv");
    const mAnim = new Movie(animBytes);
    assert.deepEqual(mAnim.info.boards[0].warnings, []);
    mAnim.select(0, -1, 0);
    assert.equal(mAnim.picture(0).bones.length, 8);
    validPixels(
      await compare(animBytes, {
        machine: 0,
        steps: [{ dt: 0.5 }, { dt: 0.5 }, { dt: 0.5 }, { dt: 0.5 }],
      }),
    );
  }
}
