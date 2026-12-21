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
  92, 93, 94, 95, 102, 103, 110, 111, 112, 113, 117, 122, 125, 129, 141, 149,
  151, 152, 155, 156, 158, 160, 164, 165, 167, 168, 171, 173, 174, 175, 178,
  179, 180, 181, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 201,
  224, 225, 227, 228, 236, 237, 238, 296, 298, 364, 365, 376, 536, 895,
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

function addIdClip(board, name, duration, tracks, loop = 1) {
  board.add(31, { 55: name, 56: 60, 57: duration, 59: loop });
  for (const [id, prop, keys] of tracks) {
    board.add(25, { 51: id });
    board.add(26, { 53: prop });
    for (const [frame, value] of keys) {
      if (prop === 296) {
        board.add(50, { 67: frame, 122: value });
      } else {
        board.add(30, { 67: frame, 68: 1, 70: value });
      }
    }
  }
}

test("FollowPathConstraint (165) matches official pixels across open/closed cubic paths, orient, offset, wrapping, spaces and 0 opacity", async () => {
  const b = new Board("FollowPathComprehensive", 360, 240);

  // 1) Open cubic S-curve target with opacity=0 (still drives constraint!)
  const openTrack = b.path(
    0,
    "94A3B8",
    [
      [40, 60],
      [90, 10, 130, 110, 180, 60],
      [230, 10, 270, 110, 320, 60],
    ],
    2,
    { 18: 0 },
  );
  const arrow1 = b.rect(0, 10, 12, 26, 10, 2, "3B82F6");
  const fp1 = b.add(165, {
    5: arrow1.id,
    173: openTrack.id,
    363: 0.0,
    364: 1,
    365: 0,
    172: 1.0,
  });

  // 2) Closed oval path with orient=false, offset=true, partial strength and distance wrap <0 and >1
  const loopParent = b.group("LoopParent", 180, 165, 0, { 15: 0.15 });
  const loopOval = b.oval(loopParent, 0, 0, 170, 70, "CBD5E1", { 18: 0.4 });
  const rider = b.rect(0, 12, -8, 22, 14, 3, "10B981", { 15: 0.35 });
  const fp2 = b.add(165, {
    5: rider.id,
    173: loopOval.path, // target Path directly
    363: -0.2,
    364: 0,
    365: 1,
    172: 0.85,
  });

  // 3) Local source/dest space follower with orient=true and animated strength
  const dstParent = b.group("DstParent", 90, 165, 0, { 15: -0.2 });
  const badge = b.rect(dstParent, 0, 0, 22, 8, 2, "F59E0B");
  const fp3 = b.add(165, {
    5: badge.id,
    173: loopOval.id,
    179: 1,
    180: 1,
    363: 0.25,
    364: 1,
    172: 1.0,
  });

  b.clip("Travel", 60, [
    [fp1, 363, [[0, 0.0], [30, 1.0], [60, 0.0]]],
    [fp2, 363, [[0, -0.2], [30, 1.3], [60, -0.2]]],
    [fp3, 363, [[0, 0.25], [30, 0.9], [60, 0.25]]],
    [fp3, 172, [[0, 1.0], [30, 0.45], [60, 1.0]]],
  ]);

  const bytes = bytesOf(b);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: 0.14 }, { dt: 0.22 }, { dt: 0.25 }, { dt: 0.24 }],
    }),
  );
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
});

