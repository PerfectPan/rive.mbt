import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, stored, write } from "../tools/artboards/format.mjs";
import { lower } from "../_build/js/release/build/aot/aot.js";
import { moduleFor } from "./aot-fixtures.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function pack(boards) {
  const combined = [[23, {}]];
  for (const board of boards) combined.push(...board.records.slice(1));
  return write(combined, id => id === 122 ? "uint" : stored(id));
}

function appendMachine(b) {
  b.add(53, { 55: "SM" });
  b.add(57, { 138: "Layer" });
  b.add(63);
  b.add(65, { 151: 1 });
  b.add(61, { 149: 0 });
  b.add(64);
}

function childBoard(name, color, { machine = true, clip = true } = {}) {
  const b = new Board(name, 100, 80);
  const shape = b.rect(0, 20, 20, 24, 24, 4, color);
  if (clip) b.clip("Move", 60, [[shape.id, 13, [[0, 20], [60, 100]]]], 0);
  if (machine) appendMachine(b);
  return { board: b, shape };
}

function shiftedChildBoard(name, color) {
  const b = new Board(name, 100, 80);
  b.group("Extra", 4, 4);
  b.rect(1, 2, 2, 10, 10, 0, "445566");
  const shape = b.rect(0, 24, 26, 24, 24, 4, color);
  b.clip("Move", 60, [[shape.id, 13, [[0, 24], [60, 96]]]], 0);
  appendMachine(b);
  return { board: b, shape };
}

function remapParent(name, target, options = {}) {
  const b = new Board(name, 140, 100);
  const shapeRecord = options.parentShape ? b.rect(0, 8, 8, 20, 20, 0, "556677") : null;
  const shape = shapeRecord ? shapeRecord.id : -1;
  const host = b.add(92, { 4: "ParentHost", 5: 0, 13: 10, 14: 10, 197: target });
  const ctrl = b.add(options.controller ?? 98, { 4: "ParentController", 5: host, 198: 0 });
  const joy = b.add(148, { 4: "JoystickParent", 5: 0, 301: 0, ...(options.joystick ?? {}) });
  const ids = { board: b, shape, host, ctrl, joy };
  if (options.setup) options.setup(b, ids);
  if (options.clip !== false) {
    b.clip("Remap", 60, [[ctrl, 202, [[0, 1], [60, 1]]]], 0);
  }
  return ids;
}

function soloParent(name, targets, options = {}) {
  const b = new Board(name, 140, 100);
  const shapeRecord = options.parentShape ? b.rect(0, 6, 6, 18, 18, 0, "445566") : null;
  const shape = shapeRecord ? shapeRecord.id : -1;
  const solo = b.add(147, { 4: "ParentSolo", 5: 0 });
  const hosts = [];
  const ctls = [];
  for (const target of targets) {
    const host = b.add(92, { 4: "ParentHost", 5: solo, 13: 10, 14: 10, 197: target });
    const ctrl = b.add(95, { 4: "ParentController", 5: host, 198: 0 });
    hosts.push(host);
    ctls.push(ctrl);
  }
  const active = hosts[options.activeIndex ?? hosts.length - 1];
  b.records[solo + 1][1][296] = active;
  const header = b.add(31, { 55: "Pick", 56: 60, 57: 60, 59: 0 });
  b.add(25, { 51: solo });
  b.add(26, { 53: 296 });
  const keys = hosts.map((host, index) => b.add(50, { 67: index * 20, 122: host }));
  return { board: b, shape, solo, hosts, ctls, active, header, keys };
}

function addListenerMachine(b, shape, { condition = false } = {}) {
  b.add(53, { 55: "ListenerSM" });
  b.add(59, { 138: "flag" });
  b.add(57, { 138: "Layer" });
  b.add(63);
  b.add(65, { 151: 1 });
  const conditionId = condition ? b.add(71, { 155: 0, 156: 0 }) : -1;
  b.add(61, { 149: 0 });
  const target = b.add(114, { 138: "Shape", 224: shape, 225: 3 });
  const action = b.add(117, { 227: 0, 228: 2 });
  return { target, action, condition: conditionId };
}

