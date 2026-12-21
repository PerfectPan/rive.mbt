import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";

function eventSurface(listenerType) {
  const b = new Board("Phase", 200, 120);
  const { id: shape } = b.rect(0, 60, 60, 80, 80, 0, "006699");
  const phases = [[0, "In"], [1, "Out"], [2, "Down"], [3, "Up"], [4, "Move"],
    [6, "Click"], [9, "Start"], [10, "End"], [12, "Drag"]];
  const ids = phases.map(([, name]) => b.add(128, { 4: name, 5: 0 }));
  b.add(53, { 55: "Motion" });
  b.add(57);
  b.add(63);
  for (const [i, [type]] of phases.entries()) {
    if (listenerType === 114) {
      b.add(114, { 224: shape, 225: type });
    } else {
      b.add(654, { 224: shape });
      if (listenerType === 155 && ![0, 1, 4].includes(type)) {
        b.add(155, { 965: type, 468: 1 });
      } else {
        b.add(658, { 965: type });
      }
    }
    b.add(168, { 389: ids[i] });
  }
  return b.bytes();
}

test("a drag starts once, refreshes hover on release and cancels on exit", () => {
  for (const type of [114, 658, 155]) {
    const m = new Movie(eventSurface(type));
    try {
      for (const cancel of [false, true]) {
        m.select(0, -1, 0);
        const button = type === 155 ? 1 : 0;
        const expect = (...names) => assert.deepEqual(m.takeEvents().map(e => e.name), names);
        m.pointerDown(60, 60, button);
        expect("In", "Down");
        m.pointerMove(70, 60);
        expect("Move", "Start", "Drag");
        if (cancel) {
          m.pointerExit(150, 60);
          expect("Out");
          m.pointerMove(65, 60);
          expect("In", "Move");
          m.pointerUp(65, 60, button);
          expect("Up");
        } else {
          m.pointerMove(80, 60);
          expect("Move", "Drag");
          // Why: the drag owner can still receive its own click. A click
          // on a nested control under the drag is suppressed separately.
          m.pointerUp(80, 60, button);
          expect("Up", "Click", "End", "Move");
          m.pointerMove(5, 60);
          expect("Out");
        }
      }
    } finally {
      m.dispose();
    }
  }
});

test("an action fired only by drag start or end is reported to the host", () => {
  const b = new Board("Phases", 180, 90);
  const { id: shape } = b.rect(0, 60, 45, 90, 70, 0, "115599");
  const start = b.add(128, { 4: "Started", 5: 0 });
  const end = b.add(128, { 4: "Ended", 5: 0 });
  b.add(53, { 55: "Motion" });
  b.add(57);
  b.add(63);
  b.add(114, { 224: shape, 225: 12 });
  for (const [type, id] of [[9, start], [10, end]]) {
    b.add(114, { 224: shape, 225: type });
    b.add(168, { 389: id });
  }
  const host = new Board("Host", 180, 90);
  const slot = host.add(92, { 4: "Slot", 5: 0, 197: 1 });
  host.add(95, { 5: slot, 198: 0 });
  host.add(53, { 55: "Outer" });
  host.add(59, { 138: "started", 141: 0 });
  host.add(59, { 138: "ended", 141: 0 });
  host.add(57);
  host.add(63);
  for (const [index, id] of [start, end].entries()) {
    host.add(114, { 224: slot, 225: 5, 399: id });
    host.add(117, { 227: index, 228: 1 });
  }
  for (const nested of [false, true]) {
    const m = new Movie(nested ? packBoards([host, b]) : b.bytes());
    try {
      m.select(0, -1, 0);
      m.pointerDown(60, 45);
      for (const [op, x, name, inputs] of [
        ["pointerMove", 62, "Started", [1, 0]],
        ["pointerUp", 70, "Ended", [1, 1]],
      ]) {
        const handled = m[op](x, 45);
        const events = m.takeEvents().map(e => [e.name, e.source_path]);
        assert.deepEqual(events, [[name, nested ? "Slot" : ""]]);
        if (nested) assert.deepEqual(m.picture().inputs, inputs);
        assert.ok(handled);
      }
    } finally {
      m.dispose();
    }
  }
});

