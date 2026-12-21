import * as v from "valibot";
import { finiteFloat } from "./numbers.mjs";

export const MAX_EDGE_DRAWS = 256;
export const MAX_EDGE_CONTOURS = 512;
export const MAX_EDGE_POINTS = 4096;
export const MAX_EDGE_CANDIDATES = 256;
export const EDGE_OFFSET = 0.5;

const count = v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(0x7fffffff));
const coordinate = v.pipe(v.number(), v.finite());
const reason = v.pipe(v.string(), v.minLength(1), v.maxLength(64));
const limits = v.optional(v.pipe(v.array(reason), v.maxLength(16)), () => []);
const skippedSchema = v.strictObject({
  masked: v.optional(count, 0),
  nonGeometric: v.optional(count, 0),
  open: v.optional(count, 0),
  degenerate: v.optional(count, 0),
});
const sourceSchema = v.strictObject({
  sha256: v.optional(v.pipe(v.string(), v.regex(/^[0-9a-f]{64}$/))),
  width: coordinate,
  height: coordinate,
  draws: v.optional(count),
  contours: v.optional(count),
  candidates: v.optional(count),
  skipped: v.optional(skippedSchema),
  truncated: v.optional(v.boolean()),
  limits: v.optional(v.pipe(v.array(reason), v.maxLength(16))),
});
const reportSchema = v.strictObject({
  candidates: v.optional(count),
  truncated: v.optional(v.boolean(), false),
  limits,
  skipped: v.optional(skippedSchema),
  sources: v.optional(v.pipe(v.array(sourceSchema), v.maxLength(16)), () => []),
});
const hintSchema = v.strictObject({
  points: v.pipe(v.array(v.strictObject({ x: coordinate, y: coordinate })),
    v.maxLength(MAX_EDGE_CANDIDATES)),
  report: reportSchema,
});

// Why: search only accepts bounded hints produced by collectEdgeHints; the
// owner keeps the compact schema so fractional artboard extents stay valid
// while counts, arrays and reason strings remain bounded.
export function parseEdgeHint(value) {
  const parsed = v.safeParse(hintSchema, value, { abortEarly: true });
  if (!parsed.success) {
    const [issue] = parsed.issues;
    throw TypeError("Invalid hit-edge hint: " +
      [v.getDotPath(issue), issue.message].filter(Boolean).join(": "));
  }
  const { points, report } = parsed.output;
  const clean = {
    candidates: points.length,
    truncated: report.truncated,
  };
  if (report.limits.length) clean.limits = report.limits;
  if (report.skipped) clean.skipped = report.skipped;
  if (report.sources.length) clean.sources = report.sources;
  return { points, report: clean };
}

function canonical(value) {
  return value === 0 ? 0 : value;
}

function finiteTransform(transform) {
  return transform && ["a", "b", "c", "d", "x", "y"].every(key => finiteFloat(transform[key]));
}

function pointKey(x, y) {
  return x + "," + y;
}

