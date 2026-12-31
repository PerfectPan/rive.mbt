import assert from "node:assert/strict";
import test from "node:test";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, rgb } from "../tools/artboards/format.mjs";
import { soloBoard, soloBytes } from "./aot-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function editKey(board, edit) {
  const record = board.records.find(([kind]) => kind === 50);
  assert.ok(record, "missing Solo key record");
  edit(record);
}

test("AOT validates ordinary Solo structure and compiles hit_test_solos", async () => {
  await compile(load("hit_test_solos.riv"), { machine: 0 });
  const missingParent = new Board("Missing parent", 120, 80);
  missingParent.add(147, { 296: 1 });
  await assert.rejects(compile(missingParent.bytes(), { static: true }),
    compileError(/invalid Solo parent/));
  const wrongParent = new Board("Wrong parent", 120, 80);
  const shape = wrongParent.rect(0, 10, 10, 20, 20, 0, "CC3333");
  wrongParent.add(147, { 5: shape.id, 296: 1 });
  await assert.rejects(compile(wrongParent.bytes(), { static: true }),
    compileError(/invalid Solo parent/));
  await assert.rejects(compile(soloBytes(soloBoard({ setup: (b, { solo }) => {
    b.add(2, { 5: solo, 4: "Group" });
  } })), { static: true }), compileError(/unsupported Solo child/));
  await assert.rejects(compile(soloBytes(soloBoard({ setup: (b, { solo }) => {
    b.records[solo + 1][1][296] = 0;
  } })), { static: true }), compileError(/invalid Solo active option/));
  await assert.rejects(compile(soloBytes(soloBoard({ setup: (b, { solo }) => {
    b.records[solo + 1][1][296] = b.add(3, { 5: 0 });
  } })), { static: true }), compileError(/invalid Solo active option/));
  await assert.rejects(compile(soloBytes(soloBoard({ setup: (b, { first }) => {
    b.records[first.id + 1][1][18] = 0;
  } })), { static: true }), compileError(/unsupported Solo option opacity/));
  const unpainted = new Board("Unpainted", 120, 80);
  const solo = unpainted.add(147, { 5: 0, 13: 10, 14: 10 });
  const painted = unpainted.rect(solo, 10, 10, 20, 20, 0, "CC3333");
  const bare = unpainted.add(3, { 5: solo });
  unpainted.add(7, { 5: bare, 20: 20, 21: 20 });
  unpainted.records[solo + 1][1][296] = painted.id;
  await assert.rejects(compile(unpainted.bytes(), { static: true }),
    compileError(/unsupported Solo option paints/));
  const geometry = new Board("Geometry", 120, 80);
  const geoParts = [geometry.add(147, { 5: 0, 13: 10, 14: 10 })];
  const geoShape = geometry.rect(geoParts[0], 10, 10, 20, 20, 0, "CC3333");
  geometry.add(3, { 5: geoParts[0] });
  geometry.records[geoParts[0] + 1][1][296] = geoShape.id;
  await assert.rejects(compile(geometry.bytes(), { static: true }),
    compileError(/unsupported Solo option geometry/));
  for (const active of ["first", "second"]) {
    const badGeometry = soloBoard({ setup: (b, { solo, first, second }) => {
      b.records[solo + 1][1][296] = (active === "first" ? first : second).id;
      b.records[second.path + 1][0] = 16;
      b.records[second.path + 1][1] = { 5: second.id };
    } });
    await assert.rejects(compile(soloBytes(badGeometry), { static: true }),
      compileError(/unsupported Solo option child/));
    const badPaint = soloBoard({ setup: (b, { solo, first, second }) => {
      b.records[solo + 1][1][296] = (active === "first" ? first : second).id;
      const solid = b.records[second.color + 1];
      const fill = solid[1][5];
      solid[0] = 17;
      solid[1] = { 5: fill };
    } });
    await assert.rejects(compile(soloBytes(badPaint), { static: true }),
      compileError(/unsupported Solo option paints/));
  }
  for (const kind of [9, 43, 92]) {
    await assert.rejects(compile(soloBytes(soloBoard({ setup: (b, { first }) => {
      b.add(kind, { 5: first.id });
    } })), { static: true }), compileError(/unsupported Solo feature/));
  }
  const layout = soloBoard({ setup: (b) => {
    const rootStyle = b.add(420, {
      5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
    });
    b.records[1][1][494] = rootStyle;
    const box = b.add(409, { 4: "Box", 5: 0, 7: 100, 8: 80 });
    const style = b.add(420, { 5: box, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1 });
    b.records[box + 1][1][494] = style;
    b.rect(box, 10, 10, 60, 40, 0, "3366CC");
  } });
  await assert.rejects(compile(layout.bytes(), { static: true }),
    compileError(/unsupported Solo feature/));
});

