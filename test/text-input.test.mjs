import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

function openBoard(bytes, board = 0) {
  const movie = new Movie(bytes);
  movie.select(board, -1, 0);
  movie.picture(0.016);
  movie.picture(0.016);
  return movie;
}

test("text listener routing: capture, bubble, nested focus path, and mismatched source", () => {
  const model = [
    [435, { 557: "VM" }],
    [443, { 557: "captured" }],
    [443, { 557: "bubbled" }],
    [443, { 557: "nestedText" }],
    [443, { 557: "fromKey" }],
    [448, { 557: "badKeyDown" }],
    [437, { 4: "Default", 566: 0 }],
    [433, { 554: 0, 561: "init" }],
    [433, { 554: 1, 561: "init" }],
    [433, { 554: 2, 561: "init" }],
    [433, { 554: 3, 561: "untouched" }],
    [449, { 554: 4 }],
  ];
  const child = new Board("Child", 100, 100, { 583: 0 });
  const leaf = child.group("Leaf");
  child.add(653, { 5: leaf });
  child.add(53, { 55: "ChildSM" });
  child.add(57);
  child.add(63);
  child.add(654, { 224: leaf });
  child.add(666, { 965: 8 });
  child.add(471);
  child.add(447, { 586: 635, 587: 1, 588: [0, 2] });
  child.add(487, { 453: 6 });
  // Mismatched source: keyPressed (5) on a text listener must not write constant true.
  child.add(472, { 634: true });
  child.add(447, { 586: 634, 587: 1, 588: [0, 4] });
  child.add(487, { 453: 5 });
  // Mismatched source: text (6) on a key listener must not overwrite fromKey.
  child.add(654, { 224: leaf });
  child.add(665, { 965: 15 });
  child.add(664, { 971: 65, 972: 1 });
  child.add(471);
  child.add(447, { 586: 635, 587: 1, 588: [0, 3] });
  child.add(487, { 453: 6 });

  const host = new Board("Host", 100, 100, { 583: 0 });
  const scope = host.group("Scope");
  host.add(653, { 5: scope, 1033: 6 });
  const nested = host.add(92, { 4: "ChildHost", 5: scope, 197: 1 });
  host.add(95, { 5: nested, 198: 0 });
  host.add(53, { 55: "HostSM" });
  host.add(57);
  host.add(63);
  for (const [phase, property] of [[1, 0], [0, 1]]) {
    host.add(654, { 224: scope, 535: phase });
    host.add(666, { 965: 8 });
    host.add(471);
    host.add(447, { 586: 635, 587: 1, 588: [0, property] });
    host.add(487, { 453: 6 });
  }

  const bytes = packBoards([host, child], model);
  const unselected = new Movie(bytes);
  try {
    assert.equal(unselected.textInput("nope"), false);
  } finally {
    unselected.dispose();
  }

  const movie = openBoard(bytes, 0);
  try {
    assert.deepEqual(movie.board.warnings, []);
    assert.equal(movie.focusNext(), true);
    assert.equal(movie.textInput("hello"), false);
    assert.equal(movie.vmGet("captured").text, "hello");
    assert.equal(movie.vmGet("nestedText").text, "hello");
    assert.equal(movie.vmGet("bubbled").text, "hello");
    assert.equal(movie.vmGet("badKeyDown").boolean, false);
    assert.equal(movie.keyInput(65), true);
    assert.equal(movie.vmGet("fromKey").text, "untouched");
  } finally {
    movie.dispose();
  }
});

test("a field's viewport cannot claim presses outside an ancestor mask", () => {
  const b = new Board("ClippedInput", 200, 100);
  const mask = b.rect(0, 25, 25, 50, 50, 0, "ffffff");
  const viewport = b.add(409, { 5: 0, 7: 160, 8: 40, 196: true });
  b.add(420, { 5: viewport });
  const content = b.add(409, { 5: viewport });
  b.add(420, { 5: content, 655: 1, 656: 2 });
  b.add(521, { 5: content });
  const box = b.add(409, { 5: content });
  b.add(420, { 5: box, 655: 2, 656: 2 });
  const field = b.add(569, { 5: box });
  b.add(573, { 5: field, 274: 20 });
  b.add(653, { 5: field });
  b.add(42, { 5: viewport, 92: mask.id, 94: 1 });
  b.add(53, { 55: "SM" });
  b.add(57);
  b.add(63);
  const m = openBoard(b.bytes());
  try {
    assert.deepEqual(m.board.warnings, []);
    for (const [x, expected] of [[120, false], [20, true], [120, false]]) {
      assert.equal(m.pointerDown(x, 20), expected);
      m.pointerUp(x, 20);
      assert.equal(m.hasFocus(), expected);
    }
  } finally {
    m.dispose();
  }
});
