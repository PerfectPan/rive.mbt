import { controlMachine, inputTapPlan, tabPlan } from "./tabs.mjs";
import { stringControlPlan, stringGeometry } from "./string-control.mjs";
import { compose, matrix } from "./canvas.mjs";
import { invert, skinned } from "./rig.mjs";

export class CompileError extends Error {
  constructor(message) {
    super(message);
    this.name = "CompileError";
  }
}

function check(ok, reason) {
  if (!ok) throw new CompileError(reason);
}

const MAX_CLIP_MASKS_PER_DRAW = 8;
const MAX_CLIP_MASK_CONTOURS = 4096;

const owners = new Map([
  [2, [1, 2, 3, 40, 41, 147]], [3, [1, 2, 3, 40, 41]],
  [147, [1, 2, 3, 40, 41]],
  [40, [1, 2, 40, 41]], [41, [1, 2, 40, 41]],
  [43, [16]], [44, [43]], [45, [5]], [46, [6]],
  ...[4, 7, 8, 16, 51, 52].map(kind => [kind, [2, 3]]),
  ...[5, 6, 34, 35].map(kind => [kind, [16]]),
  [20, [1, 3, 409]], [24, [1, 3]], [42, [2, 3]],
  [409, [1, 409]], [420, [1, 409]], [668, [3, 409]],
  [1058, [409]], [1068, [409, 3]], [1066, [3]],
  [17, [20, 24]], [18, [20, 24]], [22, [20, 24]], [19, [17, 22]], [47, [24]],
  [92, [1, 2, 3]], [96, [92]],
]);
const pointProperties = new Map([
  [5, [24, 25]],
  [6, [24, 25, 84, 85, 86, 87]],
  [34, [24, 25, 79, 80, 81]],
  [35, [24, 25, 82, 83]],
]);
const animated = new Map([
  [1, [18]], [2, [13, 14, 15, 16, 17, 18]], [3, [13, 14, 15, 16, 17, 18]],
  ...pointProperties,
  [18, [37]], [19, [38]], [24, [47]], [47, [115]], [668, [997]],
  [92, [13, 14, 15, 16, 17, 18]], [98, [202]], [40, [15]], [41, [15, 91]], [147, [296]],
]);

// Why: interpolator, validated constraint (whose fixed transforms are
// precomputed into draws) and kind 9 shape-slot records are inert components.
// They keep their slot in the artboard object table so draw ids and animation
// targets remain aligned.
const inert = new Set([9, 28, 138, 174, 82, 83, 87, 88, 89, 165]);

function clipSourceIds(nodes) {
  const sources = new Set();
  for (const node of nodes) {
    if (node.kind === 42 && node.props[94] !== false &&
      Number.isInteger(node.props[92])) sources.add(node.props[92]);
  }
  return sources;
}

function validateEvents(nodes, callbackTargets = new Set()) {
  for (const [index, node] of nodes.entries()) {
    if (node.kind !== 128) continue;
    const props = node.props;
    check(props[5] === undefined || (Number.isInteger(props[5]) && props[5] === 0),
      "unsupported event parent");
    if (callbackTargets.has(index)) {
      check(props[4] === undefined ||
        (typeof props[4] === "string" && props[4].length <= 4096), "invalid event name");
      for (const key of Object.keys(props)) {
        check(["4", "5", "396", "397"].includes(key),
          `unsupported event property ${key}`);
      }
      for (const key of ["396", "397"]) {
        if (props[key] !== undefined) {
          check(typeof props[key] === "number" && Number.isFinite(props[key]) &&
            Math.abs(props[key]) <= 1_000_000, "invalid event coordinate");
        }
      }
    } else {
      check(typeof props[4] === "string" && props[4].length > 0 && props[4].length <= 4096,
        "invalid event name");
      for (const key of Object.keys(props)) {
        check(key === "4" || key === "5", `unsupported event property ${key}`);
      }
    }
  }
}

function components(records, {
  allowEvents = false, allowLayoutShapes = false, allowSoloShapes = false,
  allowParents = false,
} = {}) {
  const nodes = [];
  for (const { kind, props } of records) {
    if (kind === 31 || kind === 53) break;
    const inertKind = inert.has(kind) || kind === 128;
    if (kind === 128) check(allowEvents, "unsupported event scope");
    const parentComponent = allowParents && [92, 95, 98, 148].includes(kind);
    check(!nodes.length ? kind === 1 : inertKind || owners.has(kind) || parentComponent,
      kind === 168 ? "unsupported record 168" : `misplaced component ${kind}`);
    nodes.push({
      kind, props, parent: inertKind ? 0 : props[5] ?? 0,
      children: [], slots: new Map(),
    });
  }
  const clipSources = clipSourceIds(nodes);
  for (let i = 1; i < nodes.length; i++) {
    const { kind, parent, props } = nodes[i];
    if (inert.has(kind) || kind === 128) continue;
    const parentKind = nodes[parent]?.kind;
    let owner = owners.get(kind)?.includes(parentKind);
    if (allowParents && kind === 92) owner = [1, 2, 3, 147].includes(parentKind);
    else if (allowParents && (kind === 95 || kind === 98)) owner = parentKind === 92;
    else if (allowParents && kind === 148) owner = [1, 2, 3, 40, 41].includes(parentKind);
    check(owner ||
      (allowLayoutShapes && parentKind === 409 && [2, 3, 147].includes(kind)) ||
      (allowSoloShapes && parentKind === 147 && [3, 4, 7].includes(kind)),
      `unsupported parent of component ${i}`);
    nodes[parent].children.push(i);
    if (kind === 420) {
      check(nodes[parent].props[494] === i, "unmatched layout style");
    }
    if (kind === 3) {
      let steps = 0;
      for (let at = parent; at; at = nodes[at].parent) {
        check(++steps <= nodes.length, "invalid component hierarchy");
        nodes[at].hasShapes = true;
      }
    }
    if (kind === 20 || kind === 24) {
      const disabledSourcePaint = props[41] === false && clipSources.has(parent);
      check(((props[41] ?? true) || disabledSourcePaint) &&
        (props[50] ?? true) && (props[47] ?? 1) > 0,
        `unsupported invisible or non-scaling paint ${i}`);
      check((props[48] ?? 0) <= 2 && (props[49] ?? 0) <= 2, "invalid stroke cap or join");
    }
  }
  return nodes;
}

function eventName(nodes, id) {
  check(Number.isInteger(id) && id >= 0 && id < nodes.length && nodes[id]?.kind === 128,
    "invalid event reference");
  const name = nodes[id].props[4];
  check(typeof name === "string" && name.length > 0 && name.length <= 4096,
    "invalid event name");
  return name;
}

function elasticCurve(node) {
  check(node?.kind === 174, "invalid transition interpolator");
  const p = node.props;
  check(p[5] === undefined || p[5] === 0, "unsupported interpolator parent");
  const easing = p[405] ?? 1, amplitude = p[406] ?? 1, period = p[407] ?? 1;
  check(Number.isInteger(easing) && easing >= 0 && easing <= 2,
    "invalid elastic interpolator");
  check(Number.isFinite(amplitude) && amplitude >= 0 && amplitude <= 1_000_000 &&
    Number.isFinite(period) && period >= 0 && period <= 1_000_000,
    "invalid elastic interpolator");
  return [4, easing, amplitude, period];
}

function checkReversibleClip(clip, label) {
  check(clip && Array.isArray(clip.tracks) && clip.tracks.length > 0 &&
    Number.isFinite(clip.fps) && clip.fps > 0,
    `missing reversible ${label} tracks`);
  for (const track of clip.tracks) {
    check(track && Array.isArray(track.keys) && track.keys.length === 1,
      "reversible tracks require one key");
    const value = track.keys[0][1];
    check(typeof value === "number" && Number.isFinite(value),
      "reversible tracks require numeric values");
    check(![37, 38, 296, 997].includes(track.property),
      "unsupported reversible keyed property");
  }
}

// Why: both reversible layers share the two-state Entry/Any/Exit layout and
// transition timing rules. Derive their order from the Entry transition and
// keep each pair's state sources, driver and conditions in its validator.
function reversiblePair(layer, pairKinds, nodes) {
  const { states, entry, any } = layer;
  check(Number.isInteger(entry) && entry >= 0 && entry < states.length,
    "unsupported reversible entry");
  let entryIdx = -1, anyIdx = -1, exitIdx = -1;
  const pair = [];
  for (let i = 0; i < states.length; i++) {
    const state = states[i];
    check(!state.enters.length, "unsupported reversible event action");
    if (pairKinds.includes(state.kind)) {
      pair.push(i);
    } else if (state.kind === 63) {
      check(entryIdx < 0, "unsupported reversible states");
      entryIdx = i;
    } else if (state.kind === 62) {
      check(anyIdx < 0, "unsupported reversible states");
      anyIdx = i;
    } else if (state.kind === 64) {
      check(exitIdx < 0, "unsupported reversible states");
      exitIdx = i;
    } else {
      throw new CompileError("unsupported reversible state");
    }
  }
  check(pair.length === 2 && entryIdx === entry && states.length <= 5 &&
    (any < 0 || any === anyIdx), "unsupported reversible states");
  for (let i = 0; i < states.length; i++) {
    const state = states[i];
    if (i === anyIdx || i === exitIdx) {
      check(!state.edges.length && !state.sources.length,
        "unsupported reversible state graph");
    }
  }
  const entryState = states[entryIdx];
  check(!entryState.sources.length && entryState.edges.length === 1,
    "unsupported reversible entry");
  const entryEdge = entryState.edges[0];
  check(pair.includes(entryEdge.to) && !entryEdge.ms && !entryEdge.conditions.length &&
    entryEdge.flags === 0 && entryEdge.exit === undefined &&
    entryEdge.interpolatorId === undefined, "unsupported reversible entry transition");
  const firstIdx = entryEdge.to;
  const secondIdx = pair.find(index => index !== firstIdx);
  const first = states[firstIdx], second = states[secondIdx];
  check(first.kind === pairKinds[0] && second.kind === pairKinds[1],
    "unsupported reversible entry transition");
  check(first.speed === 1 && second.speed === 1,
    "unsupported reversible state speed");
  check(first.edges.length === 1, "reversible animation requires one transition");
  check(second.edges.length === 1, "reversible blend requires one transition");
  const forwardEdge = first.edges[0], backEdge = second.edges[0];
  check(forwardEdge.to === secondIdx && backEdge.to === firstIdx,
    "unsupported reversible transition target");
  const verify = (edge, allowCurve) => {
    check(edge.flags === 32, "unsupported reversible transition flags");
    check(Number.isFinite(edge.ms) && edge.ms > 0 &&
      Math.fround(Math.fround(edge.ms) / 1000) > 0,
      "unsupported reversible transition duration");
    check(edge.exit === undefined, "unsupported reversible exit time");
    check(edge.conditions.length === 1,
      "reversible transition requires one condition");
    let curve = null;
    if (edge.interpolatorId !== undefined) {
      check(allowCurve, "unsupported transition interpolation");
      const id = edge.interpolatorId;
      check(Number.isInteger(id) && id >= 0 && id < nodes.length && nodes[id]?.kind === 174,
        "invalid transition interpolator");
      curve = elasticCurve(nodes[id]);
    }
    return { condition: edge.conditions[0], ms: edge.ms, curve };
  };
  return {
    first, second,
    forward: verify(forwardEdge, false),
    back: verify(backEdge, true),
  };
}

function validateReversibleLayer(layer, machine, scene, nodes) {
  const { first: animState, second: blendState, forward: rawForward, back: rawBack } =
    reversiblePair(layer, [61, 76], nodes);
  check(Number.isInteger(animState.clip) && animState.clip >= 0 &&
    animState.clip < scene.clips.length, "invalid reversible timeline");
  check(!animState.sources.length, "invalid reversible animation state");
  checkReversibleClip(scene.clips[animState.clip], "animation");
  check(blendState.clip === undefined, "invalid reversible blend state");
  check(blendState.resetFlags === 2, "unsupported blend reset flags");
  const infos = machine.inputs ?? [];
  check(Number.isInteger(blendState.driver) && blendState.driver >= 0 &&
    blendState.driver < infos.length, "unsupported blend driver");
  check(infos[blendState.driver]?.kind === "number", "invalid blend driver input");
  check(blendState.sources.length >= 2 && blendState.sources.length <= 64,
    "unsupported blend source count");
  for (const source of blendState.sources) {
    check(Number.isInteger(source.clip) && source.clip >= 0 &&
      source.clip < scene.clips.length, "invalid blend animation");
    check(Number.isFinite(source.at), "invalid blend threshold");
    checkReversibleClip(scene.clips[source.clip], "blend");
  }
  const describe = ({ condition, ms, curve }) => {
    check(condition.kind === 71 && (condition.op === 0 || condition.op === 1),
      "unsupported reversible condition");
    check(Number.isInteger(condition.input) && condition.input >= 0 &&
      condition.input < infos.length, "invalid transition input");
    check(infos[condition.input]?.kind === "boolean", "invalid transition input");
    return { op: condition.op, input: condition.input, ms, curve };
  };
  const forward = describe(rawForward);
  const back = describe(rawBack);
  check(forward.input === back.input && forward.op !== back.op,
    "reversible transitions require opposite boolean tests");
  check(infos.length === 2 &&
    infos.filter(input => input.kind === "boolean").length === 1 &&
    infos.filter(input => input.kind === "number").length === 1,
    "unsupported reversible machine inputs");
  return {
    animation: animState.clip,
    sources: blendState.sources.map(source => ({ clip: source.clip, at: source.at })),
    driver: blendState.driver,
    input: forward.input,
    forward: { op: forward.op, ms: forward.ms },
    back: { op: back.op, ms: back.ms, curve: back.curve },
  };
}

