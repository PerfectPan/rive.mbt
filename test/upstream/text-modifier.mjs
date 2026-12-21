// Ported upstream text modifier assertions (text_modifier_test.cpp and the
// opacity-bucket case of text_test.cpp).
//
// Verification boundary:
// - Exact checks: the values of every modifier group; the coverage of every
//   character against recordings of the pinned native runtime
//   (TextModifierGroup::coverageValues(), advanced 1/32 s per frame); whether a
//   frame draws any text at all; the rows a translation moves its text; the
//   darkness each half of a text draws at.
// - Approximate checks: Canvas2D text rasterization against the official
//   renderer, by mean and fraction of differing pixels.

import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../../packages/host/runtime.mjs";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { assertTextPlacement } from "../text-ink.mjs";
import { coverage as coverageAt, prepareTextModifiers } from "../../packages/host/text-modifier.mjs";
import { compare } from "../reference.mjs";

const FRAME = 0.03125;
const steps = (count) => Array.from({ length: count }, (_, step) => ({ dt: step ? FRAME : 0 }));
const textOf = (picture, id) => picture.draws.find((draw) => draw.id === id)?.text;
const expand = (spec) => spec.flatMap((entry) => (typeof entry === "number" ? [entry] : Array(entry[0]).fill(entry[1])));

// Coverage the native runtime recorded for "text", by frame. The timeline eases
// the range off the word by frame 23 and back from frame 42.
const NATIVE_OPACITY = {
  0: [0.26882, 0.80645, 0.88757, 0.29586],
  1: [0.26452, 0.80216, 0.8923, 0.30059],
  8: [0, 0.50993, 1, 0.6222],
  16: [0, 0, 0.19624, 0.73387],
  17: [0, 0, 0.07285, 0.61049],
  18: [0, 0, 0, 0.48893],
  22: [0, 0, 0, 0.05329],
  32: [0, 0, 0, 0],
  46: [0, 0, 0, 0.48893],
  47: [0, 0, 0.07285, 0.61049],
  64: [0.26882, 0.80645, 0.88757, 0.29586],
};
const TEXTLESS = [23, 41];

// Resolve the modifiers of a text over lines of known text. An entry is the
// text of a line, or `[text, spaces the layout dropped after it]`.
function coverageOf(modifiers, texts) {
  const plan = prepareTextModifiers({ modifiers }, texts.map((entry, explicit) => {
    const [text, droppedAfter = 0] = Array.isArray(entry) ? entry : [entry];
    return { explicit, droppedAfter, chunks: [{ text, style: 0 }] };
  }));
  assert.ok(plan, "the modifiers must change a character");
  return Array.from({ length: plan.total }, (_, i) => coverageAt(plan, 0, i));
}

function near(actual, expected, label, tolerance = 2e-5) {
  assert.equal(actual.length, expected.length, label);
  expected.forEach((value, i) => {
    assert.ok(Math.abs(actual[i] - value) <= tolerance, `${label} ${i}: ${actual[i]} != ${value}`);
  });
}

// The same frame without its text, for telling text ink from the board.
function withoutText(movie, picture, fonts) {
  const canvas = createCanvas(movie.board.width, movie.board.height);
  drawFrame(canvas.getContext("2d"), movie.board, { ...picture, draws: picture.draws.filter((draw) => !draw.text) }, fonts);
  return canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data;
}

function firstInkRow(pixels, bare, width) {
  for (let i = 0; i < pixels.length; i++) {
    if (Math.abs(pixels[i] - bare[i]) > 8) return Math.floor(i / (4 * width));
  }
  return -1;
}

