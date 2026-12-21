import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

function open(load, name, machine = 0) {
  const movie = new Movie(load("nested_remap_time_lag.riv"));
  const board = movie.info.boards.findIndex(b => b.name === name);
  assert.ok(board >= 0, name);
  movie.select(board, -1, machine);
  return movie;
}

function dot(m, path = "leaf") {
  return m.componentProp("dot", 13, path);
}

// The pinned nested_remap_time_lag_test.cpp advances once after each write.
// Reading the current pose does not count as a step.
export function verifySameFrame(load) {
  for (const [name, expected] of [
    ["bound_remap", [25, 50, 75, 100]],
    ["overlapping_remaps", [50, 50, 50, 50]],
    ["remap_then_simple", [75, 75, 75, 75]],
    ["remap_then_state_machine", [75, 75, 75, 75]],
    ["state_machine_then_remap", [25, 50, 75, 100]],
  ]) {
    const m = open(load, name);
    try {
      const positions = [0.25, 0.5, 0.75, 1].map(t => {
        m.vmSetNumber("t", t);
        m.picture(1 / 60);
        return dot(m);
      });
      assert.deepEqual(positions, expected, name);
    } finally {
      m.dispose();
    }
  }
}

export function verifyHalfMix(load) {
  // Rows give the duration, an optional write and the native x after advancing.
  // In particular writing the same time again does not restart the blend.
  for (const steps of [
    [[1 / 60, 1, 0], [1 / 60, null, 50], [1 / 60, null, 75], [1 / 60, null, 87.5]],
    [
      [0, 0, 0], [1 / 60, 0.75, 0], [0.02, 0.4375, 37.5], [0.135, 0.125, 40.625],
      [0.005, null, 26.5625], [0, 0.5625, 19.53125], [1 / 60, 0.25, 37.890625],
      [0.02, 1, 31.4453125], [0.135, 0.6875, 65.72265625], [0.005, 0.375, 67.236328125],
      [0, 0.0625, 52.3681640625], [1 / 60, null, 29.30908203125], [0.02, 0.5, 17.779541015625],
    ],
    [
      [0, 1, 0], [0, 1, 50], [0, 0.5, 75], [0, null, 62.5], [0, 0.25, 56.25],
      [0, 0, 40.625], [0, 1, 20.3125], [0, null, 60.15625], [0, null, 80.078125],
    ],
  ]) {
    const m = open(load, "half_mix_remap");
    try {
      assert.equal(dot(m), 0);
      for (const [dt, t, expected] of steps) {
        if (t !== null) m.vmSetNumber("t", t);
        m.picture(dt);
        assert.equal(dot(m), expected);
      }
    } finally {
      m.dispose();
    }
  }
}

export function verifyStaticHost(load) {
  for (const [name, expected] of [
    ["bound_remap", [0, 0, 100, 100, 35]],
    ["half_mix_remap", [0, 0, 50, 75, 55]],
  ]) {
    const m = open(load, name, -1);
    try {
      const positions = [dot(m)];
      for (const [dt, t] of [[0, 1], [0.01], [0, 0.35], [0]]) {
        if (t !== undefined) m.vmSetNumber("t", t);
        m.picture(dt);
        positions.push(dot(m));
      }
      assert.deepEqual(positions, expected, name);
    } finally {
      m.dispose();
    }
  }
}

export function verifyJoystickChain(load) {
  // The direct joystick target updates on both hosts. Only a state machine
  // settles the second link within the same advance.
  const active = open(load, "joystick_chain");
  const passive = open(load, "joystick_chain", -1);
  try {
    for (const [axis, dt, now, later] of [
      [-0.5, 1 / 60, 25, 0], [0, 1 / 60, 50, 25], [0.5, 0, 75, 50],
      [1, 0.02, 100, 75], [1, 0.13, 100, 100], [-1, 0, 0, 100],
    ]) {
      for (const m of [active, passive]) {
        m.vmSetNumber("x", axis);
        m.picture(dt);
      }
      assert.equal(dot(active, "middle/leaf"), now);
      assert.equal(dot(passive, "middle/leaf"), later);
    }
  } finally {
    active.dispose();
    passive.dispose();
  }
}

export function verifyReadsAndSeek(load) {
  const m = open(load, "half_mix_remap");
  const peer = open(load, "half_mix_remap");
  try {
    m.vmSetNumber("t", 1);
    m.picture(1 / 60);
    m.picture(0);
    const frame = m.picture(0);
    assert.equal(dot(m), 75);
    assert.deepEqual(m.picture(), frame);
    assert.equal(dot(m), 75);
    assert.equal(dot(peer), 0);
    assert.equal(peer.vmGet("t").number, 0);
    for (let i = 0; i < 2; i++) {
      m.picture(0.5, true);
      assert.equal(dot(m), 50);
      m.picture(0);
      assert.equal(dot(m), 75);
    }
  } finally {
    m.dispose();
    peer.dispose();
  }
}
