import { applyStep, AUTHORED_FIELDS, observation } from "./session.mjs";
import { parseTrace, sameValue } from "./trace.mjs";

function delta(field, left, right) {
  return sameValue(left, right) ? null : { field, left, right };
}

// The same row index and label can describe a different page after a prefix
// is removed. Include every ancestor and the ordinal among its namesakes.
function address(nodes, at) {
  const path = [];
  while (at !== null && nodes[at]) {
    if (path.length > 64) throw Error("Invalid semantic ancestry");
    const { role, label, parent } = nodes[at];
    let ordinal = 0;
    for (let j = 0; j < at; j++) {
      const n = nodes[j];
      if (n.parent === parent && n.label === label && n.role === role) ordinal++;
    }
    path.push({ role, label, ordinal });
    at = parent;
  }
  return path.reverse();
}

export function difference(left, right, { bounds, eventsOnly = false } = {}) {
  if (left.events.length !== right.events.length || left.events.some((name, i) => name !== right.events[i])) {
    return delta("events", left.events, right.events);
  }
  if (eventsOnly) return null;
  for (const path of Object.keys(left.values)) {
    const d = delta("values." + path, left.values[path], right.values[path]);
    if (d) return d;
  }
  if (left.inputs.length !== right.inputs.length) return delta("inputs.length", left.inputs.length, right.inputs.length);
  for (const [i, value] of left.inputs.entries()) {
    const d = delta("inputs[" + i + "]", value, right.inputs[i]);
    if (d) return d;
  }
  if (left.focus !== right.focus) return delta("focus", left.focus, right.focus);
  const targets = i => [address(left.nodes, i), address(right.nodes, i)];
  for (const [i, node] of left.nodes.entries()) {
    if (i >= right.nodes.length) break;
    const peer = right.nodes[i];
    for (const key of ["label", "role", "parent", "stateFlags", "traitFlags"]) {
      const d = delta(key, node[key], peer[key]);
      if (d) return { ...d, field: "nodes[" + i + "]." + key, targets: targets(i) };
    }
    // Why: `sameValue` rounds numbers to Float32 and would merge large heading
    // levels. Reported authored fields compare exactly.
    for (const [key, type] of AUTHORED_FIELDS) {
      if (typeof node[key] !== type || typeof peer[key] !== type) continue;
      if (node[key] !== peer[key]) {
        return { field: "nodes[" + i + "]." + key, left: node[key], right: peer[key], targets: targets(i) };
      }
    }
    if (bounds !== undefined) {
      const j = node.bounds.findIndex((v, k) => Math.abs(v - peer.bounds[k]) > bounds);
      if (j >= 0) return { field: "nodes[" + i + "].bounds", targets: targets(i), left: node.bounds, right: peer.bounds };
    }
  }
  const count = delta("nodes.length", left.nodes.length, right.nodes.length);
  if (count) return { ...count, targets: targets(Math.min(count.left, count.right)) };
  return delta("frame", left.frame, right.frame);
}

// Why: an input op writes its own slot into the snapshot. That echo is not an
// interaction effect unless something else observable changed too.
export function differenceWithoutInputEcho(left, right, step) {
  if (step?.op !== "input" || !Array.isArray(left.inputs) || !Array.isArray(right.inputs) ||
    left.inputs.length !== right.inputs.length) {
    return difference(left, right);
  }
  const masked = {
    ...right,
    inputs: right.inputs.map((value, index) => index === step.index ? left.inputs[index] : value),
  };
  return difference(left, masked);
}

// The official SDK can defer semantic updates until advance(0), while
// immediate event reports can disappear at that same step.
export function checkpoint(x, y, step, last, { bounds, everyStep } = {}) {
  if (!everyStep && step && !last && !["advance", "observe", "expect"].includes(step.op)) {
    return difference(x, y, { eventsOnly: true });
  }
  const config = { geometry: bounds !== undefined };
  return difference(observation(x, config), observation(y, config), { bounds });
}

function applyTo(driver, name, index, step) {
  try {
    applyStep(driver, step);
  } catch (cause) {
    throw new Error(name + " step " + index + " (" + step.op + "): " + cause.message, { cause });
  }
}

async function compareOnce(left, right, trace, options) {
  const a = await left.open(trace);
  let b;
  try {
    b = await right.open(trace);
    for (let i = 0; i <= trace.steps.length; i++) {
      const step = trace.steps[i - 1];
      if (step) {
        applyTo(a, "left", i, step);
        applyTo(b, "right", i, step);
      }
      const change = checkpoint(a.read(), b.read(), step, i === trace.steps.length, options);
      if (change) return { index: i, op: step?.op ?? "initial", ...change };
    }
    return null;
  } finally {
    try { b?.dispose(); } finally { a.dispose(); }
  }
}

function signature(diff) {
  if (!diff) return null;
  const { index, ...change } = diff;
  return JSON.stringify(change);
}

// Remove chunks, then retry single deletions after each successful edit.
// Errors (e.g. a control whose parent was never opened) are not witnesses.
export async function reduceTrace(trace, first, probe, budget, { signal } = {}) {
  if (!Number.isInteger(budget) || budget < 1 || budget > 1024) {
    throw RangeError("Invalid reduction budget");
  }
  let steps = trace.steps.slice(0, first.index);
  const target = signature(first);
  let attempts = 0, failed = 0, minimal = false;
  const abort = () => signal?.throwIfAborted();
  for (let size = Math.ceil(steps.length / 2); size >= 1; size = Math.floor(size / 2)) {
    let i = 0;
    while (i < steps.length && attempts < budget) {
      abort();
      const candidate = steps.toSpliced(i, size);
      attempts++;
      let diff;
      try {
        diff = await probe({ ...trace, steps: candidate });
      } catch (error) {
        if (signal?.aborted) abort();
        if (error?.code === "work-budget") throw error;
        failed++;
        i += size;
        continue;
      }
      if (signature(diff) === target) {
        steps = candidate.slice(0, diff.index);
        i = 0;
      } else {
        i += size;
      }
    }
    if (size === 1 && i >= steps.length) minimal = true;
    if (attempts >= budget) break;
  }
  const reduced = { ...trace, steps };
  const verify = async () => {
    abort();
    let result;
    try {
      result = await probe(reduced);
    } catch (error) {
      if (signal?.aborted) abort();
      if (error?.code === "work-budget") throw error;
      throw new Error("Replay failed while verifying the reduced witness: " + error.message, { cause: error });
    }
    if (signature(result) !== target || result?.index !== reduced.steps.length) {
      throw Error("The difference was not repeatable at the same endpoint on fresh instances");
    }
    return result;
  };
  // Why: a saved witness must repeat on fresh instances of both assets, not
  // reuse the instances that discovered the difference.
  const result = await verify();
  await verify();
  return {
    trace: reduced, first: result, attempts, failed,
    minimal: minimal || !steps.length,
  };
}

export async function compare(left, right, input, options = {}) {
  const trace = parseTrace(input);
  const { bounds, shrink = false, budget = 128 } = options;
  if (bounds !== undefined && (!Number.isFinite(bounds) || bounds < 0)) throw RangeError("Invalid bounds tolerance");
  if (!Number.isInteger(budget) || budget < 1 || budget > 1024) throw RangeError("Invalid reduction budget");
  const probe = t => compareOnce(left, right, t, options);
  const first = await probe(trace);
  const report = { left: left.runtime, right: right.runtime, equal: first === null, first };
  if (first && shrink) {
    report.reduced = await reduceTrace(trace, first, probe, budget, { signal: options.signal });
  }
  return report;
}