export async function verifyOpacity(load) {
  const bytes = load("text_opacity_modifier.riv");
  const peer = new Movie(bytes);
  try {
    peer.select(0, -1, 0);
    let first;
    let frame = 0;
    // compare() only inspects a step through the step's own `inspect`.
    const inspect = ({ movie, picture, pixels, fonts }) => {
      const at = frame++;
      assert.deepEqual(movie.board.warnings, []);
      assert.deepEqual(movie.picture(), picture, "reading a frame again changes nothing");
      const modifiers = textOf(picture, 1).modifiers;
      assert.ok(modifiers, "the text must report its modifiers");
      assert.deepEqual(modifiers.line_breaks, [0]);
      const [group] = modifiers.groups;
      assert.deepEqual([group.id, group.flags, group.opacity], [7, 32, 1]);
      assert.deepEqual(
        [group.x, group.y, group.rotation, group.scale_x, group.scale_y, group.origin_x, group.origin_y],
        [0, 0, 0, 1, 1, 0, 0],
      );
      const [range] = group.ranges;
      assert.deepEqual(
        [range.units, range.measure, range.mode, range.clamp, range.run, range.ease],
        [0, 0, 0, false, [], []],
      );
      // The file stores single-precision values.
      near(
        [range.modify_from, range.modify_to, range.falloff_from, range.falloff_to, range.strength],
        [0, 1, 0.465, 0.5775, 1],
        "range",
        1e-6,
      );
      // The timeline eases the range across "text", holds, then returns.
      if (at in NATIVE_OPACITY) near(coverageOf(modifiers, ["text"]), NATIVE_OPACITY[at], `frame ${at}`);
      if (at >= TEXTLESS[0] && at <= TEXTLESS[1]) {
        assert.deepEqual(pixels, withoutText(movie, picture, fonts), `frame ${at} must not draw the text`);
      } else {
        assert.notDeepEqual(pixels, withoutText(movie, picture, fonts), `frame ${at} must draw the text`);
      }
      first ??= textOf(picture, 1);
      assert.deepEqual(textOf(peer.picture(), 1), first, "another player of the file keeps its own frame");
    };
    const frames = await compare(bytes, {
      machine: 0, embeddedFonts: true, steps: steps(65).map((step) => ({ ...step, inspect })),
    });
    assert.equal(frames.length, 65);
    assert.equal(frame, 65, "every frame must be inspected");
    frames.forEach((metrics, at) => {
      assert.ok(metrics.mean < 0.06 && metrics.fraction < 0.0015, `frame ${at} ${JSON.stringify(metrics)}`);
    });
  } finally {
    peer.dispose();
  }
}

export async function verifyTranslation(load) {
  const tops = [];
  let frame = 0;
  const inspect = ({ movie, picture, canvas, pixels, fonts }) => {
    const at = frame++;
    assert.deepEqual(movie.board.warnings, []);
    const [group] = textOf(picture, 1).modifiers.groups;
    assert.deepEqual([group.flags, group.x, group.rotation, group.scale_x, group.scale_y], [4, 0, 0, 1, 1]);
    // The keyframes take y to -192 over 60 frames at 60 fps, then hold.
    assert.ok(Math.abs(group.y + Math.min(at, 32) * 6) < 1e-3, `frame ${at}: y ${group.y}`);
    const top = firstInkRow(pixels, withoutText(movie, picture, fonts), canvas.width);
    assert.ok(top >= 0, `frame ${at} must draw the text`);
    tops.push(top);
  };
  const frames = await compare(load("text_stroke_test.riv"), {
    machine: 0, embeddedFonts: true, steps: steps(33).map((step) => ({ ...step, inspect })),
  });
  assert.equal(frames.length, 33);
  assert.equal(frame, 33, "every frame must be inspected");
  tops.forEach((top, at) => {
    assert.ok(Math.abs(top - (tops[0] - Math.min(at, 32) * 6)) <= 1, `frame ${at}: ink top ${top}, from ${tops[0]}`);
  });
  frames.forEach((metrics, at) => {
    assert.ok(metrics.mean < 0.8 && metrics.fraction < 0.016, `frame ${at} ${JSON.stringify(metrics)}`);
  });
}

