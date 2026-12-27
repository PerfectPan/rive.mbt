import { applyStep, observation, readExpected, supportsOperation } from "./session.mjs";
import { MAX_STEPS, parseStep, parseTrace, sameValue } from "./trace.mjs";
import { checkpoint, differenceWithoutInputEcho, reduceTrace } from "./compare.mjs";
import { actions, limit } from "./explore.mjs";
import { numericProbes } from "./numbers.mjs";
import { parseEdgeHint } from "./edges.mjs";
import { locate } from "./selector.mjs";

const MAX_COVERAGE_ITEMS = 128;
const MAX_COVERAGE_OBSERVATIONS = 4096;
const MAX_CHOICES_PER_PATH = 4096;

function actionInfo(action) {
  const info = { via: action.via };
  if (action.target) info.target = action.target;
  if (action.name !== undefined) info.name = action.name;
  const first = action.steps[0];
  if (first?.op === "input") {
    info.index = first.index;
    info.value = first.value;
  }
  if (action.x !== undefined && action.y !== undefined) {
    info.x = action.x;
    info.y = action.y;
  }
  info.steps = action.steps.map(step => step.op);
  return info;
}

function codedError(code, message) {
  return Object.assign(new Error(message), { code });
}

function capabilityError(side, index, step) {
  return codedError("capabilities", "Capability mismatch: " + side + " does not support " + step.op + " at step " + index);
}

function stepError(side, index, step, cause) {
  return new Error(side + " step " + index + " (" + step.op + "): " + cause.message, { cause });
}

function matches(snapshot, goal) {
  if (goal.kind === "event") {
    const fired = snapshot.events.includes(goal.name);
    return fired === Boolean(goal.equals ?? true);
  }
  if (goal.target && goal.kind !== "visible" && !locate(snapshot.nodes, goal.target)) {
    return false;
  }
  return sameValue(readExpected(snapshot, goal), goal.equals);
}

function incompatible(message, detail) {
  const error = codedError("incompatible", message);
  if (detail) error.detail = detail;
  return error;
}

function inputMismatch(left, right) {
  const length = Math.max(left.length, right.length);
  const observed = value => value ? { name: value.name, kind: value.kind } : null;
  for (let i = 0; i < length; i++) {
    const a = left[i], b = right[i];
    if (!a || !b) {
      return {
        index: i, reason: "missing", missing: !a ? "left" : "right",
        left: observed(a), right: observed(b),
      };
    }
    if (a.name !== b.name) {
      return { index: i, reason: "renamed", left: observed(a), right: observed(b) };
    }
    if (a.kind !== b.kind) {
      return { index: i, reason: "incompatible", left: observed(a), right: observed(b) };
    }
  }
  return null;
}

function checkPair(a, b) {
  if (a.width !== b.width || a.height !== b.height) {
    throw incompatible("Incompatible artboard dimensions", {
      field: "dimensions", index: null, reason: "incompatible",
      left: { width: a.width, height: a.height },
      right: { width: b.width, height: b.height },
    });
  }
  const mismatch = inputMismatch(a.inputs, b.inputs);
  if (mismatch) {
    throw incompatible("Incompatible input names, kinds or order", {
      field: "inputs", ...mismatch,
    });
  }
}

const POINTER_OPS = ["pointerMove", "pointerDown", "pointerUp"];

function hasPointer(driver) {
  return POINTER_OPS.every(op => driver.capabilities.includes(op));
}

function* choices(snapshot, driver, grid, numbers, waits, edges = []) {
  yield* actions(snapshot, driver, grid, numbers, edges);
  for (const ms of waits) {
    yield { via: "wait", steps: [{ op: "advance", seconds: ms / 1000 }] };
  }
}

function stableGoalPoint(goal, step, index, baseLength) {
  // Why: semantic updates may wait for advance(0), while events can be
  // transient and must be observed immediately after the firing step.
  if (goal.kind === "event") return true;
  if (index === baseLength) return true;
  return index > baseLength && step?.op === "advance";
}

