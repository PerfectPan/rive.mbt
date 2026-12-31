// Why: Boolean controls are optional support code. Keep this helper out of
// the core prelude unless a module exposes a Boolean property.
export function booleanControls(path, state) {
  return check => ({
    vmGet(name) {
      check();
      return name === path ? state.value : null;
    },
    vmSetBoolean(name, value) {
      check();
      if (name !== path || typeof value !== "boolean") {
        throw RangeError("unknown boolean property or value");
      }
      state.value = value;
    },
  });
}