function validateBooleanReversibleLayer(layer, scene, nodes) {
  const { first, second, forward: rawForward, back: rawBack } =
    reversiblePair(layer, [61, 61], nodes);
  check(!first.sources.length && !second.sources.length,
    "invalid boolean animation state");
  check(Number.isInteger(first.clip) && first.clip >= 0 && first.clip < scene.clips.length &&
    Number.isInteger(second.clip) && second.clip >= 0 && second.clip < scene.clips.length,
    "invalid boolean timeline");
  checkReversibleClip(scene.clips[first.clip], "boolean animation");
  checkReversibleClip(scene.clips[second.clip], "boolean animation");
  const describe = ({ condition, ms, curve }) => {
    check(condition.kind === 482 && condition.vm === true &&
      typeof condition.value === "boolean", "unsupported boolean reversible condition");
    return { value: condition.value, ms, curve };
  };
  const forward = describe(rawForward);
  const back = describe(rawBack);
  check(forward.value !== back.value,
    "boolean reversible transitions require opposite boolean tests");
  return {
    animation: first.clip,
    second: second.clip,
    forward,
    back,
  };
}

// Why: the player already validated references and typed conditions. Keep the
// order of transitions, including conditional edges out of Entry.
function readMachine(records, machine, scene, nodes, structural = false) {
  check(machine, "unsupported machine");
  check(!machine.unsupported, `unsupported machine: ${machine.unsupported}`);
  const controls = (scene.tabs || scene.taps || scene.string || scene.boolean) &&
    controlMachine(records, check, scene.taps ? machine.inputs : undefined,
      Boolean(scene.string), Boolean(scene.boolean));
  const layers = [];
  let layer, state, edge, listener, modern;
  let actions = 0, eventActions = 0, inputs = 0, modernActions = 0;
  const rawListeners = [], buttonListeners = [];
  const finishModern = () => {
    if (!modern) return;
    check(modern.trigger, "button listener requires one input");
    check(modern.actions.length > 0, "button listener requires an action");
    buttonListeners.push({
      target: modern.target,
      event: modern.trigger.event,
      button: modern.trigger.button,
      actions: modern.actions,
    });
    modern = undefined;
  };
  for (const { kind, props: p } of controls?.body ?? records) {
    if (modern && [115, 118].includes(kind)) {
      throw new CompileError("unsupported button listener action");
    }
    if (modern && ![654, 658, 155, 117, 168].includes(kind)) finishModern();
    if (kind === 654) {
      finishModern();
      const target = p[224];
      const node = Number.isInteger(target) && target >= 0 ? nodes[target] : undefined;
      check(node?.kind === 3, "invalid button listener target");
      modern = { target, trigger: undefined, actions: [], inputs: new Set() };
      listener = undefined;
      continue;
    }
    if (kind === 658 || kind === 155) {
      check(modern, "misplaced button listener input");
      check(!modern.trigger, "duplicate button listener input");
      let button = 0;
      if (kind === 155) {
        const raw = p[468] ?? 0;
        check(Number.isInteger(raw) && raw >= 0 && raw <= 2, "invalid button value");
        button = raw;
      }
      const event = p[965];
      check(Number.isInteger(event) && [2, 3, 6].includes(event),
        "unsupported button listener input");
      modern.trigger = { event, button };
      continue;
    }
    if (kind === 117 && modern) {
      check(modern.trigger, "button listener action before input");
      const input = p[227];
      const info = Number.isInteger(input) && input >= 0 ? machine.inputs[input] : undefined;
      check(info && info.kind === "boolean", "invalid listener input");
      check(!modern.inputs.has(input), "duplicate listener input");
      const value = p[228] ?? 1;
      check(value === 0 || value === 1 || value === 2, "unsupported listener action");
      modern.inputs.add(input);
      modern.actions.push({ kind: 117, input, value });
      modernActions++;
      continue;
    }
    if (kind === 168 && modern) {
      check(modern.trigger, "button listener action before input");
      check(modern.trigger.event === 6, "unsupported button listener event");
      modern.actions.push({ kind: 168, name: eventName(nodes, p[389]) });
      modernActions++;
      continue;
    }
    if ([56, 58, 59].includes(kind)) {
      check(!layer && !listener, "misplaced machine input");
      inputs++;
    } else if (kind === 57) {
      layer = { states: [], entry: -1, any: -1 };
      layers.push(layer);
      state = edge = listener = undefined;
    } else if ([61, 62, 63, 64, 76].includes(kind)) {
      check(layer, "missing machine layer");
      if (kind === 63 || kind === 62) {
        const key = kind === 63 ? "entry" : "any";
        check(layer[key] < 0, `duplicate ${key} state`);
        layer[key] = layer.states.length;
      }
      state = {
        kind, clip: p[149], speed: p[292] ?? 1, driver: p[167], resetFlags: p[536] ?? 0,
        edges: [], sources: [], enters: [],
      };
      layer.states.push(state);
      edge = listener = undefined;
    } else if (kind === 75) {
      check(state?.kind === 76 && !edge && !listener && p[165] !== undefined, "invalid blend source");
      const at = p[166] ?? 0;
      check(Number.isInteger(p[165]) && p[165] >= 0 && p[165] < scene.clips.length,
        "invalid blend animation");
      check(Number.isFinite(at), "invalid blend threshold");
      check(!state.sources.length || state.sources.at(-1).at < at, "unsupported unordered blend thresholds");
      state.sources.push({ clip: p[165], at });
    } else if (kind === 65) {
      check(state && !listener, "unsupported transition flags or position");
      const flags = p[152] ?? 0, ms = p[158] ?? 0;
      edge = {
        to: p[151], ms, flags, conditions: [], exit: undefined, interpolatorId: p[350],
      };
      if (p[160] !== undefined || (flags !== 0 && flags !== 32)) {
        // Why: the Float32 reference clock measures clip travel only at
        // unit speed. A one-shot keeps its exit eligible once reached.
        const clip = scene.clips[state.clip];
        check(flags === 12 && p[160] === 100 && !edge.ms && state.kind === 61 &&
          state.speed === 1 && clip?.speed === 1 && clip.mode === 0 && clip.start === 0 &&
          clip.end > 0 && clip.fps > 0,
          "unsupported transition flags or exit time");
        edge.exit = Math.fround(Math.fround(clip.end) / Math.fround(clip.fps));
      }
      state.edges.push(edge);
    } else if (kind === 169) {
      check(state, "misplaced fire event");
      check(!listener, "unsupported listener fire event");
      check(!edge, "unsupported transition fire event");
      check(state.kind === 61, "unsupported event target state");
      check((p[393] ?? 0) === 0, "unsupported exit fire event");
      state.enters.push(eventName(nodes, p[392]));
    } else if (kind === 482 && (scene.tabs || scene.boolean)) {
      check(edge && !listener, "misplaced condition");
      edge.conditions.push(scene.boolean
        ? { kind, vm: true, value: p.value === true }
        : { kind, value: p[653] ?? 0 });
    } else if ([68, 70, 71].includes(kind)) {
      check(!scene.boolean, "unsupported boolean transition condition");
      check(edge && !listener, "misplaced condition");
      check(kind !== 71 || (p[156] ?? 0) <= 1, "invalid boolean comparison");
      if (structural) {
        const input = p[155];
        const info = Number.isInteger(input) && input >= 0 ? machine.inputs[input] : undefined;
        const expected = kind === 68 ? "trigger" : kind === 71 ? "boolean" : "number";
        check(info && info.kind === expected && (p[156] ?? 0) <= 5,
          "invalid condition input");
      }
      edge.conditions.push({ kind, input: p[155], op: p[156] ?? 0, value: p[157] ?? 0 });
    } else if (kind === 114) {
      const event = p[225] ?? 0;
      const target = p[224];
      if (structural) {
        check([0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 17].includes(event),
          "unsupported pointer listener");
        const node = Number.isInteger(target) && target >= 0 ? nodes[target] : undefined;
        check(node && [2, 3, 409].includes(node.kind), "invalid listener target");
      } else {
        check([0, 1, 2, 3, 4, 6].includes(event) && target !== undefined,
          "unsupported pointer listener");
      }
      listener = { target, kind: event, events: [], actions: [] };
      rawListeners.push(listener);
    } else if ([115, 117, 118].includes(kind)) {
      check(listener && (kind !== 117 || (p[228] ?? 1) <= 2), "unsupported listener action");
      if (structural) {
        const input = p[227];
        const info = Number.isInteger(input) && input >= 0 ? machine.inputs[input] : undefined;
        const expected = kind === 115 ? "trigger" : kind === 117 ? "boolean" : "number";
        check(info && info.kind === expected, "invalid listener input");
      }
      listener.actions.push({
        kind, input: p[227],
        value: kind === 117 ? (p[228] ?? 1) : kind === 115 ? 1 : (p[229] ?? 0),
      });
      actions++;
    } else if (kind === 168) {
      check(listener, "unsupported record 168");
      check(structural || listener.kind === 6, "unsupported listener event type");
      listener.events.push(eventName(nodes, p[389]));
      eventActions++;
    } else {
      throw new CompileError(`misplaced machine record ${kind}`);
    }
  }
  finishModern();
  const pointerActions = !structural &&
    rawListeners.some(listener => [0, 1, 4].includes(listener.kind));
  const pointerListeners = [];
  if (pointerActions) {
    const seen = new Set();
    check(!buttonListeners.length && !controls?.listeners?.length,
      "unsupported mixed pointer actions");
    for (const listener of rawListeners) {
      check([0, 1, 2, 3, 4].includes(listener.kind), "unsupported mixed pointer actions");
      check(listener.actions.length === 1 && !listener.events.length, "unsupported pointer action");
      const [action] = listener.actions;
      check(action.kind === 117, "unsupported pointer action");
      const input = action.input;
      const info = Number.isInteger(input) && input >= 0 ? machine.inputs?.[input] : undefined;
      check(info?.kind === "boolean", "invalid pointer action input");
      check(action.value === 0 || action.value === 1 || action.value === 2,
        "unsupported pointer action value");
      const target = listener.target;
      check(Number.isInteger(target) && target >= 0 && nodes[target], "invalid pointer action target");
      const shape = nodes[target].kind === 3 ? target : pathSoloGroupShape(nodes, target);
      check(shape > 0, "unsupported pointer listener");
      const key = target + ":" + listener.kind;
      check(!seen.has(key), "duplicate pointer listener");
      seen.add(key);
      pointerListeners.push({
        target: shape, event: listener.kind, input, action: 117, value: action.value,
      });
    }
  }
  check(layers.length && layers.length <= 32 && layers.length === machine.layers, "invalid layer count");
  check(actions + eventActions + modernActions <= 256, "listener action limit exceeded");
  // The public machine only lists down, up and click writes. Count the
  // remaining actions separately so a missing button write still fails.
  const hoverWrites = pointerListeners.filter(l => [0, 1, 4].includes(l.event)).length;
  check(inputs === machine.inputs.length && (structural || actions === machine.listeners.length + hoverWrites),
    "incomplete machine");
  let reversibleLayer = false;
  for (const layer of layers) {
    const { states, entry, any } = layer;
    check(entry >= 0 && states.length <= 256, "invalid state count or missing entry");
    const first = states[entry].edges;
    const once = first.length === 1 && !first[0].ms && !first[0].conditions.length &&
      !states[first[0].to]?.edges.length && !states[any]?.edges.length;
    const hasBlend = states.some(state => state.kind === 76);
    const hasBooleanCondition = states.some(state => state.edges.some(edge =>
      edge.conditions.some(condition => condition.vm === true)));
    if (scene.boolean && hasBlend) {
      throw new CompileError("unsupported boolean transition blend");
    }
    if (hasBlend && !once) {
      layer.reversible = validateReversibleLayer(layer, machine, scene, nodes);
      reversibleLayer = true;
    } else if (hasBooleanCondition) {
      check(scene.boolean, "unsupported boolean transition condition");
      layer.reversible = validateBooleanReversibleLayer(layer, scene, nodes);
      reversibleLayer = true;
    }
    for (const state of states) {
      if (state.kind === 76 && !layer.reversible) {
        check(once && state.sources.length && state.sources.length <= 64 && state.driver !== undefined,
          "unsupported blend transition, source count or driver");
        check(state.resetFlags === 0, "unsupported blend reset flags");
      }
      for (const edge of state.edges) {
        check([61, 76].includes(states[edge.to]?.kind), "unsupported transition target");
        if (!layer.reversible) {
          check(edge.flags !== 32, "unsupported transition flags or exit time");
          check(edge.interpolatorId === undefined, "unsupported transition interpolation");
        }
      }
    }
  }
  check(!reversibleLayer || (layers.length === 1 && actions === 0 && eventActions === 0 &&
    modernActions === 0 && !rawListeners.length && !buttonListeners.length),
    "unsupported reversible listeners");
  const clickListeners = [];
  for (const listener of rawListeners) {
    if (!listener.events.length) continue;
    check(!listener.actions.length, "unsupported mixed listener actions");
    clickListeners.push({ target: listener.target, events: listener.events });
  }
  check(!clickListeners.length || actions === 0, "unsupported mixed listener scopes");
  check(!buttonListeners.length ||
    (!rawListeners.length && actions === 0 && eventActions === 0),
    "unsupported mixed listener scopes");
  return {
    ...machine, layers,
    listeners: controls?.listeners ?? (pointerActions ? pointerListeners : machine.listeners),
    pointerActions, clickListeners, buttonListeners,
  };
}

