// Keyboard, committed text input, focus ring mapping and semantic action bridge
// for the offline preview host. Pure logic stays DOM-free so Node tests exercise
// real Movie fixtures directly.

import {
  domEventToRiveKey,
  domEventToRiveModifiers,
  isBrowserShortcut,
} from "../../packages/host/keyboard.mjs";

/**
 * Decide which preview-level shortcut should run for a bubbled window keydown.
 * Preserves non-scene form editing, browser chords, IME composition, any key
 * already consumed by the active scene, and Space/Arrow input while an internal
 * scene node holds focus (so text input receives Space and arrows do not scrub).
 */
export function resolveGlobalShortcut(
  e,
  { sceneProxy = null, sceneFocused = false, isExpanded = false, isComposing = false } = {},
) {
  if (!e || e.defaultPrevented || e.isComposing || isComposing) return null;
  if (e.key === "Escape" && isExpanded) return "exit-expand";
  const target = e.target;
  if (sceneProxy && target === sceneProxy && sceneFocused) {
    return null;
  }
  const isFormTarget = target && target !== sceneProxy && (
    typeof target.closest === "function"
      ? Boolean(target.closest("input,select,button,textarea,[contenteditable]"))
      : Boolean(target.isFormControl)
  );
  if (isFormTarget || e.altKey || e.metaKey || e.ctrlKey) return null;
  if (e.key === " ") return "toggle-play";
  if (e.key === "ArrowLeft") return "step-prev";
  if (e.key === "ArrowRight") return "step-next";
  return null;
}

/**
 * Map root-artboard focus bounds `[minX, minY, maxX, maxY]` into CSS pixel
 * coordinates inside the letterboxed `contain` stage element, clipped to the
 * visible stage area. Returns null when hidden, invalid or outside the stage.
 */
export function boardBoundsToStageRect(bounds, stageRect, boardWidth, boardHeight) {
  if (
    !Array.isArray(bounds) ||
    bounds.length !== 4 ||
    !stageRect ||
    !(stageRect.width > 0 && stageRect.height > 0) ||
    !(boardWidth > 0 && boardHeight > 0)
  ) {
    return null;
  }
  const [minX, minY, maxX, maxY] = bounds;
  if (
    !Number.isFinite(minX) ||
    !Number.isFinite(minY) ||
    !Number.isFinite(maxX) ||
    !Number.isFinite(maxY) ||
    maxX < minX ||
    maxY < minY
  ) {
    return null;
  }
  const scale = Math.min(stageRect.width / boardWidth, stageRect.height / boardHeight);
  if (!Number.isFinite(scale) || scale <= 0) return null;
  const offX = (stageRect.width - boardWidth * scale) * 0.5;
  const offY = (stageRect.height - boardHeight * scale) * 0.5;
  const rawLeft = offX + minX * scale;
  const rawTop = offY + minY * scale;
  const rawRight = offX + maxX * scale;
  const rawBottom = offY + maxY * scale;
  const left = Math.max(0, Math.min(stageRect.width, rawLeft));
  const top = Math.max(0, Math.min(stageRect.height, rawTop));
  const right = Math.max(0, Math.min(stageRect.width, rawRight));
  const bottom = Math.max(0, Math.min(stageRect.height, rawBottom));
  if (right <= left || bottom <= top) return null;
  return {
    left,
    top,
    width: right - left,
    height: bottom - top,
  };
}

/**
 * State machine coordinating canvas focus entry/exit, Tab traversal, separated
 * Rive keyboard/text input, IME composition and cleanup across board switches.
 */
