// TextFollowPathDraw is sampled in text space by the player. The host
// learns the distance along the path only after shaping a character.
const MAX_SAMPLES = 256;

export function compileFollow(mod) {
  if (!mod || !Array.isArray(mod.spans) || !mod.spans.length) return null;
  const { length, from, to } = mod;
  if (![length, from, to].every(Number.isFinite) || length <= 0 ||
      from < 0 || to < from || to - from > 1 + Number.EPSILON || to > 2) return null;
  let remaining = MAX_SAMPLES;
  const spans = [];
  let start = 0;
  for (const piece of mod.spans) {
    const end = piece?.end_distance;
    const samples = Array.isArray(piece?.samples) ? piece.samples : [];
    if (!Number.isFinite(end) || end <= start || samples.length < 2 || samples.length > remaining) return null;
    remaining -= samples.length;
    const resolved = [];
    for (const sample of samples) {
      const [x, y, angle] = Array.isArray(sample) ? sample : [];
      if (!Number.isFinite(x) || !Number.isFinite(y) || !Number.isFinite(angle)) return null;
      resolved.push({ x, y, angle, cos: Math.cos(angle), sin: Math.sin(angle) });
    }
    spans.push({ from: start, to: end, samples: resolved });
    start = end;
  }
  if (Math.abs(start - length) > 1e-9 * length) return null;
  return {
    radial: mod.radial === true,
    orient: mod.orient !== false,
    strength: Number.isFinite(mod.strength) ? Math.min(1, Math.max(0, mod.strength)) : 1,
    from,
    to,
    wrap: mod.wrap === true,
    length,
    spans,
  };
}

// The distance along the path of a percentage of its length, as upstream
// `PathMeasure::atPercentage` takes it.
function followDistance(mod, percentage) {
  let inRange = percentage % 1;
  if (inRange < 0) inRange += 1;
  // Why: upstream takes a whole percentage other than zero as the end of the path.
  if (percentage !== 0 && inRange === 0) inRange = 1;
  return inRange * mod.length;
}

// Where the path is at `distance` from its start, between two samples: position
// `x, y`, direction `cos, sin` and heading `angle`.
function followSample(mod, distance) {
  const spans = mod.spans;
  let low = 0;
  let high = spans.length - 1;
  while (low < high) {
    const mid = (low + high) >> 1;
    if (spans[mid].to < distance) low = mid + 1;
    else high = mid;
  }
  const span = spans[low];
  const samples = span.samples;
  const last = samples.length - 1;
  const at = Math.min(Math.max((distance - span.from) / (span.to - span.from), 0), 1) * last;
  const i = Math.min(Math.floor(at), last - 1);
  const from = samples[i];
  const to = samples[i + 1];
  const t = at - i;
  const t2 = t * t;
  const t3 = t2 * t;
  // Hermite interpolation keeps both tangent directions without asking
  // the host to flatten a curve again.
  const chord = Math.hypot(to.x - from.x, to.y - from.y);
  const mix = t2 * 3 - t3 * 2;
  const leave = (t3 - 2 * t2 + t) * chord;
  const arrive = (t3 - t2) * chord;
  const angle = from.angle + t * (to.angle - from.angle);
  const cos = Math.cos(angle), sin = Math.sin(angle);
  return {
    x: from.x + mix * (to.x - from.x) + leave * from.cos + arrive * to.cos,
    y: from.y + mix * (to.y - from.y) + leave * from.sin + arrive * to.sin,
    cos,
    sin,
    // Why: strength blends signed rotations. Only interpolation uses
    // the unwrapped angle through a turn across the negative x axis.
    angle: Math.atan2(sin, cos),
  };
}

function followPlace(mod, x, y, line) {
  const across = y - line.paragraphBaseline;
  const valid = (mod.to - mod.from) * mod.length;
  // Beyond either end of an open range the glyph continues along the
  // endpoint tangent. A zero-length range uses only the start tangent.
  let percentage, extra = 0;
  if (mod.from === mod.to || (!mod.wrap && x < 0)) {
    percentage = mod.from;
    extra = x;
  } else if (!mod.wrap && x > valid) {
    percentage = mod.to;
    extra = x - valid;
  } else {
    const fraction = x / mod.length;
    percentage = mod.from + (Number.isFinite(fraction) ? fraction : (x % mod.length) / mod.length);
  }
  const sample = followSample(mod, followDistance(mod, percentage));
  sample.x += sample.cos * extra;
  sample.y += sample.sin * extra;
  if (mod.radial) {
    return {
      x: sample.x - across * sample.sin,
      y: sample.y + across * sample.cos,
      angle: sample.angle,
    };
  }
  return { x: sample.x, y: across + sample.y + line.previousBaseline, angle: sample.angle };
}

// Each modifier samples the same glyph origin. Blend the result into
// the position and rotation left by the previous modifier in this group.
export function followGroup(modifiers, place, dx, dy, amount) {
  let { x, y } = place;
  let rotation = 0;
  for (const mod of modifiers) {
    const landed = followPlace(mod, place.x + dx, place.y + dy, place.line);
    const t = mod.strength;
    const ti = 1 - t;
    x = landed.x * t + x * ti;
    y = landed.y * t + y * ti;
    rotation = (mod.orient ? landed.angle : 0) * t + rotation * ti;
  }
  return { x: (x - place.x) * amount, y: (y - place.y) * amount, rotation: rotation * amount };
}
