// Why: pointer events may arrive before the first draw, with no hit-test canvas.
export function flatten(paths) {
  return paths.map(path => {
    const out = [path[1]];
    for (const segment of path.slice(2)) {
      if (segment.length === 2) {
        out.push(segment);
        continue;
      }
      const [x0, y0] = out.at(-1);
      const [x1, y1, x2, y2, x3, y3] = segment;
      const second = Math.sqrt(Math.max(
        (x0 - 2 * x1 + x2) ** 2 + (y0 - 2 * y1 + y2) ** 2,
        (x1 - 2 * x2 + x3) ** 2 + (y1 - 2 * y2 + y3) ** 2,
      ));
      const n = Math.max(12, Math.min(100, Math.ceil(Math.sqrt(second * 12))));
      for (let i = 1; i <= n; i++) {
        const t = i / n, r = 1 - t;
        const a = r * r * r, b = 3 * r * r * t, c = 3 * r * t * t, d = t * t * t;
        out.push([a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3]);
      }
    }
    return out;
  });
}

export function box([a, b, c, d, x, y], points) {
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  for (let i = 0; i < points.length; i += 2) {
    const u = points[i], v = points[i + 1];
    const px = a * u + c * v + x, py = b * u + d * v + y;
    if (px < left) left = px;
    if (px > right) right = px;
    if (py < top) top = py;
    if (py > bottom) bottom = py;
  }
  return right > left && bottom > top ? [left, top, right - left, bottom - top] : [x, y, 0, 0];
}

export function hit(paths, [a, b, c, d, x, y], u, v, evenodd, [left, top, right, bottom]) {
  const det = a * d - c * b;
  if (!Number.isFinite(det) || Math.abs(det) < 1e-12) return false;
  const inv = 1 / det;
  const px = d * inv * u - c * inv * v + (c * y - d * x) * inv;
  const py = -b * inv * u + a * inv * v + (b * x - a * y) * inv;
  if (px < left || px > right || py < top || py > bottom) return false;
  let winding = 0;
  for (const points of paths) {
    const [x0, y0] = points[0];
    const axis = points.find(([x, y]) => x !== x0 || y !== y0);
    if (!axis || !points.some(([x, y]) => Math.abs((axis[0] - x0) * (y - y0) - (axis[1] - y0) * (x - x0)) > 1e-9)) {
      continue;
    }
    let [ax, ay] = points.at(-1);
    for (const [bx, by] of points) {
      const dx = bx - ax, dy = by - ay;
      const len = dx * dx + dy * dy;
      const t = len <= 1e-12 ? 0 : Math.min(1, Math.max(0, ((px - ax) * dx + (py - ay) * dy) / len));
      if ((ax + t * dx - px) ** 2 + (ay + t * dy - py) ** 2 <= 1e-9) return true;
      const side = dx * (py - ay) - (px - ax) * dy;
      if (ay <= py && by > py && side > 0) winding++;
      if (ay > py && by <= py && side < 0) winding--;
      ax = bx;
      ay = by;
    }
  }
  return evenodd ? winding % 2 !== 0 : winding !== 0;
}
