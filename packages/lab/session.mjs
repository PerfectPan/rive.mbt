import { assetDigest, MAX_STEPS, parseStep, parseTrace, sameValue } from "./trace.mjs";
import { locate } from "./selector.mjs";
import { copyAsset } from "../host/asset.mjs";

export async function createBackend(runtime, bytes, { official, compiled } = {}) {
  const data = copyAsset(bytes);
  const sha256 = await assetDigest(data);
  let open;
  switch (runtime) {
    case "moonbit": {
      const { openMoonBit } = await import("./runtime/moonbit.mjs");
      open = config => openMoonBit(data, config);
      break;
    }
    case "official": {
      if (!official) throw Error("Supply an initialized official Web runtime");
      const { openOfficial } = await import("./runtime/official.mjs");
      open = config => openOfficial(official, data, config);
      break;
    }
    case "aot": {
      if (compiled?.sha256 !== sha256) throw Error("Missing compiled module for this asset");
      const { openCompiled } = await import("./runtime/compiled.mjs");
      open = config => openCompiled(compiled.module, config);
      break;
    }
    default: throw Error("Unknown runtime: " + runtime);
  }
  return {
    runtime, sha256,
    async boundaries({ board, machine }) {
      const { numericBoundaries } = await import("../../_build/js/release/build/inspection/inspection.js");
      const result = JSON.parse(numericBoundaries(data, board, machine));
      if (result.error) throw Error(result.error);
      return result;
    },
    open(trace, canvas) {
      if (trace.sha256 && trace.sha256 !== sha256) throw Error("Trace asset SHA-256 mismatch");
      const { board, machine, clip, watch } = trace;
      return open({ board, machine, clip, watch, canvas });
    },
  };
}

function requiredNode(snapshot, target) {
  const node = locate(snapshot.nodes, target);
  if (!node) throw Error("Missing semantic target " + JSON.stringify(target));
  return node;
}

export function readExpected(snapshot, step) {
  switch (step.kind) {
    case "value":
      if (!Object.hasOwn(snapshot.values, step.path)) throw Error("Unwatched property " + step.path);
      return snapshot.values[step.path];
    case "focused": return Boolean(requiredNode(snapshot, step.target).stateFlags & 128);
    case "selected": return Boolean(requiredNode(snapshot, step.target).stateFlags & 2);
    case "visible": return Boolean(locate(snapshot.nodes, step.target));
    case "event": return snapshot.events.includes(step.name);
    case "focus": return snapshot.focus;
    case "input":
      if (snapshot.inputs[step.index] == null) throw Error("Unobservable input " + step.index);
      return snapshot.inputs[step.index];
  }
}

// Why: a void SDK call signals dispatch, not whether the listener changed a
// value. Keep its return separate from an explicit, read-only assertion.
export function applyStep(driver, step) {
  if (step.op === "observe") return null;
  if (step.op === "expect") {
    const value = readExpected(driver.read(), step);
    if (!sameValue(value, step.equals)) {
      throw Error("Expected " + step.kind + " " + JSON.stringify(step.equals) + ", saw " + JSON.stringify(value));
    }
    return true;
  }
  if (step.op === "act" || step.op === "focus") {
    const node = requiredNode(driver.read(), step.target);
    if (step.op === "focus") return driver.do({ op: "focus", key: node.key });
    if (node.actions && !node.actions.includes(step.action)) throw Error("Unavailable action " + step.action);
    return driver.do({ op: "act", key: node.key, action: step.action });
  }
  if (step.op === "input") {
    const slot = driver.inputs[step.index];
    if (!slot) throw RangeError("Unknown input " + step.index);
    if (slot.kind === "boolean" && step.value !== 0 && step.value !== 1) throw RangeError("Boolean inputs require 0 or 1");
    if (slot.kind === "trigger" && step.value !== 1) throw RangeError("Trigger inputs require 1");
    if (slot.kind === "number" &&
      (!Number.isFinite(step.value) || !Number.isFinite(Math.fround(step.value)))) {
      throw RangeError("Numeric inputs require a finite Float32 value");
    }
  }
  return driver.do(step);
}

// Observe and expect are session-level reads; every other operation must be
// advertised by the driver before dispatch.
export function supportsOperation(driver, step) {
  return step.op === "observe" || step.op === "expect" ||
    driver.capabilities.includes(step.op);
}

// Why: an adapter that does not report one of these authored fields leaves it
// absent. An unreported field is unknown, never an empty string or level zero.
export const AUTHORED_FIELDS = [["value", "string"], ["hint", "string"], ["headingLevel", "number"]];

// Keys are local to one instance. Parent positions preserve tree structure
// across reloads, including multiple roots and nodes with identical labels.
export function observation(snapshot, { geometry = false } = {}) {
  const { nodes, ...rest } = snapshot;
  const index = new Map(nodes.map((node, i) => [node.key, i]));
  return {
    ...rest,
    nodes: nodes.map(n => {
      const node = {
        parent: index.get(n.parentKey) ?? null,
        role: n.role, label: n.label, stateFlags: n.stateFlags, traitFlags: n.traitFlags,
      };
      for (const [key, type] of AUTHORED_FIELDS) {
        if (typeof n[key] === type) node[key] = n[key];
      }
      if (geometry) node.bounds = [n.x, n.y, n.width, n.height];
      return node;
    }),
  };
}

export function playPrefix(driver, steps, until = steps.length, visit) {
  if (!Number.isInteger(until) || until < 0 || until > steps.length) throw RangeError("Invalid replay position");
  for (let i = 0; i < until; i++) {
    try {
      const handled = applyStep(driver, steps[i]);
      visit?.(i + 1, handled, driver.read());
    } catch (cause) {
      throw new Error("Step " + (i + 1) + " (" + steps[i].op + "): " + cause.message, { cause });
    }
  }
}

// A branch owns a fresh runtime. Neither the old player nor the old log is
// touched if reconstruction fails, including failures during a runtime swap.
export async function replay(backend, input, { until, canvas, visit } = {}) {
  const trace = parseTrace(input);
  const driver = await backend.open(trace, canvas);
  try {
    const count = until ?? trace.steps.length;
    playPrefix(driver, trace.steps, count, visit);
    const steps = trace.steps.slice(0, count);
    return {
      driver,
      record(raw) {
        if (steps.length >= MAX_STEPS) throw RangeError("Recording is full");
        const step = parseStep(raw);
        const handled = applyStep(driver, step);
        steps.push(step);
        return handled;
      },
      trace() { return structuredClone({ ...trace, steps, sha256: backend.sha256 }); },
      dispose: () => driver.dispose(),
    };
  } catch (error) {
    driver.dispose();
    throw error;
  }
}
