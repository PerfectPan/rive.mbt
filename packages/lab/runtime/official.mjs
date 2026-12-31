import { checkedBytes } from "../guard.mjs";
import { argbToCss, cssToArgb } from "../trace.mjs";

// Why: the SDK reuses integer IDs when a hidden subtree reappears. A key
// belongs to one uninterrupted appearance in one instance.
let nextKey = 0;

function semanticTree() {
  const nodes = new Map(), children = new Map(), ids = new Map();
  return {
    update(diff) {
      if (!diff) return;
      for (const id of diff.removed) {
        ids.delete(nodes.get(id)?.key);
        nodes.delete(id);
        children.delete(id);
      }
      for (const node of diff.added) {
        const key = `official-${++nextKey}`;
        nodes.set(node.id, { ...node, key });
        ids.set(key, node.id);
      }
      for (const updates of [diff.moved, diff.updatedSemantic, diff.updatedGeometry]) {
        for (const node of updates) Object.assign(nodes.get(node.id), node);
      }
      for (const { parentId, childIds } of diff.childrenUpdated) {
        if (childIds.length) children.set(parentId, childIds);
        else children.delete(parentId);
      }
    },
    id(key) {
      if (!ids.has(key)) throw Error("Unknown or stale official semantic key");
      return ids.get(key);
    },
    read() {
      // Why: rootId names only the first root. The complete, ordered list
      // of roots is the children update for the virtual parent -1.
      const stack = (children.get(-1) ?? []).slice().reverse();
      const result = [];
      while (stack.length) {
        const id = stack.pop();
        const n = nodes.get(id);
        result.push({
          key: n.key, parentKey: nodes.get(n.parentId)?.key ?? null,
          role: n.role, label: n.label, value: n.value, hint: n.hint, headingLevel: n.headingLevel,
          x: n.minX, y: n.minY, width: n.maxX - n.minX, height: n.maxY - n.minY,
          stateFlags: n.stateFlags, traitFlags: n.traitFlags, actions: null,
        });
        const list = children.get(id);
        if (list) for (let i = list.length - 1; i >= 0; i--) stack.push(list[i]);
      }
      return result;
    },
  };
}

function requireIndex(label, index, count) {
  if (!Number.isInteger(index) || index < 0 || index >= count) {
    throw RangeError(`Unknown official ${label} index ${index}`);
  }
}

function inputSlot(R, input) {
  const { type, name } = input;
  let kind, target;
  if (type === R.SMIInput.trigger) {
    kind = "trigger";
    target = input.asTrigger();
  } else if (type === R.SMIInput.bool) {
    kind = "boolean";
    target = input.asBool();
  } else if (type === R.SMIInput.number) {
    kind = "number";
    target = input.asNumber();
  } else {
    throw Error(`Unsupported official input type ${type} for ${name}`);
  }
  const read = () => kind === "trigger" ? null : Number(target.value);
  return {
    info: { name, kind, initial: read() ?? 0 },
    read,
    set(value) {
      if (kind === "trigger") {
        if (value !== 1) throw RangeError("Official trigger inputs require 1");
        target.fire();
      } else if (kind === "boolean") {
        if (value !== 0 && value !== 1) throw RangeError("Boolean inputs require 0 or 1");
        target.value = value === 1;
      } else {
        target.value = value;
      }
    },
  };
}

function property(vm, { kind, path }) {
  if (!vm) throw Error(`No default official view model for ${path}`);
  let prop;
  switch (kind) {
    case "boolean": prop = vm.boolean(path); break;
    case "number": prop = vm.number(path); break;
    case "string": prop = vm.string(path); break;
    case "enum": prop = vm.enum(path); break;
    case "color": prop = vm.color(path); break;
    default: throw Error(`Unsupported official property kind ${kind}`);
  }
  if (!prop) throw Error(`No official ${kind} property at ${path}`);
  return prop;
}

