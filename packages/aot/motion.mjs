// Why: folded animation clocks round each operation to single precision. Blend
// sources and outgoing states instead sample elapsed time in frame space.
const f = Math.fround;
export const clamp = value => Math.min(1, Math.max(0, value));
export const clock = () => ({ elapsed: 0, reference: 0, seconds: undefined, direction: 1 });

export function advance(time, dt, clip, speed = 1) {
  time.elapsed += dt;
  time.reference = f(time.reference + f(dt));
  if (!clip || !dt) return;
  const { fps, fold } = clip;
  const start = f(clip.start), end = f(clip.end);
  const range = f(end - start);
  const delta = f(f(f(dt) * speed) * clip.speed) * time.direction;
  const previous = time.seconds ?? f((clip.speed * speed < 0 ? end : start) / fps);
  time.seconds = f(previous + delta);
  if (!delta) return;
  const frame = f(time.seconds * fps);
  if (range <= 0) {
    time.seconds = f(start / fps);
    return;
  }
  const forward = delta > 0;
  if (fold) {
    fold(time, frame, forward, fps, start, end, range);
  } else if (forward ? frame > end : frame < start) {
    time.seconds = f((forward ? end : start) / fps);
  }
}

export function loop(time, frame, forward, fps, start, end, range) {
  if (forward ? frame >= end : frame <= start) {
    const tail = f(Math.abs(f(frame - start)) % range);
    time.seconds = f(f(forward ? start + tail : end - tail) / fps);
  }
}

export function bounce(time, frame, forward, fps, start, end, range) {
  for (let i = 0; i < 64; i++) {
    if (forward ? frame < end : frame >= start) return;
    const boundary = forward ? end : start;
    frame = f(boundary + f(boundary - frame));
    time.seconds = f(frame / fps);
    time.direction *= -1;
    forward = !forward;
  }
  if (forward ? frame >= end : frame < start) {
    const phase = f(Math.abs(f(frame - start)) % (2 * range));
    if (forward === (phase === 0 || phase >= range)) time.direction *= -1;
    time.seconds = f(f(start + Math.min(phase, f(2 * range - phase))) / fps);
  }
}

function position(c, t, speed, seconds, machine) {
  const { fps, start, end } = c;
  const span = end - start, rate = speed * c.speed;
  if (!(span > 0)) return start;
  let p = t.elapsed * fps * Math.abs(rate);
  const whole = Math.round(p);
  if (machine && Math.abs(rate) === 1 && Math.abs(p - whole) < 1e-6) {
    p = f(t.reference * fps) >= f(whole) ? whole : whole - 1e-6;
  }
  const turns = Math.floor(p / span), tail = p - turns * span;
  const distance = c.mode === 0 ? Math.min(p, span) : c.mode === 2 && turns % 2 ? span - tail : tail;
  let frame = rate < 0 ? end - distance : start + distance;
  if (c.quantize) frame = Math.floor(frame);
  if (seconds === undefined) return frame;
  const nearest = Math.round(f(seconds * fps));
  if (f(nearest / fps) === seconds) return nearest;
  return f(frame / fps) === seconds ? frame : seconds * fps;
}

export function apply(c, t, weight = 1, speed = 1, folded = true, machine = true) {
  if (!c) return [-1, 0, 0];
  let seconds = folded ? t.seconds : undefined;
  if (seconds !== undefined && c.quantize) seconds = f(Math.floor(f(seconds * c.fps)) / c.fps);
  const frame = position(c, t, speed, seconds, machine);
  if (weight) c.sample(frame, seconds, weight);
  return [c.id, frame, speed * c.speed];
}

export function mix(a, b, t) {
  return t === 1 ? b : a + (b - a) * t;
}

export function color(a, b, t, track = false) {
  if (t === 1) return b;
  let value = 0;
  for (let i = 0; i < 32; i += 8) {
    const x = a >>> i & 255, y = b >>> i & 255;
    const v = track ? x * (1 - t) + y * t : mix(x, y, t);
    value |= Math.round(Math.max(0, Math.min(255, v))) << i;
  }
  return value >>> 0;
}

function find(keys, frame, fps) {
  let left = 0, right = keys.length / 3;
  while (left < right) {
    const i = (left + right) >> 1;
    const at = fps ? f(f(keys[i * 3]) / fps) : keys[i * 3];
    if (at < frame) left = i + 1;
    else right = i;
  }
  return left * 3;
}

export function sample(keys, frame, seconds, fps, interpolate = mix, ease, curves, numeric) {
  if (seconds !== undefined) {
    const i = find(keys, seconds, fps);
    if (i < keys.length) {
      const end = f(f(keys[i]) / fps);
      if (end === seconds) return keys[i + 1];
      // Why: only a linear key uses the single-precision seconds path.
      if (i && keys[i - 1] === 1) {
        const start = f(f(keys[i - 3]) / fps);
        const t = f(f(seconds - start) / f(end - start));
        return f(keys[i - 2] + f(f(keys[i + 1] - keys[i - 2]) * t));
      }
    }
  }
  if (frame <= keys[0]) return keys[1];
  if (frame >= keys[keys.length - 3]) return keys[keys.length - 2];
  const i = find(keys, frame);
  if (frame === keys[i]) return keys[i + 1];
  const code = keys[i - 1];
  if (!code) return keys[i - 2];
  const t = (frame - keys[i - 3]) / (keys[i] - keys[i - 3]);
  const from = keys[i - 2], to = keys[i + 1];
  return code === 1
    ? interpolate(from, to, t, true)
    : ease(from, to, t, interpolate, curves[code - 2], numeric);
}