export function createSceneInputController({
  getMovie,
  getProxy,
  onRefresh,
  onActiveChange,
} = {}) {
  let active = false;
  let activeMovie = null;
  let composing = false;
  let chordBlocked = false;
  let suppressedTextFromKeydown = false;
  let handledByBeforeInput = false;
  let justCommittedByComposition = false;
  let pendingPasteInput = false;
  let pendingCompositionDedup = null;
  let dedupTimer = null;
  const pressedKeys = new Set();

  function clearCompositionDedup() {
    pendingCompositionDedup = null;
    if (dedupTimer !== null) {
      clearTimeout(dedupTimer);
      dedupTimer = null;
    }
  }

  function armCompositionDedup(text) {
    clearCompositionDedup();
    if (!text) return;
    pendingCompositionDedup = text;
    // Keep the dedup string only for the current commit turn so committed
    // characters (which may be obscured) are never retained in memory.
    dedupTimer = setTimeout(() => {
      pendingCompositionDedup = null;
      dedupTimer = null;
    }, 0);
    dedupTimer?.unref?.();
  }

  function clearProxyValue() {
    const proxy = getProxy?.();
    if (proxy && proxy.value !== "") {
      proxy.value = "";
    }
  }

  function clearTransientInput() {
    composing = false;
    chordBlocked = false;
    suppressedTextFromKeydown = false;
    handledByBeforeInput = false;
    justCommittedByComposition = false;
    pendingPasteInput = false;
    clearCompositionDedup();
    pressedKeys.clear();
    clearProxyValue();
  }

  function sceneHasFocus(movie) {
    return typeof movie?.hasFocus === "function" ? !!movie.hasFocus() : true;
  }

  function deliverText(text) {
    const movie = getMovie?.();
    if (!movie || !active || typeof text !== "string" || text.length === 0) {
      return false;
    }
    if (!sceneHasFocus(movie)) return false;
    if (typeof movie.textInput !== "function") return false;
    const handled = !!movie.textInput(text);
    // Listeners such as text_input_event / listener_input_values may update
    // ViewModel properties even when textInput returns false. Never forward
    // raw text in the notification payload so obscured input cannot leak.
    onRefresh?.({ kind: "text", handled });
    return handled;
  }

  return {
    isActive() {
      return active;
    },
    isComposing() {
      return composing;
    },
    hasSceneFocus() {
      if (!active) return false;
      const movie = getMovie?.();
      return Boolean(movie && typeof movie.hasFocus === "function" && movie.hasFocus());
    },
    focus({ byPointer = false, reverse = false } = {}) {
      active = true;
      activeMovie = getMovie?.() ?? null;
      clearTransientInput();
      onActiveChange?.(true);
      const movie = activeMovie;
      if (!byPointer && movie && movie.hasFocusNodes?.() && !movie.hasFocus?.()) {
        const moved = reverse ? !!movie.focusPrevious?.() : !!movie.focusNext?.();
        onRefresh?.({ kind: "focus", handled: moved });
        return moved;
      }
      onRefresh?.({ kind: "focus", handled: false });
      return false;
    },
    blur() {
      const wasActive = active;
      const leavingMovie = activeMovie ?? getMovie?.();
      active = false;
      activeMovie = null;
      clearTransientInput();
      if (!wasActive) return;
      onActiveChange?.(false);
      // Why: clearFocus() unconditionally cancels any in-flight focus reveal or
      // pending request even when hasFocus() is temporarily false, while only
      // targeting the movie being left so a newly loaded movie's default focus
      // is never cleared.
      let cleared = false;
      if (leavingMovie && typeof leavingMovie.clearFocus === "function") {
        cleared = !!leavingMovie.hasFocus?.();
        leavingMovie.clearFocus();
      }
      onRefresh?.({ kind: "blur", handled: cleared });
    },
    reset({ clearSceneFocus = false, keepActive = false } = {}) {
      const targetMovie = activeMovie ?? getMovie?.();
      clearTransientInput();
      if (!keepActive) {
        const wasActive = active;
        active = false;
        activeMovie = null;
        if (wasActive) onActiveChange?.(false);
      } else {
        activeMovie = getMovie?.() ?? null;
      }
      if (clearSceneFocus && targetMovie && typeof targetMovie.clearFocus === "function") {
        targetMovie.clearFocus();
      }
    },
    keydown(e) {
      if (!active || !e) return false;
      if (e.isComposing || composing || e.key === "Process" || e.keyCode === 229) {
        return false;
      }
      suppressedTextFromKeydown = false;
      handledByBeforeInput = false;
      justCommittedByComposition = false;
      pendingPasteInput = false;
      clearCompositionDedup();
      chordBlocked = Boolean(e.ctrlKey || e.metaKey);

      if (isBrowserShortcut(e)) return false;

      const movie = getMovie?.();
      if (!movie) return false;

      if ((e.key === "Tab" || e.code === "Tab") && !e.ctrlKey && !e.altKey && !e.metaKey) {
        if (!movie.hasFocusNodes?.()) return false;
        const moved = e.shiftKey ? !!movie.focusPrevious?.() : !!movie.focusNext?.();
        if (moved) {
          e.preventDefault?.();
        }
        onRefresh?.({ kind: "focus", handled: moved });
        return moved;
      }

      const key = domEventToRiveKey(e);
      if (!key || typeof movie.keyInput !== "function") return false;
      pressedKeys.add(key);
      if (!sceneHasFocus(movie)) return false;

      const modifiers = domEventToRiveModifiers(e);
      const repeat = Boolean(e.repeat);
      const handled = !!movie.keyInput(key, modifiers, true, repeat);
      if (handled) {
        e.preventDefault?.();
        suppressedTextFromKeydown = true;
      }
      onRefresh?.({ kind: "key", handled, isDown: true, repeat, key, modifiers });
      return handled;
    },
    keyup(e) {
      if (!active || !e) return false;
      if (e.isComposing || composing) return false;
      chordBlocked = Boolean(e.ctrlKey || e.metaKey);
      const key = domEventToRiveKey(e);
      if (!key || !pressedKeys.has(key)) return false;
      pressedKeys.delete(key);

      const movie = getMovie?.();
      if (!movie || typeof movie.keyInput !== "function" || !sceneHasFocus(movie)) {
        return false;
      }
      const modifiers = domEventToRiveModifiers(e);
      const handled = !!movie.keyInput(key, modifiers, false, false);
      if (handled) {
        e.preventDefault?.();
      }
      onRefresh?.({ kind: "key", handled, isDown: false, repeat: false, key, modifiers });
      return handled;
    },
    compositionstart() {
      if (!active) return;
      composing = true;
      justCommittedByComposition = false;
      handledByBeforeInput = false;
      pendingPasteInput = false;
      clearCompositionDedup();
    },
    compositionend(e) {
      const wasComposing = composing;
      composing = false;
      const proxy = getProxy?.();
      const text = typeof e?.data === "string" ? e.data : (proxy?.value ?? "");
      clearProxyValue();
      if (!active || !wasComposing) {
        clearCompositionDedup();
        return false;
      }
      justCommittedByComposition = true;
      pendingPasteInput = false;
      armCompositionDedup(text);
      return deliverText(text);
    },
    beforeinput(e) {
      if (!active || !e) return false;
      const inputType = String(e.inputType ?? "");
      if (e.isComposing || composing || inputType === "insertCompositionText") {
        return false;
      }
      if (inputType === "insertFromComposition") {
        clearCompositionDedup();
        clearProxyValue();
        handledByBeforeInput = true;
        return false;
      }
      if (
        inputType !== "insertText" &&
        inputType !== "insertReplacementText" &&
        inputType !== "insertFromPaste"
      ) {
        return false;
      }
      const isPaste = inputType === "insertFromPaste";
      const text = typeof e.data === "string"
        ? e.data
        : (e.dataTransfer?.getData?.("text/plain") ?? "");
      // Why: some browsers emit a trailing beforeinput("insertText") carrying the
      // same committed text immediately after compositionend. Consume that single
      // duplicate only, while letting independent paste or subsequent typing pass.
      if (!isPaste && pendingCompositionDedup !== null && text === pendingCompositionDedup) {
        clearCompositionDedup();
        justCommittedByComposition = false;
        handledByBeforeInput = true;
        clearProxyValue();
        return false;
      }
      clearCompositionDedup();
      if (suppressedTextFromKeydown && !isPaste) {
        suppressedTextFromKeydown = false;
        e.preventDefault?.();
        clearProxyValue();
        handledByBeforeInput = true;
        return false;
      }
      if (chordBlocked && !isPaste) {
        clearProxyValue();
        return false;
      }
      if (!text) {
        // When paste omits data/dataTransfer on beforeinput, let the browser
        // populate the proxy so the immediately following input event delivers it.
        if (isPaste) {
          pendingPasteInput = true;
          handledByBeforeInput = false;
          justCommittedByComposition = false;
        }
        return false;
      }
      pendingPasteInput = false;
      handledByBeforeInput = true;
      justCommittedByComposition = false;
      const handled = deliverText(text);
      if (handled) {
        e.preventDefault?.();
      }
      clearProxyValue();
      return handled;
    },
    input(e) {
      if (e?.isComposing || composing) return false;
      const proxy = getProxy?.();
      const fallback = proxy?.value ?? "";
      clearProxyValue();
      if (!active) return false;
      if (justCommittedByComposition) {
        justCommittedByComposition = false;
        pendingPasteInput = false;
        clearCompositionDedup();
        return false;
      }
      if (handledByBeforeInput) {
        handledByBeforeInput = false;
        pendingPasteInput = false;
        return false;
      }
      if (suppressedTextFromKeydown) {
        suppressedTextFromKeydown = false;
        pendingPasteInput = false;
        return false;
      }
      const isPasteFallback = pendingPasteInput || e?.inputType === "insertFromPaste";
      pendingPasteInput = false;
      if (!isPasteFallback && chordBlocked) return false;
      if (!fallback) return false;
      return deliverText(fallback);
    },
  };
}

