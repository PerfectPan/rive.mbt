import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../web/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

const validPixels = (results) => {
  for (const [i, sample] of results.entries()) {
    assert.ok(sample.mean < .12 && sample.fraction < .003, JSON.stringify({ i, ...sample }));
  }
};

// Pack up to 4 byte lanes into a uint32 matching Rive Weight/CubicWeight encoding.
function pack(a = 0, b = 0, c = 0, d = 0) {
  return ((a & 0xff) | ((b & 0xff) << 8) | ((c & 0xff) << 16) | ((d & 0xff) << 24)) >>> 0;
}

function mat(x = 0, y = 0, rot = 0, sx = 1, sy = 1) {
  const c = Math.cos(rot), s = Math.sin(rot);
  return [c * sx, s * sx, -s * sy, c * sy, x, y];
}

function mul(m, n) {
  return [
    m[0] * n[0] + m[2] * n[1],
    m[1] * n[0] + m[3] * n[1],
    m[0] * n[2] + m[2] * n[3],
    m[1] * n[2] + m[3] * n[3],
    m[0] * n[4] + m[2] * n[5] + m[4],
    m[1] * n[4] + m[3] * n[5] + m[5],
  ];
}

// Rive property keys order xx, yx, xy, yy, tx, ty while Mat2D stores [xx, xy, yx, yy, tx, ty].
function skinProps(parent, m) {
  return { 5: parent, 104: m[0], 105: m[2], 106: m[1], 107: m[3], 108: m[4], 109: m[5] };
}

function tendonProps(skin, boneId, m) {
  return { 5: skin, 95: boneId, 96: m[0], 97: m[2], 98: m[1], 99: m[3], 100: m[4], 101: m[5] };
}

test("forward-kinematic bone chain honors parent transforms, length animation and opacity", async () => {
  const b = new Board("FKChain", 320, 220);
  const rig = b.group("Rig", 40, 110, 0, { 15: 0.12, 16: 1.05, 17: 0.95, 18: 0.92 });
  const root = b.add(41, { 5: rig, 89: 70, 90: 25, 91: -10, 15: -0.25, 18: 0.9 });
  const mid = b.add(40, { 5: root, 89: 65, 15: 0.45, 16: 1.1, 17: 0.9 });
  const tip = b.add(40, { 5: mid, 89: 45, 15: -0.5, 18: 0.7 });
  b.rect(root, 35, 0, 70, 18, 6, "2B6CB0");
  b.rect(mid, 32, 0, 64, 15, 5, "38A169");
  b.oval(tip, 22, 0, 40, 22, "E53E3E");
  b.clip("Swing", 60, [
    [rig, 15, [[0, 0.12], [30, -0.18], [60, 0.12]]],
    [root, 90, [[0, 25], [30, 55], [60, 25]]],
    [root, 91, [[0, -10], [30, 18], [60, -10]]],
    [root, 89, [[0, 70], [30, 95], [60, 70]]],
    [root, 15, [[0, -0.25], [30, 0.35], [60, -0.25]]],
    [mid, 15, [[0, 0.45], [30, -0.65], [60, 0.45]]],
    [mid, 89, [[0, 65], [30, 42], [60, 65]]],
    [tip, 15, [[0, -0.5], [30, 0.85], [60, -0.5]]],
    [tip, 18, [[0, 0.7], [30, 0.3], [60, 0.7]]],
  ], 1);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.15 }, { dt: 0.2 }, { dt: 0.25 }, { dt: 0.3 }],
    }),
  );
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
});

