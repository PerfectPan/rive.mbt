// Text style backgrounds (TextStyleBackground, 1069) and decorations
// (TextStyleDecoration, 207) for Canvas2D rendering in web/text.mjs.

import { adornmentPlacement, modifierParts, pivotTransform } from "./text-modifier.mjs";

const FALLBACK_FRAC = 1 / 18;
// Why: Rive rounds orthogonal corners with a quarter-circle cubic.
const KAPPA_90 = (4 / 3) * (Math.SQRT2 - 1);
const COORD_EPS = 1e-4;

const DIR_RIGHT = 0;
const DIR_DOWN = 1;
const DIR_LEFT = 2;
const DIR_UP = 3;

/**
 * Parse OpenType underline and strikeout metrics from embedded SFNT bytes
 * (`head`, `post`, `OS/2`), matching `read_decoration_metrics` in font_hb.cpp.
 * Returns normalized em fractions (y-down, top of stroke) or null for non-SFNT bytes.
 */
export function readDecorationMetrics(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength < 12) return null;
  const len = bytes.byteLength;
  const view = new DataView(bytes.buffer, bytes.byteOffset, len);
  const u16 = (at) => (at >= 0 && at + 2 <= len ? view.getUint16(at, false) : -1);
  const i16 = (at) => (at >= 0 && at + 2 <= len ? view.getInt16(at, false) : 0);
  const u32 = (at) => (at >= 0 && at + 4 <= len ? view.getUint32(at, false) : -1);

  let base = 0;
  // Why: the preview registers the first face in a TrueType collection.
  if (u32(0) === 0x74746366) {
    if (len < 16 || u32(8) < 1) return null;
    base = u32(12);
    if (base < 0 || base + 12 > len) return null;
  }
  const sig = u32(base);
  if (sig !== 0x00010000 && sig !== 0x74727565 && sig !== 0x4f54544f) {
    return null;
  }
  const numTables = u16(base + 4);
  if (numTables < 1 || base + 12 + numTables * 16 > len) return null;

  let headOff = -1, headLen = 0;
  let postOff = -1, postLen = 0;
  let os2Off = -1, os2Len = 0;
  for (let i = 0; i < numTables; i++) {
    const rec = base + 12 + i * 16;
    const tag = u32(rec);
    const off = u32(rec + 8);
    const tlen = u32(rec + 12);
    if (off < 0 || tlen < 0 || off + tlen > len) continue;
    if (tag === 0x68656164) { headOff = off; headLen = tlen; }      // 'head'
    else if (tag === 0x706f7374) { postOff = off; postLen = tlen; } // 'post'
    else if (tag === 0x4f532f32) { os2Off = off; os2Len = tlen; }   // 'OS/2'
  }
  if (headOff < 0 || headLen < 20) return null;
  const upem = u16(headOff + 18);
  if (!(upem > 0)) return null;
  const invUpem = 1 / upem;

  const out = {};
  if (postOff >= 0 && postLen >= 12) {
    const pos = i16(postOff + 8);
    const thick = i16(postOff + 10);
    if (thick > 0) {
      out.underlinePosition = -pos * invUpem;
      out.underlineThickness = thick * invUpem;
    }
  }
  if (os2Off >= 0 && os2Len >= 30) {
    const thick = i16(os2Off + 26);
    const pos = i16(os2Off + 28);
    if (thick > 0) {
      out.strikeoutPosition = -pos * invUpem;
      out.strikeoutThickness = thick * invUpem;
    }
  }
  return out;
}

function snapCoordinateList(values) {
  values.sort((a, b) => a - b);
  const uniq = [];
  for (const v of values) {
    if (uniq.length === 0 || v - uniq[uniq.length - 1] > COORD_EPS) {
      uniq.push(v);
    }
  }
  return uniq;
}

function findSnappedIndex(uniq, value) {
  let lo = 0;
  let hi = uniq.length - 1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (Math.abs(uniq[mid] - value) <= COORD_EPS) return mid;
    if (uniq[mid] < value) lo = mid + 1;
    else hi = mid - 1;
  }
  const idx = Math.min(Math.max(lo, 0), uniq.length - 1);
  if (idx > 0 && Math.abs(uniq[idx - 1] - value) < Math.abs(uniq[idx] - value)) {
    return idx - 1;
  }
  return idx;
}