function sections(scene, nodes, structural = false) {
  const machines = [], callbacks = new Map(), callbackTargets = new Set();
  let i = nodes.length, clip = 0;
  while (i < scene.records.length) {
    const header = scene.records[i++].kind;
    const start = i;
    while (i < scene.records.length && ![31, 53].includes(scene.records[i].kind)) i++;
    const records = scene.records.slice(start, i);
    if (header === 53) {
      machines.push(readMachine(records, scene.machines[machines.length], scene, nodes, structural));
      continue;
    }
    const clipIndex = clip++;
    const c = scene.clips[clipIndex];
    let target, track, property, count = 0, keys = 0;
    let callbackProperty, callbackTarget, callbackFrames, callbackLast;
    const clipCallbacks = [];
    const closeCallback = () => {
      if (callbackProperty !== 395) return;
      check(callbackFrames.length > 0, "empty callback track");
      clipCallbacks.push({ target: callbackTarget, frames: callbackFrames });
      callbackProperty = undefined;
      callbackTarget = undefined;
      callbackFrames = undefined;
      callbackLast = null;
    };
    for (const { kind, props } of records) {
      if (kind === 25) {
        closeCallback();
        target = props[51] ?? 0;
        track = undefined;
        property = undefined;
      } else if (kind === 26) {
        closeCallback();
        property = props[53];
        if (property === 395) {
          callbackProperty = 395;
          callbackTarget = target;
          callbackFrames = [];
          callbackLast = null;
          track = undefined;
          continue;
        }
        track = c.tracks[count++];
        check(track && track.target === target && track.property === property, "invalid animation track");
        check(animated.get(nodes[target]?.kind)?.includes(track.property),
          `unsupported animated property ${track.property} on component ${target}`);
        check(track.keys.length && track.keys.every(([f], k) => !k || f > track.keys[k - 1][0]),
          "empty or duplicate keyframe");
        check(track.keys.every((key) => {
          const ease = key[2];
          if (ease === 0 || ease === 1) return true;
          return Array.isArray(ease) && [2, 3, 4].includes(ease[0]) &&
            ease.length === (ease[0] === 4 ? 4 : 5) && ease.every(Number.isFinite);
        }), "invalid keyframe easing");
      } else if (kind === 171) {
        check(callbackProperty === 395, property === undefined
          ? "misplaced callback keyframe" : `unsupported callback property ${property}`);
        const frame = props[67] ?? 0;
        check(Number.isInteger(frame) && frame >= 0, "invalid callback frame");
        check(callbackLast === null || frame > callbackLast, "unordered callback keyframes");
        callbackFrames.push(frame);
        callbackLast = frame;
      } else {
        if (callbackProperty === 395) {
          if ([30, 37, 84, 50].includes(kind)) {
            throw new CompileError(`unsupported callback keyframe ${kind}`);
          }
          closeCallback();
          callbackProperty = undefined;
        }
        check(track && (kind === 30 || kind === 37 || kind === 84 || kind === 50),
          `misplaced animation record ${kind}`);
        if (kind === 50) check(track.property === 296, "invalid Solo key record");
        keys++;
      }
    }
    closeCallback();
    if (clipCallbacks.length) {
      check(Number.isInteger(c.fps) && c.fps > 0, "invalid callback clip fps");
      check(Number.isFinite(c.start) && Number.isFinite(c.end) && c.end > c.start,
        "invalid callback clip span");
      check(Number.isFinite(c.speed) && c.speed > 0, "invalid callback clip speed");
      check(c.mode === 0 || c.mode === 1, "unsupported callback loop mode");
      for (const callback of clipCallbacks) {
        check(Number.isInteger(callback.target) && callback.target >= 0 &&
          callback.target < nodes.length && nodes[callback.target]?.kind === 128,
          "invalid callback event reference");
        for (const frame of callback.frames) {
          check(frame >= c.start && frame <= c.end, "invalid callback frame");
        }
        callbackTargets.add(callback.target);
      }
      callbacks.set(clipIndex, clipCallbacks);
    }
    check(c.mode <= 2 && count === c.tracks.length &&
      keys === c.tracks.reduce((n, t) => n + t.keys.length, 0), "unsupported loop or invalid keys");
  }
  check(clip === scene.clips.length && machines.length === scene.machines.length, "incomplete artboard");
  return { machines, callbacks, callbackTargets };
}

// Why: static values can stay in the generated code. Only active tracks and
// writable bindings need a separate slot for each player.
function allocate(nodes, clips, scalar = null) {
  const initial = [];
  for (const clip of clips) {
    for (const track of clip.tracks) {
      const { target, property } = track;
      const { props, slots } = nodes[target];
      if (!slots.has(property)) {
        const fallback = { 16: 1, 17: 1, 18: 1, 37: 0xff747474, 38: 0xffffffff, 47: 1 };
        slots.set(property, initial.length);
        initial.push(props[property] ?? fallback[property] ?? 0);
      }
      track.slot = slots.get(property);
    }
  }
  if (scalar) {
    for (const target of scalar.color.targets) {
      const node = nodes[target];
      check(!node.slots.has(37), "scalar color binding conflicts with animation");
      node.slots.set(37, initial.length);
      initial.push(scalar.color.initial);
    }
    if (scalar.number) {
      if (scalar.timed) {
        const node = nodes[scalar.number.target];
        check(!node.slots.has(13), "scalar number binding conflicts with animation");
        node.slots.set(13, initial.length);
        initial.push(scalar.number.initial);
      } else {
        const node = nodes[scalar.number.solo];
        check(!node.slots.has(296), "scalar Solo binding conflicts with animation");
        node.slots.set(296, initial.length);
        initial.push(node.props[296]);
      }
    }
  }
  return initial;
}

function nodeIsAncestor(nodes, ancestor, id) {
  let at = id, steps = 0;
  while (at && steps <= nodes.length) {
    if (at === ancestor) return true;
    at = nodes[at]?.parent;
    steps++;
  }
  return false;
}

function shapePathSoloIds(nodes) {
  const out = [];
  for (let i = 1; i < nodes.length; i++) {
    if (nodes[i].kind === 147 &&
      nodes[i].children.some(id => [4, 7].includes(nodes[id]?.kind))) out.push(i);
  }
  return out;
}

function pathSoloInfo(nodes, id) {
  const node = nodes[id];
  if (node?.kind !== 147) return null;
  const shape = nodes[node.parent];
  if (shape?.kind !== 3) return null;
  const paths = node.children;
  if (!paths.length) return null;
  if (!paths.every(child => {
    const path = nodes[child];
    return path && [4, 7].includes(path.kind) && !path.children.length &&
      Number.isFinite(path.props[20]) && path.props[20] > 0 &&
      Number.isFinite(path.props[21]) && path.props[21] > 0;
  })) return null;
  return { soloId: id, shapeId: node.parent, pathIds: paths.slice() };
}

// A group can share a single hit test with its only drawable when that
// drawable owns the animated path. General group routing stays unsupported.
function pathSoloGroupShape(nodes, target) {
  if (nodes[target]?.kind !== 2) return -1;
  let shape = -1;
  function visit(id, depth) {
    if (depth > 8) return false;
    for (const child of nodes[id].children) {
      const node = nodes[child];
      if (node.kind === 2) {
        if (!visit(child, depth + 1)) return false;
      } else if (node.kind === 3 && shape === -1 && node.children.some(i => pathSoloInfo(nodes, i))) {
        shape = child;
      } else {
        return false;
      }
    }
    return true;
  }
  return visit(target, 0) ? shape : -1;
}

function activeLayoutClipCount(nodes, layoutBoxes, id) {
  let count = 0;
  for (let at = id; at > 0; at = nodes[at].parent) {
    const node = nodes[at];
    if (node.kind === 409 && node.props[196]) {
      const box = layoutBoxes.get(at);
      if (box && box.width > 0 && box.height > 0) count++;
    }
  }
  return count;
}

function validateLayoutBoxes(scene, nodes) {
  if (scene.layouts == null) {
    check(!nodes.some(node => node.kind === 409 || node.kind === 1066), "missing layout boxes");
    return null;
  }
  const participantHosts = new Set();
  for (let i = 1; i < nodes.length; i++) {
    const node = nodes[i];
    if (node.kind !== 1066) continue;
    check(node.parent > 0 && nodes[node.parent]?.kind === 3 &&
      !node.children.length, "invalid layout participant");
    check(node.props[596] === undefined || node.props[596] === 0 ||
      node.props[596] === 1, "invalid layout participant");
    check(!participantHosts.has(node.parent), "duplicate layout participant");
    participantHosts.add(node.parent);
  }
  check(Array.isArray(scene.layouts) && scene.layouts.length <= 8192,
    "invalid layout boxes");
  const boxes = [], seen = new Set();
  for (const raw of scene.layouts) {
    check(raw && typeof raw === "object" && !Array.isArray(raw), "invalid layout box");
    const { id, name, x, y, width, height } = raw;
    check(Number.isInteger(id) && id > 0 && id < nodes.length && !seen.has(id) &&
      (nodes[id]?.kind === 409 || participantHosts.has(id)), "invalid layout box");
    if (participantHosts.has(id)) {
      let at = nodes[id].parent, steps = 0, boxed = false;
      while (at && steps++ <= nodes.length) {
        if (nodes[at].kind === 409) { boxed = true; break; }
        at = nodes[at].parent;
      }
      check(boxed, "invalid layout box");
    }
    check(typeof name === "string" && name.length <= 4096, "invalid layout box");
    check([x, y, width, height].every(value =>
      typeof value === "number" && Number.isFinite(value)) && width >= 0 && height >= 0,
      "invalid layout box");
    seen.add(id);
    boxes.push({ id, name, x, y, width, height });
  }
  for (let i = 1; i < nodes.length; i++) {
    if (nodes[i].kind === 409) check(seen.has(i), "missing layout box");
  }
  return boxes;
}

