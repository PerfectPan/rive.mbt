import { compose } from "./canvas.mjs";

// Why: bind inverses and static bone worlds are folded at build time. Runtime
// specs keep raw cubic points plus only the lanes of keyed bones.

export function invert([a, b, c, d, x, y]) {
  const det = a * d - b * c;
  if (!Number.isFinite(det) || det === 0) return [1, 0, 0, 1, 0, 0];
  const inv = 1 / det;
  if (!Number.isFinite(inv)) return [1, 0, 0, 1, 0, 0];
  return [d * inv, -b * inv, -c * inv, a * inv, (c * y - d * x) * inv, (b * x - a * y) * inv];
}

export function skinned([closed, slots, points], bones, inv) {
  const mats = slots.map(([bone, bind]) => compose(bones[bone], bind));
  const resolved = new Array(points.length);
  for (let i = 0; i < points.length; i++) {
    const p = points[i];
    if (p === null) {
      resolved[i] = resolved[i - 1];
      continue;
    }
    if (p.length === 2) {
      resolved[i] = p;
      continue;
    }
    const px = p[0], py = p[1];
    let a = p[2], b = p[3], c = p[4], d = p[5], x = p[6], y = p[7];
    for (let k = 8; k < p.length; k += 2) {
      const w = p[k + 1] / 255;
      const m = mats[p[k]];
      a += m[0] * w;
      b += m[1] * w;
      c += m[2] * w;
      d += m[3] * w;
      x += m[4] * w;
      y += m[5] * w;
    }
    resolved[i] = [a * px + c * py + x, b * px + d * py + y];
  }
  const place = (p) => inv
    ? [inv[0] * p[0] + inv[2] * p[1] + inv[4], inv[1] * p[0] + inv[3] * p[1] + inv[5]]
    : [p[0], p[1]];
  const n = resolved.length / 3;
  const out = [closed];
  if (n < 2) return out;
  out.push(place(resolved[0]));
  const stop = closed ? n + 1 : n;
  for (let i = 1; i < stop; i++) {
    const prev = i - 1;
    const next = i % n;
    const prevOut = resolved[prev * 3 + 2];
    const prevPoint = resolved[prev * 3];
    const nextIn = resolved[next * 3 + 1];
    const nextPoint = resolved[next * 3];
    if (
      prevOut[0] !== prevPoint[0] || prevOut[1] !== prevPoint[1] ||
      nextIn[0] !== nextPoint[0] || nextIn[1] !== nextPoint[1]
    ) {
      const l = place(prevOut), r = place(nextIn), p = place(nextPoint);
      out.push([l[0], l[1], r[0], r[1], p[0], p[1]]);
    } else if (i < n) {
      out.push(place(nextPoint));
    }
  }
  return out;
}
