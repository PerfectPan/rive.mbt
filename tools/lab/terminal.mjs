import { once } from "node:events";
import { emitKeypressEvents } from "node:readline";
import { createCanvas } from "@napi-rs/canvas";
import { createTerminal } from "../../packages/lab/terminal.mjs";
import { operation, operationsFor, selectorFor } from "../../packages/lab/selector.mjs";
import { MAX_STEPS } from "../../packages/lab/trace.mjs";
import { saveTrace } from "./io.mjs";

const BACKGROUND = 0x101822;
const RUNTIMES = ["moonbit", "official", "aot"];
const MIN_COLUMNS = 24;
const MIN_ROWS = 8;

function dimension(value, name, max) {
  if (!Number.isInteger(value) || value < 1 || value > max) {
    throw new RangeError(`${name} must be an integer from 1 to ${max}`);
  }
  return value;
}

function sanitize(value, limit = 180) {
  return String(value ?? "").replace(
    /[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g,
    "?",
  ).slice(0, limit);
}

function clip(text, width) {
  if (!(width > 0)) return "";
  const chars = Array.from(String(text));
  return chars.length > width ? chars.slice(0, width).join("") : chars.join("");
}

async function writeAll(stream, text) {
  if (!text || !stream?.write) return;
  if (!stream.write(text)) await once(stream, "drain");
}

function displayValue(info, value) {
  if (!info) return "";
  if (info.kind === "trigger") return "trigger";
  if (info.kind === "boolean") return value ? "ON" : "OFF";
  if (info.kind === "number") {
    const number = Number(value);
    return Number.isFinite(number)
      ? String(Number(number.toFixed(2)))
      : sanitize(value, 24);
  }
  return sanitize(value, 24);
}

function inputStep(info, values, index, direction) {
  if (info.kind === "trigger") return 1;
  if (info.kind === "boolean") return values[index] ? 0 : 1;
  if (info.kind === "number") {
    const current = Number(values[index]);
    if (!Number.isFinite(current)) throw RangeError("Input value is not finite");
    const range = Array.isArray(info.range) && info.range.length === 2
      ? info.range.map(Number) : [];
    const bounded = range.length === 2 &&
      range.every(value => Number.isFinite(value));
    let step = 1;
    if (bounded && range[1] > range[0]) {
      const span = range[1] - range[0];
      step = span <= 2 ? span / 10 : Math.max(1, span / 20);
    }
    const delta = direction === "left" ? -step : step;
    let value = current + delta;
    if (bounded) value = Math.min(range[1], Math.max(range[0], value));
    return value;
  }
  throw Error("Unsupported input kind: " + info.kind);
}

export async function runTerminal({ left, trace, flags = {}, openBackend }) {
  if (!left || typeof left.open !== "function") {
    throw new TypeError("Expected the initial lab backend");
  }
  const onceMode = flags.once ?? false;
  if (typeof onceMode !== "boolean") throw new TypeError("once must be a boolean");
  const baseCols = dimension(flags.cols ?? 80, "cols", 512);
  const baseRows = dimension(flags.rows ?? 20, "rows", 256);
  const save = flags.save ?? undefined;
  if (save !== undefined && (typeof save !== "string" || save.length === 0)) {
    throw new TypeError("save must be a non-empty path");
  }
  const options = {
    backend: left, trace, createCanvas, cols: baseCols, rows: baseRows,
    background: BACKGROUND, openBackend,
  };
  if (onceMode) {
    const terminal = await createTerminal(options);
    let frame, recorded, runtime;
    try {
      frame = terminal.lines().join("\n");
      recorded = terminal.trace();
      runtime = terminal.runtime;
    } finally {
      terminal.dispose();
    }
    const saved = saveTrace(save, recorded);
    await writeAll(process.stdout, frame + "\n");
    return { runtime, steps: recorded.steps.length, saved };
  }
  return interactive({ options, baseCols, baseRows, save });
}

async function interactive({ options, baseCols, baseRows, save }) {
  const input = process.stdin;
  const output = process.stdout;
  if (!input.isTTY || !output.isTTY) {
    throw Error("Interactive terminal requires a TTY; use --once in a pipeline");
  }
  const terminal = await createTerminal(options);

  let ended = false;
  let rawSet = false;
  let enteredAlt = false;
  let paused = false;
  let resetting = false;
  let dirty = true;
  let needDrain = false;
  let message = "";
  let messageUntil = 0;
  let elapsed = 0;
  let selectedInput = 0;
  let selectedAction = 0;
  let recordingFull = false;
  let backendCursor = RUNTIMES.indexOf(terminal.runtime);
  if (backendCursor < 0) backendCursor = RUNTIMES.length - 1;
  let layout;
  let lastTick = performance.now();
  let timer = null;
  let activeTask = null;
  let resolveRun, rejectRun;
  const done = new Promise((resolve, reject) => {
    resolveRun = resolve;
    rejectRun = reject;
  });

  function setMessage(text, ms = 3000) {
    message = sanitize(text, 180);
    messageUntil = performance.now() + ms;
    dirty = true;
  }

  function screenSize() {
    const columns = Number.isInteger(output.columns) && output.columns > 0
      ? output.columns : 80;
    const rows = Number.isInteger(output.rows) && output.rows > 0
      ? output.rows : 24;
    return { columns, rows };
  }

  function updateLayout() {
    const { columns, rows } = screenSize();
    const compact = columns < MIN_COLUMNS || rows < MIN_ROWS;
    const availableRows = Math.max(1, rows - 4);
    const contentCols = Math.max(1, Math.min(baseCols, columns));
    const contentRows = Math.max(1, Math.min(baseRows, availableRows));
    const left = Math.max(0, Math.floor((columns - contentCols) / 2));
    const top = 2 + Math.max(0, Math.floor((availableRows - contentRows) / 2));
    if (terminal.cols !== contentCols || terminal.rows !== contentRows) {
      terminal.resize(contentCols, contentRows);
    }
    layout = { compact, columns, rows, contentCols, contentRows, left, top };
    dirty = true;
  }

  function semanticActions() {
    const snapshot = terminal.read();
    const nodes = snapshot.nodes ?? [];
    const actions = [];
    for (const node of nodes) {
      if (typeof node.stateFlags === "number" && (node.stateFlags & 256)) continue;
      for (const action of operationsFor(node)) {
        let target;
        try {
          target = selectorFor(nodes, node);
        } catch {
          continue;
        }
        actions.push({ label: node.label, action, step: operation(target, action) });
      }
    }
    return actions;
  }

  function inputSummary(snapshot) {
    const inputs = terminal.inputs ?? [];
    if (!inputs.length) return "no inputs";
    const index = Math.min(selectedInput, inputs.length - 1);
    selectedInput = index;
    const info = inputs[index];
    const values = snapshot?.inputs ?? [];
    return `input ${index + 1}/${inputs.length} ${sanitize(info.name, 28)}=${
      displayValue(info, values[index])
    } (${info.kind})`;
  }

  function headerText(snapshot) {
    const state = paused ? "PAUSED" : recordingFull ? "FULL" : "PLAY";
    const size = `${layout.contentCols}x${layout.contentRows}`;
    return `RIVE.MBT  ${sanitize(terminal.runtime, 20)}  ${size}  ${state}  ` +
      `steps ${terminal.position}  ${elapsed.toFixed(1)}s  ${inputSummary(snapshot)}`;
  }

  function writeFrame(text) {
    if (ended) return;
    if (!output.write(text)) {
      needDrain = true;
      output.once("drain", onDrain);
    }
  }

  function render() {
    if (ended || needDrain) return;
    const now = performance.now();
    if (message && now >= messageUntil) {
      message = "";
      dirty = true;
    }
    updateLayout();
    const snapshot = terminal.read();
    const { columns, rows, compact, contentCols, contentRows, left, top } = layout;
    let out = "\x1b[0m\x1b[H\x1b[2J";
    if (compact) {
      const notice = clip(
        `Enlarge terminal (min ${MIN_COLUMNS}x${MIN_ROWS})  Q quit`, columns,
      );
      const row = Math.max(1, Math.floor(rows / 2));
      out += `\x1b[${row};1H\x1b[0m\x1b[K` + notice;
    } else {
      out += `\x1b[1;1H\x1b[0m\x1b[K` +
        clip(headerText(snapshot), columns);
      const frameLines = terminal.lines();
      for (let row = 0; row < contentRows; row++) {
        out += `\x1b[${top + row};${left + 1}H` +
          (frameLines[row] ?? "") + "\x1b[0m";
      }
      const hint1 = columns >= 64
        ? "Space pause  Tab/Shift+Tab input  Enter/Left/Right adjust  S semantic  A act"
        : "Space Tab Enter </> S sem A act";
      const hint2 = columns >= 64
        ? "R reset  B backend  Q/Ctrl+C quit"
        : "R reset B backend Q quit";
      out += `\x1b[${rows - 2};1H\x1b[0m\x1b[K` + clip(hint1, columns);
      out += `\x1b[${rows - 1};1H\x1b[0m\x1b[K` + clip(hint2, columns);
      out += `\x1b[${rows};1H\x1b[0m\x1b[K` + clip(message, columns);
    }
    out += "\x1b[0m";
    dirty = false;
    writeFrame(out);
  }

  function safeRender() {
    try {
      render();
    } catch (error) {
      void finish(error);
    }
  }

  function onDrain() {
    needDrain = false;
    if (ended) return;
    lastTick = performance.now();
    if (dirty) safeRender();
  }

  function reportError(error) {
    if (error instanceof RangeError && /Recording is full/.test(error.message)) {
      recordingFull = true;
      paused = true;
      setMessage("Recording full; press R to reset", 1e9);
      return;
    }
    setMessage(error?.message ?? error, 5000);
  }

  function applySteps(steps) {
    if (terminal.position + steps.length > MAX_STEPS) {
      reportError(new RangeError("Recording is full"));
      return false;
    }
    try {
      for (const step of steps) terminal.dispatch(step);
    } catch (error) {
      reportError(error);
      return false;
    }
    dirty = true;
    lastTick = performance.now();
    return true;
  }

  function togglePause() {
    if (recordingFull) {
      setMessage("Recording full; press R to reset", 3000);
      return;
    }
    paused = !paused;
    lastTick = performance.now();
    setMessage(paused ? "Paused" : "Playing", 1500);
  }

  function cycleInput(direction) {
    const inputs = terminal.inputs ?? [];
    if (!inputs.length) {
      setMessage("No inputs in this scene", 2500);
      return;
    }
    selectedInput = (selectedInput + direction + inputs.length) % inputs.length;
    setMessage(inputSummary(terminal.read()), 2500);
  }

  function adjustInput(direction) {
    const inputs = terminal.inputs ?? [];
    if (!inputs.length) {
      setMessage("No inputs in this scene", 2500);
      return;
    }
    const index = Math.min(selectedInput, inputs.length - 1);
    selectedInput = index;
    const info = inputs[index];
    const snapshot = terminal.read();
    let value;
    try {
      value = inputStep(info, snapshot.inputs ?? [], index, direction);
    } catch (error) {
      reportError(error);
      return;
    }
    if (applySteps([
      { op: "input", index, value },
      { op: "advance", seconds: 0 },
    ])) {
      setMessage(inputSummary(terminal.read()), 2500);
    }
  }

  function cycleAction(direction) {
    const actions = semanticActions();
    if (!actions.length) {
      setMessage("No semantic actions in this scene", 2500);
      return;
    }
    selectedAction = (selectedAction + direction + actions.length) % actions.length;
    const item = actions[selectedAction];
    setMessage(
      `Semantic ${selectedAction + 1}/${actions.length}: ` +
      `${sanitize(item.label, 32)} ${item.action}`, 4000,
    );
  }

  function runAction() {
    const actions = semanticActions();
    if (!actions.length) {
      setMessage("No semantic actions in this scene", 2500);
      return;
    }
    selectedAction %= actions.length;
    const item = actions[selectedAction];
    if (applySteps([item.step, { op: "advance", seconds: 0 }])) {
      setMessage(
        `Ran ${item.action} on ${sanitize(item.label, 32)}`, 2500,
      );
    }
  }

  function startTask(task) {
    if (activeTask) {
      setMessage("Busy; wait for the current action", 2000);
      return;
    }
    activeTask = (async () => {
      try {
        await task();
      } catch (error) {
        if (!ended) reportError(error);
      } finally {
        activeTask = null;
        if (!ended && dirty) safeRender();
      }
    })();
  }

  async function doReset() {
    resetting = true;
    setMessage("Resetting...", 10000);
    try {
      await terminal.reset();
      if (ended) return;
      recordingFull = false;
      paused = false;
      elapsed = 0;
      selectedInput = 0;
      selectedAction = 0;
      const index = RUNTIMES.indexOf(terminal.runtime);
      if (index >= 0) backendCursor = index;
      setMessage("Reset to the initial recording", 3000);
    } finally {
      resetting = false;
      lastTick = performance.now();
    }
  }

  async function doSwitch() {
    if (typeof options.openBackend !== "function") {
      setMessage("Backend switching is unavailable", 3000);
      return;
    }
    const nextIndex = (backendCursor + 1) % RUNTIMES.length;
    // A failed target must not trap every later B press on the same runtime.
    backendCursor = nextIndex;
    const next = RUNTIMES[nextIndex];
    setMessage(`Switching to ${next}...`, 10000);
    let runtime;
    try {
      runtime = await terminal.switchBackend(next);
    } catch (error) {
      if (!ended) {
        setMessage(
          `Unable to switch to ${next}: ${error?.message ?? error}`, 5000,
        );
      }
      return;
    }
    if (ended) return;
    recordingFull = false;
    selectedInput = 0;
    selectedAction = 0;
    const index = RUNTIMES.indexOf(runtime);
    if (index >= 0) backendCursor = index;
    setMessage(`Switched to ${runtime} (same recording)`, 3000);
  }

  function tick() {
    if (ended || needDrain || resetting) return;
    const now = performance.now();
    const dt = Math.min(0.2, Math.max(0, (now - lastTick) / 1000));
    lastTick = now;
    if (message && now >= messageUntil) {
      message = "";
      dirty = true;
    }
    if (paused || recordingFull) {
      if (dirty) safeRender();
      return;
    }
    if (dt > 0) {
      try {
        terminal.dispatch({ op: "advance", seconds: dt });
        elapsed += dt;
        dirty = true;
      } catch (error) {
        if (error instanceof RangeError && /Recording is full/.test(error.message)) {
          recordingFull = true;
          paused = true;
          setMessage("Recording full; press R to reset", 1e9);
        } else {
          void finish(error);
          return;
        }
      }
    }
    if (dirty) safeRender();
  }

  function handleKey(str, key) {
    const name = key?.name;
    if (key?.ctrl && (name === "c" || name === "d")) {
      void finish();
      return;
    }
    const ch = typeof str === "string" ? str.toLowerCase() : "";
    if (ch === "q" || name === "q" || name === "escape") {
      void finish();
      return;
    }
    if (resetting) {
      setMessage("Resetting...", 1000);
      return;
    }
    if (name === "space" || ch === " ") {
      togglePause();
    } else if (name === "tab") {
      cycleInput(key?.shift ? -1 : 1);
    } else if (name === "return" || name === "enter") {
      adjustInput("enter");
    } else if (name === "left") {
      adjustInput("left");
    } else if (name === "right") {
      adjustInput("right");
    } else if (ch === "s") {
      cycleAction(1);
    } else if (ch === "a") {
      runAction();
    } else if (ch === "r") {
      void startTask(doReset);
    } else if (ch === "b") {
      void startTask(doSwitch);
    }
  }

  function onKey(str, key) {
    if (ended) return;
    try {
      handleKey(str, key);
      if (!ended && dirty && !needDrain) safeRender();
    } catch (error) {
      void finish(error);
    }
  }

  function onResize() {
    if (ended) return;
    try {
      updateLayout();
      safeRender();
    } catch (error) {
      void finish(error);
    }
  }

  const onSignal = () => { void finish(); };

  async function finish(error) {
    if (ended) return;
    ended = true;
    if (timer) {
      clearInterval(timer);
      timer = null;
    }
    input.off("keypress", onKey);
    output.off("resize", onResize);
    output.off("drain", onDrain);
    process.off("SIGINT", onSignal);
    process.off("SIGTERM", onSignal);
    process.off("SIGHUP", onSignal);
    let runtime = options.backend.runtime;
    let snapshot = null;
    if (!error) {
      try {
        runtime = terminal.runtime;
        snapshot = terminal.trace();
      } catch (cause) {
        error = cause;
      }
    }
    if (rawSet) {
      try { input.setRawMode(false); } catch { /* restore continues */ }
      rawSet = false;
    }
    try { input.pause(); } catch { /* input may already be closed */ }
    try {
      if (enteredAlt) {
        enteredAlt = false;
        await writeAll(output, "\x1b[0m\x1b[?25h\x1b[?1049l");
      }
    } catch { /* keep the original error */ }
    try {
      terminal.dispose();
    } catch (cause) {
      if (!error) error = cause;
    }
    let saved = null;
    if (!error && save) {
      try {
        saved = saveTrace(save, snapshot);
      } catch (cause) {
        error = cause;
      }
    }
    if (error) rejectRun(error);
    else resolveRun({
      runtime, steps: snapshot?.steps.length ?? 0, saved,
    });
  }

  try {
    emitKeypressEvents(input);
    input.setRawMode(true);
    rawSet = true;
    input.resume();
    input.on("keypress", onKey);
    output.on("resize", onResize);
    process.on("SIGINT", onSignal);
    process.on("SIGTERM", onSignal);
    process.on("SIGHUP", onSignal);
    updateLayout();
    enteredAlt = true;
    writeFrame("\x1b[?1049h\x1b[?25l\x1b[2J\x1b[H\x1b[0m");
    render();
    timer = setInterval(() => {
      try {
        tick();
      } catch (error) {
        void finish(error);
      }
    }, 1000 / 15);
  } catch (error) {
    await finish(error);
  }
  return done;
}
