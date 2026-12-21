import { compare } from "./compare.mjs";
import { search } from "./search.mjs";
import { adjacent, finiteFloat } from "./numbers.mjs";
import { assetDigest, parseTrace } from "./trace.mjs";

const MAX_TRACES = 8;
const OMITTED_KEYS = [
  "implicitDefault", "invalidValue", "invalidInput",
  "missingOffset", "invalidOffset", "truncated",
];

function message(error) {
  return error?.message ?? String(error);
}

function aborted(error) {
  return error?.name === "AbortError" || error?.code === "ABORT_ERR";
}

function checkAbort(signal) {
  signal?.throwIfAborted();
}

function rethrowIfAborted(signal, error) {
  if (signal?.aborted) checkAbort(signal);
  if (aborted(error)) throw error;
}

function withoutDigest(trace) {
  const { sha256: _, ...rest } = trace;
  return rest;
}

function failureType(error) {
  const text = message(error);
  return /Expected (value|input|selected|visible|focused|focus|event)|Unwatched property|Missing semantic target|Unobservable input/.test(text)
    ? "assertion" : "replay";
}

function sameTraceShape(a, b) {
  const shape = trace => JSON.stringify({
    board: trace.board ?? 0,
    machine: trace.machine ?? 0,
    clip: trace.clip ?? -1,
    watch: trace.watch ?? [],
    steps: trace.steps ?? [],
  });
  return shape(a) === shape(b);
}

function neutralizeExpectations(steps) {
  return steps.map(step => step.op === "expect" ? { op: "observe" } : step);
}

function nextThreshold(value) {
  const from = Math.fround(value);
  let to = adjacent(from, 1);
  if (!finiteFloat(to)) to = adjacent(from, -1);
  to = Math.fround(to);
  if (!finiteFloat(to) || Object.is(to, from)) {
    throw Error("No adjacent finite Float32 threshold for " + from);
  }
  return to;
}

function omittedReport(value) {
  const out = {};
  for (const key of OMITTED_KEYS) {
    const count = value?.[key] ?? 0;
    if (!Number.isInteger(count) || count < 0) {
      throw Error("Invalid mutable omission count " + key);
    }
    out[key] = count;
  }
  return out;
}

async function readSites(bytes, board, machine) {
  const { mutableSites } = await import("../../_build/js/release/build/inspection/inspection.js");
  if (typeof mutableSites !== "function") {
    throw Error("Inspection mutableSites export is missing");
  }
  const result = JSON.parse(mutableSites(bytes, board, machine));
  if (result.error) throw Error(result.error);
  if (!Array.isArray(result.entries) || result.entries.length > 512) {
    throw Error("Invalid mutable site report");
  }
  const omitted = omittedReport(result.omitted);
  if (typeof result.truncated !== "boolean" ||
    result.truncated !== (omitted.truncated > 0)) {
    throw Error("Invalid mutable site truncation report");
  }
  const entries = result.entries.map(entry => {
    if (!entry || !Number.isInteger(entry.object) || entry.object < 0 ||
      !Number.isInteger(entry.input) || entry.input < 0 ||
      !Number.isInteger(entry.offset) || entry.offset < 0 ||
      typeof entry.value !== "number" || !finiteFloat(entry.value)) {
      throw Error("Invalid mutable site entry");
    }
    return {
      object: entry.object, input: entry.input, offset: entry.offset,
      value: Math.fround(entry.value),
    };
  });
  return { entries, omitted, truncated: result.truncated };
}

// Why: JSON cannot retain the sign of -0, so zero compares by value here while
// the encoded bytes and the adjacent target still select the exact mutation.
function sameFloat(a, b) {
  return a === Math.fround(b);
}

