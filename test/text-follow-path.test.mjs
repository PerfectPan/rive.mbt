import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { glyphState, modifierParts, peakOpacity, prepareTextModifiers } from "../packages/host/text-modifier.mjs";
import { compare } from "./reference.mjs";
import { assertTextPlacement } from "./text-ink.mjs";
import { load } from "./upstream/snapshot.mjs";

// Both renderers must use the same font to compare distances along a curve.
function embeddedFont() {
  const movie = new Movie(load("text_follow_path_shape_length.riv"));
  try {
    return [[141, { 203: "Inter", 204: 37163 }], [106, { 212: Uint8Array.from(movie.fontBytes(0)) }]];
  } finally {
    movie.dispose();
  }
}
const font = embeddedFont();

function label(b, target, { content = "MoonBit Rive 8", size = 17, text, group, modifier } = {}) {
  const t = b.add(134, { 5: 0, 13: 40, 14: 25, ...text });
  const style = b.add(137, { 5: t, 274: size, 279: 0 });
  b.paint(style, "ffffff");
  b.add(135, { 5: t, 272: style, 268: content });
  const g = b.add(159, { 5: t, ...group });
  b.add(158, { 5: g });
  return b.add(547, { 5: g, 778: target, ...modifier });
}

const horizontal = [[0, 0], [300, 0]];
function scene({ points, direct = false, shape, ellipse = false, animated = false, ...options } = {}) {
  const b = new Board("Path", 420, 260);
  const s = b.add(3, { 5: 0, 13: 63, 14: 112, ...shape });
  const path = b.add(ellipse ? 4 : 16, ellipse ? { 5: s, 20: 170, 21: 130 } : { 5: s });
  if (points) {
    for (const [x, y] of points) b.add(5, { 5: path, 24: x, 25: y });
  } else if (!ellipse) {
    b.add(6, { 5: path, 24: 0, 25: 15, 86: Math.atan2(-87, 92), 87: Math.hypot(92, 87) });
    b.add(6, { 5: path, 24: 247, 25: -10, 84: Math.atan2(96, -107), 85: Math.hypot(107, 96) });
  }
  const mod = label(b, direct ? path : s, options);
  if (animated) b.clip("Slide", 60, [[mod, 786, [[0, 0], [60, 1]]]], 0);
  return packBoards([b], font);
}

function follow(picture) {
  return picture.draws.find(d => d.text).text.modifiers.groups[0].follow[0];
}

async function check(options) {
  await compare(scene(options), { embeddedFonts: true, steps: [{ inspect: assertTextPlacement }] });
}

test("text follows tangent and distance through turns, partial ranges and transformed targets", async () => {
  for (const options of [
    { direct: true, shape: { 15: 0.23, 16: 1.1, 17: 0.8 } },
    { text: { 13: 180, 14: 102, 15: 0.4, 16: 0.75 } },
    { points: [[240, 0], [0, 0]] },
    { points: [[0, 0], [0, 160]], shape: { 13: 122, 14: 50 } },
    { modifier: { 782: false } },
    { modifier: { 785: 0.57 } },
    { modifier: { 783: 0.68, 784: 0.18, 786: -0.12 } },
    { modifier: { 783: 0.83, 784: 0.99 } },
    { ellipse: true, shape: { 13: 205, 14: 135 }, modifier: { 786: 0.9 } },
  ]) await check(options);
});

test("wrapping uses the preceding baseline while explicit paragraphs keep their own offset", async () => {
  const box = { points: horizontal, shape: { 13: 23, 14: 87 }, size: 40, text: { 284: 1, 285: 90 } };
  for (const content of ["ab cd", "ab\ncd"]) {
    for (const radial of [false, true]) {
      await check({ ...box, content, modifier: { 779: radial } });
    }
  }
  await check({ ...box, points: [[0, 0], [0, 160]], content: "ab cd",
    group: { 335: 4, 322: 5, 323: 8 }, modifier: { 779: true } });
});

test("truncation keeps the last word fragment and the ellipsis on the path", async () => {
  await check({ size: 40, content: "MoonBit", text: { 284: 2, 285: 100, 286: 60, 287: 3, 683: 1 } });
});

test("each character samples its advance centre even when neighbouring advances differ", () => {
  const path = { length: 300, from: 0, to: 1,
    spans: [{ end_distance: 300, samples: [[23, 62, Math.PI / 2], [23, 362, Math.PI / 2]] }] };
  const chunk = { style: 0, text: "abc", width: 38 };
  const line = { baseline: 20, paragraphBaseline: 20, previousBaseline: 0, chunks: [chunk] };
  const plan = prepareTextModifiers({ modifiers: { groups: [{ flags: 0, ranges: [{}], follow: [path] }] } }, [line]);
  const parts = modifierParts(plan, chunk, 0, false, text => [0, 10, 30, 38][text.length], 0, line);
  assert.ok(parts, "the group places the characters along the vertical path");
  assert.deepEqual(parts.map(p => [p.x, p.width]), [[0, 10], [10, 20], [30, 8]]);
  for (const [i, x] of [5, 20, 34].entries()) {
    const state = parts[i].state;
    assert.ok(Math.abs(x + state.e - 23) < 1e-9);
    assert.ok(Math.abs(20 + state.f - (62 + x)) < 1e-9);
    assert.equal(state.b, 1);
  }
  assert.equal(peakOpacity(plan, 0, [line]), 1);
});