function coverage(inputs, cuts) {
  const visited = new Set(), events = new Set(), targets = new Map();
  const controls = inputs.map(({ name, kind, range }, index) => {
    const slot = {
      index, name, kind, attempted: false, values: new Set(), range: Array.isArray(range) ? [...range] : [],
    };
    return slot;
  });
  const attempts = [], uncovered = [];
  let uncoveredCount = 0, observationsTruncated = false;
  let writeEchoes = 0, rawChanges = 0;

  return {
    record(snapshot, step, previous, countChange) {
      const observed = observation(snapshot);
      if (visited.size < MAX_COVERAGE_OBSERVATIONS) {
        const { events: names, ...state } = observed;
        visited.add(JSON.stringify(state));
      } else {
        observationsTruncated = true;
      }
      for (const name of snapshot.events) events.add(name);
      if (step?.op === "input") {
        const slot = controls[step.index];
        if (slot) {
          slot.attempted = true;
          if (typeof step.value === "number") slot.values.add(Math.fround(step.value));
        }
      }
      if (step?.target && (step.op === "act" || step.op === "focus")) {
        const item = { target: step.target, action: step.action ?? "focus" };
        if (targets.size < MAX_COVERAGE_ITEMS) targets.set(JSON.stringify(item), item);
      }
      if (previous && step && countChange) {
        const before = observation(previous);
        const change = differenceWithoutInputEcho(before, observed, step);
        if (change) {
          rawChanges++;
        } else if (step.op === "input" && controls[step.index]?.kind !== "trigger" &&
          !sameValue(before.inputs?.[step.index], observed.inputs?.[step.index])) {
          writeEchoes++;
        }
      }
    },
    attempt(action) {
      const record = action ? actionInfo(action) : { via: "unknown" };
      record.outcome = "started";
      attempts.push(record);
      return record;
    },
    finish(record, outcome) {
      if (record) record.outcome = outcome;
    },
    uncovered(reason, action, error) {
      uncoveredCount++;
      if (uncovered.length < MAX_COVERAGE_ITEMS) {
        const item = action ? actionInfo(action) : {};
        item.reason = reason;
        if (error) item.error = error;
        uncovered.push(item);
      }
    },
    summary(numbers) {
      const inputReport = controls.map(({ values, ...slot }) => {
        const entry = { ...slot, attempted: slot.attempted, values: [...values] };
        if (slot.kind === "number") {
          entry.candidates = numbers instanceof Map && numbers.has(slot.index)
            ? [...numbers.get(slot.index)] : [];
        }
        if (!entry.range.length) delete entry.range;
        return entry;
      });
      return {
        complete: false,
        observations: visited.size,
        observationsTruncated,
        events: [...events],
        semanticActions: [...targets.values()],
        inputs: inputReport,
        attempts,
        uncovered: { count: uncoveredCount, items: uncovered },
        writeEchoes,
        rawChanges,
        limits: [...cuts],
      };
    },
  };
}

