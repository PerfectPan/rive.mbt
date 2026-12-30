import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { gateBoard } from "../tools/artboards/gate.mjs";
import { lower } from "../_build/js/release/build/aot/aot.js";
import { moduleFor } from "./aot-fixtures.mjs";

const compileError = pattern => error => error instanceof CompileError && pattern.test(error.message);

function plainBoard(name = "Plain") {
  const b = new Board(name, 80, 60);
  b.rect(0, 10, 10, 20, 20, 0, "EEAA33");
  return b;
}

function textLabel({ order = "style-first", size = 20 } = {}) {
  const b = new Board("Label", 120, 80);
  const text = b.add(134, { 4: "Title", 5: 0, 13: 8, 14: 28 });
  let style;
  if (order === "run-first") {
    const runId = b.records.length - 1;
    const styleId = runId + 1;
    b.add(135, { 5: text, 268: "Help", 272: styleId });
    style = b.add(137, { 5: text, 274: size });
    assert.equal(style, styleId);
  } else {
    style = b.add(137, { 5: text, 274: size });
    b.add(135, { 5: text, 268: "Help", 272: style });
  }
  const solid = b.paint(style, "de7234");
  const fill = b.records[solid + 1][1][5];
  return { b, text, style, fill, solid };
}

function chain(leafBoard) {
  const root = new Board("Root", 60, 40);
  root.add(92, { 5: 0, 197: 1 });
  const mid = new Board("Mid", 60, 40);
  mid.add(92, { 4: "Mid host", 5: 0, 197: 2 });
  return packBoards([root, mid, leafBoard]);
}

function eventSibling(edit = () => {}) {
  const b = new Board("Sibling", 120, 60);
  const shape = b.rect(0, 10, 10, 80, 30, 0, "3366CC");
  const event = b.add(128, { 4: "Hit", 5: 0 });
  b.clip("Idle", 60, [], 0);
  b.add(53, { 55: "SM" });
  b.add(59, { 138: "flag" });
  b.add(57);
  b.add(63);
  b.add(65, { 151: 1 });
  b.add(61, { 149: 0 });
  const listener = b.add(114, { 224: shape.id, 225: 6 });
  const action = b.add(117, { 227: 0, 228: 2 });
  edit(b, { shape, event, listener, action });
  return b;
}

function reportBoard(eventName) {
  const b = new Board("Report", 160, 100);
  const group = b.group("Target", 80, 50);
  const box = b.rect(group, 0, 0, 120, 60, 4, "3366CC");
  b.paint(box.id, "FFFFFF", 2);
  const event = b.add(128, { 4: eventName, 5: 0 });
  b.clip("Idle", 60, [[box.id, 18, [[0, 1]]]], 0);
  b.add(53, { 55: "Click" });
  b.add(57, { 138: "Layer" });
  b.add(63);
  b.add(65, { 151: 1 });
  b.add(61, { 149: 0 });
  b.add(114, { 224: group, 225: 6 });
  b.add(168, { 389: event });
  return b;
}

test("multi-board gate controls preserve board index, state and sibling isolation", async () => {
  const before = packBoards([
    gateBoard(0.75, { name: "Overview" }),
    gateBoard(0.75, { name: "Checkout" }),
  ]);
  for (const board of [0, 1]) {
    const { code, info } = await compile(before, { board, machine: 0 });
    assert.equal(info.board, board);
    assert.equal(info.machine, 0);
    assert.equal(info.name, board === 0 ? "Overview" : "Checkout");
    assert.ok(!code.includes(board === 0 ? "Checkout" : "Overview"));
    const { createPlayer } = await moduleFor(before, { board, machine: 0 });
    const p = createPlayer();
    p.input(0, 0.75);
    p.input(1, 1);
    assert.deepEqual(p.current().events, ["Success"]);
    p.advance(0);
    assert.deepEqual(p.current().events, []);
    assert.equal(p.pointerDown(160, 80), false);
    assert.equal(p.pointerUp(160, 80), true);
    p.dispose();
  }
  const overview = gateBoard(0.75, { name: "Overview" });
  const checkout = gateBoard(0.9, { name: "Checkout" });
  const after = packBoards([overview, checkout]);
  for (const [threshold, expected] of [[0.75, []], [0.9, ["Success"]]]) {
    const { createPlayer } = await moduleFor(after, { board: 1, machine: 0 });
    const p = createPlayer();
    p.input(0, threshold);
    p.input(1, 1);
    assert.deepEqual(p.current().events, expected);
    p.dispose();
  }
  const alone = await moduleFor(overview.bytes(), { machine: 0 });
  const paired = await moduleFor(after, { board: 0, machine: 0 });
  const a = alone.createPlayer(), b = paired.createPlayer();
  const ca = createCanvas(320, 160).getContext("2d");
  const cb = createCanvas(320, 160).getContext("2d");
  const compare = () => {
    assert.deepEqual(b.current(), a.current());
    a.draw(ca);
    b.draw(cb);
    assert.ok(Buffer.from(ca.getImageData(0, 0, 320, 160).data)
      .equals(Buffer.from(cb.getImageData(0, 0, 320, 160).data)));
  };
  compare();
  a.input(0, 0.75);
  b.input(0, 0.75);
  a.input(1, 1);
  b.input(1, 1);
  assert.deepEqual(b.current().events, ["Success"]);
  compare();
  a.advance(0);
  b.advance(0);
  compare();
  a.dispose();
  b.dispose();
  for (const { createPlayer } of [alone, paired]) {
    const p = createPlayer();
    p.input(0, 0.75);
    assert.equal(p.pointerDown(160, 80), false);
    assert.equal(p.pointerUp(160, 80), true);
    assert.deepEqual(p.current().events, ["Success"]);
    p.dispose();
  }
});

