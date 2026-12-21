// Adapted from rive-app/rive-runtime tests/unit_tests/runtime
// follow_path_constraint_test.cpp, "Text follow path modifier" (MIT). The
// original assertions and license are in the pinned external checkout.
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

// World-space lengths from the default instance of the reference runtime.
const lengths = [221.64993286, 524.53442383, 221.64996338];

function near(actual, expected, what) {
  for (const [i, value] of actual.entries()) {
    assert.ok(Math.abs(value - expected[i]) < 0.001, `${what} ${i}: ${value} vs ${expected[i]}`);
  }
}

export function verifyShapeLength(load) {
  const m = new Movie(load("text_follow_path_shape_length.riv"));
  try {
    m.select(0, -1, 0);
    const sizes = () => ["size1", "size2", "size3"].map((key) => m.vmGet(key).number);
    const widths = (picture) => Object.fromEntries(
      picture.draws.filter((d) => [32, 41, 57, 121].includes(d.id)).map((d) => [d.id, d.text.width]));
    const settled = (picture) => {
      near(sizes(), lengths, "length");
      // Three texts size to a length and the fourth to a formula over one.
      const text = widths(picture);
      near([text[57], text[41], text[32]], lengths, "text width");
      const portion = m.vmGet("end3").number - m.vmGet("start3").number;
      near([text[121]], [lengths[2] * portion], "trimmed width");
    };
    settled(m.picture(0.1));
    for (let i = 0; i < 10; i++) settled(m.picture(0.016));

    // Reading the frame again and seeking to a time report the same lengths.
    settled(m.picture());
    settled(m.picture(0.1, true));
    assert.ok(Math.abs(m.componentProp("", 781) - lengths[1]) < 0.001);
  } finally {
    m.dispose();
  }
}