function createDriver(R, { watch, canvas }, { art, vm, state, animation, renderer, dispose, checkOpen }) {
  const tree = semanticTree();
  const slots = Array.from({ length: state?.inputCount() ?? 0 }, (_, i) => inputSlot(R, state.input(i)));
  let elapsed = 0;
  function advance({ seconds }) {
    elapsed += seconds;
    if (state) return state.advanceAndApply(seconds);
    if (animation) {
      animation.advance(seconds);
      animation.apply(1);
    }
    return art.advance(seconds);
  }
  const handlers = { advance };
  if (vm) handlers.set = step => {
    const prop = property(vm, step);
    if (step.kind === "enum" && !prop.values.includes(step.value)) {
      throw RangeError(`Unknown enum value ${step.value} at ${step.path}`);
    }
    prop.value = step.kind === "color" ? cssToArgb(step.value) : step.value;
  };
  // Why: earlier Web SDKs predate pointer IDs. Later ones accept an
  // optional button, so a primary click only needs the pointer ID.
  function point(method, step) {
    const args = [step.x, step.y];
    if (state.pointerExit) args.push(0);
    if (step.button) {
      if (!state.pointerExit) throw Error("This SDK only handles primary clicks");
      args.push(step.button);
    }
    return state[method](...args);
  }
  if (state) Object.assign(handlers, {
    act({ key, action }) {
      const type = ["tap", "increase", "decrease"].indexOf(action);
      if (type < 0) throw Error(`Unsupported official semantic action ${action}`);
      return state.fireSemanticAction(tree.id(key), type);
    },
    input({ index, value }) {
      requireIndex("input", index, slots.length);
      slots[index].set(value);
    },
    pointerDown: s => point("pointerDown", s),
    pointerMove: s => point("pointerMove", s),
    pointerUp: s => point("pointerUp", s),
    pointerExit: s => point("pointerExit", s),
    scroll: s => state.pointerScroll(s.x, s.y, s.dx, s.dy, 1, false, elapsed, 0) !== 0,
    focus: s => state.focusSemanticNode(tree.id(s.key)),
    focusNext: () => state.focusNext(),
    focusPrevious: () => state.focusPrevious(),
    clearFocus: () => state.clearFocus(),
    key: s => state.keyInput(s.key, s.modifiers, s.down, s.repeat),
    text: s => state.textInput(s.text),
  });

  if (state) {
    const methods = { act: "fireSemanticAction", focus: "focusSemanticNode", scroll: "pointerScroll", key: "keyInput", text: "textInput" };
    for (const op of ["act", "focus", "pointerExit", "scroll", "key", "text", "focusNext", "focusPrevious", "clearFocus"]) {
      if (!state[methods[op] ?? op]) delete handlers[op];
    }
  }
  state?.enableSemantics?.();
  advance({ seconds: 0 });
  tree.update(state?.drainSemanticsDiff?.());
  const watched = watch.map(field => [field.path, field.kind, property(vm, field)]);
  const { minX, minY, maxX, maxY } = art.bounds;
  return {
    width: maxX - minX, height: maxY - minY,
    inputs: slots.map(slot => slot.info),
    capabilities: Object.keys(handlers),
    do(step) {
      checkOpen();
      if (!Object.hasOwn(handlers, step.op)) throw Error(`Unsupported official operation ${step.op}`);
      const result = handlers[step.op](step);
      tree.update(state?.drainSemanticsDiff?.());
      return result ?? null;
    },
    read() {
      checkOpen();
      return {
        nodes: tree.read(),
        focus: state?.focusState?.().hasFocus ?? false,
        inputs: slots.map(slot => slot.read()),
        values: Object.fromEntries(watched.map(([path, kind, prop]) => [
          path, kind === "color" ? argbToCss(prop.value >>> 0) : prop.value,
        ])),
        events: Array.from({ length: state?.reportedEventCount() ?? 0 }, (_, i) => state.reportedEventAt(i).name),
      };
    },
    draw() {
      checkOpen();
      if (!renderer) return;
      renderer.clear();
      renderer.save();
      try {
        renderer.align(R.Fit.contain, R.Alignment.center,
          { minX: 0, minY: 0, maxX: canvas.width, maxY: canvas.height }, art.bounds);
        art.draw(renderer);
      } finally {
        renderer.restore();
        renderer.flush();
        R.resolveAnimationFrame();
      }
    },
    dispose,
  };
}

function resources() {
  const owned = [];
  function own(instance) {
    if (!instance) throw Error("Official runtime could not create an instance");
    owned.push(instance);
    return instance;
  }
  function checkOpen() {
    if (!owned.length) throw Error("Official runtime instance is disposed");
  }
  function dispose() {
    const errors = [];
    while (owned.length) {
      try { owned.pop().delete(); } catch (error) { errors.push(error); }
    }
    if (errors.length) throw new AggregateError(errors, "Could not release official runtime resources");
  }

  return { own, checkOpen, dispose };
}

async function loadFile(R, bytes, images, own) {
  const data = checkedBytes(bytes);
  // Why: headless image decoding requires a DOM. Keep embedded fonts for
  // text layout, and never start audio or resolve external CDN assets.
  const loader = own(new R.CustomFileAssetLoader({
    loadContents(asset) { return asset.isAudio || (!images && asset.isImage); },
  }));
  return own(await R.load(data, loader, false));
}

function instantiate(R, file, config, { own, dispose, checkOpen }) {
  try {
    const { board, machine, clip, canvas } = config;
    if (machine !== -1 && clip !== -1) throw Error("Select a machine or a clip, never both");
    requireIndex("artboard", board, file.artboardCount());
    const art = own(file.artboardByIndex(board));
    const model = file.viewModelCount?.() ? file.defaultArtboardViewModel(art) : null;
    const vm = model?.defaultInstance();
    if (vm) own(vm);
    let state, animation;
    if (machine !== -1) {
      requireIndex("machine", machine, art.stateMachineCount());
      state = own(new R.StateMachineInstance(art.stateMachineByIndex(machine), art));
    }
    if (clip !== -1) {
      requireIndex("clip", clip, art.animationCount());
      animation = own(new R.LinearAnimationInstance(art.animationByIndex(clip), art));
    }
    if (vm) (state ?? art).bindViewModelInstance(vm);
    const renderer = canvas ? own(R.makeRenderer(canvas)) : null;
    return createDriver(R, config, { art, vm, state, animation, renderer, dispose, checkOpen });
  } catch (error) {
    dispose();
    throw error;
  }
}

export async function openOfficial(R, bytes, config) {
  const scope = resources();
  try {
    const file = await loadFile(R, bytes, Boolean(config.canvas), scope.own);
    return instantiate(R, file, config, scope);
  } catch (error) {
    scope.dispose();
    throw error;
  }
}

// A grid probe can create hundreds of players on a large file. Share only
// the immutable source and keep artboards, clocks and inputs per trial.
export async function withOfficialFile(R, bytes, run) {
  const scope = resources();
  try {
    const file = await loadFile(R, bytes, false, scope.own);
    return await run(config => {
      scope.checkOpen();
      return instantiate(R, file, config, resources());
    });
  } finally {
    scope.dispose();
  }
}
