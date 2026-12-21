import { createScratchCanvas, MAX_SCRATCH_DIM } from "./scratch.mjs";

// Why: the upstream Gaussian reaches three standard deviations in either
// direction. Canvas takes one deviation in device pixels. Bound both the
// radius sent to the host and the extra area reserved for a text layer.
const MAX_SIGMA = 256;

export function supportsFeather(ctx) {
  return typeof ctx.getTransform === "function" && typeof ctx.filter === "string";
}

function finite(value) {
  return Number.isFinite(value) ? value : 0;
}

function parameters(ctx, paint, view) {
  if (!view) return null;
  const m = ctx.getTransform();
  const det = m.a * m.d - m.b * m.c;
  if (!Number.isFinite(det) || det === 0) return null;
  const { strength, offset_x, offset_y, local_offset, inner } = paint.feather;
  const basis = local_offset ? m : view;
  const ox = finite(offset_x), oy = finite(offset_y);
  const dx = basis.a * ox + basis.c * oy;
  const dy = basis.b * ox + basis.d * oy;
  // Canvas blurs isotropically. Use the largest singular value, including
  // nested shear, to preserve the wider edge.
  const scale = (Math.hypot(m.a + m.d, m.b - m.c) + Math.hypot(m.a - m.d, m.b + m.c)) / 2;
  const sigma = Math.min(MAX_SIGMA, Math.max(0, finite(strength)) * scale / 2);
  const x = (m.d * dx - m.c * dy) / det;
  const y = (m.a * dy - m.b * dx) / det;
  if (!(scale > 0) || ![x, y, scale, sigma].every(Number.isFinite)) return null;
  return { m, x, y, dx, dy, sigma, scale, narrow: Math.abs(det) / scale, inner: inner && !paint.width };
}

// Control points bound a cubic, so curves are over-estimated but never clipped.
function pathBounds(paths) {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const outline of paths) {
    for (const v of outline.segments ?? outline) {
      for (let i = 0; i + 1 < v.length; i += 2) {
        const x = v[i], y = v[i + 1];
        if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
        x0 = Math.min(x0, x);
        y0 = Math.min(y0, y);
        x1 = Math.max(x1, x);
        y1 = Math.max(y1, y);
      }
    }
  }
  return [x0, y0, x1, y1];
}

// A single Canvas path can feather directly. The caller saves the context
// for this paint. trace(true) appends to the current path without clearing it.
export function traceFeather(ctx, paint, view, paths, trace) {
  const fx = parameters(ctx, paint, view);
  const bounds = pathBounds(paths);
  if (!fx || !bounds.every(Number.isFinite)) {
    trace(false);
    return;
  }
  const [left, top, right, bottom] = bounds;
  if (fx.inner) {
    // Why: Rive clips to the original outline before applying the paint's
    // fill rule. Winding the outer box backwards is equivalent to reversing
    // every curve in the translated path, for both nonzero and even-odd fills.
    trace(false);
    ctx.clip();
    const pad = 3 * fx.sigma / fx.scale;
    ctx.beginPath();
    ctx.rect(right + pad, top - pad, left - right - 2 * pad, bottom - top + 2 * pad);
    ctx.save();
    ctx.translate(fx.x, fx.y);
    trace(true);
    ctx.restore();
  } else {
    ctx.translate(fx.x, fx.y);
    if (fx.sigma >= 0.1 && fx.narrow > 1e-12) {
      // Why: some hosts blur the whole clip for each paint. Limit the
      // work to the path, the miter limit, filter spread and antialiasing.
      const pad = (3 * fx.sigma + 2) / fx.narrow + 2 * (paint.width || 0);
      ctx.beginPath();
      ctx.rect(left - pad, top - pad, right - left + 2 * pad, bottom - top + 2 * pad);
      ctx.clip();
    }
    trace(false);
  }
  if (fx.sigma >= 0.1) ctx.filter = `blur(${fx.sigma}px)`;
}

