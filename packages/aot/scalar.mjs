// Why: scalar view-model controls are optional support code. Keep this helper
// out of the core prelude unless a module exposes a color or number property.
export function applyScalar(pose, state) {
  if (state.color) {
    for (const slot of state.color.targets) pose[slot] = state.color.value;
  }
  if (state.number?.solo) {
    const { slot, ids } = state.number.solo;
    const value = state.number.value;
    if (Number.isInteger(value) && value >= 0 && value < ids.length) {
      pose[slot] = ids[value];
    }
  }
}

export function scalarControls(state) {
  return check => ({
    vmGet(name) {
      check();
      if (state.color && name === state.color.path) return state.color.value;
      if (state.number && name === state.number.path) return state.number.value;
      return null;
    },
    vmSetColor(name, value) {
      check();
      if (!state.color || name !== state.color.path ||
        typeof value !== "number" || !Number.isInteger(value) ||
        value < 0 || value > 0xffffffff) {
        throw RangeError("unknown color property or value");
      }
      state.color.value = value >>> 0;
    },
    vmSetNumber(name, value) {
      check();
      const item = state.number;
      if (!item || name !== item.path || typeof value !== "number") {
        throw RangeError("unknown number property or value");
      }
      if (item.options !== undefined) {
        if (!Number.isInteger(value) || value < 0 || value > 2147483647) {
          throw RangeError("invalid Solo number value");
        }
        item.value = value === 0 ? 0 : value;
      } else {
        if (!Number.isFinite(value) || !Number.isFinite(Math.fround(value))) {
          throw RangeError("invalid number value");
        }
        item.value = value === 0 ? 0 : value;
      }
    },
  });
}
