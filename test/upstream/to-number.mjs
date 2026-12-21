import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

// data_binding_test.cpp "Convert to number" sends five custom properties
// through a number converter and a string converter in the same group.
export function verifyToNumber(load) {
  const movie = new Movie(load("data_converter_to_number.riv"));
  try {
    movie.select(0, -1, 0);
    const observed = [];
    for (let step = 0; step <= 76; step++) {
      if (step) movie.picture(0.016);
      const [flag, text, color, option, index, number] = movie.textRunsByIds([13, 20, 27, 34, 41, 48]);
      if (step === 5) assert.equal(number, "16.000002");
      if (step === 42) assert.equal(number, "31.200096");
      const raw = movie.componentProp("color-prop", 836);
      assert.equal(movie.vmGet("col").color, raw, "model color at step " + step);
      assert.equal(color, String(Math.fround(raw | 0)), "converted color at step " + step);
      assert.equal(option, String(movie.componentProp("enum-prop", 872)));
      assert.equal(flag, movie.componentProp("bool-prop", 245) ? "1" : "0");
      assert.equal(index, "0");
      if ([0, 32, 45, 63, 76].includes(step)) {
        observed.push([step, movie.componentProp("string-prop", 246), text, color, option]);
      }
    }
    assert.deepEqual(observed, [
      [0, "123", "123", "-14869219", "0"],
      [32, "1a1a", "1", "-87490304", "2"],
      [45, "1a1a", "1", "-1467937024", "2"],
      [63, "a1a1", "0", "958472512", "4"],
      [76, "a1a1", "0", "958472512", "4"],
    ]);
  } finally {
    movie.dispose();
  }
}
