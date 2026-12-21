import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { mat, mul, validPixels } from "../rig-helpers.mjs";

const FALLBACK_KIND = new Map([
  // 0=uint/bool, 1=string/bytes, 2=float32, 3=color
  [4, 1], [5, 0], [7, 2], [8, 2], [9, 2], [10, 2], [11, 2], [12, 2],
  [13, 2], [14, 2], [15, 2], [16, 2], [17, 2], [18, 2], [20, 2], [21, 2],
  [23, 0], [24, 2], [25, 2], [26, 2], [31, 2], [32, 0], [37, 3], [38, 3],
  [40, 0], [41, 0], [46, 2], [47, 2], [48, 0], [49, 0], [51, 0], [53, 0],
  [55, 1], [56, 0], [57, 0], [59, 0], [67, 0], [68, 0], [69, 0], [70, 2],
  [89, 2], [90, 2], [91, 2], [95, 0], [102, 0], [103, 0], [129, 0],
  [172, 2], [173, 0], [174, 0], [175, 0], [177, 2], [178, 0], [179, 0],
  [180, 0], [181, 0], [182, 2], [183, 2], [184, 2], [185, 2], [186, 2],
  [187, 2], [188, 0], [189, 0], [190, 0], [191, 0], [192, 0], [193, 0],
  [194, 0], [195, 0], [196, 0], [197, 0], [198, 0], [236, 0], [372, 2],
  [373, 2],
]);

function varuintBytes(n) {
  const out = [];
  let v = n >>> 0;
  do {
    const b = v & 0x7f;
    v >>>= 7;
    out.push(v ? b | 0x80 : b);
  } while (v);
  return out;
}

function f32Bytes(value) {
  const buf = new ArrayBuffer(4);
  new DataView(buf).setFloat32(0, value, true);
  return [...new Uint8Array(buf)];
}

function u32Bytes(value) {
  const buf = new ArrayBuffer(4);
  new DataView(buf).setUint32(0, value >>> 0, true);
  return [...new Uint8Array(buf)];
}

function parseArtboard0(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const decoder = new TextDecoder();
  let pos = 4;
  function readVarUint() {
    let result = 0;
    let shift = 0;
    while (pos < bytes.length) {
      const b = bytes[pos++];
      result += (b & 0x7f) * 2 ** shift;
      if ((b & 0x80) === 0) return result;
      shift += 7;
    }
    throw Error("Unexpected EOF reading varuint");
  }
  const major = readVarUint();
  assert.equal(major, 7, "expected Rive v7");
  readVarUint(); // minor
  readVarUint(); // fileId

  const tocKeys = [];
  while (true) {
    const k = readVarUint();
    if (k === 0) break;
    tocKeys.push(k);
  }
  const toc = new Map();
  let word = 0;
  let bit = 8;
  for (const k of tocKeys) {
    if (bit === 8) {
      word = view.getUint32(pos, true);
      pos += 4;
      bit = 0;
    }
    toc.set(k, (word >>> bit) & 3);
    bit += 2;
  }

  const components = [];
  let inBoard0 = false;
  let componentsEnd = bytes.length;
  while (pos < bytes.length) {
    const recStart = pos;
    const kind = readVarUint();
    if (kind === 1) {
      if (inBoard0) {
        componentsEnd = recStart;
        break;
      }
      inBoard0 = true;
    } else if (inBoard0 && (kind === 31 || kind === 53)) {
      componentsEnd = recStart;
      break;
    }
    const props = new Map();
    let termOffset = pos;
    while (true) {
      const pKey = readVarUint();
      if (pKey === 0) {
        termOffset = pos - 1;
        break;
      }
      const fk = toc.has(pKey) ? toc.get(pKey) : FALLBACK_KIND.get(pKey);
      assert.notEqual(fk, undefined, `unknown field kind for key ${pKey}`);
      const valStart = pos;
      let value;
      if (fk === 0) {
        value = readVarUint();
      } else if (fk === 1) {
        const len = readVarUint();
        value = decoder.decode(bytes.subarray(pos, pos + len));
        pos += len;
      } else if (fk === 2) {
        value = view.getFloat32(pos, true);
        pos += 4;
      } else if (fk === 3) {
        value = view.getUint32(pos, true);
        pos += 4;
      }
      props.set(pKey, { fk, value, valStart, valEnd: pos });
    }
    if (inBoard0 && kind !== 446 && kind !== 447 && kind !== 643) {
      components.push({
        id: components.length,
        kind,
        name: props.get(4)?.value ?? "",
        parent: props.get(5)?.value ?? 0,
        props,
        termOffset,
      });
    }
  }
  return { components, componentsEnd };
}

