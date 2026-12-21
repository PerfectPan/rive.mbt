import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { mat, mul, pack, skinProps, tendonProps, validPixels } from "./rig-helpers.mjs";

const STRINGS = new Set([4, 55, 138]);
const COLORS = new Set([37, 38, 88]);
const UNSIGNED = new Set([
  5, 23, 32, 40, 41, 48, 49, 50, 51, 53, 56, 57, 59, 60, 61, 62, 67, 68, 69,
  92, 93, 94, 95, 102, 103, 110, 111, 112, 113, 117, 125, 129, 141, 149, 151,
  152, 155, 156, 158, 160, 164, 165, 167, 168, 171, 173, 174, 175, 178, 179,
  180, 181, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 201, 224,
  225, 227, 228, 236, 237, 238, 298, 376, 536, 895,
]);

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
      } else {
        if (!Number.isFinite(value)) throw Error("Invalid property " + k);
        if (COLORS.has(id)) buf.writeUInt32LE(value);
        else buf.writeFloatLE(value);
        data.push(...buf);
      }
    }
    uint(0);
  }
  return Uint8Array.from(data);
}

function bytesOf(board) {
  return encodeRecords(board.records);
}

function packBytes(boards) {
  const combined = [[23, {}]];
  for (const b of boards) combined.push(...b.records.slice(1));
  return encodeRecords(combined);
}

test("TranslationConstraint (87) matches official pixels across spaces, per-axis copy, offset, limits and strength", async () => {
  const b = new Board("TranslationConstraint", 320, 240);
  const srcParent = b.group("SrcParent", 60, 50, 0, { 15: 0.4 });
  const target = b.group("Target", 40, 20, srcParent);
  b.oval(target, 0, 0, 12, 12, "EF4444");

  // 1) World -> World with animated strength and Y clamped in world space
  const boxWorld = b.rect(0, 40, 180, 36, 26, 4, "3B82F6");
  const cWorld = b.add(87, {
    5: boxWorld.id,
    173: target,
    172: 1.0,
    193: 1,
    186: 80,
    194: 1,
    187: 165,
  });

  // 2) Local -> Local with copyFactor X=1.5, Y=0.5, offset=true, doesCopyY=true, local clamp on X
  const dstParent = b.group("DstParent", 180, 60, 0, { 15: -0.25, 16: 1.15, 17: 0.9 });
  const boxLocal = b.rect(dstParent, 15, -10, 32, 24, 4, "10B981");
  b.add(87, {
    5: boxLocal.id,
    173: target,
    179: 1,
    180: 1,
    182: 1.5,
    185: 0.5,
    188: 1,
    195: 1,
    190: 1,
    183: -20,
    191: 1,
    184: 75,
  });

  // 3) Untargeted TranslationConstraint clamping X/Y in world space
  const boxClamp = b.rect(0, 20, 210, 28, 22, 3, "F59E0B");
  b.add(87, {
    5: boxClamp.id,
    190: 1,
    183: 55,
    191: 1,
    184: 140,
    193: 1,
    186: 150,
    194: 1,
    187: 200,
  });

  // 4) Per-axis doesCopy=false on X in world space (copies Y only)
  const boxYOnly = b.rect(0, 270, 40, 24, 24, 4, "8B5CF6");
  b.add(87, {
    5: boxYOnly.id,
    173: target,
    189: 0,
    192: 1,
  });

  b.clip("Move", 60, [
    [target, 13, [[0, 40], [30, 120], [60, 40]]],
    [target, 14, [[0, 20], [30, 130], [60, 20]]],
    [cWorld, 172, [[0, 1.0], [20, 0.45], [40, 0.0], [60, 1.0]]],
    [boxClamp.id, 13, [[0, 20], [30, 210], [60, 20]]],
    [boxClamp.id, 14, [[0, 210], [30, 120], [60, 210]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.18 }, { dt: 0.22 }, { dt: 0.25 }, { dt: 0.2 }],
    }),
  );

  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, 0);
  const p1 = m.picture(0.3, true);
  const p2 = m.picture();
  assert.deepEqual(p2.draws, p1.draws);
});