test("an out-of-range button cannot become a primary pointer listener", () => {
  for (const button of [0xffffffff, 3]) {
    const b = new Board("Invalid", 100, 100);
    const { id: shape } = b.rect(0, 50, 50, 80, 80, 0, "004488");
    const event = b.add(128, { 4: "Invalid", 5: 0 });
    b.add(53, { 55: "Check" });
    b.add(57);
    b.add(63);
    b.add(654, { 224: shape });
    b.add(155, { 965: 6, 468: button });
    b.add(168, { 389: event });
    const m = new Movie(b.bytes());
    try {
      m.select(0, -1, 0);
      for (const value of [0, 1, 2]) {
        m.pointerDown(50, 50, value);
        m.pointerUp(50, 50, value);
        assert.deepEqual(m.takeEvents(), []);
      }
      assert.ok(m.board.warnings.includes("Listener"));
    } finally {
      m.dispose();
    }
  }
});

function scaledBoard(b) {
  return packBoards([b], [
    [435, { 557: "Data" }], [431, { 557: "scale" }],
    [437, { 4: "Default", 566: 0 }], [442, { 554: 0, 575: 1 }],
  ]);
}

function dragTarget(wholeBoard) {
  const b = new Board("Drag", 200, 130, { 583: 0 });
  const parent = wholeBoard ? 0 : b.group("Group");
  const pad = b.rect(parent, 80, 60, 100, 80, 0, "2299aa");
  const names = [["Down", 2], ["Move", 4], ["Drag", 12], ["Up", 3],
    ["Click", 6], ["Exit", 1], ["Done", 10]];
  const ids = names.map(([name]) => b.add(128, { 4: name, 5: 0 }));
  b.add(53, { 55: "Machine" });
  b.add(57);
  b.add(63);
  for (const [i, [, type]] of names.entries()) {
    b.add(114, { 224: pad.id, 225: type });
    b.add(168, { 389: ids[i] });
  }
  b.records.splice(parent + 2, 0, [447, { 586: 16, 588: [0, 0] }]);
  return scaledBoard(b);
}

test("a collapsed artboard cancels a drag and a temporarily missed shape keeps it", () => {
  for (const wholeBoard of [true, false]) {
    const m = new Movie(dragTarget(wholeBoard));
    try {
      m.select(0, -1, 0);
      m.picture(0.1);
      const send = (op, x, names) => {
        m[op](x, 60);
        assert.deepEqual(m.takeEvents().map(e => e.name), names);
        m.picture(0);
      };
      send("pointerDown", 80, ["Down"]);
      send("pointerMove", 85, ["Move", "Drag"]);
      m.vmSetNumber("scale", 0);
      m.picture(0);
      send("pointerMove", 90, wholeBoard ? ["Exit"] : ["Drag", "Exit"]);
      m.vmSetNumber("scale", 1);
      m.picture(0);
      send("pointerMove", 95, wholeBoard ? ["Move"] : ["Move", "Drag"]);
      send("pointerUp", 90, wholeBoard ? ["Up"] : ["Done", "Move", "Up"]);
      send("pointerDown", 80, ["Down"]);
      send("pointerUp", 80, ["Up", "Click"]);
    } finally {
      m.dispose();
    }
  }
});

function scrollable() {
  const b = new Board("Surface", 100, 100, { 583: 0 });
  b.add(420, { 5: 0 });
  const view = addLayoutBox(b, 0, "View", {
    width: 100, height: 100, clip: true, style: { 606: true, 607: 1, 608: 1 },
  });
  const content = addLayoutBox(b, view.id, "Content", {
    width: 100, height: 100, style: { 598: 0, 607: 1, 608: 3, 656: 2 },
  });
  b.add(521, { 5: content.id });
  for (const name of ["A", "B"]) {
    addLayoutBox(b, content.id, name, {
      width: 100, height: 100, style: { 607: 1, 608: 1 }, fill: "1177cc",
    });
  }
  const event = b.add(128, { 5: 0, 4: "Capture" });
  b.add(53, { 55: "Machine" });
  b.add(57);
  b.add(63);
  b.add(114, { 224: 0, 225: 2, 535: 1 });
  b.add(168, { 389: event });
  b.records.splice(2, 0, [447, { 586: 17, 588: [0, 0] }]);
  return scaledBoard(b);
}

