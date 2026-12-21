// Font axes for Canvas text: the axes a text style declares and the settings
// string a host takes for them. Variation modifiers (162) move these axes.

// Why: skip quotes and escapes that would break the CSS string for a font axis.
const AXIS_TAG = /^[\x20\x21\x23-\x5b\x5d-\x7e]{4}$/;

const NO_AXES = new Map();

export function isAxisTag(tag) {
  return typeof tag === "string" && AXIS_TAG.test(tag);
}

/**
 * The axes a style sets, in its order, as `[tag, value]` pairs. Weight, slant
 * and italic come from the font string instead.
 */
export function styleAxes(style) {
  const axes = [];
  for (const axis of style?.axes || []) {
    if (!axis || axis.tag === "wght" || axis.tag === "slnt" || axis.tag === "ital") continue;
    if (!isAxisTag(axis.tag) || !Number.isFinite(axis.value)) continue;
    axes.push([axis.tag, axis.value]);
  }
  return axes;
}

/**
 * `font-variation-settings` for a style: its axes, with `values` replacing or
 * adding one by tag.
 */
export function settingsOf(axes, values) {
  const parts = [];
  const rest = new Map(values);
  for (const [tag, value] of axes) {
    const moved = values.get(tag);
    parts.push(`"${tag}" ${moved === undefined ? value : moved}`);
    rest.delete(tag);
  }
  for (const [tag, value] of rest) parts.push(`"${tag}" ${value}`);
  return parts.length ? parts.join(", ") : "normal";
}

// The weight of the font string of a style.
export function fontWeight(style) {
  return Math.max(100, Math.min(1000, Math.round(style?.font_weight || 400)));
}

/**
 * Where each axis a modifier can move starts in a style: the coordinate the
 * style names for it, as authored or as the player read it from the font. This
 * is apart from `styleAxes`, which leaves weight, slant and italic to the font
 * string: an authored one still says where its axis is. Weight that names no
 * coordinate starts where the font string puts it. Every other axis is the
 * font's to decide and is not listed: its default is not ours to assume.
 */
export function styleStarts(style) {
  const starts = new Map();
  for (const axis of style?.axes ?? []) {
    if (axis && isAxisTag(axis.tag) && Number.isFinite(axis.value)) starts.set(axis.tag, axis.value);
  }
  if (!starts.has("wght")) starts.set("wght", fontWeight(style));
  return starts;
}

export function baseSettings(style) {
  return settingsOf(styleAxes(style), NO_AXES);
}

/**
 * The axis targets of one modifier group in child order, including a repeated
 * tag. Null when there is none a host can set.
 */
export function compileVariations(list) {
  if (!Array.isArray(list)) return null;
  const axes = [];
  for (const axis of list) {
    if (!axis || !isAxisTag(axis.tag) || !Number.isFinite(axis.value)) continue;
    axes.push([axis.tag, axis.value]);
  }
  return axes.length ? axes : null;
}