test("Solo (147) freezes collapsed NestedArtboard clocks, gates constraints/bones/hits and matches official pixels", async () => {
  // Child artboard (index 1): rotating bar animation
  const spinner = new Board("Spinner", 100, 100);
  const bar = spinner.rect(0, 50, 50, 66, 14, 3, "3B82F6");
  spinner.clip("Spin", 60, [
    [bar.id, 15, [[0, 0], [60, Math.PI * 2]]],
  ]);

  // Host artboard (index 0): Solo switching between NestedArtboard A and Shape B
  const host = new Board("SoloHost", 260, 180);
  const solo = host.add(147, { 5: 0, 296: 0 });
  const nestedA = host.add(92, { 5: solo, 13: 30, 14: 40, 197: 1 });
  host.add(96, { 5: nestedA, 198: 0, 199: 1, 200: 1, 201: 1 });
  const shapeB = host.rect(solo, 190, 90, 48, 48, 8, "10B981");
  // Set Solo's default activeComponentId to nestedA
  host.records[solo + 1][1][296] = nestedA;

  // Bone inside Shape B's sibling option (collapses when shapeB is inactive)
  const boneOpt = host.add(41, { 5: solo, 90: 130, 91: 90, 89: 40 });
  host.rect(boneOpt, 20, 0, 40, 8, 2, "EC4899");

  // Follower constrained to shapeB: must NOT follow while shapeB is collapsed,
  // and MUST snap to shapeB once shapeB becomes active!
  const follower = host.oval(0, 40, 145, 18, 18, "F59E0B");
  host.add(87, { 5: follower.id, 173: shapeB.id, 172: 1.0 });

  // Timeline switches Solo: 0..20 nestedA, 20..40 shapeB, 40..60 nestedA (resumes frozen clock!)
  addIdClip(host, "Switch", 60, [
    [solo, 296, [[0, nestedA], [20, shapeB.id], [40, nestedA]]],
  ]);

  // State machine with a click listener on collapsed-when-inactive shapeB
  host.add(53, { 4: "SM" });
  host.add(59, { 4: "Clicked", 141: 0 });
  host.add(57, { 4: "Layer" });
  host.add(63, {});
  host.add(65, { 151: 1, 158: 0 });
  host.add(61, { 149: 0 });
  // Listener on shapeB (click=6 -> sets Clicked=1)
  host.add(114, { 224: shapeB.id, 225: 6 });
  host.add(117, { 227: 0, 228: 1 });

  const bytes = packBytes([host, spinner]);
  validPixels(
    await compare(bytes, {
      board: 0,
      machine: 0,
      steps: [
        { dt: 0 },
        { dt: 0.2 }, // nestedA active, spinning
        { dt: 0.25 }, // t=0.45: shapeB active, nestedA frozen! follower snaps to shapeB!
        { dt: 0.2 }, // t=0.65: still shapeB, nestedA stays frozen
        { dt: 0.15 }, // t=0.80: nestedA active again, resumes from frozen angle!
        { dt: 0.15 },
      ],
    }),
  );

  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, -1, 0);
  const ctx = createCanvas(260, 180).getContext("2d");
  const targets = new Set([shapeB.id]);

  // At t=0: nestedA active, shapeB collapsed -> canvas hit misses shapeB, pointer does NOT fire, boneOpt collapsed!
  const p0 = m.picture(0);
  assert.equal(p0.bones.length, 0);
  assert.equal(hit(ctx, p0, targets, 190, 90), -1);
  assert.equal(m.pointer(shapeB.id, 6), false);
  assert.deepEqual(m.picture().inputs, [0]);

  // At t=0.45: shapeB active -> canvas hit finds shapeB and pointer fires!
  const p1 = m.picture(0.45);
  assert.equal(hit(ctx, p1, targets, 190, 90), shapeB.id);
  assert.equal(m.pointer(shapeB.id, 6), true);
  assert.deepEqual(m.picture().inputs, [1]);

  // Verify bone inside Solo appears only when its Solo option is active.
  const bBone = new Board("SoloBone", 160, 120);
  const sBone = bBone.add(147, { 5: 0, 296: 0 });
  const optA = bBone.rect(sBone, 40, 60, 24, 24, 2, "3B82F6");
  const optBone = bBone.add(41, { 5: sBone, 90: 80, 91: 60, 89: 40 });
  bBone.records[sBone + 1][1][296] = optA.id;
  addIdClip(bBone, "ToggleBone", 60, [
    [sBone, 296, [[0, optA.id], [30, optBone]]],
  ]);
  const mBone = new Movie(bytesOf(bBone));
  assert.deepEqual(mBone.info.boards[0].warnings, []);
  mBone.select(0, 0);
  assert.equal(mBone.picture(0, true).bones.length, 0);
  assert.equal(mBone.picture(0.6, true).bones.length, 1);
});
