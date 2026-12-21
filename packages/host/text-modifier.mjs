import { compileFollow, followGroup } from "./text-path.mjs";
import { baseSettings, compileVariations, settingsOf, styleAxes, styleStarts } from "./text-variation.mjs";

// Text range modifiers (TextModifierGroup 159, TextModifierRange 158) for the
// Canvas2D text in packages/host/text.mjs: which characters each group selects, and the
// transform, opacity and font axes it gives them.

// A state this close to the unmodified one keeps the character on the plain path.
const UNMODIFIED = 1e-9;
// Characters whose states differ by less than this share one string or transform.
const SAME = 1e-6;
// Upstream isNearlyIdentity: a background or line whose glyph moved less joins
// the characters no modifier changed.
const NEAR_LINEAR = 1e-5;
const NEAR_SHIFT = 1e-3;

const ORIGIN = 1;
const TRANSLATE = 4;
const ROTATE = 8;
const SCALE = 16;
const OPACITY = 32;
const INVERT = 64;

// Characters one measured prefix spans. A longer chunk is measured span by
// span, so its cost stays linear in its length.
const MEASURE_SPAN = 32;
// Characters times ranges one text may resolve its modifiers over. Every group
// counts as at least one range, whether or not it selects anything. A larger
// text draws as laid out, without its modifiers.
const MAX_RANGE_CHARACTERS = 1 << 22;

// Cubic Bezier solver matching the upstream CubicInterpolatorSolver.
const SAMPLE_STEP = 0.1;
const SAMPLE_LAST = 10;
const NEWTON_MIN_SLOPE = 0.001;
const SUBDIVISION_PRECISION = 1e-7;

// What a range does at a character: leaves it, selects it, or clears it as the
// gap between two of its units.
const UNSELECTED = -1;
const GAP = -2;

export function isWhiteSpace(cp) {
  return (
    cp <= 0x20 ||
    cp === 0x0085 ||
    cp === 0x1680 ||
    (cp >= 0x2000 && cp <= 0x200b && cp !== 0x2007) ||
    cp === 0x2028 ||
    cp === 0x2029 ||
    cp === 0x205f ||
    cp === 0x3000
  );
}