function unionIntervals(list) {
  if (list.length <= 1) return list;
  list.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const out = [list[0]];
  for (let i = 1; i < list.length; i++) {
    const prev = out[out.length - 1];
    const cur = list[i];
    if (cur[0] <= prev[1]) {
      if (cur[1] > prev[1]) prev[1] = cur[1];
    } else {
      out.push(cur);
    }
  }
  return out;
}

// Compute sorted interval difference A \ B on half-open integer index intervals.
function diffIntervals(a, b) {
  if (a.length === 0) return [];
  if (b.length === 0) return a;
  const out = [];
  let bi = 0;
  for (const [start0, end] of a) {
    let cur = start0;
    while (bi < b.length && b[bi][1] <= cur) bi++;
    let j = bi;
    while (j < b.length && b[j][0] < end) {
      if (b[j][0] > cur) out.push([cur, b[j][0]]);
      if (b[j][1] > cur) cur = b[j][1];
      if (cur >= end) break;
      j++;
    }
    if (cur < end) out.push([cur, end]);
  }
  return out;
}

function simplifyOrthogonalContour(points) {
  const n = points.length;
  if (n < 3) return [];
  const out = [];
  for (let i = 0; i < n; i++) {
    const prev = points[(i + n - 1) % n];
    const cur = points[i];
    const next = points[(i + 1) % n];
    const sameX = prev[0] === cur[0] && cur[0] === next[0];
    const sameY = prev[1] === cur[1] && cur[1] === next[1];
    if (!sameX && !sameY) out.push(cur);
  }
  return out.length >= 3 ? out : [];
}

/**
 * Merge axis-aligned rectangles `[x0, y0, x1, y1]` into simplified orthogonal
 * polygon contours in O((n + k) log n) using start/end sweep events. Outer
 * contours wind clockwise and holes counter-clockwise in y-down coordinates.
 */
