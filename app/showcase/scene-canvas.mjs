// Canvas 2D view for the Paper Lake showcase.
//
// Each frame asks the MoonBit scene core (`showcaseLayers`) for the same 2D
// projection the WebGL stage uses and paints it with the shared paper-cut
// recipe in `layers.mjs`, preserving the projection aspect ratio on any
// viewport. The view owns its animation clock, the 900 ms mode transition,
// pointer easing, pause and reduced-motion rules, and its device-pixel budget.

import { showcaseLayers } from "../../_build/js/release/build/internal/showcase/showcase.js";
import { drawLayers } from "./layers.mjs";

const TRANSITION_MS = 900;
const PIXEL_BUDGET = 3200000;
const HAS_RAF =
  typeof globalThis.requestAnimationFrame === "function" &&
  typeof globalThis.cancelAnimationFrame === "function";

const clamp = (value, lo, hi) => (value < lo ? lo : value > hi ? hi : value);

function clampMode(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return 0;
  return clamp(Math.round(n), 0, 2);
}

function easeInOut(t) {
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

function nowMs() {
  return typeof performance !== "undefined" &&
    typeof performance.now === "function"
    ? performance.now()
    : Date.now();
}

export function createCanvasScene({ canvas, mode = 0, reduced = false, onStatus } = {}) {
  if (!canvas || typeof canvas.getContext !== "function") {
    throw new Error("createCanvasScene requires a canvas element");
  }
  const ctx = canvas.getContext("2d", { alpha: false });
  if (!ctx) throw new Error("Canvas 2D context unavailable");

  let settledMode = clampMode(mode);
  let fromMode = settledMode;
  let toMode = settledMode;
  let mix = 1;
  let transitionActive = false;
  let transitionStart = 0;

  let reducedMotion = !!reduced;
  let paused = false;
  let disposed = false;

  let clock = 0;
  let pointerX = 0;
  let pointerY = 0;
  let targetX = 0;
  let targetY = 0;

  let rafId = 0;
  let lastTick = 0;
  let pixelWidth = 0;
  let pixelHeight = 0;
  let quality = 1;
  let frameAccum = 0;
  let frameCount = 0;

  let statusReady = false;
  let lastError = "";
  let initializing = true;
  let resizeObserver = null;
  let windowResizeAttached = false;

  function report(state, message) {
    if (typeof onStatus !== "function") return;
    const payload = { kind: "canvas2d", state };
    if (message) payload.message = String(message);
    try {
      onStatus(payload);
    } catch {
      // A host status handler must never break rendering.
    }
  }

  function reportError(error) {
    const message = String(error && error.message ? error.message : error);
    if (message === lastError) return;
    lastError = message;
    report("error", message);
  }

  function measure() {
    let cssW = 0;
    let cssH = 0;
    try {
      const rect = canvas.getBoundingClientRect();
      if (rect && rect.width > 0) cssW = rect.width;
      if (rect && rect.height > 0) cssH = rect.height;
    } catch {
      cssW = 0;
      cssH = 0;
    }
    if (!cssW) cssW = canvas.width || 960;
    if (!cssH) cssH = canvas.height || 540;
    cssW = Math.max(1, Math.round(cssW));
    cssH = Math.max(1, Math.round(cssH));

    const device =
      typeof globalThis.devicePixelRatio === "number" &&
      globalThis.devicePixelRatio > 0
        ? globalThis.devicePixelRatio
        : 1;
    // The pixel budget caps DPR from above and may push it below 1 on large
    // displays, so the backing store never exceeds the budget.
    const cap = Math.sqrt((PIXEL_BUDGET * quality) / Math.max(1, cssW * cssH));
    const dpr = Math.min(device, 2, cap);
    const w = Math.max(1, Math.round(cssW * dpr));
    const h = Math.max(1, Math.round(cssH * dpr));
    if (w !== pixelWidth || h !== pixelHeight) {
      pixelWidth = w;
      pixelHeight = h;
      canvas.width = w;
      canvas.height = h;
      return true;
    }
    return false;
  }

  function renderFrame() {
    if (disposed) return false;
    let record;
    try {
      record = JSON.parse(
        showcaseLayers(
          clock,
          fromMode,
          toMode,
          mix,
          reducedMotion ? 0 : pointerX,
          reducedMotion ? 0 : pointerY,
          reducedMotion,
        ),
      );
    } catch (error) {
      if (initializing) throw error;
      reportError(error);
      return false;
    }
    try {
      drawLayers(ctx, record, pixelWidth, pixelHeight);
    } catch (error) {
      if (initializing) throw error;
      reportError(error);
      return false;
    }
    lastError = "";
    if (!statusReady) {
      statusReady = true;
      report("ready");
    }
    return true;
  }

  function cancelRaf() {
    if (rafId && HAS_RAF) {
      try {
        globalThis.cancelAnimationFrame(rafId);
      } catch {
        // ignore
      }
    }
    rafId = 0;
    lastTick = 0;
  }

  function snapTransition() {
    if (!transitionActive) return;
    transitionActive = false;
    fromMode = toMode;
    settledMode = toMode;
    mix = 1;
  }

  function adaptQuality(dt) {
    frameAccum += dt;
    frameCount += 1;
    if (frameCount < 60) return;
    const average = frameAccum / frameCount;
    frameAccum = 0;
    frameCount = 0;
    if (average > 30 && quality > 0.56) {
      quality = Math.max(0.56, quality * 0.8);
      measure();
    } else if (average < 14 && quality < 1) {
      quality = Math.min(1, quality * 1.12);
      measure();
    }
  }

  function tick(stamp) {
    rafId = 0;
    if (disposed) return;
    if (paused || reducedMotion) {
      // A static state never keeps an animation loop alive.
      lastTick = 0;
      renderFrame();
      return;
    }
    const now =
      typeof stamp === "number" && Number.isFinite(stamp) ? stamp : nowMs();
    const dt =
      lastTick > 0 && now >= lastTick ? Math.min(64, now - lastTick) : 16;
    lastTick = now;

    if (transitionActive) {
      const progress = clamp((now - transitionStart) / TRANSITION_MS, 0, 1);
      mix = easeInOut(progress);
      if (progress >= 1) {
        transitionActive = false;
        fromMode = toMode;
        settledMode = toMode;
        mix = 1;
      }
    }

    clock += dt;
    adaptQuality(dt);

    const ease = 1 - Math.exp(-dt / 130);
    pointerX += (targetX - pointerX) * ease;
    pointerY += (targetY - pointerY) * ease;
    if (Math.abs(targetX - pointerX) < 0.0012) pointerX = targetX;
    if (Math.abs(targetY - pointerY) < 0.0012) pointerY = targetY;

    if (!renderFrame()) {
      lastTick = 0;
      return;
    }
    if (HAS_RAF && !disposed) schedule();
    else lastTick = 0;
  }

  function schedule() {
    if (disposed || rafId) return;
    if (paused || reducedMotion) return;
    if (HAS_RAF) rafId = globalThis.requestAnimationFrame(tick);
    else tick(nowMs());
  }

  function setMode(next, options = {}) {
    if (disposed) return;
    const m = clampMode(next);
    const immediate = !!(options && options.immediate);
    if (paused || reducedMotion || immediate) {
      if (
        !transitionActive &&
        settledMode === m &&
        fromMode === m &&
        toMode === m &&
        mix === 1
      ) {
        return;
      }
      cancelRaf();
      transitionActive = false;
      settledMode = m;
      fromMode = m;
      toMode = m;
      mix = 1;
      renderFrame();
      if (immediate && !paused && !reducedMotion) schedule();
      return;
    }
    if (transitionActive) {
      if (toMode === m) return;
      // Retarget from the closer endpoint so an interrupted change never jumps.
      fromMode = mix >= 0.5 ? toMode : fromMode;
    } else {
      if (settledMode === m) return;
      fromMode = settledMode;
    }
    toMode = m;
    mix = 0;
    transitionStart = nowMs();
    transitionActive = true;
    schedule();
  }

  function setPaused(value) {
    if (disposed) return;
    const next = !!value;
    if (paused === next) return;
    paused = next;
    if (paused) {
      // Freeze immediately: cancel any pending frame, settle the pose and
      // draw once, then leave no RAF queued.
      cancelRaf();
      snapTransition();
      pointerX = targetX;
      pointerY = targetY;
      renderFrame();
    } else {
      lastTick = 0;
      if (reducedMotion) renderFrame();
      else schedule();
    }
  }

  function setReduced(value) {
    if (disposed) return;
    const next = !!value;
    if (reducedMotion === next) return;
    reducedMotion = next;
    if (reducedMotion) {
      cancelRaf();
      snapTransition();
      pointerX = 0;
      pointerY = 0;
      targetX = 0;
      targetY = 0;
      renderFrame();
    } else {
      lastTick = 0;
      if (paused) renderFrame();
      else schedule();
    }
  }

  function setPointer(x, y) {
    if (disposed || reducedMotion) return;
    const nx = clamp(Number(x) || 0, -1, 1);
    const ny = clamp(Number(y) || 0, -1, 1);
    if (nx === targetX && ny === targetY) return;
    targetX = nx;
    targetY = ny;
    if (paused || !HAS_RAF) {
      // Static single refresh while paused.
      pointerX = nx;
      pointerY = ny;
      renderFrame();
      return;
    }
    schedule();
  }

  function resize() {
    if (disposed) return;
    measure();
    if (paused || reducedMotion) {
      cancelRaf();
      renderFrame();
      return;
    }
    if (!HAS_RAF) {
      renderFrame();
      return;
    }
    schedule();
  }

  function onLost(event) {
    if (event && typeof event.preventDefault === "function") {
      try {
        event.preventDefault();
      } catch {
        // ignore
      }
    }
    report("lost", "Canvas context lost");
  }

  function onRestored() {
    lastError = "";
    report("ready");
    if (paused || reducedMotion) renderFrame();
    else schedule();
  }

  function onResize() {
    resize();
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    cancelRaf();
    if (resizeObserver) {
      try {
        resizeObserver.disconnect();
      } catch {
        // ignore
      }
      resizeObserver = null;
    }
    try {
      if (windowResizeAttached) globalThis.removeEventListener("resize", onResize);
      canvas.removeEventListener("contextlost", onLost);
      canvas.removeEventListener("contextrestored", onRestored);
    } catch {
      // ignore
    }
  }

  if (typeof canvas.addEventListener === "function") {
    try {
      canvas.addEventListener("contextlost", onLost);
      canvas.addEventListener("contextrestored", onRestored);
    } catch {
      // ignore
    }
  }
  try {
    if (typeof ResizeObserver === "function") {
      resizeObserver = new ResizeObserver(onResize);
      resizeObserver.observe(canvas);
    } else if (typeof globalThis.addEventListener === "function") {
      globalThis.addEventListener("resize", onResize);
      windowResizeAttached = true;
    }
  } catch {
    resizeObserver = null;
    windowResizeAttached = false;
  }

  measure();
  try {
    renderFrame();
  } catch (error) {
    // A first frame that cannot be produced falls back to the inline poster.
    dispose();
    throw error;
  } finally {
    initializing = false;
  }
  if (!paused && !reducedMotion) schedule();

  return {
    kind: "canvas2d",
    setMode,
    setPaused,
    setReduced,
    setPointer,
    resize,
    dispose,
  };
}