async function comparePairedWithAlone(bytes, board, mode, aloneBytes, aloneOptions) {
  const paired = await moduleFor(bytes, { board, ...mode });
  const alone = await moduleFor(aloneBytes, aloneOptions);
  const p = paired.createPlayer();
  const q = alone.createPlayer();
  const cp = createCanvas(100, 80).getContext("2d");
  const cq = createCanvas(100, 80).getContext("2d");
  for (const dt of [0, 0.5, 0.5]) {
    p.advance(dt);
    q.advance(dt);
    assert.deepEqual(p.current(), q.current());
    p.draw(cp);
    q.draw(cq);
    assert.ok(Buffer.from(cp.getImageData(0, 0, 100, 80).data)
      .equals(Buffer.from(cq.getImageData(0, 0, 100, 80).data)));
  }
  p.dispose();
  q.dispose();
}

test("AOT exports incoming remap and joystick children in reordered and shifted-ID packs", async () => {
  const child = childBoard("Child", "EE8844");
  const parent = remapParent("RemapParent", 0);
  const bytes = pack([child.board, parent.board]);
  assert.deepEqual(JSON.parse(lower(bytes, 0)).definitions, []);
  const { code } = await compile(bytes, { board: 0, machine: 0 });
  assert.ok(!code.includes("RemapParent"));
  assert.ok(!code.includes("ParentHost"));
  assert.ok(!code.includes("JoystickParent"));
  const scene = JSON.parse(lower(bytes, 0));
  assert.ok(!scene.records.some(record => [92, 95, 98, 148].includes(record.kind)));
  await comparePairedWithAlone(bytes, 0, { machine: 0 }, child.board.bytes(), { machine: 0 });
  await comparePairedWithAlone(bytes, 0, { clip: 0 }, child.board.bytes(), { clip: 0 });

  const reversedChild = childBoard("Child", "EE8844");
  const reversedParent = remapParent("RemapParentReversed", 1);
  const reversed = pack([reversedParent.board, reversedChild.board]);
  assert.deepEqual(JSON.parse(lower(reversed, 1)).definitions, []);
  const reversedCode = (await compile(reversed, { board: 1, machine: 0 })).code;
  assert.ok(!reversedCode.includes("RemapParentReversed"));
  await comparePairedWithAlone(reversed, 1, { machine: 0 }, reversedChild.board.bytes(),
    { machine: 0 });

  const shifted = shiftedChildBoard("ShiftedChild", "3388CC");
  const shiftedParent = remapParent("RemapParentShifted", 0);
  const shiftedBytes = pack([shifted.board, shiftedParent.board]);
  await comparePairedWithAlone(shiftedBytes, 0, { machine: 0 }, shifted.board.bytes(),
    { machine: 0 });
});

test("AOT exports all three Solo parent host options independently", async () => {
  const children = [
    childBoard("FirstChild", "CC3333"),
    childBoard("SecondChild", "33CC66"),
    childBoard("ThirdChild", "3366CC"),
  ];
  const parent = soloParent("SoloParent", [0, 1, 2]);
  const bytes = pack([...children.map(child => child.board), parent.board]);
  for (let board = 0; board < children.length; board++) {
    assert.deepEqual(JSON.parse(lower(bytes, board)).definitions, []);
    const { code } = await compile(bytes, { board, machine: 0 });
    assert.ok(!code.includes("SoloParent"));
    assert.ok(!code.includes("ParentHost"));
    assert.ok(!code.includes("ParentSolo"));
    await comparePairedWithAlone(bytes, board, { machine: 0 }, children[board].board.bytes(),
      { machine: 0 });
  }
  await comparePairedWithAlone(bytes, 1, { clip: 0 }, children[1].board.bytes(), { clip: 0 });
});