export function mergeRectsToContours(rawRects) {
  const rects = [];
  for (const r of rawRects) {
    if (!r) continue;
    const [x0, y0, x1, y1] = r;
    if (
      Number.isFinite(x0) && Number.isFinite(y0) &&
      Number.isFinite(x1) && Number.isFinite(y1) &&
      x1 - x0 > COORD_EPS && y1 - y0 > COORD_EPS
    ) {
      rects.push([x0, y0, x1, y1]);
    }
  }
  if (rects.length === 0) return [];
  if (rects.length === 1) {
    const [x0, y0, x1, y1] = rects[0];
    return [[[x0, y0], [x1, y0], [x1, y1], [x0, y1]]];
  }

  // Why: disjoint lines need no shared boundary calculation.
  let verticallyDisjoint = true;
  for (let i = 1; i < rects.length; i++) {
    if (rects[i][1] <= rects[i - 1][3] + COORD_EPS) {
      verticallyDisjoint = false;
      break;
    }
  }
  if (verticallyDisjoint) {
    return rects.map(([x0, y0, x1, y1]) => [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]);
  }

  const rawX = new Array(rects.length * 2);
  const rawY = new Array(rects.length * 2);
  for (let i = 0; i < rects.length; i++) {
    const [x0, y0, x1, y1] = rects[i];
    rawX[i * 2] = x0;
    rawX[i * 2 + 1] = x1;
    rawY[i * 2] = y0;
    rawY[i * 2 + 1] = y1;
  }
  const xs = snapCoordinateList(rawX);
  const ys = snapCoordinateList(rawY);
  const nx = xs.length;
  const ny = ys.length;
  if (nx < 2 || ny < 2) return [];

  // Bucket snapped rectangles by start/end y-strip so each strip only updates
  // rectangles that enter or leave at that y, avoiding O(N^2) scans.
  const starts = new Array(ny);
  const ends = new Array(ny);
  const spanX0 = [];
  const spanX1 = [];
  for (let i = 0; i < rects.length; i++) {
    const [x0, y0, x1, y1] = rects[i];
    const ix0 = findSnappedIndex(xs, x0);
    const ix1 = findSnappedIndex(xs, x1);
    const iy0 = findSnappedIndex(ys, y0);
    const iy1 = findSnappedIndex(ys, y1);
    if (ix1 > ix0 && iy1 > iy0) {
      const id = spanX0.length;
      spanX0.push(ix0);
      spanX1.push(ix1);
      if (!starts[iy0]) starts[iy0] = [id];
      else starts[iy0].push(id);
      if (!ends[iy1]) ends[iy1] = [id];
      else ends[iy1].push(id);
    }
  }
  if (spanX0.length === 0) return [];

  // Why: keeping the filled region on the right gives holes the opposite winding.
  const outgoing = new Map();
  let totalEdges = 0;
  const addEdge = (x0, y0, x1, y1, dir) => {
    const key = y0 * nx + x0;
    const edge = { x0, y0, x1, y1, dir, used: false };
    const existing = outgoing.get(key);
    if (!existing) {
      outgoing.set(key, edge);
    } else if (Array.isArray(existing)) {
      existing.push(edge);
    } else {
      outgoing.set(key, [existing, edge]);
    }
    totalEdges++;
  };

  const activeIds = new Set();
  let prevUnion = [];
  const numStrips = ny - 1;
  for (let sy = 0; sy <= numStrips; sy++) {
    const leaving = ends[sy];
    if (leaving) {
      for (let i = 0; i < leaving.length; i++) activeIds.delete(leaving[i]);
    }
    const entering = starts[sy];
    if (entering) {
      for (let i = 0; i < entering.length; i++) activeIds.add(entering[i]);
    }

    let currUnion = [];
    if (sy < numStrips && activeIds.size > 0) {
      if (activeIds.size === 1) {
        const id = activeIds.values().next().value;
        currUnion = [[spanX0[id], spanX1[id]]];
      } else {
        const active = [];
        for (const id of activeIds) active.push([spanX0[id], spanX1[id]]);
        currUnion = unionIntervals(active);
      }
    }

    // Horizontal boundary edges along y = sy.
    for (const [a, b] of diffIntervals(currUnion, prevUnion)) {
      addEdge(a, sy, b, sy, DIR_RIGHT);
    }
    for (const [a, b] of diffIntervals(prevUnion, currUnion)) {
      addEdge(b, sy, a, sy, DIR_LEFT);
    }

    // Vertical boundary edges spanning [sy, sy + 1].
    for (const [a, b] of currUnion) {
      addEdge(a, sy + 1, a, sy, DIR_UP);
      addEdge(b, sy, b, sy + 1, DIR_DOWN);
    }
    prevUnion = currUnion;
  }

  // Why: turning right at a shared corner keeps diagonal contours separate.
  const contours = [];
  let visited = 0;
  const traceFrom = (startEdge) => {
    const pts = [];
    let edge = startEdge;
    let steps = 0;
    while (edge && !edge.used && steps <= totalEdges) {
      edge.used = true;
      visited++;
      steps++;
      pts.push([xs[edge.x0], ys[edge.y0]]);
      const nextKey = edge.y1 * nx + edge.x1;
      const cand = outgoing.get(nextKey);
      if (!cand) break;
      if (!Array.isArray(cand)) {
        edge = cand.used ? null : cand;
      } else {
        const preferredDir = (edge.dir + 1) & 3;
        let nextEdge = null;
        for (let i = 0; i < cand.length; i++) {
          const e = cand[i];
          if (e.used) continue;
          if (e.dir === preferredDir) {
            nextEdge = e;
            break;
          }
          if (!nextEdge) nextEdge = e;
        }
        edge = nextEdge;
      }
    }
    const simplified = simplifyOrthogonalContour(pts);
    if (simplified.length >= 3) contours.push(simplified);
  };

  for (const entry of outgoing.values()) {
    if (Array.isArray(entry)) {
      for (let i = 0; i < entry.length; i++) {
        if (!entry[i].used) traceFrom(entry[i]);
      }
    } else if (!entry.used) {
      traceFrom(entry);
    }
    if (visited >= totalEdges) break;
  }
  return contours;
}

/**
 * Trace orthogonal contours into a Canvas2D path with optional corner rounding
 * clamped to half the shorter incident edge, matching TextSelectionPath.
 */
