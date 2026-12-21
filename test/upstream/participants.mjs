import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { loadLayoutExpect } from "./snapshot.mjs";

const dimensions = box => [box.x, box.y, box.width, box.height];

function close(actual, expected, name) {
  assert.equal(actual.length, expected.length, name);
  assert.ok(actual.every((x, i) => Math.abs(x - expected[i]) < 0.01),
    `${name}: got [${actual}], expected [${expected}]`);
}

export function verifyParticipants(load) {
  const container = [1, 0, 0, 200, 200];
  for (const [kind, expected] of [
    ["fixed", [container, [2, 0, 0, 60, 40]]],
    ["hug", [[1, 0, 0, 100, 100], [4, 0, 0, 10, 10]]],
    ["constrained", [container, [2, 0, 0, 50, 30]]],
    ["grid", [[1, 0, 0, 0, 0], [5, 0, 0, 100, 200], [8, 100, 0, 100, 50]]],
    ["nested_group", [container, [4, 0, 0, 200, 200], [8, 0, 0, 200, 200]]],
    ["scroll", [[1, 0, 0, 100, 100], [2, 0, 0, 100, 300], [3, 0, 0, 100, 100]]],
    ...["group", "solo"].map(k => [k, [container, [3, 0, 0, 200, 200]]]),
    ...["stack", "display_none", "animated", "animated_cubic"].map(k => [k, [container, [2, 0, 0, 200, 200]]]),
  ]) {
    const m = new Movie(load(`layout/${kind}_participant.riv`));
    try {
      m.select(0);
      assert.ok(!m.board.warnings.includes("LayoutParticipant"), kind);
      const boxes = m.picture(0).layouts;
      assert.deepEqual(boxes.map(b => [b.id, ...dimensions(b)]), expected, kind);
      assert.deepEqual(m.picture().layouts, boxes);
      if (kind === "scroll") {
        assert.ok(m.scroll(50, 50, 0, -50));
        const [viewport, content, item] = m.picture().layouts;
        assert.deepEqual([viewport, content], boxes.slice(0, 2));
        assert.equal(item.y, -50);
      }
    } finally {
      m.dispose();
    }
  }
  const hug = new Movie(load("layout/hug_unbounded.riv"));
  try {
    for (const [name, width, height] of [
      ["LeafBounded", 200, 120], ["LeafUnbounded", 260, 180],
      ["ParticipantBounded", 200, 120], ["ParticipantUnbounded", 260, 180],
      ["UnboundedMaxed", 180, 150], ["UnboundedFixedHeight", 260, 40],
    ]) {
      hug.select(hug.info.boards.findIndex(b => b.name === name));
      const subject = hug.picture(0).layouts.find(b => b.name === "Subject");
      close(dimensions(subject), [60, 0, width, height], name);
    }
  } finally {
    hug.dispose();
  }
  // Why: a filling nested artboard supplies no intrinsic flex basis. Its
  // authored height must not displace the first focus target.
  const focus = new Movie(load("focus_traversal_test.riv"));
  try {
    focus.select(0);
    const boxes = focus.picture(0).layouts;
    close(dimensions(boxes.find(b => b.id === 3)), [20, 20, 460, 115], "first focus area");
    close(dimensions(boxes.find(b => b.id === 10)), [20, 135, 460, 345], "second focus area");
  } finally {
    focus.dispose();
  }
  const grid = new Movie(load("layout_grid_stack.riv"));
  try {
    grid.select(grid.info.boards.findIndex(b => b.name === "GridWithLayoutParticipants"));
    assert.ok(!grid.board.warnings.includes("LayoutParticipant"));
    const { layouts: boxes, draws } = grid.picture(0);
    for (const { transform: { x, y } } of draws) {
      assert.ok(Number.isFinite(x) && Number.isFinite(y));
    }
    close(dimensions(boxes.find(b => b.id === 22)), [150, 0, 200, 190], "PointsPath");
    close(dimensions(boxes.find(b => b.id === 68)), [450, 450, 50, 50], "Ellipse");
  } finally {
    grid.dispose();
  }
}

function subjects(file) {
  const map = new Map();
  let fields;
  for (const line of loadLayoutExpect(file).split(/\r?\n/)) {
    const [tag, key, field, ...values] = line.split(" ");
    if (tag === "A") {
      fields = new Map();
      map.set(key, fields);
    }
    if (tag === "C" && key === "Subject") fields.set(field, values.map(Number));
  }
  return map;
}

export function verifyMatrix(load) {
  for (const [file, cases, sizes] of [["matrix", 90, 71], ["matrix_font", 74, 62], ["matrix_image", 29, 25]]) {
    const expected = subjects(file);
    const movie = new Movie(load(`layout/matrix/${file}.riv`));
    let seen = 0, compared = 0, textTransforms = 0;
    try {
      for (const [i, { name }] of movie.info.boards.entries()) {
        if (!name.includes("__participant")) continue;
        const ref = expected.get(name);
        assert.ok(ref?.has("collected"), name);
        movie.select(i);
        assert.ok(!movie.board.warnings.includes("LayoutParticipant"), name);
        const frame = movie.picture(0);
        const box = frame.layouts.find(b => b.name === "Subject");
        assert.equal(Boolean(box), ref.get("collected")[0] === 1, name);
        seen++;
        if (!box) continue;
        // Why: a shape's transformed outline is comparable in size to its
        // layout slot only on aligned axes. Text and image cases give the
        // slot size directly, including for assets supplied by the host.
        const world = ref.get("world");
        const size = file !== "matrix" ? ref.get("computedSize")
          : world[1] === 0 && world[2] === 0 ? ref.get("worldBounds")?.slice(2) : undefined;
        if (size) {
          close([box.width, box.height], size, name);
          compared++;
        }
        if (file === "matrix_font") {
          const draw = frame.draws.find(d => d.id === box.id);
          assert.ok(draw?.text, name);
          const { a, b, c, d, x, y } = draw.transform;
          close([a, b, c, d, x, y], world, name);
          textTransforms++;
        }
      }
      for (const [i, { name }] of movie.info.boards.entries()) {
        if (!name.includes("__non-participant")) continue;
        movie.select(i);
        assert.ok(!movie.picture(0).layouts.some(b => b.name === "Subject"), name);
      }
      assert.deepEqual([seen, compared], [cases, sizes], file);
      if (file === "matrix_font") assert.equal(textTransforms, 70);
    } finally {
      movie.dispose();
    }
  }
}
