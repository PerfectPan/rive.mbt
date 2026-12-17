import { supportsFeather, traceFeather } from "./feather.mjs";
import { drawText } from "./text.mjs";
import { drawArtboardSurface, drawImageNode, hitImageNode, resolveStore } from "./images.mjs";

function fitBoard(ctx, board) {
  const { width, height } = ctx.canvas;
  if (!(board?.width > 0 && board?.height > 0) || !(width > 0 && height > 0)) {
    return 0;
  }
  const scale = Math.min(width / board.width, height / board.height);
  if (!Number.isFinite(scale) || scale <= 0) return 0;
  ctx.translate((width - board.width * scale) / 2, (height - board.height * scale) / 2);
  ctx.scale(scale, scale);
  ctx.beginPath();
  ctx.rect(0, 0, board.width, board.height);
  ctx.clip();
  return scale;
}

// Paths, draw order, colors and transforms come from the MoonBit display list.
export function drawFrame(ctx, board, picture, fonts) {
  const fontMap = fonts instanceof Map ? fonts : fonts?.families;
  const scratch = [];
  const { width, height } = ctx.canvas;
  const store = resolveStore(picture);
  ctx.clearRect(0, 0, width, height);
  ctx.save();
  if (!fitBoard(ctx, board)) {
    ctx.restore();
    return;
  }
  const layers = [];
  function render(ctx, draws, depth) {
    const view = supportsFeather(ctx) ? ctx.getTransform() : null;
    const textHelpers = { selectPaint, paintPath, blendModes, view, scratch };
    for (const shape of draws) {
      ctx.save();
      for (const mask of shape.masks) {
        trace(ctx, mask.paths);
        ctx.clip(mask.evenodd ? "evenodd" : "nonzero");
      }
      if (shape.surface || shape.text || shape.image) applyMatrix(ctx, shape.transform);
      if (shape.surface) {
        drawArtboardSurface(ctx, shape, blendModes, layers, depth, render);
      } else if (shape.text) {
        drawText(ctx, shape, textHelpers, fontMap);
      } else if (shape.image) {
        drawImageNode(ctx, shape, store, blendModes);
      } else {
        const multiple = shape.paints.length > 1;
        for (const p of shape.paints) {
          if (multiple) ctx.save();
          applyMatrix(ctx, p.stroke_transform ?? shape.transform);
          const paths = p.paths ?? shape.paths;
          if (p.feather) {
            traceFeather(ctx, p, view, paths, append => trace(ctx, paths, append));
          } else {
            trace(ctx, paths);
          }
          paintPath(ctx, p, shape.opacity * p.opacity);
          if (multiple) ctx.restore();
        }
      }
      ctx.restore();
    }
  }
  render(ctx, picture.draws, 0);
  ctx.restore();
}

// Optional debug overlay drawn separately from the formal render pass so
// hiding bones leaves the frame pixels, thumbnails and hit testing untouched.
export function drawBones(ctx, board, bones) {
  if (!bones?.length) return;
  const { width, height } = ctx.canvas;
  ctx.save();
  const scale = fitBoard(ctx, board);
  if (!scale) {
    ctx.restore();
    return;
  }
  const unit = Math.max(1, Math.min(width, height) / 520) / Math.max(scale, 1e-6);
  ctx.globalCompositeOperation = "source-over";
  ctx.globalAlpha = 1;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";

  const traceSegments = () => {
    ctx.beginPath();
    for (const b of bones) {
      if (Math.hypot(b.tip_x - b.x, b.tip_y - b.y) <= 1e-4) continue;
      ctx.moveTo(b.x, b.y);
      ctx.lineTo(b.tip_x, b.tip_y);
    }
  };
  // Dark outline + high-contrast cyan core stays legible on dark water, white and red.
  traceSegments();
  ctx.strokeStyle = "rgba(12, 18, 28, 0.92)";
  ctx.lineWidth = 4.6 * unit;
  ctx.stroke();
  ctx.strokeStyle = "#2ef2ff";
  ctx.lineWidth = 2.2 * unit;
  ctx.stroke();

  const jointR = 3.6 * unit;
  const tipR = 2.1 * unit;
  ctx.lineWidth = 1.6 * unit;
  ctx.strokeStyle = "rgba(12, 18, 28, 0.92)";
  for (const b of bones) {
    if (Math.hypot(b.tip_x - b.x, b.tip_y - b.y) > 1e-4) {
      ctx.beginPath();
      ctx.arc(b.tip_x, b.tip_y, tipR, 0, Math.PI * 2);
      ctx.fillStyle = "#2ef2ff";
      ctx.fill();
      ctx.stroke();
    }
    ctx.beginPath();
    ctx.arc(b.x, b.y, jointR, 0, Math.PI * 2);
    ctx.fillStyle = "#ffd166";
    ctx.fill();
    ctx.stroke();
  }
  ctx.restore();
}