export function traceRoundedContours(ctx, contours, radius) {
  ctx.beginPath();
  const r = Number.isFinite(radius) && radius > 0 ? radius : 0;
  for (const contour of contours) {
    const n = contour.length;
    if (n < 3) continue;
    if (r === 0) {
      ctx.moveTo(contour[0][0], contour[0][1]);
      for (let i = 1; i < n; i++) {
        ctx.lineTo(contour[i][0], contour[i][1]);
      }
      ctx.closePath();
      continue;
    }
    for (let i = 0; i < n; i++) {
      const prev = contour[(i + n - 1) % n];
      const pos = contour[i];
      const next = contour[(i + 1) % n];
      const px = prev[0] - pos[0];
      const py = prev[1] - pos[1];
      const prevLen = Math.hypot(px, py);
      const nx = next[0] - pos[0];
      const ny = next[1] - pos[1];
      const nextLen = Math.hypot(nx, ny);
      if (!(prevLen > 0 && nextLen > 0)) continue;
      const ux = px / prevLen;
      const uy = py / prevLen;
      const vx = nx / nextLen;
      const vy = ny / nextLen;
      const renderR = Math.min(prevLen * 0.5, nextLen * 0.5, r);
      const ctrlOffset = renderR - KAPPA_90 * renderR;
      const sx = pos[0] + ux * renderR;
      const sy = pos[1] + uy * renderR;
      if (i === 0) ctx.moveTo(sx, sy);
      else ctx.lineTo(sx, sy);
      ctx.bezierCurveTo(
        pos[0] + ux * ctrlOffset,
        pos[1] + uy * ctrlOffset,
        pos[0] + vx * ctrlOffset,
        pos[1] + vy * ctrlOffset,
        pos[0] + vx * renderR,
        pos[1] + vy * renderR,
      );
    }
    ctx.closePath();
  }
}

function appendMergedRect(list, x0, y0, x1, y1) {
  if (!(x1 > x0 && y1 > y0)) return;
  const last = list[list.length - 1];
  if (
    last &&
    Math.abs(last[1] - y0) <= COORD_EPS &&
    Math.abs(last[3] - y1) <= COORD_EPS &&
    Math.abs(last[2] - x0) <= COORD_EPS
  ) {
    last[2] = x1;
    return;
  }
  list.push([x0, y0, x1, y1]);
}

function appendMergedSpan(list, x0, x1, baseline) {
  if (!(x1 > x0)) return;
  const last = list[list.length - 1];
  if (
    last &&
    Math.abs(last.baseline - baseline) <= COORD_EPS &&
    Math.abs(last.x1 - x0) <= COORD_EPS
  ) {
    last.x1 = x1;
    return;
  }
  list.push({ x0, x1, baseline });
}

function paintCurrentPath(ctx, shape, helpers, paints) {
  for (const paint of paints) {
    selectPaint(ctx, shape, helpers, paint, 1);
    paintPath(ctx, paint);
  }
}

// Make `paint` current at `opacity` times its own, over the traced path.
function selectPaint(ctx, shape, helpers, paint, opacity) {
  ctx.globalCompositeOperation = helpers.blendModes[paint.blend] ?? "source-over";
  ctx.globalAlpha = shape.opacity * paint.opacity * opacity;
  const fillOrStroke = helpers.brush(ctx, paint);
  if (paint.width > 0) {
    ctx.strokeStyle = fillOrStroke;
    helpers.strokeOptions(ctx, paint);
  } else {
    ctx.fillStyle = fillOrStroke;
  }
}

function paintPath(ctx, paint) {
  if (paint.width > 0) ctx.stroke();
  else ctx.fill(paint.evenodd ? "evenodd" : "nonzero");
}

const corners = ([x0, y0, x1, y1]) => [[x0, y0], [x1, y0], [x1, y1], [x0, y1]];

// Why: upstream draws its opaque bucket first for blend modes, then the others
// ascending by opacity. Each holds what it joined and what it draws apart.
function opacityPasses(joined, faded, apart) {
  const passes = new Map();
  if (joined.length) passes.set(1, { opacity: 1, items: joined, apart: [] });
  for (const [opacity, items] of faded) {
    passes.set(opacity, { opacity, items, apart: [] });
  }
  for (const entry of apart) {
    let pass = passes.get(entry.state.opacity);
    if (!pass) {
      pass = { opacity: entry.state.opacity, items: [], apart: [] };
      passes.set(entry.state.opacity, pass);
    }
    pass.apart.push(entry);
  }
  return [...passes.values()].sort((a, b) =>
    a.opacity === 1 ? -1 : b.opacity === 1 ? 1 : a.opacity - b.opacity);
}