test("AOT refuses malformed incoming parent host, controller and axis references", async () => {
  const child = childBoard("Child", "EE8844");
  const noClip = childBoard("No clip", "EE8844", { clip: false });
  const rejectRemap = async (pattern, {
    mutate = () => {}, parentOptions = {}, target = child.board, options = { board: 0, machine: 0 },
  } = {}) => {
    const parent = remapParent("RemapParent", 0, parentOptions);
    mutate(parent);
    await assert.rejects(compile(pack([target, parent.board]), options), compileError(pattern));
  };
  await compile(pack([child.board, remapParent("RemapParent", 0).board]),
    { board: 0, machine: 0 });

  await rejectRemap(/invalid nested animation/, {
    mutate: parent => { parent.board.records[parent.ctrl + 1][1][198] = 1; },
  });
  await rejectRemap(/invalid nested animation/, {
    target: noClip.board, options: { board: 0, static: true },
  });
  await rejectRemap(/unsupported nested host action 96/, {
    mutate: parent => { parent.board.records[parent.ctrl + 1][0] = 96; },
  });
  await rejectRemap(/multiple nested animations/, {
    parentOptions: { setup: (b, ids) => b.add(98, { 5: ids.host, 198: 0 }) },
  });
  await rejectRemap(/nested animation has no host/, {
    parentOptions: { setup: b => b.add(98, { 5: 0, 198: 0 }) },
  });
  await rejectRemap(/unassigned nested artboard/, {
    parentOptions: { setup: b => b.add(92, { 4: "BadHost", 5: 0, 197: 0xffffffff }) },
  });
  await rejectRemap(/invalid joystick axis/, {
    mutate: parent => { parent.board.records[parent.joy + 1][1][301] = 1; },
  });
  await rejectRemap(/invalid joystick axis/, {
    mutate: parent => { delete parent.board.records[parent.joy + 1][1][301]; },
  });
  await rejectRemap(/invalid joystick axis/, {
    parentOptions: { parentShape: true },
    mutate: parent => {
      parent.board.clip("Other", 60, [[parent.shape, 13, [[0, 8], [60, 40]]]], 0);
      parent.board.records[parent.joy + 1][1][301] = 1;
    },
  });
  for (const kind of [98, 95]) {
    const parent = new Board("LateParent", 140, 100);
    const host = parent.add(92, { 4: "ParentHost", 5: 0, 197: 0 });
    parent.clip("Idle", 60, [], 0);
    parent.add(kind, { 5: host, 198: 0 });
    await assert.rejects(compile(pack([child.board, parent]), { board: 0, machine: 0 }),
      compileError(/misplaced nested animation/));
  }
});

test("AOT refuses malformed incoming Solo parent targets and tracks", async () => {
  const childA = childBoard("ChildA", "EE8844");
  const childB = childBoard("ChildB", "44AAEE");
  const noMachine = childBoard("No machine", "EE8844", { machine: false });
  const rejectSolo = async (pattern, {
    mutate = () => {}, targets = [0, 1], children = [childA.board, childB.board],
    options = { board: 0, machine: 0 },
  } = {}) => {
    const parent = soloParent("SoloParent", targets);
    mutate(parent);
    await assert.rejects(compile(pack([...children, parent.board]), options),
      compileError(pattern));
  };
  await compile(pack([childA.board, childB.board, soloParent("SoloParent", [0, 1]).board]),
    { board: 0, machine: 0 });

  for (const [mutate, pattern] of [
    [parent => { parent.board.records[parent.solo + 1][1][296] = parent.ctls[0]; },
      /invalid Solo active option/],
    [parent => { parent.board.records[parent.keys[0] + 1][1][122] = parent.solo; },
      /invalid Solo option id/],
    [parent => { parent.board.records.splice(parent.header + 1, 0, [20, { 5: parent.solo }]); },
      /unsupported Solo child/],
    [parent => { parent.board.records.splice(parent.header + 1, 0, [20, { 5: parent.ctls[0] }]); },
      /unsupported nested controller child/],
    [parent => { parent.board.records[parent.header + 1][1][57] = 0; },
      /unsupported Solo timeline/],
    [parent => { parent.board.records[parent.keys[1] + 1][1][67] = 100; },
      /invalid Solo keyframe/],
    [parent => {
      const keyed = parent.board.records.findIndex(([kind]) => kind === 26);
      parent.board.records[keyed][1][53] = 13;
    }, /unsupported animated property 13/],
    [parent => { parent.board.records[parent.ctls[0] + 1][1][198] = 999; },
      /invalid nested state machine/],
  ]) {
    await rejectSolo(pattern, { mutate });
  }
  await rejectSolo(/invalid Solo option count/, { targets: [0], children: [childA.board] });
  await rejectSolo(/invalid nested state machine/, {
    children: [noMachine.board, childB.board], options: { board: 0, static: true },
  });
});

