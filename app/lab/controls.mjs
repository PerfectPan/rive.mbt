import { operation, operationsFor, selectorFor } from "../../packages/lab/selector.mjs";
import { mountSemanticPanel } from "./ui/_build/js/release/build/lab.js";
import { bindView } from "./view.mjs";

const EXPANDABLE = 1, SELECTABLE = 2, ENABLABLE = 32;
const EXPANDED = 1, SELECTED = 2, DISABLED = 64, HIDDEN = 256;

export function mountControls(element, send) {
  const doc = element.ownerDocument;
  let latest, focused, previous, disposed = false;
  const bindings = new Map();
  function click(event) {
    const button = event.target.closest?.("button[data-semantic]");
    const binding = bindings.get(button?.dataset.semantic);
    if (!binding || binding.disabled || button.disabled) return;
    send([operation(selectorFor(latest, binding.node), binding.action), { op: "advance", seconds: 0 }]);
  }
  element.addEventListener("click", click);
  // A browser can blur a focused button moved by the keyed DOM update.
  const present = bindView(subscribe => mountSemanticPanel(element.id, subscribe, () => {
    if (focused?.isConnected && !focused.disabled && doc.activeElement === doc.body) focused.focus({ preventScroll: true });
    focused = null;
  }));
  return {
    update({ nodes }) {
      if (disposed) return 0;
      latest = nodes;
      bindings.clear();
      const operations = [];
      for (const [index, node] of nodes.entries()) {
        if (!node.key || (node.stateFlags & HIDDEN)) continue;
        const disabled = !!((node.traitFlags & ENABLABLE) && (node.stateFlags & DISABLED));
        for (const action of operationsFor(node)) {
          const tap = action === "tap";
          const id = node.key + "/" + action;
          bindings.set(id, { node, action, disabled });
          operations.push({ id, action, disabled, name: node.label.trim() || "未命名控件 " + (index + 1),
            pressed: tap && (node.traitFlags & SELECTABLE) ? !!(node.stateFlags & SELECTED) : undefined,
            expanded: tap && (node.traitFlags & EXPANDABLE) ? !!(node.stateFlags & EXPANDED) : undefined,
            inferred: tap && node.actions === null });
        }
      }
      const state = JSON.stringify(operations);
      if (state !== previous) {
        previous = state;
        focused = doc.activeElement && element.contains(doc.activeElement) ? doc.activeElement : null;
        present(state);
      }
      return operations.length;
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      bindings.clear();
      latest = focused = null;
      element.removeEventListener("click", click);
      present("");
    },
  };
}
