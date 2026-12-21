// Sidebar semantic action panel controller: incremental DOM patching, focus
// preservation, safe text-only rendering and throttled playback polling.

import { createSemanticActionBridge } from "./preview-input.mjs";

const PLAYBACK_POLL_MS = 250;

function syncActionButton(btn, item, act) {
  btn.disabled = item.disabled;
  btn.setAttribute("aria-label", item.label + " · " + act.label);
  if (act.id === "tap" && item.selectable) {
    btn.setAttribute("aria-pressed", String(item.selected));
  } else {
    btn.removeAttribute("aria-pressed");
  }
  if (act.id === "tap" && item.expandable) {
    btn.setAttribute("aria-expanded", String(item.expanded));
  } else {
    btn.removeAttribute("aria-expanded");
  }
}

function fillSemanticTags(doc, tagsEl, item) {
  tagsEl.replaceChildren();
  if (item.roleLabel) {
    const roleTag = doc.createElement("span");
    roleTag.className = "sem-tag";
    roleTag.textContent = item.roleLabel;
    tagsEl.append(roleTag);
  }
  for (const stateText of item.states) {
    const st = doc.createElement("span");
    st.className = "sem-tag sem-tag-state";
    st.textContent = stateText;
    tagsEl.append(st);
  }
  tagsEl.hidden = tagsEl.childElementCount === 0;
}

export function createSemanticPanel({
  panel,
  list,
  getMovie,
  onAction,
  guard = (fn) => fn,
  doc = globalThis.document,
  now = () => performance.now(),
  pollIntervalMs = PLAYBACK_POLL_MS,
  maxItems = 64,
} = {}) {
  const bridge = createSemanticActionBridge({
    getMovie,
    maxItems,
    onRefresh() {
      onAction?.();
    },
  });
  let signature = "";
  let renderedToken = 0;
  let lastPollAt = -Infinity;
  let rows = new Map();

  function canPatch(snap) {
    if (snap.token !== renderedToken || snap.items.length !== rows.size) {
      return false;
    }
    let index = 0;
    for (const [key, entry] of rows.entries()) {
      const item = snap.items[index++];
      const actionsKey = item.actions.map((a) => a.id).join(",");
      if (item.key !== key || entry.actionsKey !== actionsKey) return false;
    }
    return true;
  }

  function clearPanel(token = 0) {
    panel.hidden = true;
    rows.clear();
    list.replaceChildren();
    renderedToken = token;
  }

  function sync({ force = false, inAnimationFrame = false } = {}) {
    if (!getMovie?.()) {
      signature = "";
      clearPanel(0);
      return;
    }
    const stamp = now();
    if (!force && inAnimationFrame && stamp - lastPollAt < pollIntervalMs) {
      return;
    }
    lastPollAt = stamp;
    const snap = bridge.snapshot();
    if (snap.signature === signature) return;
    signature = snap.signature;
    if (snap.items.length === 0) {
      clearPanel(snap.token);
      return;
    }
    panel.hidden = false;
    if (canPatch(snap)) {
      for (const item of snap.items) {
        const entry = rows.get(item.key);
        entry.row.dataset.selected = String(item.selected);
        if (entry.nameEl.textContent !== item.label) {
          entry.nameEl.textContent = item.label;
          entry.nameEl.title = item.label;
        }
        fillSemanticTags(doc, entry.tagsEl, item);
        for (const act of item.actions) {
          const btn = entry.buttons.get(act.id);
          if (btn) syncActionButton(btn, item, act);
        }
      }
      return;
    }
    const activeEl = doc.activeElement;
    const focusedInList = Boolean(activeEl && list.contains?.(activeEl));
    const focusedKey = focusedInList ? activeEl?.dataset?.semKey : null;
    const focusedAction = focusedInList ? activeEl?.dataset?.semAction : null;
    const sameSelection = snap.token === renderedToken;
    const nextRows = new Map();
    const frag = doc.createDocumentFragment ? doc.createDocumentFragment() : null;
    const container = frag ?? list;
    if (!frag) list.replaceChildren();
    let restoreButton = null;
    const capturedToken = snap.token;
    for (const item of snap.items) {
      const row = doc.createElement("div");
      row.className = "sem-item";
      row.dataset.selected = String(item.selected);
      const meta = doc.createElement("div");
      meta.className = "sem-meta";
      const nameEl = doc.createElement("span");
      nameEl.className = "sem-name";
      nameEl.textContent = item.label;
      nameEl.title = item.label;
      const tagsEl = doc.createElement("div");
      tagsEl.className = "sem-tags";
      fillSemanticTags(doc, tagsEl, item);
      meta.append(nameEl, tagsEl);
      const actionsEl = doc.createElement("div");
      actionsEl.className = "sem-actions";
      const buttons = new Map();
      for (const act of item.actions) {
        const btn = doc.createElement("button");
        btn.type = "button";
        btn.className = "sem-btn";
        btn.textContent = act.label;
        btn.dataset.semKey = item.key;
        btn.dataset.semAction = act.id;
        syncActionButton(btn, item, act);
        btn.addEventListener(
          "click",
          guard(() => {
            if (!bridge.dispatch(capturedToken, item.key, act.id)) {
              sync({ force: true });
            }
          }),
        );
        actionsEl.append(btn);
        buttons.set(act.id, btn);
        if (sameSelection && focusedKey === item.key && focusedAction === act.id) {
          restoreButton = btn;
        }
      }
      row.append(meta, actionsEl);
      container.append(row);
      nextRows.set(item.key, {
        row,
        nameEl,
        tagsEl,
        actionsKey: item.actions.map((a) => a.id).join(","),
        buttons,
      });
    }
    rows = nextRows;
    renderedToken = snap.token;
    if (frag) list.replaceChildren(frag);
    if (restoreButton && !restoreButton.disabled) {
      restoreButton.focus?.({ preventScroll: true });
    }
  }

  return {
    reset() {
      bridge.invalidate();
      signature = "";
      lastPollAt = -Infinity;
      clearPanel(0);
    },
    sync,
  };
}
