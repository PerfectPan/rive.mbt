export function operationsFor(node) {
  // Why: the Web SDK exposes no listener list. A button or selectable
  // tab is worth trying, but a focusable row need not support tap.
  const canTap = node.role === 1 || (node.role === 12 && (node.traitFlags & 2));
  const actions = node.actions?.filter(a => ["tap", "increase", "decrease"].includes(a)) ?? (canTap ? ["tap"] : []);
  return node.traitFlags & 64 ? [...actions, "focus"] : actions;
}

export function operation(target, action) {
  return action === "focus" ? { op: "focus", target } : { op: "act", target, action };
}

function lineage(nodes, node) {
  const parents = new Map(nodes.map(n => [n.key, n]));
  const result = [];
  while (node.parentKey !== null) {
    node = parents.get(node.parentKey);
    if (!node || result.length >= 64) throw Error("Invalid semantic ancestry");
    result.push({ label: node.label, role: node.role });
  }
  return result.reverse();
}

function matches(node, id) {
  return node.label === id.label && (id.role === undefined || node.role === id.role);
}

function candidates(nodes, selector) {
  return nodes.filter(node => {
    if (!matches(node, selector)) return false;
    if (!selector.ancestors) return true;
    const chain = lineage(nodes, node);
    return chain.length === selector.ancestors.length &&
      chain.every((n, i) => matches(n, selector.ancestors[i]));
  });
}

export function locate(nodes, selector) {
  const found = candidates(nodes, selector);
  if (found.length > 1 && selector.occurrence === undefined) {
    throw Error("Ambiguous target " + JSON.stringify(selector));
  }
  return found[selector.occurrence ?? 0];
}

// Why: a backend can recycle a node ID. Keep only reproducible identity in a trace.
export function selectorFor(nodes, node) {
  const target = { label: node.label, role: node.role };
  if (candidates(nodes, target).length > 1) {
    target.ancestors = lineage(nodes, node);
    const repeated = candidates(nodes, target);
    if (repeated.length > 1) target.occurrence = repeated.findIndex(n => n.key === node.key);
  }
  return target;
}
