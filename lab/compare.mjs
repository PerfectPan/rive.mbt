import { applyStep, observation } from "./session.mjs";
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
    if (bounds !== undefined) {
      const j = node.bounds.findIndex((v, k) => Math.abs(v - peer.bounds[k]) > bounds);
      if (j >= 0) return { field: "nodes[" + i + "].bounds", targets: targets(i), left: node.bounds, right: peer.bounds };
    }
  }
  const count = delta("nodes.length", left.nodes.length, right.nodes.length);
  return count && { ...count, targets: targets(Math.min(count.left, count.right)) };
}

async function compareOnce(left, right, trace, options) {
  const a = await left.open(trace);
  let b;
  try {
    b = await right.open(trace);
    const { bounds, everyStep } = options;
    const config = { geometry: bounds !== undefined };
    for (let i = 0; i <= trace.steps.length; i++) {
      const step = trace.steps[i - 1];
      if (step) {
        for (const [name, driver] of [["left", a], ["right", b]]) {
          try { applyStep(driver, step); }
          catch (cause) {
            throw new Error(name + " step " + i + " (" + step.op + "): " + cause.message, { cause });
          }
        }
      }
      // The official SDK can defer semantic updates until advance(0).
      // Immediate event reports, on the other hand, can vanish on that step.
      const settled = everyStep || !step || ["advance", "observe", "expect"].includes(step.op) || i === trace.steps.length;
      const x = a.read(), y = b.read();
      const change = settled
        ? difference(observation(x, config), observation(y, config), { bounds })
        : difference(x, y, { eventsOnly: true });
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
async function reduce(trace, first, probe, budget) {
  let steps = trace.steps.slice(0, first.index);
  const target = signature(first);
  let attempts = 0, minimal = false;
  for (let size = Math.ceil(steps.length / 2); size >= 1; size = Math.floor(size / 2)) {
    let i = 0;
    while (i < steps.length && attempts < budget) {
      const candidate = steps.toSpliced(i, size);
      attempts++;
      let diff;
      try {
        diff = await probe({ ...trace, steps: candidate });
      } catch {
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
  const result = await probe(reduced);
  if (signature(result) !== target || signature(await probe(reduced)) !== target) {
    throw Error("The difference was not repeatable on fresh instances");
  }
  return { trace: reduced, first: result, attempts, minimal: minimal || !steps.length };
}

export async function compare(left, right, input, options = {}) {
  const trace = parseTrace(input);
  const { bounds, shrink = false, budget = 128 } = options;
  if (bounds !== undefined && (!Number.isFinite(bounds) || bounds < 0)) throw RangeError("Invalid bounds tolerance");
  if (!Number.isInteger(budget) || budget < 1 || budget > 1024) throw RangeError("Invalid reduction budget");
  const probe = t => compareOnce(left, right, t, options);
  const first = await probe(trace);
  const report = { left: left.runtime, right: right.runtime, equal: first === null, first };
  if (first && shrink) report.reduced = await reduce(trace, first, probe, budget);
  return report;
}
