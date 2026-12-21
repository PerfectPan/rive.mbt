export function finiteFloat(value) {
  return typeof value === "number" && Number.isFinite(value) &&
    Number.isFinite(Math.fround(value));
}

// Why: condition constants and blend thresholds are Float32. A fixed epsilon
// can cross another boundary, or round straight back to the same number.
export function adjacent(value, direction) {
  const float = new Float32Array([Math.fround(value)]);
  const bits = new Uint32Array(float.buffer);
  if (value === 0) return direction * 2 ** -149;
  bits[0] += value > 0 ? direction : -direction;
  return float[0];
}

function boundaryReport(backend, source, inputs) {
  if (!source || typeof source !== "object" || !Array.isArray(source.entries)) {
    throw Error("Invalid numeric boundary report" +
      (backend.runtime ? " from " + backend.runtime : ""));
  }
  if (source.entries.length > 4096) throw Error("Numeric boundary report is too large");
  const entries = [];
  for (const raw of source.entries) {
    if (!raw || typeof raw !== "object") throw Error("Invalid numeric boundary entry");
    const { input, value, kind, object } = raw;
    if (!Number.isInteger(input) || input < 0 || input >= inputs.length ||
      inputs[input]?.kind !== "number") {
      throw Error("Numeric boundary references a non-numeric input " + input);
    }
    if (!finiteFloat(value)) throw Error("Numeric boundary requires a finite Float32 value");
    if (typeof kind !== "string") throw Error("Invalid numeric boundary kind");
    const entry = { input, value: Math.fround(value), kind };
    if (object !== undefined) {
      if (!Number.isInteger(object) || object < 0) throw Error("Invalid numeric boundary object");
      entry.object = object;
    }
    entries.push(entry);
  }
  return { sha256: backend.sha256, entries, truncated: Boolean(source.truncated) };
}

export async function numericProbes(backends, trace, inputs, extra = []) {
  if (!Array.isArray(inputs)) throw TypeError("Expected input list");
  if (!Array.isArray(extra)) throw TypeError("Expected explicit numbers array");
  if (!Array.isArray(backends)) throw TypeError("Expected backend list");
  const result = new Map();
  for (const [index, slot] of inputs.entries()) {
    if (slot.kind === "number") result.set(index, new Set());
  }
  for (const item of extra) {
    if (!item || typeof item !== "object") throw TypeError("Expected a number { index, value }");
    const { index, value } = item;
    if (!result.has(index)) throw Error("Expected a numeric input at index " + index);
    if (!finiteFloat(value)) throw Error("Expected a finite Float32 input at index " + index);
    result.get(index).add(Math.fround(value));
  }
  const hints = [];
  for (const backend of backends) {
    if (!backend || typeof backend.boundaries !== "function") continue;
    const source = await backend.boundaries(trace);
    if (source === undefined || source === null) continue;
    const report = boundaryReport(backend, source, inputs);
    hints.push(report);
    for (const { input, value } of report.entries) result.get(input).add(value);
  }
  for (const { entries } of hints) {
    for (const { input, value } of entries) {
      for (const direction of [-1, 1]) {
        const neighbor = adjacent(value, direction);
        if (finiteFloat(neighbor)) result.get(input).add(Math.fround(neighbor));
      }
    }
  }
  for (const [index, values] of result) {
    const range = Array.isArray(inputs[index].range) ? inputs[index].range : [];
    for (const x of [...range, 0, 1]) {
      if (finiteFloat(x)) values.add(Math.fround(x));
    }
  }
  return { numbers: result, hints };
}
