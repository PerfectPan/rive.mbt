// The live Rive window of the showcase: plays the embedded sky.riv through the
// MoonBit runtime and reports only the state read back from that runtime.
import { drawFrame } from "../../packages/host/canvas.mjs";
import { prepareFonts } from "../../packages/host/text.mjs";
import { createPointerBridge } from "../../packages/host/preview-logic.mjs";
import { decodeBase64 } from "../../packages/host/asset.mjs";

const SETTLE_SECONDS = 0.45;
const STATE_INTERVAL_MS = 200;
const EVENT_WINDOW_MS = 4000;
const MAX_EVENT_NAMES = 8;
const MAX_MESSAGE = 240;

function wallNow() {
  return typeof globalThis.performance?.now === "function" ? performance.now() : Date.now();
}

function messageFor(error) {
  const raw = String(error?.message ?? error ?? "Unknown Rive runtime failure").trim();
  return raw.length > MAX_MESSAGE ? raw.slice(0, MAX_MESSAGE - 1) + "…" : raw;
}

function idleState() {
  return { mode: null, events: [], timeMs: 0, playing: false, ready: false };
}

function inertStage() {
  const state = idleState();
  return {
    setMode() {
      return false;
    },
    setPaused() {},
    setReduced() {},
    setActive() {},
    getState() {
      return { ...state, events: [...state.events] };
    },
    dispose() {},
  };
}

function signatureOf(state) {
  return [state.mode, state.ready, state.playing, state.events.join("\u0000")].join("\u0001");
}