test("AOT rejects malformed or mixed Solo animation and machines", async () => {
  await compile(soloBytes(soloBoard({ keys: true })), { clip: 0 });
  const control = soloBoard({ keys: true, machine: true });
  await compile(soloBytes(control), { machine: 0 });
  const badId = soloBoard({ keys: true, setup: (b) => {
    editKey(b, record => { record[1][122] = 99; });
  } });
  await assert.rejects(compile(soloBytes(badId), { clip: 0 }),
    compileError(/invalid Solo option id/));
  const badType = soloBoard({ keys: true, setup: (b) => {
    editKey(b, record => {
      record[0] = 30;
      record[1] = { 67: 0, 70: 1 };
    });
  } });
  await assert.rejects(compile(soloBytes(badType), { clip: 0 }),
    compileError(/invalid Solo key type/));
  const mixed = soloBoard({ setup: (b, { solo, first }) => {
    b.add(31, { 55: "Timeline 1" });
    b.add(25, { 51: solo });
    b.add(26, { 53: 296 });
    b.add(50, { 67: 0, 122: first.id });
    b.add(25, { 51: solo });
    b.add(26, { 53: 297 });
    b.add(50, { 67: 0, 122: first.id });
  } });
  await assert.rejects(compile(soloBytes(mixed), { clip: 0 }),
    compileError(/unsupported Solo animation/));
  const secondClip = soloBoard({ setup: (b) => {
    b.add(31, { 55: "One" });
    b.add(31, { 55: "Two" });
  } });
  await assert.rejects(compile(soloBytes(secondClip), { static: true }),
    compileError(/unsupported Solo timelines/));
  const multiLayer = soloBoard({ keys: true, machine: true, setup: (b) => {
    b.add(57, { 138: "Two" });
    b.add(63);
    b.add(65, { 151: 1 });
    b.add(61, { 149: 0 });
  } });
  for (const options of [{ static: true }, { clip: 0 }, { machine: 0 }]) {
    await assert.rejects(compile(soloBytes(multiLayer), options),
      compileError(/unsupported Solo layers/));
  }
  const timed = soloBoard({ keys: true, machine: true, setup: (b) => {
    const edge = b.records.find(([kind]) => kind === 65);
    assert.ok(edge, "missing Solo transition");
    edge[1][158] = 100;
  } });
  for (const options of [{ static: true }, { machine: 0 }]) {
    await assert.rejects(compile(soloBytes(timed), options),
      compileError(/unsupported Solo transition/));
  }
  const rawFlags = soloBoard({ keys: true, machine: true, setup: (b) => {
    const edge = b.records.find(([kind]) => kind === 65);
    assert.ok(edge, "missing Solo transition");
    edge[1][152] = 0;
  } });
  await assert.rejects(compile(soloBytes(rawFlags), { static: true }),
    compileError(/unsupported Solo transition/));
  const speed = soloBoard({ keys: true, machine: true, setup: (b) => {
    const state = b.records.find(([kind]) => kind === 61);
    assert.ok(state, "missing Solo animation state");
    state[1][292] = 2;
  } });
  await assert.rejects(compile(soloBytes(speed), { machine: 0 }),
    compileError(/unsupported Solo machine/));
  const twoMachines = soloBoard({ keys: true, machine: true, setup: (b) => {
    b.add(53, { 55: "Second" });
    b.add(57, { 138: "Layer" });
    b.add(63);
    b.add(65, { 151: 1 });
    b.add(61, { 149: 0 });
  } });
  await assert.rejects(compile(soloBytes(twoMachines), { machine: 0 }),
    compileError(/unsupported Solo machines/));
});

