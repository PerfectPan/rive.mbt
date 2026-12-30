const channel = (pose, value) => typeof value === "number" ? value : pose[value[0]];

function polar(point, angle, distance) {
  return {
    x: point.x + Math.cos(angle) * distance,
    y: point.y + Math.sin(angle) * distance,
  };
}

function between(end, start) {
  return { x: end.x - start.x, y: end.y - start.y };
}

function plus(point, vector, length) {
  return { x: point.x + vector.x * length, y: point.y + vector.y * length };
}

function turn(point, center, angle) {
  const x = point.x - center.x, y = point.y - center.y;
  const c = Math.cos(angle), s = Math.sin(angle);
  return { x: center.x + x * c - y * s, y: center.y + x * s + y * c };
}

function straight(point, radius) {
  return { p: point, incoming: point, outgoing: point, radius };
}

function cubic(point, incoming, outgoing) {
  return { p: point, incoming, outgoing, radius: 0 };
}

function rounded(source) {
  if (source.length < 2 || !source.some(v => v.radius !== 0)) return source;
  const out = [], n = source.length;
  for (let i = 0; i < n; i++) {
    const v = source[i];
    if (v.radius === 0) {
      out.push(v);
      continue;
    }
    const left = between(source[(i + n - 1) % n].outgoing, v.p);
    const right = between(source[(i + 1) % n].incoming, v.p);
    const l = Math.sqrt(left.x * left.x + left.y * left.y);
    const r = Math.sqrt(right.x * right.x + right.y * right.y);
    const radius = Math.min(Math.abs(v.radius), l / 2, r / 2);
    if (radius < 0.000000001) {
      out.push(v);
      continue;
    }
    const dot = left.x * right.x + left.y * right.y;
    const cross = left.x * right.y - left.y * right.x;
    const angle = Math.abs(Math.atan2(cross, dot));
    const factor = angle < Math.PI / 2
      ? 1 + Math.cos(angle)
      : 2 - Math.sin(angle);
    const inset = radius -
      Math.min(radius, 4 / 3 * Math.tan(angle / 4) * radius * factor);
    const enter = plus(v.p, left, radius / l);
    const exit = plus(v.p, right, radius / r);
    const c1 = plus(v.p, left, inset / l);
    const c2 = plus(v.p, right, inset / r);
    const direction = v.radius < 0 ? Math.atan2(cross, -dot) : 0;
    out.push(cubic(enter, enter, turn(c1, enter, direction)));
    out.push(cubic(exit, turn(c2, exit, -direction), exit));
  }
  return out;
}

function contour(vertices, closed, m) {
  const segments = [];
  if (vertices.length > 0) {
    const apply = point => [
      m[0] * point.x + m[2] * point.y + m[4],
      m[1] * point.x + m[3] * point.y + m[5],
    ];
    const start = apply(vertices[0].p);
    segments.push([start[0], start[1]]);
    const n = vertices.length;
    const stop = closed ? n + 1 : n;
    for (let i = 1; i < stop; i++) {
      const previous = vertices[i - 1], next = vertices[i % n];
      const point = apply(next.p);
      const handles = previous.outgoing.x !== previous.p.x ||
        previous.outgoing.y !== previous.p.y ||
        next.incoming.x !== next.p.x ||
        next.incoming.y !== next.p.y;
      if (handles) {
        const left = apply(previous.outgoing), right = apply(next.incoming);
        segments.push([left[0], left[1], right[0], right[1], point[0], point[1]]);
      } else if (i < n) {
        segments.push([point[0], point[1]]);
      }
    }
  }
  return [closed ? 1 : 0, ...segments];
}

export function points(pose, spec) {
  const vertices = spec[2].map(v => {
    const kind = v[0];
    const p = { x: channel(pose, v[1]), y: channel(pose, v[2]) };
    if (kind === 6) {
      return cubic(
        p,
        polar(p, channel(pose, v[3]), channel(pose, v[4])),
        polar(p, channel(pose, v[5]), channel(pose, v[6])),
      );
    }
    if (kind === 34) {
      const angle = channel(pose, v[3]);
      return cubic(
        p,
        polar(p, angle, -channel(pose, v[4])),
        polar(p, angle, channel(pose, v[5])),
      );
    }
    if (kind === 35) {
      const angle = channel(pose, v[3]), distance = channel(pose, v[4]);
      return cubic(p, polar(p, angle, -distance), polar(p, angle, distance));
    }
    return straight(p, v[3]);
  });
  return contour(rounded(vertices), Boolean(spec[0]), spec[1]);
}
