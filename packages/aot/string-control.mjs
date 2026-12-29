// Why: the string-bound Solo control is validated structurally in lower.mbt.
// This module keeps the planned draw, listener, track and target checks that
// guard emission and generated-code safety.
function descendant(nodes, ancestor, id) {
  for (let at = id; at; at = nodes[at]?.parent) {
    if (at === ancestor) return true;
  }
  return false;
}

function optionOf(nodes, solo, id) {
  for (let at = id; at; at = nodes[at]?.parent) {
    if (nodes[at]?.parent === solo) return at;
  }
  return -1;
}

export function stringGeometry(scene, check) {
  const model = scene.string;
  check(model && !scene.tabs && !scene.taps, "mixed control bindings are unsupported");
  return {
    path: model.path,
    initial: model.initial,
    solo: model.solo,
    active: model.active,
    options: model.options.map((option, index) => ({ ...option, index })),
  };
}

export function stringControlPlan(scene, nodes, draws, machine, geometry, check) {
  check(machine && machine.listeners.length === 1, "string controls require one listener");
  const [listener] = machine.listeners;
  check(listener.action === "string" && listener.event === 6 &&
    typeof listener.value === "string" && listener.value.length > 0 &&
    listener.value.length <= 4096, "invalid string listener");
  const target = listener.target;
  check(Number.isInteger(target) && target > 0 && target < nodes.length &&
    nodes[target].kind === 3, "invalid string control target");
  check(!descendant(nodes, geometry.solo, target), "string control target must be outside Solo");
  for (const clip of scene.clips) {
    for (const track of clip.tracks) {
      const id = track.target;
      if (!Number.isInteger(id) || id < 0 || id >= nodes.length) continue;
      check(id !== geometry.solo, "animated Solo selection is unsupported");
      check(!descendant(nodes, geometry.solo, id), "animated Solo option geometry is unsupported");
      check(nodes[id].kind !== 668, "animated semantic control is unsupported");
    }
  }
  const children = nodes[target].children;
  const paths = children.filter(id => nodes[id].kind === 7);
  const fills = children.filter(id => nodes[id].kind === 20);
  const semantics = children.filter(id => nodes[id].kind === 668);
  check(children.length === 3 && paths.length === 1 && fills.length === 1 &&
    semantics.length === 1, "string control target requires one filled rounded rectangle");
  const path = nodes[paths[0]];
  check(typeof path.props[20] === "number" && path.props[20] > 0 &&
    typeof path.props[21] === "number" && path.props[21] > 0 &&
    (path.props[31] === undefined || (typeof path.props[31] === "number" &&
      Number.isFinite(path.props[31]) && path.props[31] >= 0)),
    "invalid rounded rectangle");
  const fill = nodes[fills[0]];
  check(fill.children.length === 1 && !fill.slots.size, "unsupported control fill");
  const brush = nodes[fill.children[0]];
  check(brush.kind === 18 ||
    ((brush.kind === 17 || brush.kind === 22) && brush.children.length > 0 &&
      brush.children.every(id => nodes[id].kind === 19 && !nodes[id].slots.size)),
    "unsupported control fill");
  const semanticId = semantics[0];
  const semantic = nodes[semanticId];
  check(semantic.props[5] === target, "misplaced semantic control");
  const role = semantic.props[982] ?? 0;
  const label = semantic.props[983] ?? "";
  const value = semantic.props[984] ?? "";
  const hint = semantic.props[985] ?? "";
  const headingLevel = semantic.props[986] ?? 0;
  const traitFlags = semantic.props[987] ?? 0;
  check(Number.isInteger(role) && role >= 0 && typeof label === "string" &&
    typeof value === "string" && typeof hint === "string" &&
    Number.isInteger(headingLevel) && headingLevel >= 0 &&
    Number.isInteger(traitFlags) && traitFlags >= 0 && traitFlags <= 0xffffffff,
    "invalid control semantic text");
  const targetDraw = draws.find(draw => draw.id === target);
  check(targetDraw && !targetDraw.masks.length && targetDraw.paints.length === 1 &&
    !targetDraw.paints[0].width && !targetDraw.paints[0].paths &&
    targetDraw.paths.length > 0, "listener requires a single filled shape");
  for (const clip of scene.clips) {
    for (const track of clip.tracks) {
      const id = track.target;
      if (!Number.isInteger(id) || id < 0 || id >= nodes.length) continue;
      if (id === target) {
        check([13, 14, 15, 16, 17].includes(track.property),
          `unsupported animated target property ${track.property}`);
      } else if (descendant(nodes, target, id)) {
        check(false, "animated target geometry is unsupported");
      } else if (descendant(nodes, id, target)) {
        check([13, 14, 15, 16, 17].includes(track.property),
          `unsupported animated target property ${track.property}`);
      }
    }
  }
  for (const draw of draws) {
    const option = optionOf(nodes, geometry.solo, draw.id);
    if (option > 0) {
      const match = geometry.options.find(item => item.id === option);
      check(match, "unsupported Solo option geometry");
      draw.option = match.index;
    }
  }
  const row = {
    key: String(semanticId), parentKey: null, role, label, value, hint, headingLevel,
    stateFlags: 0, traitFlags, actions: ["tap"], write: listener.value,
  };
  return {
    ...geometry,
    target,
    semanticId,
    rows: [row],
    draw: targetDraw,
  };
}
