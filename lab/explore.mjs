import { applyStep, observation, playPrefix } from "./session.mjs";
import { locate, operation, operationsFor, selectorFor } from "./selector.mjs";
import { MAX_STEPS, parseTrace } from "./trace.mjs";
import { difference } from "./compare.mjs";

export function limit(name, value, low, high) {
  if (!Number.isInteger(value) || value < low || value > high) {
    throw RangeError(name + " must be an integer from " + low + " to " + high);
  }
}

const advance = seconds => ({ op: "advance", seconds });

export function clickSteps(x, y, hold = 0) {
  return [
    { op: "pointerMove", x, y },
    { op: "pointerDown", x, y, button: 0 },
    advance(hold),
    { op: "pointerUp", x, y, button: 0 },
    advance(0),
  ];
}

export function* actions(snapshot, driver, grid, numbers, edges = []) {
  const supports = op => driver.capabilities.includes(op);
  const pointer = supports("pointerDown") && supports("pointerUp") && supports("pointerMove");
  for (const node of snapshot.nodes) {
    if (node.stateFlags & 64) continue;
    const target = selectorFor(snapshot.nodes, node);
    for (const action of operationsFor(node)) {
      const step = operation(target, action);
      if (supports(step.op)) yield { target, via: action, steps: [step, advance(0)] };
    }
    if (pointer && node.width > 0 && node.height > 0) {
      const steps = clickSteps(node.x + node.width / 2, node.y + node.height / 2);
      yield { target, via: "pointer", steps };
    }
  }
  if (supports("input")) for (const [index, input] of driver.inputs.entries()) {
    if (input.kind === "number") {
      for (const value of numbers?.get(index) ?? []) {
        if (Math.fround(snapshot.inputs[index]) === value) continue;
        yield { via: "input", name: input.name, steps: [{ op: "input", index, value }, advance(0)] };
      }
      continue;
    }
    const value = input.kind === "trigger" || !snapshot.inputs[index] ? 1 : 0;
    yield { via: "input", name: input.name, steps: [{ op: "input", index, value }, advance(0)] };
  }
  if (pointer) {
    for (const point of edges) {
      yield { via: "edge", x: point.x, y: point.y, steps: clickSteps(point.x, point.y) };
    }
    for (let y = 0; y < grid; y++) for (let x = 0; x < grid; x++) {
      const steps = clickSteps(driver.width * (x + 0.5) / grid, driver.height * (y + 0.5) / grid);
      yield { via: "grid", steps };
    }
  }
}

// Compare the same time steps with and without the action. An autonomous
// animation continuing to play is not evidence that a click was effective.
function trial(driver, steps) {
  const events = [];
  let previous = driver.read().events;
  for (const step of steps) {
    applyStep(driver, step);
    const now = driver.read().events;
    const carried = step.op !== "advance" && previous.every((e, i) => now[i] === e);
    events.push(...now.slice(carried ? previous.length : 0));
    previous = now;
  }
  return { ...observation(driver.read()), events };
}

async function branch(backend, trace, prefix, fn) {
  const driver = await backend.open(trace);
  try {
    playPrefix(driver, trace.steps);
    playPrefix(driver, prefix);
    return fn(driver);
  } finally {
    driver.dispose();
  }
}

function stateOf(snapshot) {
  const { events, ...state } = observation(snapshot);
  return state;
}