function rgba(argb) {
  return "#" + (((argb << 8) | (argb >>> 24)) >>> 0).toString(16).padStart(8, "0");
}

function brush(ctx, paint) {
  if (!paint.axis.length) return rgba(paint.stops[0].argb);
  const [x, y, x2, y2] = paint.axis;
  const gradient = paint.radial
    ? ctx.createRadialGradient(x, y, 0, x, y, Math.hypot(x2 - x, y2 - y))
    : ctx.createLinearGradient(x, y, x2, y2);
  for (const { offset, argb } of paint.stops) gradient.addColorStop(offset, rgba(argb));
  return gradient;
}

function applyMatrix(ctx, { a, b, c, d, x, y }) {
  ctx.transform(a, b, c, d, x, y);
}

function selectPaint(ctx, paint, alpha, mode = blendModes[paint.blend] ?? "source-over", coverage = false) {
  ctx.globalCompositeOperation = mode;
  ctx.globalAlpha = alpha;
  const style = coverage ? "#000" : brush(ctx, paint);
  if (paint.width > 0) {
    ctx.strokeStyle = style;
    strokeOptions(ctx, paint);
  } else {
    ctx.fillStyle = style;
  }
}

function paintPath(ctx, paint, alpha) {
  selectPaint(ctx, paint, alpha);
  if (paint.width > 0) ctx.stroke();
  else ctx.fill(paint.evenodd ? "evenodd" : "nonzero");
}

function trace(ctx, paths, append = false) {
  if (!append) ctx.beginPath();
  for (const { segments, closed } of paths) {
    if (!segments.length) continue;
    ctx.moveTo(...segments[0]);
    for (let i = 1; i < segments.length; i++) {
      const v = segments[i];
      if (v.length === 2) ctx.lineTo(...v);
      else ctx.bezierCurveTo(...v);
    }
    if (closed) ctx.closePath();
  }
}

const blendModes = {
  12: "lighter",
  14: "screen",
  15: "overlay",
  16: "darken",
  17: "lighten",
  18: "color-dodge",
  19: "color-burn",
  20: "hard-light",
  21: "soft-light",
  22: "difference",
  23: "exclusion",
  24: "multiply",
  25: "hue",
  26: "saturation",
  27: "color",
  28: "luminosity",
};

// Pointer coordinates and draw paths must use the same artboard space.
// Ignore higher layers without listeners so decorations do not hide a button.
export function hit(ctx, picture, targets, x, y, images) {
  const store = resolveStore(picture, images);
  if (!Number.isFinite(x) || !Number.isFinite(y)) return -1;
  for (let i = picture.draws.length - 1; i >= 0; i--) {
    const shape = picture.draws[i];
    if (!targets.has(shape.id) || shape.id === 0) continue;
    if (
      !shape.masks.every((mask) => {
        trace(ctx, mask.paths);
        return ctx.isPointInPath(x, y, mask.evenodd ? "evenodd" : "nonzero");
      })
    ) continue;
    if (shape.image) {
      if (hitImageNode(shape, store, x, y)) return shape.id;
      continue;
    }
    ctx.save();
    let found = false;
    for (const paint of shape.paints) {
      const { a, b, c, d, x: tx, y: ty } = paint.stroke_transform ?? shape.transform;
      ctx.setTransform(a, b, c, d, tx, ty);
      trace(ctx, paint.paths ?? shape.paths);
      if (paint.width > 0) {
        strokeOptions(ctx, paint);
        found = ctx.isPointInStroke(x, y);
      } else found = ctx.isPointInPath(x, y, paint.evenodd ? "evenodd" : "nonzero");
      if (found) break;
    }
    ctx.restore();
    if (found) return shape.id;
  }
  return targets.has(0) ? 0 : -1;
}

function strokeOptions(ctx, paint) {
  ctx.lineWidth = paint.width;
  ctx.lineCap = ["butt", "round", "square"][paint.cap] ?? "butt";
  ctx.lineJoin = ["miter", "round", "bevel"][paint.join] ?? "miter";
  // Rive's canvas backend clips acute stroke joins sooner than Canvas2D's default.
  ctx.miterLimit = 4;
}
