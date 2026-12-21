import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";

// Upstream negative & sibling positive cases from file_test.cpp:
// - "file with bad blend mode fails to load" (solar-system.riv, Sun Shape 23=5)
// - "file can be read" (two_artboards.riv: 2 artboards "Two" and "One")
// - "artboards can be counted..." / "long name..." (dependency_test.riv, long_name.riv)
export async function verify(load) {
  // 1) solar-system.riv must be rejected as malformed (bad Drawable blendMode 23=5)
  {
    const bytes = load("solar-system.riv");
    assert.throws(
      () => new Movie(bytes),
      /blend mode/i,
      "solar-system.riv (bad blendMode 23=5) must fail to load",
    );
  }

  // 2) two_artboards.riv: 2 artboards named "Two" and "One", selectable with distinct draws and official pixel match
  {
    const bytes = load("two_artboards.riv");
    const m = new Movie(bytes);
    assert.equal(m.info.boards.length, 2);
    assert.equal(m.info.boards[0].name, "Two");
    assert.equal(m.info.boards[1].name, "One");
    m.select(0);
    const picTwo = m.picture();
    m.select(1);
    const picOne = m.picture();
    assert.ok(picTwo.draws.length > 0 && picOne.draws.length > 0);
    assert.notDeepEqual(picTwo.draws, picOne.draws, "Two and One artboards should render distinct frames");
    m.dispose();

    for (const board of [0, 1]) {
      const res = await compare(bytes, { board, steps: [{}] });
      for (const s of res) {
        assert.ok(s.mean < 0.12 && s.fraction < 0.003, JSON.stringify({ file: "two_artboards.riv", board, ...s }));
      }
    }
  }

  // 3) dependency_test.riv & long_name.riv (sibling file_test.cpp positive cases)
  {
    const depBytes = load("dependency_test.riv");
    const m = new Movie(depBytes);
    assert.equal(m.info.boards.length, 1);
    assert.equal(m.info.boards[0].name, "Blue");
    m.dispose();
    const depRes = await compare(depBytes, { steps: [{}] });
    assert.ok(depRes[0].mean < 0.12 && depRes[0].fraction < 0.003, JSON.stringify(depRes[0]));

    const longBytes = load("long_name.riv");
    const lm = new Movie(longBytes);
    assert.equal(lm.info.boards.length, 1);
    assert.equal(lm.info.boards[0].components, 7);
    lm.dispose();
  }
}
