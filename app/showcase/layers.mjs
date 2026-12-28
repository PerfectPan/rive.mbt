// Canvas 2D host for the Paper Lake display list produced by
// `rive/internal/showcase`. All paint semantics (kinds, gradients, colors,
// opacity, shadows, strokes, blend modes, framing focus and grain amount)
// come from the MoonBit scene core as data; this file only maps them onto
// Canvas 2D and fits the 16:9 projection into the device canvas.

const TAU = Math.PI * 2;

const clamp = (value, lo, hi) => (value < lo ? lo : value > hi ? hi : value);
const finite = (value, fallback) =>
  typeof value === "number" && Number.isFinite(value) ? value : fallback;
const round = (value) => Math.round(value * 1000) / 1000;

function css(c) {
  const r = Math.round(clamp(finite(c && c[0], 0), 0, 1) * 255);
  const g = Math.round(clamp(finite(c && c[1], 0), 0, 1) * 255);
  const b = Math.round(clamp(finite(c && c[2], 0), 0, 1) * 255);
  const a = round(clamp(finite(c && c[3], 1), 0, 1));
  return `rgba(${r}, ${g}, ${b}, ${a})`;
}

function addStops(gradient, stops) {
  if (!Array.isArray(stops)) return;
  for (const stop of stops) {
    if (!Array.isArray(stop)) continue;
    const offset = clamp(finite(Number(stop[0]), 0), 0, 1);
    gradient.addColorStop(offset, css(stop[1]));
  }
}

// Keep the sun/moon and sailboat inside a cropped viewport.
function axisShift(min, max, visibleSize) {
  const left = (1 - visibleSize) / 2;
  const right = (1 + visibleSize) / 2;
  const margin = 0.012;
  const shiftMin = left - min + margin;
  const shiftMax = right - max - margin;
  let shift = 0;
  if (shiftMin > shiftMax) shift = (min + max) / 2 - 0.5;
  else if (shiftMin > 0) shift = shiftMin;
  else if (shiftMax < 0) shift = shiftMax;
  return clamp(shift, right - 1, left);
}

function applyShadow(ctx, shadow, W, H, S) {
  if (!shadow) return;
  ctx.shadowColor = css(shadow.c);
  ctx.shadowOffsetX = finite(shadow.dx, 0) * W * S;
  ctx.shadowOffsetY = finite(shadow.dy, 0) * H * S;
  ctx.shadowBlur = Math.max(0, finite(shadow.blur, 0) * H * S);
}

function polygonPath(ctx, points, W, H) {
  ctx.beginPath();
  let started = false;
  for (const point of points) {
    if (!Array.isArray(point) || point.length < 2) continue;
    const x = finite(Number(point[0]), 0) * W;
    const y = finite(Number(point[1]), 0) * H;
    if (!started) {
      ctx.moveTo(x, y);
      started = true;
    } else ctx.lineTo(x, y);
  }
  ctx.closePath();
  return started;
}

function paintRadial(ctx, layer, paint, W, H, S) {
  const e = paint.e;
  if (!Array.isArray(e) || e.length < 4) return;
  const cx = finite(e[0], 0.5) * W;
  const cy = finite(e[1], 0.5) * H;
  const rx = Math.max(0.01, Math.abs(finite(e[2], 0.01)) * W);
  const ry = Math.max(0.01, Math.abs(finite(e[3], 0.01)) * H);
  ctx.save();
  if (layer.blend === "screen") ctx.globalCompositeOperation = "screen";
  ctx.translate(cx, cy);
  ctx.scale(rx, ry);
  const gradient = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
  addStops(gradient, paint.s);
  ctx.fillStyle = gradient;
  applyShadow(ctx, layer.shadow, W, H, S);
  ctx.beginPath();
  ctx.arc(0, 0, 1, 0, TAU);
  ctx.fill();
  ctx.restore();
}