export async function verifyCoverage(load) {
  // Four texts share one board: words, characters of one run by index, and
  // lines, each moved up by its coverage.
  const [frame] = await compare(load("modifier_to_run.riv"), {
    machine: 0, embeddedFonts: true,
    steps: [{ inspect({ movie, picture }) {
      assert.deepEqual(movie.board.warnings, []);
      const modifiers = (id) => textOf(picture, id).modifiers;
      // The space at each wrap belongs to the text although no line shows it.
      near(coverageOf(modifiers(39), [["Hey Luigi,", 1], ["Alex, Guido,", 1], ["JC, and", 1], ["Robert how", 1], "are you?"]), expand([
        [11, 0], [12, 0.82488], 0, [7, 0.36406], [20, 0],
      ]), "lines");
      near(coverageOf(modifiers(25), ["Hey Luigi, Alex, Guido, JC, and Robert how are you?"]), expand([
        [4, 0], [6, 0.18159], 0, [5, 0.6791], 0, [6, 1], 0, [3, 0.80581], 0, [3, 0.5], 0, [6, 0.19419], [13, 0],
      ]), "words");
      near(coverageOf(modifiers(9), ["Hey Luigi how are you? yes"]), expand([
        [4, 0], 0.5325, [3, 1], 0.4675, [17, 0],
      ]), "characters of a run");
      near(coverageOf(modifiers(1), ["one two three four"]), [1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 1, 1, 0, 1, 1, 1, 1], "words");
      // A group without flags draws nothing and is not reported.
      assert.deepEqual(textOf(picture, 9).modifiers.groups.map((group) => group.id), [21]);
      assert.deepEqual(modifiers(39).groups[0].ranges[0].run, [4, 38]);
    } }],
  });
  assert.ok(frame.mean < 0.8 && frame.fraction < 0.025, JSON.stringify(frame));

  // A cubic ease on both falloffs of a range.
  const [eased] = await compare(load("modifier_test.riv"), {
    machine: 0, embeddedFonts: true,
    steps: [{ inspect({ picture }) {
      const [group] = textOf(picture, 1).modifiers.groups;
      const [range] = group.ranges;
      assert.deepEqual([group.flags, group.x, group.y], [4, 0, -5]);
      assert.deepEqual(range.ease, [0.2894810140132904, 0.7422301769256592, 0.4986049234867096, 0.8707735538482666]);
      near(coverageOf(textOf(picture, 1).modifiers, ["Rive text supports modifiers."]), expand([
        [7, 0], 0.14171, 0.5759, 0.80765, 0.92363, 0.99402, [8, 1], 0.98792, 0.91487, 0.79124, 0.54257, 0.08642, [4, 0],
      ]), "eased");
    } }],
  });
  assert.ok(eased.mean < 0.5 && eased.fraction < 0.012, JSON.stringify(eased));

  // Why: the fallback flag emoji advances by different amounts on different
  // hosts. Check the transform at each fillText call so the neighboring runs
  // cannot enter or leave the measurement as the emoji's width changes.
  const [turned] = await compare(load("test_modifier_run.riv"), {
    machine: 0, embeddedFonts: true,
    steps: [{ inspect({ movie, picture, canvas, fonts }) {
      assert.deepEqual(movie.board.warnings, []);
      const modifiers = textOf(picture, 1).modifiers;
      const [group] = modifiers.groups;
      assert.ok(Math.abs(group.rotation - 0.4345597) < 1e-6 && group.flags === 8);
      near(coverageOf(modifiers, ["text for first run🇺🇳line separator🇺🇳text for second run"]), expand([
        [18, 0], [16, 1], [21, 0],
      ]), "lines of a run");
      const context = createCanvas(canvas.width, canvas.height).getContext("2d");
      const flat = [], rotated = [];
      const cos = Math.cos(group.rotation), sin = Math.sin(group.rotation);
      context.fillText = text => {
        const { a, b, c, d } = context.getTransform();
        if (Math.abs(b) < 1e-6) {
          near([a, b, c, d], [1, 0, 0, 1], text);
          flat.push(text);
        } else {
          near([a, b, c, d], [cos, sin, -sin, cos], text);
          rotated.push(text);
        }
      };
      drawFrame(context, movie.board, picture, fonts);
      assert.equal(rotated.join(""), "🇺🇳lineseparator");
      assert.equal(flat.join(""), "textforfirstrun🇺🇳textforsecondrun");
    } }],
  });
  assert.ok(turned.mean < 1.15 && turned.fraction < 0.014, JSON.stringify(turned));
}

