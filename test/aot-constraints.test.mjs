import assert from "node:assert/strict";
import test from "node:test";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, packBoards, stored, write } from "../tools/artboards/format.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function scene(name = "Constraint") {
  const b = new Board(name, 160, 100);
  const owner = b.rect(0, 10, 10, 40, 30, 0, "3366CC");
  const target = b.rect(0, 100, 10, 40, 30, 0, "CC6633");
  return { b, owner, target };
}

function constraintBoard(kind = 87, props = {}, setup = () => {}) {
  const value = scene();
  value.b.add(kind, { 5: value.owner.id, 173: value.target.id, ...props });
  setup(value);
  return value.b;
}

test("AOT accepts an ordinary fixed constraint scene", async () => {
  const bytes = constraintBoard().bytes();
  const { info } = await compile(bytes, { static: true });
  assert.equal(info.width, 160);
  assert.equal(info.height, 100);
});

test("AOT rejects unsupported constraint fields, references and topologies", async () => {
  await assert.rejects(
    compile(constraintBoard(87, {}, ({ b, owner }) => {
      b.records[owner.id + 1][1][5] = 99;
    }).bytes()),
    compileError(/invalid constraint component parent/),
  );
  await assert.rejects(
    compile(constraintBoard(87, { 172: 0.5 }).bytes()),
    compileError(/unsupported property 172/),
  );
  await assert.rejects(
    compile(constraintBoard(82, { 177: -1 }).bytes()),
    compileError(/invalid constraint distance/),
  );
  await assert.rejects(
    compile(constraintBoard(87, { 173: 999 }).bytes()),
    compileError(/invalid constraint target/),
  );
  await assert.rejects(
    compile(sceneBoardWithoutTarget().bytes()),
    compileError(/invalid constraint target/),
  );
  await assert.rejects(
    compile(constraintBoard(87, { 5: 0 }).bytes()),
    compileError(/invalid constraint owner/),
  );
  const wrongOwner = scene();
  const group = wrongOwner.b.group("Group");
  wrongOwner.b.add(87, { 5: group, 173: wrongOwner.target.id });
  await assert.rejects(compile(wrongOwner.b.bytes()), compileError(/constraint owner must be a shape/));
  const self = scene();
  self.b.add(87, { 5: self.owner.id, 173: self.owner.id });
  await assert.rejects(compile(self.b.bytes()), compileError(/dependent constraint target/));
  const ancestor = new Board("Ancestor", 160, 100);
  const parent = ancestor.group("Target parent");
  const owner = ancestor.rect(parent, 10, 10, 40, 30, 0, "3366CC");
  ancestor.add(87, { 5: owner.id, 173: parent });
  await assert.rejects(compile(ancestor.bytes()), compileError(/dependent constraint target/));
  const descendant = scene();
  const child = descendant.b.rect(descendant.owner.id, 0, 0, 20, 20, 0, "44AA88");
  descendant.b.add(87, { 5: descendant.owner.id, 173: child.id });
  await assert.rejects(compile(descendant.b.bytes()), compileError(/dependent constraint target/));
  const two = scene();
  two.b.add(87, { 5: two.owner.id, 173: two.target.id });
  two.b.add(88, { 5: two.owner.id, 173: two.target.id });
  await assert.rejects(compile(two.b.bytes()), compileError(/constraints require one record/));
  const hidden = scene();
  hidden.b.records[hidden.owner.id + 1][1][18] = 0;
  hidden.b.add(87, { 5: hidden.owner.id, 173: hidden.target.id });
  await assert.rejects(compile(hidden.b.bytes()), compileError(/hidden constraint owner/));
});

function sceneBoardWithoutTarget() {
  const value = scene();
  value.b.add(87, { 5: value.owner.id });
  return value.b;
}