// Why: the hint is deliberately approximate. Closed contour control points
// bound a shape in artboard space without tracing curves or reading animation;
// true differences still come only from replay on the selected runtimes.
export function edgePictureCandidates(picture, width, height, {
  maxDraws = MAX_EDGE_DRAWS,
  maxContours = MAX_EDGE_CONTOURS,
  maxPoints = MAX_EDGE_POINTS,
  maxCandidates = MAX_EDGE_CANDIDATES,
  offset = EDGE_OFFSET,
} = {}) {
  if (!picture || typeof picture !== "object" || !Array.isArray(picture.draws)) {
    throw TypeError("Expected a picture with draws");
  }
  const skipped = { masked: 0, nonGeometric: 0, open: 0, degenerate: 0 };
  const limits = [];
  const points = [];
  const seen = new Set();
  let draws = 0;
  let contours = 0;
  let vertices = 0;

  if (!finiteFloat(width) || !finiteFloat(height) || width <= 0 || height <= 0) {
    return {
      width, height, points, draws, contours, skipped,
      truncated: true, limits: ["artboard"],
    };
  }

  let stop = false;
  for (const draw of picture.draws) {
    if (draws >= maxDraws) {
      limits.push("draws");
      stop = true;
      break;
    }
    draws++;
    if (!draw || typeof draw !== "object") {
      skipped.degenerate++;
      continue;
    }
    if (Array.isArray(draw.masks) && draw.masks.length > 0) {
      skipped.masked++;
      continue;
    }
    if (draw.text || draw.image || draw.surface) {
      skipped.nonGeometric++;
      continue;
    }
    if (!finiteFloat(draw.opacity ?? 1) || (draw.opacity ?? 1) <= 0) {
      skipped.degenerate++;
      continue;
    }
    const transform = draw.transform;
    if (!finiteTransform(transform)) {
      skipped.degenerate++;
      continue;
    }
    if (!Array.isArray(draw.paths) || draw.paths.length === 0) {
      skipped.degenerate++;
      continue;
    }
    for (const path of draw.paths) {
      if (contours >= maxContours) {
        limits.push("contours");
        stop = true;
        break;
      }
      contours++;
      if (!path || typeof path !== "object" || !Array.isArray(path.segments)) {
        skipped.degenerate++;
        continue;
      }
      if (!path.closed) {
        skipped.open++;
        continue;
      }
      if (path.segments.length < 2) {
        skipped.degenerate++;
        continue;
      }
      let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
      let valid = true;
      for (const segment of path.segments) {
        if (!Array.isArray(segment) || (segment.length !== 2 && segment.length !== 6)) {
          valid = false;
          break;
        }
        for (let i = 0; i < segment.length; i += 2) {
          const px = segment[i], py = segment[i + 1];
          if (!finiteFloat(px) || !finiteFloat(py)) {
            valid = false;
            break;
          }
          if (vertices >= maxPoints) {
            limits.push("points");
            stop = true;
            valid = false;
            break;
          }
          vertices++;
          const x = transform.a * px + transform.c * py + transform.x;
          const y = transform.b * px + transform.d * py + transform.y;
          if (!finiteFloat(x) || !finiteFloat(y)) {
            valid = false;
            break;
          }
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
        if (!valid) break;
      }
      if (!valid) {
        if (!stop) skipped.degenerate++;
        continue;
      }
      if (!(maxX > minX) || !(maxY > minY)) {
        skipped.degenerate++;
        continue;
      }
      const w = maxX - minX, h = maxY - minY;
      const xs = [minX + w * 0.25, minX + w * 0.75];
      const ys = [minY + h * 0.25, minY + h * 0.75];
      const samples = [];
      for (const x of xs) {
        samples.push([x, minY - offset], [x, minY + offset]);
        samples.push([x, maxY - offset], [x, maxY + offset]);
      }
      for (const y of ys) {
        samples.push([minX - offset, y], [minX + offset, y]);
        samples.push([maxX - offset, y], [maxX + offset, y]);
      }
      for (const [rawX, rawY] of samples) {
        if (!finiteFloat(rawX) || !finiteFloat(rawY)) continue;
        if (rawX < 0 || rawY < 0 || rawX > width || rawY > height) continue;
        const x = canonical(rawX), y = canonical(rawY);
        const key = pointKey(x, y);
        if (seen.has(key)) continue;
        if (points.length >= maxCandidates) {
          limits.push("candidates");
          stop = true;
          break;
        }
        seen.add(key);
        points.push({ x, y });
      }
      if (stop) break;
    }
    if (stop) break;
  }

  const uniqueLimits = [...new Set(limits)];
  return {
    width, height, points, draws, contours, skipped,
    truncated: uniqueLimits.length > 0, limits: uniqueLimits,
  };
}

// Why: hints always use a disposable MoonBit Movie as geometry source,
// independent of the selected runtimes. The selected artifact is never
// mutated and no true observation is read from this instance.
async function initialPicture(bytes, trace) {
  const { Movie } = await import("../host/runtime.mjs");
  const movie = new Movie(bytes);
  try {
    const board = trace.board ?? 0;
    const machine = trace.machine ?? 0;
    const clip = trace.clip ?? -1;
    if (machine >= 0 && clip >= 0) throw Error("Select either a machine or a clip");
    if (machine < 0 && clip < 0) movie.selectStatic(board);
    else movie.select(board, clip, machine);
    return {
      picture: movie.picture(),
      width: movie.board.width,
      height: movie.board.height,
    };
  } finally {
    movie.dispose();
  }
}

export async function collectEdgeHints(sources, trace, options = {}) {
  if (!Array.isArray(sources)) throw TypeError("Expected edge hint sources");
  const maxCandidates = options.maxCandidates ?? MAX_EDGE_CANDIDATES;
  const points = [];
  const seen = new Set();
  const reports = [];
  const limits = new Set();
  let crossTruncated = false;

  for (const source of sources) {
    if (crossTruncated) break;
    if (!source || !(source.bytes instanceof Uint8Array)) {
      throw TypeError("Expected edge hint source bytes");
    }
    const { picture, width, height } = await initialPicture(source.bytes, trace);
    const result = edgePictureCandidates(picture, width, height, options);
    for (const reason of result.limits) limits.add(reason);
    let contributed = 0;
    for (const point of result.points) {
      const key = pointKey(point.x, point.y);
      if (seen.has(key)) continue;
      if (points.length >= maxCandidates) {
        crossTruncated = true;
        limits.add("candidates");
        break;
      }
      seen.add(key);
      points.push(point);
      contributed++;
    }
    reports.push({
      ...(typeof source.sha256 === "string" ? { sha256: source.sha256 } : {}),
      width, height,
      draws: result.draws,
      contours: result.contours,
      candidates: contributed,
      skipped: result.skipped,
      truncated: result.truncated,
      ...(result.limits.length ? { limits: result.limits } : {}),
    });
  }

  const uniqueLimits = [...limits];
  const skipped = { masked: 0, nonGeometric: 0, open: 0, degenerate: 0 };
  for (const report of reports) {
    for (const key of Object.keys(skipped)) skipped[key] += report.skipped[key];
  }
  return {
    points,
    report: {
      candidates: points.length,
      truncated: reports.some(report => report.truncated) || crossTruncated,
      ...(uniqueLimits.length ? { limits: uniqueLimits } : {}),
      skipped,
      sources: reports,
    },
  };
}