export async function verifyBuckets(load) {
  // "afafafaf" twice. The modifier fades the first half to 0.5, so the glyphs
  // sit in two opacity buckets. The trim of WithTrim is built from every
  // glyph, so upstream draws that paint once, at the highest opacity.
  const [frame] = await compare(load("text_effect_opacity_buckets.riv"), {
    embeddedFonts: true,
    steps: [{ inspect({ movie, picture, pixels, canvas }) {
      const warnings = movie.board.warnings;
      assert.deepEqual(warnings, ["TrimPath"]);
      const darkness = (x0, x1, y0, y1) => {
        let peak = 0;
        for (let y = y0; y < y1; y++) {
          for (let x = x0; x < x1; x++) {
            const i = (y * canvas.width + x) * 4;
            peak = Math.max(peak, 255 - Math.min(pixels[i], pixels[i + 1], pixels[i + 2]));
          }
        }
        return peak;
      };
      const text = (id) => textOf(picture, id).modifiers.groups[0];
      assert.deepEqual([text(1).flags, text(9).flags, text(1).opacity], [96, 96, 0.5]);
      const near = (value, wanted, label) => assert.ok(Math.abs(value - wanted) <= 8, `${label}: ${value}`);
      near(darkness(0, 66, 100, 160), 127.5, "NoTrim first half");
      near(darkness(80, 150, 100, 160), 255, "NoTrim second half");
      near(darkness(0, 66, 0, 60), 255, "WithTrim draws once at the highest opacity");
      near(darkness(80, 150, 0, 60), 255, "WithTrim second half");
    } }],
  });
  assert.ok(frame.mean < 2.2 && frame.fraction < 0.032, JSON.stringify(frame));
}

export async function verifyAdornments(load) {
  const [frame] = await compare(load("text_adornment_modifiers.riv"), {
    embeddedFonts: true,
    steps: [{ inspect({ movie, picture }) {
      // The image paint of the last text has no Canvas2D path yet.
      assert.deepEqual(movie.board.warnings, ["PaintImage"]);
      const groups = (id) => textOf(picture, id).modifiers.groups.map((group) => [group.flags, group.x, group.y, group.rotation, group.opacity]);
      assert.deepEqual(groups(13), [[4, 0, 10, 0, 1]]);
      assert.deepEqual(groups(23), [[8, 0, 0, 0.5, 1]]);
      assert.deepEqual(groups(33), [[32, 0, 0, 0, 0.5]]);
      assert.deepEqual(groups(43), [[4, 0, 10, 0, 1]]);
      assert.deepEqual(groups(53), [[96, 0, 0, 0, 0.5]]);
      assert.equal(textOf(picture, 5).modifiers, undefined, "a text without modifiers reports none");
    } }],
  });
  assert.ok(frame.mean < 0.6 && frame.fraction < 0.007, JSON.stringify(frame));
}

