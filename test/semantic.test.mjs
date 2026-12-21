import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

test("semantic focus actions use the selected nested instance even when component IDs collide", () => {
  function focusBox(board, width) {
    const box = board.add(409, { 5: 0, 7: width, 8: 40 });
    const style = board.add(420, { 5: box });
    board.records[box + 1][1][494] = style;
    board.add(653, { 5: box });
    return box;
  }
  const host = new Board("Host", 400, 100);
  const root = focusBox(host, 40);
  for (const x of [100, 220]) {
    const instance = host.add(92, { 4: "Card", 5: 0, 13: x, 197: 1 });
    host.add(95, { 5: instance, 198: 0 });
  }
  host.add(53, { 55: "Host" });
  host.add(57);
  host.add(63);
  const card = new Board("Card", 80, 40);
  const child = focusBox(card, 80);
  assert.equal(root, child);
  card.add(668, { 5: child, 982: 1, 983: "Activate" });
  card.paint(child, "f05543");
  card.add(53, { 55: "Button" });
  card.add(57);
  card.add(63);
  card.add(654, { 224: child });
  card.add(669, { 965: 16 });
  card.add(670);
  card.add(652, { 952: child });
  const movie = new Movie(packBoards([host, card]));
  try {
    movie.select(0, -1, 0);
    const buttons = movie.semanticNodes();
    assert.deepEqual(buttons.map(n => n.x), [100, 220]);
    for (const node of buttons) {
      assert.equal(movie.semanticAction(node.key, "tap"), true);
      assert.deepEqual(movie.focusBounds(), [node.x, 0, node.x + 80, 40]);
      assert.equal(movie.focusTarget(root), true);
      assert.deepEqual(movie.focusBounds(), [0, 0, 40, 40]);
    }
  } finally {
    movie.dispose();
  }
});

test("semantic dispatch isolates sibling nodes, pointer listeners and unknown action codes", () => {
  const b = new Board("Actions", 200, 200);
  function target(y, role, label) {
    const owner = b.add(3, { 5: 0, 13: 50, 14: y });
    b.add(7, { 5: owner, 20: 80, 21: 20 });
    b.add(668, { 5: owner, 982: role, 983: label });
    return owner;
  }
  const slider = target(20, 5, "Volume");
  b.add(668, { 5: slider, 982: 7, 983: "Secondary" });
  const pointer = target(60, 1, "Pointer only");
  const any = target(100, 1, "Wildcard");
  const unknown = target(140, 1, "Unknown");
  const event = b.add(128, { 4: "Louder", 5: 0 });
  b.add(53, { 55: "Controls" });
  b.add(56, { 138: "level", 140: 5 });
  b.add(56, { 138: "clicks", 140: 0 });
  b.add(57);
  b.add(63);
  function listener(id, action, input, value) {
    b.add(654, { 224: id });
    b.add(669, { 965: 16 });
    if (action !== undefined) b.add(670, { 1010: action });
    b.add(118, { 227: input, 229: value });
  }
  listener(slider, 1, 0, 10);
  b.add(168, { 389: event });
  listener(slider, 2, 0, 1);
  listener(any, undefined, 1, 7);
  listener(unknown, 99, 1, 3);
  b.add(654, { 224: pointer });
  b.add(658, { 965: 6 });
  b.add(118, { 227: 1, 229: 99 });

  const movie = new Movie(b.bytes());
  try {
    movie.select(0, -1, 0);
    const nodes = new Map(movie.semanticNodes().map(n => [n.label, n]));
    const act = (name, action) => movie.semanticAction(nodes.get(name).key, action);
    assert.deepEqual(nodes.get("Volume").actions, ["increase", "decrease"]);
    assert.deepEqual(nodes.get("Wildcard").actions, ["tap", "increase", "decrease"]);
    for (const name of ["Pointer only", "Secondary", "Unknown"]) {
      assert.deepEqual(nodes.get(name).actions, []);
      assert.equal(act(name, "tap"), false);
    }
    assert.equal(act("Secondary", "increase"), false);
    assert.equal(act("Volume", "tap"), false);
    assert.deepEqual(movie.picture().inputs, [5, 0]);
    assert.equal(act("Volume", "increase"), true);
    assert.equal(movie.picture().inputs[0], 10);
    movie.semanticNodes();
    assert.equal(act("Wildcard", "bogus"), false);
    assert.deepEqual(movie.takeEvents().map(e => e.name), ["Louder"]);
    assert.equal(act("Volume", "decrease"), true);
    assert.deepEqual(movie.picture().inputs, [1, 0]);
    assert.equal(act("Wildcard", "decrease"), true);
    assert.deepEqual(movie.picture().inputs, [1, 7]);
  } finally {
    movie.dispose();
  }
});