const SEMANTIC_ROLE_LABELS = {
  1: "按钮",
  2: "链接",
  3: "复选框",
  4: "开关",
  5: "滑块",
  6: "输入框",
  7: "文本",
  8: "图片",
  9: "分组",
  10: "列表",
  11: "列表项",
  12: "标签",
  13: "标签栏",
  14: "对话框",
  15: "提示框",
  16: "单选组",
  17: "单选项",
};

const SEMANTIC_ACTION_LABELS = {
  tap: "点击",
  increase: "增加",
  decrease: "减少",
};

const EXPANDABLE_TRAIT = 1;
const SELECTABLE_TRAIT = 2;
const ENABLABLE_TRAIT = 32;
const DISABLED_STATE = 64;
const ROLE_TAB = 12;
const ROLE_RADIO_BUTTON = 17;

export function semanticRoleLabel(role) {
  return SEMANTIC_ROLE_LABELS[role] ?? "";
}

/**
 * Collect actionable semantic items from the active selection.
 * Returns only visible nodes exposing at least one supported action (`tap`,
 * `increase`, `decrease`), bounded by `maxItems`, preserving plain text labels.
 */
export function collectSemanticActionItems(movie, { maxItems = 64 } = {}) {
  if (!movie || typeof movie.semanticNodes !== "function") return [];
  let nodes;
  try {
    nodes = movie.semanticNodes();
  } catch {
    return [];
  }
  if (!Array.isArray(nodes) || nodes.length === 0) return [];
  const items = [];
  for (const node of nodes) {
    if (items.length >= maxItems) break;
    if (!node || typeof node.key !== "string" || !node.key) continue;
    if (!Array.isArray(node.actions) || node.actions.length === 0) continue;
    const actions = [];
    for (const actionId of node.actions) {
      if (Object.prototype.hasOwnProperty.call(SEMANTIC_ACTION_LABELS, actionId)) {
        actions.push({ id: actionId, label: SEMANTIC_ACTION_LABELS[actionId] });
      }
    }
    if (actions.length === 0) continue;
    const roleLabel = semanticRoleLabel(node.role);
    const rawLabel = typeof node.label === "string" ? node.label.trim() : "";
    const label = rawLabel || roleLabel || "未命名项目";
    const traits = Number(node.trait_flags) || 0;
    const stateFlags = Number(node.state_flags) || 0;
    const selected = Boolean(node.selected);
    const selectable =
      selected ||
      (traits & SELECTABLE_TRAIT) !== 0 ||
      node.role === ROLE_TAB ||
      node.role === ROLE_RADIO_BUTTON;
    const expanded = Boolean(node.expanded);
    const expandable = expanded || (traits & EXPANDABLE_TRAIT) !== 0;
    const disabled = (traits & ENABLABLE_TRAIT) !== 0 && (stateFlags & DISABLED_STATE) !== 0;
    const states = [];
    if (selected) states.push("已选中");
    if (expandable) states.push(expanded ? "已展开" : "已收起");
    if (disabled) states.push("已禁用");
    items.push({
      key: node.key,
      label,
      role: node.role,
      roleLabel,
      selected,
      selectable,
      expanded,
      expandable,
      disabled,
      states,
      actions,
    });
  }
  return items;
}

/**
 * Selection-scoped semantic action bridge. Invalidating on board/file/track
 * switches ensures stale buttons can never trigger actions on a new scene.
 */
export function createSemanticActionBridge({ getMovie, onRefresh, maxItems = 64 } = {}) {
  let token = 1;
  return {
    token() {
      return token;
    },
    invalidate() {
      token += 1;
      return token;
    },
    snapshot() {
      const items = collectSemanticActionItems(getMovie?.(), { maxItems });
      return {
        token,
        items,
        signature: JSON.stringify([token, items]),
      };
    },
    dispatch(expectedToken, key, action) {
      if (expectedToken !== token) return false;
      if (typeof key !== "string" || !key) return false;
      if (!Object.prototype.hasOwnProperty.call(SEMANTIC_ACTION_LABELS, action)) {
        return false;
      }
      const movie = getMovie?.();
      if (!movie || typeof movie.semanticAction !== "function") return false;
      const handled = !!movie.semanticAction(key, action);
      if (handled) {
        onRefresh?.({ kind: "semantic", handled: true, key, action });
      }
      return handled;
    },
  };
}