export async function explore(backend, input, {
  depth = 2, maxStates = 16, budget = 64, grid = 0, signal,
} = {}) {
  limit("depth", depth, 1, 8);
  limit("maxStates", maxStates, 1, 128);
  limit("budget", budget, 1, 512);
  limit("grid", grid, 0, 16);
  const trace = parseTrace(input);
  const states = [], edges = [], ids = new Map();
  const cuts = new Set();
  function remember(snapshot, distance, steps) {
    const state = stateOf(snapshot);
    const key = JSON.stringify(state);
    if (ids.has(key)) return ids.get(key);
    if (states.length >= maxStates) {
      cuts.add("states");
      return null;
    }
    const id = states.length;
    ids.set(key, id);
    states.push({ id, distance, steps, state });
    return id;
  }
  await branch(backend, trace, [], driver => remember(driver.read(), 0, []));
  outer: for (const current of states) {
    signal?.throwIfAborted();
    if (current.distance >= depth) {
      cuts.add("depth");
      continue;
    }
    const controls = new Map();
    const choices = await branch(backend, trace, current.steps, driver => {
      const list = [];
      for (const action of actions(driver.read(), driver, grid)) {
        list.push(action);
        if (list.length > budget - edges.length) break;
      }
      return list;
    });
    for (const action of choices) {
      signal?.throwIfAborted();
      if (edges.length >= budget) {
        cuts.add("budget");
        break outer;
      }
      const steps = [...current.steps, ...action.steps];
      if (steps.length + trace.steps.length > MAX_STEPS) {
        cuts.add("steps");
        continue;
      }
      const clock = action.steps.filter(s => s.op === "advance");
      const clockKey = JSON.stringify(clock.map(s => s.seconds));
      if (!controls.has(clockKey)) {
        const control = await branch(backend, trace, current.steps, driver => trial(driver, clock));
        controls.set(clockKey, control);
      }
      const baseline = controls.get(clockKey);
      const edge = await branch(backend, trace, current.steps, driver => {
        const effect = trial(driver, action.steps);
        const after = driver.read();
        const to = remember(after, current.distance + 1, steps);
        const change = difference(baseline, effect);
        const result = { from: current.id, to, ...action, change, events: effect.events };
        if (action.target?.role === 12) {
          result.selected = Boolean(locate(after.nodes, action.target)?.stateFlags & 2);
        }
        return result;
      });
      edges.push(edge);
    }
  }
  return { runtime: backend.runtime, states, edges, limitedBy: [...cuts] };
}

// Use the same physical point on both backends. Recomputing the center on
// the second side would conceal a moved target. Each sample is a fresh run.
export async function sweep(left, right, input, target, {
  start = 1450, end = 1550, interval = 2, hold = 0, via = "pointer", signal,
} = {}) {
  if (via !== "pointer" && via !== "semantic") throw Error("Expected pointer or semantic");
  if (via === "semantic" && hold) throw Error("A semantic tap has no pointer hold time");
  limit("start", start, 0, 86400000);
  limit("end", end, start, 86400000);
  limit("interval", interval, 1, 86400000);
  limit("hold", hold, 0, 60000);
  limit("samples", Math.floor((end - start) / interval) + 1, 1, 256);
  const trace = parseTrace(input);
  if (trace.steps.length + 7 > MAX_STEPS) throw RangeError("No room for click probes");
  const samples = [];
  for (let ms = start; ms <= end; ms += interval) {
    signal?.throwIfAborted();
    const prefix = [advance(ms / 1000)];
    const ref = await branch(left, trace, prefix, driver => {
      const node = locate(driver.read().nodes, target);
      if (!node) return null;
      const point = [node.x + node.width / 2, node.y + node.height / 2];
      const steps = via === "semantic"
        ? [operation(target, "tap"), advance(0), advance(.016)]
        : [...clickSteps(...point, hold / 1000), advance(.016)];
      return { point, width: node.width, height: node.height, steps, after: trial(driver, steps) };
    });
    if (!ref) {
      samples.push({ ms, missing: true });
      continue;
    }
    const after = await branch(right, trace, prefix, driver => trial(driver, ref.steps));
    samples.push({
      ms, point: ref.point, width: ref.width, height: ref.height,
      left: ref.after.values, right: after.values,
      change: difference(ref.after, after), steps: [...prefix, ...ref.steps],
    });
  }
  return { left: left.runtime, right: right.runtime, target, via, samples };
}
