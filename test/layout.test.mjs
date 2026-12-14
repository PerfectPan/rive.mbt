import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../web/runtime.mjs";
import { drawFrame } from "../web/canvas.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

const assertStrictPixels = (label, samples) => {
  for (const [i, sample] of samples.entries()) {
    assert.ok(
      sample.mean < 0.12 && sample.fraction < 0.003,
      `${label} frame ${i}: mean=${sample.mean.toFixed(6)}, fraction=${sample.fraction.toFixed(6)}`,
    );
  }
};

function addLayoutBox(board, parent, name, {
  width = 0,
  height = 0,
  clip = false,
  fill,
  stroke,
  fracW,
  fracH,
  flags,
  style = {},
} = {}) {
  const id = board.add(409, {
    4: name,
    5: parent,
    7: width,
    8: height,
    196: clip,
    706: fracW,
    707: fracH,
    129: flags,
  });
  const sid = board.add(420, { 5: id, ...style });
  board.records[id + 1][1][494] = sid;
  if (fill) board.paint(id, fill);
  if (stroke) board.paint(id, stroke[0], stroke[1]);
  return { id, sid };
}

test("flex row/column, reverse, RTL, gap, percent, fill, padding, margin, alignment, wrap, absolute, display:none, rounded clip match official pixels", async () => {
  // 1. Flex row with padding, gap, fill weights, spaceBetween, absolute badge, display:none, rounded background + clip
  const b = new Board("FlexCore", 400, 260);
  b.paint(0, "1e293b");
  const rootStyle = b.add(420, {
    5: 0,
    598: 0, // Column
    512: 20, 617: 1, // padL=20
    513: 20, 618: 1, // padR=20
    514: 16, 619: 1, // padT=16
    515: 16, 620: 1, // padB=16
    499: 14, 626: 1, // gapV=14
  });
  b.records[1][1][494] = rootStyle;

  // Row 1: fill width, fixed height 90, row + gapH=12, rounded + clip
  const row1 = addLayoutBox(b, 0, "Row1", {
    height: 90,
    clip: true,
    fill: "334155",
    style: {
      598: 2, // Row
      655: 1, // fill width
      498: 12, 625: 1, // gapH=12
      512: 10, 617: 1, 513: 10, 618: 1, 514: 10, 619: 1, 515: 10, 620: 1,
      639: true, 640: 14, // rounded 14px
    },
  });
  // Child 1a: fixed 80x70
  addLayoutBox(b, row1.id, "FixedA", {
    width: 80, height: 70, fill: "f97316",
    style: { 639: true, 640: 8 },
  });
  // Child 1b: display:none (must take 0 space and hide nested child)
  const hidden = addLayoutBox(b, row1.id, "HiddenB", {
    width: 120, height: 70, fill: "ef4444",
    style: { 596: 1 },
  });
  addLayoutBox(b, hidden.id, "HiddenChild", { width: 40, height: 40, fill: "ffffff" });
  // Child 1c: fill width (weight 1), fill height
  addLayoutBox(b, row1.id, "FillC", {
    fill: "38bdf8", fracW: 1,
    style: { 655: 1, 656: 1 },
  });
  // Child 1d: fill width (weight 2), fill height, overflows clip if child shape exceeds box
  const fillD = addLayoutBox(b, row1.id, "FillD", {
    fill: "22c55e", fracW: 2,
    style: { 655: 1, 656: 1 },
  });
  // Child shape inside FillD (propagates FillD's solved size)
  b.rect(fillD.id, 0, 0, 10, 10, 0, "15803d");
  // Set rectangle origin to top-left so propagated size aligns cleanly with FillD
  b.records[b.records.length - 2][1][123] = 0;
  b.records[b.records.length - 2][1][124] = 0;

  // Row 2: flex-wrap with percent width children + RTL direction + margin
  const row2 = addLayoutBox(b, 0, "Row2", {
    height: 110,
    fill: "0f172a",
    style: {
      598: 2, // Row
      599: 2, // RTL
      604: 1, // Wrap
      655: 1, // fill width
      498: 10, 625: 1,
      499: 8, 626: 1,
      512: 8, 617: 1, 513: 8, 618: 1, 514: 8, 619: 1,
    },
  });
  for (let i = 0; i < 4; i++) {
    addLayoutBox(b, row2.id, `Tile${i}`, {
      width: 30, height: 40, fill: i % 2 === 0 ? "a855f7" : "ec4899",
      style: { 607: 2 }, // 30% width
    });
  }

  // Absolute overlay pinned to right=12, bottom=12 of Artboard
  addLayoutBox(b, 0, "AbsBadge", {
    width: 36, height: 24, fill: "facc15",
    style: {
      597: 2, // absolute
      517: 12, 622: 1, // right=12
      519: 12, 624: 1, // bottom=12
      639: true, 640: 6,
    },
  });

  // Free shape directly on root Artboard must NOT be moved by Artboard's layout style
  b.oval(0, 350, 32, 20, 20, "e2e8f0");

  const bytes = b.bytes();
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
  movie.select(0);
  const p1 = movie.picture(0);
  const p2 = movie.picture();
  // Repeated picture() reads must be idempotent (no state accumulation).
  assert.deepEqual(p2.layouts, p1.layouts);
  assert.ok(!p1.layouts.some((l) => l.name === "HiddenB" || l.name === "HiddenChild"));

  const abs = p1.layouts.find((l) => l.name === "AbsBadge");
  assert.ok(Math.abs(abs.x - (400 - 12 - 36)) < 0.01 && Math.abs(abs.y - (260 - 12 - 24)) < 0.01);

  assertStrictPixels("flex-core", await compare(bytes));
});

