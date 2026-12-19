import * as jsBridge from "../_build/js/release/build/bridge/bridge.js";
import wasmSource from "../_build/wasm-gc/bridge.wasm.js";
import { MAX_FILE_BYTES } from "./asset.mjs";
import { createWasmBridge, releaseHandle } from "./wasm-bridge.mjs";
import { attachStore, ImageStore } from "./images.mjs";

function decodeBase64(text) {
  if (typeof Buffer === "function") {
    return new Uint8Array(Buffer.from(text, "base64"));
  }
  const binary = atob(text);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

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
let selected;
if (wanted === "js") {
  selected = { backend: "js", api: jsBridge };
} else if (wanted === "wasm-gc") {
  try {
    selected = {
      backend: "wasm-gc",
      api: await createWasmBridge(decodeBase64(wasmSource)),
    };
  } catch (error) {
    throw new Error(`Wasm-GC backend is unavailable: ${error.message}`, {
      cause: error,
    });
  }
} else {
  try {
    selected = {
      backend: "wasm-gc",
      api: await createWasmBridge(decodeBase64(wasmSource)),
    };
  } catch {
    selected = { backend: "js", api: jsBridge };
  }
}
export const backend = selected.backend;
const {
  advanceRive,
  assetBytesRive,
  clearFocusRive,
  componentPropRive,
  currentRive,
  describeRive,
  eventsRive,
  fireComponentTriggerRive,
  fireNestedTriggerRive,
  focusBoundsRive,
  focusNextRive,
  focusPreviousRive,
  focusSemanticRive,
  focusTargetRive,
  fontBytesRive,
  frameRive,
  hasFocusNodesRive,
  hasFocusRive,
  inputRive,
  inputsRive,
  keyInputWithSystemRive,
  loadRive,
  nestedInputRive,
  pointerDownRive,
  pointerExitRive,
  pointerMoveRive,
  pointerRive,
  pointerUpRive,
  resetViewModelRive,
  scrollRive,
  selectRive,
  semanticActionRive,
  semanticNodesRive,
  setJoystickRive,
  setNestedInputRive,
  setTextRunByIdRive,
  setTextRunRive,
  submitGamepadsRive,
  takeEventsRive,
  textInputRive,
  textRunRive,
  textRunsByIdsRive,
  vmGetRive,
  vmListInsertRive,
  vmListLengthRive,
  vmListRemoveRive,
  vmListSwapRive,
  vmPropertiesRive,
  vmSetArtboardRive,
  vmSetBooleanRive,
  vmSetColorRive,
  vmSetEnumNameRive,
  vmSetEnumRive,
  vmSetImageRive,
  vmSetNumberRive,
  vmSetStringRive,
  vmTriggerRive,
} = selected.api;

function decodeResult(text) {
  const result = JSON.parse(text);
  if (result.error) throw Error(result.error);
  return result;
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
    this.#handle = loadRive(bytes);
    this.info = decodeResult(describeRive(this.#handle));
    this.images = new ImageStore(
      this.info.assets ?? [],
      (id) => assetBytesRive(this.#handle, id),
      options?.images,
    );
    if (typeof options?.onImageReady === "function") {
      this.images.onUpdate(options.onImageReady);
    }
  }
  select(board = 0, clip = -1, machine = -1) {
    const error = selectRive(this.#handle, board, clip, machine);
    if (error) throw Error(error);
    this.board = this.info.boards[board];
    this.machine = this.board.machines[machine];
  }
  advance(seconds) {
    const error = advanceRive(this.#handle, seconds);
    if (error) throw Error(error);
  }
  inputs() {
    return decodeResult(inputsRive(this.#handle));
  }
  picture(seconds, seek = false) {
    const result = seconds === undefined
      ? decodeResult(currentRive(this.#handle))
      : decodeResult(frameRive(this.#handle, seconds, seek));
    return attachStore(result, this.images);
  }
  pointer(target, event) {
    return !!pointerRive(this.#handle, target, event);
  }
  pointerDown(x, y, button = 0) {
    return !!pointerDownRive(this.#handle, x, y, button);
  }
  pointerUp(x, y, button = 0) {
    return !!pointerUpRive(this.#handle, x, y, button);
  }
  pointerMove(x, y) {
    return !!pointerMoveRive(this.#handle, x, y);
  }
  pointerExit(x, y) {
    return !!pointerExitRive(this.#handle, x, y);
  }
  semanticNodes() {
    return decodeResult(semanticNodesRive(this.#handle));
  }
  semanticAction(key, action) {
    if (typeof key !== "string" || typeof action !== "string") return false;
    return !!semanticActionRive(this.#handle, key, action);
  }
  focusSemantic(key) {
    if (typeof key !== "string") return false;
    return !!focusSemanticRive(this.#handle, key);
  }
  focusNext() {
    return !!focusNextRive(this.#handle);
  }
  focusPrevious() {
    return !!focusPreviousRive(this.#handle);
  }
  clearFocus() {
    clearFocusRive(this.#handle);
  }
  hasFocus() {
    return !!hasFocusRive(this.#handle);
  }
  hasFocusNodes() {
    return !!hasFocusNodesRive(this.#handle);
  }
  focusTarget(target, path = "") {
    if (!Number.isInteger(target) || target < 0 || target > 0x7fffffff) {
      return false;
    }
    if (typeof path !== "string") {
      return false;
    }
    return !!focusTargetRive(this.#handle, target, path);
  }
  focusBounds() {
    return decodeResult(focusBoundsRive(this.#handle)).bounds;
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
    return !!keyInputWithSystemRive(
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
    return !!textInputRive(this.#handle, text);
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
    return !!scrollRive(this.#handle, x, y, dx, dy);
  }
  submitGamepadsFromBuffer(data) {
    if (!(data instanceof Uint8Array) || data.byteLength < 4 || data.byteLength > 65536) {
      return false;
    }
    return !!submitGamepadsRive(this.#handle, data);
  }
  events() {
    return decodeResult(eventsRive(this.#handle));
  }
  takeEvents() {
    return decodeResult(takeEventsRive(this.#handle));
  }
  input(index, value) {
    const error = inputRive(this.#handle, index, value);
    if (error) throw Error(error);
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
    const result = decodeResult(nestedInputRive(this.#handle, path, name));
    return result.value;
  }
  setNestedInput(path, name, value) {
    const error = setNestedInputRive(this.#handle, path, name, value);
    if (error) throw Error(error);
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
    return !!setJoystickRive(this.#handle, id, x, y, path);
  }
  fireNestedTrigger(path, name) {
    const error = fireNestedTriggerRive(this.#handle, path, name);
    if (error) throw Error(error);
  }
  fireComponentTrigger(name, path = "") {
    if (typeof name !== "string" || typeof path !== "string") {
      throw TypeError("name and path must be strings");
    }
    const error = fireComponentTriggerRive(this.#handle, name, path);
    if (error) throw Error(error);
  }
  vmProperties(path = "") {
    return decodeResult(vmPropertiesRive(this.#handle, path));
  }
  vmGet(path) {
    return decodeResult(vmGetRive(this.#handle, path)).value;
  }
  vmSetNumber(path, value) {
    const error = vmSetNumberRive(this.#handle, path, value);
    if (error) throw Error(error);
  }
  vmSetString(path, value) {
    const error = vmSetStringRive(this.#handle, path, value);
    if (error) throw Error(error);
  }
  vmSetBoolean(path, value) {
    const error = vmSetBooleanRive(this.#handle, path, !!value);
    if (error) throw Error(error);
  }
  vmSetColor(path, argb) {
    const error = vmSetColorRive(this.#handle, path, argb >>> 0);
    if (error) throw Error(error);
  }
  vmSetEnum(path, indexOrName) {
    const error =
      typeof indexOrName === "string"
        ? vmSetEnumNameRive(this.#handle, path, indexOrName)
        : vmSetEnumRive(this.#handle, path, indexOrName);
    if (error) throw Error(error);
  }
  vmSetArtboard(path, index) {
    const error = vmSetArtboardRive(
      this.#handle,
      path,
      requireInt32(index, "index"),
    );
    if (error) throw Error(error);
  }
  vmSetImage(path, index) {
    if (typeof path !== "string") throw TypeError("path must be a string");
    if (index !== null && requireInt32(index, "index") < 0) {
      throw RangeError("index must be a non-negative integer or null");
    }
    const error = vmSetImageRive(this.#handle, path, index ?? -1);
    if (error) throw Error(error);
  }
  vmTrigger(path) {
    const error = vmTriggerRive(this.#handle, path);
    if (error) throw Error(error);
  }
  vmListLength(path) {
    return decodeResult(vmListLengthRive(this.#handle, path)).length;
  }
  vmListInsert(path, index, model, instance = "") {
    return decodeResult(
      vmListInsertRive(
        this.#handle,
        path,
        requireInt32(index, "index"),
        model,
        instance,
      ),
    ).ok;
  }
  vmListRemove(path, index) {
    return decodeResult(
      vmListRemoveRive(this.#handle, path, requireInt32(index, "index")),
    ).ok;
  }
  vmListSwap(path, first, second) {
    return decodeResult(
      vmListSwapRive(
        this.#handle,
        path,
        requireInt32(first, "first"),
        requireInt32(second, "second"),
      ),
    ).ok;
  }
  resetViewModel({ name = "", blank = false } = {}) {
    const error = resetViewModelRive(this.#handle, name, !!blank);
    if (error) throw Error(error);
  }
  componentProp(name, property, path = "") {
    return decodeResult(componentPropRive(this.#handle, name, property, path)).value;
  }
  fontBytes(index) {
    return fontBytesRive(this.#handle, index);
  }
  textRun(name, path = []) {
    const encoded = encodeNestedPath(path);
    const res = decodeResult(textRunRive(this.#handle, name, encoded));
    return res.found ? res.value : null;
  }
  setTextRun(name, value, path = []) {
    const encoded = encodeNestedPath(path);
    return !!setTextRunRive(this.#handle, name, String(value), encoded);
  }
  setTextRunById(id, value) {
    return !!setTextRunByIdRive(this.#handle, id, String(value));
  }
  textRunsByIds(ids) {
    if (!Array.isArray(ids) || ids.length === 0) return [];
    return decodeResult(textRunsByIdsRive(this.#handle, JSON.stringify(ids)));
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
