import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";

const corner = (name = "corner") => [
  [435, { 557: name }],
  [431, { 557: "x", 875: 1 }],
  [431, { 557: "y", 875: 2 }],
];

// A shape whose only path takes its vertices from the list of its view model,
// and a state machine whose listener reports a press on the shape.
function listShape(models, { bind = true, converter = false } = {}) {
  const b = new Board("List", 200, 200, { 583: 0 });
  const shape = b.add(3, { 5: 0 });
  b.paint(shape, "2255ff");
  b.add(619, { 5: shape, 32: 1 });
  if (bind) b.add(447, { 586: 874, 588: [0, 0], ...(converter ? { 660: 0 } : {}) });
  b.add(53, { 55: "Tap" });
  b.add(59, { 138: "Hit" });
  b.add(57);
  b.add(63);
  b.add(114, { 224: shape, 225: 2 });
  b.add(117, { 227: 0, 228: 1 });
  return packBoards([b], [
    ...(converter ? [[591, {}]] : []),
    [435, { 557: "Host" }],
    [434, { 557: "lis" }],
    ...models,
  ]);
}

function player(bytes) {
  const m = new Movie(bytes);
  m.select(0, -1, 0);
  return m;
}

const outline = (m) => {
  return m.picture(0).draws.find((d) => d.id > 0)?.paths[0]?.segments ?? null;
};

function press(m, x, y) {
  const down = m.pointerDown(x, y);
  m.pointerUp(x, y);
  return down;
}

function pixel(m, x, y) {
  const ctx = createCanvas(200, 200).getContext("2d");
  drawFrame(ctx, m.board, m.picture());
  return Array.from(ctx.getImageData(x, y, 1, 1).data);
}

test("the outline, its pixels and its presses all follow the bound list", () => {
  const m = player(listShape(corner()));
  try {
    assert.equal(m.picture(0).draws.length, 0, "no list, no outline");
    assert.equal(press(m, 40, 40), false);
    for (const [i, [x, y]] of [[10, 10], [190, 10], [10, 190]].entries()) {
      m.vmListInsert("lis", i, "corner");
      m.vmSetNumber(`lis/${i}/x`, x);
      m.vmSetNumber(`lis/${i}/y`, y);
    }
    const fill = [34, 85, 255, 255];
    // Every segment is a cubic, as the reference runtime draws a list path.
    assert.deepEqual(outline(m), [[10, 10], [10, 10, 190, 10, 190, 10], [190, 10, 10, 190, 10, 190], [10, 190, 10, 10, 10, 10]]);
    assert.equal(press(m, 40, 40), true);
    assert.equal(press(m, 150, 100), false);
    assert.deepEqual(pixel(m, 40, 40), fill);
    assert.deepEqual(pixel(m, 150, 100), [0, 0, 0, 0]);

    // The filled triangle now contains the second point.
    m.vmSetNumber("lis/2/x", 190);
    assert.deepEqual(outline(m).at(-2), [190, 10, 190, 190, 190, 190]);
    assert.equal(press(m, 150, 100), true);
    assert.deepEqual(pixel(m, 150, 100), fill);
  } finally {
    m.dispose();
  }
});

test("a vertex reads the numbers its model declares and nothing else", () => {
  const models = [
    ...corner("corner"),
    [435, { 557: "partial" }],
    [431, { 557: "x", 875: 1 }],
    // A string marked as x is no coordinate, and of two marked as y the last wins.
    [435, { 557: "textual" }],
    [443, { 557: "x", 875: 1 }],
    [431, { 557: "y", 875: 2 }],
    [435, { 557: "twice" }],
    [431, { 557: "first", 875: 2 }],
    [431, { 557: "second", 875: 2 }],
  ];
  const m = player(listShape(models));
  try {
    m.vmListInsert("lis", 0, "partial");
    m.vmListInsert("lis", 1, "textual");
    m.vmListInsert("lis", 2, "twice");
    m.vmSetNumber("lis/0/x", 80);
    m.vmSetNumber("lis/1/y", 30);
    m.vmSetNumber("lis/2/first", 5);
    m.vmSetNumber("lis/2/second", 6);
    assert.deepEqual(outline(m), [[80, 0], [80, 0, 0, 30, 0, 30], [0, 30, 0, 6, 0, 6], [0, 6, 80, 0, 80, 0]]);

    // A segment between two coinciding vertices draws nothing.
    m.vmSetNumber("lis/0/x", 0);
    m.vmListInsert("lis", 3, "partial");
    assert.deepEqual(outline(m), [[0, 0], [0, 0, 0, 30, 0, 30], [0, 30, 0, 6, 0, 6], [0, 6, 0, 0, 0, 0]]);
    m.vmSetNumber("lis/1/y", 0);
    m.vmSetNumber("lis/2/second", 0);
    assert.deepEqual(outline(m), [[0, 0]]);
    assert.equal(press(m, 0, 0), false);
  } finally {
    m.dispose();
  }
});