test("animated layout dimensions and gap reflow cleanly and match official pixels", async () => {
  const b = new Board("AnimLayout", 320, 160);
  b.paint(0, "111827");
  const rs = b.add(420, {
    5: 0,
    598: 2, // Row
    632: 4, // center
    498: 8, 625: 1,
    512: 16, 617: 1, 513: 16, 618: 1,
  });
  b.records[1][1][494] = rs;

  const boxA = addLayoutBox(b, 0, "BoxA", { width: 60, height: 60, fill: "3b82f6" });
  const boxB = addLayoutBox(b, 0, "BoxB", { width: 60, height: 60, fill: "10b981" });
  const boxC = addLayoutBox(b, 0, "BoxC", { width: 60, height: 60, fill: "f59e0b" });

  b.clip("Grow", 60, [
    [boxA.id, 7, [[0, 60], [60, 120]]],
    [rs, 498, [[0, 8], [60, 28]]],
  ], 0);

  const bytes = b.bytes();
  const movie = new Movie(bytes);
  movie.select(0, 0, -1);
  const p0 = movie.picture(0);
  const p1 = movie.picture(0.5);
  const a0 = p0.layouts.find((l) => l.name === "BoxA");
  const a1 = p1.layouts.find((l) => l.name === "BoxA");
  const c0 = p0.layouts.find((l) => l.name === "BoxC");
  const c1 = p1.layouts.find((l) => l.name === "BoxC");
  assert.ok(a1.width > a0.width + 25);
  assert.ok(c1.x > c0.x + 15);
  // Suppress unused variable warning for boxB/boxC
  assert.ok(boxB.id > 0 && boxC.id > 0);

  assertStrictPixels("anim-layout", await compare(bytes, {
    clip: 0,
    steps: [{ dt: 0 }, { dt: 0.5 }, { dt: 0.5 }],
  }));
});

