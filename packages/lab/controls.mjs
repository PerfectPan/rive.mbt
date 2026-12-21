import { operation, operationsFor, selectorFor } from "./selector.mjs";

const EXPANDABLE = 1, SELECTABLE = 2, ENABLABLE = 32;
const EXPANDED = 1, SELECTED = 2, DISABLED = 64, HIDDEN = 256;

function sync(button, node, action, label) {
  const { traitFlags, stateFlags } = node;
  const tap = action === "tap";
  const text = ({ tap: "", focus: "聚焦 ", increase: "增加 ", decrease: "减少 " })[action] + label;
  const disabled = Boolean((traitFlags & ENABLABLE) && (stateFlags & DISABLED));
  const pressed = tap && (traitFlags & SELECTABLE) ? String(Boolean(stateFlags & SELECTED)) : null;
  const expanded = tap && (traitFlags & EXPANDABLE) ? String(Boolean(stateFlags & EXPANDED)) : null;
  const title = tap && node.actions === null ? "运行时未列出可用动作，按角色尝试点击" : "";
  if (button.textContent !== text) button.textContent = text;
  if (button.disabled !== disabled) button.disabled = disabled;
  if (button.ariaPressed !== pressed) button.ariaPressed = pressed;
  if (button.ariaExpanded !== expanded) button.ariaExpanded = expanded;
  if (button.title !== title) button.title = title;
}

export function mountControls(element, send) {
  const doc = element.ownerDocument;
  const empty = doc.createElement("p");
  empty.className = "semantic-empty";
  empty.textContent = "当前没有可操作的语义控件";
  const bindings = new Map();
  let buttons = new Map();

  function click({ target }) {
    const binding = bindings.get(target);
    if (!binding || target.disabled) return;
    const { nodes, node, action } = binding;
    send([operation(selectorFor(nodes, node), action), { op: "advance", seconds: 0 }]);
  }
  element.addEventListener("click", click);

  function update({ nodes }) {
    if (!buttons) return;
    const next = new Map();
    bindings.clear();
    for (const [index, node] of nodes.entries()) {
      if (!node.key || (node.stateFlags & HIDDEN)) continue;
      for (const action of operationsFor(node)) {
        const id = node.key + "/" + action;
        let button = buttons.get(id);
        if (!button) {
          button = doc.createElement("button");
          button.type = "button";
          button.className = "semantic-control";
          button.dataset.action = action;
        }
        sync(button, node, action, node.label.trim() || "未命名控件 " + (index + 1));
        next.set(id, button);
        bindings.set(button, { nodes, node, action });
      }
    }
    buttons = next;
    const children = buttons.size ? [...buttons.values()] : [empty];
    if (children.length === element.children.length && children.every((b, i) => b === element.children[i])) return;
    const focused = doc.activeElement;
    element.replaceChildren(...children);
    if (bindings.has(focused) && !focused.disabled) focused.focus({ preventScroll: true });
  }

  return {
    update,
    dispose() {
      if (!buttons) return;
      buttons = null;
      bindings.clear();
      element.removeEventListener("click", click);
      element.replaceChildren();
    },
  };
}
