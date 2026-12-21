import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards, rgb } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

const settings = [
  [435, { 557: "Settings" }],
  [431, { 557: "edge" }],
  [431, { 557: "length" }],
  [431, { 557: "alpha" }],
  [437, { 4: "Default", 566: 0 }],
  [442, { 554: 0, 575: 60 }],
  [442, { 554: 1, 575: 13 }],
  [442, { 554: 2, 575: 1 }],
];
const machine = (b, animated = false) => {
  b.add(53, { 55: "machine" });
  b.add(57);
  b.add(63);
  if (animated) b.add(65, { 151: 3 });
  b.add(62);
  b.add(64);
  if (animated) b.add(61, { 149: 0 });
};

const rectangle = (width, height, props = {}, bound = true) => (b, add, shape) => {
  const path = add(7, { 5: shape, 20: width, 21: height, ...props });
  // The width follows the number `edge`.
  if (bound) b.add(447, { 586: 20, 587: 0, 588: [0, 0] });
  return path;
};
const ellipse = (width, height) => (b, add, shape) => add(4, { 5: shape, 20: width, 21: height });
const polyline = (points, closed = 0) => (b, add, shape) => {
  const path = add(16, { 5: shape, 32: closed });
  for (const [kind, props] of points) add(kind, { 5: path, ...props });
  return path;
};

// A shape under a node reports its length to the number `length` of its view
// model, and a marker takes `length` as its x. `paths` adds the paths of the
// shape. Why: a bind follows its target and takes no component slot, so
// components are numbered here rather than by the writer.
function lengthBoard({
  node = {},
  shape = {},
  flags = 1,
  paths = rectangle(60, 40),
  opacityBound = false,
  clip = false,
  trimmed = false,
  constrained = false,
  layout = false,
  animated = false,
}) {
  const b = new Board("Shape", 480, 300, { 236: 0, 583: 0 });
  if (layout) b.add(420, { 5: 0 });
  const group = layout
    ? addLayoutBox(b, 0, "Box", { width: 72, height: 23 }).id
    : b.group("Parent", 180, 140, 0, node);
  let next = b.records.length - 1;
  const add = (type, props = {}) => {
    const id = next++;
    b.add(type, props);
    return id;
  };
  if (opacityBound) b.add(447, { 586: 18, 588: [0, 2] });
  const target = add(3, { 4: "target", 5: group, ...shape });
  b.add(447, { 586: 781, 587: flags, 588: [0, 1] });
  const path = paths(b, add, target);
  const ink = trimmed ? add(24, { 5: target, 47: 9 }) : add(20, { 5: target });
  add(18, { 5: ink, 37: rgb("119f8c") });
  if (trimmed) add(47, { 5: ink, 114: 0.2, 115: 0.7, 117: 1 });
  const follower = add(3, { 4: "follower", 5: 0, 13: 13, 14: 12 });
  b.add(447, { 586: 13, 587: 0, 588: [0, 1] });
  add(7, { 5: follower, 20: 10, 21: 10 });
  const paint = add(20, { 5: follower });
  add(18, { 5: paint, 37: rgb("e8256b") });
  if (clip) {
    const layer = add(3, { 5: 0, 13: 180, 14: 140 });
    add(7, { 5: layer, 20: 150, 21: 150 });
    const fill = add(20, { 5: layer });
    add(18, { 5: fill, 37: rgb("5751cc") });
    add(42, { 5: layer, 92: group, 94: 1 });
  }
  if (constrained) {
    const source = add(2, { 5: 0, 16: 2, 17: 3 });
    add(88, { 5: target, 173: source, 172: 1 });
  }
  if (animated) b.clip("time", 60, [[path, 20, [[0, 60], [60, 100]]]], 0);
  machine(b, animated);
  return { bytes: packBoards([b], settings), follower };
}

function player(bytes) {
  const m = new Movie(bytes);
  m.select(0, -1, 0);
  return m;
}

const markerX = (m, follower) => m.picture().draws.find((d) => d.id === follower).transform.x;

test("a bound number takes the length of a shape and follows its paths", () => {
  for (const flags of [1, 2, 3, 5, 7, 10, 14]) {
    const { bytes, follower } = lengthBoard({ flags });
    const m = player(bytes);
    try {
      assert.deepEqual(m.board.warnings, []);
      const length = () => m.vmGet("length").number;
      assert.equal(length(), 200);
      assert.equal(markerX(m, follower), 200);
      // The width comes from the same model in the same frame as the length.
      for (const [edge, expected] of [[100, 280], [33, 146], [0, 80], [145, 370]]) {
        m.vmSetNumber("edge", edge);
        m.picture(0);
        assert.equal(length(), expected, `flags=${flags}`);
        assert.equal(m.componentProp("target", 781), expected);
        assert.equal(markerX(m, follower), expected);
      }
      m.vmSetNumber("length", 26);
      m.picture(0);
      assert.equal(length(), 26, "an unchanged path does not replay a write");
      assert.equal(m.componentProp("target", 781), 370, "length is read-only");
    } finally {
      m.dispose();
    }
  }
});

test("a source-to-target binding cannot set a computed length", () => {
  const m = player(lengthBoard({ flags: 0 }).bytes);
  try {
    m.vmSetNumber("length", 42);
    m.picture(0);
    assert.equal(m.vmGet("length").number, 42);
    assert.equal(m.componentProp("target", 781), 200);
  } finally {
    m.dispose();
  }
});

