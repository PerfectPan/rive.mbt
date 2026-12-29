import assert from "node:assert/strict";
import test from "node:test";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, packBoards, rgb } from "../tools/artboards/format.mjs";
import { strokeBoard } from "./aot-fixtures.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function slotBoard(setup = () => {}) {
  const b = new Board("Slot", 120, 80);
  const shape = b.rect(0, 10, 10, 40, 30, 0, "3366CC");
  const slot = b.add(9, { 5: shape.id });
  setup(b, { shape, slot });
  return b;
}

test("AOT rejects malformed bindable slots and unauthorized board warnings", async () => {
  const missing = new Board("Missing", 120, 80);
  missing.rect(0, 10, 10, 40, 30, 0, "3366CC");
  missing.add(9, {});
  await assert.rejects(compile(missing.bytes(), { static: true }),
    compileError(/invalid bindable slot parent/));
  const wrongParent = new Board("Wrong parent", 120, 80);
  const group = wrongParent.group("Group");
  wrongParent.add(9, { 5: group });
  await assert.rejects(compile(wrongParent.bytes(), { static: true }),
    compileError(/unsupported bindable slot parent/));
  const extra = new Board("Extra", 120, 80);
  const extraShape = extra.rect(0, 10, 10, 40, 30, 0, "3366CC");
  extra.add(9, { 5: extraShape.id, 4: "Slot" });
  await assert.rejects(compile(extra.bytes(), { static: true }),
    compileError(/unsupported property 4 on BindableProperty/));
  await assert.rejects(compile(slotBoard((b, { shape }) => {
    b.add(9, { 5: shape.id });
  }).bytes(), { static: true }), compileError(/duplicate bindable slot/));
  await assert.rejects(compile(slotBoard((b, { slot }) => {
    b.add(2, { 5: slot, 4: "Child" });
  }).bytes(), { static: true }), compileError(/bindable slot has children/));
  await assert.rejects(compile(slotBoard((b, { slot }) => {
    b.clip("Move", 60, [[slot, 13, [[0, 0], [60, 10]]]], 0);
  }).bytes(), { static: true }), compileError(/bindable slot reference/));
  const late = new Board("Late", 120, 80);
  const lateShape = late.rect(0, 10, 10, 40, 30, 0, "3366CC");
  late.clip("Idle", 60, [], 0);
  late.add(9, { 5: lateShape.id });
  await assert.rejects(compile(late.bytes(), { static: true }),
    compileError(/misplaced bindable slot/));
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const bad = new Board("Bad", 120, 80);
  bad.rect(0, 10, 10, 40, 30, 0, "3366CC");
  bad.add(9, {});
  await assert.rejects(compile(packBoards([plain, bad]), { board: 0 }),
    compileError(/invalid bindable slot parent/));
  for (const kind of [43, 92, 409]) {
    await assert.rejects(compile(slotBoard((b) => {
      b.add(kind, { 5: 0 });
    }).bytes(), { static: true }), compileError(/unsupported bindable slot feature/));
  }
  await assert.rejects(compile(slotBoard((b, { shape }) => {
    b.add(114, { 224: shape.id, 225: 6 });
  }).bytes(), { static: true }), compileError(/unsupported bindable slot feature/));
  await assert.rejects(compile(slotBoard((b) => {
    b.add(435, { 557: "Model" });
  }).bytes(), { static: true }), compileError(/unsupported record 435/));
  await assert.rejects(compile(slotBoard((b) => {
    b.add(447, { 586: 0 });
  }).bytes(), { static: true }), compileError(/unsupported record 447/));
  const fillRule = slotBoard((b, { shape }) => {
    const fill = b.add(20, { 5: shape.id, 40: 3 });
    b.add(18, { 5: fill, 37: rgb("3366CC") });
  });
  await assert.rejects(compile(fillRule.bytes(), { static: true }),
    compileError(/unsupported FillRule/));
});

test("AOT rejects invalid stroke width animation targets and non-scaling strokes", async () => {
  const { b: nonScaling } = strokeBoard({
    width: 10, nonScaling: true, keys: [[0, 10], [60, 10]],
  });
  await assert.rejects(compile(nonScaling.bytes(), { clip: 0 }),
    compileError(/unsupported invisible or non-scaling paint/));
  await assert.rejects(compile(strokeBoard({ width: 0 }).b.bytes(), { static: true }),
    compileError(/unsupported invisible or non-scaling paint/));
  const { b: fillTarget, fillId } = strokeBoard({ fill: true });
  fillTarget.clip("Bad", 60, [[fillId, 47, [[0, 5], [60, 5]]]], 0);
  await assert.rejects(compile(fillTarget.bytes(), { clip: 0 }),
    compileError(/unsupported animated property 47/));
  const { b: unselected, fillId: extraFill } = strokeBoard({
    width: 10, fill: true, keys: [[0, 10], [30, 10]], duration: 30,
  });
  unselected.clip("Extra", 30, [[extraFill, 47, [[0, 5], [30, 5]]]], 0);
  await assert.rejects(compile(unselected.bytes(), { clip: 0 }),
    compileError(/unsupported animated property 47/));
});

function curveBoard(curve) {
  const b = new Board("Curve", 120, 80);
  const shape = b.rect(0, 10, 10, 40, 30, 0, "3366CC");
  const slot = b.add(9, { 5: shape.id });
  const interp = b.add(28, { 5: 0, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  const at = curve === "slot" ? slot : curve === "absent" ? 0xffffffff : interp;
  b.clip("Move", 60, [[shape.id, 13, [[0, 10, 2, at], [60, 50]]]], 0);
  return b;
}

test("AOT rejects inert slots referenced as interpolators on unselected boards", async () => {
  await compile(curveBoard("interp").bytes(), { clip: 0 });
  await compile(curveBoard("absent").bytes(), { clip: 0 });
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  await assert.rejects(compile(packBoards([plain, curveBoard("slot")]), { board: 0 }),
    compileError(/bindable slot reference/));
});