test("AOT keeps a real ListenerReportEvent action in both packed sibling orders", async () => {
  const boards = [reportBoard("Reported"), reportBoard("Sibling")];
  const names = ["Reported", "Sibling"];
  for (const order of [[0, 1], [1, 0]]) {
    const bytes = packBoards(order.map(index => boards[index]));
    for (const board of [0, 1]) {
      const own = names[order[board]];
      const other = names[order[1 - board]];
      const { code } = await compile(bytes, { board, machine: 0 });
      assert.ok(!code.includes(other));
      const { createPlayer } = await moduleFor(bytes, { board, machine: 0 });
      const p = createPlayer();
      assert.equal(p.pointerDown(80, 50), false);
      assert.equal(p.pointerUp(80, 50), true);
      assert.deepEqual(p.current().events, [own]);
      p.advance(0);
      assert.deepEqual(p.current().events, []);
      p.dispose();
    }
  }
});

test("AOT accepts only a validated disconnected text-only sibling", async () => {
  const plain = plainBoard();
  for (const order of ["style-first", "run-first"]) {
    const label = textLabel({ order });
    await compile(packBoards([plain, label.b]), { board: 0, static: true });
    await assert.rejects(compile(packBoards([plain, label.b]), { board: 1, static: true }),
      compileError(/unsupported record 134 Text/));
  }
  const root = plainBoard("Root");
  root.add(92, { 5: 0, 197: 1 });
  const label = textLabel();
  await assert.rejects(compile(packBoards([root, label.b]), { board: 0 }),
    compileError(/artboard 0 -> 1: unsupported record 134 Text/));
  for (const size of [0, -1]) {
    await assert.rejects(
      compile(packBoards([plain, textLabel({ size }).b]), { board: 0, static: true }),
      compileError(/invalid text style size/),
    );
  }
  const wrongParent = textLabel();
  wrongParent.b.records[wrongParent.text + 1][1][5] = wrongParent.style;
  await assert.rejects(
    compile(packBoards([plain, wrongParent.b]), { board: 0, static: true }),
    compileError(/invalid text parent/),
  );
  const wrongOwner = new Board("Wrong owner", 160, 80);
  const firstText = wrongOwner.add(134, { 4: "One", 5: 0, 13: 8, 14: 28 });
  const secondText = wrongOwner.add(134, { 4: "Two", 5: 0, 13: 8, 14: 48 });
  const foreignStyle = wrongOwner.add(137, { 5: secondText, 274: 20 });
  wrongOwner.paint(foreignStyle, "de7234");
  wrongOwner.add(135, { 5: firstText, 268: "Help", 272: foreignStyle });
  wrongOwner.add(135, { 5: secondText, 268: "Other", 272: foreignStyle });
  await assert.rejects(
    compile(packBoards([plain, wrongOwner]), { board: 0, static: true }),
    compileError(/invalid text run style owner/),
  );
  for (const key of [40, 747]) {
    const badFill = textLabel();
    badFill.b.records[badFill.fill + 1][1][key] = key === 40 ? 1 : 12;
    await assert.rejects(
      compile(packBoards([plain, badFill.b]), { board: 0, static: true }),
      compileError(/unsupported text fill rule or blend/),
    );
  }
  const animated = textLabel();
  animated.b.clip("Move", 60, [], 0);
  await assert.rejects(
    compile(packBoards([plain, animated.b]), { board: 0, static: true }),
    compileError(/unsupported text sibling animation or machine/),
  );
});

test("AOT reports deterministic dependency paths for reachable failures", async () => {
  const eventLeaf = plainBoard("Leaf event");
  eventLeaf.add(128, { 4: "Leaf event", 5: 0 });
  await assert.rejects(compile(chain(eventLeaf), { board: 0 }),
    compileError(/artboard 0 -> 1 -> 2: unsupported event outside selected artboard/));
  const textLeaf = textLabel().b;
  await assert.rejects(compile(chain(textLeaf), { board: 0 }),
    compileError(/artboard 0 -> 1 -> 2: unsupported record 134 Text/));
  const geometryLeaf = plainBoard("Leaf geometry");
  const box = geometryLeaf.rect(0, 5, 5, 20, 20, 0, "3366CC");
  geometryLeaf.clip("Bad", 60, [[box.path, 20, [[0, 5], [60, 25]]]], 0);
  await assert.rejects(compile(chain(geometryLeaf), { board: 0 }),
    compileError(/artboard 0 -> 1 -> 2: unsupported animated property 20/));
  const machineLeaf = plainBoard("Leaf machine");
  machineLeaf.add(53, { 55: "SM" });
  await assert.rejects(compile(chain(machineLeaf), { board: 0 }),
    compileError(/artboard 0 -> 1 -> 2: nested state machine is unsupported/));
});

