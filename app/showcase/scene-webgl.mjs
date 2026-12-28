// WebGL2 view for the Paper Lake showcase. Geometry and scene state come from
// the MoonBit core; this module only owns GPU drawing and the frame clock.
import { showcaseManifest, showcaseFrame } from "../../_build/js/release/build/internal/showcase/showcase.js";
import { prepareManifest } from "./webgl/manifest.mjs";
import { parseFrame } from "./webgl/frame.mjs";
import { createRenderer } from "./webgl/renderer.mjs";

const TRANSITION_MS = 900;
const PIXEL_BUDGET = 3400000;
const HAS_RAF = typeof globalThis.requestAnimationFrame === "function" &&
  typeof globalThis.cancelAnimationFrame === "function";

function clampMode(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.min(2, Math.max(0, Math.round(n)));
}
function clampUnit(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(-1, n));
}
function easeInOut(t) {
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}
function nowMs() {
  return typeof performance !== "undefined" && typeof performance.now === "function"
    ? performance.now() : Date.now();
}

export function createWebGLScene({ canvas, mode = 0, reduced = false, onStatus } = {}) {
  if (!canvas || typeof canvas.getContext !== "function") {
    throw new Error("createWebGLScene requires a canvas element");
  }
  let lastError = "", statusReady = false;
  function report(state, message) {
    if (typeof onStatus !== "function") return;
    const payload = { kind: "webgl2", state };
    if (message) payload.message = String(message);
    try { onStatus(payload); } catch { /* host handler must not break rendering */ }
  }
  function reportError(error) {
    const msg = String(error && error.message ? error.message : error);
    if (msg === lastError) return;
    lastError = msg;
    report("error", msg);
  }

  let gl = null;
  try {
    gl = canvas.getContext("webgl2", {
      alpha: false, antialias: false, depth: true, stencil: false,
      premultipliedAlpha: false, preserveDrawingBuffer: false, powerPreference: "high-performance",
    });
  } catch { gl = null; }
  if (!gl) {
    const error = new Error("WebGL2 context unavailable");
    reportError(error);
    throw error;
  }
  let manifest = null, renderer = null;
  try {
    manifest = prepareManifest(showcaseManifest());
    renderer = createRenderer(gl, manifest);
  } catch (error) {
    reportError(error);
    throw error;
  }

  let settledMode = clampMode(mode), fromMode = settledMode, toMode = settledMode;
  let mix = 1, transitionActive = false, transitionStart = 0;
  let reducedMotion = !!reduced, paused = false, disposed = false, contextLost = false;
  let clock = 0, pointerX = 0, pointerY = 0, targetX = 0, targetY = 0;
  let rafId = 0, lastTick = 0, sized = false, quality = 1;
  let pixelWidth = 0, pixelHeight = 0, sizedW = 0, sizedH = 0, sizedQ = 0;
  let frameAccum = 0, frameCount = 0;
  let listenersAttached = false, renderFailed = false;

  const canAnimate = () =>
    !disposed && !contextLost && !renderFailed && !paused && !reducedMotion;

  function stopRaf() {
    if (rafId) {
      try { globalThis.cancelAnimationFrame(rafId); } catch { /* ignore */ }
      rafId = 0;
    }
    lastTick = 0;
  }

  function measure() {
    let cssW = 0, cssH = 0;
    try {
      const rect = canvas.getBoundingClientRect();
      if (rect) { cssW = rect.width || 0; cssH = rect.height || 0; }
    } catch { cssW = 0; cssH = 0; }
    if (!cssW) cssW = canvas.clientWidth || canvas.width || 1;
    if (!cssH) cssH = canvas.clientHeight || canvas.height || 1;
    cssW = Math.max(1, cssW);
    cssH = Math.max(1, cssH);
    const device = typeof globalThis.devicePixelRatio === "number" ? globalThis.devicePixelRatio : 1;
    const baseDpr = Math.min(Math.max(device, 1), 2);
    const budget = PIXEL_BUDGET * quality;
    const scale = Math.min(baseDpr, Math.sqrt(budget / (cssW * cssH)));
    let w = Math.max(1, Math.floor(cssW * scale));
    let h = Math.max(1, Math.floor(cssH * scale));
    if (w * h > budget) {
      const k = Math.sqrt(budget / (w * h)) * 0.999;
      w = Math.max(1, Math.floor(w * k));
      h = Math.max(1, Math.floor(h * k));
    }
    if (w !== pixelWidth || h !== pixelHeight || canvas.width !== w || canvas.height !== h) {
      pixelWidth = w; pixelHeight = h;
      canvas.width = w; canvas.height = h;
    }
    if (pixelWidth !== sizedW || pixelHeight !== sizedH || quality !== sizedQ) {
      sizedW = pixelWidth; sizedH = pixelHeight; sizedQ = quality;
      renderer.setSize(pixelWidth, pixelHeight, quality);
    }
  }

  function renderFrame() {
    if (disposed || contextLost || !renderer) return;
    if (!sized) { measure(); sized = true; }
    try {
      const frame = parseFrame(showcaseFrame(
        clock, fromMode, toMode, mix,
        reducedMotion ? 0 : pointerX, reducedMotion ? 0 : pointerY, reducedMotion,
      ));
      renderer.draw(frame);
    } catch (error) {
      renderFailed = true;
      reportError(error);
      return;
    }
    renderFailed = false;
    lastError = "";
    if (!statusReady) { statusReady = true; report("ready"); }
  }

  function adaptQuality(dt) {
    frameAccum += dt; frameCount += 1;
    if (frameCount < 60) return;
    const avg = frameAccum / frameCount;
    frameAccum = 0; frameCount = 0;
    if (avg > 30 && quality > 0.56) { quality = Math.max(0.56, quality * 0.8); measure(); }
    else if (avg < 14 && quality < 1) { quality = Math.min(1, quality * 1.12); measure(); }
  }

  function schedule() {
    if (disposed || contextLost || rafId || !canAnimate()) return;
    if (HAS_RAF) rafId = globalThis.requestAnimationFrame(tick);
    else tick(nowMs());
  }

  function tick(stamp) {
    rafId = 0;
    if (disposed || contextLost || paused || reducedMotion) return;
    const now = typeof stamp === "number" && Number.isFinite(stamp) ? stamp : nowMs();
    const dt = lastTick > 0 && now >= lastTick ? Math.min(64, now - lastTick) : 16;
    lastTick = now;
    if (transitionActive) {
      const progress = Math.min(1, Math.max(0, (now - transitionStart) / TRANSITION_MS));
      mix = easeInOut(progress);
      if (progress >= 1) {
        transitionActive = false; fromMode = toMode; settledMode = toMode; mix = 1;
      }
    }
    clock += dt;
    adaptQuality(dt);
    const ease = 1 - Math.exp(-dt / 130);
    pointerX += (targetX - pointerX) * ease;
    pointerY += (targetY - pointerY) * ease;
    if (Math.abs(targetX - pointerX) < 0.0012) pointerX = targetX;
    if (Math.abs(targetY - pointerY) < 0.0012) pointerY = targetY;
    renderFrame();
    if (canAnimate()) schedule();
    else lastTick = 0;
  }

  function setMode(next, options = {}) {
    if (disposed) return;
    const m = clampMode(next);
    const immediate = !!(options && options.immediate);
    if (reducedMotion || immediate) {
      if (!transitionActive && settledMode === m && mix === 1) return;
      transitionActive = false; settledMode = m; fromMode = m; toMode = m; mix = 1;
      renderFailed = false;
      stopRaf();
      renderFrame();
      return;
    }
    if (transitionActive) {
      if (toMode === m) return;
      fromMode = mix >= 0.5 ? toMode : fromMode;
    } else {
      if (settledMode === m) return;
      fromMode = settledMode;
    }
    toMode = m; mix = 0; transitionStart = nowMs(); transitionActive = true;
    renderFailed = false;
    if (canAnimate()) schedule();
  }
  function setPaused(value) {
    if (disposed) return;
    const next = !!value;
    if (paused === next) return;
    paused = next; renderFailed = false;
    stopRaf();
    if (paused) renderFrame();
    else if (!reducedMotion) schedule();
    else renderFrame();
  }
  function setReduced(value) {
    if (disposed) return;
    const next = !!value;
    if (reducedMotion === next) return;
    reducedMotion = next; renderFailed = false;
    stopRaf();
    if (reducedMotion) {
      transitionActive = false; fromMode = toMode; settledMode = toMode; mix = 1;
      pointerX = 0; pointerY = 0; targetX = 0; targetY = 0;
      renderFrame();
    } else if (!paused) {
      schedule();
    } else {
      renderFrame();
    }
  }
  function setPointer(x, y) {
    if (disposed || reducedMotion) return;
    const nx = clampUnit(x), ny = clampUnit(y);
    if (nx === targetX && ny === targetY) return;
    targetX = nx; targetY = ny;
    if (!canAnimate()) return;
    if (!HAS_RAF) {
      pointerX = nx; pointerY = ny; renderFrame();
    } else {
      schedule();
    }
  }
  function resize() {
    if (disposed) return;
    measure(); sized = true; renderFailed = false;
    if (canAnimate()) schedule();
    else renderFrame();
  }

  function onLost(event) {
    if (event && typeof event.preventDefault === "function") {
      try { event.preventDefault(); } catch { /* ignore */ }
    }
    contextLost = true;
    stopRaf();
    report("lost", "WebGL2 context lost");
  }
  function onRestored() {
    if (disposed) return;
    try {
      renderer = createRenderer(gl, manifest);
      contextLost = false; renderFailed = false; lastError = "";
      sized = false; sizedW = 0; sizedH = 0; sizedQ = 0;
      measure(); sized = true;
      report("ready");
      if (canAnimate()) schedule(); else renderFrame();
    } catch (error) {
      reportError(error);
    }
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    stopRaf();
    if (listenersAttached && typeof canvas.removeEventListener === "function") {
      try {
        canvas.removeEventListener("webglcontextlost", onLost);
        canvas.removeEventListener("webglcontextrestored", onRestored);
      } catch { /* ignore */ }
      listenersAttached = false;
    }
    if (renderer) {
      try { renderer.dispose(); } catch { /* ignore */ }
      renderer = null;
    }
  }

  measure(); sized = true;
  if (typeof canvas.addEventListener === "function") {
    try {
      canvas.addEventListener("webglcontextlost", onLost);
      canvas.addEventListener("webglcontextrestored", onRestored);
      listenersAttached = true;
    } catch { listenersAttached = false; }
  }
  renderFrame();
  if (canAnimate()) schedule();
  return {
    kind: "webgl2",
    setMode, setPaused, setReduced, setPointer, resize, dispose,
  };
}
