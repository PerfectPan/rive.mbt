// The step sequences and observations use the pinned runtime's
// data_binding_converters_test.cpp, data_binding_test.cpp, quiet_rows_test.cpp
// and state_change_reuse_test.cpp. Check positions in board coordinates.
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

function open(load, name) {
  const m = new Movie(load(name + ".riv"));
  m.select(0, -1, 0);
  assert.deepEqual(m.board.warnings, []);
  return m;
}

const near = (actual, expected) =>
  assert.ok(Math.abs(actual - expected) < 0.001, JSON.stringify({ actual, expected }));

export function verifyInterpolatedValues(load) {
  const bytes = load("data_converter_interpolator_reset.riv");
  const m = new Movie(bytes);
  const peer = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    assert.deepEqual(m.board.warnings, []);
    const value = p => {
      const d = p.draws.find(d => d.id === 1);
      return [d.transform.x, d.paints[0].stops[0].argb];
    };
    const red = 0xffff0000, green = 0xff00ff00;
    m.vmSetNumber("xPos", 250);
    m.vmSetColor("col", red);
    assert.deepEqual(value(m.picture(0.1)), [250, red]);
    // The frame that takes a new target still shows the old one; the next shows
    // the first step of a one second tween, for the number and the color
    // through the same converter.
    m.vmSetNumber("xPos", 500);
    m.vmSetColor("col", green);
    assert.deepEqual(value(m.picture(0.016)), [250, red]);
    assert.deepEqual(value(m.picture(0.016)), [254, 0xfffb0400]);
    // Reading the frame again moves nothing, and the same input restarts nothing.
    const before = m.picture();
    assert.deepEqual(m.picture(), before);
    m.vmSetNumber("xPos", 500);
    m.vmSetColor("col", green);
    near(value(m.picture(0.016))[0], 258);

    // A rebind starts the converters over. Two frames with time pass before
    // the next change, so it eases instead of being taken as it is.
    m.resetViewModel();
    m.vmSetNumber("xPos", 250);
    m.vmSetColor("col", red);
    assert.deepEqual(value(m.picture(0.1)), [250, red]);
    m.picture(0);
    m.picture(0.016);
    m.vmSetNumber("xPos", 400);
    m.vmSetColor("col", 0xffff4400);
    assert.deepEqual(value(m.picture(0)), [250, red]);
    assert.deepEqual(value(m.picture(0)), [250, red]);
    for (let i = 0; i < 21; i++) m.picture(0.03);
    assert.deepEqual(value(m.picture()), [344.5, 0xffff2b00]);
    // Retarget before the previous tween has finished.
    m.vmSetNumber("xPos", 20);
    m.vmSetColor("col", 0xc08afb0a);
    assert.deepEqual(value(m.picture(0)), [344.5, 0xffff2b00]);
    for (let i = 0; i < 5; i++) m.picture(0.03);
    near(value(m.picture())[0], 311.12497);
    assert.equal(value(m.picture())[1], 0xf6ed5101);
    for (let i = 0; i < 9; i++) m.picture(0.03);
    near(value(m.picture())[0], 240.40001);
    assert.equal(value(m.picture())[1], 0xe5ce9104);
    for (let i = 0; i < 20; i++) m.picture(0.03);
    assert.deepEqual(value(m.picture()), [20, 0xc08afb0a]);
    // A landed tween that gets a new target starts a fresh one.
    m.vmSetNumber("xPos", 125);
    m.vmSetColor("col", 0x904c9f96);
    assert.deepEqual(value(m.picture(0)), [20, 0xc08afb0a]);
    assert.deepEqual(value(m.picture(0.1)), [30.5, 0xbb84f218]);
    for (let i = 0; i < 9; i++) m.picture(0.1);
    assert.deepEqual(value(m.picture()), [125, 0x904c9f96]);

    // Another player of the file has converters of its own.
    peer.select(0, -1, 0);
    peer.vmSetNumber("xPos", 500);
    assert.equal(value(peer.picture(0.1))[0], 500);
    assert.equal(value(peer.picture(0.016))[0], 500);
    assert.deepEqual(value(m.picture()), [125, 0x904c9f96]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

export function verifyZeroDuration(load) {
  const m = open(load, "interpolation_zero_duration");
  try {
    const x = p => p.draws.find(d => d.id === 4).transform.x;
    assert.equal(x(m.picture(0.1)), 0);
    m.vmSetNumber("objectX", 200);
    for (let i = 0; i < 15; i++) near(x(m.picture(0.1)), Math.min(200, i * 20));

    m.vmSetNumber("interpValue", 0);
    m.picture(0.016);
    m.vmSetNumber("objectX", 400);
    assert.equal(x(m.picture(0.016)), 400);
    for (let i = 0; i < 15; i++) assert.equal(x(m.picture(0.1)), 400);

    m.vmSetNumber("interpValue", 1);
    m.picture(0.016);
    m.vmSetNumber("objectX", 200);
    assert.equal(x(m.picture(0.016)), 400);
    for (let i = 1; i <= 15; i++) near(x(m.picture(0.1)), Math.max(200, 400 - i * 20));
  } finally {
    m.dispose();
  }
}

export async function verifyInterpolatedPointer(load) {
  const steps = [{ dt: 0 }, { dt: 0.016 }];
  const hold = count => {
    for (let i = 0; i < count; i++) steps.push({ dt: 0.032 });
  };
  const press = x => {
    const pointer = method => (_, movie, state) => {
      state[method](x, 25, 0);
      movie[method](x, 25);
    };
    steps.push(
      { dt: 0.016, update: pointer("pointerDown") },
      { dt: 0.016 },
      { dt: 0.016, update: pointer("pointerUp") },
      { dt: 0.016 },
    );
  };
  const check = (x, color, offset = 0) => {
    steps.at(-1 - offset).inspect = ({ movie, picture }) => {
      const rect = picture.draws.find(d => d.id === 4);
      near(rect.transform.x, x);
      if (color !== undefined) assert.equal(rect.paints[0].stops[0].argb, color);
      assert.deepEqual(movie.picture(), picture);
    };
  };
  press(25);
  // The release frame takes the new target. The authored curve starts slowly.
  check(250, 0xff00ffff, 1);
  check(250.0731, 0xff00ffff);
  hold(31);
  check(400, 0xff00880d);
  press(425);
  check(400, 0xff00880d, 1);
  hold(10);
  check(329.349);
  // On interruption the old tween still contributes to the next position.
  press(25);
  check(315.3596, undefined, 2);
  check(308.0032, undefined, 1);
  check(308.048);
  hold(31);
  check(400, 0xff00880d);
  const frames = await compare(load("time_based_interpolation.riv"), {
    machine: 0, bind: true, steps,
  });
  assertStrictPixels("time_based_interpolation", frames);
}

export function verifyEasedRows(load) {
  const m = open(load, "quiet_interpolator_rows");
  try {
    for (let i = 0; i < 90; i++) m.picture(1 / 60);
    const tint = d => d.paints[0].stops[0].argb;
    // The eased row's x, y through a group and tint, then the other row and
    // the two gate flags.
    const rows = p => {
      const [gate, otherGate, row, other] = p.draws;
      return [
        row.transform.x, row.transform.y, tint(row),
        other.transform.x, other.transform.y, tint(other),
        tint(gate), tint(otherGate),
      ];
    };
    const step = () => {
      const p = m.picture(1 / 60);
      assert.deepEqual(m.picture(), p);
      return rows(p);
    };
    const grey = 0xff808080, green = 0xff3ba55c, blue = 0xff2060e0;
    const retarget = n => {
      m.vmSetNumber("items/0/n", n);
      m.vmSetNumber("gates/0/n", n);
    };
    assert.deepEqual(step(), [10, 20, grey, 60, 180, blue, grey, green]);
    // 80 moves the row, doubles its y through the group and changes its tint.
    retarget(80);
    m.vmSetColor("items/0/tint", 0xffe0a557);
    assert.deepEqual(step(), [10, 20, grey, 60, 180, blue, grey, green]);
    let v = step();
    near(v[0], 14.6667);
    near(v[1], 29.3333);
    assert.equal(v[2], 0xff86827d);
    for (let i = 2; i < 8; i++) step();
    // 30 arrives before the first move lands: the row dips and then follows
    // the old tween for a while before turning back.
    retarget(30);
    m.vmSetColor("items/0/tint", blue);
    v = step();
    near(v[0], 47.3333);
    assert.equal(v[2], 0xffb3946a);
    v = step();
    near(v[0], 46.1778);
    assert.equal(v[2], 0xffa99172);
    // The gate compares the eased value, which is still under 50.
    assert.equal(v[6], grey);
    v = step();
    near(v[0], 49.0667);
    assert.equal(v[6], green);
    for (let i = 11; i < 16; i++) step();
    assert.equal(step()[6], green);
    assert.equal(step()[6], grey);
    for (let i = 17; i < 24; i++) step();
    // The other row never moved.
    assert.deepEqual(step(), [30, 60, blue, 60, 180, blue, grey, green]);
    // A swap moves each row with its item's values and gate.
    assert.ok(m.vmListSwap("items", 0, 1));
    assert.ok(m.vmListSwap("gates", 0, 1));
    assert.deepEqual(step(), [60, 120, blue, 30, 120, blue, green, grey]);
  } finally {
    m.dispose();
  }
}

export function verifyEasedKeyframes(load) {
  const bytes = load("state_return_reuse.riv");
  const m = new Movie(bytes);
  const peer = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    const mark = p => {
      const { x, y } = p.draws.find(d => d.id === 5).transform;
      return [x, y];
    };
    for (let i = 0; i < 30; i++) m.picture(1 / 60);
    // The keyframe reads target through a half second interpolator: the frame
    // that takes 200 still shows the first key, and the next one a thirtieth
    // of the way. Reading the frame again moves nothing.
    m.vmSetNumber("target", 200);
    assert.deepEqual(mark(m.picture(1 / 60)), [40, 270]);
    const still = m.picture();
    assert.deepEqual(m.picture(), still);
    near(mark(m.picture(1 / 60))[0], 45.333332);
    assert.equal(mark(m.picture())[1], 270);
    // A new target shows the old tween's next step first.
    m.vmSetNumber("target", 60);
    near(mark(m.picture(1 / 60))[0], 50.666664);
    assert.equal(mark(m.picture())[1], 270);
    // Leaving the animation and coming back makes a new instance, which takes
    // the value as it is.
    m.vmSetBoolean("flip", true);
    assert.deepEqual(mark(m.picture(1 / 60)), [280, 250]);
    m.vmSetBoolean("flip", false);
    assert.deepEqual(mark(m.picture(1 / 60)), [60, 250]);
    // Another player of the file eases the same keyframe on its own.
    peer.select(0, -1, 0);
    for (let i = 0; i < 30; i++) peer.picture(1 / 60);
    peer.vmSetNumber("target", 200);
    assert.deepEqual(mark(peer.picture(1 / 60)), [40, 270]);
    near(mark(peer.picture(1 / 60))[0], 45.333332);
    assert.deepEqual(mark(m.picture()), [60, 250]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

// Two rows start in opposite directions. Reordering keeps their clocks,
// while replacing one item must discard its old clock and gate.
export function verifyEasedRowChanges(load) {
  const m = open(load, "quiet_interpolator_rows");
  const set = (index, n, color) => {
    m.vmSetNumber(`items/${index}/n`, n);
    m.vmSetNumber(`gates/${index}/n`, n);
    m.vmSetColor(`items/${index}/tint`, color);
  };
  const advance = count => {
    for (let i = 0; i < count; i++) m.picture(1 / 60);
  };
  const check = (...rows) => {
    const picture = m.picture();
    const { draws } = picture;
    assert.equal(draws.length, 2 * rows.length);
    for (const [i, [x, tint, gate]] of rows.entries()) {
      const row = draws[rows.length + i];
      near(row.transform.x, x);
      near(row.transform.y, 2 * x + 60 * i);
      assert.equal(row.paints[0].stops[0].argb, tint);
      assert.equal(draws[i].paints[0].stops[0].argb, gate);
    }
    assert.deepEqual(m.picture(), picture);
  };
  const grey = 0xff808080, green = 0xff3ba55c;
  const second = [60, 0xff2060e0, green];
  try {
    advance(90);
    set(0, 90, 0xfff85019);
    advance(1);
    set(1, 0, 0xffd92670);
    advance(4);
    for (const list of ["items", "gates"]) assert.ok(m.vmListSwap(list, 0, 1));
    advance(1);
    check([44, 0xff5151c2, grey], [36.666664, 0xffa8705e, grey]);
    advance(3);
    set(0, 87, 0xff4433fa);
    advance(3);
    for (const list of ["items", "gates"]) assert.ok(m.vmListRemove(list, 1));
    advance(1);
    check([33.4, 0xff8a38a9, grey]);
    assert.ok(m.vmListInsert("items", 1, "Item", "B"));
    assert.ok(m.vmListInsert("gates", 1, "GateItem", "GB"));
    advance(1);
    check([34.933334, 0xff8d34ab, grey], second);
    advance(2);
    set(1, 20, 0xff8899aa);
    advance(5);
    for (const list of ["items", "gates"]) assert.ok(m.vmListSwap(list, 0, 1));
    advance(1);
    check([46.666664, 0xff4373ce, grey], [69.6, 0xff6230de, green]);
    advance(2);
    m.resetViewModel();
    advance(1);
    check([10, grey, grey], second);
  } finally {
    m.dispose();
  }
}

// serialized_rendering_test.cpp checks that the interpolator runs until
// settling. The formatter after it must see each intermediate value.
export function verifyEasedText(load) {
  const movie = new Movie(load("interpolate_to_end.riv"));
  try {
    movie.select(1, -1, 0);
    assert.equal(movie.board.name, "child");
    const step = dt => {
      const frame = movie.picture(dt);
      const [text] = movie.textRunsByIds([movie.board.text_runs[0].id]);
      assert.deepEqual(movie.picture(), frame);
      return text;
    };
    assert.equal(step(0.1), "0.000000");
    movie.vmSetNumber("num", 1000);
    assert.equal(step(0.001), "0.000000");
    for (const value of [250, 500, 750, 1000, 1000]) {
      assert.equal(step(0.25), value.toFixed(6));
    }
  } finally {
    movie.dispose();
  }
}
