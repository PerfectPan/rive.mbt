import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

export async function verifyDrag(load) {
  const bytes = load("drag_event.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  const steps = [{ dt: 0.1 }];
  try {
    for (const player of [m, peer]) {
      player.select(0, -1, 0);
      player.picture(0.1);
    }
    const position = player => {
      const t = player.picture().draws.find(d => d.id === 4).transform;
      return [t.x, t.y];
    };
    for (const [event, xy, target, clicked] of [
      ["pointerDown", 250, 250, false],
      ["pointerUp", 250, 250, true],
      ["pointerDown", 250, 250, true],
      ["pointerMove", 250, 250, true],
      ["pointerMove", 240, 240, true],
      ["pointerMove", 200, 200, true],
      ["pointerMove", 140, 140, true],
      ["pointerMove", 60, 60, true],
      ["pointerUp", 50, 60, true],
      ["pointerDown", 50, 60, true],
      ["pointerUp", 50, 60, false],
      ["pointerMove", 270, 60, false],
    ]) {
      m[event](xy, xy);
      m.picture(0.1);
      assert.deepEqual(position(m), [target, target], event);
      assert.equal(m.vmGet("isClicked").boolean, clicked);
      steps.push({ dt: 0.1, update(_, movie, state) {
        state[event](xy, xy, 0);
        movie[event](xy, xy);
      } });
    }
    assert.deepEqual(position(peer), [250, 250]);
    // Why: the first move establishes the reference point for preserveOffset.
    peer.pointerDown(250, 250);
    peer.pointerMove(205, 240);
    assert.deepEqual(position(peer), [250, 250]);
    peer.pointerMove(245, 220);
    const shifted = position(peer);
    assert.deepEqual(shifted, [290, 230]);
    assert.deepEqual(position(peer), shifted);
    peer.keyInput(257);
    peer.pointerMove(30, 30);
    assert.deepEqual(position(peer), [75, 40]);
    assert.deepEqual(position(m), [60, 60]);
    peer.pointerExit(510, 510);
    peer.pointerMove(120, 120);
    peer.pointerUp(120, 120);
    assert.deepEqual(position(peer), [75, 40]);
    assert.equal(peer.vmGet("isClicked").boolean, false);
    peer.pointerDown(75, 40);
    peer.pointerUp(75, 40);
    assert.equal(peer.vmGet("isClicked").boolean, true);
    peer.pointerDown(75, 40);
    peer.pointerMove(76, 41);
    peer.select(0, -1, 0);
    peer.pointerMove(150, 150);
    peer.pointerUp(150, 150);
    assert.deepEqual(position(peer), [250, 250]);
  } finally {
    m.dispose();
    peer.dispose();
  }
  assertStrictPixels("nested drag", await compare(bytes, { machine: 0, bind: true, steps }));
}

export function verifyOrder(load) {
  const m = new Movie(load("sorted_listeners.riv"));
  try {
    m.select(0, -1, 0);
    for (const [event, xy, expected] of [
      ["pointerDown", 250, "down"], ["pointerUp", 250, "click"], ["pointerMove", 0, "exit"],
      ["pointerDown", 250, "down"], ["pointerMove", 251, "drag"], ["pointerUp", 251, "up"],
      ["pointerMove", 0, "exit"], ["pointerMove", 251, "move"],
    ]) {
      m[event](xy, xy);
      m.picture(0.016);
      assert.equal(m.vmGet("str").text, expected);
    }
  } finally {
    m.dispose();
  }
}

export function verifyButtons(load) {
  const m = new Movie(load("pointer_button_nested.riv"));
  try {
    for (const button of [0, 1, 2]) {
      m.select(0, -1, 0);
      const expected = button === 1 ? [["Drag", "Inner"]] : [];
      m.pointerDown(150, 150, button);
      assert.deepEqual(m.events(), []);
      m.pointerMove(170, 170);
      assert.deepEqual(m.takeEvents().map(e => [e.name, e.source_path]), expected);
      m.pointerUp(180, 180, button);
      assert.deepEqual(m.takeEvents().map(e => [e.name, e.source_path]), expected);
      m.pointerMove(160, 160);
      assert.deepEqual(m.events(), []);
    }
  } finally {
    m.dispose();
  }
}

export function verifyHosts(load) {
  for (const [file, name, x, y] of [
    ["capture_listeners.riv", "slotADragged", 100, 44],
    ["nested_mesh_pointers.riv", "HostDragged", 430, 300],
  ]) {
    const m = new Movie(load(file));
    try {
      m.select(0, -1, 0);
      m.picture(0);
      const idx = m.board.machines[0].inputs.findIndex(i => i.name === name);
      m.pointerDown(x, y);
      assert.equal(m.picture().inputs[idx], 0);
      m.pointerMove(x + 10, y);
      assert.equal(m.picture().inputs[idx], 1);
      m.pointerUp(x + 10, y);
    } finally {
      m.dispose();
    }
  }
}