function textLayer(ctx, layers, index, w, h) {
  const canvas = layers[index] ??= createScratchCanvas(ctx, w, h);
  if (!canvas) return null;
  if (canvas.width < w) canvas.width = w;
  if (canvas.height < h) canvas.height = h;
  const layer = canvas.getContext?.("2d");
  if (!layer) return null;
  layer.setTransform(1, 0, 0, 1, 0, 0);
  layer.clearRect(0, 0, w, h);
  return layer;
}

// Why: Canvas exposes no glyph outline. Composite all of a style's glyphs
// before blurring, including any overlap and per-character opacity.
export function softenText(ctx, helpers, paint, bounds, opacity, draw) {
  if (!(opacity > 0)) return true;
  const fx = parameters(ctx, paint, helpers.view);
  if (!fx) return false;
  const { m, inner, sigma, scale } = fx;
  const [x0, y0, x1, y1] = bounds;
  const dx = inner ? 0 : fx.dx, dy = inner ? 0 : fx.dy;
  const cx = m.a * (x0 + x1) / 2 + m.c * (y0 + y1) / 2 + m.e;
  const cy = m.b * (x0 + x1) / 2 + m.d * (y0 + y1) / 2 + m.f;
  const rx = (Math.abs(m.a) * (x1 - x0) + Math.abs(m.c) * (y1 - y0)) / 2 + 2 * (paint.width || 0) * scale;
  const ry = (Math.abs(m.b) * (x1 - x0) + Math.abs(m.d) * (y1 - y0)) / 2 + 2 * (paint.width || 0) * scale;
  const pad = Math.ceil(3 * sigma) + 2;
  const x = Math.floor(Math.max(cx - rx, -dx) - pad);
  const y = Math.floor(Math.max(cy - ry, -dy) - pad);
  const width = Math.ceil(Math.min(cx + rx, ctx.canvas.width - dx) + pad) - x;
  const height = Math.ceil(Math.min(cy + ry, ctx.canvas.height - dy) + pad) - y;
  if (![x, y, width, height].every(Number.isFinite)) return false;
  if (width <= 0 || height <= 0) return true;
  const ratio = Math.min(1, MAX_SCRATCH_DIM / Math.max(width, height));
  const w = Math.min(MAX_SCRATCH_DIM, Math.ceil(width * ratio));
  const h = Math.min(MAX_SCRATCH_DIM, Math.ceil(height * ratio));
  const layer = textLayer(ctx, helpers.scratch, 0, w, h);
  if (!layer) return false;
  function ink(target, mask) {
    target.save();
    target.scale(w / width, h / height);
    target.transform(m.a, m.b, m.c, m.d, m.e - x, m.f - y);
    if (mask) target.translate(fx.x, fx.y);
    target.textBaseline = "alphabetic";
    target.textAlign = "left";
    draw(target, 1, "source-over", mask);
    target.restore();
  }
  ink(layer, false);
  if (inner) {
    const cover = textLayer(ctx, helpers.scratch, 1, w, h);
    if (!cover) return false;
    ink(cover, true);
    layer.save();
    layer.globalCompositeOperation = "destination-out";
    if (sigma * ratio >= 0.1) layer.filter = `blur(${sigma * ratio}px)`;
    layer.drawImage(cover.canvas, 0, 0, w, h, 0, 0, w, h);
    layer.restore();
  }
  ctx.save();
  ctx.setTransform(1, 0, 0, 1, x + dx, y + dy);
  ctx.beginPath();
  ctx.rect(0, 0, width, height);
  ctx.clip();
  ctx.globalCompositeOperation = helpers.blendModes[paint.blend] ?? "source-over";
  ctx.globalAlpha = opacity;
  if (!inner && sigma >= 0.1) ctx.filter = `blur(${sigma}px)`;
  ctx.drawImage(layer.canvas, 0, 0, w, h, 0, 0, width, height);
  ctx.restore();
  return true;
}
