import { contain } from "./canvas.mjs";

export function describe(info) {
  for (const input of info.inputs) {
    Object.freeze(input.range);
    Object.freeze(input);
  }
  Object.freeze(info.inputs);
  return Object.freeze(info);
}

export function player(info, inputs, tick, render, pointer, controls, events, preserveInputEvents = false) {
  let state, contributions, disposed = false;
  function check() {
    if (disposed) throw Error("player disposed");
  }
  function step(seconds, preserveEvents) {
    check();
    if (!Number.isFinite(seconds) || seconds < 0 || seconds > 86400) throw RangeError("invalid time step");
    contributions = [];
    if (events && !preserveEvents) events.length = 0;
    state = tick(seconds, contributions);
  }
  function advance(seconds) {
    step(seconds, false);
  }
  function dispatch(event, x, y, button = 0) {
    check();
    if (!pointer || !Number.isFinite(x) || !Number.isFinite(y) ||
      !Number.isInteger(button) || button < 0 || button > 2) return false;
    // Why: the pointer callback records click events and clears stale reports
    // before this zero-time tick, so that tick must not erase them again.
    if (!pointer(event, x, y, button)) return false;
    step(0, true);
    return true;
  }
  advance(0);
  const api = {
    advance,
    input(index, value) {
      check();
      const input = Number.isInteger(index) && info.inputs[index];
      if (!input) throw RangeError("unknown input");
      if (input.kind === "boolean" && typeof value === "boolean") value = +value;
      if (!Number.isFinite(value) || (input.kind !== "number" && value !== 0 && value !== 1)) {
        throw RangeError("invalid input value");
      }
      inputs[index] = value;
      step(0, preserveInputEvents);
    },
    pointerDown: (x, y, button) => dispatch(2, x, y, button),
    pointerUp: (x, y, button) => dispatch(3, x, y, button),
    pointerMove: (x, y) => dispatch(4, x, y),
    pointerExit: (x, y) => dispatch(1, x, y),
    current() {
      check();
      return {
        clips: state.map(s => s[0]), frames: state.map(s => s[1]), rates: state.map(s => s[2]),
        inputs: inputs.slice(), contributions: contributions.map(c => ({ ...c })),
        ...(events ? { events: events.slice() } : {}),
      };
    },
    draw(ctx) {
      check();
      contain(ctx, info.width, info.height, render);
    },
    dispose() { disposed = true; },
  };
  return controls ? Object.assign(api, controls(check, advance)) : api;
}

let instance = 0;

function semanticControls(nodes, pose, write, bounds) {
  const prefix = ++instance + "/";
  const rows = nodes.map(({ key, parentKey, ...row }) => ({
    ...row, key: prefix + key, parentKey: parentKey ? prefix + parentKey : null,
  }));
  return (check, advance) => ({
    semanticNodes() {
      check();
      const box = bounds ? bounds(pose) : null;
      return rows.map(({ slot, option, input, amount, write: _write, stateFlags, actions, ...row }) => ({
        ...row,
        ...(box ? { x: box[0], y: box[1], width: box[2], height: box[3] } : {}),
        stateFlags: slot === undefined ? stateFlags : (stateFlags & ~2) | (pose[slot] ? 2 : 0),
        actions: actions.slice(),
      }));
    },
    semanticAction(key, action) {
      check();
      const item = rows.find(n => n.key === key);
      if (action !== "tap" || !item?.actions.includes(action)) return false;
      write(item);
      advance(0);
      return true;
    },
  });
}

export function stringControls(rows, pose, control, path, bounds) {
  const controls = semanticControls(rows, pose, item => { control.value = item.write; }, bounds);
  return (check, advance) => ({
    ...controls(check, advance),
    vmGet(name) {
      check();
      return name === path ? control.value : null;
    },
    vmSetString(name, value) {
      check();
      if (name !== path || typeof value !== "string" || value.length > 4096) {
        throw RangeError("unknown string property or value");
      }
      control.value = value;
    },
  });
}

export function inputTaps(nodes, inputs, pose) {
  return semanticControls(nodes, pose, item => { inputs[item.input] = item.amount; });
}

export function tabs({ path, values }, nodes, choice, pose) {
  const controls = semanticControls(nodes, pose, item => { choice.value = item.option; });
  return (check, advance) => ({
    ...controls(check, advance),
    vmGet(name) {
      check();
      return name === path ? values[choice.value] : null;
    },
    vmSetEnum(name, value) {
      check();
      const index = values.indexOf(value);
      if (name !== path || index === -1) throw RangeError("unknown enum property or option");
      // Why: a host write is readable immediately, but the machine observes
      // it on its next advance. A listener already owns a zero-time advance.
      choice.value = index;
    },
  });
}