test("only a converted list binding reports an unsupported path", () => {
  for (const [options, warnings] of [[{ bind: false }, []], [{ converter: true }, ["ListPath"]]]) {
    const m = player(listShape(corner(), options));
    try {
      assert.deepEqual(m.board.warnings, warnings);
      m.vmListInsert("lis", 0, "corner");
      m.vmListInsert("lis", 1, "corner");
      m.vmSetNumber("lis/1/x", 60);
      assert.equal(outline(m), null);
    } finally {
      m.dispose();
    }
  }
});

// Two preset rows reference the same instance. The point wins when the
// listener attaches, but a later edit of the angle can rotate that point.
function preset(flags, paths = 1, rows = 3) {
  const b = new Board("Preset", 160, 160, { 583: 1 });
  const shape = b.add(3, { 5: 0 });
  b.paint(shape, "2255ff");
  for (let i = 0; i < paths; i++) {
    b.add(619, { 5: shape, 32: 1 });
    b.add(447, { 586: 874, 587: flags, 588: [1, 0] });
  }
  b.add(53, { 55: "SM" });
  b.add(57);
  b.add(63);
  return packBoards([b], [
    ...corner("curve"),
    [431, { 557: "angle", 875: 8 }], [431, { 557: "dx", 875: 3 }],
    [437, { 4: "First", 566: 0 }],
    [442, { 554: 0, 575: 40 }], [442, { 554: 1, 575: 50 }],
    [442, { 554: 2, 575: 0 }], [442, { 554: 3, 575: 30 }],
    [437, { 4: "Last", 566: 0 }], [442, { 554: 0, 575: 120 }],
    [435, { 557: "Host" }], [434, { 557: "lis" }],
    [437, { 4: "Default", 566: 1 }], [441, { 554: 0 }],
    ...Array.from({ length: rows }, (_, i) => [427, { 549: 0, 550: i === rows - 1 ? 1 : 0 }]),
  ]);
}

test("shared vertices keep edits across a removal and forget them on slot reuse", () => {
  for (const flags of [0, 2, 4]) {
    const m = player(preset(flags));
    try {
      const handle = () => outline(m).at(-1).slice(2, 4);
      assert.deepEqual(handle(), [70, 50]);
      m.vmSetNumber("lis/0/angle", 90);
      assert.deepEqual(handle(), [40, 80]);
      assert.ok(m.vmListRemove("lis", 0));
      assert.deepEqual(handle(), [40, 80]);
      assert.equal(outline(m).length, flags === 4 ? 4 : 3);
      assert.ok(m.vmListRemove("lis", 0));
      assert.ok(m.vmListInsert("lis", 0, "curve", "First"));
      // Once retains the original listeners even after removal.
      assert.deepEqual(handle(), flags === 4 ? [40, 80] : [70, 50]);
    } finally {
      m.dispose();
    }
  }
});

test("a list exceeding its share of the board's vertex budget draws no partial path", () => {
  const m = player(preset(0, 65, 1024));
  try {
    assert.deepEqual(m.board.warnings, ["ListPathLimit"]);
    assert.equal(outline(m), null);
    assert.equal(m.vmListLength("lis"), 1024);
    for (let i = 0; i < 16; i++) assert.ok(m.vmListRemove("lis", 0));
    assert.equal(outline(m).length, 1009);
  } finally {
    m.dispose();
  }
});

test("each nested follower measures the open list path in its own coordinates", () => {
  const host = new Board("Host", 460, 232, { 583: 0 });
  for (const x of [9, 238]) {
    const child = host.add(92, { 5: 0, 13: x, 14: 13, 197: 1, 1014: true });
    host.add(95, { 5: child, 198: 0 });
  }
  const b = new Board("Child", 205, 205, { 583: 0, 196: false });
  const shape = b.add(3, { 5: 0, 13: 20, 14: 10 });
  const marker = b.rect(0, 4, 4, 10, 8, 0, "ff5500");
  const path = b.add(619, { 5: shape });
  b.add(447, { 586: 874, 588: [0, 0] });
  b.add(165, { 5: marker.id, 173: path, 363: 0.5, 172: 1 });
  for (const board of [b, host]) {
    board.add(53, { 55: "SM" });
    board.add(57);
    board.add(63);
  }
  const m = player(packBoards([host, b], [
    [435, { 557: "Root" }], [434, { 557: "lis" }], ...corner(),
  ]));
  try {
    function centers(left, right) {
      const points = m.picture(0).draws.map(d => d.transform).sort((a, b) => a.x - b.x);
      assert.equal(points.length, 2);
      for (const [i, x] of [left, right].entries()) {
        assert.ok(Math.abs(points[i].x - x) < 1e-6);
        assert.ok(Math.abs(points[i].y - 33) < 1e-6);
      }
    }
    for (const [i, [x, y]] of [[10, 10], [110, 10], [110, 110]].entries()) {
      assert.ok(m.vmListInsert("lis", i, "corner"));
      m.vmSetNumber(`lis/${i}/x`, x);
      m.vmSetNumber(`lis/${i}/y`, y);
    }
    centers(139, 368);
    assert.ok(m.vmListRemove("lis", 2));
    centers(89, 318);
  } finally {
    m.dispose();
  }
});
