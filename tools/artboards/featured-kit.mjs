// Pure authoring helpers shared by the three featured scenes.
// No Node or browser APIs belong here: build scripts only consume the bytes.
import { rgb } from "./format.mjs";

export const TAU = Math.PI * 2;

export const clamp = (value, lo, hi) => Math.max(lo, Math.min(hi, value));
export const smooth = (t) => t * t * (3 - 2 * t);

// Dynamic opacity keyframes (property 18) must stay inside [0, 1]. Only that
// property is touched; every other track keeps its authored value.
export function clampOpacity(tracks) {
  return tracks.map(([target, prop, keys]) => {
    if (prop !== 18) return [target, prop, keys];
    return [target, prop, keys.map(([frame, value, ...rest]) => [
      frame, clamp(value, 0, 1), ...rest,
    ])];
  });
}

// Periodic sine keyframes. Integer cycles ensure a seamless full-loop seam.
export function wave(duration, base, amp, cycles = 1, phase = 0, steps = 24) {
  return Array.from({ length: steps + 1 }, (_, i) => [
    Math.round((duration * i) / steps),
    base + amp * Math.sin(TAU * (i / steps * cycles + phase)),
  ]);
}

// Periodic keyframes that sample a second harmonic for less mechanical sway.
export function wave2(duration, base, amp, cycles, phase = 0, steps = 24, amp2 = 0) {
  return Array.from({ length: steps + 1 }, (_, i) => {
    const t = i / steps;
    const v = base + amp * Math.sin(TAU * (t * cycles + phase)) +
      amp2 * Math.sin(TAU * (t * cycles * 2 + phase * 1.7));
    return [Math.round(duration * t), v];
  });
}

export function spin(duration, turns, start = 0, steps = 8) {
  return Array.from({ length: steps + 1 }, (_, i) => [
    Math.round((duration * i) / steps),
    start + (TAU * turns * i) / steps,
  ]);
}

// Compact periodic sampling for AOT record budgets; same keys as the wrappers
// previously local to aurora and foundry.
export const compactWave = (duration, base, amp, cycles = 1, phase = 0) => {
  if (amp === 0 || cycles === 0) return [[0, base]];
  return wave(duration, base, amp, cycles, phase,
    cycles <= 1 ? 8 : Math.min(10, cycles * 4));
};

// Stroked circular ring returning both the shape id and its solid colour id.
export function ringAt(board, parent, x, y, d, color, width, extra = {}) {
  const shape = board.add(3, { 5: parent, 13: x, 14: y, ...extra });
  board.add(4, { 5: shape, 20: d, 21: d });
  const c = board.paint(shape, color, width);
  return { id: shape, color: c };
}

export function radial(b, parent, x1, y1, x2, y2, colors) {
  const fill = b.add(20, { 5: parent });
  const grad = b.add(17, { 5: fill, 42: x1, 33: y1, 34: x2, 35: y2 });
  return colors.map((c, i) => b.add(19, { 5: grad, 38: rgb(c), 39: i / (colors.length - 1) }));
}

// Four-point soft star used in sky, water and magic accents.
export function sparkle(b, parent, x, y, size, color, extra = {}) {
  const k = size * 0.26;
  return b.path(parent, color, [
    [x, y - size], [x + k, y - k], [x + size, y], [x + k, y + k],
    [x, y + size], [x - k, y + k], [x - size, y], [x - k, y - k],
  ], 0, extra);
}