test("skinned straight PointsPath matches official pixels with 4-way weights, default weights, rotated bind and shape transform", async () => {
  const b = new Board("SkinnedBand", 320, 240);
  const rigGroup = b.group("RigGroup", 20, 15, 0, { 15: 0.1 });
  const mGroup = mat(20, 15, 0.1);
  const root = b.add(41, { 5: rigGroup, 90: 45, 91: 110, 89: 65, 15: -0.2 });
  const mRoot = mul(mGroup, mat(45, 110, -0.2));
  const b1 = b.add(40, { 5: root, 89: 65, 15: 0.35 });
  const mB1 = mul(mRoot, mat(65, 0, 0.35));
  const b2 = b.add(40, { 5: b1, 89: 55, 15: -0.25 });
  const mB2 = mul(mB1, mat(65, 0, -0.25));
  const b3 = b.add(40, { 5: b2, 89: 40, 15: 0.15 });
  const mB3 = mul(mB2, mat(55, 0, 0.15));

  // Give the Shape a non-trivial transform to verify skinned world geometry cancels shape transform.
  const shape = b.add(3, { 5: 0, 13: 55, 14: 35, 15: 0.4, 16: 1.2, 17: 0.85 });
  const path = b.add(16, { 5: shape, 32: 1 });
  // Non-trivial Skin bind transform with rotation and translation to check xy vs yx ordering.
  const mSkin = mat(60, 120, 0.18, 1.05, 0.95);
  const skin = b.add(43, skinProps(path, mSkin));
  b.add(44, tendonProps(skin, root, mRoot)); // bone slot 1
  b.add(44, tendonProps(skin, b1, mB1));     // bone slot 2
  b.add(44, tendonProps(skin, b2, mB2));     // bone slot 3
  b.add(44, tendonProps(skin, b3, mB3));     // bone slot 4

  // Closed 8-vertex band around the bone chain; mix default weight, 2-way, and 4-way (with high byte >= 128).
  const verts = [
    { x: 0, y: -22, r: 4, w: null }, // omitted 102/103 -> default 255 / 1
    { x: 60, y: -20, r: 0, w: [pack(140, 115), pack(1, 2)] },
    { x: 125, y: -18, r: 0, w: [pack(25, 45, 55, 130), pack(1, 2, 3, 4)] }, // high byte 130 > 127
    { x: 185, y: -15, r: 5, w: [pack(80, 175), pack(3, 4)] },
    { x: 185, y: 15, r: 5, w: [pack(60, 195), pack(3, 4)] },
    { x: 125, y: 18, r: 0, w: [pack(20, 50, 55, 130), pack(1, 2, 3, 4)] },
    { x: 60, y: 20, r: 0, w: [pack(128, 127), pack(1, 2)] },
    { x: 0, y: 22, r: 4, w: [pack(255), pack(1)] },
  ];
  for (const v of verts) {
    const vid = b.add(5, { 5: path, 24: v.x, 25: v.y, 26: v.r });
    if (v.w === null) {
      b.add(45, { 5: vid });
    } else {
      b.add(45, { 5: vid, 102: v.w[0], 103: v.w[1] });
    }
  }
  b.paint(shape, "2D9CDB");
  b.paint(shape, "1B3A57", 3);

  b.clip("Flex", 60, [
    [root, 15, [[0, -0.2], [30, 0.45], [60, -0.2]]],
    [root, 89, [[0, 65], [30, 82], [60, 65]]],
    [b1, 15, [[0, 0.35], [30, -0.75], [60, 0.35]]],
    [b2, 15, [[0, -0.25], [30, 0.9], [60, -0.25]]],
    [b3, 15, [[0, 0.15], [30, -0.6], [60, 0.15]]],
    [shape, 13, [[0, 55], [30, 140], [60, 55]]],
  ], 1);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.12 }, { dt: 0.22 }, { dt: 0.25 }, { dt: 0.31 }],
    }),
  );
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
});

test("skinned cubic PointsPath deforms detached, asymmetric and mirrored handles with CubicWeight", async () => {
  const b = new Board("SkinnedCubic", 320, 240);
  const root = b.add(41, { 5: 0, 90: 60, 91: 120, 89: 90, 15: 0 });
  const mRoot = mat(60, 120, 0);
  const child = b.add(40, { 5: root, 89: 90, 15: 0 });
  const mChild = mul(mRoot, mat(90, 0, 0));

  const shape = b.add(3, { 5: 0, 13: 25, 14: -15, 15: -0.2 });
  const path = b.add(16, { 5: shape, 32: 1 });
  const skin = b.add(43, skinProps(path, mat(60, 120, 0)));
  b.add(44, tendonProps(skin, root, mRoot));  // slot 1
  b.add(44, tendonProps(skin, child, mChild)); // slot 2

  // Vertex 0: CubicDetached (6) with default CubicWeight (all omitted -> 255 / 1)
  const v0 = b.add(6, { 5: path, 24: 0, 25: -30, 84: Math.PI, 85: 25, 86: 0, 87: 35 });
  b.add(46, { 5: v0 });

  // Vertex 1: CubicAsymmetric (34) with split weights across vertex and in/out handles
  const v1 = b.add(34, { 5: path, 24: 110, 25: -28, 79: 0.1, 80: 35, 81: 45 });
  b.add(46, {
    5: v1,
    102: pack(120, 135), 103: pack(1, 2),
    110: pack(200, 55), 111: pack(1, 2),
    112: pack(40, 215), 113: pack(1, 2),
  });

  // Vertex 2: CubicMirrored (35) on distal bone
  const v2 = b.add(35, { 5: path, 24: 185, 25: 0, 82: Math.PI / 2, 83: 32 });
  b.add(46, {
    5: v2,
    102: pack(255), 103: pack(2),
    110: pack(25, 230), 111: pack(1, 2),
    112: pack(255), 113: pack(2),
  });

  // Vertex 3: CubicDetached (6) bottom middle with mixed weights including slot 0 (identity)
  const v3 = b.add(6, { 5: path, 24: 95, 25: 34, 84: 0, 85: 38, 86: Math.PI, 87: 38 });
  b.add(46, {
    5: v3,
    102: pack(30, 110, 115), 103: pack(0, 1, 2),
    110: pack(60, 195), 111: pack(1, 2),
    112: pack(180, 75), 113: pack(1, 2),
  });

  b.paint(shape, "D946EF");
  b.paint(shape, "4A044E", 4);

  b.clip("Bend", 60, [
    [root, 15, [[0, 0], [30, -0.55], [60, 0]]],
    [child, 15, [[0, 0], [30, 1.15], [60, 0]]],
    [root, 91, [[0, 120], [30, 145], [60, 120]]],
  ], 1);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.35 }],
    }),
  );
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
});