function finite(value, fallback) {
  return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

let segmenter;

// One shaping unit, as well as a host can tell: a grapheme cluster. A host
// without Intl.Segmenter falls back to code points.
function clusters(text) {
  if (typeof Intl !== "undefined" && typeof Intl.Segmenter === "function") {
    segmenter ??= new Intl.Segmenter(undefined, { granularity: "grapheme" });
    return Array.from(segmenter.segment(text), (entry) => entry.segment);
  }
  return Array.from(text);
}

/**
 * Split `text` into its units where the first one is character `index` of the
 * text. Each records its slice of `text` and the characters it covers.
 */
export function indexClusters(text, index) {
  const parts = [];
  let start = 0;
  for (const part of clusters(text)) {
    const count = Array.from(part).length;
    parts.push({ text: part, start, count, index });
    start += part.length;
    index += count;
  }
  return parts;
}

function bezier(t, a1, a2) {
  return (((1 - 3 * a2 + 3 * a1) * t + (3 * a2 - 6 * a1)) * t + 3 * a1) * t;
}

function slope(t, a1, a2) {
  return 3 * (1 - 3 * a2 + 3 * a1) * t * t + 2 * (3 * a2 - 6 * a1) * t + 3 * a1;
}

function easeAt([x1, y1, x2, y2], value) {
  let start = 0;
  let current = 1;
  while (current !== SAMPLE_LAST && bezier(current * SAMPLE_STEP, x1, x2) <= value) {
    start = current * SAMPLE_STEP;
    current++;
  }
  current--;
  const sample = bezier(current * SAMPLE_STEP, x1, x2);
  const next = bezier((current + 1) * SAMPLE_STEP, x1, x2);
  const distance = next - sample;
  let guess = start + (distance === 0 ? 0 : ((value - sample) / distance) * SAMPLE_STEP);
  const initial = slope(guess, x1, x2);
  if (initial >= NEWTON_MIN_SLOPE) {
    for (let i = 0; i < 4; i++) {
      const currentSlope = slope(guess, x1, x2);
      if (currentSlope === 0) break;
      guess -= (bezier(guess, x1, x2) - value) / currentSlope;
    }
    return bezier(guess, y1, y2);
  }
  if (initial === 0) return bezier(guess, y1, y2);
  let low = start;
  let high = start + SAMPLE_STEP;
  let t = guess;
  for (let i = 0; i < 10; i++) {
    t = low + (high - low) / 2;
    const x = bezier(t, x1, x2) - value;
    if (x > 0) high = t;
    else low = t;
    if (Math.abs(x) <= SUBDIVISION_PRECISION) break;
  }
  return bezier(t, y1, y2);
}

function coverageAt(t, from, to, falloffFrom, falloffTo, ease) {
  if (to < from || t < from || t > to) return 0;
  if (t < falloffFrom) {
    const range = Math.max(0, falloffFrom - from);
    const c = range === 0 ? 1 : Math.max(0, (t - from) / range);
    return ease ? easeAt(ease, c) : c;
  }
  if (t > falloffTo) {
    const range = Math.max(0, to - falloffTo);
    const c = range === 0 ? 1 : 1 - Math.min(1, (t - falloffTo) / range);
    return ease ? easeAt(ease, c) : c;
  }
  return 1;
}

/**
 * Number every character as the upstream runtime does: over every line, with
 * the whitespace the layout dropped at a line break and the separators the
 * player counted before each explicit line. Also gives each explicit line the
 * number of its first character in `origins`.
 */
export function indexLines(lines, breaks) {
  const model = { scalars: [], starts: [], ends: [], ordinals: [], lineSpans: [], origins: [], words: null };
  let ordinal = 0;
  // One character of its own: a placeholder for whitespace or a separator.
  const single = (cp) => {
    const index = model.scalars.length;
    model.scalars.push(cp);
    model.starts.push(index);
    model.ends.push(index + 1);
    model.ordinals.push(ordinal++);
  };
  let previous = -1;
  let previousBreaks = 0;
  const separators = Array.isArray(breaks) ? breaks : [];
  for (const line of lines) {
    const explicit = Number.isInteger(line.explicit) ? line.explicit : previous + 1;
    if (explicit !== previous) {
      const next = separators[explicit];
      const gap = Number.isInteger(next) ? next - previousBreaks : 0;
      for (let i = 0; i < gap; i++) single(0x20);
      previousBreaks += gap;
      previous = explicit;
      model.origins[explicit] = model.scalars.length;
    }
    for (let i = (line.droppedBefore || 0) | 0; i > 0; i--) single(0x20);
    const first = model.scalars.length;
    for (const chunk of line.chunks) {
      chunk.clusters = indexClusters(chunk.text, model.scalars.length);
      for (const part of chunk.clusters) {
        const start = model.scalars.length;
        for (const ch of part.text) {
          model.scalars.push(ch.codePointAt(0));
          model.starts.push(start);
          model.ends.push(start + part.count);
          model.ordinals.push(ordinal);
        }
        ordinal++;
      }
    }
    if (model.scalars.length > first) model.lineSpans.push([first, model.scalars.length]);
    for (let i = (line.droppedAfter || 0) | 0; i > 0; i--) single(0x20);
  }
  return model;
}

// Every word of the text, as upstream fromWords finds them.
function wordsOf(model) {
  if (!model.words) {
    const starts = [];
    const ends = [];
    const { scalars } = model;
    for (let i = 0; i < scalars.length; i++) {
      if (isWhiteSpace(scalars[i])) continue;
      if (i === 0 || isWhiteSpace(scalars[i - 1])) starts.push(i);
      if (i + 1 === scalars.length || isWhiteSpace(scalars[i + 1])) ends.push(i + 1);
    }
    model.words = { starts, ends };
  }
  return model.words;
}

// Index of the last entry of the sorted `values` at or below `at`, or -1.
function lastAtMost(values, at) {
  let low = 0;
  let high = values.length - 1;
  let found = -1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (values[mid] <= at) {
      found = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return found;
}

// The units of one kind inside `[start, end)`, clipped as upstream addRange
// clips them. `candidates` are `[from, to)` spans over the whole text.
function clipped(candidates, start, end) {
  const starts = [];
  const ends = [];
  for (let k = Math.max(0, lastAtMost(candidates.ends, start) + 1); k < candidates.starts.length; k++) {
    if (candidates.starts[k] >= end) break;
    starts.push(Math.max(start, candidates.starts[k]));
    ends.push(Math.min(end, candidates.ends[k]));
  }
  return { starts, ends };
}

// Resolve one range against the indexed text. Null selects nothing.
function compileRange(range, model, total) {
  if (!range || typeof range !== "object") return null;
  const start = Math.min(total, Math.max(0, finite(range.run?.[0], 0) | 0));
  const end = Math.min(total, Math.max(start, finite(range.run?.[1], total) | 0));
  // Why: upstream keeps its previous indexes for an unknown type, so a range
  // that never had one selects nothing.
  const measure = range.measure | 0;
  if (end <= start || (measure !== 0 && measure !== 1)) return null;
  let units = null;
  let count;
  switch (range.units | 0) {
    case 1: {
      // Every character that is not whitespace.
      units = { starts: [], ends: [] };
      for (let i = start; i < end; ) {
        if (isWhiteSpace(model.scalars[i])) {
          i++;
          continue;
        }
        units.starts.push(i);
        i = Math.max(i + 1, Math.min(end, model.ends[i]));
        units.ends.push(i);
      }
      count = units.starts.length;
      break;
    }
    case 2: {
      units = clipped(wordsOf(model), start, end);
      count = units.starts.length;
      break;
    }
    case 3: {
      const lines = { starts: model.lineSpans.map(([from]) => from), ends: model.lineSpans.map(([, to]) => to) };
      units = clipped(lines, start, end);
      count = units.starts.length;
      break;
    }
    default:
      // Characters: a combined sequence is one, none of its characters split.
      count = model.ordinals[end - 1] - model.ordinals[start] + 1;
  }
  if (!count) return null;
  const scale = measure === 0 ? count : 1;
  const offset = finite(range.offset, 0);
  const from = (finite(range.modify_from, 0) + offset) * scale;
  const to = (finite(range.modify_to, 1) + offset) * scale;
  return {
    start,
    end,
    units,
    count,
    from,
    to,
    falloffFrom: (finite(range.falloff_from, 0) + offset) * scale,
    falloffTo: (finite(range.falloff_to, 1) + offset) * scale,
    strength: finite(range.strength, 1),
    ease: range.ease?.length === 4 ? range.ease : null,
    clamp: range.clamp === true,
    mode: range.mode | 0,
  };
}

// What one range does at character `index`, as above.
function unitAt(range, model, index) {
  if (index < range.start || index >= range.end) return UNSELECTED;
  if (!range.units) {
    return model.ordinals[index] - model.ordinals[range.start];
  }
  const unit = lastAtMost(range.units.starts, index);
  if (unit < 0) return UNSELECTED;
  return index < range.units.ends[unit] ? unit : GAP;
}

// Coverage of one group at one character. Upstream fills an array a character
// at a time; this answers the same value where the host asks for it, so the
// work follows the ranges over the characters rather than their product.
function coverageOf(plan, group, index) {
  let current = 0;
  for (const range of group.ranges) {
    const unit = unitAt(range, plan.model, index);
    // Why: upstream clears the characters between two units, whatever an
    // earlier range left there.
    if (unit === GAP) {
      current = 0;
      continue;
    }
    if (unit < 0) continue;
    const value = range.strength * coverageAt(unit + 0.5, range.from, range.to, range.falloffFrom, range.falloffTo, range.ease);
    const c = Number.isNaN(value) ? 0 : value;
    switch (range.mode) {
      case 0: current += c; break;
      case 1: current -= c; break;
      case 2: current *= c; break;
      case 3: current = Math.min(current, c); break;
      case 4: current = Math.max(current, c); break;
      case 5: current = Math.abs(current - c); break;
      default: continue;
    }
    current = range.clamp ? Math.min(1, Math.max(0, current)) : current;
  }
  return current;
}

// What one group does at the characters `[index, index + count)`: the mean of
// its coverage over them, as upstream glyphCoverage averages it.
function amountOf(plan, group, index, count) {
  let amount = 0;
  for (let i = index; i < index + count && i < plan.total; i++) amount += coverageOf(plan, group, i);
  amount /= count;
  return Number.isFinite(amount) ? amount : 0;
}

// What every active group does to the characters at `[index, index + count)`.
// Null when the result is the character as laid out. `place` tells where the
// character is laid out, with its line and origin in text space.
export function glyphState(plan, index, count, place) {
  let a = 1;
  let b = 0;
  let c = 0;
  let d = 1;
  let e = 0;
  let f = 0;
  let opacity = 1;
  for (const g of plan.groups) {
    const amount = amountOf(plan, g, index, count);
    // Why: upstream transforms about the advance center of each character, and
    // moves the origin only when that flag is set.
    if (amount !== 0 && (g.transforms || g.follow?.length)) {
      const scaleX = g.flags & SCALE ? 1 - amount + g.scaleX * amount : 1;
      const scaleY = g.flags & SCALE ? 1 - amount + g.scaleY * amount : 1;
      let rotation = g.flags & ROTATE ? g.rotation * amount : 0;
      const dx = g.flags & TRANSLATE ? g.x : 0;
      const dy = g.flags & TRANSLATE ? g.y : 0;
      // A group with a path uses its translation as a sampling offset.
      let shiftX = g.follow ? 0 : dx * amount;
      let shiftY = g.follow ? 0 : dy * amount;
      if (place && g.follow?.length) {
        const followed = followGroup(g.follow, place, dx, dy, amount);
        rotation += followed.rotation;
        shiftX = followed.x;
        shiftY = followed.y;
      }
      const cos = rotation !== 0 ? Math.cos(rotation) : 1;
      const sin = rotation !== 0 ? Math.sin(rotation) : 0;
      const ga = cos * scaleX;
      const gb = sin * scaleX;
      const gc = -sin * scaleY;
      const gd = cos * scaleY;
      const ox = g.flags & ORIGIN ? g.originX : 0;
      const oy = g.flags & ORIGIN ? g.originY : 0;
      const tx = shiftX + ga * ox + gc * oy - ox;
      const ty = shiftY + gb * ox + gd * oy - oy;
      [a, b, c, d, e, f] = [
        ga * a + gc * b,
        gb * a + gd * b,
        ga * c + gc * d,
        gb * c + gd * d,
        ga * e + gc * f + tx,
        gb * e + gd * f + ty,
      ];
    }
    if (g.flags & OPACITY) {
      opacity = g.invert
        ? opacity * (1 - amount) + g.opacity * amount
        : opacity * g.opacity * amount;
    }
  }
  if (!Number.isFinite(opacity)) opacity = 0;
  const plain =
    Math.abs(a - 1) < UNMODIFIED && Math.abs(b) < UNMODIFIED &&
    Math.abs(c) < UNMODIFIED && Math.abs(d - 1) < UNMODIFIED &&
    Math.abs(e) < UNMODIFIED && Math.abs(f) < UNMODIFIED &&
    Math.abs(opacity - 1) < UNMODIFIED;
  if (plain) return null;
  if (![a, b, c, d, e, f].every(Number.isFinite)) {
    // Why: a transform that overflowed has no place to draw its character.
    return { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, opacity: 0 };
  }
  return { a, b, c, d, e, f, opacity };
}

// Per style: its axes, where a modifier finds each of them, the settings of
// the style itself, and whether the host can set axes for its font at all.
function fontSettings(styles, hosts) {
  const out = [];
  for (const [index, style] of (styles ?? []).entries()) {
    const axes = styleAxes(style);
    out.push({ axes, starts: styleStarts(style), base: baseSettings(style), varies: hosts?.[index] === true });
  }
  return out;
}

/**
 * Resolve the modifiers of a laid out TextDraw. `lines` are every broken line of
 * layoutTextAtScale. Returns null when no group changes any character or when
 * the characters times the ranges exceed MAX_RANGE_CHARACTERS, which both leave
 * the text on its ordinary path, and otherwise the groups. Coverage is read per
 * character with `coverage(plan, group, index)`.
 *
 * `hosts` tells per style whether the host can set the axes of that style's
 * font. Only then does a variation modifier take part: `plan.varies` says one
 * does, and `plan.advance(style, run, variation)` must then return the width of
 * a run of the style at the measure size with those settings, without letter
 * spacing.
 */
export function prepareTextModifiers(td, lines, hosts) {
  const declared = td.modifiers?.groups;
  if (!Array.isArray(declared) || !declared.length || !lines?.length) return null;
  const groups = [];
  // Why: every character asks every range of every group, and listing the units
  // of a range costs its length. Both follow from the counts alone, which are
  // added up before any range is resolved: a large text then costs no more
  // than its index, whatever its ranges select.
  let asked = 0;
  let follows = false;
  let variations = false;
  for (const g of declared) {
    const flags = finite(g?.flags, 0) | 0;
    const transforms = (flags & (ORIGIN | TRANSLATE | ROTATE | SCALE)) !== 0;
    // Why: upstream applies a group with a follow-path modifier with no flag,
    // and one with a variation modifier changes its glyphs with none either.
    const followsPath = Array.isArray(g?.follow);
    const axes = compileVariations(g?.variations);
    if (!transforms && !(flags & OPACITY) && !followsPath && !axes) continue;
    if (axes) variations = true;
    const ranges = Array.isArray(g.ranges) ? g.ranges : [];
    asked +=
      Math.max(1, ranges.length) +
      (followsPath ? g.follow.length : 0) +
      (Array.isArray(g?.variations) ? g.variations.length : 0);
    const follow = followsPath ? g.follow.map(compileFollow).filter((mod) => mod !== null) : null;
    if (follow?.length) follows = true;
    groups.push({
      flags,
      transforms,
      invert: (flags & INVERT) !== 0,
      x: finite(g.x, 0),
      y: finite(g.y, 0),
      rotation: finite(g.rotation, 0),
      scaleX: finite(g.scale_x, 1),
      scaleY: finite(g.scale_y, 1),
      originX: finite(g.origin_x, 0),
      originY: finite(g.origin_y, 0),
      opacity: finite(g.opacity, 1),
      ranges,
      follow,
      variations: axes,
    });
  }
  if (!groups.length) return null;
  const model = indexLines(lines, td.modifiers.line_breaks);
  const total = model.scalars.length;
  if (total * asked > MAX_RANGE_CHARACTERS) return null;
  const fonts = variations ? fontSettings(td.styles, hosts) : null;
  const varies = fonts?.some((font) => font.varies) === true;
  let active = false;
  for (const g of groups) {
    g.ranges = g.ranges.map((range) => compileRange(range, model, total)).filter(Boolean);
    // A unit beyond both ends of the range has no coverage to give.
    if (g.ranges.some((range) => range.strength !== 0 && range.from <= range.count - 0.5 && range.to >= 0.5)) g.selects = true;
    // Why: upstream multiplies by the coverage where it is 0 too, so an
    // opacity group without the invert flag hides every character it does not
    // select. A group with no effect but its axes does nothing where the host
    // cannot set them.
    const acts = g.transforms || (g.flags & OPACITY) !== 0 || g.follow?.length || (g.variations && varies);
    if (g.selects ? acts : (g.flags & OPACITY && !g.invert) || g.follow?.length) active = true;
  }
  if (!active) return null;
  return { groups, total, model, follows, fonts, varies };
}

/** Coverage of the group `group` of a resolved plan at character `index`. */
export function coverage(plan, group, index) {
  return coverageOf(plan, plan.groups[group], index);
}

/**
 * The `font-variation-settings` of the characters `[index, index + count)` of
 * the style `style`, or null when the variation modifiers leave them as styled.
 */
export function variationAt(plan, style, index, count) {
  const font = plan.fonts?.[style] ?? plan.fonts?.[0];
  if (!font?.varies) return null;
  let settings = font.base;
  for (const g of plan.groups) {
    if (!g.variations) continue;
    const amount = amountOf(plan, g, index, count);
    if (amount === 0) continue;
    const values = new Map();
    for (const [tag, target] of g.variations) {
      const from = values.get(tag) ?? font.starts.get(tag);
      // Why: the start is where the style already is. Without one the axis can
      // take only its target, where the coverage is total: a font's default is
      // not the host's to assume.
      const value = from === undefined
        ? (amount === 1 ? target : NaN)
        : from * (1 - amount) + target * amount;
      if (Number.isFinite(value)) values.set(tag, value);
    }
    // Why: upstream styles every group's runs from the style's own font, so the
    // last group to reach a character decides all of its axes.
    if (values.size) settings = settingsOf(font.axes, values);
  }
  return settings === font.base ? null : settings;
}

/**
 * The width of `text`, whose first character is numbered `index`, with the axes
 * the variation modifiers give its characters. Null when they give none.
 * Characters that share their axes are measured as one run, as upstream shapes
 * a run of equal coverage apart from its neighbours.
 */
export function variedWidth(text, index, style, plan, advance) {
  if (!plan.varies || !text) return null;
  const parts = indexClusters(text, index);
  const variations = parts.map((part) => variationAt(plan, style, part.index, part.count));
  if (!variations.some((axes) => axes !== null)) return null;
  let width = 0;
  let start = 0;
  while (start < parts.length) {
    let end = start + 1;
    while (end < parts.length && variations[end] === variations[start]) end++;
    const last = parts[end - 1];
    width += advance(variations[start], text.slice(parts[start].start, last.start + last.text.length));
    start = end;
  }
  return width;
}

// The highest opacity a character of `style` has. A paint whose outline effect
// the host cannot rebuild draws every character once, at this opacity.
export function peakOpacity(plan, style, lines) {
  plan.peaks ??= [];
  if (plan.peaks[style] === undefined) {
    let peak = 0;
    for (const line of lines) {
      for (const chunk of line.chunks) {
        for (const part of chunk.clusters ?? []) {
          if (chunk.style === style) peak = Math.max(peak, glyphState(plan, part.index, part.count)?.opacity ?? 1);
        }
      }
    }
    plan.peaks[style] = Math.min(1, Math.max(0, peak));
  }
  return plan.peaks[style];
}

// Width of the text before each character of a chunk, without letter spacing.
// Prefixes are measured inside spans of MEASURE_SPAN characters and the spans
// added up, so a long chunk costs linearly and not quadratically. The spans
// are fitted to `whole`, the width the layout measured for the entire chunk.
function prefixWidths(text, parts, measure, whole) {
  const widths = [0];
  // The text offset after character `k` - 1. The first character is the first
  // of these parts, which may begin a way into `text`.
  const edge = (k) =>
    k ? parts[k - 1].start + parts[k - 1].text.length : parts[0].start;
  let base = 0;
  for (let first = 0; first < parts.length; first += MEASURE_SPAN) {
    const last = Math.min(parts.length, first + MEASURE_SPAN);
    const span = measure(text.slice(edge(first), edge(last)));
    for (let k = first + 1; k < last; k++) {
      widths.push(base + measure(text.slice(edge(first), edge(k))));
    }
    widths.push(base + span);
    base += span;
  }
  // Why: spans measured apart lose the kerning at their seams. Fitting them to
  // the width the layout measured keeps the chunk's end where it laid it out.
  if (base > 0 && whole > 0 && Math.abs(base - whole) > 1e-9 * whole) {
    const fit = whole / base;
    for (let k = 1; k < widths.length; k++) widths[k] *= fit;
  }
  return widths;
}

// Width of the text before each character of a chunk whose characters take
// varied axes. Characters that share their axes are measured as one run, each
// with those axes, as the layout measured them. The runs are fitted to `whole`,
// the width the layout measured for the entire chunk.
function variedPrefixWidths(text, parts, variations, advance, whole) {
  const widths = [0];
  let at = 0;
  let start = 0;
  while (start < parts.length) {
    let end = start + 1;
    while (end < parts.length && variations[end] === variations[start]) end++;
    const run = prefixWidths(
      text,
      parts.slice(start, end),
      (slice) => advance(variations[start], slice),
      0,
    );
    for (let k = 1; k < run.length; k++) widths.push(at + run[k]);
    at += run[run.length - 1];
    start = end;
  }
  if (at > 0 && whole > 0 && Math.abs(at - whole) > 1e-9 * whole) {
    const fit = whole / at;
    for (let k = 1; k < widths.length; k++) widths[k] *= fit;
  }
  return widths;
}

// The state of a character whose axes alone differ from those of its style.
function variedState(state, variation) {
  if (variation === null) return state;
  return state
    ? { ...state, variation }
    : { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, opacity: 1, variation };
}

/**
 * Split a chunk a modifier changed into its characters with their places and
 * states. Null when no modifier changed the chunk. `measure` returns the width
 * of a run of the chunk in the chunk's font, without letter spacing. `line` is
 * the line the chunk belongs to: a follow-path modifier reads its baselines.
 * A character a variation modifier changes carries its `font-variation-settings`
 * in `state.variation`, and is measured through `plan.advance` instead.
 */
export function modifierParts(plan, chunk, x, isRtl, measure, letterSpacing, line) {
  if (chunk.modified !== undefined) return chunk.modified;
  const parts = chunk.clusters;
  if (!parts?.length) return null;
  const spacing = letterSpacing || 0;
  // Why: an unspaced right-to-left chunk is shaped from its right end.
  const mirror = isRtl && !spacing;
  const whole = chunk.width - spacing * parts.reduce((sum, part) => sum + part.count, 0);
  // A character on a path needs its advance even for a translation.
  // Other modifiers can still skip measurement of an unchanged chunk.
  const states = plan.follows ? null : parts.map(part => glyphState(plan, part.index, part.count));
  const variations = plan.varies && !chunk.ellipsis
    ? parts.map((part) => variationAt(plan, chunk.style, part.index, part.count))
    : null;
  const varied = variations?.some((axes) => axes !== null) === true;
  if (!varied && states?.every(state => state === null)) {
    chunk.modified = null;
    return null;
  }
  const advance = (variation, run) => plan.advance(chunk.style, run, variation);
  const widths = varied
    ? variedPrefixWidths(chunk.text, parts, variations, advance, whole)
    : prefixWidths(chunk.text, parts, measure, whole);
  let codePoints = 0;
  const positioned = parts.map((part, k) => {
    const x0 = x + (mirror ? widths[parts.length] - widths[k + 1] : widths[k] + spacing * codePoints);
    const width = widths[k + 1] - widths[k] + spacing * part.count;
    codePoints += part.count;
    // Why: TransformGlyphArg.originPosition is the advance centre. The
    // Canvas transform uses this same pivot when turning the glyph.
    const state = variedState(
      states ? states[k] : glyphState(plan, part.index, part.count, {
        x: x0 + width / 2, y: line.baseline, line,
      }),
      variations?.[k] ?? null,
    );
    return { ...part, x: x0, width, state };
  });
  chunk.modified = !states && positioned.every(part => part.state === null) ? null : positioned;
  return chunk.modified;
}

/**
 * Glyphs, backgrounds and decorations share the same pivot at the centre
 * of the character advance on the baseline.
 */
export function pivotTransform(state, x, y) {
  return [
    state.a,
    state.b,
    state.c,
    state.d,
    x - (state.a * x + state.c * y) + state.e,
    y - (state.b * x + state.d * y) + state.f,
  ];
}

// How a background or line follows its character: null hides it, "joined"
// merges it with the unchanged ones, and otherwise it draws apart.
export function adornmentPlacement(state) {
  if (state === null) return "joined";
  if (!(state.opacity > 0)) return null;
  if (
    Math.abs(state.a - 1) < NEAR_LINEAR && Math.abs(state.b) < NEAR_LINEAR &&
    Math.abs(state.c) < NEAR_LINEAR && Math.abs(state.d - 1) < NEAR_LINEAR &&
    Math.abs(state.e) < NEAR_SHIFT && Math.abs(state.f) < NEAR_SHIFT
  ) {
    return state.opacity === 1 ? "joined" : { opacity: state.opacity };
  }
  return state;
}

export function sameState(a, b) {
  return (
    (a === null) === (b === null) && (
      a === null || (
        a.variation === b.variation &&
        Math.abs(a.a - b.a) < SAME && Math.abs(a.b - b.b) < SAME &&
        Math.abs(a.c - b.c) < SAME && Math.abs(a.d - b.d) < SAME &&
        Math.abs(a.e - b.e) < SAME && Math.abs(a.f - b.f) < SAME &&
        Math.abs(a.opacity - b.opacity) < SAME)
    )
  );
}

// Whether a state only shifts its character, so a run of equal states is still
// one shaped string.
export function isShift(state) {
  return (
    Math.abs(state.a - 1) < SAME && Math.abs(state.b) < SAME &&
    Math.abs(state.c) < SAME && Math.abs(state.d - 1) < SAME
  );
}
