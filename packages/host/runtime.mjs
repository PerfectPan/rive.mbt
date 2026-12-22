import * as jsBridge from "../../_build/js/release/build/bridge/bridge.js";
import wasmSource from "../../_build/wasm-gc/bridge.wasm.js";
import { decodeBase64, MAX_FILE_BYTES } from "./asset.mjs";
import { createWasmBridge, releaseHandle } from "./wasm-bridge.mjs";
import { attachStore, ImageStore } from "./images.mjs";

function requestedBackend() {
  const env = globalThis.process?.env?.RIVE_BACKEND;
  if (typeof env === "string" && env.length > 0) return env;
  const search = globalThis.location?.search;
  if (typeof search === "string" && search.length > 0) {
    return new URLSearchParams(search).get("backend") ?? "";
  }
  return "";
}

const requested = requestedBackend();
if (!["", "js", "wasm-gc", "auto"].includes(requested)) {
  throw Error(`Unknown backend: ${requested}`);
}
const wanted = requested || "auto";
let selected = { backend: "js", api: jsBridge };
if (wanted !== "js") {
  try {
    selected = { backend: "wasm-gc", api: await createWasmBridge(decodeBase64(wasmSource)) };
  } catch (error) {
    if (wanted === "wasm-gc") {
      throw new Error(`Wasm-GC backend is unavailable: ${error.message}`, { cause: error });
    }
  }
}
export const backend = selected.backend;
const api = selected.api;

function decodeResult(text) {
  const result = JSON.parse(text);
  if (result.error) throw Error(result.error);
  return result;
}

// Both bridges report a failed call as a string instead of throwing.
function checked(error) {
  if (error) throw Error(error);
}

function requireInt32(value, label) {
  if (
    typeof value !== "number" ||
    !Number.isInteger(value) ||
    value < -2147483648 ||
    value > 2147483647
  ) {
    throw RangeError(`${label} must be a 32-bit integer`);
  }
  return value;
}

// A timeline can be reused at different speeds in different states.
export function seekSeconds(track, rate, frame) {
  if (!rate || !track || track.start_frame === track.end_frame) return null;
  const t = Math.min(Math.max(frame, track.start_frame), track.end_frame);
  const distance = rate < 0 ? track.end_frame - t : t - track.start_frame;
  return distance / (track.fps * Math.abs(rate));
}

// Matches TextInput::systemModifier() in src/text/text_input.cpp:
// Ctrl (2) on Windows, Meta (8) everywhere else. Browsers report
// navigator.platform ("Win32"); Node falls back to process.platform ("win32").
function hostSystemModifier() {
  const platform = globalThis.navigator?.platform;
  if (typeof platform === "string" && platform.length > 0) {
    return platform.indexOf("Win") > -1 ? 2 : 8;
  }
  return globalThis.process?.platform === "win32" ? 2 : 8;
}

export { MAX_FILE_BYTES };

