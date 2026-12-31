// Why: reversible timed transitions need the portable cursor's continuity
// snapshot, fixed-duration mix, optional elastic ease and reset blend pose.
// Keep it out of the core helper prelude unless a module uses this shape.
import { advance, apply, spill } from "./motion.mjs";
import { ease } from "./curve.mjs";

const f = Math.fround;

function transitionFactor(curve, value) {
  return curve ? ease(0, 1, value, undefined, curve, true) : value;
}

function blendWeights(sources, value) {
  const count = sources.length, weights = new Array(count).fill(0);
  if (!Number.isFinite(value)) return weights;
  let low = 0, high = count - 1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    const at = sources[mid][1];
    if (at === value) {
      low = mid;
      break;
    }
    if (at < value) low = mid + 1;
    else high = mid - 1;
  }
  const left = low > 0 ? sources[low - 1] : undefined;
  const right = low < count ? sources[low] : undefined;
  let t = 1;
  if (left && right && left[1] !== right[1]) {
    const raw = (value - left[1]) / (right[1] - left[1]);
    t = Number.isFinite(raw) ? Math.min(1, Math.max(0, raw)) : 0;
  } else if (left && !right) {
    t = 0;
  }
  for (let i = 0; i < count; i++) {
    const at = sources[i][1];
    if (right && at === right[1]) weights[i] = t;
    else if (left && at === left[1]) weights[i] = 1 - t;
  }
  return weights;
}

export function reversible(pose, inputs, spec) {
  const { anim, blend, driver, input, forward, back, reset = [], snapshot, layer, vm, second } = spec;
  const booleanMode = second !== undefined;
  let selected = 0, previous = -1, active = null;
  let duration = 0, mix = 1, mixFrom = 1, transitionCompleted = true;
  let transitionReset = null, resetPose = [], lastReset = [];
  const selectedClock = { elapsed: 0, reference: 0, seconds: undefined, direction: 1 };
  const previousClock = { elapsed: 0, reference: 0 };

  function enterState(state) {
    lastReset = resetPose;
    resetPose = [];
    if (state === 1) {
      for (const [slot, value] of reset) {
        resetPose.push([slot, value === null ? pose[slot] : value]);
      }
    }
  }

  function snapshotPose() {
    transitionReset = transitionCompleted
      ? null : snapshot.map(slot => [slot, pose[slot]]);
  }

  function matches(edge) {
    if (booleanMode) return Boolean(vm.value) === edge.value;
    const value = Boolean(inputs[input]);
    return edge.op === 0 ? value : !value;
  }

  function ready() {
    if (selected === 0) {
      return matches(forward)
        ? { to: 1, ms: forward.ms, curve: forward.curve ?? null } : null;
    }
    return matches(back) ? { to: 0, ms: back.ms, curve: back.curve ?? null } : null;
  }

  function paintState(state, time, weight, base, contributions, folded) {
    if (state === 0) return apply(anim, time, weight, 1, folded);
    if (booleanMode) return apply(second, time, weight, 1, folded);
    const weights = blendWeights(blend, inputs[driver]);
    if (weight !== 0) {
      for (const [slot, value] of base) pose[slot] = value;
    }
    let best = -1, result;
    for (let i = 0; i < blend.length; i++) {
      const result_i = apply(blend[i][0], time, weights[i] * weight, 1, false);
      if (contributions) {
        contributions.push({
          layer, clip: result_i[0], weight: weights[i] * weight, frame: result_i[1],
        });
      }
      if (weights[i] > best) {
        best = weights[i];
        result = result_i;
      }
    }
    return result;
  }

  function paint(contributions) {
    if (transitionReset) {
      for (const [slot, value] of transitionReset) pose[slot] = value;
    }
    let stateMix = 1;
    if (previous >= 0 && mix < 1) {
      const fromMix = mixFrom === 0 ? 0 : transitionFactor(active.curve, mixFrom);
      const easedMix = transitionFactor(active.curve, mix);
      if (fromMix !== 0) {
        paintState(previous, previousClock, fromMix, lastReset, contributions, false);
      }
      stateMix = easedMix;
    }
    return paintState(selected, selectedClock, stateMix, resetPose, contributions,
      booleanMode || selected === 0);
  }

  return (dt, contributions) => {
    const start = contributions.length;
    const stateClip = selected === 0 ? anim : (booleanMode ? second : null);
    const carry = booleanMode ? spill([stateClip, 1], selectedClock.elapsed, dt) : 0;
    advance(selectedClock, dt, stateClip, 1);
    if (previous >= 0) {
      previousClock.elapsed += dt;
      previousClock.reference = f(previousClock.reference + f(dt));
      let next = f(f(mix) + f(f(dt) / f(duration)));
      if (next > 1) next = 1;
      else if (next < 0) next = 0;
      mix = next;
      if (mix === 1 && !transitionCompleted) {
        previous = -1;
        mixFrom = 1;
        transitionReset = null;
        transitionCompleted = true;
      }
    }
    let result = paint(contributions);
    const edge = ready();
    if (edge) {
      const wasMixing = !transitionCompleted && mix < 1;
      const oldSelected = selected;
      duration = f(f(edge.ms) / 1000);
      previous = oldSelected;
      previousClock.elapsed = selectedClock.elapsed;
      previousClock.reference = selectedClock.reference;
      mix = 0;
      mixFrom = wasMixing ? 0 : 1;
      active = edge;
      transitionCompleted = false;
      snapshotPose();
      selected = edge.to;
      selectedClock.elapsed = 0;
      selectedClock.reference = 0;
      selectedClock.seconds = undefined;
      selectedClock.direction = 1;
      if (booleanMode) {
        advance(selectedClock, carry, selected === 0 ? anim : second, 1);
      }
      enterState(selected);
      contributions.length = start;
      result = paint(contributions);
    }
    return result;
  };
}