// Draw one pass of an adornment: its joined outline, then every item a
// modifier transformed, each through the transform of its own character.
function drawAdornmentPass(ctx, shape, helpers, paints, pass, radius) {
  const contours = pass.items.length ? mergeRectsToContours(pass.items) : [];
  for (const paint of paints) {
    selectPaint(ctx, shape, helpers, paint, pass.opacity);
    if (contours.length) {
      traceRoundedContours(ctx, contours, radius);
      paintPath(ctx, paint);
    }
    for (const entry of pass.apart) {
      ctx.save();
      ctx.transform(...pivotTransform(entry.state, entry.pivot[0], entry.pivot[1]));
      traceRoundedContours(ctx, [corners(entry.item)], radius);
      paintPath(ctx, paint);
      ctx.restore();
    }
  }
}

/**
 * Inspect styles and collect per-style background rects and decoration spans
 * in a single pass over `renderLines`. Returns null when no style has any
 * active background or decoration. With `modifiers`, a character one
 * transformed or faded adds its rect to `apart` instead of the joined ones.
 */
export function prepareTextAdornments(
  td, renderLines, stylesMetrics, countChars, modifiers = null, measure = null,
) {
  const styles = td.styles;
  let hasBackgrounds = false;
  let hasUnderlines = false;
  let hasStrikethroughs = false;
  const needsBg = new Array(styles.length).fill(false);
  const needsDec = new Array(styles.length).fill(false);

  for (let i = 0; i < styles.length; i++) {
    const s = styles[i];
    if (s?.background?.paints?.length) {
      hasBackgrounds = true;
      needsBg[i] = true;
    }
    if (s?.decorations?.length) {
      for (const dec of s.decorations) {
        if (!dec?.paints?.length || dec.thickness === 0) continue;
        needsDec[i] = true;
        if (dec.kind === 1) hasStrikethroughs = true;
        else hasUnderlines = true;
      }
    }
  }
  if (!hasBackgrounds && !hasUnderlines && !hasStrikethroughs) return null;

  const bgRects = needsBg.map((need) => (need ? [] : null));
  const decSpans = needsDec.map((need) => (need ? [] : null));
  const split = modifiers ? { bg: [], dec: [] } : null;
  for (let i = 0; i < styles.length; i++) {
    split?.bg.push(needsBg[i] ? { faded: new Map(), apart: [] } : null);
    split?.dec.push(needsDec[i] ? { faded: new Map(), apart: [] } : null);
  }

  const faded = (group, item, opacity) => {
    const list = group.faded.get(opacity);
    if (list) list.push(item);
    else group.faded.set(opacity, [item]);
  };

  for (const line of renderLines) {
    const isRtl = line.direction === "rtl";
    const visualChunks =
      isRtl && line.chunks.length > 1 ? line.chunks.slice().reverse() : line.chunks;
    let cursorX = line.startX;
    for (const chunk of visualChunks) {
      const advance = chunk.isSpace
        ? chunk.width + (line.justifyGap || 0) * countChars(chunk.text)
        : chunk.width;
      const sIdx = chunk.style;
      if (advance > 0 && sIdx >= 0 && sIdx < styles.length) {
        const parts = modifiers
          ? modifierParts(
            modifiers, chunk, cursorX, isRtl, (text) => measure(sIdx, text),
            stylesMetrics[sIdx]?.letterSpacing || 0, line,
          )
          : null;
        if (!parts) {
          if (bgRects[sIdx]) {
            appendMergedRect(bgRects[sIdx], cursorX, line.top, cursorX + advance, line.bottom);
          }
          if (decSpans[sIdx]) {
            appendMergedSpan(decSpans[sIdx], cursorX, cursorX + advance, line.baseline);
          }
        } else {
          for (const part of parts) {
            const placement = adornmentPlacement(part.state);
            if (placement === null) continue;
            const state = typeof placement === "object" && "a" in placement ? placement : null;
            const opacity = placement === "joined" ? 1 : placement.opacity;
            const pivot = state ? [part.x + part.width / 2, line.baseline] : undefined;
            if (bgRects[sIdx]) {
              const rect = [part.x, line.top, part.x + part.width, line.bottom];
              if (opacity === 1 && !state) appendMergedRect(bgRects[sIdx], ...rect);
              else if (state) split.bg[sIdx].apart.push({ item: rect, state, pivot });
              else faded(split.bg[sIdx], rect, opacity);
            }
            if (decSpans[sIdx]) {
              const span = { x0: part.x, x1: part.x + part.width, baseline: line.baseline };
              if (opacity === 1 && !state) appendMergedSpan(decSpans[sIdx], span.x0, span.x1, span.baseline);
              else if (state) split.dec[sIdx].apart.push({ item: span, state, pivot });
              else faded(split.dec[sIdx], span, opacity);
            }
          }
        }
      }
      cursorX += advance;
    }
  }

  return {
    hasBackgrounds,
    hasUnderlines,
    hasStrikethroughs,
    bgRects,
    decSpans,
    split,
    stylesMetrics,
  };
}