function validateDraws(nodes, draws, listeners, clips, collapsed = null, layouts = null) {
  const layoutBoxes = layouts && new Map(layouts.map(box => [box.id, box]));
  const drawn = new Map(draws.map(d => [d.id, d]));
  const hiddenByParticipant = layouts && new Set();
  if (layouts) {
    for (const node of nodes) {
      if (node.kind === 1066 && node.props[596] === 1) hiddenByParticipant.add(node.parent);
    }
  }
  const clipSources = clipSourceIds(nodes);
  const visibleClips = nodes.filter(node => node.kind === 42 && node.props[94] !== false);
  for (const [i, node] of nodes.entries()) {
    if (node.kind === 409 || node.props[494] !== undefined) {
      const style = nodes[node.props[494]];
      check(style?.kind === 420 && style.parent === i, "invalid layout style reference");
    }
    if (node.kind === 42) {
      const sourceId = node.props[92];
      check(Number.isInteger(sourceId) && sourceId > 0 && sourceId < nodes.length &&
        nodes[sourceId]?.kind === 3, "clipping requires a shape source");
      check(node.parent !== sourceId &&
        !nodeIsAncestor(nodes, node.parent, sourceId) &&
        !nodeIsAncestor(nodes, sourceId, node.parent), "invalid clipping hierarchy");
      check(node.props[93] === undefined || [0, 1, 2].includes(node.props[93]),
        "invalid clipping fill rule");
      check(node.props[94] === undefined || typeof node.props[94] === "boolean",
        "invalid clipping visibility");
      let steps = 0;
      for (let at = sourceId; at; at = nodes[at].parent) {
        check(++steps <= nodes.length, "invalid clipping hierarchy");
        check(!nodes[at].slots.size, "animated clipping source is unsupported");
      }
    }
    if ([4, 7, 8, 16, 51, 52].includes(node.kind)) {
      let at = node.parent;
      while (nodes[at]?.kind === 2) {
        check(!nodes[at].slots.size, `animated local path group ${at} is unsupported`);
        at = nodes[at].parent;
      }
      if (nodes[at]?.kind === 147) {
        check([4, 7].includes(node.kind) && pathSoloInfo(nodes, at),
          "path has no shape");
        at = nodes[at].parent;
      }
      check(nodes[at]?.kind === 3, "path has no shape");
    }
    if (node.kind === 20 || node.kind === 24) {
      const sources = node.children.filter(id => nodes[id].kind !== 47);
      const hasDraw = drawn.has(node.parent);
      const disabledSourcePaint = node.props[41] === false && clipSources.has(node.parent);
      check(sources.length === 1 &&
        (hasDraw || collapsed?.has(node.parent) === true ||
          hiddenByParticipant?.has(node.parent) || disabledSourcePaint),
        `incomplete or hidden paint ${i}`);
      node.source = sources[0];
      const trims = node.children.filter(id => nodes[id].kind === 47);
      if (trims.some(id => nodes[id].slots.size)) {
        const shape = drawn.get(node.parent);
        const trim = nodes[trims[0]];
        check(shape && trims.length === 1 && !trim.props[114] && !trim.props[116] &&
          shape.paths.length === 1 && !shape.paths[0].closed &&
          shape.paths[0].segments.length === 2 &&
          shape.paths[0].segments[1].length === 2,
          "animated trim needs a single straight open stroke");
        node.trim = trims[0];
      }
    }
  }
  for (const clip of clips) {
    for (const track of clip.tracks) {
      if (track.property === 115) {
        const start = nodes[track.target].props[115] ?? 0;
        check(start >= 0 && start <= 1 && track.keys.every(([, v]) => v >= 0 && v <= 1),
          "animated trim end outside [0, 1]");
      }
    }
  }
  let totalMaskContours = 0;
  for (const d of draws) {
    check(Object.values(d.transform).every(Number.isFinite), "non-finite transform");
    if (d.soloPaths !== undefined) {
      check(nodes[d.id]?.kind === 3, "unsupported Solo option geometry");
      let info = null;
      for (const child of nodes[d.id].children) {
        const candidate = pathSoloInfo(nodes, child);
        if (candidate) {
          check(!info, "unsupported Solo option geometry");
          info = candidate;
        }
      }
      check(info && Array.isArray(d.soloPaths) && d.soloPaths.length > 0 &&
        d.soloPaths.length <= 64, "unsupported Solo option geometry");
      const seen = new Set();
      let segments = 0;
      for (const entry of d.soloPaths) {
        check(entry && Number.isInteger(entry.value) && !seen.has(entry.value) &&
          info.pathIds.includes(entry.value), "unsupported Solo option geometry");
        seen.add(entry.value);
        check(Array.isArray(entry.paths) && entry.paths.length > 0,
          "unsupported Solo option geometry");
        for (const path of entry.paths) {
          check(path && Array.isArray(path.segments) && path.segments.length >= 2 &&
            typeof path.closed === "boolean" &&
            path.segments.every(segment => Array.isArray(segment) &&
              segment.length >= 2 && segment.every(Number.isFinite)),
            "invalid Solo option geometry");
          segments += path.segments.length;
        }
      }
      check(segments <= 4096, "hit geometry limit exceeded");
    }
    d.paintIds = nodes[d.id].children.filter(i =>
      [20, 24].includes(nodes[i].kind) && nodes[i].props[41] !== false);
    check(d.paintIds.length === d.paints.length, "unsupported paint projection");
    check(Array.isArray(d.masks) && d.masks.length <= MAX_CLIP_MASKS_PER_DRAW,
      "clipping mask limit exceeded");
    for (const mask of d.masks) {
      check(mask && Array.isArray(mask.paths) && mask.paths.length > 0 &&
        typeof mask.evenodd === "boolean", "invalid clipping mask");
      for (const path of mask.paths) {
        check(Array.isArray(path?.segments) && path.segments.length >= 2 &&
          path.segments.every(segment => Array.isArray(segment) &&
            segment.every(Number.isFinite)), "invalid clipping mask");
      }
      totalMaskContours += mask.paths.length;
      check(totalMaskContours <= MAX_CLIP_MASK_CONTOURS, "clipping projection limit exceeded");
    }
    const expected = visibleClips.filter(clip => nodeIsAncestor(nodes, clip.parent, d.id)).length +
      (layoutBoxes ? activeLayoutClipCount(nodes, layoutBoxes, d.id) : 0);
    check(d.masks.length === expected, "clipping mask projection mismatch");
  }
  for (const clip of visibleClips) {
    check(draws.some(d => nodeIsAncestor(nodes, clip.parent, d.id)),
      "clipping shape has no display target");
  }
  for (const { target } of listeners) {
    const shape = drawn.get(target);
    check([3, 409].includes(nodes[target]?.kind) && !nodes[target].hasShapes && shape &&
      !shape.masks.length && shape.paints.length === 1 &&
      !shape.paints[0].width && !shape.paints[0].paths, "listener requires a single filled shape");
    const variants = shape.soloPaths ?? [{ paths: shape.paths }];
    for (const variant of variants) {
      check(variant.paths.reduce((n, p) => n + p.segments.length, 0) <= 1024,
        "hit geometry limit exceeded");
    }
  }
}

function pointerWorldBounds(draw, paths = draw.paths) {
  const { a, b, c, d, x, y } = draw.transform;
  check([a, b, c, d, x, y].every(Number.isFinite), "invalid pointer geometry");
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  for (const path of paths) {
    check(path && Array.isArray(path.segments), "invalid pointer geometry");
    for (const segment of path.segments) {
      check(Array.isArray(segment) && segment.length >= 2 && segment.length % 2 === 0,
        "invalid pointer geometry");
      for (let i = 0; i < segment.length; i += 2) {
        const px = a * segment[i] + c * segment[i + 1] + x;
        const py = b * segment[i] + d * segment[i + 1] + y;
        check(Number.isFinite(px) && Number.isFinite(py), "invalid pointer geometry");
        left = Math.min(left, px);
        top = Math.min(top, py);
        right = Math.max(right, px);
        bottom = Math.max(bottom, py);
      }
    }
  }
  check(left <= right && top <= bottom, "invalid pointer geometry");
  return [left, top, right, bottom];
}

function pointerBoxesOverlap(a, b) {
  return a[0] <= b[2] && b[0] <= a[2] && a[1] <= b[3] && b[1] <= a[3];
}

// Why: hover/enter/move actions need independent simple shape targets and
// static geometry. Opaque hit ordering is admitted only when its conservative
// world bounds cannot occlude any other drawable, so draw ordering is inert.
function validatePointerActions(
  scene, nodes, draws, listeners, clips, clicks, buttons, pointerActions,
) {
  const flagged = [];
  for (let i = 1; i < nodes.length; i++) {
    const node = nodes[i];
    if (node?.kind === 3 && node.props[129] !== undefined) {
      check(node.props[129] === 8, "unsupported pointer flag 129");
      flagged.push(i);
    } else if (node?.props?.[129] !== undefined) {
      check(false, "unsupported pointer flag 129");
    }
  }
  if (!pointerActions) {
    check(!flagged.length, "unsupported pointer flag 129");
    return;
  }
  check(!clicks.length && !buttons.length, "unsupported mixed pointer actions");
  check(!scene.definitions || scene.definitions.length === 0,
    "unsupported nested pointer actions");
  const pathSoloIds = new Set(shapePathSoloIds(nodes));
  const pathShapes = new Set();
  for (const id of pathSoloIds) {
    const info = pathSoloInfo(nodes, id);
    check(info, "unsupported Solo option geometry");
    pathShapes.add(info.shapeId);
  }
  check(!nodes.some((node, i) =>
    [40, 41, 42, 43, 44, 46, 48, 49, 92, 95, 96, 98,
      409, 451, 452, 559, 569].includes(node.kind) ||
    (node.kind === 147 && !pathSoloIds.has(i))),
    "unsupported pointer actions structure");
  const targets = new Set();
  for (const listener of listeners) {
    check(!Array.isArray(listener.actions), "unsupported mixed pointer actions");
    check([0, 1, 2, 3, 4].includes(listener.event), "unsupported pointer action event");
    check(listener.action === 117 && Number.isInteger(listener.input) &&
      (listener.value === 0 || listener.value === 1 || listener.value === 2),
      "unsupported pointer action");
    const target = listener.target;
    check(Number.isInteger(target) && target > 0 && target < nodes.length &&
      nodes[target]?.kind === 3 &&
      (nodes[target].parent === 0 || pathShapes.has(target)),
      "unsupported pointer action target");
    if (nodes[target].parent !== 0) {
      let at = nodes[target].parent, steps = 0;
      while (at) {
        check(++steps <= nodes.length && nodes[at], "invalid component hierarchy");
        check(nodes[at].kind === 2, "unsupported pointer action target");
        check(!nodes[at].slots?.size, "unsupported animated pointer actions");
        check(nodes[at].props[18] === undefined || nodes[at].props[18] === 1,
          "unsupported pointer opacity");
        at = nodes[at].parent;
      }
    }
    targets.add(target);
  }
  for (const shape of pathShapes) {
    check(targets.has(shape), "unsupported pointer action target");
  }
  const tracks = clips.flatMap(clip => clip.tracks ?? []);
  check(!tracks.length || !flagged.length, "unsupported animated opaque pointer actions");
  for (const track of tracks) {
    check(track && Number.isInteger(track.target) && track.target > 0 &&
      track.target < nodes.length && nodes[track.target],
      "unsupported animated pointer actions");
    const node = nodes[track.target];
    if (track.property === 37 && node.kind === 18) {
      let ownerTarget = -1;
      for (let at = track.target, depth = 0; at; at = nodes[at].parent) {
        check(++depth <= nodes.length && nodes[at], "invalid component hierarchy");
        if (targets.has(at)) {
          ownerTarget = at;
          break;
        }
      }
      if (ownerTarget >= 0) {
        check(pathShapes.has(ownerTarget) &&
          nodes[node.parent]?.kind === 20 &&
          nodes[node.parent].parent === ownerTarget,
          "unsupported animated pointer actions");
      }
      // Unrelated indicator colors and the validated Solo paint are inert for
      // hit geometry and opacity.
      continue;
    }
    if (track.property === 18) {
      for (const target of targets) {
        check(!nodeIsAncestor(nodes, target, track.target) &&
          !nodeIsAncestor(nodes, track.target, target),
          "unsupported animated pointer actions");
      }
      continue;
    }
    check(track.property === 296 && pathSoloIds.has(track.target),
      "unsupported animated pointer actions");
  }
  for (const id of [0, ...targets]) {
    check(!nodes[id]?.slots?.size, "unsupported animated pointer actions");
  }
  check(nodes[0]?.props?.[18] === undefined || nodes[0].props[18] === 1,
    "unsupported pointer opacity");
  const drawById = new Map(draws.map(draw => [draw.id, draw]));
  const boxes = new Map();
  for (const target of targets) {
    const node = nodes[target];
    check(node.props[18] === undefined || node.props[18] === 1,
      "unsupported pointer opacity");
    const draw = drawById.get(target);
    check(draw && draw.masks.length === 0 && draw.paints.length === 1 &&
      !draw.paints[0].width && !draw.paints[0].paths, "unsupported pointer target geometry");
    if (draw.soloPaths !== undefined) {
      check(!flagged.includes(target), "unsupported opaque pointer target");
      boxes.set(target, draw.soloPaths.map(entry => pointerWorldBounds(draw, entry.paths)));
    } else {
      boxes.set(target, [pointerWorldBounds(draw)]);
    }
  }
  if (flagged.length) {
    for (const draw of draws) {
      if (draw.id === 0) continue;
      check(nodes[draw.id]?.kind === 3, "unsupported pointer scene drawable");
      if (!boxes.has(draw.id)) boxes.set(draw.id, [pointerWorldBounds(draw)]);
    }
  }
  const ids = [...targets];
  for (let i = 0; i < ids.length; i++) {
    for (let j = i + 1; j < ids.length; j++) {
      check(!boxes.get(ids[i]).some(a => boxes.get(ids[j]).some(b =>
        pointerBoxesOverlap(a, b))), "overlapping pointer targets");
    }
  }
  for (const id of flagged) {
    check(targets.has(id), "unsupported opaque pointer target");
    for (const [other, otherBoxes] of boxes) {
      if (other === id) continue;
      check(!boxes.get(id).some(a => otherBoxes.some(b =>
        pointerBoxesOverlap(a, b))), "unsupported opaque pointer overlap");
    }
  }
}

function simpleEventGeometry(paths) {
  const fail = "degenerate event listener geometry";
  check(paths.length > 0, fail);
  let segments = 0;
  const points = [];
  for (const path of paths) {
    check(Array.isArray(path.segments) && path.segments.length >= 2,
      fail);
    for (const segment of path.segments) {
      check(Array.isArray(segment) && (segment.length === 2 || segment.length === 6),
        fail);
      for (let i = 0; i < segment.length; i += 2) {
        const x = segment[i], y = segment[i + 1];
        check(Number.isFinite(x) && Number.isFinite(y),
          fail);
        points.push([x, y]);
      }
      segments++;
    }
  }
  const [x0, y0] = points[0];
  const second = points.find(([x, y]) => x !== x0 || y !== y0);
  check(second, fail);
  const ax = second[0] - x0, ay = second[1] - y0;
  check(points.some(([x, y]) => Math.abs(ax * (y - y0) - ay * (x - x0)) > 1e-9),
    fail);
  return segments;
}