function paintPolygon(ctx, layer, paint, W, H, S) {
  const points = layer.points;
  if (!Array.isArray(points) || points.length < 3) return;
  ctx.save();
  if (layer.blend === "screen") ctx.globalCompositeOperation = "screen";
  if (paint && paint.t === "linear") {
    const p = Array.isArray(paint.p) ? paint.p : [0, 0, 0, 1];
    const gradient = ctx.createLinearGradient(
      finite(p[0], 0) * W,
      finite(p[1], 0) * H,
      finite(p[2], 0) * W,
      finite(p[3], 1) * H,
    );
    addStops(gradient, paint.s);
    ctx.fillStyle = gradient;
  } else if (paint && paint.t === "solid") {
    ctx.fillStyle = css(paint.c);
  } else {
    ctx.fillStyle = css(layer.fill);
  }
  applyShadow(ctx, layer.shadow, W, H, S);
  if (polygonPath(ctx, points, W, H)) ctx.fill();
  ctx.restore();

  const stroke = layer.stroke;
  if (stroke && Array.isArray(stroke.c)) {
    ctx.save();
    if (layer.blend === "screen") ctx.globalCompositeOperation = "screen";
    ctx.strokeStyle = css(stroke.c);
    ctx.lineWidth = Math.max(0.5, finite(stroke.w, 0.001) * H);
    ctx.lineJoin = "round";
    ctx.lineCap = "round";
    if (polygonPath(ctx, points, W, H)) ctx.stroke();
    ctx.restore();
  }
}

const grainPatterns = new WeakMap();

function grainPattern(ctx) {
  if (typeof document === "undefined" || !document.createElement) return null;
  if (grainPatterns.has(ctx)) return grainPatterns.get(ctx);
  let pattern = null;
  try {
    const size = 128;
    const tile = document.createElement("canvas");
    tile.width = size;
    tile.height = size;
    const g = tile.getContext("2d");
    if (g) {
      const img = g.createImageData(size, size);
      let seed = 0x9e3779b9;
      const rand = () => {
        seed ^= seed << 13;
        seed ^= seed >>> 17;
        seed ^= seed << 5;
        return (seed >>> 0) / 4294967296;
      };
      for (let i = 0; i < img.data.length; i += 4) {
        const v = clamp(Math.round(128 + (rand() + rand() - 1) * 120), 0, 255);
        img.data[i] = v;
        img.data[i + 1] = v;
        img.data[i + 2] = v;
        img.data[i + 3] = 255;
      }
      g.putImageData(img, 0, 0);
      pattern = ctx.createPattern(tile, "repeat");
    }
  } catch {
    pattern = null;
  }
  grainPatterns.set(ctx, pattern);
  return pattern;
}

export function drawLayers(ctx, layers, width, height) {
  if (!ctx || typeof ctx.beginPath !== "function") return;
  const record =
    layers && !Array.isArray(layers) ? layers : { layers: Array.isArray(layers) ? layers : [] };
  const list = Array.isArray(record.layers) ? record.layers : [];
  const deviceW = Math.max(1, finite(Number(width), 1600));
  const deviceH = Math.max(1, finite(Number(height), 900));
  const projW = Math.max(1, finite(record.width, deviceW));
  const projH = Math.max(1, finite(record.height, deviceH));

  // Cover fit with the subject-aware shift supplied by the scene core.
  const S = Math.max(deviceW / projW, deviceH / projH);
  const visibleW = Math.min(1, deviceW / (projW * S));
  const visibleH = Math.min(1, deviceH / (projH * S));
  let shiftX = 0;
  let shiftY = 0;
  const focus = Array.isArray(record.focus) ? record.focus : null;
  if (focus && focus.length >= 4) {
    shiftX = axisShift(finite(focus[0], 0), finite(focus[2], 1), visibleW);
    shiftY = axisShift(finite(focus[1], 0), finite(focus[3], 1), visibleH);
  }
  const left = (1 - visibleW) / 2 - shiftX;
  const top = (1 - visibleH) / 2 - shiftY;
  const ox = -left * projW * S;
  const oy = -top * projH * S;

  const background = Array.isArray(record.background)
    ? record.background
    : [14 / 255, 26 / 255, 43 / 255];

  ctx.save();
  if (typeof ctx.setTransform === "function") ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = css([background[0], background[1], background[2], 1]);
  ctx.fillRect(0, 0, deviceW, deviceH);

  ctx.save();
  if (typeof ctx.setTransform === "function") {
    ctx.setTransform(S, 0, 0, S, ox, oy);
  }
  for (const layer of list) {
    if (!layer || typeof layer !== "object") continue;
    const paint = layer.paint;
    if (paint && paint.t === "radial") {
      paintRadial(ctx, layer, paint, projW, projH, S);
    } else {
      paintPolygon(ctx, layer, paint, projW, projH, S);
    }
  }
  ctx.restore();

  const grain = clamp(finite(record.grain, 0), 0, 0.2);
  if (grain > 0) {
    const pattern = grainPattern(ctx);
    if (pattern) {
      ctx.save();
      ctx.globalAlpha = grain;
      ctx.globalCompositeOperation = "soft-light";
      ctx.fillStyle = pattern;
      ctx.fillRect(0, 0, deviceW, deviceH);
      ctx.restore();
    }
  }
  ctx.restore();
}
