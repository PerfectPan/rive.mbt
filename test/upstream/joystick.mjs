import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

function near(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 0.001, `${actual} should be close to ${expected}`);
}

export function verifyAxes(load) {
  const bytes = load("joystick_flag_test.riv");
  const m = new Movie(bytes), other = new Movie(bytes);
  try {
    assert.equal(m.setJoystick(10, 1, 0), false);
    m.select(0);
    other.select(0);
    assert.ok(!m.board.warnings.includes("Joystick"));
    const x = player => player.componentProp("invert_x_rect", 13);
    const y = () => m.componentProp("invert_y_ellipse", 13);
    near(x(m), 350);
    near(y(), 425.249481);
    for (const [value, rect, ellipse] of [
      [1, 300, 400], [-1, 400, 450], [0.375, 331.25, 415.625], [2, 300, 400],
    ]) {
      assert.ok(m.setJoystick(10, value, 0));
      assert.ok(m.setJoystick(9, 0, value));
      near(x(m), rect);
      near(y(), ellipse);
      const draws = m.picture(0).draws;
      assert.deepEqual(m.picture().draws, draws);
      m.picture(0.2, true);
      near(x(m), rect);
      near(y(), ellipse);
      near(x(other), 350);
    }

    const before = m.picture();
    for (const args of [
      [10, NaN, 1], [10, -1, Infinity], [10, -1, -Infinity], [10, -1, Number.MAX_VALUE],
      [10, "1", 0], [10, null, 0], [1, 1, 1], [-1, 0, 0], [10.5, 0, 0],
      [2 ** 32 + 10, -1, 0], [10, -1, 0, "missing"], [10, -1, 0, {}],
    ]) {
      assert.equal(m.setJoystick(...args), false);
      assert.deepEqual(m.picture(), before);
    }
    m.select(0);
    near(x(m), 350);
  } finally {
    m.dispose();
    other.dispose();
  }

  const nested = new Movie(load("joystick_nested_remap.riv"));
  try {
    nested.select(1);
    near(nested.componentProp("rect", 13, "child"), 250);
    for (const [value, expected] of [[1, 500], [-1, 0], [0.375, 343.75]]) {
      assert.ok(nested.setJoystick(5, value, 0));
      near(nested.componentProp("rect", 13, "child"), expected);
      nested.picture(0);
      near(nested.componentProp("rect", 13, "child"), expected);
      nested.picture(0.5, true);
      near(nested.componentProp("rect", 13, "child"), expected);
    }
  } finally {
    nested.dispose();
  }
  const chain = new Movie(load("nested_remap_time_lag.riv"));
  try {
    chain.select(chain.info.boards.findIndex(b => b.name === "joystick_chain"), -1, 0);
    for (const axis of [-0.5, 0, 0.5, 1]) {
      chain.vmSetNumber("x", axis);
      chain.picture(1 / 60);
      near(chain.componentProp("dot", 13, "middle/leaf"), (axis + 1) * 50);
    }
  } finally {
    chain.dispose();
  }
}

export async function verifyBoundAxes(load) {
  const bytes = load("joystick_databound_keyframe_test.riv");
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    const check = (dt, x, y) => {
      const pos = m.picture(dt).draws.find(d => d.id === 2).transform;
      near(pos.x, x);
      near(pos.y, y);
    };
    check(0, 38.910015, 50);
    for (let i = 0; i < 5; i++) {
      m.pointerMove(i * 100, 250);
      check(0.2, 0.91002 + 50 * i, 90 + 40 * i);
    }
    // Why: select() settles at time zero. The explicit first 16 ms advance
    // below also advances the y-axis timeline before the first pointer move.
    m.select(0, -1, 0);
    check(0.016, 38.910015, 53.2);
    m.pointerMove(100, 250);
    check(0.2, 50.910019, 93.2);
    for (const [name, value] of Object.entries({ xStartPos: 50, xEndPos: 450, yStartPos: 0, yEndPos: 500 })) {
      m.vmSetNumber(name, value);
    }
    check(0.016, 131.456024, 116);
    m.pointerMove(200, 250);
    check(0.2, 211.456024, 216);
  } finally {
    m.dispose();
  }
  const steps = [{ dt: 0.016 }];
  for (const x of [0, 100, 200, 300, 400]) {
    steps.push({ dt: 0.2, update(_, movie, sm) {
      sm.pointerMove(x, 250, 0);
      movie.pointerMove(x, 250);
    } });
  }
  assertStrictPixels("bound joystick", await compare(bytes, { machine: 0, bind: true, steps }));
}

export function verifyBoundFrames(load) {
  const m = new Movie(load("data_bind_keyframes_test.riv"));
  try {
    for (const [clip, machine] of [[-1, 0], [0, -1]]) {
      m.select(0, clip, machine);
      assert.ok(!m.board.warnings.includes("DataBind"));
      const x = dt => m.picture(dt).draws.find(d => d.id === 12).transform.x;
      m.vmSetString("keyfTextStart", "A🐬");
      m.vmSetNumber("startX", 424.25);
      near(x(0), 424.25);
      assert.deepEqual(m.textRunsByIds([6]), ["A🐬"]);
      m.vmSetString("keyfTextStart", "B");
      m.vmSetNumber("startX", 120);
      near(x(0), 120);
      assert.deepEqual(m.textRunsByIds([6]), ["B"]);
      near(x(0.25), 120);
      near(x(0.25), 195.524384);
      near(x(0.25), 298.512207);
      m.picture(0.1);
      assert.deepEqual(m.textRunsByIds([6]), ["global text end"]);
    }
  } finally {
    m.dispose();
  }
}