// Why: named pointer events hit the union of the target's filled outlines, not
// the stroke or the bounding box. Reject unsupported geometry before emission.
function planClicks(nodes, draws, clickListeners) {
  const clicks = [], shapeIds = new Set();
  if (!clickListeners.length) return { clicks, shapeIds };
  const drawn = new Map(draws.map(d => [d.id, d]));
  function eligible(id) {
    const node = nodes[id];
    check(node?.kind === 3 && !node.hasShapes, "event listener requires simple filled shapes");
    const shape = drawn.get(id);
    check(shape && !shape.masks.length, "unsupported clipped or masked event listener geometry");
    const fills = shape.paints.filter(paint => paint.width === 0);
    check(fills.length === 1 && shape.paints.every(paint => !paint.paths),
      "event listener requires a single simple filled shape");
    const segments = simpleEventGeometry(shape.paths);
    return { id, evenodd: Boolean(fills[0].evenodd), segments };
  }
  function collect(target) {
    const shapes = [];
    function visit(id, depth) {
      check(depth <= 8, "event listener hierarchy limit exceeded");
      for (const child of nodes[id].children) {
        const kind = nodes[child].kind;
        if (kind === 2) visit(child, depth + 1);
        else if (kind === 3) shapes.push(child);
        else throw new CompileError(`unsupported event listener child ${kind}`);
      }
    }
    visit(target, 0);
    check(shapes.length > 0, "event listener requires simple filled shapes");
    return shapes;
  }
  let totalHits = 0;
  function nestedScope(a, b) {
    for (let at = nodes[a].parent; at; at = nodes[at].parent) {
      if (at === b) return true;
    }
    return false;
  }
  for (const { target, events } of clickListeners) {
    const node = Number.isInteger(target) && target >= 0 ? nodes[target] : undefined;
    check(node && (node.kind === 2 || node.kind === 3), "invalid event listener target");
    for (const previous of clicks) {
      check(previous.target === target ||
        (!nestedScope(previous.target, target) && !nestedScope(target, previous.target)),
        "unsupported mixed listener scopes");
    }
    const ids = node.kind === 2 ? collect(target) : [target];
    totalHits += ids.length;
    check(totalHits <= 256, "event listener expansion limit exceeded");
    let segments = 0;
    const shapes = ids.map(id => {
      const shape = eligible(id);
      segments += shape.segments;
      shapeIds.add(id);
      return { id: shape.id, evenodd: shape.evenodd };
    });
    check(segments <= 1024, "hit geometry limit exceeded");
    clicks.push({ target, shapes, events: events.slice() });
  }
  return { clicks, shapeIds };
}

function validateDisconnected(entries) {
  for (const entry of entries ?? []) {
    withBoardPath([entry.board], () => {
      const nodes = components(entry.records,
        entry.parent ? { allowParents: true } : { allowEvents: true });
      const { callbackTargets } = sections(entry, nodes, true);
      validateEvents(nodes, callbackTargets);
    });
  }
}

function readHosts(nodes) {
  const hosts = [];
  for (let i = 1; i < nodes.length; i++) {
    const node = nodes[i];
    if (node.kind !== 92) continue;
    const childIds = node.children.filter(id => nodes[id].kind === 96);
    check(childIds.length === node.children.length, `unsupported nested host child ${i}`);
    check(childIds.length <= 1, "multiple nested animations");
    const target = node.props[197];
    check(Number.isInteger(target) && target >= 0, "invalid nested artboard reference");
    let anim = null;
    if (childIds.length) {
      const p = nodes[childIds[0]].props;
      const animation = p[198];
      const speed = p[199] ?? 1;
      const mix = p[200] ?? 1;
      const playing = p[201] === true || p[201] === 1;
      check(Number.isInteger(animation) && animation >= 0, "invalid nested animation");
      check(typeof speed === "number" && Number.isFinite(speed), "invalid nested speed");
      check(mix === 1, "unsupported nested mix");
      anim = { clip: animation, speed, playing };
    }
    hosts.push({ id: i, target, anim, kid: hosts.length });
  }
  return hosts;
}

function shiftContour(contour, dx, dy) {
  return {
    ...contour,
    segments: contour.segments.map(segment =>
      segment.map((value, index) => index % 2 === 0 ? value - dx : value - dy)),
  };
}

function normalizeChildDraws(draws, dx, dy) {
  if (!dx && !dy) return draws;
  return draws.map(draw => ({
    ...draw,
    transform: { ...draw.transform, x: draw.transform.x - dx, y: draw.transform.y - dy },
    masks: draw.masks.map(mask => ({
      ...mask,
      paths: mask.paths.map(path => shiftContour(path, dx, dy)),
    })),
  }));
}

function collectUsedClips(drafts) {
  const used = new Map();
  for (const draft of drafts.values()) {
    for (const host of draft.hosts) {
      const target = drafts.get(host.target);
      check(target, "invalid nested artboard reference");
      if (!host.anim) continue;
      check(host.anim.clip < target.allClips.length, "invalid nested animation");
      if (!used.has(host.target)) used.set(host.target, new Set());
      used.get(host.target).add(host.anim.clip);
    }
  }
  return used;
}

function boardVertices(nodes) {
  let vertices = 0;
  for (const { kind, props } of nodes) {
    if (kind === 51 || kind === 52) {
      const sides = props[125] ?? 5;
      vertices += sides * 4;
    } else if (kind === 4 || kind === 7 || kind === 8) {
      vertices += 8;
    } else if (kind === 5 || kind === 6 || kind === 34 || kind === 35) {
      vertices += 2;
    }
  }
  return vertices;
}

function measureNesting(root, drafts) {
  const memo = new Map(), active = new Set();
  function measure(index, level) {
    check(level <= 8, "nested artboard depth limit exceeded");
    if (memo.has(index)) {
      const cached = memo.get(index);
      check(level + cached.depth <= 8, "nested artboard depth limit exceeded");
      return cached;
    }
    check(!active.has(index), "nested artboard cycle");
    active.add(index);
    const draft = drafts.get(index);
    let depth = 0, instances = 0;
    let draws = draft.draws.length, slots = draft.initial.length;
    let vertices = draft.vertices ?? 0;
    check(vertices <= 32768, "geometry limit exceeded");
    for (const host of draft.hosts) {
      check(level < 8, "nested artboard depth limit exceeded");
      const target = drafts.get(host.target);
      check(target, "invalid nested artboard reference");
      const child = measure(host.target, level + 1);
      depth = Math.max(depth, 1 + child.depth);
      instances += 1 + child.instances;
      draws += child.draws;
      slots += child.slots;
      vertices += child.vertices;
      check(instances <= 128, "nested artboard instance limit exceeded");
      check(draws <= 4096, "expanded draw budget exceeded");
      check(slots <= 4096, "expanded pose budget exceeded");
      check(vertices <= 32768, "geometry limit exceeded");
      check(depth <= 8, "nested artboard depth limit exceeded");
    }
    active.delete(index);
    const result = { depth, instances, draws, slots, vertices };
    memo.set(index, result);
    return result;
  }
  measure(root, 0);
}

function flagValue(value, fallback) {
  if (value === undefined) return fallback;
  return value === true || value === 1;
}

function makeItems(draws, hosts) {
  const items = [];
  for (const draw of draws) items.push({ kind: "draw", draw });
  for (const host of hosts) items.push({ kind: "host", host });
  const background = items.filter(item => item.kind === "draw" && item.draw.id === 0);
  const rest = items.filter(item => !(item.kind === "draw" && item.draw.id === 0));
  rest.sort((a, b) => {
    if (a.kind === "draw" && b.kind === "draw") return 0;
    const ai = a.kind === "draw" ? a.draw.id : a.host.id;
    const bi = b.kind === "draw" ? b.draw.id : b.host.id;
    return bi - ai;
  });
  return [...background, ...rest];
}

const identityMatrix = [1, 0, 0, 1, 0, 0];

function rigNumber(props, key, fallback, reason) {
  const value = props[key];
  if (value === undefined) return fallback;
  check(typeof value === "number" && Number.isFinite(value) && Math.abs(value) <= 1e6, reason);
  return value;
}

function rigUint32(props, key, fallback) {
  const value = props[key];
  if (value === undefined) return fallback;
  check(Number.isInteger(value) && value >= 0 && value <= 0xffffffff, "invalid cubic weight");
  return value;
}

function rigInverse(m, reason) {
  const det = m[0] * m[3] - m[1] * m[2];
  check(Number.isFinite(det) && det !== 0 && Number.isFinite(1 / det), reason);
  return invert(m);
}

function rigLocal(nodes, id) {
  const node = nodes[id], p = node.props;
  let x = p[13] ?? 0, y = p[14] ?? 0, angle = p[15] ?? 0, sx = p[16] ?? 1, sy = p[17] ?? 1;
  if (node.kind === 41) {
    x = p[90] ?? 0;
    y = p[91] ?? 0;
  } else if (node.kind === 40) {
    const parent = nodes[node.parent];
    x = parent && (parent.kind === 40 || parent.kind === 41) ? parent.props[89] ?? 0 : 0;
    y = 0;
  }
  return matrix(x, y, angle, sx, sy);
}

function rigStaticWorld(nodes, id) {
  let result;
  for (let at = id; at; at = nodes[at].parent) {
    const local = rigLocal(nodes, at);
    result = result ? compose(local, result) : local;
  }
  return result ?? identityMatrix;
}

function rigTransformSlots(nodes, id) {
  for (let at = id; at; at = nodes[at].parent) {
    const node = nodes[at];
    if (node.kind === 40 || node.kind === 41) {
      const keys = node.kind === 41 ? [15, 16, 17, 90, 91] : [15, 16, 17];
      if (keys.some(k => node.slots.has(k))) return true;
    } else if ([13, 14, 15, 16, 17].some(k => node.slots.has(k))) {
      return true;
    }
  }
  return false;
}

function rigMatrix(props, xx, xy, yx, yy, tx, ty, reason) {
  return [
    rigNumber(props, xx, 1, reason),
    rigNumber(props, xy, 0, reason),
    rigNumber(props, yx, 0, reason),
    rigNumber(props, yy, 1, reason),
    rigNumber(props, tx, 0, reason),
    rigNumber(props, ty, 0, reason),
  ];
}