export class Movie {
  #handle;
  constructor(bytes, options = {}) {
    if (!(bytes instanceof Uint8Array) || bytes.byteLength > MAX_FILE_BYTES) {
      throw Error("请选择 16 MiB 以内的 .riv 文件");
    }
    this.#handle = api.loadRive(bytes);
    this.info = decodeResult(api.describeRive(this.#handle));
    this.images = new ImageStore(
      this.info.assets ?? [],
      (id) => api.assetBytesRive(this.#handle, id),
      options?.images,
    );
    if (typeof options?.onImageReady === "function") {
      this.images.onUpdate(options.onImageReady);
    }
  }
  select(board = 0, clip = -1, machine = -1) {
    checked(api.selectRive(this.#handle, board, clip, machine));
    this.board = this.info.boards[board];
    this.machine = this.board.machines[machine];
  }
  selectStatic(board = 0) {
    checked(api.selectStaticRive(this.#handle, board));
    this.board = this.info.boards[board];
    this.machine = undefined;
  }
  advance(seconds) {
    checked(api.advanceRive(this.#handle, seconds));
  }
  inputs() {
    return decodeResult(api.inputsRive(this.#handle));
  }
  picture(seconds, seek = false) {
    const result = seconds === undefined
      ? decodeResult(api.currentRive(this.#handle))
      : decodeResult(api.frameRive(this.#handle, seconds, seek));
    return attachStore(result, this.images);
  }
  pointer(target, event) {
    return !!api.pointerRive(this.#handle, target, event);
  }
  pointerDown(x, y, button = 0) {
    return !!api.pointerDownRive(this.#handle, x, y, button);
  }
  pointerUp(x, y, button = 0) {
    return !!api.pointerUpRive(this.#handle, x, y, button);
  }
  pointerMove(x, y) {
    return !!api.pointerMoveRive(this.#handle, x, y);
  }
  pointerExit(x, y) {
    return !!api.pointerExitRive(this.#handle, x, y);
  }
  semanticNodes() {
    return decodeResult(api.semanticNodesRive(this.#handle));
  }
  semanticAction(key, action) {
    if (typeof key !== "string" || typeof action !== "string") return false;
    return !!api.semanticActionRive(this.#handle, key, action);
  }
  focusSemantic(key) {
    if (typeof key !== "string") return false;
    return !!api.focusSemanticRive(this.#handle, key);
  }
  focusNext() {
    return !!api.focusNextRive(this.#handle);
  }
  focusPrevious() {
    return !!api.focusPreviousRive(this.#handle);
  }
  clearFocus() {
    api.clearFocusRive(this.#handle);
  }
  hasFocus() {
    return !!api.hasFocusRive(this.#handle);
  }
  hasFocusNodes() {
    return !!api.hasFocusNodesRive(this.#handle);
  }
  focusTarget(target, path = "") {
    if (!Number.isInteger(target) || target < 0 || target > 0x7fffffff) {
      return false;
    }
    if (typeof path !== "string") {
      return false;
    }
    return !!api.focusTargetRive(this.#handle, target, path);
  }
  focusBounds() {
    return decodeResult(api.focusBoundsRive(this.#handle)).bounds;
  }
  keyInput(key, modifiers = 0, isDown = true, repeat = false) {
    if (!Number.isInteger(key) || key <= 0 || key > 0xffff) {
      return false;
    }
    if (!Number.isInteger(modifiers) || modifiers < 0 || modifiers > 15) {
      return false;
    }
    if (typeof isDown !== "boolean" || typeof repeat !== "boolean") {
      return false;
    }
    return !!api.keyInputWithSystemRive(
      this.#handle,
      key,
      modifiers,
      isDown,
      repeat,
      hostSystemModifier(),
    );
  }
  textInput(text) {
    if (typeof text !== "string") return false;
    return !!api.textInputRive(this.#handle, text);
  }
  scroll(x, y, dx, dy) {
    if (
      !Number.isFinite(x) ||
      !Number.isFinite(y) ||
      !Number.isFinite(dx) ||
      !Number.isFinite(dy)
    ) {
      return false;
    }
    return !!api.scrollRive(this.#handle, x, y, dx, dy);
  }
  submitGamepadsFromBuffer(data) {
    if (!(data instanceof Uint8Array) || data.byteLength < 4 || data.byteLength > 65536) {
      return false;
    }
    return !!api.submitGamepadsRive(this.#handle, data);
  }
  events() {
    return decodeResult(api.eventsRive(this.#handle));
  }
  takeEvents() {
    return decodeResult(api.takeEventsRive(this.#handle));
  }
  input(index, value) {
    checked(api.inputRive(this.#handle, index, value));
  }
  setImage(id, source) {
    this.images.set(id, source);
  }
  ready() {
    return this.images.ready();
  }
  onImageUpdate(fn) {
    return this.images.onUpdate(fn);
  }
  imageIssues() {
    return this.images.issues();
  }
  dispose() {
    this.images.dispose();
    releaseHandle(this.#handle);
  }
  nestedInput(path, name) {
    return decodeResult(api.nestedInputRive(this.#handle, path, name)).value;
  }
  setNestedInput(path, name, value) {
    checked(api.setNestedInputRive(this.#handle, path, name, value));
  }
  setJoystick(id, x, y, path = "") {
    if (!Number.isInteger(id) || id < 0 || id > 0x7fffffff) {
      return false;
    }
    if (
      typeof x !== "number" ||
      !Number.isFinite(Math.fround(x)) ||
      typeof y !== "number" ||
      !Number.isFinite(Math.fround(y))
    ) {
      return false;
    }
    if (typeof path !== "string") {
      return false;
    }
    return !!api.setJoystickRive(this.#handle, id, x, y, path);
  }
  fireNestedTrigger(path, name) {
    checked(api.fireNestedTriggerRive(this.#handle, path, name));
  }
  fireComponentTrigger(name, path = "") {
    if (typeof name !== "string" || typeof path !== "string") {
      throw TypeError("name and path must be strings");
    }
    checked(api.fireComponentTriggerRive(this.#handle, name, path));
  }
  vmProperties(path = "") {
    return decodeResult(api.vmPropertiesRive(this.#handle, path));
  }
  vmGet(path) {
    return decodeResult(api.vmGetRive(this.#handle, path)).value;
  }
  vmSetNumber(path, value) {
    checked(api.vmSetNumberRive(this.#handle, path, value));
  }
  vmSetString(path, value) {
    checked(api.vmSetStringRive(this.#handle, path, value));
  }
  vmSetBoolean(path, value) {
    checked(api.vmSetBooleanRive(this.#handle, path, !!value));
  }
  vmSetColor(path, argb) {
    checked(api.vmSetColorRive(this.#handle, path, argb >>> 0));
  }
  vmSetEnum(path, indexOrName) {
    checked(typeof indexOrName === "string"
      ? api.vmSetEnumNameRive(this.#handle, path, indexOrName)
      : api.vmSetEnumRive(this.#handle, path, indexOrName));
  }
  vmSetArtboard(path, index) {
    checked(api.vmSetArtboardRive(this.#handle, path, requireInt32(index, "index")));
  }
  vmSetImage(path, index) {
    if (typeof path !== "string") throw TypeError("path must be a string");
    if (index !== null && requireInt32(index, "index") < 0) {
      throw RangeError("index must be a non-negative integer or null");
    }
    checked(api.vmSetImageRive(this.#handle, path, index ?? -1));
  }
  vmTrigger(path) {
    checked(api.vmTriggerRive(this.#handle, path));
  }
  vmListLength(path) {
    return decodeResult(api.vmListLengthRive(this.#handle, path)).length;
  }
  vmListInsert(path, index, model, instance = "") {
    return decodeResult(
      api.vmListInsertRive(this.#handle, path, requireInt32(index, "index"), model, instance),
    ).ok;
  }
  vmListRemove(path, index) {
    return decodeResult(api.vmListRemoveRive(this.#handle, path, requireInt32(index, "index"))).ok;
  }
  vmListSwap(path, first, second) {
    return decodeResult(api.vmListSwapRive(
      this.#handle, path, requireInt32(first, "first"), requireInt32(second, "second"),
    )).ok;
  }
  resetViewModel({ name = "", blank = false } = {}) {
    checked(api.resetViewModelRive(this.#handle, name, !!blank));
  }
  componentProp(name, property, path = "") {
    return decodeResult(api.componentPropRive(this.#handle, name, property, path)).value;
  }
  fontBytes(index) {
    return api.fontBytesRive(this.#handle, index);
  }
  textRun(name, path = []) {
    const encoded = encodeNestedPath(path);
    const res = decodeResult(api.textRunRive(this.#handle, name, encoded));
    return res.found ? res.value : null;
  }
  setTextRun(name, value, path = []) {
    const encoded = encodeNestedPath(path);
    return !!api.setTextRunRive(this.#handle, name, String(value), encoded);
  }
  setTextRunById(id, value) {
    return !!api.setTextRunByIdRive(this.#handle, id, String(value));
  }
  textRunsByIds(ids) {
    if (!Array.isArray(ids) || ids.length === 0) return [];
    return decodeResult(api.textRunsByIdsRive(this.#handle, JSON.stringify(ids)));
  }
}

function encodeNestedPath(path) {
  if (!path) return "";
  if (Array.isArray(path)) return path.length ? JSON.stringify(path) : "";
  if (typeof path === "string") {
    const parts = path.split("/").filter(Boolean);
    return parts.length ? JSON.stringify(parts) : "";
  }
  return "";
}
