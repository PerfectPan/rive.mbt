import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function layoutBoard(setup = () => {}, { empty = false, unpainted = false } = {}) {
  const b = new Board("Layout", 200, 160);
  const rootStyle = b.add(420, {
    5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  b.records[1][1][494] = rootStyle;
  const box = b.add(409, { 4: "Box", 5: 0, 7: 100, 8: 80 });
  const style = b.add(420, { 5: box, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1 });
  b.records[box + 1][1][494] = style;
  let shape = null;
  if (!empty) {
    if (unpainted) {
      shape = b.add(3, { 5: box });
      b.add(7, { 5: shape, 20: 60, 21: 40, 123: 0, 124: 0 });
    } else {
      shape = b.rect(box, 10, 10, 60, 40, 0, "3366CC");
    }
  }
  setup(b, { rootStyle, box, style, shape });
  return b;
}

test("AOT accepts a fixed layout box and rejects malformed layout references", async () => {
  await compile(layoutBoard().bytes(), { static: true });
  await assert.rejects(compile(layoutBoard((b, { box }) => {
    delete b.records[box + 1][1][494];
  }).bytes(), { static: true }), compileError(/unmatched layout style/));
  await assert.rejects(compile(layoutBoard((b, { box, rootStyle }) => {
    b.records[box + 1][1][494] = rootStyle;
  }).bytes(), { static: true }), compileError(/unmatched layout style/));
  await assert.rejects(compile(layoutBoard((b, { style }) => {
    b.records[style + 1][1][5] = 1;
  }).bytes(), { static: true }), compileError(/unsupported layout style parent/));
  await assert.rejects(compile(layoutBoard((b, { box }) => {
    b.records[box + 1][1][5] = 1;
  }).bytes(), { static: true }), compileError(/unsupported layout parent/));
  await assert.rejects(compile(layoutBoard((b, { box }) => {
    b.records[box + 1][1][7] = 0;
  }).bytes(), { static: true }), compileError(/invalid layout dimensions/));
  await assert.rejects(compile(layoutBoard((b, { box }) => {
    delete b.records[box + 1][1][7];
  }).bytes(), { static: true }), compileError(/invalid layout dimensions/));
  await assert.rejects(compile(layoutBoard(() => {}, { empty: true }).bytes(), { static: true }),
    compileError(/empty layout box/));
  await assert.rejects(compile(layoutBoard(() => {}, { unpainted: true }).bytes(), { static: true }),
    compileError(/unpainted layout box/));
  await assert.rejects(compile(layoutBoard((b, { box }) => {
    b.group("Inner", 0, 0, box);
  }).bytes(), { static: true }), compileError(/unsupported layout child/));
  await assert.rejects(compile(layoutBoard((b, { style }) => {
    b.records[style + 1][1][617] = 2;
  }).bytes(), { static: true }), compileError(/unsupported layout style units/));
  await assert.rejects(compile(layoutBoard((b, { rootStyle }) => {
    b.records[rootStyle + 1][1][598] = 4;
  }).bytes(), { static: true }), compileError(/unsupported layout style value/));
  await assert.rejects(compile(layoutBoard((b, { style }) => {
    b.records[style + 1][1][598] = 0;
  }).bytes(), { static: true }), compileError(/unsupported layout style property/));
  await assert.rejects(compile(layoutBoard((b) => {
    b.add(420, { 5: 0, 613: 1 });
  }).bytes(), { static: true }), compileError(/unmatched layout style/));
  await assert.rejects(compile(layoutBoard((b) => {
    delete b.records[1][1][494];
  }).bytes(), { static: true }), compileError(/missing layout style/));
  await assert.rejects(compile(layoutBoard((b) => {
    b.add(31, { 55: "Idle" });
    b.add(420, { 5: 0, 613: 1 });
  }).bytes(), { static: true }), compileError(/misplaced layout style/));
  await assert.rejects(compile(layoutBoard((b) => {
    b.add(31, { 55: "Idle" });
    b.add(409, { 4: "Late", 5: 0, 7: 50, 8: 50, 494: 1 });
  }).bytes(), { static: true }), compileError(/misplaced layout component/));
  const unselected = new Board("Unselected style", 80, 60);
  const style = unselected.add(420, { 5: 0, 613: 1, 632: 4 });
  unselected.records[1][1][494] = style;
  unselected.rect(0, 10, 10, 20, 20, 0, "3366CC");
  const plainStyle = new Board("Plain", 40, 40);
  plainStyle.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  await assert.rejects(compile(packBoards([plainStyle, unselected]), { board: 0 }),
    compileError(/unsupported property 632 on LayoutComponentStyle/));
});

test("AOT rejects animated and combined fixed layout scenes", async () => {
  const animated = layoutBoard((b, { shape }) => {
    b.clip("Idle", 60, [], 0);
    b.clip("Move", 60, [[shape.id, 13, [[0, 10], [60, 40]]]], 0);
  });
  await assert.rejects(compile(animated.bytes(), { static: true }),
    compileError(/unsupported animated layout scene/));
  await assert.rejects(compile(animated.bytes(), { clip: 0 }),
    compileError(/unsupported animated layout scene/));
  const nested = layoutBoard((b) => {
    b.add(92, { 5: 0 });
  });
  await assert.rejects(compile(nested.bytes(), { static: true }),
    compileError(/unsupported layout scene feature/));
  const rig = layoutBoard((b, { shape }) => {
    b.add(43, { 5: shape.id, 104: 1, 105: 0, 106: 0, 107: 1, 108: 0, 109: 0 });
  });
  await assert.rejects(compile(rig.bytes(), { static: true }),
    compileError(/unsupported layout scene feature/));
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  await assert.rejects(compile(packBoards([plain, layoutBoard()]), { board: 0 }),
    compileError(/layout requires a single artboard/));
  const combined = layoutBoard((b, { shape }) => {
    const target = b.rect(0, 120, 10, 30, 30, 0, "CC6633");
    b.add(87, { 5: shape.id, 173: target.id });
  });
  await assert.rejects(compile(combined.bytes(), { static: true }),
    compileError(/unsupported constraint scene feature LayoutComponent/));
});

async function layoutRuntime(bytes, board = 0, options = {}) {
  const { createPlayer, info } = await moduleFor(bytes, { ...options, board });
  assert.ok(Array.isArray(info.layouts), `expected layouts for board ${board}`);
  assert.equal(Object.isFrozen(info.layouts), true);
  for (const box of info.layouts) {
    assert.equal(Object.isFrozen(box), true);
    assert.ok(Number.isInteger(box.id) && box.id > 0);
    assert.equal(typeof box.name, "string");
    for (const key of ["x", "y", "width", "height"]) {
      assert.ok(typeof box[key] === "number" && Number.isFinite(box[key]));
    }
  }
  const player = createPlayer(), movie = new Movie(bytes);
  try {
    const width = Math.round(info.width), height = Math.round(info.height);
    const canvas = createCanvas(width, height), peer = createCanvas(width, height);
    player.draw(canvas.getContext("2d"));
    movie.select(board, info.clip ?? -1, info.machine ?? -1);
    const picture = movie.picture(0);
    drawFrame(peer.getContext("2d"), movie.board, picture);
    const pixels = Buffer.from(canvas.getContext("2d").getImageData(0, 0, width, height).data);
    const expected = Buffer.from(peer.getContext("2d").getImageData(0, 0, width, height).data);
    assert.ok(pixels.equals(expected), `compiled layout pixels match Movie on board ${board}`);
    assert.deepEqual(info.layouts, picture.layouts);
    return { info, pixels };
  } finally {
    player.dispose();
    movie.dispose();
  }
}

function paintedGridBoard({ disjoint = false, noTracks = false, alter } = {}) {
  const b = new Board("Painted Grid", 200, 100);
  const root = b.add(409, { 4: "Root", 5: 0, 7: 200, 8: 100, 196: true });
  const left = b.add(409, { 4: "Left", 5: root, 7: 100, 8: 100, 196: true });
  let leftShape = null;
  if (!disjoint) leftShape = b.rect(left, 55, 20, 70, 60, 0, "3d7cd9");
  b.paint(left, "d94f3d");
  const right = b.add(409, { 4: "Right", 5: root, 7: 100, 8: 100 });
  const rightShape = b.rect(right, 20, 20, 60, 60, 0, "f2c14e");
  if (disjoint) leftShape = b.rect(left, 55, 20, 70, 60, 0, "3d7cd9");
  const tracks = noTracks ? [] : [
    b.add(1058, { 5: root, 1062: 1, 1063: 100 }),
    b.add(1058, { 5: root, 1062: 1, 1063: 100 }),
    b.add(1058, { 5: root, 1061: 1, 1062: 1, 1063: 100 }),
  ];
  const rootStyle = b.add(420, { 5: root, 1059: 1 });
  const leftStyle = b.add(420, { 5: left });
  const rightStyle = b.add(420, { 5: right });
  b.records[root + 1][1][494] = rootStyle;
  b.records[left + 1][1][494] = leftStyle;
  b.records[right + 1][1][494] = rightStyle;
  if (alter) alter(b, { root, left, right, leftShape, rightShape, tracks, rootStyle, leftStyle, rightStyle });
  return b;
}

function assertGeometryOnly(info, pixels, label) {
  assert.equal(info.layoutOnly, true, label);
  assert.ok(!pixels.some((value, index) => index % 4 === 3 && value !== 0), `${label} produced ink`);
}

const GEOMETRY_ONLY_LAYOUTS = [
  ["layout/grid_2x2", 0, [[0, 0, 0, 0], [0, 0, 100, 50], [100, 0, 100, 50], [0, 50, 200, 50]]],
  ["layout/grid_auto_rows", 0, [
    [0, 0, 0, 0], [0, 0, 100, 50], [100, 0, 100, 50],
    [0, 50, 100, 40], [100, 50, 100, 40], [0, 90, 100, 40],
  ]],
  ["layout/grid_track_types", 0, [
    [0, 0, 200, 200], [0, 0, 60, 50], [60, 0, 50, 50], [110, 0, 90, 50],
  ]],
  ["layout/stack", 0, [[0, 0, 200, 200], [0, 0, 200, 200], [160, 160, 40, 40]]],
  ["layout/styled_flex", 0, [[5, 5, 200, 200], [15, 25, 160, 140]]],
  ["layout/transform_offset", 0, [[0, 0, 200, 200], [0, 0, 50, 50]]],
  ["layout/transform_offset_legacy", 0, [[0, 0, 200, 200], [0, 0, 50, 50]]],
];

test("AOT solved fixed layout boxes are exact, frozen and ink-free when geometry-only", async () => {
  for (const [file, board, expected] of GEOMETRY_ONLY_LAYOUTS) {
    const { info, pixels } = await layoutRuntime(load(file + ".riv"), board);
    assertGeometryOnly(info, pixels, file);
    assert.deepEqual(info.layouts.map(({ x, y, width, height }) => [x, y, width, height]),
      expected, file);
  }
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const { info: plainInfo } = await moduleFor(plain.bytes(), { static: true });
  assert.equal("layouts" in plainInfo, false);
  assert.equal("layoutOnly" in plainInfo, false);
});

test("AOT fixed layout paints, grids and multiple layout-only boards match Movie and official", async () => {
  const painted = load("layout/artboard_percent_margin.riv");
  const margin = await layoutRuntime(painted, 0);
  assert.equal("layoutOnly" in margin.info, false);
  assert.deepEqual(margin.info.layouts.map(({ x, y, width, height }) => [x, y, width, height]), [
    [0, 0, 501, 89], [0, 0, 501, 0], [0, 0, 501, 89], [0, 0, 172, 89],
    [172, 0, 157, 89], [329, 0, 172, 89],
  ]);
  assert.ok(margin.pixels.some((value, index) => index % 4 === 3 && value !== 0));
  assertStrictPixels("artboard_percent_margin", await compare(painted, { board: 0 }));

  const grids = load("layout/grid_min_content.riv");
  for (let board = 0; board < 5; board++) {
    const result = await layoutRuntime(grids, board);
    assert.equal("layoutOnly" in result.info, false);
    assert.ok(result.info.layouts.length > 0, `grid_min_content board ${board}`);
    assert.ok(result.pixels.some((value, index) => index % 4 === 3 && value !== 0),
      `grid_min_content board ${board} paints`);
    assertStrictPixels(`grid_min_content board ${board}`, await compare(grids, { board }));
  }
});

test("AOT preserves frozen layouts for prior fixed controls", async () => {
  for (const file of [
    "layout/layout_center", "layout/layout_horizontal", "layout/layout_horizontal_gaps",
    "layout/layout_horizontal_wrap", "layout/layout_vertical",
  ]) {
    await layoutRuntime(load(file + ".riv"), 0, { machine: 0 });
  }
});

test("enum selections keep the exported layout boxes at their original positions", async t => {
  const bytes = load("semantic/tabtest.riv");
  const { info } = await moduleFor(bytes, { machine: 0 });
  const movie = new Movie(bytes);
  t.after(() => movie.dispose());
  movie.select(0, -1, 0);
  for (const value of info.enum.values) {
    movie.vmSetEnum(info.enum.path, value);
    movie.advance(.62);
    assert.deepEqual(info.layouts, movie.picture().layouts, value);
  }
});

test("AOT clips a painted grid and refuses disjoint drawable order", async () => {
  const bytes = paintedGridBoard().bytes();
  const result = await layoutRuntime(bytes, 0);
  assert.equal("layoutOnly" in result.info, false);
  assert.deepEqual(result.info.layouts.map(({ name, x, y, width, height }) => [name, x, y, width, height]), [
    ["Root", 0, 0, 200, 100],
    ["Left", 0, 0, 100, 100],
    ["Right", 100, 0, 100, 100],
  ]);
  assert.ok(result.pixels.some((value, index) => index % 4 === 3 && value !== 0));
  const colors = new Set();
  for (let i = 0; i < result.pixels.length; i += 4) {
    if (result.pixels[i + 3] !== 0) {
      colors.add(`${result.pixels[i]},${result.pixels[i + 1]},${result.pixels[i + 2]}`);
    }
  }
  assert.ok(colors.size >= 2, "painted grid shows multiple colors");
  assertStrictPixels("painted_grid", await compare(bytes, { board: 0 }));
  await assert.rejects(
    compile(paintedGridBoard({ disjoint: true }).bytes(), { board: 0 }),
    compileError(/disjoint layout drawable order/),
  );
});

test("AOT rejects empty direct layout boxes with only clip or offset flags", async () => {
  for (const [label, props] of [
    ["clip false", { 196: false }],
    ["clip true", { 196: true }],
    ["offset", { 13: 3 }],
    ["clip and offset", { 196: true, 13: 3, 14: 4 }],
  ]) {
    const bytes = layoutBoard((b, { box }) => {
      Object.assign(b.records[box + 1][1], props);
    }, { empty: true }).bytes();
    await assert.rejects(
      compile(bytes, { static: true }),
      compileError(/empty layout box/),
      label,
    );
  }
});

test("AOT rejects malformed extended layout owners, styles, tracks and placements", async () => {
  await assert.rejects(
    compile(paintedGridBoard({ noTracks: true }).bytes(), { board: 0 }),
    compileError(/invalid layout grid tracks/),
  );
  const cases = {
    trackBadCollection: (b, { tracks }) => { b.records[tracks[0] + 1][1][1061] = 4; },
    trackBadType: (b, { tracks }) => { b.records[tracks[0] + 1][1][1062] = 4; },
    trackBadValue: (b, { tracks }) => { b.records[tracks[0] + 1][1][1063] = -1; },
    trackUnpairedMax: (b, { tracks }) => { b.records[tracks[0] + 1][1][1064] = 2; },
    trackNotGrid: (b, { rootStyle }) => { b.records[rootStyle + 1][1][1059] = 0; },
    gridTrackOnFlex: (b, { left }) => {
      b.add(1058, { 5: left, 1062: 1, 1063: 10 });
    },
    styleBadLayoutType: (b, { rootStyle }) => { b.records[rootStyle + 1][1][1059] = 3; },
    styleBadScale: (b, { leftStyle }) => { b.records[leftStyle + 1][1][655] = 3; },
    styleBadUnits: (b, { leftStyle }) => { b.records[leftStyle + 1][1][617] = 3; },
    styleUnsupportedFlag: (b, { rootStyle }) => { b.records[rootStyle + 1][1][596] = 1; },
    styleScroll: (b, { rootStyle }) => { b.records[rootStyle + 1][1][605] = 1; },
    badParentIndex: (b, { right }) => { b.records[right + 1][1][5] = 99; },
    parentCycle: (b, { right }) => { b.records[right + 1][1][5] = right; },
    shapeOutsideBox: (b, { leftShape }) => { b.records[leftShape.id + 1][1][5] = 0; },
    duplicatePlacement: (b, { left }) => {
      b.add(1068, { 5: left, 1047: 2 });
      b.add(1068, { 5: left, 1049: 2 });
    },
    placementOnNonGrid: (b, { left, right }) => {
      b.records[right + 1][1][5] = left;
      b.add(1068, { 5: right, 1047: 2 });
    },
    placementBadSpan: (b, { root, left }) => {
      const p = b.add(1068, { 5: left, 1047: 2 });
      b.records[p + 1][1][1049] = 65;
    },
    participant: b => { b.add(1066, { 5: 1 }); },
    scroll: b => { b.add(521, { 5: 1 }); },
    text: (b, { root }) => { b.add(134, { 5: root }); },
    misplacedStyle: (b, { rightStyle }) => { b.records[rightStyle + 1][1][5] = 1; },
  };
  for (const [label, alter] of Object.entries(cases)) {
    await assert.rejects(
      compile(paintedGridBoard({ alter }).bytes(), { board: 0 }),
      error => error instanceof CompileError,
      label,
    );
  }
  await assert.rejects(
    compile(packBoards([new Board("Plain", 40, 40), layoutBoard()]), { board: 0 }),
    compileError(/layout requires a single artboard/),
  );
});

test("AOT solved participant layout boxes match Movie and stay frozen", async () => {
  const cases = [
    ["layout/fixed_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 60, 40]]],
    ["layout/hug_participant", 0, [[1, 0, 0, 100, 100], [4, 0, 0, 10, 10]]],
    ["layout/constrained_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 50, 30]]],
    ["layout/grid_participant", 0, [
      [1, 0, 0, 0, 0], [5, 0, 0, 100, 200], [8, 100, 0, 100, 50],
    ]],
    ["layout/nested_group_participant", 0, [
      [1, 0, 0, 200, 200], [4, 0, 0, 200, 200], [8, 0, 0, 200, 200],
    ]],
    ["layout/group_participant", 0, [[1, 0, 0, 200, 200], [3, 0, 0, 200, 200]]],
    ["layout/solo_participant", 0, [[1, 0, 0, 200, 200], [3, 0, 0, 200, 200]]],
    ["layout/solo_legacy_child", 0, [[1, 0, 0, 200, 200]]],
    ["layout/stack_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 200, 200]]],
    ["layout/display_none_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 200, 200]]],
    ["layout/animated_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 200, 200]]],
    ["layout/animated_cubic_participant", 0, [[1, 0, 0, 200, 200], [2, 0, 0, 200, 200]]],
  ];
  for (const [file, board, expected] of cases) {
    const { info, pixels } = await layoutRuntime(load(file + ".riv"), board);
    assertGeometryOnly(info, pixels, file);
    assert.deepEqual(info.layouts.map(({ id, x, y, width, height }) =>
      [id, x, y, width, height]), expected, file);
  }
});

test("AOT solves participant hug bounds on every unbounded board", async () => {
  const bytes = load("layout/hug_unbounded.riv");
  for (const [board, name, width, height] of [
    [0, "LeafBounded", 200, 120],
    [1, "LeafUnbounded", 260, 180],
    [2, "ParticipantBounded", 200, 120],
    [3, "ParticipantUnbounded", 260, 180],
    [4, "UnboundedMaxed", 180, 150],
    [5, "UnboundedFixedHeight", 260, 40],
  ]) {
    const { info, pixels } = await layoutRuntime(bytes, board);
    assert.equal(info.name, name);
    assertGeometryOnly(info, pixels, name);
    const subject = info.layouts.find(box => box.name === "Subject");
    assert.ok(subject, name);
    assert.deepEqual([subject.x, subject.y, subject.width, subject.height],
      [60, 0, width, height], name);
  }
});

function paintedDisplayNoneBoard({ width = 200, height = 200, boxPaint = true } = {}) {
  const b = new Board("Display None Painted", width, height);
  const rootStyle = b.add(420, {
    5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  b.records[1][1][494] = rootStyle;
  const root = b.add(409, { 4: "Box", 5: 0, 7: width, 8: height, 196: true });
  const boxStyle = b.add(420, {
    5: root, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  b.records[root + 1][1][494] = boxStyle;
  const visible = b.add(3, { 5: root });
  b.add(7, { 5: visible, 20: 10, 21: 10 });
  b.paint(visible, "3366CC");
  b.add(1066, { 5: visible, 655: 1, 656: 1 });
  const hidden = b.add(3, { 5: root });
  b.add(7, { 5: hidden, 20: 10, 21: 10 });
  b.paint(hidden, "CC3366");
  b.add(1066, { 5: hidden, 596: 1, 655: 1, 656: 1 });
  if (boxPaint) b.paint(root, "EEEEEE");
  return b;
}

test("AOT keeps display-none participant paints hidden without dropping them", async () => {
  for (const [width, height, boxPaint] of [
    [200, 200, false],
    [200, 200, true],
    [120, 80, true],
  ]) {
    const bytes = paintedDisplayNoneBoard({ width, height, boxPaint }).bytes();
    const result = await layoutRuntime(bytes, 0);
    assert.equal("layoutOnly" in result.info, false);
    assert.ok(result.pixels.some((value, index) => index % 4 === 3 && value !== 0));
    assertStrictPixels(`display_none_painted ${width}x${height}`,
      await compare(bytes, { board: 0 }));
  }
});

function participantLayoutBoard(alter, { withPath = true } = {}) {
  const b = new Board("Participant", 200, 200);
  const rootStyle = b.add(420, {
    5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  b.records[1][1][494] = rootStyle;
  const box = b.add(409, { 4: "Box", 5: 0, 7: 200, 8: 200 });
  const boxStyle = b.add(420, {
    5: box, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  b.records[box + 1][1][494] = boxStyle;
  const shape = b.add(3, { 5: box });
  const path = withPath ? b.add(7, { 5: shape, 20: 10, 21: 10, 123: 0, 124: 0 }) : -1;
  const participant = b.add(1066, { 5: shape, 1066: 60, 1067: 40 });
  alter?.(b, { rootStyle, box, boxStyle, shape, path, participant });
  return b;
}

test("AOT rejects malformed layout participants and remains strict about scroll", async () => {
  await assert.rejects(
    compile(participantLayoutBoard(undefined, { withPath: false }).bytes(), { static: true }),
    compileError(/invalid layout shape/),
  );
  for (const [label, alter, pattern] of [
    ["bad parent kind", (b, { box, participant }) => {
      b.records[participant + 1][1][5] = box;
    }, /invalid layout participant owner/],
    ["missing parent", (b, { participant }) => {
      b.records[participant + 1][1][5] = 99;
    }, /invalid layout parent/],
    ["duplicate participant", (b, { shape }) => {
      b.add(1066, { 5: shape, 1066: 10, 1067: 10 });
    }, /duplicate layout participant/],
    ["bad display none", (b, { participant }) => {
      b.records[participant + 1][1][596] = 2;
    }, /invalid layout participant property/],
    ["bad width scale", (b, { participant }) => {
      b.records[participant + 1][1][655] = 3;
    }, /invalid layout participant property/],
    ["bad justify self", (b, { participant }) => {
      b.records[participant + 1][1][1046] = 10;
    }, /invalid layout participant property/],
    ["bad units", (b, { participant }) => {
      b.records[participant + 1][1][627] = 4;
    }, /invalid layout participant property/],
    ["bad float range", (b, { participant }) => {
      b.records[participant + 1][1][1066] = 1000001;
    }, /invalid layout participant property|out-of-range property value/],
    ["placement on plain shape", (b, { shape }) => {
      b.add(1068, { 5: shape, 1047: 2 });
    }, /invalid layout grid placement/],
  ]) {
    await assert.rejects(
      compile(participantLayoutBoard(alter).bytes(), { static: true }),
      pattern,
      label,
    );
  }
  await assert.rejects(
    compile(load("layout/scroll_participant.riv"), { board: 0 }),
    error => error instanceof CompileError,
  );
  await assert.rejects(
    compile(load("layout/layout_complex1.riv"), { board: 0 }),
    error => error instanceof CompileError,
  );
});