test("AOT refuses malformed parent machines and parent selection or reachable paths", async () => {
  const child = childBoard("Child", "EE8844");
  const machineParent = mutate => {
    const parent = remapParent("MachineParent", 0, { parentShape: true });
    const ids = addListenerMachine(parent.board, parent.shape);
    mutate?.(parent, ids);
    return pack([child.board, parent.board]);
  };
  await compile(machineParent(), { board: 0, machine: 0 });
  for (const [mutate, pattern] of [
    [(parent, ids) => { parent.board.records[ids.action + 1][1][228] = 99; },
      /unsupported listener action/],
    [(parent, ids) => { parent.board.records[ids.action + 1][1][227] = 7; },
      /artboard 1: unsupported Listener/],
    [(parent, ids) => { parent.board.records[ids.target + 1][1][224] = 999; },
      /invalid listener target/],
  ]) {
    await assert.rejects(compile(machineParent(mutate), { board: 0, machine: 0 }),
      compileError(pattern));
  }
  const conditionParent = remapParent("ConditionParent", 0, { parentShape: true });
  const conditionIds = addListenerMachine(conditionParent.board, conditionParent.shape,
    { condition: true });
  conditionParent.board.records[conditionIds.condition + 1][1][155] = 9;
  await assert.rejects(compile(pack([child.board, conditionParent.board]),
    { board: 0, machine: 0 }), compileError(/invalid condition input/));

  await assert.rejects(compile(pack([child.board, remapParent("RemapParent", 0).board]),
    { board: 1, static: true }), compileError(/unsupported record 98/));
  await assert.rejects(compile(pack([child.board, soloParent("SoloParent", [0]).board]),
    { board: 1, static: true }), compileError(/unsupported record 95/));
  const root = new Board("Root", 100, 80);
  root.add(92, { 4: "ReachParent", 5: 0, 197: 1 });
  const reachParent = remapParent("ReachParentBoard", 2);
  await assert.rejects(compile(pack([root, reachParent.board, child.board]),
    { board: 0, static: true }), compileError(/artboard 0 -> 1: unsupported record 98/));

  const cycleChild = childBoard("CycleChild", "EE8844");
  const cycleParent = new Board("CycleParent", 140, 100);
  const selfHost = cycleParent.add(92, { 4: "SelfHost", 5: 0, 197: 1 });
  cycleParent.add(95, { 4: "SelfController", 5: selfHost, 198: 0 });
  const childHost = cycleParent.add(92, { 4: "ChildHost", 5: 0, 197: 0 });
  cycleParent.add(95, { 4: "ChildController", 5: childHost, 198: 0 });
  cycleParent.add(53, { 55: "SM" });
  cycleParent.add(57, { 138: "Layer" });
  cycleParent.add(63);
  cycleParent.add(65, { 151: 1 });
  cycleParent.add(64);
  await assert.rejects(compile(pack([cycleChild.board, cycleParent]),
    { board: 0, machine: 0 }), compileError(/nested artboard cycle/));
});