test("ScaleConstraint (88) matches official pixels across spaces, offset, per-axis limits and strength", async () => {
  const b = new Board("ScaleConstraint", 320, 220);
  const srcParent = b.group("SrcParent", 60, 110, 0, { 16: 1.4, 17: 0.8 });
  const target = b.rect(srcParent, 0, 0, 32, 32, 4, "EF4444", { 16: 1.2, 17: 1.5 });

  // World -> World with copyFactor, offset and strength
  const box1 = b.rect(0, 160, 110, 36, 36, 5, "3B82F6", { 16: 0.9, 17: 1.1 });
  const c1 = b.add(88, {
    5: box1.id,
    173: target.id,
    182: 0.85,
    185: 0.9,
    188: 1,
    172: 1.0,
  });

  // Local -> Local with doesCopyX=false and min/max Y clamp in local space
  const dstParent = b.group("DstParent", 255, 110, 0, { 16: 1.2, 17: 0.9 });
  const box2 = b.rect(dstParent, 0, 0, 34, 34, 4, "10B981");
  b.add(88, {
    5: box2.id,
    173: target.id,
    179: 1,
    180: 1,
    189: 0,
    192: 1,
    195: 1,
    193: 1,
    186: 0.6,
    194: 1,
    187: 1.35,
  });

  b.clip("ScaleAnim", 60, [
    [target.id, 16, [[0, 1.2], [30, 0.5], [60, 1.2]]],
    [target.id, 17, [[0, 1.5], [30, 0.4], [60, 1.5]]],
    [c1, 172, [[0, 1.0], [30, 0.4], [60, 1.0]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.2 }, { dt: 0.25 }, { dt: 0.3 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("RotationConstraint (89) matches official pixels with wrap-around limits, offset, local spaces and shortest arc", async () => {
  const b = new Board("RotationConstraint", 340, 220);
  const srcParent = b.group("SrcParent", 60, 110, 0, { 15: 0.6 });
  const target = b.rect(srcParent, 0, 0, 52, 16, 4, "EF4444", { 15: 2.8 });

  // 1) Shortest-arc world rotation with animated strength crossing +/-pi
  const box1 = b.rect(0, 155, 110, 56, 16, 4, "3B82F6", { 15: -2.8 });
  const c1 = b.add(89, { 5: box1.id, 173: target.id, 172: 0.5 });

  // 2) Local -> Local with copyFactor=0.5, offset=true, and wrap limit [150deg, 210deg]
  const dstParent = b.group("DstParent", 260, 75, 0, { 15: -0.4 });
  const box2 = b.rect(dstParent, 0, 0, 54, 16, 4, "10B981", { 15: 0.5 });
  b.add(89, {
    5: box2.id,
    173: target.id,
    179: 1,
    180: 1,
    182: 0.75,
    188: 1,
    195: 1,
    190: 1,
    183: (150 * Math.PI) / 180,
    191: 1,
    184: (210 * Math.PI) / 180,
  });

  // 3) Untargeted RotationConstraint clamping across -180 deg half turn
  const box3 = b.rect(0, 260, 165, 50, 14, 3, "F59E0B", { 15: (170 * Math.PI) / 180 });
  b.add(89, {
    5: box3.id,
    190: 1,
    183: -Math.PI,
  });

  b.clip("Spin", 60, [
    [target.id, 15, [[0, 2.8], [30, -2.5], [60, 2.8]]],
    [c1, 172, [[0, 0.5], [20, 1.0], [40, 0.25], [60, 0.5]]],
    [box3.id, 15, [[0, (170 * Math.PI) / 180], [30, (-150 * Math.PI) / 180], [60, (170 * Math.PI) / 180]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.28 }, { dt: 0.18 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("TransformConstraint (83) and DistanceConstraint (82) match official pixels across modes and spaces", async () => {
  const b = new Board("TransformAndDistance", 340, 240);
  const srcParent = b.group("SrcParent", 40, 30, 0, { 15: 0.2, 16: 1.15, 17: 0.9 });
  const target = b.rect(srcParent, 40, 40, 36, 22, 4, "EF4444", { 15: 0.65, 16: 1.3, 17: 0.75 });

  // TransformConstraint: local -> local with animated strength
  const dstParent = b.group("DstParent", 120, 40, 0, { 15: -0.15 });
  const boxT = b.rect(dstParent, 20, 90, 36, 22, 4, "6366F1", { 15: -1.2, 16: 0.8, 17: 1.2 });
  const cT = b.add(83, {
    5: boxT.id,
    173: target.id,
    179: 1,
    180: 1,
    172: 0.65,
  });

  // DistanceConstraint modes: Closer (0), Further (1), Exact (2)
  const anchor = b.oval(0, 240, 130, 12, 12, "111827");
  const dCloser = b.oval(0, 305, 130, 20, 20, "10B981");
  b.add(82, { 5: dCloser.id, 173: anchor.id, 177: 45, 178: 0, 172: 1.0 });

  const dFurther = b.oval(0, 240, 155, 20, 20, "F59E0B");
  b.add(82, { 5: dFurther.id, 173: anchor.id, 177: 50, 178: 1, 172: 1.0 });

  const dExact = b.oval(0, 200, 100, 20, 20, "0EA5E9");
  const cExact = b.add(82, { 5: dExact.id, 173: anchor.id, 177: 55, 178: 2, 172: 0.75 });

  b.clip("Drive", 60, [
    [target.id, 13, [[0, 40], [30, 95], [60, 40]]],
    [target.id, 15, [[0, 0.65], [30, -0.9], [60, 0.65]]],
    [cT, 172, [[0, 0.65], [30, 1.0], [45, 0.25], [60, 0.65]]],
    [anchor.id, 13, [[0, 240], [30, 275], [60, 240]]],
    [anchor.id, 14, [[0, 130], [30, 165], [60, 130]]],
    [cExact, 172, [[0, 0.75], [30, 1.0], [60, 0.75]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.17 }, { dt: 0.25 }, { dt: 0.26 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("long-chain IK (3-bone and 4-bone) with invertDirection, sibling shapes and skinned mesh matches official pixels", async () => {
  for (const [boneCount, invert] of [[3, 0], [3, 1], [4, 0], [4, 1]]) {
    const b = new Board(`LongIK_${boneCount}_${invert}`, 360, 240);
    const parent = b.group("Rig", 35, 120, 0, { 15: 0.1 });
    let cur = b.add(41, { 5: parent, 90: 0, 91: 0, 89: 55, 15: -0.25 });
    const bones = [cur];
    const lens = [55, 50, 45, 40];
    const mats = [mul(mat(35, 120, 0.1), mat(0, 0, -0.25))];
    for (let i = 1; i < boneCount; i++) {
      const rot = i % 2 === 1 ? 0.3 : -0.2;
      cur = b.add(40, { 5: cur, 89: lens[i], 15: rot });
      bones.push(cur);
      mats.push(mul(mats[i - 1], mat(lens[i - 1], 0, rot)));
    }
    const target = b.group("Target", 185, 85);
    const ik = b.add(81, {
      5: bones.at(-1),
      172: 1.0,
      173: target,
      174: invert,
      175: boneCount - 1,
    });
    const palette = ["3B82F6", "10B981", "F59E0B", "EC4899"];
    for (let i = 0; i < boneCount; i++) {
      b.rect(bones[i], lens[i] / 2, 0, lens[i], 10, 3, palette[i]);
    }

    // Skinned ribbon bound to first and last bone
    const shape = b.add(3, { 5: 0 });
    const path = b.add(16, { 5: shape, 32: 1 });
    const skin = b.add(43, skinProps(path, mats[0]));
    b.add(44, tendonProps(skin, bones[0], mats[0]));
    b.add(44, tendonProps(skin, bones.at(-1), mats.at(-1)));
    const totalLen = lens.slice(0, boneCount).reduce((a, c) => a + c, 0);
    for (const [x, y, w, idx] of [
      [0, -6, pack(255), pack(1)],
      [totalLen, -4, pack(255), pack(2)],
      [totalLen, 4, pack(255), pack(2)],
      [0, 6, pack(255), pack(1)],
    ]) {
      const vid = b.add(5, { 5: path, 24: x, 25: y });
      b.add(45, { 5: vid, 102: w, 103: idx });
    }
    b.paint(shape, "6366F180");

    b.clip("Reach", 60, [
      [target, 13, [[0, 185], [20, 290], [40, 95], [60, 185]]],
      [target, 14, [[0, 85], [20, 175], [40, 150], [60, 85]]],
      [ik, 172, [[0, 1.0], [30, 0.55], [60, 1.0]]],
    ]);

    const bytes = bytesOf(b);
    validPixels(
      await compare(bytes, {
        clip: 0,
        steps: [{}, { dt: 0.18 }, { dt: 0.27 }, { dt: 0.25 }],
      }),
    );
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
  }
});

test("stacked constraints (IK+IK, IK over Rotation/Distance, multi-constraint order) match official pixels", async () => {
  const b = new Board("StackedConstraints", 360, 240);

  // 1) RootBone with DistanceConstraint + Bone 1 with 2-bone IK + second zero-strength IK stacked after it
  const distTarget = b.oval(0, 75, 115, 8, 8, "64748B");
  const ikTarget1 = b.oval(0, 165, 95, 10, 10, "EF4444");
  const ikTarget2 = b.oval(0, 40, 210, 10, 10, "F97316");
  const main = b.group("Main", 60, 110);
  const root1 = b.add(41, { 5: main, 90: 15, 91: -20, 89: 55 });
  b.add(82, { 5: root1, 173: distTarget.id, 177: 6, 178: 0 });
  const tip1 = b.add(40, { 5: root1, 89: 45 });
  b.add(81, { 5: tip1, 172: 1.0, 173: ikTarget1.id, 175: 1 });
  const ik2 = b.add(81, { 5: tip1, 172: 0.0, 173: ikTarget2.id, 175: 1 });
  b.rect(root1, 27.5, 0, 55, 10, 3, "3B82F6");
  b.rect(tip1, 22.5, 0, 45, 10, 3, "10B981");

  // 2) RootBone with RotationConstraint + Bone 1 with partial-strength IK stacked over it
  const rotDriver = b.group("RotDriver", 240, 60, 0, { 15: 0.785398 });
  const ikTarget3 = b.oval(0, 320, 180, 10, 10, "A855F7");
  const root2 = b.add(41, { 5: 0, 90: 230, 91: 110, 89: 50 });
  b.add(89, { 5: root2, 173: rotDriver, 172: 1.0 });
  const tip2 = b.add(40, { 5: root2, 89: 45 });
  const ik3 = b.add(81, { 5: tip2, 172: 0.0, 173: ikTarget3.id, 175: 1 });
  b.rect(root2, 25, 0, 50, 10, 3, "6366F1");
  b.rect(tip2, 22.5, 0, 45, 10, 3, "EC4899");

  b.clip("Stack", 60, [
    [main, 13, [[0, 60], [30, 145], [60, 60]]],
    [ikTarget1.id, 13, [[0, 165], [30, 140], [60, 165]]],
    [ikTarget1.id, 14, [[0, 95], [30, 165], [60, 95]]],
    [ik2, 172, [[0, 0.0], [30, 0.45], [60, 0.0]]],
    [ik3, 172, [[0, 0.0], [30, 0.6], [60, 0.0]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.16 }, { dt: 0.25 }, { dt: 0.24 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("constraints work on and inside NestedArtboard and with StateMachine 1D blending", async () => {
  // Child artboard (index 1) has its own internal IK + RotationConstraint
  const child = new Board("ChildRig", 120, 120);
  const cTarget = child.oval(0, 95, 45, 10, 10, "EF4444");
  const cRoot = child.add(41, { 5: 0, 90: 20, 91: 60, 89: 40 });
  const cTip = child.add(40, { 5: cRoot, 89: 38 });
  child.add(81, { 5: cTip, 173: cTarget.id, 175: 1 });
  child.rect(cRoot, 20, 0, 40, 10, 3, "3B82F6");
  child.rect(cTip, 19, 0, 38, 8, 3, "10B981");
  child.clip("Wave", 60, [
    [cTarget.id, 14, [[0, 30], [30, 95], [60, 30]]],
  ]);

  // Host artboard (index 0) constrains NestedArtboard (92) with Translation + Rotation
  // driven by a BlendState1D number input.
  const host = new Board("Host", 260, 200);
  const guide = host.group("Guide", 80, 90, 0, { 15: -0.2 });
  const nested = host.add(92, { 5: 0, 13: 20, 14: 20, 197: 1 });
  host.add(96, { 5: nested, 198: 0, 199: 1, 200: 1, 201: 1 });
  host.add(87, { 5: nested, 173: guide, 172: 1.0 });
  host.add(89, { 5: nested, 173: guide, 172: 1.0 });

  host.clip("PoseA", 60, [
    [guide, 13, [[0, 75]]],
    [guide, 14, [[0, 80]]],
    [guide, 15, [[0, -0.35]]],
  ]);
  host.clip("PoseB", 60, [
    [guide, 13, [[0, 175]]],
    [guide, 14, [[0, 120]]],
    [guide, 15, [[0, 0.45]]],
  ]);

  // StateMachine (53) with BlendState1D (76) driven by Number input (56)
  host.add(53, { 4: "SM" });
  host.add(56, { 4: "Mix", 140: 0 });
  host.add(57, { 4: "Layer" });
  host.add(63, {});
  const blend = host.add(76, { 167: 0 });
  host.add(75, { 165: 0, 166: 0 });
  host.add(75, { 165: 1, 166: 100 });
  host.add(65, { 151: 1, 158: 0 }); // Entry(0) -> Blend(1)
  void blend;

  const bytes = packBytes([host, child]);
  validPixels(
    await compare(bytes, {
      board: 0,
      machine: 0,
      steps: [
        { dt: 0, input: [0, 0] },
        { dt: 0.2, input: [0, 50] },
        { dt: 0.25, input: [0, 100] },
        { dt: 0.2, input: [0, 25] },
      ],
    }),
  );

  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  assert.deepEqual(m.info.boards[1].warnings, []);
  m.select(0, -1, 0);
  m.input(0, 50);
  const pic = m.picture(0.2);
  assert.equal(pic.bones.length, 2);
  for (const bn of pic.bones) {
    assert.ok(Number.isFinite(bn.x) && Number.isFinite(bn.tip_x));
  }
});

test("path-level constraints, constrained clipping masks and NestedArtboard targets match official pixels", async () => {
  const badge = new Board("Badge", 40, 40);
  badge.oval(0, 20, 20, 24, 24, "F59E0B");

  const host = new Board("PathAndMaskConstraints", 280, 200);
  const nestedTarget = host.add(92, { 5: 0, 13: 180, 14: 70, 197: 1 });
  // 1) Bone IK targeting NestedArtboard (92) directly
  const root = host.add(41, { 5: 0, 90: 40, 91: 120, 89: 70 });
  const tip = host.add(40, { 5: root, 89: 65 });
  host.add(81, { 5: tip, 173: nestedTarget, 175: 1 });
  host.rect(root, 35, 0, 70, 10, 3, "3B82F6");
  host.rect(tip, 32.5, 0, 65, 8, 3, "10B981");

  // 2) Constraint directly on a parametric Rectangle (7) inside a Shape (3)
  const pathShape = host.rect(0, 30, 30, 34, 22, 4, "EC4899");
  host.add(87, { 5: pathShape.path, 173: nestedTarget, 172: 0.5 });

  // 3) ClippingShape mask driven by a TranslationConstraint on the mask Shape
  const maskSource = host.oval(0, 20, 20, 60, 60, "00000000");
  host.add(87, { 5: maskSource.id, 173: nestedTarget, 172: 1.0 });
  const clipped = host.rect(0, 180, 70, 100, 100, 6, "6366F1");
  host.add(42, { 5: clipped.id, 92: maskSource.id, 94: 1 });

  host.clip("MoveNested", 60, [
    [nestedTarget, 13, [[0, 180], [30, 135], [60, 180]]],
    [nestedTarget, 14, [[0, 70], [30, 135], [60, 70]]],
  ]);

  const bytes = packBytes([host, badge]);
  validPixels(
    await compare(bytes, {
      board: 0,
      clip: 0,
      steps: [{}, { dt: 0.25 }, { dt: 0.25 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("invalid constraint inputs, cycles, singular parents and FollowPathConstraint warn safely", () => {
  const b = new Board("BadConstraints", 180, 180);
  const singular = b.group("Singular", 40, 40, 0, { 16: 0, 17: 0 });
  const child = b.rect(singular, 10, 10, 20, 20, 0, "3B82F6");
  const n1 = b.rect(0, 90, 90, 20, 20, 0, "10B981");
  const n2 = b.rect(0, 130, 90, 20, 20, 0, "F59E0B");

  // Singular parent in local space stays finite
  b.add(87, { 5: child.id, 173: n1.id, 179: 1, 180: 1 });
  // Missing required targets
  b.add(82, { 5: n1.id });
  b.add(83, { 5: n1.id });
  // Invalid out-of-range target on optional-target constraint
  b.add(88, { 5: n1.id, 173: 9999 });
  // Mutual cycle between n1 and n2
  b.add(87, { 5: n1.id, 173: n2.id });
  b.add(89, { 5: n2.id, 173: n1.id });
  // Missing required target on FollowPathConstraint and unsupported ListFollowPathConstraint warn safely.
  b.add(165, { 5: n2.id });
  b.add(625, { 5: n2.id });

  const m = new Movie(bytesOf(b));
  const w = m.info.boards[0].warnings;
  assert.ok(w.includes("DistanceConstraint"));
  assert.ok(w.includes("TransformConstraint"));
  assert.ok(w.includes("ScaleConstraint"));
  assert.ok(w.includes("TranslationConstraint"));
  assert.ok(w.includes("RotationConstraint"));
  assert.ok(w.includes("FollowPathConstraint"));
  assert.ok(w.includes("ListFollowPathConstraint"));

  m.select();
  const pic = m.picture();
  assert.equal(pic.draws.length, 3);
  for (const d of pic.draws) {
    for (const v of Object.values(d.transform)) {
      assert.ok(Number.isFinite(v));
    }
  }
});
