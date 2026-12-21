import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

const koiBytes = readFileSync(new URL("../examples/koi.riv", import.meta.url));

function assertNear(actual, expected, tol = 1e-3) {
  assert.ok(Math.abs(actual - expected) <= tol, `expected ${expected} +/- ${tol}, got ${actual}`);
}

function boneLength(b) {
  return Math.hypot(b.tip_x - b.x, b.tip_y - b.y);
}

function boneAngle(b) {
  return Math.atan2(b.tip_y - b.y, b.tip_x - b.x);
}

function wrapAngle(a) {
  let d = a;
  while (d > Math.PI) d -= Math.PI * 2;
  while (d < -Math.PI) d += Math.PI * 2;
  return d;
}

// Measure perpendicular bend of a 6-bone spine chain relative to its head bone axis.
function tailBend(chain) {
  const head = chain[0];
  const tailTip = chain[5];
  const len = boneLength(head);
  const ux = (head.tip_x - head.x) / len;
  const uy = (head.tip_y - head.y) / len;
  const dx = tailTip.tip_x - head.x;
  const dy = tailTip.tip_y - head.y;
  return dx * -uy + dy * ux;
}

function chainJointAngles(chain) {
  const angles = [];
  for (let i = 1; i < chain.length; i++) {
    angles.push(wrapAngle(boneAngle(chain[i]) - boneAngle(chain[i - 1])));
  }
  return angles;
}

// Collect all cubic/line endpoints from the largest closed contour in a child Koi board.
function mainBodyPoints(picture) {
  let best = [];
  for (const draw of picture.draws) {
    for (const path of draw.paths) {
      if (path.closed && path.segments.length > best.length) {
        best = path.segments.map((seg) => {
          const x = seg[seg.length - 2];
          const y = seg[seg.length - 1];
          const m = draw.transform;
          return [m.a * x + m.c * y + m.x, m.b * x + m.d * y + m.y];
        });
      }
    }
  }
  return best;
}

test("koi.riv metadata, multi-instance nested bones and child board coordinates stay consistent", () => {
  const m = new Movie(koiBytes);
  assert.deepEqual(m.info.boards.map((b) => b.name), ["KoiPond", "Koi", "GoldKoi"]);
  assert.deepEqual(
    m.info.boards.map((b) => [b.width, b.height]),
    [[960, 600], [440, 260], [440, 260]],
  );
  assert.deepEqual(m.info.boards.map((b) => b.timelines[0].duration), [540, 180, 180]);
  assert.equal(m.info.boards[0].machines.length, 1);
  assert.equal(m.info.boards[0].machines[0].name, "PondFlow");
  assert.equal(m.info.boards[1].machines.length, 0);
  assert.equal(m.info.boards[2].machines.length, 0);
  for (const b of m.info.boards) assert.deepEqual(b.warnings, []);

  // Main pond has 3 nested fish instances x 6 spine bones = 18 bones total.
  m.select(0, -1, 0);
  const p0 = m.picture();
  const pMid = m.picture(0.73, true);
  assert.equal(p0.bones.length, 18);
  assert.equal(pMid.bones.length, 18);

  // Split into 3 contiguous 6-bone chains; high-to-low component order emits Gold, Companion, Hero.
  const chainsMid = [pMid.bones.slice(0, 6), pMid.bones.slice(6, 12), pMid.bones.slice(12, 18)];
  for (const chain of chainsMid) {
    for (let i = 0; i < 5; i++) {
      assertNear(chain[i].tip_x, chain[i + 1].x, 1e-3);
      assertNear(chain[i].tip_y, chain[i + 1].y, 1e-3);
    }
  }

  // The two Kohaku instances share child board Koi (index 1) but differ in position, heading and scale.
  const [goldChain, companionChain, heroChain] = chainsMid;
  assert.ok(Math.hypot(heroChain[0].x - companionChain[0].x, heroChain[0].y - companionChain[0].y) > 150);
  assert.ok(boneLength(heroChain[0]) > boneLength(companionChain[0]) * 1.5);
  assert.ok(Math.hypot(goldChain[0].x - heroChain[0].x, goldChain[0].y - heroChain[0].y) > 120);

  // Compare nested instances against standalone child boards at their respective speeds (1, 4/3, 5/3).
  const redChild = new Movie(koiBytes);
  redChild.select(1, 0);
  const redHero = redChild.picture(0.73, true);
  assert.equal(redHero.bones.length, 6);
  const redCompanion = redChild.picture((0.73 * 4) / 3, true);

  const goldChild = new Movie(koiBytes);
  goldChild.select(2, 0);
  const goldRef = goldChild.picture((0.73 * 5) / 3, true);

  // Scale ratios and relative joint bend angles must match standalone child artboards exactly.
  const expectedScales = [
    [heroChain, redHero.bones, 1.06],
    [companionChain, redCompanion.bones, 0.62],
    [goldChain, goldRef.bones, 0.66],
  ];
  for (const [nestedChain, childChain, scale] of expectedScales) {
    for (let i = 0; i < 6; i++) {
      assertNear(boneLength(nestedChain[i]) / boneLength(childChain[i]), scale, 1e-3);
    }
    const aNested = chainJointAngles(nestedChain);
    const aChild = chainJointAngles(childChain);
    for (let i = 0; i < aChild.length; i++) {
      assertNear(aNested[i], aChild[i], 1e-3);
    }
  }
});

