import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const labels = picture => picture.draws.filter(d => d.text).map(d => d.text.paragraphs
  .flatMap(p => p.lines).flatMap(l => l.segments).map(s => s.text).join(""));

function step(m, count) {
  for (let i = 0; i < count; i++) m.picture(0.016);
  const picture = m.picture();
  assert.deepEqual(m.picture(), picture);
  return picture;
}

// Follow the Main board in component_test.cpp. StrokedButton's bindings
// reference ButtonVM, so it draws the authored label and rectangle width.
export function verifySwap(load) {
  const m = new Movie(load("stateful_artboard_swap.riv"));
  try {
    m.select(0, -1, 0);
    const empty = step(m, 2);
    assert.deepEqual(empty.draws.map(d => d.id), [0]);
    assert.equal(m.vmGet("buttonArtboard").number, -1);
    const set = index => {
      const before = m.picture();
      m.vmSetArtboard("buttonArtboard", index);
      assert.equal(m.vmGet("buttonArtboard").number, index);
      assert.deepEqual(m.picture(), before);
      return step(m, 5);
    };
    const check = (picture, label, color, width) => {
      const shapes = picture.draws.filter(d => d.id < 0 && !d.text);
      assert.equal(shapes.length, 4);
      const [row, rect] = shapes;
      assert.deepEqual(labels(picture), [label]);
      assert.equal(row.paints[0].stops[0].argb, color);
      assert.deepEqual([row.transform.x, row.transform.y], [57.01171875, 66.83203125]);
      assert.ok(shapes.every(d => d.paints.every(p => p.width === 0)));
      const points = rect.paths[0].segments;
      assert.equal(Math.max(...points.map(p => p[0])), width);
      assert.equal(Math.max(...points.map(p => p[1])), 24);
    };
    const click = (x, y) => [m.pointerDown(x, y), m.pointerUp(x, y)];
    const button = set(2);
    check(button, "Initial value", 0xff000000, 10);
    assert.deepEqual(click(108, 90), [false, true]);
    assert.deepEqual(click(300, 300), [false, false]);
    assert.deepEqual(set(2).draws, button.draws);
    check(set(1), "text", 0xff191919, 17);
    assert.deepEqual(click(108, 90), [false, false]);
    assert.deepEqual(set(2).draws, button.draws);
    assert.deepEqual(click(150, 90), [false, true]);
    assert.deepEqual(set(-1).draws, empty.draws);
    assert.deepEqual(click(108, 90), [false, false]);
    assert.deepEqual(set(2).draws, button.draws);
    for (const bad of [-2, 3, 1.5, NaN, Infinity]) {
      assert.throws(() => m.vmSetArtboard("buttonArtboard", bad));
      assert.equal(m.vmGet("buttonArtboard").number, 2);
    }
    assert.deepEqual(m.board.warnings, []);
  } finally {
    m.dispose();
  }
}

// Select evaluates the first frame at zero. The stateful child keeps
// receiving the parent's label and width while another model is visible.
export function verifySourceSwitch(load) {
  const m = new Movie(load("stateful_source_switch.riv"));
  try {
    m.select(0, -1, 0);
    let frame = 0;
    const run = (count, board, label, start, delta = -1.6) => {
      for (let i = 0; i < count; i++, frame++) {
        const picture = step(m, frame === 0 ? 0 : 1);
        const names = labels(picture);
        assert.deepEqual(names, board < 0 ? [] : [label], "frame " + frame);
        if (board < 0) {
          assert.deepEqual(picture.draws.map(d => d.id), [0]);
          continue;
        }
        const shape = picture.draws.find(d => d.id < 0 && !d.text);
        assert.equal(shape.paints[0].stops[0].argb, [null, 0xff747474, 0xff00ac27, 0xfffe0000][board]);
        if (start !== undefined) {
          const width = m.componentProp("", 20, "stateful_nested");
          assert.ok(Math.abs(width - (start + i * delta)) < 0.001, "width at frame " + frame);
        }
      }
    };
    const set = id => m.vmSetArtboard("sourceArtboard", id);
    run(6, 1, "Initial value", 200);
    set(3);
    run(5, 3, "Initial value", 190.4);
    m.vmSetString("labelInput", "Matching A");
    run(10, 3, "Matching A", 182.4);
    set(2);
    run(5, 2, "Initial value");
    m.vmSetString("labelInput", "Different B");
    run(10, 2, "Initial value");
    set(3);
    run(5, 3, "Different B", 142.4);
    m.vmSetString("labelInput", "Matching A Again");
    run(10, 3, "Matching A Again", 134.4);
    set(-1);
    run(4, -1);
    set(3);
    run(6, 3, "Matching A Again", 112);
    set(2);
    run(4, 2, "Initial value");
    set(1);
    run(5, 1, "Matching A Again", 104, 1.6);
    m.vmSetString("labelInput", "Final");
    run(3, 1, "Final", 112, 1.6);
    assert.equal(frame, 73);
    set(-1);
    assert.deepEqual(m.picture(0.5, true).draws.map(d => d.id), [0]);
    set(2);
    assert.deepEqual(labels(m.picture(0.5, true)), ["Initial value"]);
    assert.deepEqual(m.board.warnings, []);
  } finally {
    m.dispose();
  }
}

export function verifyLifetime(load) {
  for (const [file, key, start, ids] of [
    ["stateful_source_switch.riv", "sourceArtboard", 1, [3, 2, 1, -1]],
    ["stateful_artboard_swap.riv", "buttonArtboard", -1, [2, 1, -1]],
    ["stateful_bindable_host.riv", "someArtboard", 1, [1, -1]],
  ]) {
    const bytes = load(file);
    const m = new Movie(bytes), other = new Movie(bytes);
    try {
      for (const movie of [m, other]) movie.select(0, -1, 0);
      const initial = m.picture(0), peer = other.picture();
      m.vmSetArtboard(key, -1);
      assert.ok(m.picture(0).draws.every(d => d.id >= 0), file);
      m.resetViewModel();
      assert.deepEqual(m.picture(0).draws, initial.draws, file);
      assert.equal(m.vmGet(key).number, start, file);
      for (let i = 0; i < 850; i++) {
        const index = ids[i % ids.length];
        if (i % 137 === 0) m.resetViewModel();
        m.vmSetArtboard(key, index);
        const picture = i % 41 === 0 ? m.picture(0.25, true) : m.picture(0);
        assert.equal(picture.draws.some(d => d.id < 0), index !== -1, file + " change " + i);
      }
      assert.deepEqual(other.picture(), peer, file);
    } finally {
      m.dispose();
      other.dispose();
    }
  }
}
