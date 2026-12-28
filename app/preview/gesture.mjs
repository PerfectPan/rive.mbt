export const TOUCH_SLOP = 6;

function delta(start, next) {
  if (!start || !next) return null;
  const dx = Number(next.clientX) - Number(start.clientX);
  const dy = Number(next.clientY) - Number(start.clientY);
  if (!Number.isFinite(dx) || !Number.isFinite(dy)) return null;
  return { dx, dy, distance: Math.hypot(dx, dy) };
}

export function touchIntent(start, next) {
  const d = delta(start, next);
  if (!d || d.distance <= TOUCH_SLOP) return "pending";
  return Math.abs(d.dx) > Math.abs(d.dy) ? "horizontal" : "vertical";
}

export function touchReleaseIsTap(start, end) {
  const d = delta(start, end);
  return Boolean(d && d.distance <= TOUCH_SLOP);
}

export function allowsBoardWheel(event) {
  return Boolean(
    event &&
    event.altKey &&
    !event.ctrlKey &&
    !event.metaKey
  );
}
