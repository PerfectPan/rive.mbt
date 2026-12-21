import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

export function verifyTemplate(load) {
  const m = new Movie(load("string_template.riv"));
  try {
    m.select(0);
    const result = () => {
      m.picture(0);
      return m.componentProp("result", 246);
    };
    assert.equal(result(), "Ana got 7 right");
    assert.ok(!m.board.warnings.includes("DataConverter"));
    m.vmSetNumber("numerical_score", 8.6);
    assert.equal(result(), "Ana got 9 right");
    m.vmSetString("player", "Bo");
    assert.equal(result(), "Bo got 9 right");
    m.vmSetString("message", "{1} has {} points");
    assert.equal(result(), "Bo has 8.6 points");

    m.vmSetString("player", "潘🎨");
    m.vmSetString("message", String.raw`\{player}: {player} {0:%.1f} / {missing}`);
    assert.equal(result(), "{player}: 潘🎨 8.6 / ");
    m.vmSetNumber("numerical_score", 2.5);
    m.vmSetString("message", "{0:%d}|{0:%.0f}|{0:%#06X}");
    assert.equal(result(), "3|2|0X0003");
    m.resetViewModel();
    assert.equal(result(), "Ana got 7 right");
  } finally {
    m.dispose();
  }
}
