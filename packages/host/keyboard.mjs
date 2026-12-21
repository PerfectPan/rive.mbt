const CODE_TO_RIVE_KEY = {
  Space: 32,
  Quote: 39,
  Comma: 44,
  Minus: 45,
  Period: 46,
  Slash: 47,
  Digit0: 48,
  Digit1: 49,
  Digit2: 50,
  Digit3: 51,
  Digit4: 52,
  Digit5: 53,
  Digit6: 54,
  Digit7: 55,
  Digit8: 56,
  Digit9: 57,
  Semicolon: 59,
  Equal: 61,
  KeyA: 65,
  KeyB: 66,
  KeyC: 67,
  KeyD: 68,
  KeyE: 69,
  KeyF: 70,
  KeyG: 71,
  KeyH: 72,
  KeyI: 73,
  KeyJ: 74,
  KeyK: 75,
  KeyL: 76,
  KeyM: 77,
  KeyN: 78,
  KeyO: 79,
  KeyP: 80,
  KeyQ: 81,
  KeyR: 82,
  KeyS: 83,
  KeyT: 84,
  KeyU: 85,
  KeyV: 86,
  KeyW: 87,
  KeyX: 88,
  KeyY: 89,
  KeyZ: 90,
  BracketLeft: 91,
  Backslash: 92,
  BracketRight: 93,
  Backquote: 96,
  IntlBackslash: 161,
  IntlRo: 162,
  IntlYen: 162,
  Escape: 256,
  Enter: 257,
  Tab: 258,
  Backspace: 259,
  Insert: 260,
  Delete: 261,
  ArrowRight: 262,
  ArrowLeft: 263,
  ArrowDown: 264,
  ArrowUp: 265,
  PageUp: 266,
  PageDown: 267,
  Home: 268,
  End: 269,
  CapsLock: 280,
  ScrollLock: 281,
  NumLock: 282,
  PrintScreen: 283,
  Pause: 284,
  Numpad0: 320,
  Numpad1: 321,
  Numpad2: 322,
  Numpad3: 323,
  Numpad4: 324,
  Numpad5: 325,
  Numpad6: 326,
  Numpad7: 327,
  Numpad8: 328,
  Numpad9: 329,
  NumpadDecimal: 330,
  NumpadDivide: 331,
  NumpadMultiply: 332,
  NumpadSubtract: 333,
  NumpadAdd: 334,
  NumpadEnter: 335,
  NumpadEqual: 336,
  ShiftLeft: 340,
  ControlLeft: 341,
  AltLeft: 342,
  MetaLeft: 343,
  OSLeft: 343,
  ShiftRight: 344,
  ControlRight: 345,
  AltRight: 346,
  MetaRight: 347,
  OSRight: 347,
  ContextMenu: 348,
};

const KEY_FALLBACK_TO_RIVE = {
  " ": 32,
  Spacebar: 32,
  "'": 39,
  '"': 39,
  ",": 44,
  "<": 44,
  "-": 45,
  _: 45,
  ".": 46,
  ">": 46,
  "/": 47,
  "?": 47,
  ")": 48,
  "!": 49,
  "@": 50,
  "#": 51,
  $: 52,
  "%": 53,
  "^": 54,
  "&": 55,
  "*": 56,
  "(": 57,
  ";": 59,
  ":": 59,
  "=": 61,
  "+": 61,
  "[": 91,
  "{": 91,
  "\\": 92,
  "|": 92,
  "]": 93,
  "}": 93,
  "`": 96,
  "~": 96,
  Escape: 256,
  Esc: 256,
  Enter: 257,
  Tab: 258,
  Backspace: 259,
  Insert: 260,
  Delete: 261,
  Del: 261,
  ArrowRight: 262,
  Right: 262,
  ArrowLeft: 263,
  Left: 263,
  ArrowDown: 264,
  Down: 264,
  ArrowUp: 265,
  Up: 265,
  PageUp: 266,
  PageDown: 267,
  Home: 268,
  End: 269,
  CapsLock: 280,
  ScrollLock: 281,
  NumLock: 282,
  PrintScreen: 283,
  Pause: 284,
  ContextMenu: 348,
};

for (let i = 1; i <= 25; i++) {
  CODE_TO_RIVE_KEY["F" + i] = 289 + i;
  KEY_FALLBACK_TO_RIVE["F" + i] = 289 + i;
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