test("skinned path clips another shape accurately with non-zero artboard origin", async () => {
  const b = new Board("SkinnedClip", 240, 200);
  // Set artboard origin to center (0.5, 0.5).
  b.records[1][1][11] = 0.5;
  b.records[1][1][12] = 0.5;

  const root = b.add(41, { 5: 0, 90: -50, 91: 0, 89: 100, 15: 0 });
  const mRoot = mat(-50, 0, 0);
  const bone = b.add(40, { 5: root, 89: 70, 15: 0 });
  const mBone = mul(mRoot, mat(100, 0, 0));

  // Clipping source shape with skinned path and no paint.
  const maskShape = b.add(3, { 5: 0, 13: 20, 14: -15, 15: 0.25 });
  const maskPath = b.add(16, { 5: maskShape, 32: 1 });
  const skin = b.add(43, skinProps(maskPath, mat(-50, 0, 0)));
  b.add(44, tendonProps(skin, root, mRoot));
  b.add(44, tendonProps(skin, bone, mBone));
  for (const [x, y, w, idx] of [
    [0, -35, pack(255), pack(1)],
    [130, -35, pack(255), pack(2)],
    [130, 35, pack(255), pack(2)],
    [0, 35, pack(255), pack(1)],
  ]) {
    const vid = b.add(5, { 5: maskPath, 24: x, 25: y });
    b.add(45, { 5: vid, 102: w, 103: idx });
  }

  // Clipped target rectangle covering the whole artboard.
  const target = b.rect(0, 0, 0, 240, 200, 0, "F59E0B");
  b.add(42, { 5: target.id, 92: maskShape, 93: 0, 94: 1 });

  b.clip("ClipWave", 60, [
    [root, 15, [[0, 0], [30, 0.45], [60, 0]]],
    [bone, 15, [[0, 0], [30, -0.9], [60, 0]]],
  ], 1);

  const bytes = b.bytes();
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.2 }, { dt: 0.3 }],
    }),
  );
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
});

test("unweighted vertices, invalid bone/weight indices stay safe and unsupported IK/Mesh warnings remain", () => {
  // 1) Unweighted vertices, mismatched CubicVertex+Weight, out-of-range weight index, bad tendon boneId, singular bind matrix.
  const b = new Board("SafeRig", 200, 200);
  const shape = b.add(3, { 5: 0, 13: 10, 14: 10 });
  const path = b.add(16, { 5: shape, 32: 1 });
  const skin = b.add(43, skinProps(path, mat(10, 10, 0)));
  // Bad tendon: boneId points out of bounds (999) and singular bind matrix (all zeros).
  b.add(44, { 5: skin, 95: 999, 96: 0, 97: 0, 98: 0, 99: 0, 100: 0, 101: 0 });
  // Bad tendon: boneId points to a Shape (not a Bone).
  b.add(44, { 5: skin, 95: shape });
  // Unweighted StraightVertex
  b.add(5, { 5: path, 24: 10, 25: 10 });
  // StraightVertex with out-of-range bone index 77
  const vBadIdx = b.add(5, { 5: path, 24: 60, 25: 10 });
  b.add(45, { 5: vBadIdx, 102: pack(255), 103: pack(77) });
  // CubicDetachedVertex with mismatched Weight (45 instead of 46) -> treated as unweighted
  const vMismatch = b.add(6, { 5: path, 24: 60, 25: 60, 84: 0, 85: 10, 86: 1, 87: 10 });
  b.add(45, { 5: vMismatch, 102: pack(255), 103: pack(1) });
  // Unweighted CubicDetachedVertex
  b.add(6, { 5: path, 24: 10, 25: 60, 84: 0, 85: 10, 86: 1, 87: 10 });
  b.paint(shape, "112233");

  const movie = new Movie(b.bytes());
  movie.select();
  const pic = movie.picture();
  assert.equal(pic.draws.length, 1);
  for (const contour of pic.draws[0].paths) {
    for (const seg of contour.segments) {
      for (const n of seg) {
        assert.ok(Number.isFinite(n), `non-finite coordinate: ${n}`);
      }
    }
  }

  // 2) Unsupported IKConstraint (81) and Mesh (109) still surface warnings.
  const u = new Board("Warnings", 100, 100);
  const root = u.add(41, { 5: 0, 89: 50, 90: 10, 91: 10 });
  const bone = u.add(40, { 5: root, 89: 40 });
  u.add(81, { 5: bone }); // IKConstraint
  u.add(109, { 5: 0 });   // Mesh
  u.rect(0, 50, 50, 20, 20, 0, "FF0000");
  const um = new Movie(u.bytes());
  assert.ok(um.info.boards[0].warnings.includes("IKConstraint"));
  assert.ok(um.info.boards[0].warnings.includes("Mesh"));
  assert.ok(!um.info.boards[0].warnings.includes("RootBone"));
  assert.ok(!um.info.boards[0].warnings.includes("Bone"));
});