function findByName(parsed, name) {
  const obj = parsed.components.find((c) => c.name === name);
  assert.ok(obj, `missing component "${name}"`);
  return obj;
}

function numProp(obj, key, fallback = 0) {
  return obj.props.has(key) ? obj.props.get(key).value : fallback;
}

function authoredWorld(parsed, id) {
  let m = [1, 0, 0, 1, 0, 0];
  let at = id;
  while (at > 0) {
    const obj = parsed.components[at];
    let x = numProp(obj, 13, 0);
    let y = numProp(obj, 14, 0);
    if (obj.kind === 41) {
      x = numProp(obj, 90, 0);
      y = numProp(obj, 91, 0);
    } else if (obj.kind === 40) {
      const p = parsed.components[obj.parent];
      x = p && (p.kind === 40 || p.kind === 41) ? numProp(p, 89, 0) : 0;
      y = 0;
    }
    const local = mat(x, y, numProp(obj, 15, 0), numProp(obj, 16, 1), numProp(obj, 17, 1));
    m = mul(local, m);
    at = obj.parent;
  }
  return m;
}

function decomposeMat(t) {
  const rotation = Math.atan2(t.b, t.a);
  const denom = t.a * t.a + t.b * t.b;
  const scaleX = Math.sqrt(denom);
  const scaleY = scaleX === 0 ? 0 : (t.a * t.d - t.c * t.b) / scaleX;
  return { x: t.x, y: t.y, rotation, scaleX, scaleY };
}

function near(actual, expected, tol, label = "") {
  assert.ok(
    Math.abs(actual - expected) <= tol,
    `${label}: expected ${expected} +/- ${tol}, got ${actual}`,
  );
}

function patchFloatProps(bytes, edits) {
  // edits: [{ obj, key, value }]
  const replacements = [];
  for (const { obj, key, value } of edits) {
    const existing = obj.props.get(key);
    if (existing) {
      replacements.push({
        start: existing.valStart,
        end: existing.valEnd,
        data: f32Bytes(value),
      });
    } else {
      replacements.push({
        start: obj.termOffset,
        end: obj.termOffset,
        data: [...varuintBytes(key), ...f32Bytes(value)],
      });
    }
  }
  replacements.sort((a, b) => a.start - b.start);
  const chunks = [];
  let cursor = 0;
  for (const r of replacements) {
    chunks.push(bytes.subarray(cursor, r.start));
    chunks.push(Uint8Array.from(r.data));
    cursor = r.end;
  }
  chunks.push(bytes.subarray(cursor));
  const total = chunks.reduce((acc, c) => acc + c.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.length;
  }
  return out;
}