function mutatedBytes(original, site) {
  if (site.offset < 0 || site.offset + 4 > original.length) {
    throw Error("Mutable site offset is outside the asset");
  }
  const copy = new Uint8Array(original.length);
  copy.set(original);
  const view = new DataView(copy.buffer, copy.byteOffset, copy.byteLength);
  const before = view.getFloat32(site.offset, true);
  if (!sameFloat(before, site.from)) {
    throw Error("Mutable site does not match the encoded Float32 value at its offset");
  }
  view.setFloat32(site.offset, site.to, true);
  const after = view.getFloat32(site.offset, true);
  if (!Object.is(after, Math.fround(site.to))) {
    throw Error("Mutable site did not encode the expected Float32 value");
  }
  return copy;
}

export async function mutate(bytes, traces, {
  openBackend, discover = false, limit = 8, depth = 2, budget = 64, signal,
} = {}) {
  if (!(bytes instanceof Uint8Array)) {
    throw TypeError("Expected asset bytes as a Uint8Array or Buffer");
  }
  const original = Uint8Array.from(bytes);
  if (!Array.isArray(traces) || traces.length < 1 || traces.length > MAX_TRACES) {
    throw TypeError("Expected 1 to 8 parsed v1 traces");
  }
  const normalized = traces.map(trace => parseTrace(trace));
  const { board, machine, clip } = normalized[0];
  for (const trace of normalized.slice(1)) {
    if (trace.board !== board || trace.machine !== machine || trace.clip !== clip) {
      throw Error("Traces must select the same board, machine and clip");
    }
  }
  if (typeof openBackend !== "function") throw TypeError("Expected an openBackend function");
  if (typeof discover !== "boolean") throw TypeError("discover must be a boolean");
  if (!Number.isInteger(limit) || limit < 1 || limit > 32) {
    throw RangeError("limit must be an integer from 1 to 32");
  }
  if (!Number.isInteger(depth) || depth < 0 || depth > 8) {
    throw RangeError("depth must be an integer from 0 to 8");
  }
  if (!Number.isInteger(budget) || budget < 1 || budget > 512) {
    throw RangeError("budget must be an integer from 1 to 512");
  }
  checkAbort(signal);

  const originalDigest = await assetDigest(original);
  checkAbort(signal);
  const failures = [];
  let omitted = omittedReport(null);
  let inspected = [];
  let truncated = false;
  try {
    const report = await readSites(original, board, machine);
    checkAbort(signal);
    inspected = report.entries;
    omitted = report.omitted;
    truncated = report.truncated;
  } catch (error) {
    rethrowIfAborted(signal, error);
    failures.push({ scope: "inspection", type: "decode", error: message(error) });
  }
  checkAbort(signal);
  let defs;
  try {
    defs = inspected.map(entry => ({
      ...entry, from: entry.value, to: nextThreshold(entry.value),
    }));
  } catch (error) {
    failures.push({ scope: "inspection", type: "range", error: message(error) });
    defs = [];
  }
  const limits = [];
  if (defs.length > limit) limits.push("limit");
  if (truncated || omitted.truncated > 0) limits.push("sites");

  const site = (def, status, extra = {}) => ({
    object: def.object, input: def.input, from: def.from, to: def.to,
    status, ...extra,
  });
  const counts = {
    traces: normalized.length, eligible: defs.length, listed: 0,
    tested: 0, detected: 0, missed: 0, inconclusive: 0, untested: 0, trials: 0,
  };

  let baselineFailed = false;
  let originalBackend;
  let loadError;
  try {
    checkAbort(signal);
    originalBackend = await openBackend(Uint8Array.from(original), withoutDigest(normalized[0]));
    checkAbort(signal);
    if (!originalBackend || typeof originalBackend.sha256 !== "string") {
      throw Error("Original backend has no digest");
    }
    if (originalBackend.sha256 !== originalDigest) {
      throw Error("Original backend digest does not match the asset bytes");
    }
  } catch (error) {
    rethrowIfAborted(signal, error);
    loadError = message(error);
    originalBackend = undefined;
  }
  for (const [index, trace] of normalized.entries()) {
    checkAbort(signal);
    if (trace.sha256 !== undefined && trace.sha256 !== originalDigest) {
      baselineFailed = true;
      failures.push({
        scope: "baseline", trace: index, type: "sha",
        error: "Trace asset SHA-256 mismatch",
      });
      continue;
    }
    if (!originalBackend) {
      baselineFailed = true;
      failures.push({ scope: "baseline", trace: index, type: "load", error: loadError });
      continue;
    }
    try {
      checkAbort(signal);
      const control = await compare(originalBackend, originalBackend, trace);
      checkAbort(signal);
      if (!control.equal) {
        baselineFailed = true;
        failures.push({
          scope: "baseline", trace: index, type: "control",
          error: "Original replay control produced a difference",
        });
      }
    } catch (error) {
      rethrowIfAborted(signal, error);
      baselineFailed = true;
      failures.push({
        scope: "baseline", trace: index, type: failureType(error), error: message(error),
      });
    }
  }

  if (baselineFailed) {
    checkAbort(signal);
    const sites = defs.slice(0, limit).map(def =>
      site(def, "inconclusive", { reason: "baseline" }));
    counts.listed = sites.length;
    counts.inconclusive = sites.length;
    counts.untested = Math.max(0, defs.length - limit);
    return {
      status: "inconclusive", runtime: originalBackend?.runtime, sha256: originalDigest,
      selection: { board, machine, clip }, sites, counts, omitted, limits, failures,
    };
  }

  const sites = [];
  const firstTrace = normalized[0];
  async function variantFor(def) {
    const changed = mutatedBytes(original, def);
    const digest = await assetDigest(changed);
    checkAbort(signal);
    const { sha256: _, ...factory } = firstTrace;
    const backend = await openBackend(changed, factory);
    checkAbort(signal);
    if (!backend || typeof backend.sha256 !== "string") {
      throw Error("Variant backend has no digest");
    }
    if (backend.sha256 !== digest) {
      throw Error("Variant backend digest does not match the mutated bytes");
    }
    if (digest === originalDigest) {
      throw Error("Mutated bytes have the original digest");
    }
    if (backend.runtime !== originalBackend.runtime) {
      const error = Error("Variant backend runtime changed from " +
        originalBackend.runtime + " to " + backend.runtime);
      error.code = "runtime";
      throw error;
    }
    return backend;
  }

  counts.untested = Math.max(0, defs.length - limit);
  for (let index = 0; index < Math.min(defs.length, limit); index++) {
    checkAbort(signal);
    const def = defs[index];
    counts.tested++;
    let variant;
    try {
      variant = await variantFor(def);
    } catch (error) {
      rethrowIfAborted(signal, error);
      const runtime = error?.code === "runtime";
      failures.push({
        scope: "trial", site: index, type: runtime ? "runtime" : "load",
        error: message(error),
      });
      sites.push(site(def, "inconclusive", { reason: runtime ? "runtime" : "variant" }));
      counts.inconclusive++;
      continue;
    }
    let detected = false, failed = false, detectedBy, evidence;
    for (const [traceIndex, trace] of normalized.entries()) {
      checkAbort(signal);
      // Why: compare shares one trace across both assets. The caller SHA and
      // the mutated digest were checked above, so the internal copy omits it.
      const trial = {
        ...withoutDigest(trace), steps: neutralizeExpectations(trace.steps),
      };
      try {
        counts.trials++;
        const first = await compare(originalBackend, variant, trial);
        checkAbort(signal);
        if (!first.equal) {
          counts.trials++;
          const repeat = await compare(originalBackend, variant, trial);
          checkAbort(signal);
          if (!repeat.equal &&
            JSON.stringify(repeat.first) === JSON.stringify(first.first)) {
            if (!detected) {
              detected = true;
              detectedBy = traceIndex;
              evidence = first.first;
            }
          } else {
            failed = true;
            failures.push({
              scope: "trial", site: index, trace: traceIndex, type: "unrepeatable",
              error: "Difference did not repeat on fresh instances",
            });
          }
        }
      } catch (error) {
        rethrowIfAborted(signal, error);
        failed = true;
        failures.push({
          scope: "trial", site: index, trace: traceIndex,
          type: failureType(error), error: message(error),
        });
      }
    }
    if (detected) {
      counts.detected++;
      sites.push(site(def, "detected", {
        detectedBy, ...(evidence ? { evidence } : {}),
      }));
    } else if (failed) {
      counts.inconclusive++;
      sites.push(site(def, "inconclusive", { reason: "comparison" }));
    } else {
      counts.missed++;
      sites.push(site(def, "missed"));
    }
  }
  counts.listed = sites.length;

  let status;
  if (failures.length > 0 || counts.inconclusive > 0 ||
    counts.untested > 0 || limits.length > 0) {
    status = "inconclusive";
  } else if (defs.length === 0) {
    status = "no-sites";
  } else if (counts.missed > 0) {
    status = "missed";
  } else {
    status = "detected";
  }

  let discovery, witness, witnessSite;
  if (discover && sites.some(entry => entry.status === "missed")) {
    const cases = [];
    let attempts = 0, reductions = 0, found = false;
    const base = { ...withoutDigest(firstTrace), sha256: originalDigest, steps: [] };
    for (let index = 0; index < sites.length; index++) {
      if (sites[index].status !== "missed") continue;
      checkAbort(signal);
      const def = defs[index];
      let variant;
      try {
        variant = await variantFor(def);
      } catch (error) {
        rethrowIfAborted(signal, error);
        if (error?.code === "runtime") {
          status = "inconclusive";
          failures.push({
            scope: "discovery", site: index, type: "runtime", error: message(error),
          });
          cases.push({ site: index, status: "inconclusive", error: message(error) });
          break;
        }
        cases.push({ site: index, status: "failed", error: message(error) });
        continue;
      }
      try {
        const result = await search(originalBackend, base, {
          right: variant, depth, budget, signal,
        });
        checkAbort(signal);
        attempts += result.attempts ?? 0;
        reductions += result.reduced?.attempts ?? 0;
        if (result.status === "different") {
          const candidate = structuredClone(result.reduced.trace);
          if (candidate.sha256 !== originalDigest) {
            cases.push({
              site: index, status: "failed",
              error: "Witness is not bound to the original digest",
            });
            continue;
          }
          if (normalized.some(trace => sameTraceShape(candidate, trace))) {
            cases.push({
              site: index, status: "duplicate", attempts: result.attempts,
              limitedBy: result.limitedBy,
            });
            continue;
          }
          witness = candidate;
          witnessSite = {
            index, object: def.object, input: def.input,
            from: def.from, to: def.to,
          };
          cases.push({
            site: index, status: "found", attempts: result.attempts,
            reductions: result.reduced.attempts, limitedBy: result.limitedBy,
            first: {
              index: result.reduced.first.index,
              op: result.reduced.first.op,
              field: result.reduced.first.field,
            },
          });
          found = true;
          break;
        }
        cases.push({
          site: index,
          status: result.status === "inconclusive" ? "limited" : "not-found",
          attempts: result.attempts, limitedBy: result.limitedBy,
        });
      } catch (error) {
        rethrowIfAborted(signal, error);
        cases.push({ site: index, status: "failed", error: message(error) });
      }
    }
    discovery = { depth, budget, attempts, reductions, found, cases };
  }

  checkAbort(signal);
  return {
    status, runtime: originalBackend?.runtime, sha256: originalDigest,
    selection: { board, machine, clip }, sites, counts, omitted, limits, failures,
    ...(discovery ? { discovery } : {}),
    ...(witness ? { witness, witnessSite } : {}),
  };
}