test("NestedArtboardLayout (452) and NestedArtboardLeaf (451) reflow child layout and match official pixels", async () => {
  // Child artboard (index 1): flex row with two fill children that adapt to child board width
  const child = new Board("Card", 100, 60);
  child.paint(0, "1e293b");
  const cs = child.add(420, {
    5: 0,
    598: 2, // Row
    498: 8, 625: 1,
    512: 8, 617: 1, 513: 8, 618: 1, 514: 8, 619: 1, 515: 8, 620: 1,
  });
  child.records[1][1][494] = cs;
  addLayoutBox(child, 0, "Left", { fill: "38bdf8", style: { 655: 1, 656: 1 } });
  addLayoutBox(child, 0, "Right", { fill: "f43f5e", style: { 655: 1, 656: 1 } });

  // Root artboard (index 0): Column containing a NestedArtboardLayout (452) and a LayoutComponent wrapping NestedArtboardLeaf (451, fit=layout)
  const root = new Board("Host", 320, 220);
  root.paint(0, "0f172a");
  const rs = root.add(420, {
    5: 0,
    598: 0, // Column
    499: 16, 626: 1,
    512: 20, 617: 1, 513: 20, 618: 1, 514: 16, 619: 1, 515: 16, 620: 1,
  });
  root.records[1][1][494] = rs;

  // 452: fill width (280px), fixed height 80px
  root.add(452, {
    4: "NestedLayout",
    5: 0,
    197: 1,
    663: 280, 665: 1, 667: 1, // fill width
    664: 80, 666: 1, 668: 0, // fixed height 80
  });

  // 409 wrapping 451 (NestedArtboardLeaf, fit=7 layout)
  const leafHost = addLayoutBox(root, 0, "LeafSlot", {
    height: 80,
    style: { 655: 1 },
  });
  root.add(451, {
    4: "LeafCard",
    5: leafHost.id,
    197: 1,
    538: 7, // Fit::layout
    644: 0, 645: 0,
  });

  const bytes = packBoards([root, child]);
  const movie = new Movie(bytes);
  assert.deepEqual(movie.info.boards[0].warnings, []);
  movie.select(0);
  const pic = movie.picture(0);
  const nestedBox = pic.layouts.find((l) => l.name === "NestedLayout");
  assert.ok(nestedBox && Math.abs(nestedBox.width - 280) < 0.01 && Math.abs(nestedBox.height - 80) < 0.01);

  assertStrictPixels("nested-layout-451-452", await compare(bytes));
});

test("Text inside LayoutComponent adopts container box and dynamic text updates trigger Hug relayout", () => {
  const b = new Board("TextLayout", 360, 140);
  b.paint(0, "111827");
  const rs = b.add(420, {
    5: 0,
    598: 2, // Row
    498: 12, 625: 1,
    512: 12, 617: 1, 514: 12, 619: 1,
  });
  b.records[1][1][494] = rs;

  // Hug box containing Text
  const hug = addLayoutBox(b, 0, "HugBadge", {
    fill: "1d4ed8",
    style: {
      655: 2, 656: 2, // hug W & H
      512: 8, 617: 1, 513: 8, 618: 1, 514: 6, 619: 1, 515: 6, 620: 1,
    },
  });
  const t1 = b.add(134, { 5: hug.id });
  const s1 = b.add(137, { 5: t1, 274: 20 });
  b.paint(s1, "ffffff");
  b.add(135, { 4: "BadgeText", 5: t1, 272: s1, 268: "Hi" });

  // Fixed sibling right next to HugBadge + fitFontSize text inside it
  const sibling = addLayoutBox(b, 0, "Sibling", {
    width: 120, height: 60, fill: "334155",
  });
  const t2 = b.add(134, { 5: sibling.id, 287: 5 }); // overflow=fitFontSize
  const s2 = b.add(137, { 5: t2, 274: 48 });
  b.paint(s2, "f8fafc");
  b.add(135, { 4: "FitText", 5: t2, 272: s2, 268: "Long title inside fixed layout box" });

  const movie = new Movie(b.bytes());
  movie.select(0);
  const p0 = movie.picture(0);
  const hug0 = p0.layouts.find((l) => l.name === "HugBadge");
  const sib0 = p0.layouts.find((l) => l.name === "Sibling");
  const fitDraw = p0.draws.find((d) => d.text && d.id === t2);
  assert.ok(fitDraw);
  assert.equal(fitDraw.text.sizing, 2);
  assert.equal(fitDraw.text.width, 120);
  assert.equal(fitDraw.text.height, 60);

  // Updating text expands HugBadge and shifts Sibling to the right immediately
  assert.equal(movie.setTextRun("BadgeText", "Expanded 中文 Label"), true);
  const p1 = movie.picture();
  const hug1 = p1.layouts.find((l) => l.name === "HugBadge");
  const sib1 = p1.layouts.find((l) => l.name === "Sibling");
  assert.ok(hug1.width > hug0.width + 60);
  assert.ok(sib1.x > sib0.x + 60);

  // Render on Canvas to confirm visible pixels
  const canvas = createCanvas(360, 140);
  drawFrame(canvas.getContext("2d"), movie.board, p1);
  const { data } = canvas.getContext("2d").getImageData(0, 0, 360, 140);
  let visible = 0;
  for (let i = 3; i < data.length; i += 4) if (data[i] > 10) visible++;
  assert.ok(visible > 1000);
});