test("length sums transformed paths before stroke or trim", () => {
  const compound = (b, add, shape) => {
    rectangle(60, 40)(b, add, shape);
    add(7, { 5: shape, 13: -55, 15: 0.6, 20: 20, 21: 30 });
  };
  const cases = [
    ["nonuniform", { shape: { 16: 2, 17: 0.5 } }, 280],
    ["constrained", { constrained: true }, 480],
    ["mirrored", { node: { 16: -2, 17: 3 } }, 480],
    ["rotated", { node: { 15: 0.42, 16: 1.7, 17: 0.75 }, shape: { 15: 0.75 } }, 263.9523620605469],
    ["trimmed stroke", { trimmed: true }, 200],
    ["rounded", { paths: rectangle(60, 40, { 31: 12 }) }, 178.54734802246094],
    ["oval", { paths: ellipse(100, 45) }, 235.38284301757812],
    ["closed", { paths: polyline([[5, { 24: 0, 25: 0 }], [5, { 24: 60, 25: 0 }], [5, { 24: 60, 25: 80 }]], 1) }, 240],
    ["open", { paths: polyline([[5, { 24: 0, 25: 0 }], [5, { 24: 60, 25: 0 }], [5, { 24: 60, 25: 80 }]]) }, 140],
    ["curves", { paths: polyline([[6, { 24: 0, 25: 0, 86: 0, 87: 45 }], [6, { 24: 100, 25: 50, 84: 3.1416, 85: 72 }], [5, { 24: 150, 25: 10 }]]) }, 181.00241088867188],
    ["compound", { shape: { 16: 1.2, 17: 0.9 }, paths: compound }, 320.8515625],
    ["empty", { paths: polyline([]) }, 0],
    ["single", { paths: polyline([[5, { 24: 0, 25: 0 }]]) }, 0],
    ["point", { paths: rectangle(0, 0, {}, false) }, 0],
  ];
  for (const [name, options, expected] of cases) {
    const m = player(lengthBoard(options).bytes);
    try {
      const actual = m.vmGet("length").number;
      assert.ok(Math.abs(actual - expected) < 0.002, `${name}: ${actual} vs ${expected}`);
    } finally {
      m.dispose();
    }
  }
});

test("opacity defers the local path except when a clip needs it", async () => {
  for (const clip of [false, true]) {
    const { bytes } = lengthBoard({ opacityBound: true, clip });
    const steps = [
      ["alpha", 1, 200], ["edge", 74, 228], ["alpha", 0, 228],
      ["edge", 99, clip ? 278 : 228], ["alpha", 1, 278],
    ].map(([name, value, length]) => ({
      update(vm, m) {
        vm.number(name).value = value;
        m.vmSetNumber(name, value);
      },
      inspect({ movie }) {
        assert.equal(movie.vmGet("length").number, length);
        assert.equal(movie.componentProp("target", 781), length);
      },
    }));
    assertStrictPixels("deferred path", await compare(bytes, { machine: 0, bind: true, steps }));
  }
});

test("a width edit overrides just that axis of a layout-sized path", async () => {
  const { bytes } = lengthBoard({ layout: true });
  const steps = [[60, 190], [74, 194], [60, 166], [0, 46]].map(([width, length]) => ({
    update(vm, m) {
      vm.number("edge").value = width;
      m.vmSetNumber("edge", width);
    },
    inspect({ movie }) {
      assert.equal(movie.vmGet("length").number, length);
    },
  }));
  assertStrictPixels("placed path", await compare(bytes, { machine: 0, bind: true, steps }));
});

test("an animated path reports its length in the frame that plays it", () => {
  const { bytes, follower } = lengthBoard({ paths: rectangle(60, 40, {}, false), animated: true });
  const m = player(bytes);
  try {
    assert.equal(m.vmGet("length").number, 200);
    // The width runs from 60 to 100 over one second: at 0.1 it is 64, at
    // 0.25 it is 70, at 0.5 it is 80, and then 100.
    for (const [dt, expected] of [[0.1, 208], [0.15, 220], [0.25, 240], [0.5, 280]]) {
      m.picture(dt);
      assert.equal(m.vmGet("length").number, expected);
      assert.equal(markerX(m, follower), expected);
    }
  } finally {
    m.dispose();
  }
});

test("a list path is a source of length", () => {
  const b = new Board("Shape", 200, 200, { 236: 0, 583: 0 });
  b.add(3, { 4: "path", 5: 0 });
  b.add(447, { 586: 781, 587: 1, 588: [0, 1] });
  b.add(619, { 5: 1, 32: 1 });
  b.add(447, { 586: 874, 588: [0, 0] });
  machine(b);
  const corner = [[435, { 557: "corner" }], [431, { 557: "x", 875: 1 }], [431, { 557: "y", 875: 2 }]];
  const m = player(packBoards([b], [[435, { 557: "Settings" }], [434, { 557: "lis" }], [431, { 557: "length" }], ...corner]));
  try {
    const length = () => m.vmGet("length").number;
    assert.equal(length(), 0);
    const corners = [[10, 10], [190, 10], [10, 190]];
    for (const [i, [x, y]] of corners.entries()) {
      m.vmListInsert("lis", i, "corner");
      m.vmSetNumber(`lis/${i}/x`, x);
      m.vmSetNumber(`lis/${i}/y`, y);
    }
    function around(points) {
      return points.reduce((sum, [x, y], i) => {
        const [a, b] = points[(i + 1) % points.length];
        return sum + Math.hypot(x - a, y - b);
      }, 0);
    }
    m.picture(0);
    assert.ok(Math.abs(length() - around(corners)) < 0.01, length());
    m.vmSetNumber("lis/1/y", 130);
    m.picture(0);
    assert.ok(Math.abs(length() - around([[10, 10], [190, 130], [10, 190]])) < 0.01, length());
  } finally {
    m.dispose();
  }
});