test("a collapsed artboard rejects capture and cancels an active scroll drag", () => {
  const m = new Movie(scrollable());
  try {
    m.select(0, -1, 0);
    const setScale = scale => {
      m.vmSetNumber("scale", scale);
      m.picture(0);
    };
    const y = () => m.picture().layouts.find(l => l.name === "A").y;
    setScale(0);
    m.pointerDown(50, 70);
    assert.deepEqual(m.takeEvents(), []);
    m.pointerMove(50, 30);
    m.pointerUp(50, 30);
    assert.equal(y(), 0);
    setScale(1);
    m.pointerDown(50, 70);
    assert.deepEqual(m.takeEvents().map(e => e.name), ["Capture"]);
    m.pointerMove(50, 60);
    assert.equal(y(), -10);
    setScale(0);
    m.pointerMove(50, 35);
    assert.equal(y(), -10);
    setScale(1);
    m.pointerMove(50, 20);
    m.pointerUp(50, 20);
    assert.equal(y(), -10);
  } finally {
    m.dispose();
  }
});

// Why: an ancestor and a descendant can share a hit. An overlapping sibling
// needs a pointer listener of its own to participate in that hit.
function groupedDrags(drag, phases, second) {
  const b = new Board("Groups", 180, 100);
  const group = b.group("Parent");
  const pad = b.rect(group, 50, 50, 80, 80, 0, "22cc99");
  const neighbor = b.rect(0, 65, 50, 70, 75, 0, "aa77cc");
  const targets = { group, pad: pad.id, neighbor: neighbor.id, background: 0 };
  const listeners = [[phases, 9, "Start"], [drag, 12, "Drag"], [phases, 10, "End"]];
  if (second) listeners.push([second, 12, "Extra"]);
  const events = listeners.map(([, , name]) => b.add(128, { 4: name, 5: 0 }));
  b.add(53, { 55: "Motion" });
  b.add(57);
  b.add(63);
  for (const [i, [target, type]] of listeners.entries()) {
    b.add(114, { 224: targets[target], 225: type });
    b.add(168, { 389: events[i] });
  }
  return b.bytes();
}

test("drag phases follow hit groups and preserve the order of simultaneous starts", () => {
  for (const [drag, phases, second, firstMove, nextMove, release] of [
    ["group", "pad", null, ["Start", "Drag"], ["Drag"], ["End"]],
    ["pad", "group", null, ["Start", "Drag"], ["Drag"], ["End"]],
    ["pad", "neighbor", null, ["Drag"], ["Drag"], []],
    ["pad", "group", "pad", ["Start", "Drag", "Start", "Extra"], ["Drag", "Extra"], ["End"]],
    ["background", "pad", "pad", ["Start", "Extra", "Start", "Drag"], ["Extra", "Drag"], ["End"]],
  ]) {
    const m = new Movie(groupedDrags(drag, phases, second));
    try {
      m.select(0, -1, 0);
      const events = () => m.takeEvents().map(e => e.name);
      m.pointerDown(50, 50);
      assert.deepEqual(events(), []);
      m.pointerMove(51, 50);
      assert.deepEqual(events(), firstMove, drag + " to " + phases);
      m.pointerMove(57, 50);
      assert.deepEqual(events(), nextMove);
      m.pointerUp(59, 50);
      assert.deepEqual(events(), release);
    } finally {
      m.dispose();
    }
  }
});

test("the drag-start limit preserves complete passes and later drag actions", () => {
  const b = new Board("Many", 100, 100);
  const { id } = b.rect(0, 50, 50, 80, 80, 0, "2277cc");
  const events = ["Start", "Drag", "End"].map(name => b.add(128, { 4: name, 5: 0 }));
  b.add(53, { 55: "Motion" });
  b.add(57);
  b.add(63);
  for (const [type, index] of [[9, 0], ...Array(65).fill([12, 1]), [10, 2]]) {
    b.add(114, { 224: id, 225: type });
    b.add(168, { 389: events[index] });
  }
  const m = new Movie(b.bytes());
  try {
    m.select(0, -1, 0);
    m.pointerDown(50, 50);
    m.pointerMove(51, 50);
    assert.deepEqual(m.takeEvents().map(e => e.name), [
      ...Array(64).fill(["Start", "Drag"]).flat(), "Drag",
    ]);
    m.pointerUp(51, 50);
    assert.deepEqual(m.takeEvents().map(e => e.name), ["End"]);
  } finally {
    m.dispose();
  }
});
