export function matrix(x, y, angle, sx, sy) {
  const c = Math.cos(angle), s = Math.sin(angle);
  return [c * sx, s * sx, -s * sy, c * sy, x, y];
}

export function compose([a, b, c, d, x, y], [e, f, g, h, u, v]) {
  return [a * e + c * f, b * e + d * f, a * g + c * h, b * g + d * h,
    a * u + c * v + x, b * u + d * v + y];
}

function rgba(argb) {
  return "#" + (((argb << 8) | (argb >>> 24)) >>> 0).toString(16).padStart(8, "0");
}

export function gradient(ctx, [x, y, u, v], radial, stops) {
  const brush = radial
    ? ctx.createRadialGradient(x, y, 0, x, y, Math.hypot(u - x, v - y))
    : ctx.createLinearGradient(x, y, u, v);
  for (let i = 0; i < stops.length; i += 2) brush.addColorStop(stops[i], rgba(stops[i + 1]));
  return brush;
}

export function contain(ctx, w, h, draw) {
  const { width, height } = ctx.canvas;
  ctx.clearRect(0, 0, width, height);
  const factor = Math.min(width / w, height / h);
  if (!(factor > 0 && Number.isFinite(factor))) return;
  ctx.save();
  try {
    ctx.translate((width - w * factor) / 2, (height - h * factor) / 2);
    ctx.scale(factor, factor);
    ctx.beginPath();
    ctx.rect(0, 0, w, h);
    ctx.clip();
    draw(ctx);
  } finally {
    ctx.restore();
  }
}

function trace(ctx, paths) {
  ctx.beginPath();
  for (const path of paths) {
    ctx.moveTo(...path[1]);
    for (let i = 2; i < path.length; i++) {
      const p = path[i];
      if (p.length === 2) ctx.lineTo(...p);
      else ctx.bezierCurveTo(...p);
    }
    if (path[0]) ctx.closePath();
  }
}

export function masked(ctx, paths, evenodd, draw) {
  ctx.save();
  try {
    trace(ctx, paths);
    ctx.clip(evenodd ? "evenodd" : "nonzero");
    draw();
  } finally {
    ctx.restore();
  }
}

export function clipRect(ctx, [a, b, c, d, x, y], left, top, width, height) {
  const right = left + width, bottom = top + height;
  const points = [[left, top], [right, top], [right, bottom], [left, bottom]]
    .map(([u, v]) => [a * u + c * v + x, b * u + d * v + y]);
  ctx.beginPath();
  ctx.moveTo(...points[0]);
  ctx.lineTo(...points[1]);
  ctx.lineTo(...points[2]);
  ctx.lineTo(...points[3]);
  ctx.closePath();
  ctx.clip();
}

export function paint(ctx, transform, paths, alpha, brush, stroke, rule, mode) {
  if (!(alpha > 0)) return;
  ctx.save();
  try {
    ctx.transform(...transform);
    trace(ctx, paths);
    ctx.globalAlpha = alpha;
    ctx.globalCompositeOperation = mode || "source-over";
    const style = typeof brush === "number" ? rgba(brush) : brush(ctx);
    if (stroke) {
      ctx.strokeStyle = style;
      [ctx.lineWidth, ctx.lineCap, ctx.lineJoin] = stroke;
      ctx.miterLimit = 4;
      ctx.stroke();
    } else {
      ctx.fillStyle = style;
      ctx.fill(rule || "nonzero");
    }
  } finally {
    ctx.restore();
  }
}

export function trim([[, a, b]], end) {
  const dx = b[0] - a[0], dy = b[1] - a[1];
  const length = Math.sqrt(dx * dx + dy * dy);
  const distance = end * length;
  if (distance <= 1e-9) return [];
  const t = distance / length;
  const point = distance >= length - 1e-9 ? b : [a[0] + dx * t, a[1] + dy * t];
  return [[0, a, point]];
}
