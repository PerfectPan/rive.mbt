// Ported upstream LayoutComponent runtime assertions from
// rive-runtime/tests/unit_tests/runtime/layout_test.cpp (lines 18-138),
// plus pixel verification against the pinned official renderer.

import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare } from "../reference.mjs";

const PIXEL_MEAN_LIMIT = 0.12;
const PIXEL_FRACTION_LIMIT = 0.003;

function assertPixels(name, samples) {
  for (const [i, s] of samples.entries()) {
    assert.ok(
      s.mean < PIXEL_MEAN_LIMIT && s.fraction < PIXEL_FRACTION_LIMIT,
      `${name} frame ${i} pixel diff exceeded threshold: mean=${s.mean.toFixed(6)}, fraction=${s.fraction.toFixed(6)}`,
    );
  }
}

function findLayoutBox(picture, name) {
  const layouts = picture.layouts ?? [];
  const box = layouts.find((entry) => entry.name === name);
  assert.ok(box, `Expected layout box "${name}" in picture.layouts (got ${layouts.length} entries)`);
  return box;
}

function assertBoxPos(box, expectedX, expectedY, tol = 0.01) {
  assert.ok(
    Math.abs(box.x - expectedX) <= tol && Math.abs(box.y - expectedY) <= tol,
    `Expected "${box.name}" at (${expectedX}, ${expectedY}), got (${box.x}, ${box.y})`,
  );
}

export async function verify(load) {
  // 1. LayoutComponent FlexDirection row (layout_test.cpp:18-48)
  {
    const bytes = load("layout/layout_horizontal.riv");
    const movie = new Movie(bytes);
    movie.select(0);
    const pic = movie.picture(0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent1"), 0, 0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent2"), 100, 0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent3"), 200, 0);
    assertPixels("layout_horizontal", await compare(bytes));
  }

  // 2. LayoutComponent FlexDirection column (layout_test.cpp:50-76)
  {
    const bytes = load("layout/layout_vertical.riv");
    const movie = new Movie(bytes);
    movie.select(0);
    const pic = movie.picture(0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent1"), 0, 0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent2"), 0, 100);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent3"), 0, 200);
    assertPixels("layout_vertical", await compare(bytes));
  }

  // 3. LayoutComponent FlexDirection row with gap (layout_test.cpp:78-104)
  {
    const bytes = load("layout/layout_horizontal_gaps.riv");
    const movie = new Movie(bytes);
    movie.select(0);
    const pic = movie.picture(0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent1"), 0, 0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent2"), 110, 0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent3"), 220, 0);
    assertPixels("layout_horizontal_gaps", await compare(bytes));
  }

  // 4. LayoutComponent FlexDirection row with wrap (layout_test.cpp:106-120)
  {
    const bytes = load("layout/layout_horizontal_wrap.riv");
    const movie = new Movie(bytes);
    movie.select(0);
    const pic = movie.picture(0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent6"), 0, 100);
    assertPixels("layout_horizontal_wrap", await compare(bytes));
  }

  // 5. LayoutComponent Center using alignItems and justifyContent (layout_test.cpp:122-138)
  {
    const bytes = load("layout/layout_center.riv");
    const movie = new Movie(bytes);
    movie.select(0);
    const pic = movie.picture(0);
    assertBoxPos(findLayoutBox(pic, "LayoutComponent1"), 200, 200);
    assertPixels("layout_center", await compare(bytes));
  }

  // 6. Real multi-level nested layout grid (layoutstest_8-planets-grid.riv)
  // Must load, select and render without tripping the nested instance budget,
  // while keeping malicious exponential DAGs bounded.
  {
    const bytes = load("layoutstest_8-planets-grid.riv");
    const movie = new Movie(bytes);
    assert.ok(movie.info.boards.length >= 1);
    movie.select(0);
    const p0 = movie.picture(0);
    assert.ok(p0.draws.length > 0, "Expected draws for layoutstest_8-planets-grid.riv");
    assert.ok(p0.layouts.length > 0, "Expected layout boxes for layoutstest_8-planets-grid.riv");
    assert.deepEqual(movie.picture().layouts, p0.layouts);
  }
}
