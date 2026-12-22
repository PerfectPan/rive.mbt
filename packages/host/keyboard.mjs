// Upstream `rive::Key` codes (see include/rive/input/focusable.hpp). Each row is
// one key: its DOM `code`, its code, then the `key` values that resolve to it
// when the `code` is unknown. Digits and letters resolve from their code points;
// Shift, Control, Alt, Meta and OS resolve by `location` in domEventToRiveKey.
const KEYS = [
  ["Space", 32, " ", "Spacebar"], ["Quote", 39, "'", '"'], ["Comma", 44, ",", "<"],
  ["Minus", 45, "-", "_"], ["Period", 46, ".", ">"], ["Slash", 47, "/", "?"],
  ["Semicolon", 59, ";", ":"], ["Equal", 61, "=", "+"],
  ["BracketLeft", 91, "[", "{"], ["Backslash", 92, "\\", "|"], ["BracketRight", 93, "]", "}"],
  ["Backquote", 96, "`", "~"], ["IntlBackslash", 161], ["IntlRo", 162], ["IntlYen", 162],
  ["Escape", 256, "Escape", "Esc"], ["Enter", 257, "Enter"], ["Tab", 258, "Tab"],
  ["Backspace", 259, "Backspace"], ["Insert", 260, "Insert"],
  ["Delete", 261, "Delete", "Del"],
  ["ArrowRight", 262, "ArrowRight", "Right"], ["ArrowLeft", 263, "ArrowLeft", "Left"],
  ["ArrowDown", 264, "ArrowDown", "Down"], ["ArrowUp", 265, "ArrowUp", "Up"],
  ["PageUp", 266, "PageUp"], ["PageDown", 267, "PageDown"],
  ["Home", 268, "Home"], ["End", 269, "End"],
  ["CapsLock", 280, "CapsLock"], ["ScrollLock", 281, "ScrollLock"],
  ["NumLock", 282, "NumLock"], ["PrintScreen", 283, "PrintScreen"], ["Pause", 284, "Pause"],
  ["NumpadDecimal", 330], ["NumpadDivide", 331], ["NumpadMultiply", 332],
  ["NumpadSubtract", 333], ["NumpadAdd", 334], ["NumpadEnter", 335], ["NumpadEqual", 336],
  ["ShiftLeft", 340], ["ControlLeft", 341], ["AltLeft", 342],
  ["MetaLeft", 343], ["OSLeft", 343],
  ["ShiftRight", 344], ["ControlRight", 345], ["AltRight", 346],
  ["MetaRight", 347], ["OSRight", 347], ["ContextMenu", 348, "ContextMenu"],
];
// The shifted form of each digit keeps the digit's code.
const SHIFTED_DIGITS = [")", "!", "@", "#", "$", "%", "^", "&", "*", "("];
for (let i = 0; i < 10; i++) {
  KEYS.push([`Digit${i}`, 48 + i, SHIFTED_DIGITS[i]], [`Numpad${i}`, 320 + i]);
}
for (let i = 0; i < 26; i++) {
  KEYS.push([`Key${String.fromCharCode(65 + i)}`, 65 + i]);
}
for (let i = 1; i <= 25; i++) {
  KEYS.push([`F${i}`, 289 + i, `F${i}`]);
}

const CODE_TO_RIVE_KEY = {};
const KEY_FALLBACK_TO_RIVE = {};
for (const [code, value, ...keys] of KEYS) {
  CODE_TO_RIVE_KEY[code] = value;
  for (const key of keys) KEY_FALLBACK_TO_RIVE[key] = value;
}

/**
 * Map a DOM KeyboardEvent to an upstream `rive::Key` numeric code (see
 * `include/rive/input/focusable.hpp`). Prefers `e.code` so physical keys map
 * accurately regardless of Shift/Alt symbol substitution or keyboard layout.
 */
export function domEventToRiveKey(e) {
  if (!e) return 0;
  const code = typeof e.code === "string" ? e.code : "";
  if (code && Object.prototype.hasOwnProperty.call(CODE_TO_RIVE_KEY, code)) {
    return CODE_TO_RIVE_KEY[code];
  }
  const key = typeof e.key === "string" ? e.key : "";
  if (!key) return 0;
  if (key.length === 1) {
    const ch = key.charCodeAt(0);
    if (ch >= 48 && ch <= 57) return ch;
    if (ch >= 65 && ch <= 90) return ch;
    if (ch >= 97 && ch <= 122) return ch - 32;
  }
  if (Object.prototype.hasOwnProperty.call(KEY_FALLBACK_TO_RIVE, key)) {
    return KEY_FALLBACK_TO_RIVE[key];
  }
  const right = e.location === 2;
  if (key === "Shift") return right ? 344 : 340;
  if (key === "Control") return right ? 345 : 341;
  if (key === "Alt") return right ? 346 : 342;
  if (key === "Meta" || key === "OS") return right ? 347 : 343;
  return 0;
}

/**
 * Encode DOM modifier flags into `rive::KeyModifiers` bitmask:
 * Shift=1, Ctrl=2, Alt=4, Meta=8.
 */
export function domEventToRiveModifiers(e) {
  if (!e) return 0;
  return (
    (e.shiftKey ? 1 : 0) |
    (e.ctrlKey ? 2 : 0) |
    (e.altKey ? 4 : 0) |
    (e.metaKey ? 8 : 0)
  );
}

const BROWSER_CHORD_KEYS = new Set(["l", "r", "t", "w", "n", "q", "p", "o", "f"]);
const BROWSER_SHIFT_CHORD_KEYS = new Set(["r", "t", "n", "i", "j", "c"]);
const BROWSER_ZOOM_KEYS = new Set(["+", "=", "-", "_", "0"]);
const BROWSER_ZOOM_CODES = new Set(["Equal", "Minus", "Digit0", "NumpadAdd", "NumpadSubtract", "Numpad0"]);

/**
 * Return true for essential browser navigation/history/reload/tab/zoom/devtools
 * shortcuts that the canvas host must never intercept or block.
 * Custom scene chords such as Meta+Shift+D remain available to listeners.
 */
export function isBrowserShortcut(e) {
  if (!e) return false;
  const key = typeof e.key === "string" ? e.key : "";
  const code = typeof e.code === "string" ? e.code : "";
  if (key === "F5" || code === "F5" || key === "F12" || code === "F12") {
    return true;
  }
  if (e.altKey && !e.ctrlKey && !e.metaKey && !e.shiftKey) {
    if (key === "ArrowLeft" || code === "ArrowLeft" || key === "ArrowRight" || code === "ArrowRight") {
      return true;
    }
  }
  if ((e.ctrlKey || e.metaKey) && !e.altKey) {
    if (key === "Tab" || code === "Tab" || key === "F4" || code === "F4") {
      return true;
    }
    if (BROWSER_ZOOM_CODES.has(code) || BROWSER_ZOOM_KEYS.has(key)) {
      return true;
    }
    if (
      e.metaKey &&
      !e.shiftKey &&
      (key === "[" || key === "]" || code === "BracketLeft" || code === "BracketRight")
    ) {
      return true;
    }
    const lower = code.startsWith("Key") && code.length === 4
      ? code[3].toLowerCase()
      : key.toLowerCase();
    if (e.shiftKey) {
      return BROWSER_SHIFT_CHORD_KEYS.has(lower);
    }
    return BROWSER_CHORD_KEYS.has(lower);
  }
  return false;
}
