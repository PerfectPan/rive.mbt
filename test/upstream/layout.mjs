// Ported upstream LayoutComponent runtime assertions from
// rive-runtime/tests/unit_tests/runtime/layout_test.cpp (lines 18-138),
// plus pixel verification against the pinned official renderer.

import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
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

// Why: layout_stack_test.cpp uses exports with unnamed boxes and no painted
// paths. Check their geometry directly, including the overlapping children.
export function verifyStack(load) {
  function select(movie, name) {
    const index = movie.info.boards.findIndex((board) => board.name === name);
    assert.ok(index >= 0, name);
    movie.select(index);
    assert.ok(!movie.board.warnings.includes("LayoutStack"), name);
    return movie.picture(0).layouts.map(({ x, y, width, height }) => [x, y, width, height]);
  }

  const stack = new Movie(load("layout/stack.riv"));
  assert.deepEqual(select(stack, "Stack Artboard"), [
    [0, 0, 200, 200],
    [0, 0, 200, 200],
    [160, 160, 40, 40],
  ]);
  stack.dispose();

  const nested = new Movie(load("layout/nested_artboard_stack.riv"));
  assert.deepEqual(select(nested, "TwoNested"), [
    [0, 0, 200, 200],
    [0, 0, 40, 40],
    [0, 0, 40, 40],
  ]);
  assert.deepEqual(select(nested, "MixedStack"), [
    [0, 0, 200, 200],
    [0, 0, 200, 200],
    [0, 0, 40, 40],
  ]);
  assert.ok(!nested.board.warnings.includes("LayoutParticipant"));
  nested.dispose();

  const sizes = new Movie(load("layout/nested_artboard_fill.riv"));
  const fill = select(sizes, "NestedInStack");
  const hug = select(sizes, "HugInStack");
  assert.deepEqual(fill[0], [0, 0, 200, 200]);
  assert.deepEqual(fill[1], [0, 0, 200, 40]);
  assert.deepEqual(hug[0], [0, 0, 200, 200]);
  assert.deepEqual(hug[1], [0, 0, 120, 40]);
  for (const [name, expected] of [["NestedInGrid", fill], ["HugInGrid", hug]]) {
    assert.deepEqual(select(sizes, name), expected, name);
    assert.ok(!sizes.board.warnings.includes("LayoutGrid"), name);
  }
  sizes.dispose();
}

// Why: grid_2x2 and grid_auto_rows have a zero-sized container and occupied
// tracks. The layout boxes preserve information that the clipped image loses.
export function verifyGrid(load) {
  function boxes(movie) {
    return movie.picture(0).layouts.map(({ x, y, width, height }) => [x, y, width, height]);
  }
  for (const [file, expected] of [
    ["grid_2x2", [[0, 0, 100, 50], [100, 0, 100, 50], [0, 50, 200, 50]]],
    ["grid_auto_rows", [
      [0, 0, 100, 50], [100, 0, 100, 50],
      [0, 50, 100, 40], [100, 50, 100, 40], [0, 90, 100, 40],
    ]],
    ["grid_track_types", [[0, 0, 60, 50], [60, 0, 50, 50], [110, 0, 90, 50]]],
  ]) {
    const movie = new Movie(load(`layout/${file}.riv`));
    try {
      movie.select(0);
      assert.deepEqual(boxes(movie).slice(1), expected, file);
      for (const kind of ["LayoutGrid", "GridTrack", "GridItemPlacement"]) {
        assert.ok(!movie.board.warnings.includes(kind), `${file}: ${kind}`);
      }
    } finally {
      movie.dispose();
    }
  }

  const content = new Movie(load("layout/grid_min_content.riv"));
  try {
    const container = [0, 0, 400, 400];
    const rigid = [0, 0, 600, 40];
    for (const [name, expected] of [
      ["ReflowGrid", [
        container, [0, 0, 150, 40], [150, 0, 150, 40], [0, 40, 150, 40], [150, 40, 150, 40],
      ]],
      ["RigidGrid", [[0, 0, 600, 400], rigid]],
      ["MinMaxGrid", [container, rigid]],
      ["WrapRigidGrid", [container, rigid]],
    ]) {
      content.select(content.info.boards.findIndex((b) => b.name === name));
      assert.deepEqual(boxes(content), [container, ...expected], name);
      assert.ok(!content.board.warnings.includes("LayoutGrid"), name);
    }
  } finally {
    content.dispose();
  }

  const bound = new Movie(load("layout/grid_placement_bound.riv"));
  try {
    bound.select(0);
    assert.ok(!bound.board.warnings.includes("LayoutGrid"));
    for (const [column, span, x, width] of [[1, 2, 0, 200], [2, 1, 100, 100], [-2, 1, 0, 100], [-1, 1, 100, 100]]) {
      bound.vmSetNumber("column", column);
      bound.vmSetNumber("span", span);
      assert.deepEqual(boxes(bound)[1], [x, 0, width, 50]);
    }
  } finally {
    bound.dispose();
  }
}