// "Text follow path modifier" from follow_path_constraint_test.cpp.
// The bottom shape has two closed contours, the others are open waves.
export async function verifyFollowPath(load) {
  const bytes = load("text_follow_path_shape_length.riv");
  function inspect(frame) {
    const { movie, picture } = frame;
    assert.deepEqual(movie.board.warnings, []);
    assert.deepEqual(movie.picture(), picture);
    const path = id => textOf(picture, id).modifiers.groups[0].follow[0];
    for (const [id, x, y] of [[32, 28.5, 27], [57, 28.5, 27], [97, 9, 42], [121, 28.5, 27]]) {
      const wave = path(id);
      assert.equal(wave.wrap, false);
      assert.ok(wave.orient && !wave.radial);
      near([wave.from, wave.to], id === 121 ? [0.2, 0.8] : [0, 1], "wave range");
      near([wave.length], [221.84285], "fine path measurement", 0.001);
      near(wave.spans[0].samples[0], [x, y, -1.4269], "local origin and tangent", 0.001);
    }
    const boxes = path(41);
    assert.equal(boxes.wrap, true);
    near([boxes.length], [524.5344], "combined length", 0.001);
    // The move between the two rectangles contributes no distance.
    const right = boxes.spans[4].samples[0][0];
    assert.ok(right - boxes.spans[0].samples[0][0] > 100);
    for (const region of [
      [190, 22, 370, 93], [190, 98, 420, 179], [194, 199, 400, 292], [192, 300, 414, 400],
    ]) assertTextPlacement(frame, region);
  }
  await compare(bytes, {
    machine: 0, bind: true, embeddedFonts: true,
    steps: [{ dt: 0.1, inspect }, ...Array.from({ length: 10 }, () => ({ dt: 0.016, inspect }))],
  });
}

// Why: the fixture's modifier initially matches the font default, so a
// renderer that drops the group would still draw the original word correctly.
export async function verifyVariationWidth(load) {
  const original = load("text_variation_modifier_hug.riv");
  const field = Buffer.from([0xc1, 0x02, 0, 0, 0xc8, 0x42]); // axisValue (321), 100.0f
  const offset = original.indexOf(field);
  assert.ok(offset >= 0 && offset === original.lastIndexOf(field));
  for (const [width, ink] of [[100, 130], [200, 183]]) {
    const bytes = Buffer.from(original);
    bytes.writeFloatLE(width, offset + 2);
    await compare(bytes, { embeddedFonts: true, steps: [{ inspect(frame) {
      const { movie, picture, canvas, pixels, referencePixels } = frame;
      const text = textOf(picture, 4);
      assert.deepEqual(movie.board.warnings, []);
      assert.deepEqual(text.modifiers.groups[0].variations, [{ tag: "wdth", value: width }]);
      assert.deepEqual(text.styles[0].axes, [{ tag: "wdth", value: 100 }]);
      near([text.width], [131], "unmodified hug width", 0.5);
      for (const data of [pixels, referencePixels]) {
        let right = 0;
        for (let i = 3; i < data.length; i += 4) {
          if (data[i] > 32) right = Math.max(right, ((i - 3) / 4) % canvas.width + 1);
        }
        near([right], [ink], "modified right edge", 2);
      }
      assert.deepEqual(movie.picture(), picture);
    } }] });
  }
}

// Why: a change of size can change which words a line range selects. The
// fitted sizes in text_fit_modifier_test.cpp depend on the probe order.
export async function verifyVariationFit(load) {
  const bytes = load("text_fit_modifier_coverage.riv");
  for (const [board, size] of [[0, 79], [2, 74], [3, 99], [4, 84]]) {
    await compare(bytes, { board, embeddedFonts: true, steps: [{ inspect({ movie, fonts, picture }) {
      const ctx = createCanvas(movie.board.width, movie.board.height).getContext("2d");
      const sizes = new Set();
      ctx.fillText = () => sizes.add(parseFloat(ctx.font.match(/[\d.]+px/)[0]));
      if (board === 0) {
        assert.ok(movie.setTextRunById(4, "WWWW"));
        picture = movie.picture(0);
        const text = textOf(picture, 1);
        text.overflow = 5;
        text.wrap = 1;
      }
      drawFrame(ctx, movie.board, picture, fonts);
      near([...sizes], [size], movie.board.name, 0.01);
      assert.deepEqual(textOf(picture, 1).styles[0].axes, [{ tag: "wdth", value: 100 }]);
      assert.deepEqual(movie.board.warnings, []);
    } }] });
  }
}
