import { ansiFrame } from "../../_build/js/release/build/tui/tui.js";
import { clientToBoard } from "../host/preview-logic.mjs";
import { clickSteps } from "./explore.mjs";
import { replay } from "./session.mjs";
import { MAX_STEPS, parseStep, parseTrace } from "./trace.mjs";

const MAX_COLUMNS = 512;
const MAX_ROWS = 256;
const DEFAULT_BACKGROUND = 0x101822;

function checkDimensions(cols, rows) {
  if (!Number.isInteger(cols) || cols < 1 || cols > MAX_COLUMNS) {
    throw new RangeError(`cols must be an integer from 1 to ${MAX_COLUMNS}`);
  }
  if (!Number.isInteger(rows) || rows < 1 || rows > MAX_ROWS) {
    throw new RangeError(`rows must be an integer from 1 to ${MAX_ROWS}`);
  }
}

// A terminal host owns exact cells; this binding owns only the playback and
// canvas-to-cell translation. It never touches process streams or terminal modes.
export async function createTerminal(options = {}) {
  const {
    backend, trace: input, openBackend, createCanvas,
  } = options;
  if (!backend || typeof backend.open !== "function") {
    throw new TypeError("Expected a lab backend with open(trace, canvas)");
  }
  let cols = options.cols ?? 80;
  let rows = options.rows ?? 24;
  checkDimensions(cols, rows);
  const background = options.background ?? DEFAULT_BACKGROUND;
  if (!Number.isInteger(background) || background < 0 || background > 0xffffff) {
    throw new RangeError("background must be a 24-bit RGB integer");
  }
  const factory = createCanvas ??
    (typeof options.canvas === "function" ? options.canvas : undefined);
  const host = options.canvas && typeof options.canvas === "object"
    ? options.canvas : undefined;
  if (typeof factory !== "function" && !host) {
    throw new TypeError("Supply a canvas factory or a host canvas");
  }
  const initialTrace = parseTrace(input);
  if (!initialTrace.sha256 && typeof backend.sha256 === "string") {
    initialTrace.sha256 = backend.sha256;
  }

  let canvas;
  function resizeCanvas(width, height) {
    let target = host ?? canvas;
    if (!target) target = canvas = factory(width, height);
    if (!target || typeof target.getContext !== "function") {
      throw new TypeError("Canvas factory must return a 2D canvas");
    }
    if (target.width !== width) target.width = width;
    if (target.height !== height) target.height = height;
    if (target.width !== width || target.height !== height) {
      throw new RangeError("Canvas did not accept the requested size");
    }
    return target;
  }
  canvas = resizeCanvas(cols, rows * 2);

  let current = backend;
  let live = await replay(current, initialTrace, { canvas });
  let position = initialTrace.steps.length;
  let switching = false;
  let resetting = false;
  let disposed = false;

  function checkOpen() {
    if (disposed) throw Error("Terminal binding is disposed");
  }

  function ensureCanvas() {
    if (canvas.width !== cols || canvas.height !== rows * 2) {
      resizeCanvas(cols, rows * 2);
    }
  }

  function lines() {
    checkOpen();
    ensureCanvas();
    live.driver.draw();
    const ctx = canvas.getContext("2d");
    if (!ctx || typeof ctx.getImageData !== "function") {
      throw new TypeError("Canvas has no readable 2D context");
    }
    const image = ctx.getImageData(0, 0, cols, rows * 2);
    const frame = ansiFrame(
      new Uint8Array(image.data), cols, rows, background,
    );
    if (!frame) throw Error("Could not encode the terminal frame");
    return frame.split("\n");
  }

  function dispatch(step) {
    checkOpen();
    if (resetting) throw Error("Cannot record while the terminal binding is resetting");
    const handled = live.record(step);
    position++;
    return handled;
  }

  function click(column, row, { button = 0, hold = 0 } = {}) {
    checkOpen();
    const point = cellToBoard(column, row);
    if (!point || !point.inside) return false;
    if (!Number.isInteger(button) || button < 0 || button > 4) {
      throw new RangeError("button must be an integer from 0 to 4");
    }
    if (!Number.isFinite(hold) || hold < 0 || hold > 60000) {
      throw new RangeError("hold must be a finite number from 0 to 60000 ms");
    }
    const capabilities = live.driver.capabilities;
    if (Array.isArray(capabilities)) {
      for (const op of ["pointerMove", "pointerDown", "pointerUp", "advance"]) {
        if (!capabilities.includes(op)) {
          throw Error(`${current.runtime} does not support ${op}`);
        }
      }
    }
    const steps = clickSteps(point.x, point.y, hold / 1000).map(raw =>
      parseStep(raw.op === "pointerDown" || raw.op === "pointerUp"
        ? { ...raw, button } : raw));
    if (position + steps.length > MAX_STEPS) {
      throw RangeError("Recording is full");
    }
    for (const step of steps) dispatch(step);
    return true;
  }

  // Cell centres use the same contain fit and inclusive edges as the preview.
  function cellToBoard(column, row) {
    checkOpen();
    if (!Number.isInteger(column) || !Number.isInteger(row) ||
      column < 0 || column >= cols || row < 0 || row >= rows) {
      return null;
    }
    const driver = live.driver;
    return clientToBoard(
      column + 0.5, row * 2 + 1,
      { left: 0, top: 0, width: cols, height: rows * 2 },
      driver.width, driver.height,
    );
  }

  function resize(nextCols, nextRows) {
    checkOpen();
    checkDimensions(nextCols, nextRows);
    resizeCanvas(nextCols, nextRows * 2);
    cols = nextCols;
    rows = nextRows;
    return { cols, rows };
  }

  async function reset() {
    checkOpen();
    if (switching || resetting) throw Error("Terminal binding is busy");
    resetting = true;
    let next;
    try {
      next = await replay(current, initialTrace, { canvas });
      if (disposed) throw Error("Terminal binding is disposed");
      const previous = live;
      live = next;
      position = initialTrace.steps.length;
      next = undefined;
      previous.dispose();
    } finally {
      if (next) {
        try { next.dispose(); } catch { /* keep the original failure */ }
      }
      resetting = false;
    }
  }

  async function switchBackend(target) {
    checkOpen();
    if (switching || resetting) throw Error("Terminal binding is busy");
    switching = true;
    let nextLive;
    try {
      let nextBackend = target;
      if (typeof target === "string") {
        if (typeof openBackend !== "function") {
          throw Error("No backend opener was supplied");
        }
        nextBackend = await openBackend(target);
      }
      if (!nextBackend || typeof nextBackend.open !== "function") {
        throw new TypeError("Expected a lab backend with open(trace, canvas)");
      }
      checkOpen();
      const snapshot = live.trace();
      nextLive = await replay(nextBackend, snapshot, { canvas });
      checkOpen();
      // Operations sent while the new backend was opening still belong to the
      // recording. Replay their suffix before replacing the old instance.
      const latest = live.trace();
      if (latest.steps.length < snapshot.steps.length) {
        throw Error("Recording changed during backend switch");
      }
      for (const step of latest.steps.slice(snapshot.steps.length)) {
        nextLive.record(step);
      }
      checkOpen();
      const previous = live;
      live = nextLive;
      current = nextBackend;
      nextLive = undefined;
      previous.dispose();
      return current.runtime;
    } finally {
      if (nextLive) {
        try { nextLive.dispose(); } catch { /* keep the switch failure */ }
      }
      switching = false;
    }
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    live.dispose();
  }

  const terminal = {
    get runtime() { return current.runtime; },
    get cols() { return cols; },
    get rows() { return rows; },
    get width() { checkOpen(); return live.driver.width; },
    get height() { checkOpen(); return live.driver.height; },
    get inputs() { checkOpen(); return live.driver.inputs; },
    get capabilities() { checkOpen(); return live.driver.capabilities; },
    get position() { checkOpen(); return position; },
    lines,
    read() { checkOpen(); return live.driver.read(); },
    dispatch,
    click,
    cellToBoard,
    resize,
    trace() { checkOpen(); return live.trace(); },
    reset,
    switchBackend,
    dispose,
  };
  return terminal;
}