test("AOT emits a shared diamond dependency once and rejects malformed event siblings", async () => {
  const leaf = new Board("Shared", 40, 40);
  leaf.rect(0, 4, 4, 18, 18, 2, "EE8844");
  const left = new Board("Left", 40, 40);
  left.add(92, { 5: 0, 13: 0, 14: 0, 197: 3 });
  const right = new Board("Right", 40, 40);
  right.add(92, { 5: 0, 13: 0, 14: 0, 197: 3 });
  const root = new Board("Root", 100, 80);
  root.add(92, { 5: 0, 13: 15, 14: 15, 197: 1 });
  root.add(92, { 5: 0, 13: 55, 14: 45, 197: 2 });
  const bytes = packBoards([root, left, right, leaf]);
  const scene = JSON.parse(lower(bytes, 0));
  assert.deepEqual(scene.definitions.map(definition => definition.index), [1, 2, 3]);
  await compile(bytes, { board: 0, static: true });
  const { createPlayer } = await moduleFor(bytes, { board: 0, static: true });
  const p = createPlayer();
  const ctx = createCanvas(100, 80).getContext("2d");
  p.draw(ctx);
  const pixels = ctx.getImageData(0, 0, 100, 80).data;
  for (const [x, y] of [[19, 19], [59, 49]]) {
    const at = (y * 100 + x) * 4;
    assert.deepEqual(Array.from(pixels.slice(at, at + 4)), [0xEE, 0x88, 0x44, 255]);
  }
  p.dispose();
  const plain = plainBoard();
  const validSibling = eventSibling();
  await compile(packBoards([plain, validSibling]), { board: 0, static: true });
  for (const [key, idField, bad, pattern] of [
    [225, "listener", 999, /unsupported (?:pointer )?listener/i],
    [228, "action", 99, /unsupported listener action/],
    [224, "listener", 999, /invalid listener target/],
  ]) {
    const sibling = eventSibling((b, ids) => {
      b.records[ids[idField] + 1][1][key] = bad;
    });
    await assert.rejects(compile(packBoards([plain, sibling]), { board: 0, static: true }),
      compileError(pattern));
  }
});

test("AOT prefixes reachable layout, constraint, Solo and nested host failures", async () => {
  const multiHop = (leaf, extra = []) => {
    const root = new Board("Root", 60, 40);
    root.add(92, { 4: "Second", 5: 0, 197: 2 });
    root.add(92, { 4: "First", 5: 0, 197: 1 });
    const first = new Board("First", 60, 40);
    first.add(92, { 5: 0, 197: 3 });
    const second = new Board("Second", 60, 40);
    second.add(92, { 5: 0, 197: 3 });
    return packBoards([root, first, second, leaf, ...extra]);
  };
  const layout = new Board("Layout leaf", 60, 40);
  layout.add(409, { 4: "Box", 5: 0, 7: 40, 8: 40, 494: 0 });
  await assert.rejects(compile(multiHop(layout), { board: 0, static: true }),
    compileError(/artboard 0 -> 2 -> 3: layout requires a single artboard/));
  const constraint = new Board("Constraint leaf", 60, 40);
  constraint.add(82, { 5: 0, 173: 1, 177: 30 });
  await assert.rejects(compile(multiHop(constraint), { board: 0, static: true }),
    compileError(/artboard 0 -> 2 -> 3: constraints require a single artboard/));
  const solo = new Board("Solo leaf", 60, 40);
  solo.add(147, { 4: "Solo", 5: 0, 13: 0, 14: 0 });
  await assert.rejects(compile(multiHop(solo), { board: 0, static: true }),
    compileError(/artboard 0 -> 2 -> 3: unsupported Solo feature NestedArtboard/));
  const blend = new Board("Blend leaf", 60, 40);
  blend.add(92, { 4: "Fourth", 5: 0, 197: 4, 23: 1 });
  const tail = new Board("Tail", 60, 40);
  await assert.rejects(compile(multiHop(blend, [tail]), { board: 0, static: true }),
    compileError(/artboard 0 -> 2 -> 3: unsupported nested blend mode/));
  const badTarget = new Board("Bad target leaf", 60, 40);
  badTarget.add(92, { 4: "Bad", 5: 0, 197: 10 });
  await assert.rejects(compile(multiHop(badTarget), { board: 0, static: true }),
    compileError(/artboard 0 -> 2 -> 3: invalid nested artboard reference/));
});