// Why: structure and bounds are validated once over the whole file in
// rive/aot/rig.mbt. This stage extracts reachable skins, folds static bone worlds
// and bind inverses, and keeps only keyed bone matrices and affected vertices.
function planRig(nodes, draws, listeners, eventShapes = new Set()) {
  let hasRig = false;
  for (let i = 1; i < nodes.length; i++) {
    if ([40, 41, 43, 44, 46].includes(nodes[i].kind)) hasRig = true;
  }
  if (!hasRig) return null;
  const skinByPath = new Map();
  for (let i = 1; i < nodes.length; i++) {
    if (nodes[i].kind === 43) skinByPath.set(nodes[i].parent, i);
  }
  const shapeSkinned = new Map();
  for (const pathId of skinByPath.keys()) {
    const shapeId = nodes[pathId]?.parent;
    check(nodes[shapeId]?.kind === 3, "skinned path requires a shape");
    if (!shapeSkinned.has(shapeId)) shapeSkinned.set(shapeId, []);
  }
  for (let i = 1; i < nodes.length; i++) {
    if (nodes[i].kind !== 16 || !skinByPath.has(i)) continue;
    const shapeId = nodes[i].parent;
    if (shapeSkinned.has(shapeId)) shapeSkinned.get(shapeId).push(i);
  }
  const rig = { dynamicBones: [], draws: new Map() };
  const boneIndex = new Map();
  function dynamicBone(id) {
    if (!boneIndex.has(id)) {
      boneIndex.set(id, rig.dynamicBones.length);
      rig.dynamicBones.push(id);
    }
    return boneIndex.get(id);
  }
  function buildPath(shapeId, pathId) {
    const path = nodes[pathId];
    const skinId = skinByPath.get(pathId);
    const skin = nodes[skinId];
    const skinWorld = rigMatrix(skin.props, 104, 106, 105, 107, 108, 109, "invalid skin transform");
    const tendons = nodes[skinId].children.filter(id => nodes[id].kind === 44);
    const dynamicSlots = [];
    const slots = [{ m: skinWorld }];
    for (const tendonId of tendons) {
      const tendon = nodes[tendonId];
      const boneId = tendon.props[95];
      const bind = rigMatrix(tendon.props, 96, 98, 97, 99, 100, 101, "invalid tendon bind");
      const invBind = rigInverse(bind, "singular tendon bind");
      if (rigTransformSlots(nodes, boneId)) {
        const index = dynamicBone(boneId);
        const slot = dynamicSlots.length;
        dynamicSlots.push([index, compose(invBind, skinWorld)]);
        slots.push({ d: slot });
      } else {
        const world = rigStaticWorld(nodes, boneId);
        slots.push({ m: compose(compose(world, invBind), skinWorld) });
      }
    }
    const closed = flagValue(path.props[32], false) ? 1 : 0;
    const flatPoints = [];
    for (const vertexId of nodes[pathId].children) {
      const vertex = nodes[vertexId];
      if (vertex.kind !== 5 && vertex.kind !== 6) continue;
      const p = vertex.props;
      const vx = rigNumber(p, 24, 0, "invalid vertex");
      const vy = rigNumber(p, 25, 0, "invalid vertex");
      const inAngle = rigNumber(p, 84, 0, "invalid vertex");
      const inDist = rigNumber(p, 85, 0, "invalid vertex");
      const outAngle = rigNumber(p, 86, 0, "invalid vertex");
      const outDist = rigNumber(p, 87, 0, "invalid vertex");
      const raw = [
        [vx, vy],
        [vx + Math.cos(inAngle) * inDist, vy + Math.sin(inAngle) * inDist],
        [vx + Math.cos(outAngle) * outDist, vy + Math.sin(outAngle) * outDist],
      ];
      const weightId = vertex.children.find(id => nodes[id].kind === (vertex.kind === 5 ? 45 : 46));
      const wp = nodes[weightId].props;
      const weights = vertex.kind === 5 ? [102] : [102, 110, 112];
      for (const [pointIndex, valuesKey] of weights.entries()) {
        const values = rigUint32(wp, valuesKey, 255);
        const indices = rigUint32(wp, valuesKey + 1, 1);
        const base = [0, 0, 0, 0, 0, 0];
        const lanes = [];
        for (let lane = 0; lane < 4; lane++) {
          const shift = lane * 8;
          const w = (values >>> shift) & 255;
          if (!w) continue;
          const idx = (indices >>> shift) & 255;
          const slot = slots[idx];
          const scale = w / 255;
          if (slot.m) {
            for (let k = 0; k < 6; k++) base[k] += slot.m[k] * scale;
          } else {
            lanes.push(slot.d, w);
          }
        }
        const rp = raw[pointIndex];
        if (!lanes.length) {
          flatPoints.push([
            base[0] * rp[0] + base[2] * rp[1] + base[4],
            base[1] * rp[0] + base[3] * rp[1] + base[5],
          ]);
        } else {
          flatPoints.push([rp[0], rp[1], ...base, ...lanes]);
        }
      }
      // Why: both handles of a straight vertex follow its deformed anchor.
      if (vertex.kind === 5) flatPoints.push(null, null);
    }
    const usesDynamic = flatPoints.some(p => p && p.length !== 2);
    const shapeDynamic = rigTransformSlots(nodes, shapeId);
    if (!usesDynamic && !shapeDynamic) {
      const inv = invert(rigStaticWorld(nodes, shapeId));
      return { contour: skinned([closed, [], flatPoints], [], inv) };
    }
    let invShape;
    if (shapeDynamic) invShape = "dynamic";
    else {
      const inv = invert(rigStaticWorld(nodes, shapeId));
      invShape = inv.every((v, i) => v === identityMatrix[i]) ? null : inv;
    }
    return {
      spec: [closed, usesDynamic ? dynamicSlots : [], flatPoints],
      invShape,
    };
  }
  const drawn = new Map(draws.map(d => [d.id, d]));
  for (const [shapeId, pathIds] of shapeSkinned) {
    const paths = pathIds.map(pathId => buildPath(shapeId, pathId));
    const draw = drawn.get(shapeId);
    if (draw) {
      check(draw.paths.length === paths.length, "skinned draw geometry mismatch");
      check(!draw.masks.length, "skinned mask is unsupported");
      check(!draw.paints.some(p => p.paths), "unsupported skinned paint paths");
      check(!listeners.some(l => l.target === shapeId) && !eventShapes.has(shapeId),
        "skinned listener is unsupported");
    }
    rig.draws.set(shapeId, { paths });
  }
  return rig;
}

function withBoardPath(path, run) {
  try {
    return run();
  } catch (error) {
    if (error instanceof CompileError && Array.isArray(path) && path.length > 0) {
      const label = `artboard ${path.join(" -> ")}`;
      if (!error.message.startsWith(label + ": ")) {
        throw new CompileError(`${label}: ${error.message}`);
      }
    }
    throw error;
  }
}

function buildNested(scene, options, root) {
  const { board } = options;
  const drafts = new Map();
  const rootHosts = readHosts(root.nodes);
  const rootProps = root.nodes[0].props;
  const rootBoard = {
    key: board, width: scene.width, height: scene.height,
    nodes: root.nodes, draws: root.draws, clips: root.clips,
    initial: root.initial, listeners: root.listeners, clicks: root.clicks ?? [], hosts: rootHosts,
    rig: root.rig,
    vertices: boardVertices(root.nodes),
    offset: [
      (rootProps[11] ?? 0) * scene.width,
      (rootProps[12] ?? 0) * scene.height,
    ],
    clipRect: false, originShift: [0, 0], clipMap: new Map(),
  };
  rootBoard.clipMap = new Map(root.clips.map(c => [c.id, c]));
  drafts.set(board, rootBoard);
  const childBoards = [];
  const definitions = [...scene.definitions].sort((a, b) => a.index - b.index);
  for (const definition of definitions) {
    const path = definition.path;
    check(!drafts.has(definition.index), "duplicate nested artboard");
    const nodes = withBoardPath(path, () => components(definition.records));
    withBoardPath(path, () =>
      check(!definition.records.some(record => record.kind === 169), "unsupported nested event"));
    const pseudo = {
      records: definition.records, clips: definition.clips, machines: [], tabs: false,
    };
    withBoardPath(path, () => sections(pseudo, nodes));
    const hosts = withBoardPath(path, () => readHosts(nodes));
    const props = nodes[0].props;
    const ox = Number(props[11] ?? 0) || 0;
    const oy = Number(props[12] ?? 0) || 0;
    const dx = ox * definition.width, dy = oy * definition.height;
    const draws = normalizeChildDraws(definition.draws, dx, dy);
    const entry = {
      key: definition.index, path, width: definition.width, height: definition.height,
      nodes, draws, clips: [], initial: [], listeners: [], clicks: [], hosts,
      vertices: boardVertices(nodes),
      offset: [0, 0], clipRect: flagValue(props[196], true),
      originShift: [dx, dy], allClips: definition.clips, clipMap: new Map(),
    };
    drafts.set(definition.index, entry);
    childBoards.push(entry);
  }
  const usedClips = collectUsedClips(drafts);
  let nextClipId = scene.clips.length;
  for (const entry of childBoards) {
    const used = usedClips.get(entry.key) ?? new Set();
    entry.clips = entry.allClips.flatMap((c, index) => {
      if (!used.has(index)) return [];
      const copy = {
        ...c, id: nextClipId++, original: index,
        tracks: c.tracks.map(track => ({ ...track })),
      };
      entry.clipMap.set(index, copy);
      return [copy];
    });
    withBoardPath(entry.path, () => {
      entry.initial = allocate(entry.nodes, entry.clips);
      check(entry.initial.length <= 2048, "animated property limit exceeded");
      validateDraws(entry.nodes, entry.draws, [], entry.clips);
      entry.rig = planRig(entry.nodes, entry.draws, []);
    });
    delete entry.allClips;
  }
  const boards = [rootBoard, ...childBoards];
  boards.forEach((entry, code) => { entry.code = code; });
  const byKey = new Map(boards.map(entry => [entry.key, entry]));
  for (const entry of boards) {
    for (const host of entry.hosts) {
      const target = byKey.get(host.target);
      check(target, "invalid nested artboard reference");
      host.targetCode = target.code;
      if (host.anim) {
        const planned = target.clipMap.get(host.anim.clip);
        check(planned, "invalid nested animation");
        host.anim.clipId = planned.id;
      }
    }
    entry.items = makeItems(entry.draws, entry.hosts);
  }
  measureNesting(board, drafts);
  return { info: root.info, ...root, nested: { boards, rootCode: 0 } };
}

function validatePathSoloMachines(machines, records, selectorClip, sceneClips) {
  check(machines.length <= 1, "unsupported Solo machines");
  if (!machines.length) return;
  const machine = machines[0];
  check(machine.layers.length >= 1 && machine.layers.length <= 2, "unsupported Solo layers");
  const inputs = machine.inputs ?? [];
  check(inputs.every(input => input.kind === "boolean"), "unsupported Solo machine");
  let selectorLayers = 0, controlLayers = 0;
  for (const layer of machine.layers) {
    const { states, entry, any } = layer;
    check(Number.isInteger(entry) && entry >= 0 && entry < states.length,
      "unsupported Solo machine");
    let entries = 0, anys = 0, exits = 0;
    const animations = [];
    for (const state of states) {
      check([61, 62, 63, 64].includes(state.kind) && state.speed === 1 &&
        state.enters.length === 0 && state.sources.length === 0 &&
        state.driver === undefined && state.resetFlags === 0, "unsupported Solo machine");
      if (state.kind === 61) {
        check(Number.isInteger(state.clip) && state.clip >= 0 &&
          state.clip < sceneClips.length, "invalid Solo timeline");
        animations.push(state);
      } else {
        check(state.clip === undefined, "unsupported Solo machine");
        if (state.kind === 63) entries += 1;
        else if (state.kind === 62) anys += 1;
        else exits += 1;
      }
    }
    check(entries === 1 && anys <= 1 && exits <= 1, "unsupported Solo machine");
    const entryState = states[entry];
    check(entryState?.kind === 63, "unsupported Solo machine");
    if (animations.length === 1 && animations[0].clip === selectorClip) {
      selectorLayers += 1;
      for (const state of states) {
        if (state !== entryState) check(state.edges.length === 0, "unsupported Solo transition");
      }
      check(entryState.edges.length === 1, "unsupported Solo transition");
      const edge = entryState.edges[0];
      check(edge.to >= 0 && edge.to < states.length && states[edge.to] === animations[0] &&
        edge.ms === 0 && edge.conditions.length === 0 && edge.flags === 0 &&
        edge.exit === undefined && edge.interpolatorId === undefined,
        "unsupported Solo transition");
    } else if (animations.length === 2 && animations.every(state => state.clip !== selectorClip)) {
      controlLayers += 1;
      check(entryState.edges.length === 0, "unsupported Solo transition");
      check(any >= 0 && any < states.length && states[any].kind === 62,
        "unsupported Solo transition");
      const anyState = states[any];
      for (const state of states) {
        if (state !== anyState) check(state.edges.length === 0, "unsupported Solo transition");
      }
      check(anyState.edges.length === 2, "unsupported Solo transition");
      const targets = new Set();
      for (const edge of anyState.edges) {
        check(edge.to >= 0 && edge.to < states.length &&
          animations.includes(states[edge.to]) && !targets.has(edge.to),
          "unsupported Solo transition");
        targets.add(edge.to);
        check(Number.isFinite(edge.ms) && edge.ms >= 0 && edge.ms <= 1_000_000 &&
          edge.flags === 0 && edge.exit === undefined && edge.interpolatorId === undefined &&
          edge.conditions.length === 1, "unsupported Solo transition");
        const condition = edge.conditions[0];
        check(condition.kind === 71 && Number.isInteger(condition.input) &&
          condition.input >= 0 && condition.input < inputs.length &&
          inputs[condition.input].kind === "boolean" &&
          (condition.op === 0 || condition.op === 1), "unsupported Solo transition");
      }
      check(targets.size === 2, "unsupported Solo transition");
      const [a, b] = anyState.edges.map(edge => edge.conditions[0]);
      check(a.input === b.input && a.op !== b.op, "unsupported Solo condition");
      check(animations[0].clip !== animations[1].clip &&
        animations.every(state => state.clip >= 0 && state.clip < sceneClips.length),
        "invalid Solo timeline");
    } else {
      throw new CompileError("unsupported Solo transition");
    }
  }
  check(selectorLayers === 1 && controlLayers === machine.layers.length - 1 &&
    controlLayers <= 1, "unsupported Solo layers");
  if (controlLayers === 1) {
    check(inputs.length > 0, "unsupported Solo machine");
  }
  for (const { kind, props } of records) {
    if (kind === 65) {
      check(props[160] === undefined, "unsupported Solo transition");
    }
  }
}