test("wide 3-level nested layout grid (>256 legitimate instances) loads and renders while exponential DAG remains bounded", () => {
  // Leaf icon board (index 3)
  const icon = new Board("Icon", 16, 16);
  icon.paint(0, "38bdf8");

  // Cell widget board (index 2): 4 NestedArtboardLeaf icons in a row
  const cell = new Board("Cell", 80, 20);
  const cellStyle = cell.add(420, { 5: 0, 598: 2 });
  cell.records[1][1][494] = cellStyle;
  for (let i = 0; i < 4; i++) {
    const slot = addLayoutBox(cell, 0, `IconSlot${i}`, { width: 16, height: 16 });
    cell.add(451, { 5: slot.id, 197: 3, 538: 1 });
  }

  // Planet card board (index 1): 8 NestedArtboardLayout cells
  const card = new Board("PlanetCard", 160, 160);
  const cardStyle = card.add(420, { 5: 0, 598: 0 });
  card.records[1][1][494] = cardStyle;
  for (let i = 0; i < 8; i++) {
    card.add(452, { 5: 0, 197: 2, 663: 80, 664: 20, 665: 1, 666: 1 });
  }

  // Root grid board (index 0): 8 PlanetCard instances => 8 + 64 + 256 = 328 legitimate instances (depth 3, 20 decl edges)
  const grid = new Board("PlanetsGrid", 640, 320);
  grid.paint(0, "0f172a");
  const gridStyle = grid.add(420, { 5: 0, 598: 2, 604: 1 });
  grid.records[1][1][494] = gridStyle;
  for (let i = 0; i < 8; i++) {
    grid.add(452, { 4: `Planet${i}`, 5: 0, 197: 1, 663: 160, 664: 160, 665: 1, 666: 1 });
  }
  // Unassigned NestedArtboard slot (omitted artboardId 197) must not fail load
  grid.add(92, { 5: 0, 13: 10, 14: 10 });

  const movie = new Movie(packBoards([grid, card, cell, icon]));
  movie.select(0);
  const pic = movie.picture(0);
  assert.ok(pic.draws.length > 256);
  assert.equal(pic.layouts.filter((l) => l.name.startsWith("Planet")).length, 8);
  assert.deepEqual(movie.picture().layouts, pic.layouts);

  // Exponential 2-way DAG via NestedArtboardLayout (452) must still be rejected by instance limit
  const bomb = [];
  for (let i = 0; i < 10; i++) {
    const brd = new Board("B" + i, 50, 50);
    if (i < 9) {
      brd.add(452, { 5: 0, 197: i + 1, 663: 20, 664: 20, 665: 1, 666: 1 });
      brd.add(452, { 5: 0, 197: i + 1, 663: 20, 664: 20, 665: 1, 666: 1 });
    } else {
      brd.paint(0, "ff0000");
    }
    bomb.push(brd);
  }
  assert.throws(() => new Movie(packBoards(bomb)), /instance limit/);
});

