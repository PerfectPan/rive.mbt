// Why: eased keyframes need the player's cubic solver and elastic factor in
// double precision. Keeping them in a separate entry lets a module with only
// hold and linear keys omit this file from its bundle. `sample` in motion.mjs
// keeps the segment selection and calls `ease` only for a curved key.
const SPLINE_TABLE_SIZE = 11;
const SAMPLE_STEP_SIZE = 0.1;
const NEWTON_ITERATIONS = 4;
const NEWTON_MIN_SLOPE = 0.001;
const SUBDIVISION_PRECISION = 0.0000001;
const SUBDIVISION_MAX_ITERATIONS = 10;

function bezierAt(t, a1, a2) {
  return (((1 - 3 * a2 + 3 * a1) * t + (3 * a2 - 6 * a1)) * t + 3 * a1) * t;
}

function bezierSlope(t, a1, a2) {
  return 3 * (1 - 3 * a2 + 3 * a1) * t * t + 2 * (3 * a2 - 6 * a1) * t + 3 * a1;
}

function bezierParameter(x1, x2, x) {
  const samples = [];
  for (let i = 0; i < SPLINE_TABLE_SIZE; i++) {
    samples[i] = bezierAt(i * SAMPLE_STEP_SIZE, x1, x2);
  }
  let start = 0;
  let current = 1;
  const last = SPLINE_TABLE_SIZE - 1;
  while (current !== last && samples[current] <= x) {
    start += SAMPLE_STEP_SIZE;
    current += 1;
  }
  current -= 1;
  const denom = samples[current + 1] - samples[current];
  const dist = denom === 0 ? 0 : (x - samples[current]) / denom;
  let t = start + dist * SAMPLE_STEP_SIZE;
  const initialSlope = bezierSlope(t, x1, x2);
  if (initialSlope >= NEWTON_MIN_SLOPE) {
    for (let i = 0; i < NEWTON_ITERATIONS; i++) {
      const slope = bezierSlope(t, x1, x2);
      if (slope === 0) return t;
      t -= (bezierAt(t, x1, x2) - x) / slope;
    }
    return t;
  }
  if (initialSlope === 0) return t;
  let a = start;
  let b = start + SAMPLE_STEP_SIZE;
  for (let i = 0; i < SUBDIVISION_MAX_ITERATIONS; i++) {
    t = a + (b - a) / 2;
    const currentX = bezierAt(t, x1, x2) - x;
    if (currentX > 0) b = t;
    else a = t;
    if (Math.abs(currentX) <= SUBDIVISION_PRECISION) break;
  }
  return t;
}

function cubicEase(x1, y1, x2, y2, factor) {
  const t = bezierParameter(x1, x2, factor);
  return bezierAt(t, y1, y2);
}

function cubicValue(x1, y1, x2, y2, v0, v1, factor) {
  const t = bezierParameter(x1, x2, factor);
  const a = v1 + 3 * (y1 - y2) - v0;
  const b = 3 * (y2 - 2 * y1 + v0);
  const c = 3 * (y1 - v0);
  return ((a * t + b) * t + c) * t + v0;
}

function elasticAmplitude(amplitude, s, time) {
  if (amplitude < 1) {
    const span = Math.abs(s);
    const at = Math.abs(time);
    if (at < span && span > 0) {
      const l = at / span;
      return amplitude * l + (1 - l);
    }
  }
  return amplitude;
}

function elasticFactor(easing, amplitude, rawPeriod, factor) {
  const period = rawPeriod === 0 ? 0.5 : rawPeriod;
  const twoPi = 2 * Math.PI;
  const s = amplitude < 1
    ? period / 4
    : period / twoPi * Math.asin(1 / amplitude);
  if (easing === 0) {
    const time = factor - 1;
    const amp = elasticAmplitude(amplitude, s, time);
    return -(amp * Math.pow(2, 10 * time) * Math.sin((-time - s) * twoPi / period));
  }
  if (easing === 1) {
    const time = factor;
    const amp = elasticAmplitude(amplitude, s, time);
    return amp * Math.pow(2, -10 * time) * Math.sin((time - s) * twoPi / period) + 1;
  }
  if (easing === 2) {
    const time = factor * 2 - 1;
    const amp = elasticAmplitude(amplitude, s, time);
    if (time < 0) {
      return -0.5 * amp * Math.pow(2, 10 * time) * Math.sin((-time - s) * twoPi / period);
    }
    return 0.5 * amp * Math.pow(2, -10 * time) * Math.sin((time - s) * twoPi / period) + 1;
  }
  return factor;
}

function curveFactor(curve, t) {
  if (curve[0] === 2) return cubicEase(curve[1], curve[2], curve[3], curve[4], t);
  if (curve[0] === 3) return t;
  return elasticFactor(curve[1], curve[2], curve[3], t);
}

export function ease(from, to, t, interpolate, curve, numeric) {
  if (curve[0] === 3 && numeric) return cubicValue(curve[1], curve[2], curve[3], curve[4], from, to, t);
  const factor = curveFactor(curve, t);
  return numeric ? from + (to - from) * factor : interpolate(from, to, factor, true);
}