export function spill([clip, speed], elapsed, dt) {
  if (!dt || !clip) return 0;
  const span = (clip.end - clip.start) / clip.fps;
  const rate = Math.abs(speed * clip.speed);
  if (!span || !rate) return 0;
  const start = elapsed * rate, distance = dt * rate;
  if (!clip.mode) {
    return start >= span || start + distance <= span ? 0 : (start + distance - span) / Math.abs(clip.speed);
  }
  const total = start % span + distance;
  if (total < span) return 0;
  return total % span / (clip.mode === 2 ? 1 : Math.abs(clip.speed));
}

// Why: the player's EventQueue keeps the first 256 reports per evaluation.
const MAX_EVENT_QUEUE = 256;
// Why: the departing animation continues to advance until the mix completes.
export function layer(pose, states, entry, next) {
  let selected = entry, time = clock(), previous, duration, weight = 1, saved;
  function paint() {
    if (previous) {
      for (const [slot, value] of saved) pose[slot] = value;
      apply(previous.clip, previous.time, 1, previous.speed, false);
    }
    const [clip, speed] = states[selected];
    return apply(clip, time, weight, speed);
  }
  return (dt, contributions, events) => {
    const state = states[selected];
    let carry = spill(state, time.elapsed, dt);
    advance(time, dt, ...state);
    if (previous) {
      advance(previous.time, dt);
      weight = clamp(f(weight + f(f(dt) / duration)));
      if (weight === 1) previous = saved = undefined;
    }
    let result = paint();
    const used = [];
    for (let i = 0; i < 101 && !previous; i++) {
      const edge = next(selected, used, time.reference);
      if (!edge) break;
      const [clip, speed] = states[selected];
      selected = edge[0];
      const target = states[selected];
      if (target[2] && events) {
        for (const name of target[2]) {
          if (events.length >= MAX_EVENT_QUEUE) break;
          events.push(name);
        }
      }
      if (edge[1]) {
        duration = f(f(edge[1]) / 1000);
        weight = 0;
        previous = { clip, speed, time };
        saved = [...(clip?.slots ?? []), ...(target[0]?.slots ?? [])].map(i => [i, pose[i]]);
      }
      time = clock();
      advance(time, carry, ...target);
      carry = spill(target, 0, carry);
      result = paint();
    }
    return result;
  };
}
export const nestedClock = () => ({ seconds: undefined, direction: 1 });

export function nested(time, dt, clip, speed, playing, target) {
  if (!clip) return;
  const fps = f(clip.fps);
  if (fps > 0 && Number.isFinite(fps)) {
    const start = f(clip.start), end = f(clip.end);
    const speedF = f(speed), clipSpeed = f(clip.speed);
    const forward = clipSpeed >= 0;
    const step = playing ? f(f(f(dt) * speedF) * clipSpeed) : 0;
    const previous = time.seconds !== undefined ? time.seconds
      : f((forward ? start : end) / fps);
    const delta = time.direction === 1 ? step : -step;
    if (delta === 0) {
      time.seconds = previous;
    } else {
      const next = f(previous + delta);
      let frames = f(next * fps);
      if (!Number.isFinite(frames)) {
        time.seconds = undefined;
        time.direction = 1;
      } else {
        time.seconds = next;
        const range = f(end - start);
        if (range <= 0) {
          time.seconds = f(start / fps);
        } else {
          const increasing = delta > 0;
          if (clip.mode === 1) {
            loop(time, frames, increasing, fps, start, end, range);
          } else if (clip.mode === 2) {
            bounce(time, frames, increasing, fps, start, end, range);
          } else if (clip.mode === 0) {
            if ((increasing && frames > end) || (!increasing && frames < start)) {
              time.seconds = f((increasing ? end : start) / fps);
            }
          } else {
            time.seconds = f(Math.min(end, Math.max(start, frames)) / fps);
          }
        }
      }
    }
  }
  let seconds, frame;
  if (time.seconds !== undefined && clip.fps > 0) {
    let q = time.seconds;
    if (clip.quantize) q = f(Math.floor(f(q * fps)) / fps);
    seconds = q;
    const nearest = Math.round(f(q * fps));
    frame = f(nearest / fps) === q ? nearest : q * clip.fps;
  } else {
    const start = clip.start, end = clip.end, span = end - start;
    if (span <= 0) {
      frame = start;
    } else {
      const rate = clip.speed * speed;
      let result = rate < 0 ? end : start;
      if (clip.quantize) result = Math.floor(result);
      frame = result;
    }
  }
  clip.sample(frame, seconds, 1, target);
}
