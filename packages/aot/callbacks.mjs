// Why: callback reporting follows the portable ClipClock ranges at Float
// precision. Keep it out of the core helper prelude unless a module uses it.
const f = Math.fround;
const MAX_EVENT_QUEUE = 256;

function closest(frames, fps, seconds, exactOffset) {
  const count = frames.length;
  if (!count) return 0;
  if (seconds > f(f(frames[count - 1]) / fps)) return count;
  let start = 0, end = count - 1;
  while (start <= end) {
    const mid = (start + end) >> 1;
    const at = f(f(frames[mid]) / fps);
    if (at < seconds) start = mid + 1;
    else if (at > seconds) end = mid - 1;
    else return mid + exactOffset;
  }
  return start;
}

function reportRange(clip, tracks, from, to, events) {
  if (!tracks.length || !events || from === to) return;
  const fps = f(clip.fps), start = f(clip.start);
  const fromExact = f(start / fps) === from ? 0 : 1;
  for (const track of tracks) {
    const frames = track.frames;
    if (!frames.length) continue;
    let index = closest(frames, fps, from, fromExact);
    const last = closest(frames, fps, to, 1);
    while (index < last) {
      if (events.length >= MAX_EVENT_QUEUE) return;
      events.push(track.name);
      index++;
    }
  }
}

export function advanceTimeline(advance, time, dt, clip, speed, tracks, events) {
  if (!clip || !dt) {
    advance(time, dt, clip, speed);
    return;
  }
  const fps = f(clip.fps), start = f(clip.start), end = f(clip.end);
  const previous = time.seconds ?? f(start / fps);
  const delta = f(f(f(dt) * speed) * clip.speed);
  advance(time, dt, clip, speed);
  if (!delta) return;
  const next = f(previous + delta);
  const frames = f(next * fps);
  if (!Number.isFinite(frames)) {
    time.seconds = undefined;
    time.direction = 1;
    return;
  }
  reportRange(clip, tracks, previous, next, events);
  if (clip.mode === 1 && frames >= end) {
    reportRange(clip, tracks, 0, time.seconds, events);
  }
}