function validateSoloMachines(machines, records) {
  check(machines.length <= 1, "unsupported Solo machines");
  if (!machines.length) return;
  const machine = machines[0];
  check(machine.layers.length === 1, "unsupported Solo layers");
  const layer = machine.layers[0];
  const states = layer.states;
  const entry = states[layer.entry];
  check(Number.isInteger(layer.entry) && layer.entry >= 0 && entry?.kind === 63,
    "unsupported Solo machine");
  let animation = 0, entries = 0, any = 0, exits = 0;
  for (const state of states) {
    check([61, 62, 63, 64].includes(state.kind) && state.speed === 1 &&
      state.enters.length === 0 && state.sources.length === 0 &&
      state.driver === undefined, "unsupported Solo machine");
    if (state.kind === 61) animation++;
    else if (state.kind === 63) entries++;
    else if (state.kind === 62) any++;
    else exits++;
  }
  check(animation === 1 && entries === 1 && any <= 1 && exits <= 1,
    "unsupported Solo machine");
  for (const [index, state] of states.entries()) {
    if (index === layer.entry) {
      check(state.edges.length === 1, "unsupported Solo transition");
      const edge = state.edges[0];
      const target = states[edge.to];
      check(edge.ms === 0 && edge.conditions.length === 0 &&
        edge.exit === undefined && target?.kind === 61 && target.clip === 0,
        "unsupported Solo transition");
    } else {
      check(state.edges.length === 0, "unsupported Solo transition");
    }
  }
  check((machine.inputs?.length ?? 0) === 0 &&
    (machine.listeners?.length ?? 0) === 0 &&
    (machine.clickListeners?.length ?? 0) === 0, "unsupported Solo machine");
  for (const { kind, props } of records) {
    if (kind === 65) {
      check(props[152] === undefined && props[160] === undefined,
        "unsupported Solo transition");
    }
  }
}

function soloDraws(nodes, sceneDraws, machines, records, sceneClips = []) {
  const pathSolos = shapePathSoloIds(nodes);
  if (pathSolos.length) {
    check(pathSolos.length === 1, "unsupported Solo animation");
    const soloId = pathSolos[0];
    const info = pathSoloInfo(nodes, soloId);
    check(info, "unsupported Solo option geometry");
    let selectorClip = -1;
    for (const [clipIndex, clip] of sceneClips.entries()) {
      for (const track of clip.tracks ?? []) {
        if (track.property === 296) {
          check(track.target === soloId && selectorClip < 0, "unsupported Solo animation");
          selectorClip = clipIndex;
        } else {
          check(track.property === 37 && nodes[track.target]?.kind === 18,
            "unsupported Solo animation");
        }
      }
    }
    check(selectorClip >= 0, "unsupported Solo animation");
    validatePathSoloMachines(machines, records, selectorClip, sceneClips);
    const slot = nodes[soloId].slots.get(296);
    let shaped = 0;
    for (const d of sceneDraws) {
      if (d.soloPaths === undefined) continue;
      check(d.id === info.shapeId, "unsupported Solo option geometry");
      if (slot !== undefined) {
        check(d.soloSlot === undefined, "unsupported Solo option draw");
        d.soloSlot = slot;
      }
      shaped += 1;
    }
    check(shaped === 1, "unsupported Solo option geometry");
    return { draws: sceneDraws };
  }
  let solo = -1, animated = -1;
  for (let i = 0; i < nodes.length; i++) {
    if (nodes[i].kind !== 147) continue;
    if (solo < 0) solo = i;
    if (nodes[i].slots.has(296)) animated = i;
  }
  if (solo < 0) return null;
  validateSoloMachines(machines, records);
  if (animated >= 0) {
    const node = nodes[animated];
    const options = node.children.filter(id => nodes[id].kind === 3);
    check(options.length >= 2 && options.length <= 64, "unsupported Solo options");
    for (const d of sceneDraws) {
      if (options.includes(d.id)) {
        check(nodes[d.id].parent === animated && d.option === undefined &&
          d.soloSlot === undefined, "unsupported Solo option draw");
        d.soloSlot = node.slots.get(296);
        d.soloValue = d.id;
      } else if (nodes[d.id]?.parent === animated) {
        check(false, "unsupported Solo option draw");
      }
    }
    return { draws: sceneDraws };
  }
  const collapsed = new Set();
  const queue = [0];
  for (let head = 0; head < queue.length; head++) {
    const id = queue[head];
    const node = nodes[id];
    if (!node) continue;
    if (collapsed.has(id)) {
      for (const child of node.children) collapsed.add(child);
    } else if (node.kind === 147) {
      const active = node.props[296];
      for (const child of node.children) if (child !== active) collapsed.add(child);
    }
    for (const child of node.children) queue.push(child);
  }
  return { draws: sceneDraws.filter(d => !collapsed.has(d.id)), collapsed };
}

function scalarEaseState(value) {
  return {
    from: value, to: value, current: value, elapsed: 0, previous: null, count: 0,
  };
}

function scalarPlan(scene, nodes, check) {
  const source = scene.scalar;
  check(source && typeof source === "object" && !Array.isArray(source),
    "invalid scalar model");
  check(source.timed === undefined || typeof source.timed === "boolean",
    "invalid scalar model");
  const timed = source.timed === true;
  const color = source.color;
  check(color && typeof color === "object" &&
    typeof color.path === "string" && color.path.length > 0 &&
    color.path.length <= 4096 && !color.path.includes("/") &&
    Number.isInteger(color.initial) && color.initial >= 0 &&
    color.initial <= 0xffffffff, "invalid scalar color property");
  let number = null;
  if (source.number !== undefined && source.number !== null) {
    check(typeof source.number === "object", "invalid scalar number property");
    number = source.number;
    check(typeof number.path === "string" && number.path.length > 0 &&
      number.path.length <= 4096 && !number.path.includes("/") &&
      number.path !== color.path && typeof number.initial === "number" &&
      Number.isFinite(number.initial) && Number.isFinite(Math.fround(number.initial)),
      "invalid scalar number property");
    if (timed) {
      check(number.options === undefined, "invalid scalar number property");
    } else {
      check(Number.isInteger(number.initial) && number.initial >= 0 &&
        number.initial <= 2147483647, "invalid scalar number property");
    }
  } else {
    check(!timed, "invalid scalar number property");
  }
  check(Array.isArray(source.bindings) && source.bindings.length > 0 &&
    source.bindings.length <= 1024, "invalid scalar bindings");
  const targets = [], colorTargets = new Set();
  let solo = -1, numberTarget = -1;
  for (const binding of source.bindings) {
    check(binding && typeof binding === "object" &&
      Number.isInteger(binding.target) && binding.target > 0 &&
      binding.target < nodes.length, "invalid scalar binding target");
    if (binding.property === "color") {
      check(nodes[binding.target].kind === 18, "invalid scalar color binding target");
      check(!colorTargets.has(binding.target), "duplicate scalar color binding");
      colorTargets.add(binding.target);
      targets.push(binding.target);
    } else if (binding.property === "number") {
      if (timed) {
        check(number && numberTarget < 0 && nodes[binding.target].kind === 3,
          "invalid scalar number binding target");
        numberTarget = binding.target;
      } else {
        check(number && nodes[binding.target].kind === 147 && solo < 0,
          "invalid scalar number binding target");
        solo = binding.target;
      }
    } else {
      throw new CompileError("invalid scalar binding property");
    }
  }
  if (timed) {
    check(targets.length === 1 && numberTarget > 0,
      "timed scalar control requires color and number bindings");
    return {
      color: { path: color.path, initial: color.initial, targets },
      number: { path: number.path, initial: number.initial, target: numberTarget },
      timed: true,
    };
  }
  check(targets.length > 0, "scalar color requires a binding");
  let options = 0, optionIds = null;
  if (number) {
    check(solo > 0, "scalar number requires a Solo binding");
    const node = nodes[solo];
    check(node.children.every(id => nodes[id].kind === 3),
      "unsupported scalar Solo child");
    optionIds = node.children.slice();
    options = optionIds.length;
    check(options >= 2 && options <= 64, "invalid scalar Solo option count");
    check(optionIds.includes(node.props[296]), "invalid scalar Solo active option");
    check(source.number.options === undefined || source.number.options === options,
      "invalid scalar Solo option count");
    number = {
      path: number.path, initial: number.initial, options, solo, optionIds,
    };
  } else {
    check(solo < 0, "unexpected scalar number binding");
  }
  return { color: { path: color.path, initial: color.initial, targets }, number };
}

function scalarDraws(nodes, sceneDraws, scalar, check) {
  if (!scalar.number || scalar.timed) return sceneDraws;
  const solo = scalar.number.solo;
  const slot = nodes[solo].slots.get(296);
  check(slot !== undefined, "missing scalar Solo selection slot");
  const options = new Set(scalar.number.optionIds);
  for (const d of sceneDraws) {
    let at = d.id, option = null;
    while (at && at !== solo) {
      if (nodes[at]?.parent === solo) {
        option = at;
        break;
      }
      at = nodes[at]?.parent;
    }
    if (option !== null) {
      check(options.has(option), "unsupported scalar Solo option draw");
      check(d.option === undefined && d.soloSlot === undefined,
        "unsupported scalar Solo option draw");
      d.soloSlot = slot;
      d.soloValue = option;
    }
  }
  return sceneDraws;
}

function pointClosed(node) {
  return flagValue(node.props[32], false);
}

function pointNumber(node, key, fallback, reason) {
  return rigNumber(node.props, key, fallback, reason);
}

function pointChannel(node, key) {
  if (node.slots.has(key)) return [node.slots.get(key)];
  return pointNumber(node, key, 0, "invalid animated point vertex");
}

function pointVertexSpec(node) {
  const channels = pointProperties.get(node.kind).map(key => pointChannel(node, key));
  if (node.kind === 5) {
    channels.push(pointNumber(node, 26, 0, "invalid animated point vertex"));
  }
  return [node.kind, ...channels];
}

function pointTransform(node) {
  return matrix(
    pointNumber(node, 13, 0, "invalid animated point transform"),
    pointNumber(node, 14, 0, "invalid animated point transform"),
    pointNumber(node, 15, 0, "invalid animated point transform"),
    pointNumber(node, 16, 1, "invalid animated point transform"),
    pointNumber(node, 17, 1, "invalid animated point transform"),
  );
}

function pointPathContext(nodes, pathId, animatedTargets) {
  const path = nodes[pathId];
  check(path?.kind === 16, "invalid animated point path target");
  const vertexIds = [];
  for (const child of path.children) {
    const node = nodes[child];
    check(node && pointProperties.has(node.kind),
      "unsupported animated point path child");
    vertexIds.push(child);
  }
  check(vertexIds.length >= 2, "animated point path requires at least two vertices");
  const groups = [];
  let at = path.parent;
  while (at && nodes[at]?.kind === 2) {
    groups.push(at);
    at = nodes[at].parent;
  }
  check(at && nodes[at]?.kind === 3, "unsupported animated point path hierarchy");
  for (const id of groups) {
    check(!animatedTargets.has(id), `animated local path group ${id} is unsupported`);
  }
  check(!animatedTargets.has(pathId), "unsupported animated point path");
  let transform = pointTransform(path);
  for (const id of groups) {
    transform = compose(pointTransform(nodes[id]), transform);
  }
  check(transform.every(Number.isFinite), "invalid animated point transform");
  return { shapeId: at, vertexIds, transform };
}

function pointOutlinePaths(nodes, shapeId) {
  const paths = [];
  function visit(id, depth) {
    check(depth <= 96, "invalid animated point path hierarchy");
    for (const child of nodes[id].children) {
      const kind = nodes[child].kind;
      if (kind === 16) {
        let vertices = 0;
        for (const vertex of nodes[child].children) {
          if (pointProperties.has(nodes[vertex].kind)) vertices++;
        }
        if (vertices > 1) paths.push(child);
      } else if (kind === 4 || kind === 7 || kind === 8 || kind === 51 || kind === 52) {
        paths.push(child);
      } else if (kind === 2) {
        visit(child, depth + 1);
      } else if (kind === 40 || kind === 41 || kind === 147 || kind === 508) {
        check(false, "unsupported animated point path hierarchy");
      }
    }
  }
  visit(shapeId, 0);
  return paths;
}