test("AOT rejects animated, multi-board and feature-bearing constraint scenes", async () => {
  const animated = scene();
  animated.b.add(87, { 5: animated.owner.id, 173: animated.target.id });
  animated.b.clip("Move", 60, [[animated.owner.id, 13, [[0, 10], [60, 40]]]], 0);
  await assert.rejects(compile(animated.b.bytes(), { static: true }),
    compileError(/unsupported animated constraint scene/));
  const unselected = scene();
  unselected.b.add(87, { 5: unselected.owner.id, 173: unselected.target.id });
  unselected.b.clip("Idle", 60, [], 0);
  unselected.b.clip("Move", 60, [[unselected.owner.id, 13, [[0, 10], [60, 40]]]], 0);
  await assert.rejects(compile(unselected.b.bytes(), { clip: 0 }),
    compileError(/unsupported animated constraint scene/));
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const constrained = constraintBoard();
  await assert.rejects(compile(packBoards([plain, constrained]), { board: 0 }),
    compileError(/constraints require a single artboard/));
  await assert.rejects(compile(packBoards([plain, constrained]), { board: 1 }),
    compileError(/constraints require a single artboard/));
  for (const kind of [40, 47, 92, 128]) {
    await assert.rejects(compile(constraintBoard(87, {}, ({ b }) => {
      b.add(kind, { 5: 0 });
    }).bytes()), compileError(/unsupported constraint scene feature/));
  }
  await assert.rejects(compile(constraintBoard(87, {}, ({ b }) => {
    b.add(42, { 5: 0 });
  }).bytes()), compileError(/unsupported record 42/));
  await assert.rejects(compile(constraintBoard(87, {}, ({ b }) => {
    b.add(409, { 5: 0 });
  }).bytes()), compileError(/unsupported constraint scene feature LayoutComponent/));
  const badMode = scene();
  badMode.b.add(82, { 5: badMode.owner.id, 173: badMode.target.id, 177: 30, 178: 3 });
  await assert.rejects(compile(write(badMode.b.records, id => id === 178 ? "uint" : stored(id)),
    { static: true }), compileError(/invalid constraint distance mode/));
  const late = scene();
  late.b.add(31, { 55: "Idle" });
  late.b.add(87, { 5: late.owner.id, 173: late.target.id });
  await assert.rejects(compile(late.b.bytes(), { static: true }),
    compileError(/misplaced constraint/));
  const malformed = constraintBoard(87, {}, ({ b }) => {
    b.add(31, { 55: "Idle" });
    b.add(20, { 5: 0 });
  });
  await assert.rejects(compile(malformed.bytes(), { static: true }),
    compileError(/misplaced animation record 20/));
});

function followVerticesBoard(vertices) {
  const b = new Board("Follow", 160, 100);
  const owner = b.rect(0, 10, 10, 40, 30, 0, "3366CC");
  const target = b.add(3, { 5: 0, 13: 100, 14: 20 });
  if (vertices) {
    const path = b.add(16, { 5: target });
    for (const [x, y] of vertices) b.add(5, { 5: path, 24: x, 25: y });
  }
  b.add(165, { 5: owner.id, 173: target });
  return b;
}

test("AOT rejects degenerate follow path targets", async () => {
  await assert.rejects(compile(followVerticesBoard().bytes(), { static: true }),
    compileError(/constraint target requires one points path/));
  await assert.rejects(compile(followVerticesBoard([]).bytes(), { static: true }),
    compileError(/degenerate constraint path/));
  await assert.rejects(compile(followVerticesBoard([[10, 10]]).bytes(), { static: true }),
    compileError(/degenerate constraint path/));
  await assert.rejects(compile(followVerticesBoard([[10, 10], [10, 10], [60, 60]]).bytes(),
    { static: true }), compileError(/degenerate constraint path/));
  const badTarget = scene();
  const path = badTarget.b.add(16, { 5: 0 });
  badTarget.b.add(87, { 5: badTarget.owner.id, 173: path });
  await assert.rejects(compile(badTarget.b.bytes(), { static: true }),
    compileError(/constraint target must be a node or shape/));
});

function followScene({ direct = false, mutate = () => {} } = {}) {
  const b = new Board("Follow", 220, 160);
  b.rect(0, 0, 0, 220, 160, 0, "F4F4F4");
  const owner = b.rect(0, 55, 80, 37, 29, 0, "1327BD");
  const target = b.path(0, "1327BD", [[12, 8], [63, 26], [94, 13]], 2,
    { 13: 86, 14: 39, 18: 0 });
  b.add(165, { 5: owner.id, 173: direct ? target.path : target.id });
  mutate(b, owner, target);
  return b;
}

test("AOT rejects non-unit and indirect follow path targets", async () => {
  await compile(followScene().bytes(), { static: true });
  await compile(followScene({ direct: true }).bytes(), { static: true });
  for (const direct of [false, true]) {
    for (const key of [16, 17]) {
      for (const local of ["shape", "path"]) {
        for (const value of [0, 1e-6]) {
          await assert.rejects(compile(followScene({
            direct,
            mutate(b, owner, target) {
              const record = local === "shape" ? target.id : target.path;
              b.records[record + 1][1][key] = value;
            },
          }).bytes(), { static: true }), compileError(/unsupported constraint target scale/));
        }
      }
    }
  }
  await assert.rejects(compile(followScene({
    mutate(b, owner, target) {
      const group = b.group("Inner", 0, 0, target.id);
      b.path(group, "FF0000", [[0, 0], [10, 10]], 0);
    },
  }).bytes(), { static: true }), compileError(/constraint target requires one points path/));
});