function pathSoloBoard({ count = 3, order, rotate = 0, setup = () => {} } = {}) {
  const b = new Board("Path Solo", 260, 180, { 196: false });
  const signal = b.oval(0, 230, 30, 24, 24, "223344");
  const group = b.group("Group", 20, 20, 0, rotate ? { 15: rotate } : {});
  const shape = b.add(3, { 4: "Shape", 5: group });
  const solo = b.add(147, { 5: shape, 13: 6, 14: 4 });
  const ids = [];
  for (let i = 0; i < count; i++) {
    ids.push(b.add(7, { 4: "P" + i, 5: solo, 13: 20 + i * 36, 14: 40, 20: 28, 21: 44 }));
  }
  b.records[solo + 1][1][296] = ids[0];
  const color = b.paint(shape, "FFAA00");
  b.clip("Select", count * 30, [], 1);
  b.add(25, { 51: solo });
  b.add(26, { 53: 296 });
  const seq = order ?? ids.map((_, i) => i);
  for (const [i, index] of seq.entries()) b.add(50, { 67: i * 30, 122: ids[index] });
  for (const [name, value] of [["Idle", "336699"], ["Hot", "99CC88"]]) {
    b.clip(name, 60, [[color, 37, [[0, rgb(value)]]], [signal.color, 37, [[0, rgb(value)]]]], 1);
  }
  b.add(53, { 55: "Machine" });
  b.add(59, { 138: "Hover" });
  b.add(57, { 138: "Color" });
  b.add(63); b.add(62); b.add(65, { 151: 3 }); b.add(71, { 155: 0 });
  b.add(65, { 151: 4, 158: 100 }); b.add(71, { 155: 0, 156: 1 });
  b.add(64); b.add(61, { 149: 2 }); b.add(61, { 149: 1 });
  b.add(57, { 138: "Path" });
  b.add(61, { 149: 0 }); b.add(63); b.add(65, { 151: 0 }); b.add(62); b.add(64);
  b.add(114, { 224: group, 225: 1 }); b.add(117, { 227: 0, 228: 0 });
  b.add(114, { 224: group }); b.add(117, { 227: 0 });
  setup(b, { group, shape, solo, color, ids, signal });
  return { b, ids, color, solo, shape, group };
}

test("AOT accepts structurally varied path Solo files and rejects malformed writes", async () => {
  for (const options of [
    { count: 2, order: [1, 0] },
    { count: 4, order: [0, 2, 1, 3], rotate: .08 },
    { count: 6, order: [0, 3, 2, 1, 4, 5] },
  ]) {
    await compile(soloBytes(pathSoloBoard(options).b), { machine: 0 });
  }
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b, { solo }) => {
      b.records[solo + 1][1][5] = 0;
    } }).b), { machine: 0 }), compileError(/invalid Solo parent/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b, { solo, shape }) => {
      b.records[solo + 1][1][296] = shape;
    } }).b), { machine: 0 }), compileError(/invalid Solo active option/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b, { ids }) => {
      b.records[ids[0] + 1][1][20] = 0;
    } }).b), { machine: 0 }), compileError(/unsupported Solo option geometry/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b) => {
      const key = b.records.find(([kind]) => kind === 50);
      key[1][67] = 999;
    } }).b), { machine: 0 }), compileError(/invalid Solo keyframe/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b) => {
      const key = b.records.find(([kind]) => kind === 50);
      key[1][122] = 999;
    } }).b), { machine: 0 }), compileError(/invalid Solo option id/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b) => {
      const prop = b.records.find(([kind, props]) => kind === 26 && props[53] === 296);
      prop[1][53] = 37;
    } }).b), { machine: 0 }), compileError(/unsupported Solo animation/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b, { ids }) => {
      b.clip("Move", 60, [[ids[0], 13, [[0, 10], [60, 60]]]], 0);
    } }).b), { machine: 0 }), compileError(/unsupported Solo animation/));
  await assert.rejects(
    compile(soloBytes(pathSoloBoard({ setup: (b) => {
      b.add(57, { 138: "Extra" });
      b.add(63);
      b.add(65, { 151: 1 });
      b.add(61, { 149: 0 });
    } }).b), { machine: 0 }), compileError(/unsupported Solo layers/));
});