export async function createRiveStage({
  canvas,
  sample,
  reduced = false,
  paused = false,
  onState,
  onStatus,
} = {}) {
  const status = (value) => onStatus?.(value);
  const failInit = (error) => {
    status({ state: "error", message: messageFor(error) });
    return inertStage();
  };
  if (!canvas || typeof canvas.getContext !== "function") {
    return failInit("The Rive window has no canvas");
  }
  if (!sample || typeof sample.bytesBase64 !== "string" || sample.bytesBase64.length === 0) {
    return failInit("The embedded sky sample is missing");
  }

  let Movie;
  try {
    ({ Movie } = await import("../../packages/host/runtime.mjs"));
  } catch (error) {
    return failInit(error);
  }

  let movie;
  let board;
  let fonts;
  let ctx;
  let ready = false;
  let failed = false;
  let disposed = false;
  let pausedFlag = Boolean(paused);
  let reducedMotion = Boolean(reduced);
  let active = true;
  let rafId = 0;
  let lastFrame = 0;
  let clockMs = 0;
  let lastMode = null;
  let events = [];
  let recentEvents = [];
  let lastEmitAt = -Infinity;
  let lastSignature = "";
  let lastState = idleState();
  let pointerBridge = null;
  let resizeObserver = null;
  const listeners = [];

  function shouldPlay() {
    return ready && !failed && !disposed && !pausedFlag && !reducedMotion && active;
  }

  function readMode() {
    const prop = movie.vmGet("mode");
    if (!prop || prop.kind !== "enum" || typeof prop.enum_value !== "string" || !prop.enum_value) {
      throw Error("sky.riv has no enum mode property");
    }
    return prop.enum_value;
  }

  function modeNode(value) {
    const nodes = movie.semanticNodes();
    if (!Array.isArray(nodes)) return null;
    const matches = nodes.filter((node) =>
      node &&
      node.label === value &&
      node.visible !== false &&
      node.hidden !== true &&
      Array.isArray(node.actions) &&
      node.actions.includes("tap")
    );
    return matches.find((node) => node.role === 12) ?? matches[0] ?? null;
  }

  function sizeCanvas() {
    if (!board) return false;
    const rect = typeof canvas.getBoundingClientRect === "function"
      ? canvas.getBoundingClientRect()
      : null;
    const cssWidth = rect && rect.width > 0 ? rect.width : board.width;
    const cssHeight = rect && rect.height > 0 ? rect.height : board.height;
    const fitted = Math.min(cssWidth / board.width, cssHeight / board.height);
    const dpr = Math.min(Number(globalThis.devicePixelRatio) || 1, 2);
    const scale = Math.min(
      Math.max(fitted * dpr, 0.25),
      2800 / Math.max(board.width, board.height),
    );
    const width = Math.max(1, Math.round(board.width * scale));
    const height = Math.max(1, Math.round(board.height * scale));
    let changed = false;
    if (canvas.width !== width) {
      canvas.width = width;
      changed = true;
    }
    if (canvas.height !== height) {
      canvas.height = height;
      changed = true;
    }
    return changed;
  }

  function paintCurrent() {
    if (!movie || !board || !ctx || disposed) return;
    drawFrame(ctx, board, movie.picture(), fonts);
  }

  function redraw() {
    if (disposed || !movie || !board || !ctx) return;
    sizeCanvas();
    paintCurrent();
  }

  function collectEvents() {
    if (!movie || disposed || failed) return;
    const batch = movie.takeEvents();
    const now = wallNow();
    if (Array.isArray(batch)) {
      for (const item of batch) {
        const name = typeof item === "string" ? item : item?.name;
        if (typeof name === "string" && name.length > 0) {
          recentEvents.push({ name, at: now });
        }
      }
    }
    recentEvents = recentEvents.filter((item) => item.at >= now - EVENT_WINDOW_MS);
    const names = [];
    for (let i = recentEvents.length - 1; i >= 0 && names.length < MAX_EVENT_NAMES; i--) {
      const name = recentEvents[i].name;
      if (!names.includes(name)) names.unshift(name);
    }
    events = names;
  }

  function snapshot() {
    let mode = lastMode;
    if (ready && !failed && !disposed) {
      mode = readMode();
      lastMode = mode;
    }
    return {
      mode,
      events: [...events],
      timeMs: Math.round(clockMs),
      playing: shouldPlay(),
      ready: ready && !failed && !disposed,
    };
  }

  function emitState(force = false) {
    if (disposed) return;
    const state = snapshot();
    const signature = signatureOf(state);
    const now = wallNow();
    if (!force && signature === lastSignature && now - lastEmitAt < STATE_INTERVAL_MS) {
      return;
    }
    lastSignature = signature;
    lastEmitAt = now;
    lastState = state;
    onState?.({ ...state, events: [...state.events] });
  }

  function stopLoop() {
    if (rafId && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(rafId);
    }
    rafId = 0;
    lastFrame = 0;
  }

  function fail(error) {
    if (failed || disposed) return;
    failed = true;
    ready = false;
    stopLoop();
    status({ state: "error", message: messageFor(error) });
    emitState(true);
  }

  function tick(now) {
    rafId = 0;
    if (!shouldPlay()) {
      lastFrame = 0;
      return;
    }
    const current = typeof now === "number" ? now : wallNow();
    const elapsed = lastFrame > 0
      ? Math.max(0, Math.min((current - lastFrame) * 0.001, 0.15))
      : 0;
    lastFrame = current;
    try {
      if (elapsed > 0) {
        movie.advance(elapsed);
        clockMs += elapsed * 1000;
      }
      collectEvents();
      paintCurrent();
      emitState(false);
    } catch (error) {
      fail(error);
      return;
    }
    if (shouldPlay() && typeof requestAnimationFrame === "function") {
      rafId = requestAnimationFrame(tick);
    }
  }

  function syncLoop() {
    if (!shouldPlay()) {
      stopLoop();
      return;
    }
    if (!rafId && typeof requestAnimationFrame === "function") {
      lastFrame = 0;
      rafId = requestAnimationFrame(tick);
    }
  }

  function settlePausedChange() {
    movie.advance(SETTLE_SECONDS);
    clockMs += SETTLE_SECONDS * 1000;
    collectEvents();
    lastMode = readMode();
    redraw();
  }

  function handleInteraction() {
    if (!ready || failed || disposed) return;
    collectEvents();
    const mode = readMode();
    if (mode !== lastMode) {
      lastMode = mode;
      if (!shouldPlay()) {
        settlePausedChange();
      } else {
        paintCurrent();
      }
    } else if (!shouldPlay()) {
      redraw();
    } else {
      paintCurrent();
    }
    emitState(true);
  }

  function onResize() {
    if (!ready || failed || disposed) return;
    const changed = sizeCanvas();
    if (changed) paintCurrent();
  }

  function attachCanvas() {
    if (typeof canvas.addEventListener === "function") {
      pointerBridge = createPointerBridge({
        getMovie: () => ready && !failed && !disposed ? movie : null,
        getBoard: () => board,
        getRect: () => canvas.getBoundingClientRect(),
        capture: (id) => canvas.setPointerCapture(id),
        release: (id) => {
          if (canvas.hasPointerCapture(id)) canvas.releasePointerCapture(id);
        },
        onCursor(changed) {
          canvas.style.cursor = changed ? "pointer" : "";
        },
        onAction: () => handleInteraction(),
      });
      const listen = (type, handler) => {
        const wrapped = (event) => {
          try {
            handler(event);
          } catch (error) {
            fail(error);
          }
        };
        canvas.addEventListener(type, wrapped);
        listeners.push([type, wrapped]);
      };
      listen("pointermove", (event) => pointerBridge.move(event));
      listen("pointerdown", (event) => pointerBridge.down(event));
      listen("pointerup", (event) => pointerBridge.up(event));
      listen("pointercancel", (event) => pointerBridge.cancel(event));
      listen("pointerleave", () => pointerBridge.leave());
      listen("lostpointercapture", (event) => {
        if (event?.buttons === 0) pointerBridge.reset();
      });
    }
    if (typeof ResizeObserver === "function") {
      resizeObserver = new ResizeObserver(onResize);
      resizeObserver.observe(canvas);
    }
    if (typeof window !== "undefined" && typeof window.addEventListener === "function") {
      window.addEventListener("resize", onResize);
      listeners.push(["window-resize", onResize]);
    }
  }

  function detachCanvas() {
    if (typeof canvas.removeEventListener === "function") {
      for (const [type, listener] of listeners) {
        if (type === "window-resize") {
          window.removeEventListener("resize", listener);
        } else {
          canvas.removeEventListener(type, listener);
        }
      }
    }
    listeners.length = 0;
    resizeObserver?.disconnect();
    resizeObserver = null;
    pointerBridge?.reset();
    pointerBridge = null;
  }

  try {
    movie = new Movie(decodeBase64(sample.bytesBase64));
    movie.select(0, -1, 0);
    board = movie.board;
    if (!board || !(board.width > 0 && board.height > 0)) {
      throw Error("The sky artboard has no drawable size");
    }
    readMode();
    ctx = canvas.getContext("2d");
    if (!ctx) throw Error("Canvas 2D is unavailable");
    fonts = prepareFonts(movie, {
      onReady() {
        if (!ready || failed || disposed || shouldPlay()) return;
        redraw();
      },
    });
    await Promise.all([movie.ready(), fonts.ready]);
    sizeCanvas();
    paintCurrent();
    lastMode = readMode();
    collectEvents();
  } catch (error) {
    fonts?.dispose();
    movie?.dispose();
    return failInit(error);
  }

  ready = true;
  status({ state: "ready" });
  lastState = {
    mode: lastMode,
    events: [...events],
    timeMs: Math.round(clockMs),
    playing: shouldPlay(),
    ready: true,
  };
  lastEmitAt = wallNow();
  lastSignature = signatureOf(lastState);
  onState?.({ ...lastState, events: [...lastState.events] });
  attachCanvas();
  syncLoop();

  return {
    setMode(value) {
      if (!ready || failed || disposed) return false;
      if (typeof value !== "string" || value.length === 0) return false;
      try {
        const node = modeNode(value);
        if (!node) return false;
        const before = lastMode;
        if (!movie.semanticAction(node.key, "tap")) return false;
        collectEvents();
        lastMode = readMode();
        if (!shouldPlay()) {
          if (lastMode !== before) settlePausedChange();
          else redraw();
        } else {
          paintCurrent();
        }
        emitState(true);
        return true;
      } catch (error) {
        fail(error);
        return false;
      }
    },
    setPaused(value) {
      if (disposed) return;
      pausedFlag = Boolean(value);
      if (!failed) {
        if (pausedFlag) stopLoop();
        else syncLoop();
        emitState(true);
      }
    },
    setReduced(value) {
      if (disposed) return;
      reducedMotion = Boolean(value);
      if (!failed) {
        if (reducedMotion) stopLoop();
        else syncLoop();
        emitState(true);
      }
    },
    setActive(value) {
      if (disposed) return;
      active = Boolean(value);
      if (!failed) {
        if (active) syncLoop();
        else stopLoop();
        emitState(true);
      }
    },
    getState() {
      if (disposed) {
        return { ...lastState, events: [], playing: false, ready: false };
      }
      if (!ready && !failed) {
        return { ...lastState, playing: false, ready: false };
      }
      return snapshot();
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      stopLoop();
      detachCanvas();
      fonts?.dispose();
      movie?.dispose();
      movie = null;
      board = null;
      fonts = null;
      ctx = null;
    },
  };
}