export async function search(left, input, {
  right, goal: rawGoal, depth = 2, budget = 64, grid = 0, numbers = [], waits = [],
  bounds, signal, reduceBudget = 128, hitEdges, work,
} = {}) {
  limit("depth", depth, 0, 8);
  limit("budget", budget, 1, 512);
  limit("grid", grid, 0, 16);
  limit("reduction budget", reduceBudget, 1, 1024);
  if (!Array.isArray(numbers)) throw TypeError("Expected numbers array");
  if (!Array.isArray(waits)) throw TypeError("Expected waits array");
  limit("number samples", numbers.length, 0, 256);
  limit("wait samples", waits.length, 0, 32);
  for (const ms of waits) limit("wait", ms, 1, 60000);
  for (const item of numbers) {
    if (!item || typeof item !== "object" || !Number.isInteger(item.index) || item.index < 0) {
      throw RangeError("Expected a numeric input at index " + item?.index);
    }
    if (typeof item.value !== "number" || !Number.isFinite(item.value) ||
      !Number.isFinite(Math.fround(item.value))) {
      throw RangeError("Expected a finite Float32 input at index " + item.index);
    }
  }
  if (bounds !== undefined && (!Number.isFinite(bounds) || bounds < 0)) {
    throw RangeError("Invalid bounds tolerance");
  }
  let edgeRequested = false, edgePoints = [], edgeReport = null;
  if (hitEdges !== undefined && hitEdges !== false && hitEdges !== null) {
    const normalized = parseEdgeHint(hitEdges);
    edgeRequested = true;
    edgePoints = normalized.points;
    edgeReport = normalized.report;
  }
  const parsedGoal = rawGoal === undefined ? null : (
    rawGoal && typeof rawGoal === "object" && !Object.hasOwn(rawGoal, "op")
      ? { op: "expect", ...rawGoal } : rawGoal
  );
  const goal = parsedGoal === null ? null : parseStep(parsedGoal);
  if (goal && (goal.op !== "expect" || right)) throw Error("Expected one reachability assertion");
  const trace = parseTrace(input);
  if (trace.sha256 && trace.sha256 !== left.sha256) throw Error("Trace asset SHA-256 mismatch");
  trace.sha256 = left.sha256;
  const peer = right && { ...trace, sha256: right.sha256 };
  const queue = [{ steps: [], level: 0, initial: true }];
  const cuts = new Set();
  const failures = [];
  let probes, seen, attempts = 0, pointerChecked = false;
  const byKind = new Map();
  if (edgeRequested) byKind.set("edge", 0);
  const baseLength = trace.steps.length;
  const cut = (reason, action, error) => {
    cuts.add(reason);
    seen.uncovered(reason, action, error);
  };

  function apply(driver, side, index, step) {
    try {
      applyStep(driver, step);
    } catch (cause) {
      throw stepError(side, index, step, cause);
    }
  }

  function enqueue(a, b, snapshot, path) {
    if (path.level >= depth) return;
    const edgeActions = edgePoints.length && hasPointer(a) && (!b || hasPointer(b))
      ? edgePoints : [];
    let scanned = 0;
    for (const action of choices(snapshot, a, grid, probes.numbers, waits, edgeActions)) {
      if (++scanned > MAX_CHOICES_PER_PATH) {
        cut("choices", action);
        break;
      }
      if (action.steps.some(step => !supportsOperation(a, step) ||
        (b && !supportsOperation(b, step)))) {
        cut("capabilities", action);
        continue;
      }
      const steps = [...path.steps, ...action.steps];
      if (baseLength + steps.length > MAX_STEPS) {
        cut("steps", action);
        continue;
      }
      if (queue.length - 1 >= budget) {
        cut("budget", action);
        break;
      }
      queue.push({
        steps, level: path.level + 1, initial: false, via: action.via, action,
        from: baseLength + path.steps.length,
      });
    }
  }

  async function probe(sequence, path) {
    signal?.throwIfAborted();
    if (work) {
      if (!Number.isInteger(work.remaining) || work.remaining < 0) throw TypeError("Invalid work budget");
      if (work.remaining === 0) throw codedError("work-budget", "Aggregate work budget exhausted");
      work.remaining--;
    }
    const a = await left.open(trace);
    let b;
    try {
      if (right) {
        b = await right.open(peer);
        checkPair(a, b);
      }
      signal?.throwIfAborted();
      if (!seen) {
        probes = await numericProbes(right ? [left, right] : [left], trace, a.inputs, numbers);
        seen = coverage(a.inputs, cuts);
        if (probes.hints.some(source => source.truncated)) cuts.add("boundaries");
        if (depth > 0 && edgeReport?.truncated) cuts.add("edges");
      }
      if (!pointerChecked) {
        pointerChecked = true;
        if (depth > 0) {
          if (edgeRequested || grid > 0) {
            const missing = POINTER_OPS.some(op => !supportsOperation(a, { op })) ||
              (b && POINTER_OPS.some(op => !supportsOperation(b, { op })));
            if (missing) {
              cuts.add("capabilities");
              if (edgeRequested) {
                seen.uncovered(
                  "capabilities",
                  { via: "edge", steps: POINTER_OPS.map(op => ({ op })) },
                  "edge sampling requires pointerMove, pointerDown and pointerUp",
                );
              }
              if (grid > 0) {
                seen.uncovered(
                  "capabilities",
                  { via: "grid", steps: POINTER_OPS.map(op => ({ op })) },
                  "pointer grid requires pointerMove, pointerDown and pointerUp",
                );
              }
            }
          }
          if (edgeRequested && edgePoints.length === 0) {
            cut(
              "edges",
              { via: "edge", steps: [] },
              "edge sampling found no usable closed vector outlines",
            );
          }
        }
      }
      let previous = null;
      for (let i = 0; i <= sequence.steps.length; i++) {
        signal?.throwIfAborted();
        const step = sequence.steps[i - 1];
        if (step) {
          if (!supportsOperation(a, step)) throw capabilityError("left", i, step);
          if (b && !supportsOperation(b, step)) throw capabilityError("right", i, step);
          apply(a, "left", i, step);
          if (b) apply(b, "right", i, step);
        }
        signal?.throwIfAborted();
        const snapshot = a.read();
        if (path && (path.initial || i > path.from)) {
          seen.record(snapshot, step, previous, !path.initial);
        }
        const op = step?.op ?? "initial";
        if (b) {
          const diff = checkpoint(snapshot, b.read(), step, i === sequence.steps.length, { bounds });
          if (diff) return { index: i, op, ...diff };
        } else if (goal && i >= baseLength &&
          stableGoalPoint(goal, step, i, baseLength) && matches(snapshot, goal)) {
          return { index: i, op, goal };
        }
        previous = snapshot;
        if (path && i === sequence.steps.length) enqueue(a, b, snapshot, path);
      }
      return null;
    } finally {
      try { b?.dispose(); } finally { a.dispose(); }
    }
  }

  const summary = () => ({
    depth, budget, attempts, attemptsByKind: Object.fromEntries(byKind),
    limitedBy: [...cuts], coverage: seen.summary(probes.numbers),
    boundaries: probes.hints, failures,
    ...(edgeRequested ? { edges: { ...edgeReport, attempts: byKind.get("edge") ?? 0 } } : {}),
  });

  for (const path of queue) {
    if (work?.remaining === 0) {
      if (path.initial) throw codedError("work-budget", "Aggregate work budget exhausted");
      cuts.add("total-budget");
      seen.uncovered("total-budget", path.action);
      break;
    }
    let attemptRecord = null;
    if (!path.initial) {
      attempts++;
      byKind.set(path.via, (byKind.get(path.via) ?? 0) + 1);
      attemptRecord = seen?.attempt(path.action);
    }
    const sequence = { ...trace, steps: trace.steps.concat(path.steps) };
    let first;
    try {
      first = await probe(sequence, path);
    } catch (error) {
      if (signal?.aborted || error?.name === "AbortError") throw error;
      if (error?.code === "work-budget") {
        if (path.initial) throw error;
        cuts.add("total-budget");
        seen.uncovered("total-budget", path.action);
        seen.finish(attemptRecord, "limited");
        break;
      }
      if (path.initial) {
        if (error?.code === "capabilities" || error?.code === "incompatible") throw error;
        throw new Error("Replay failed: " + error.message, { cause: error });
      }
      if (error?.code === "capabilities") {
        cut("capabilities", path.action, error.message);
        seen.finish(attemptRecord, "capabilities");
      } else {
        cuts.add("replay");
        if (failures.length < MAX_COVERAGE_ITEMS) {
          failures.push({ ...actionInfo(path.action), error: error.message });
        }
        seen.uncovered("replay", path.action, error.message);
        seen.finish(attemptRecord, "failed");
      }
      continue;
    }
    seen.finish(attemptRecord, first ? "witness" : "completed");
    if (!first) continue;
    if (right) {
      let reduced;
      try {
        reduced = await reduceTrace(sequence, first, probe, reduceBudget, { signal });
      } catch (error) {
        if (error?.code !== "work-budget") throw error;
        cuts.add("total-budget");
        return { ...summary(), status: "inconclusive" };
      }
      const peerTrace = { ...reduced.trace, sha256: right.sha256 };
      return { ...summary(), status: "different", first, reduced, peerTrace };
    }
    const witness = { ...sequence, steps: sequence.steps.slice(0, first.index) };
    let repeated;
    try {
      repeated = await probe(witness, null);
    } catch (error) {
      if (signal?.aborted || error?.name === "AbortError") throw error;
      if (error?.code === "capabilities") throw error;
      throw new Error("Replay failed while verifying the goal witness: " + error.message, { cause: error });
    }
    if (!repeated?.goal || repeated.index !== first.index) {
      throw Error("Goal did not repeat at the same endpoint on a fresh instance");
    }
    return { ...summary(), status: "reached", first, trace: witness };
  }
  const status = !goal && !right ? "sampled" : cuts.size ? "inconclusive" : goal ? "not-found" : "no-difference";
  return { ...summary(), status };
}