test("koi.riv exhibits genuine multi-bone skinning deformation and repeatable seek", () => {
  const child = new Movie(koiBytes);
  child.select(1, 0);
  const pA = child.picture(0.65, true);
  const pB = child.picture(2.15, true);
  const pA2 = child.picture(0.65, true);
  assert.deepEqual(pA2, pA);

  // Spine travelling wave bends to opposite sides across the swim cycle (not rigid translation).
  const bendA = tailBend(pA.bones);
  const bendB = tailBend(pB.bones);
  assert.ok(bendA * bendB < 0, `expected opposite tail bends, got ${bendA} and ${bendB}`);
  assert.ok(Math.abs(bendA - bendB) > 12, `expected clear tail bend sweep, got ${bendA} vs ${bendB}`);
  const tailJointA = chainJointAngles(pA.bones).at(-1);
  const tailJointB = chainJointAngles(pB.bones).at(-1);
  assert.ok(tailJointA * tailJointB < 0, `expected opposite tail joint angles, got ${tailJointA} and ${tailJointB}`);
  assert.ok(Math.abs(tailJointA - tailJointB) > 0.5, `expected tail joint swing > 0.5 rad, got ${tailJointA} vs ${tailJointB}`);

  // Verify actual skinned contour vertices deform non-rigidly: distances between non-adjacent
  // vertices change across frames, which rigid translation or rotation cannot produce.
  const ptsA = mainBodyPoints(pA);
  const ptsB = mainBodyPoints(pB);
  assert.ok(ptsA.length >= 8 && ptsA.length === ptsB.length);
  const dist = (pts, i, j) => Math.hypot(pts[i][0] - pts[j][0], pts[i][1] - pts[j][1]);
  let maxChordDelta = 0;
  for (let i = 0; i < ptsA.length; i++) {
    for (let j = i + 2; j < ptsA.length; j++) {
      maxChordDelta = Math.max(maxChordDelta, Math.abs(dist(ptsA, i, j) - dist(ptsB, i, j)));
    }
  }
  assert.ok(maxChordDelta > 6, `expected non-rigid skinned contour deformation, max chord delta=${maxChordDelta}`);

  // Seek repeatability on the full nested pond state machine too.
  const pond = new Movie(koiBytes);
  pond.select(0, -1, 0);
  const s1 = pond.picture(2.15, true);
  const s2 = pond.picture(5.85, true);
  assert.notDeepEqual(s1.bones, s2.bones);
  assert.deepEqual(pond.picture(2.15, true), s1);
});

test("koi.riv pond and child artboards match official pixels across non-keyframes and loop wraps", async () => {
  // KoiPond (9s machine loop, child clips 3s): sample initial, non-keyframes, child wrap (>3s) and main wrap (>9s).
  validPixels(
    await compare(koiBytes, {
      board: 0,
      machine: 0,
      steps: [{ dt: 0 }, { dt: 0.37 }, { dt: 0.89 }, { dt: 1.94 }, { dt: 2.31 }, { dt: 3.79 }],
    }),
  );

  // Standalone child boards Koi and GoldKoi across non-keyframes and 3s loop boundary.
  for (const board of [1, 2]) {
    validPixels(
      await compare(koiBytes, {
        board,
        clip: 0,
        steps: [{ dt: 0 }, { dt: 0.73 }, { dt: 1.49 }, { dt: 1.15 }],
      }),
    );
  }
});
