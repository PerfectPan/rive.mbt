import { createHash } from "node:crypto";
import { isDeepStrictEqual } from "node:util";
import { layoutFields } from "../../lab/guard.mjs";

function digest(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

function difference({ base, candidate }) {
  const { width, height } = base.scene;
  let left = width, top = height, right = -1, bottom = -1, pixels = 0;
  for (let i = 0; i < base.pixels.length; i++) {
    if (base.pixels[i] === candidate.pixels[i]) continue;
    pixels++;
    const x = i % width, y = Math.floor(i / width);
    left = Math.min(left, x);
    top = Math.min(top, y);
    right = Math.max(right, x);
    bottom = Math.max(bottom, y);
  }
  return {
    pixels,
    bounds: pixels ? { x: left, y: top, width: right - left + 1, height: bottom - top + 1 } : null,
    baseRgbaSha256: digest(base.pixels),
    candidateRgbaSha256: digest(candidate.pixels),
  };
}

function control(before, after) {
  return {
    base: isDeepStrictEqual(before.base, after.base),
    candidate: isDeepStrictEqual(before.candidate, after.candidate),
  };
}

function effect(original, trial, initial, remaining) {
  if (remaining === 0) return "eliminated";
  if (remaining < initial) return "reduced";
  // Why: a different region can have exactly the same area. Ignore changes
  // shared by both SDKs outside the union of their two disagreement regions.
  for (let i = 0; i < original.base.pixels.length; i++) {
    const a = original.base.pixels[i], b = original.candidate.pixels[i];
    const c = trial.base.pixels[i], d = trial.candidate.pixels[i];
    if ((a !== b || c !== d) && (a !== c || b !== d)) return "changed";
  }
  return "unchanged";
}

function empty({ base, candidate }) {
  return !base.pixels.some(Boolean) && !candidate.pixels.some(Boolean);
}

async function tryField(bytes, field, sample, original, initial) {
  const copy = new Uint8Array(bytes);
  const view = new DataView(copy.buffer);
  if (view.getFloat32(field.offset, true) !== Math.fround(field.value)) {
    throw Error("Stored value does not match the decoded field");
  }
  view.setFloat32(field.offset, 0, true);
  const trial = await sample(copy);
  if (!isDeepStrictEqual(original.base.scene, trial.base.scene) ||
      !isDeepStrictEqual(original.candidate.scene, trial.candidate.scene)) {
    return { effect: "inconclusive", reason: "Changed scene or viewport" };
  }
  const result = difference(trial);
  const stable = control(trial, await sample(copy));
  if (!stable.base || !stable.candidate || empty(trial)) {
    return { effect: "inconclusive", reason: "Unstable or empty trial", stable, result };
  }
  return {
    effect: effect(original, trial, initial, result.pixels), stable, result,
    changed: {
      base: !isDeepStrictEqual(original.base.pixels, trial.base.pixels),
      candidate: !isDeepStrictEqual(original.candidate.pixels, trial.candidate.pixels),
    },
  };
}

export async function compareLayout(bytes, sample, limit, offset = 0) {
  const pair = await sample(bytes);
  const report = { assetSha256: digest(bytes) };
  if (pair.base.unsupported || pair.candidate.unsupported) {
    const side = pair.base.unsupported ? "base" : "candidate";
    return { ...report, status: "inconclusive", reason: side + " SDK: " + pair[side].unsupported, trials: [] };
  }
  const stable = control(pair, await sample(bytes));
  report.stable = stable;
  if (!isDeepStrictEqual(pair.base.scene, pair.candidate.scene)) {
    return {
      ...report, status: "inconclusive", reason: "Different scene or viewport",
      baseScene: pair.base.scene, candidateScene: pair.candidate.scene, trials: [],
    };
  }
  report.scene = pair.base.scene;
  report.original = difference(pair);
  report.trials = [];
  if (!stable.base || !stable.candidate || empty(pair)) {
    return { ...report, status: "inconclusive", reason: "Unstable or empty original" };
  }
  if (!report.original.pixels) return { ...report, status: "equal" };

  const fields = layoutFields(bytes);
  const page = fields.slice(offset, offset + limit);
  report.eligible = fields.length;
  report.offset = offset;
  report.skipped = fields.length - page.length;
  report.nextOffset = offset + page.length < fields.length ? offset + page.length : null;
  for (const field of page) {
    let outcome;
    try {
      outcome = await tryField(bytes, field, sample, pair, report.original.pixels);
    } catch (error) {
      outcome = { effect: "inconclusive", reason: error.message };
    }
    report.trials.push({ type: "LayoutComponent", ...field, replacement: 0, ...outcome });
  }

  report.replayed = control(pair, await sample(bytes));
  if (!report.replayed.base || !report.replayed.candidate) {
    for (const trial of report.trials) trial.effect = "inconclusive";
    return { ...report, status: "inconclusive", reason: "Original did not replay" };
  }
  return { ...report, status: "different" };
}
