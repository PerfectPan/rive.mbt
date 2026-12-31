import { scalarControls } from "./scalar.mjs";

function easeMixNumber(from, to, fraction) {
  const rest = Math.fround(1 - fraction);
  return Math.fround(Math.fround(to * fraction) + Math.fround(from * rest));
}

function easeColorChannel(from, to, shift, rest, fraction) {
  const x = (from >>> shift) & 255, y = (to >>> shift) & 255;
  const raw = Math.min(255, Math.max(0, Math.fround(
    Math.fround(x * rest) + Math.fround(y * fraction),
  )));
  return ((Math.floor(raw + 0.5) << shift) >>> 0);
}

function easeMixColor(from, to, fraction) {
  const rest = Math.fround(1 - fraction);
  return (easeColorChannel(from, to, 24, rest, fraction) |
    easeColorChannel(from, to, 16, rest, fraction) |
    easeColorChannel(from, to, 8, rest, fraction) |
    easeColorChannel(from, to, 0, rest, fraction)) >>> 0;
}

// Why: the default linear one-second converter advances before retargeting, so
// an interrupted tween keeps moving the next tween's starting point until it
// lands. Frame counting matches the portable player's per-frame threshold.
function easeStep(state, input, dt, color) {
  if (state.count < 2) state.count += dt > 0 ? 1 : 0;
  if (dt !== 0 && state.to !== state.current) {
    const step = Math.fround(dt);
    if (state.previous) {
      const previous = state.previous;
      const raw = Math.fround(previous.elapsed);
      const fraction = raw >= 1 ? 1 : raw;
      state.from = color
        ? easeMixColor(previous.from, previous.to, fraction)
        : easeMixNumber(previous.from, previous.to, fraction);
      if (fraction === 1) state.previous = null;
      else previous.elapsed = Math.fround(previous.elapsed + step);
    }
    if (state.elapsed >= 1) {
      state.current = state.to;
      state.previous = null;
      state.elapsed = 0;
    } else {
      state.elapsed = Math.fround(state.elapsed + step);
      const raw = Math.fround(state.elapsed);
      const fraction = raw >= 1 ? 1 : raw;
      state.current = color
        ? easeMixColor(state.from, state.to, fraction)
        : easeMixNumber(state.from, state.to, fraction);
    }
  }
  if (state.count < 2) {
    state.from = input;
    state.to = input;
    state.current = input;
  } else if (input !== state.to) {
    state.previous = state.elapsed !== 0 && state.to !== state.current
      ? { from: state.from, to: state.to, elapsed: state.elapsed }
      : null;
    state.from = state.current;
    state.to = input;
    state.elapsed = 0;
  }
  return state.current;
}

export function applyTimedScalar(pose, state, dt) {
  if (state.color) {
    const current = easeStep(state.color.ease, state.color.value, dt, true);
    for (const slot of state.color.targets) pose[slot] = current;
  }
  if (state.number) {
    pose[state.number.target] = easeStep(state.number.ease, state.number.value, dt, false);
  }
}

export { scalarControls };
