import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";

export function validPixels(results, context = {}) {
  for (const [i, sample] of results.entries()) {
    assert.ok(sample.mean < .12 && sample.fraction < .003, JSON.stringify({ ...context, i, ...sample }));
  }
}

export async function comparePixels(bytes, options) {
  validPixels(await compare(bytes, options));
}

// Compare clip zero from its initial pose, then check a fresh import before
// any selection. Some cases also probe repeated reads on that same movie.
export async function compareRigClip(bytes, ...deltas) {
  await comparePixels(bytes, { clip: 0, steps: [{}, ...deltas.map(dt => ({ dt }))] });
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
  return movie;
}

// Pack up to 4 byte lanes into a uint32 matching Rive Weight/CubicWeight encoding.
export function pack(a = 0, b = 0, c = 0, d = 0) {
  return ((a & 0xff) | ((b & 0xff) << 8) | ((c & 0xff) << 16) | ((d & 0xff) << 24)) >>> 0;
}

export function mat(x = 0, y = 0, rot = 0, sx = 1, sy = 1) {
  const c = Math.cos(rot), s = Math.sin(rot);
  return [c * sx, s * sx, -s * sy, c * sy, x, y];
}

export function mul(m, n) {
  return [
    m[0] * n[0] + m[2] * n[1],
    m[1] * n[0] + m[3] * n[1],
    m[0] * n[2] + m[2] * n[3],
    m[1] * n[2] + m[3] * n[3],
    m[0] * n[4] + m[2] * n[5] + m[4],
    m[1] * n[4] + m[3] * n[5] + m[5],
  ];
}

// Mirror clip_test.cpp::contourWindings in y-down screen space: 1 clockwise, -1 counter-clockwise.
export function contourWindings(contours) {
  const windings = [];
  for (const c of contours) {
    const pts = c.segments.map((seg) =>
      seg.length === 6 ? [seg[4], seg[5]] : [seg[0], seg[1]],
    );
    if (pts.length > 2) {
      let area = 0;
      for (let i = 0; i < pts.length; i++) {
        const a = pts[i];
        const b = pts[(i + 1) % pts.length];
        area += a[0] * b[1] - b[0] * a[1];
      }
      windings.push(area > 0 ? 1 : -1);
    }
  }
  return windings;
}

// Rive property keys order xx, yx, xy, yy, tx, ty while Mat2D stores [xx, xy, yx, yy, tx, ty].
export function skinProps(parent, m) {
  return { 5: parent, 104: m[0], 105: m[2], 106: m[1], 107: m[3], 108: m[4], 109: m[5] };
}

export function tendonProps(skin, boneId, m) {
  return { 5: skin, 95: boneId, 96: m[0], 97: m[2], 98: m[1], 99: m[3], 100: m[4], 101: m[5] };
}