/**
 * Draw all style backgrounds in style order (behind underlines and glyphs).
 */
export function drawTextBackgrounds(ctx, shape, helpers, state) {
  if (!state || !state.hasBackgrounds) return;
  const styles = shape.text.styles;
  for (let i = 0; i < styles.length; i++) {
    const bg = styles[i]?.background;
    const rects = state.bgRects[i];
    if (!bg?.paints?.length) continue;
    if (!state.split) {
      if (!rects?.length) continue;
      const contours = mergeRectsToContours(rects);
      if (contours.length === 0) continue;
      traceRoundedContours(ctx, contours, bg.corner_radius);
      paintCurrentPath(ctx, shape, helpers, bg.paints);
      continue;
    }
    const apart = state.split.bg[i];
    if (!apart || !(rects?.length || apart.faded.size || apart.apart.length)) continue;
    for (const pass of opacityPasses(rects ?? [], apart.faded, apart.apart)) {
      drawAdornmentPass(ctx, shape, helpers, bg.paints, pass, bg.corner_radius);
    }
  }
}

/**
 * Draw underlines (`overGlyphs === false`) or strikethroughs (`overGlyphs === true`)
 * in style and decoration child order.
 */
export function drawTextDecorations(ctx, shape, helpers, state, fontMetricsMap, overGlyphs) {
  if (!state) return;
  if (overGlyphs ? !state.hasStrikethroughs : !state.hasUnderlines) return;
  const styles = shape.text.styles;
  for (let i = 0; i < styles.length; i++) {
    const style = styles[i];
    const spans = state.decSpans[i];
    const sm = state.stylesMetrics[i];
    const apart = state.split?.dec[i];
    if (!style?.decorations?.length || !sm) continue;
    if (!(spans?.length || apart?.faded.size || apart?.apart.length)) continue;
    const ot =
      fontMetricsMap && style.font_asset_id >= 0
        ? fontMetricsMap.get(style.font_asset_id)
        : null;
    const fontSize = sm.fontSize;
    for (const dec of style.decorations) {
      if (!dec?.paints?.length) continue;
      const isStrike = dec.kind === 1;
      if (isStrike !== overGlyphs) continue;
      const rawThick = Number.isFinite(dec.thickness) ? dec.thickness : -1;
      let height = rawThick;
      let position;
      if (isStrike) {
        if (ot && ot.strikeoutThickness > 0) {
          position = ot.strikeoutPosition * fontSize;
          if (height < 0) height = ot.strikeoutThickness * fontSize;
        } else {
          const fallbackThick = FALLBACK_FRAC * fontSize;
          const xHeight = -sm.em.ex * fontSize;
          position = xHeight * 0.5 - fallbackThick * 0.5;
          if (height < 0) height = fallbackThick;
        }
      } else if (ot && ot.underlineThickness > 0) {
        position = ot.underlinePosition * fontSize;
        if (height < 0) height = ot.underlineThickness * fontSize;
      } else {
        const fallbackThick = FALLBACK_FRAC * fontSize;
        position = fallbackThick;
        if (height < 0) height = fallbackThick;
      }
      if (!(height > 0)) continue;
      const offset = Number.isFinite(dec.offset) ? dec.offset : 0;
      const barRect = (span) => {
        const top = span.baseline + position + offset;
        return [span.x0, top, span.x1, top + height];
      };
      if (!apart) {
        const contours = mergeRectsToContours(spans.map(barRect));
        if (contours.length === 0) continue;
        traceRoundedContours(ctx, contours, 0);
        paintCurrentPath(ctx, shape, helpers, dec.paints);
        continue;
      }
      const joined = (spans ?? []).map(barRect);
      const fadedDec = new Map([...apart.faded].map(([opacity, list]) => [opacity, list.map(barRect)]));
      const movedDec = apart.apart.map((entry) => ({ state: entry.state, item: barRect(entry.item), pivot: entry.pivot }));
      for (const pass of opacityPasses(joined, fadedDec, movedDec)) {
        drawAdornmentPass(ctx, shape, helpers, dec.paints, pass, 0);
      }
    }
  }
}