test("Stack uses the same aligned, offset boxes for drawing and pointer hits", async () => {
  const b = new Board("StackVisual", 200, 160);
  b.paint(0, "0f172a");
  const rootStyle = b.add(420, {
    5: 0,
    1059: 2, // Stack
    632: 4, // Center
  });
  b.records[1][1][494] = rootStyle;

  // Draw order is reverse child order: add foreground first, then fill background.
  const foreground = addLayoutBox(b, 0, "Foreground", {
    width: 40, height: 32, fill: "ef4444",
    style: { 516: 15, 621: 1, 518: 5, 623: 1 },
  });
  addLayoutBox(b, 0, "BadgeRight", {
    width: 24, height: 20, fill: "22c55e",
    style: { 1046: 9 }, // YGJustifyEnd
  });
  addLayoutBox(b, 0, "ClampedFill", {
    width: 30, fill: "f59e0b",
    style: { 656: 1, 501: 50, 630: 1, 613: 3, 509: 10, 614: 1 },
  });
  addLayoutBox(b, 0, "FillBg", {
    fill: "38bdf8",
    style: { 655: 1, 656: 1 },
  });

  b.add(53, { 55: "Stack input" });
  b.add(59, { 138: "pressed", 141: 0 });
  b.add(57);
  b.add(63);
  b.add(114, { 224: foreground.id, 225: 2 });
  b.add(117, { 227: 0, 228: 1 });

  const bytes = b.bytes();
  const movie = new Movie(bytes);
  const w = new Set(movie.info.boards[0].warnings);
  assert.ok(!w.has("LayoutStack"));
  movie.select(0, -1, 0);
  const pic = movie.picture(0);
  const fg = pic.layouts.find((l) => l.name === "Foreground");
  const badge = pic.layouts.find((l) => l.name === "BadgeRight");
  const clamped = pic.layouts.find((l) => l.name === "ClampedFill");
  const bg = pic.layouts.find((l) => l.name === "FillBg");
  assert.deepEqual([fg.x, fg.y, fg.width, fg.height], [95, 69, 40, 32]);
  assert.deepEqual([badge.x, badge.y, badge.width, badge.height], [176, 70, 24, 20]);
  assert.deepEqual([clamped.x, clamped.y, clamped.width, clamped.height], [160, 0, 30, 50]);
  assert.deepEqual([bg.x, bg.y, bg.width, bg.height], [0, 0, 200, 160]);
  assertStrictPixels("stack_visual", await compare(bytes, { machine: 0 }));

  // The unshifted center would hit (90, 80) and miss (130, 80).
  assert.equal(movie.pointerDown(90, 80), false);
  movie.pointerUp(90, 80);
  assert.equal(movie.picture().inputs[0], 0);
  assert.equal(movie.pointerDown(130, 80), true);
  assert.equal(movie.picture().inputs[0], 1);
  movie.dispose();
});

test("Grid uses the last column for both a painted cell and its listener", async () => {
  const board = new Board("Grid input", 200, 120);
  board.paint(0, "131925");
  const { id } = addLayoutBox(board, 0, "Grid", {
    width: 200, height: 120, style: { 1059: 1, 498: 8, 625: 1 },
  });
  board.add(1058, { 5: id, 1062: 1, 1063: 20, 1064: 2, 1065: 80 });
  board.add(1058, { 5: id, 1062: 3, 1063: 1 });
  for (let i = 0; i < 2; i++) board.add(1058, { 5: id, 1061: 1, 1062: 1, 1063: 60 });
  const cell = addLayoutBox(board, id, "Target", { fill: "f97316", style: { 655: 1, 656: 1 } });
  // Why: signed grid lines use ZigZag encoding on the wire. Column -1 and row 2 become 1 and 4.
  board.add(1068, { 5: cell.id, 1047: 1, 1048: 4 });
  board.add(53, { 55: "Press" });
  board.add(59, { 138: "pressed", 141: 0 });
  board.add(57);
  board.add(63);
  board.add(114, { 224: cell.id, 225: 2 });
  board.add(117, { 227: 0, 228: 1 });

  const bytes = board.bytes();
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    const { x, y, width, height } = movie.picture(0).layouts[1];
    assert.deepEqual([x, y, width, height], [88, 60, 112, 60]);
    assertStrictPixels("Grid input", await compare(bytes, { machine: 0 }));
    assert.equal(movie.pointerDown(84, 90), false);
    movie.pointerUp(84, 90);
    assert.equal(movie.picture().inputs[0], 0);
    assert.equal(movie.pointerDown(90, 90), true);
    assert.equal(movie.picture().inputs[0], 1);
  } finally {
    movie.dispose();
  }
});

