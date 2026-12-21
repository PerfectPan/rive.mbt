// Adapted from rive-app/rive-runtime tests/unit_tests/runtime (MIT).
// The original assertions and license are in the pinned external checkout.
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../../packages/host/runtime.mjs";
import { hit } from "../../packages/host/canvas.mjs";

function near(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 0.001, JSON.stringify({ actual, expected }));
}

export function verify(load) {
  // nested_artboard_opacity_test.cpp: a child's background inherits the host alpha.
  const nested = new Movie(load("nested_artboard_opacity.riv"));
  nested.select();
  const child = nested.picture().draws.find((d) => d.id < 0);
  assert.ok(child);
  near(child.opacity, 0.3275);

  // ik_test.cpp: check the roots of both transforms and the world-space target.
  const ik = new Movie(load("two_bone_ik.riv"));
  ik.select(0, 0);
  const poses = [
    [0, 64.315681, 148.188354, 296, 202],
    [1, 240.127563, 225.076477, 450, 337],
  ];
  for (const [time, elbowX, elbowY, x, y] of poses) {
    const [a, b] = ik.picture(time, true).bones;
    near(a.x, 26.015255);
    near(a.y, 475.214966);
    near(b.x, elbowX);
    near(b.y, elbowY);
    near(a.tip_x, b.x);
    near(a.tip_y, b.y);
    near(b.tip_x, x);
    near(b.tip_y, y);
  }

  // state_machine_event_test.cpp: use the upstream pointer coordinates twice.
  const lamp = new Movie(load("light_switch.riv"));
  lamp.select(0, -1, 0);
  const ctx = createCanvas(lamp.board.width, lamp.board.height).getContext("2d");
  const targets = new Set(lamp.machine.listeners.map((x) => x.target));
  const slot = lamp.machine.inputs.findIndex((i) => i.name === "On");
  assert.equal(lamp.picture().inputs[slot], 1);
  for (const expected of [0, 1]) {
    const target = hit(ctx, lamp.picture(), targets, 150, 258);
    assert.ok(target >= 0);
    lamp.pointer(target, 2);
    lamp.pointer(target, 3);
    assert.equal(lamp.picture().inputs[slot], expected);
  }
}