function appendMarkerShapes(bytes, parentIds) {
  const parsed = parseArtboard0(bytes);
  let nextId = parsed.components.length;
  const extra = [];
  const shapeIds = [];
  const colors = [0xffef4444, 0xff3b82f6, 0xff10b981, 0xfff59e0b];
  for (let i = 0; i < parentIds.length; i++) {
    const shapeId = nextId++;
    const rectId = nextId++;
    const fillId = nextId++;
    nextId++; // solid color
    shapeIds.push(shapeId);
    // Shape (3): parent = parentIds[i]
    extra.push(...varuintBytes(3), ...varuintBytes(5), ...varuintBytes(parentIds[i]), 0);
    // Rectangle (7): parent = shapeId, width = 36, height = 10
    extra.push(
      ...varuintBytes(7),
      ...varuintBytes(5), ...varuintBytes(shapeId),
      ...varuintBytes(20), ...f32Bytes(36),
      ...varuintBytes(21), ...f32Bytes(10),
      0,
    );
    // Fill (20): parent = shapeId
    extra.push(...varuintBytes(20), ...varuintBytes(5), ...varuintBytes(shapeId), 0);
    // SolidColor (18): parent = fillId, colorValue (37)
    extra.push(
      ...varuintBytes(18),
      ...varuintBytes(5), ...varuintBytes(fillId),
      ...varuintBytes(37), ...u32Bytes(colors[i % colors.length]),
      0,
    );
  }
  const head = bytes.subarray(0, parsed.componentsEnd);
  const tail = bytes.subarray(parsed.componentsEnd);
  const out = new Uint8Array(head.length + extra.length + tail.length);
  out.set(head, 0);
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
    const parsed = parseArtboard0(bytes);
    const target = findByName(parsed, "target");
    const rect = findByName(parsed, "rect");
    const targetW = authoredWorld(parsed, target.id);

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
    const parsed = parseArtboard0(bytes);
    const target = findByName(parsed, "target");
    const rect = findByName(parsed, "rect");
    const targetW = authoredWorld(parsed, target.id);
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

    const parsed = parseArtboard0(raw);
    const names = [
      "min_at_half_turn",
      "range_across_half_turn",
      "max_zero_clamped",
      "max_zero_free",
    ];
    const nodeIds = names.map((name) => findByName(parsed, name).id);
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
    const parsed = parseArtboard0(bytes);
    const target = findByName(parsed, "target");
    const rect = findByName(parsed, "rect");
    const targetW = authoredWorld(parsed, target.id);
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
    const parsed = parseArtboard0(bytes);
    const target = findByName(parsed, "Target");
    const rect = findByName(parsed, "Rectangle");
    const targetW = authoredWorld(parsed, target.id);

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
    const parsed = parseArtboard0(raw);
    const a = findByName(parsed, "A");
    const b = findByName(parsed, "B");
    const distC = parsed.components.find((c) => c.kind === 82 && c.parent === a.id);
    assert.ok(distC, "missing DistanceConstraint on A");
    assert.equal(numProp(distC, 178, 0), 1, "expected Further modeValue == 1");

    const mRaw = new Movie(raw);
    assert.deepEqual(mRaw.info.boards[0].warnings, []);
    validPixels(await compare(raw, { clip: 0, steps: [{}] }));

    const patched = patchFloatProps(raw, [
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
    const parsed = parseArtboard0(raw);
    const root = findByName(parsed, "Root Bone");
    const tip = findByName(parsed, "Bone 1");
    const ikTarget = findByName(parsed, "IK Target");
    const targetW = authoredWorld(parsed, ikTarget.id);

    const m = new Movie(raw);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select();
    const pic = m.picture(0, true);
    assert.equal(pic.bones.length, 2);
    const d0 = Math.hypot(pic.bones[1].tip_x - targetW[4], pic.bones[1].tip_y - targetW[5]);
    assert.ok(d0 < 0.5, `ik_stacked_constraints initial tip error ${d0}`);

    const moved = patchFloatProps(raw, [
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
    const parsed = parseArtboard0(raw);
    const root = findByName(parsed, "Root Bone");
    const tip = findByName(parsed, "Bone 1");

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
    const parsed = parseArtboard0(raw);
    const main = findByName(parsed, "main");
    const root = findByName(parsed, "Root Bone");
    const tip = findByName(parsed, "Bone 1");
    const distTarget = findByName(parsed, "Distance Target");
    const ikTarget = findByName(parsed, "IK Target");
    const distW = authoredWorld(parsed, distTarget.id);
    const ikW = authoredWorld(parsed, ikTarget.id);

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
    const moved = patchFloatProps(raw, [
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
