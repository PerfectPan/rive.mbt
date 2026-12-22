// Adapts the Wasm-GC bridge exports to the function names and argument types
// of the shared exports in rive/bridge/exports.mbt. Handles are opaque objects
// mapped to table indices; the module table owns the players, and the
// FinalizationRegistry releases an index once its handle is collected.
// Maps a handle to the cleanup that releases its table slot. The finalizer
// uses the same slot release; internal tools may release eagerly.
const releasers = new WeakMap();

export function releaseHandle(handle) {
  const release = releasers.get(handle);
  if (!release) return;
  releasers.delete(handle);
  release();
}

export async function createWasmBridge(bytes) {
  const module = await WebAssembly.compile(bytes, {
    builtins: ["js-string"],
    importedStringConstants: "_",
  });
  const instance = await WebAssembly.instantiate(module, {});
  const e = instance.exports;
  const memory = e.memory;
  const ids = new WeakMap();
  const registry = new FinalizationRegistry((id) => {
    e.releaseRive(id);
  });
  const idOf = (handle) =>
    handle !== null && typeof handle === "object" ? ids.get(handle) ?? 0 : 0;
  const call = (name) => (handle, ...args) => e[name](idOf(handle), ...args);
  const flag = (name) => (handle, ...args) => !!e[name](idOf(handle), ...args);

  function staged(len) {
    if (len <= 0) return new Uint8Array(0);
    // Why: growing the staging area replaces memory.buffer, so read the view
    // after the call that grew it and copy before the next call overwrites it.
    const offset = e.stagedRive();
    return new Uint8Array(memory.buffer, offset, len).slice();
  }

  function loadRive(data) {
    const source = data instanceof Uint8Array ? data : new Uint8Array(data);
    const offset = e.reserveRive(source.byteLength);
    const handle = {};
    if (offset < 0) {
      // A growth failure has no handle to describe. Index 0 behaves like a
      // handle whose document failed to load.
      ids.set(handle, 0);
      return handle;
    }
    new Uint8Array(memory.buffer, offset, source.byteLength).set(source);
    const id = e.loadRive();
    ids.set(handle, id);
    releasers.set(handle, () => {
      registry.unregister(handle);
      ids.delete(handle);
      e.releaseRive(id);
    });
    registry.register(handle, id, handle);
    return handle;
  }

  function bytesOut(name) {
    return (handle, index) => staged(e[name](idOf(handle), index));
  }

  function submitGamepadsRive(handle, data) {
    const source = data instanceof Uint8Array ? data : new Uint8Array(data);
    const offset = e.reserveRive(source.byteLength);
    if (offset < 0) return false;
    new Uint8Array(memory.buffer, offset, source.byteLength).set(source);
    return !!e.submitGamepadsRive(idOf(handle), source.byteLength);
  }

  const api = { backend: "wasm-gc", loadRive };
  const addCalls = (...names) => {
    for (const name of names) api[name] = call(name);
  };
  const addFlags = (...names) => {
    for (const name of names) api[name] = flag(name);
  };
  addCalls(
    "describeRive", "selectRive", "selectStaticRive", "advanceRive", "inputsRive",
    "frameRive", "inputRive",
  );
  addFlags("pointerRive");
  api.assetBytesRive = bytesOut("assetBytesRive");
  addCalls("currentRive", "eventsRive", "takeEventsRive");
  addFlags("pointerDownRive", "pointerUpRive", "pointerMoveRive", "pointerExitRive", "scrollRive");
  addCalls(
    "nestedInputRive", "setNestedInputRive", "fireNestedTriggerRive",
    "fireComponentTriggerRive",
  );
  api.fontBytesRive = bytesOut("fontBytesRive");
  addCalls("textRunRive");
  addFlags("setTextRunRive", "setTextRunByIdRive");
  addCalls(
    "textRunsByIdsRive", "vmPropertiesRive", "vmGetRive", "vmSetImageRive",
    "vmSetNumberRive", "vmSetStringRive", "vmSetBooleanRive", "vmSetColorRive",
    "vmSetEnumRive", "vmSetEnumNameRive", "vmSetArtboardRive", "vmTriggerRive",
    "vmListLengthRive", "vmListInsertRive", "vmListRemoveRive", "vmListSwapRive",
    "resetViewModelRive", "componentPropRive", "semanticNodesRive",
  );
  addFlags("semanticActionRive", "focusSemanticRive", "focusNextRive", "focusPreviousRive");
  addCalls("clearFocusRive");
  addFlags("hasFocusRive", "hasFocusNodesRive", "focusTargetRive");
  addCalls("focusBoundsRive");
  addFlags("keyInputRive", "keyInputWithSystemRive", "textInputRive", "setJoystickRive");
  api.submitGamepadsRive = submitGamepadsRive;
  return api;
}
