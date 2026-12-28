export const PICKER_VIEWPORT_MARGIN = 8;
export const PICKER_GAP = 4;
export const PICKER_PREFERRED_WIDTH = 240;
export const PICKER_MIN_HEIGHT = 160;

function finite(value, fallback = 0) {
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

export function isTriggerVisible(trigger, viewport, margin = 0) {
  if (!trigger || !viewport) return false;
  const width = finite(trigger.width);
  const height = finite(trigger.height);
  if (width <= 0 || height <= 0) return false;
  const vw = finite(viewport.width);
  const vh = finite(viewport.height);
  if (vw <= 0 || vh <= 0) return false;
  const vLeft = finite(viewport.left) + finite(margin);
  const vTop = finite(viewport.top) + finite(margin);
  const vRight = finite(viewport.left) + vw - finite(margin);
  const vBottom = finite(viewport.top) + vh - finite(margin);
  const left = finite(trigger.left);
  const top = finite(trigger.top);
  const right = left + width;
  const bottom = top + height;
  return right > vLeft && left < vRight && bottom > vTop && top < vBottom;
}

/**
 * Pure fixed-menu geometry in viewport coordinates.
 *
 * Inputs are compared after subtracting the visual viewport offset so pinch
 * zoom/pan on mobile stays consistent. The returned coordinates are in the
 * same space as the trigger rect, ready for `position: fixed`.
 */
export function computeMenuGeometry({
  trigger,
  viewport,
  preferredWidth = PICKER_PREFERRED_WIDTH,
  margin = PICKER_VIEWPORT_MARGIN,
  gap = PICKER_GAP,
  minHeight = PICKER_MIN_HEIGHT,
  maxHeight = Infinity,
} = {}) {
  const t = trigger || {};
  const v = viewport || {};
  const vLeft = finite(v.left);
  const vTop = finite(v.top);
  const vw = Math.max(0, finite(v.width));
  const vh = Math.max(0, finite(v.height));
  const marginPx = Math.max(0, finite(margin));
  const gapPx = Math.max(0, finite(gap));
  const triggerWidth = Math.max(0, finite(t.width));
  const triggerHeight = Math.max(0, finite(t.height));
  const triggerLeft = finite(t.left);
  const triggerTop = finite(t.top);
  const preferred = Math.max(0, finite(preferredWidth));

  const availableWidth = Math.max(0, vw - marginPx * 2);
  const width = availableWidth > 0
    ? Math.min(Math.max(triggerWidth, preferred), availableWidth)
    : 0;

  const localLeft = triggerLeft - vLeft;
  const maxLeft = Math.max(marginPx, vw - width - marginPx);
  const clampedLeft = Math.min(Math.max(localLeft, marginPx), maxLeft);
  const left = vLeft + clampedLeft;

  const localTop = triggerTop - vTop;
  const belowStart = localTop + triggerHeight + gapPx;
  const below = Math.max(0, vh - belowStart - marginPx);
  const above = Math.max(0, localTop - gapPx - marginPx);
  const placeAbove = below < Math.max(0, finite(minHeight)) && above > below;
  const available = placeAbove ? above : below;
  const limit = Math.max(0, Math.min(available, finite(maxHeight, available)));
  const height = Math.min(available, limit);

  let top;
  if (placeAbove) {
    top = triggerTop - gapPx - height;
  } else {
    top = triggerTop + triggerHeight + gapPx;
  }
  const minTop = vTop + marginPx;
  const maxTop = Math.max(minTop, vTop + vh - marginPx - height);
  top = Math.min(Math.max(top, minTop), maxTop);

  return {
    left,
    top,
    width,
    height,
    maxHeight: height,
    placement: placeAbove ? "above" : "below",
    availableAbove: above,
    availableBelow: below,
  };
}