function planPointPaths(scene, nodes, draws, listeners, shapeIds) {
  const animatedPaths = new Set();
  const animatedTargets = new Set();
  for (const clip of scene.clips) {
    for (const track of clip.tracks) {
      if (!Number.isInteger(track.target) || track.target < 0) continue;
      animatedTargets.add(track.target);
      const target = nodes[track.target];
      if (!target || !pointProperties.has(target.kind)) continue;
      check(Number.isInteger(target.parent) && target.parent > 0 &&
        nodes[target.parent]?.kind === 16, "invalid animated point path target");
      animatedPaths.add(target.parent);
    }
  }
  if (animatedPaths.size === 0) return false;
  check(!scene.tabs && !scene.string && !scene.taps && !scene.boolean && !scene.scalar,
    "animated point paths do not support controls");
  check(!scene.definitions || scene.definitions.length === 0,
    "animated point paths do not support nested artboards");
  for (const node of nodes) {
    check(![40, 41, 43, 44, 45, 46].includes(node.kind),
      "animated point paths do not support rigging");
    check(![147, 409, 82, 83, 87, 88, 89, 165,
      654, 658, 668, 669, 670].includes(node.kind),
      "unsupported animated point path scene");
  }
  for (const { kind } of scene.records) {
    check(![114, 115, 117, 118, 128, 168, 169, 654, 658, 668, 669, 670].includes(kind),
      "animated point paths do not support interactive controls");
  }
  const shapes = new Map();
  for (const pathId of animatedPaths) {
    const context = pointPathContext(nodes, pathId, animatedTargets);
    if (!shapes.has(context.shapeId)) shapes.set(context.shapeId, []);
    shapes.get(context.shapeId).push({ pathId, ...context });
  }
  let dynamic = false;
  for (const [shapeId, paths] of shapes) {
    const shape = nodes[shapeId];
    check(shape?.kind === 3, "unsupported animated point path shape");
    check(!shapeIds.has(shapeId), "animated point path cannot be an interaction target");
    for (const { target } of listeners) {
      check(!(nodeIsAncestor(nodes, target, shapeId) ||
        nodeIsAncestor(nodes, shapeId, target)),
        "animated point path cannot be an interaction target");
    }
    const draw = draws.find(candidate => candidate.id === shapeId);
    check(draw, "animated point path shape has no draw");
    check(!draw.paints.some(paint => paint.paths),
      "animated point paths do not support trim or winding overrides");
    for (const child of shape.children) {
      const paint = nodes[child];
      if (!paint || (paint.kind !== 20 && paint.kind !== 24)) continue;
      check(!paint.children.some(id => nodes[id].kind === 47),
        "animated point paths do not support trim or winding overrides");
      check(paint.props[40] !== 2 && paint.props[50] !== false,
        "animated point paths do not support trim or winding overrides");
    }
    const outline = pointOutlinePaths(nodes, shapeId);
    check(outline.length === draw.paths.length,
      "unsupported animated point path hierarchy");
    const contourIndex = new Map();
    for (const [index, pathId] of outline.entries()) {
      contourIndex.set(pathId, index);
      if (nodes[pathId].kind === 16) {
        check(draw.paths[index].closed === pointClosed(nodes[pathId]),
          "unsupported animated point path hierarchy");
      }
    }
    const dynamicPaths = [];
    for (const entry of paths) {
      const index = contourIndex.get(entry.pathId);
      check(index !== undefined, "animated point path contour is missing");
      if (!entry.vertexIds.some(id => nodes[id].slots.size > 0)) continue;
      dynamicPaths.push({
        index,
        spec: [
          pointClosed(nodes[entry.pathId]),
          entry.transform,
          entry.vertexIds.map(id => pointVertexSpec(nodes[id])),
        ],
      });
    }
    if (dynamicPaths.length) {
      draw.dynamicPaths = dynamicPaths;
      dynamic = true;
    }
  }
  return dynamic;
}

function simpleCallbackClip(active) {
  check(active?.layers.length === 1, "unsupported timeline callback machine");
  const layer = active.layers[0], states = layer.states;
  check(Number.isInteger(layer.entry) && layer.entry >= 0 && layer.entry < states.length,
    "unsupported timeline callback machine");
  const entry = states[layer.entry];
  check(entry?.kind === 63 && entry.edges.length === 1,
    "unsupported timeline callback transitions");
  const edge = entry.edges[0], target = states[edge.to];
  check(Number.isInteger(edge.to) && edge.to >= 0 && edge.to < states.length &&
    !edge.ms && !edge.conditions.length && edge.exit === undefined &&
    target?.kind === 61 && !target.edges.length && !target.enters.length &&
    !target.sources.length &&
    states.every((state, index) => index === layer.entry || !state.edges.length),
    "unsupported timeline callback transitions");
  check(Number.isFinite(target.speed) && target.speed > 0,
    "unsupported timeline callback speed");
  check(Number.isInteger(target.clip) && target.clip >= 0, "invalid callback timeline");
  return target.clip;
}

export function plan(scene, { board, machine, clip, still }) {
  const nodes = components(scene.records, {
    allowEvents: true,
    allowLayoutShapes: !scene.tabs,
    allowSoloShapes: !scene.tabs && !scene.string,
  });
  const layouts = validateLayoutBoxes(scene, nodes);
  check(!scene.tabs || !nodes.some(node => node.kind === 128), "unsupported events in enum tabs");
  check(!scene.boolean || (!scene.tabs && !scene.string && !scene.taps),
    "unsupported mixed boolean controls");
  check(!scene.scalar || (!scene.tabs && !scene.string && !scene.boolean && !scene.taps),
    "unsupported mixed scalar controls");
  const scalar = scene.scalar ? scalarPlan(scene, nodes, check) : null;
  const { machines, callbacks: rawCallbacks, callbackTargets } = sections(scene, nodes);
  if (scene.boolean) {
    check(!scene.definitions || scene.definitions.length === 0,
      "unsupported boolean property nested artboards");
    check(!scene.validation?.length, "unsupported boolean property scene validation");
    check(machines.every(machine => !machine.listeners.length &&
      !machine.clickListeners.length && !machine.buttonListeners.length),
      "unsupported boolean machine actions");
  }
  if (scalar) {
    check(!scene.definitions || scene.definitions.length === 0,
      "unsupported scalar property nested artboards");
    check(!scene.validation?.length, "unsupported scalar property scene validation");
    check(machines.every(machine => !machine.listeners.length &&
      !machine.clickListeners.length && !machine.buttonListeners.length),
      "unsupported scalar machine actions");
    validateSoloMachines(machines, scene.records);
    check(scene.clips.length > 0, "invalid scalar machine timeline");
  }
  validateEvents(nodes, callbackTargets);
  const callbacks = new Map();
  for (const [clipIndex, tracks] of rawCallbacks) {
    callbacks.set(clipIndex, tracks.map(track => ({
      name: nodes[track.target].props[4] ?? "",
      frames: track.frames,
    })));
  }
  const geometry = scene.string ? stringGeometry(scene, check) : null;
  const firing = machines.map(candidate => candidate.layers.some(layer =>
    layer.states.some(state => state.enters.length > 0)) || candidate.clickListeners.length > 0 ||
    candidate.buttonListeners.some(listener =>
      listener.actions.some(action => action.kind === 168)));
  if (!still && machine === undefined && clip === undefined) {
    if (machines.length) machine = scene.defaultMachine < 0 ? 0 : scene.defaultMachine;
    else if (scene.clips.length) clip = 0;
  }
  check(!scene.tabs || machine === 0, "enum tabs require their state machine");
  check(!scene.taps || machine === 0, "input taps require their state machine");
  check(!scene.string || machine === 0, "string controls require their state machine");
  check(!scene.scalar || machine === 0, "scalar controls require their state machine");
  const active = machines[machine];
  check(machine === undefined || active, "unknown state machine");
  const reversible = Boolean(active?.layers.some(layer => layer.reversible));
  if (reversible) {
    check(!scene.tabs && !scene.string && !scene.taps && !scene.scalar &&
      (!scene.definitions || scene.definitions.length === 0) &&
      !nodes.some(node => node.kind === 92), "unsupported reversible transition scope");
  }
  firing.forEach((fires, index) =>
    check(index === machine || !fires, "unsupported event outside selected machine"));
  check(clip === undefined || scene.clips[clip], "unknown timeline");
  validateDisconnected(scene.validation);
  const selected = new Set();
  if (clip !== undefined) selected.add(clip);
  for (const { states } of active?.layers ?? []) {
    for (const state of states) {
      if (state.clip !== undefined) selected.add(state.clip);
      for (const source of state.sources) selected.add(source.clip);
    }
  }
  const selectedCallbacks = new Map();
  const selectedCallbackIds = [...selected].filter(id => callbacks.has(id));
  if (selectedCallbackIds.length) {
    check(!scene.tabs && !scene.string && !scene.taps && !scene.scalar,
      "timeline callbacks do not support controls");
    check(!scene.definitions || scene.definitions.length === 0,
      "timeline callbacks do not support nested artboards");
    if (machine === undefined) {
      check(!still && clip !== undefined && selected.size === 1 &&
        selectedCallbackIds.length === 1 && selectedCallbackIds[0] === clip,
        "unsupported timeline callback scope");
      selectedCallbacks.set(clip, callbacks.get(clip));
    } else {
      const targetClip = simpleCallbackClip(active);
      check(selectedCallbackIds.length === 1 &&
        selectedCallbackIds[0] === targetClip && callbacks.has(targetClip),
        "unsupported timeline callback scope");
      selectedCallbacks.set(targetClip, callbacks.get(targetClip));
    }
  }
  check(!reversible || selectedCallbacks.size === 0,
    "reversible transitions do not support timeline callbacks");
  const clips = scene.clips.flatMap((c, id) => selected.has(id) ? [{ ...c, id }] : []);
  const initial = allocate(nodes, clips, scalar);
  check(initial.length <= 2048, "animated property limit exceeded");
  const solo = !scene.tabs && !scene.string && !scene.boolean && !scene.scalar
    ? soloDraws(nodes, scene.draws, machines, scene.records, scene.clips)
    : null;
  const draws = scalar
    ? scalarDraws(nodes, scene.draws, scalar, check)
    : solo ? solo.draws : scene.draws;
  const modernListeners = active?.buttonListeners ?? [];
  check(!modernListeners.length ||
    (!scene.tabs && !scene.string && !scene.taps && !scene.scalar &&
      (!scene.definitions || scene.definitions.length === 0) &&
      !nodes.some(node => node.kind === 92)), "unsupported button listener scope");
  const listeners = [...(active?.listeners ?? []), ...modernListeners];
  const pointerActions = Boolean(active?.pointerActions);
  const buttonMask = modernListeners.reduce((mask, listener) =>
    mask | (1 << listener.button), 0);
  const string = geometry && stringControlPlan(scene, nodes, scene.draws, active, geometry, check);
  validateDraws(nodes, draws, listeners, clips, solo?.collapsed ?? null, layouts);
  const { clicks, shapeIds } = planClicks(nodes, draws, active?.clickListeners ?? []);
  validatePointerActions(scene, nodes, draws, listeners, clips, clicks,
    modernListeners, pointerActions);
  const points = planPointPaths(scene, nodes, draws, listeners, shapeIds);
  const tabs = scene.tabs && tabPlan(scene.tabs, nodes, active, clips, check);
  const controls = tabs || (scene.taps && inputTapPlan(scene.taps, nodes, active, clips, check));
  const rig = planRig(nodes, draws, listeners, shapeIds);
  const info = {
    width: scene.width, height: scene.height, name: scene.name, board,
    ...(machine === undefined ? {} : { machine }), ...(clip === undefined ? {} : { clip }),
    inputs: active?.inputs ?? [], pointer: listeners.length > 0 || clicks.length > 0,
    ...(buttonMask & 6 ? { buttonMask } : {}),
    ...(pointerActions ? { hover: true } : {}),
    ...(tabs ? { enum: { path: scene.tabs.path, values: scene.tabs.values, initial: scene.tabs.initial } } : {}),
    ...(string ? { string: { path: string.path, initial: string.initial } } : {}),
    ...(scene.boolean ? { boolean: { path: scene.boolean.path, initial: scene.boolean.initial } } : {}),
    ...(scalar ? { color: { path: scalar.color.path, initial: scalar.color.initial } } : {}),
    ...(layouts ? { layouts } : {}),
    ...(layouts?.length && draws.length === 0 ? { layoutOnly: true } : {}),
    ...(scalar?.number ? {
      number: scalar.timed ? {
        path: scalar.number.path, initial: scalar.number.initial,
      } : {
        path: scalar.number.path, initial: scalar.number.initial, options: scalar.number.options,
      },
    } : {}),
  };
  const scalarRuntime = scalar ? {
    color: {
      path: scalar.color.path, value: scalar.color.initial,
      targets: scalar.color.targets.map(id => nodes[id].slots.get(37)),
      ...(scalar.timed ? { ease: scalarEaseState(scalar.color.initial) } : {}),
    },
    ...(scalar.number ? (scalar.timed ? {
      number: {
        path: scalar.number.path, value: scalar.number.initial,
        target: nodes[scalar.number.target].slots.get(13),
        ease: scalarEaseState(scalar.number.initial),
      },
    } : {
      number: {
        path: scalar.number.path, value: scalar.number.initial,
        options: scalar.number.options,
        solo: {
          slot: nodes[scalar.number.solo].slots.get(296),
          ids: scalar.number.optionIds.slice(),
        },
      },
    }) : {}),
  } : null;
  const layers = active?.layers ?? [];
  const eventful = Boolean(firing[machine]) || selectedCallbacks.size > 0;
  const appendEvents = eventful &&
    (selectedCallbacks.size > 0 || modernListeners.length > 0);
  const result = {
    info, nodes, draws, clips, initial, listeners, clicks, layers, controls, eventful,
    ...(appendEvents ? { appendEvents } : {}),
    ...(pointerActions ? { pointerActions: true } : {}),
    ...(reversible ? { reversals: true } : {}),
    ...(rig ? { rig } : {}), ...(string ? { string } : {}), ...(points ? { points } : {}),
    ...(selectedCallbacks.size ? { callbacks: selectedCallbacks } : {}),
    ...(scalar ? { scalar: scalarRuntime } : {}),
    ...(scalar?.timed ? { timedScalar: true } : {}),
  };
  if (!scene.definitions || scene.definitions.length === 0) return result;
  return buildNested(scene, { board, machine, clip, still }, result);
}
