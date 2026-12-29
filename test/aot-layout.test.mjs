import assert from "node:assert/strict";
import test from "node:test";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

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