test("an animated offset advances only on its own player and survives reads", async () => {
  const bytes = scene({ points: horizontal, animated: true, content: "Bit" });
  const peer = new Movie(bytes);
  try {
    peer.select(0, 0, -1);
    const initial = peer.picture();
    const steps = [0, 0.25, 0.25].map((dt, i) => ({
      dt,
      inspect(frame) {
        assertTextPlacement(frame);
        assert.equal(follow(frame.picture).from, i * 0.25);
        assert.deepEqual(frame.movie.picture(), frame.picture);
        assert.deepEqual(peer.picture(), initial);
      },
    }));
    await compare(bytes, { clip: 0, embeddedFonts: true, steps });
    peer.picture(0.5);
    assert.deepEqual(peer.picture(0, true), initial);
  } finally {
    peer.dispose();
  }
});

function listScene(direct) {
  const b = new Board("Live", 420, 260, { 583: 1 });
  const shape = b.add(3, { 5: 0, 14: 105, 13: 35 });
  const path = b.add(619, { 5: shape });
  label(b, direct ? path : shape);
  // Bind directives occupy no component slots.
  b.records.splice(path + 2, 0, [447, { 586: 874, 588: [1, 0] }]);
  b.records.splice(shape + 2, 0, [447, { 586: 14, 588: [1, 1] }]);
  b.add(53, { 55: "Drive" });
  b.add(57);
  b.add(63);
  return packBoards([b], [
    ...font,
    [435, { 557: "Point" }], [431, { 557: "x", 875: 1 }], [431, { 557: "y", 875: 2 }],
    [437, { 4: "A", 566: 0 }], [442, { 554: 0, 575: 0 }], [442, { 554: 1, 575: 0 }],
    [437, { 4: "B", 566: 0 }], [442, { 554: 0, 575: 190 }], [442, { 554: 1, 575: 0 }],
    [435, { 557: "Root" }], [434, { 557: "points" }], [431, { 557: "origin" }],
    [437, { 4: "Default", 566: 1 }], [441, { 554: 0 }],
    [427, { 549: 0, 550: 0 }], [427, { 549: 0, 550: 1 }], [442, { 554: 1, 575: 105 }],
  ]);
}

test("shape and direct path targets refresh on different updates", async () => {
  for (const direct of [false, true]) {
    const steps = [190, direct ? 190 : Math.hypot(190, 60), Math.hypot(190, 60)].map((length, i) => ({
      dt: 0.016,
      update(vm, movie) {
        if (i === 1) {
          vm.list("points").instanceAt(1).number("y").value = 60;
          movie.vmSetNumber("points/1/y", 60);
        } else if (i === 2) {
          vm.number("origin").value = 150;
          movie.vmSetNumber("origin", 150);
        }
      },
      inspect(frame) {
        assertTextPlacement(frame);
        assert.ok(Math.abs(follow(frame.picture).length - length) < 0.001);
      },
    }));
    await compare(listScene(direct), { machine: 0, embeddedFonts: true, bind: true, steps });
  }
});

test("a damaged path is inert and suppresses the group translation", () => {
  const lines = [{ explicit: 0, chunks: [{ text: "ab", style: 0 }] }];
  const span = { end_distance: 300, samples: [[0, 62, 0], [300, 62, 0]] };
  const good = { length: 300, from: 0, to: 1, wrap: false, spans: [span] };
  const state = (follow) => {
    const plan = prepareTextModifiers({
      modifiers: {
        groups: [{ flags: 4, x: 5, y: 5, ranges: [{ units: 0, measure: 0, mode: 0 }], follow: [follow] }],
        line_breaks: [0],
      },
    }, lines);
    return glyphState(plan, 0, 1, { x: 0, y: 20, line: { paragraphBaseline: 20, previousBaseline: 0 } });
  };
  // A readable path takes the place of the translation of the group.
  assert.deepEqual(rounded(state(good)), { a: 1, b: 0, c: 0, d: 1, e: 5, f: 47, opacity: 1 });
  // A range of no length holds every character at its start, along its direction.
  assert.deepEqual(rounded(state({ ...good, from: 0.5, to: 0.5 })), { a: 1, b: 0, c: 0, d: 1, e: 155, f: 47, opacity: 1 });
  // A path that cannot be read leaves the modifier inert: no character moves,
  // and the translation of the group is still not applied.
  for (const damaged of [
    null,
    {},
    { ...good, length: 0 },
    { ...good, length: NaN },
    { ...good, from: "x" },
    { ...good, spans: [] },
    { ...good, spans: [{ ...span, samples: [[0, 62]] }] },
    { ...good, spans: [{ ...span, end_distance: NaN }] },
    { ...good, spans: [{ ...span, samples: [[0, NaN, 0], [300, 62, 0]] }] },
    { ...good, spans: [span, { ...span, end_distance: 200 }] },
    { ...good, spans: [{ ...span, end_distance: 200 }] },
    { ...good, from: 0.7, to: 0.2 },
    { ...good, spans: [{ ...span, samples: Array(257).fill([0, 62, 0]) }] },
  ]) {
    assert.equal(state(damaged), null);
  }
});

const rounded = (state) => state && Object.fromEntries(Object.entries(state).map(([key, value]) => [key, +value.toPrecision(12)]));