test("layout clips apply to direct paints and stop before the foreground layer", async () => {
  const board = new Board("Fractional clip", 160, 100);
  board.paint(0, "131925");
  const { id } = addLayoutBox(board, 0, "Container", {
    width: 160, height: 100, clip: true, style: { 1059: 2, 632: 4 },
  });
  const cell = addLayoutBox(board, id, "Cell", {
    width: 85, height: 57, clip: true, fill: "1083a5",
  });
  // Why: for an integer-aligned fill, omitting the component's own clip can
  // produce identical pixels. Half-pixel edges expose the missing coverage.
  assertStrictPixels("Fractional clip", await compare(board.bytes()));
  const end = board.records.length;
  board.paint(cell.id, "d65658", 4);
  assertStrictPixels("Direct stroke", await compare(board.bytes()));

  board.records.length = end;
  const foreground = board.add(513, { 5: cell.id });
  board.paint(foreground, "d65658", 4);
  const movie = new Movie(board.bytes());
  try {
    movie.select(0);
    assert.ok(!movie.board.warnings.includes("ForegroundLayoutDrawable"));
    const draws = movie.picture(0).draws.filter(d => d.id === cell.id || d.id === foreground);
    assert.deepEqual(draws.map(d => [d.paints[0].width, d.masks.length]), [[0, 2], [4, 1]]);
    assert.deepEqual(draws[0].masks[0], draws[1].masks[0]);
    assertStrictPixels("Foreground stroke", await compare(board.bytes()));
  } finally {
    movie.dispose();
  }
});

test("orphan scrollbars and unknown physics keep diagnostics", () => {
  const board = new Board("Incomplete scrolling", 200, 200);
  const track = board.add(409, { 5: 0, 7: 20, 8: 200 });
  const thumb = board.add(409, { 5: track, 7: 20, 8: 40 });
  board.add(522, { 5: thumb, 725: 99 });
  const viewport = board.add(409, { 5: 0, 7: 200, 8: 200 });
  const content = board.add(409, { 5: viewport, 7: 200, 8: 500 });
  board.add(521, { 5: content, 726: 7 });
  const movie = new Movie(board.bytes());
  try {
    assert.ok(movie.info.boards[0].warnings.includes("ScrollBarConstraint"));
    assert.ok(movie.info.boards[0].warnings.includes("ScrollPhysics"));
  } finally {
    movie.dispose();
  }
});

test("a grid without tracks and scroll without a constraint retain their warnings", () => {
  const b = new Board("WarnLayout", 200, 100);
  addLayoutBox(b, 0, "GridBox", {
    width: 80, height: 40, fill: "64748b",
    style: { 1059: 1, 605: 2 }, // Grid + Scroll
  });
  addLayoutBox(b, 0, "StackBox", {
    width: 80, height: 40, fill: "94a3b8",
    style: { 1059: 2 }, // Stack (supported)
  });
  const movie = new Movie(b.bytes());
  const w = new Set(movie.info.boards[0].warnings);
  assert.ok(w.has("LayoutGrid"));
  assert.ok(!w.has("LayoutStack"));
  assert.ok(w.has("LayoutScroll"));
  movie.select(0);
  const pic = movie.picture(0);
  assert.equal(pic.layouts.length, 2);
});
