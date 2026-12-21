import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas, GlobalFonts } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { prepareFonts } from "../packages/host/text.mjs";
import { prepareTextModifiers, variationAt } from "../packages/host/text-modifier.mjs";
import { load } from "./upstream/snapshot.mjs";

// The Canvas side of variation modifiers, apart from what the player emits:
// each payload below carries the `variations` its group will pass in file
// order, and the axes its style starts from.
const FONT = "RiveVariationTest";
const hug = new Movie(load("text_variation_modifier_hug.riv"));
hug.select(0);
const shape = hug.picture().draws.find((draw) => draw.text);
delete shape.text.modifiers;
const fontKey = GlobalFonts.register(Buffer.from(hug.fontBytes(0)), FONT);
test.after(() => GlobalFonts.removeBatch([fontKey]));

const WDTH = (value) => `"wdth" ${value}`;
const BASE = WDTH(100);
const range = (fields) => ({
  units: 0, measure: 0, mode: 0, clamp: false, offset: 0, run: [], ease: [],
  modify_from: 0, modify_to: 1, falloff_from: 0, falloff_to: 1, strength: 1, ...fields,
});

// One text of `segments` in the fixture's style, with one variation group.
function text(segments, { size = 40, axes = [{ tag: "wdth", value: 100 }], variations = [{ tag: "wdth", value: 151 }], ranges = [range({})], box = {} } = {}) {
  const td = structuredClone(shape.text);
  td.paragraphs[0].lines[0].segments = (Array.isArray(segments) ? segments : [segments]).map((text) => ({ text, style: 0 }));
  Object.assign(td, { width: 500, height: 300 }, box);
  td.styles[0].font_size = size;
  td.styles[0].axes = axes;
  td.modifiers = {
    line_breaks: [0],
    groups: [{
      id: 0, flags: 0, x: 0, y: 0, rotation: 0, scale_x: 1, scale_y: 1, origin_x: 0, origin_y: 0,
      opacity: 1, ranges, variations,
    }],
  };
  return td;
}

// Draw one text. Returns every run of glyphs with its place, font size and the
// axes in effect, the ink, and what the context was asked in order. `browser`
// hides the canvas property Chrome 159 lacks. A face reports to `events` too,
// so the order tells whether its axes came before the font that resolves them.
function draw(td, { fonts = new Map([[0, FONT]]), browser = false, events = [], board = { width: 500, height: 300 } } = {}) {
  const target = createCanvas(board.width, board.height).getContext("2d");
  const runs = [];
  const ctx = new Proxy(target, {
    get(target, key) {
      if (key !== "fillText") {
        const value = target[key];
        return typeof value === "function" ? value.bind(target) : value;
      }
      return (run, x, y) => {
        events.push(["fill", run]);
        runs.push({ run, x, y, size: parseFloat(target.font.match(/[\d.]+px/)[0]), axes: target.fontVariationSettings });
        target.fillText(run, x, y);
      };
    },
    has: (target, key) => !(browser && key === "fontVariationSettings") && Reflect.has(target, key),
    set(target, key, value) {
      if (key === "font") events.push(["font"]);
      if (key !== "fontVariationSettings" || !browser) target[key] = value;
      return true;
    },
  });
  drawFrame(ctx, board, { draws: [{ ...structuredClone(shape), text: td }] }, fonts);
  return { runs, events, data: target.getImageData(0, 0, board.width, board.height).data, ctx: target };
}

// The width of a run in the test font, as the host measures it.
function width(run, size, axes = "normal") {
  const ctx = createCanvas(4, 4).getContext("2d");
  ctx.font = `400 ${size}px "${FONT}"`;
  ctx.fontOpticalSizing = "none";
  ctx.fontVariationSettings = axes;
  return ctx.measureText(run).width;
}

// The right edge of the ink of a frame.
function inkRight(data) {
  let right = 0;
  for (let i = 3; i < data.length; i += 4) if (data[i] > 32) right = Math.max(right, ((i - 3) / 4) % 500 + 1);
  return right;
}

const STYLE = { axes: [{ tag: "wdth", value: 100 }], font_weight: 400 };
const linesOf = (content) => [{ explicit: 0, chunks: [{ text: content, style: 0 }] }];
const modifiersOf = (...groups) => ({ line_breaks: [0], groups: groups.map((group) => ({ flags: 0, ranges: [range({ strength: group.strength ?? 1 })], ...group })) });
const axesAt = (variations, indexes, { strength = 1, ...style } = {}) => {
  const plan = prepareTextModifiers(
    { styles: [{ ...STYLE, ...style }], modifiers: modifiersOf({ variations, strength }) },
    linesOf("abcd"), [true]);
  return indexes.map((index) => variationAt(plan, 0, index, 1));
};

test("a variation modifier interpolates each axis from the style by coverage", () => {
  // Upstream TextVariationModifier::modify: from * (1 - strength) + target * strength.
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0, 3]), [WDTH(151), WDTH(151)]);
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0], { strength: 0.5 }), [WDTH(125.5)]);
  // The start is the style's own coordinate.
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0], { strength: 0.5, axes: [{ tag: "wdth", value: 120 }] }), [WDTH(135.5)]);
  // Weight that names no coordinate starts where the font string puts it, and
  // the other axes of the style stay.
  assert.deepEqual(axesAt([{ tag: "wght", value: 400 }], [0], { strength: 0.5, font_weight: 700 }), [`${BASE}, "wght" 550`]);
  // The base CSS leaves weight, slant and italic to the font string, yet a
  // coordinate the style or the player names for one is still where it starts.
  // Upstream reads it from the style's font, whatever the font weight says.
  assert.deepEqual(axesAt([{ tag: "slnt", value: -10 }], [0], { strength: 0.5, axes: [{ tag: "slnt", value: -4 }] }), ['"slnt" -7']);
  assert.deepEqual(axesAt([{ tag: "slnt", value: -10 }], [0], { axes: [{ tag: "slnt", value: -4 }] }), ['"slnt" -10']);
  assert.deepEqual(axesAt([{ tag: "ital", value: 1 }], [0], { strength: 0.5, axes: [{ tag: "ital", value: 0 }] }), ['"ital" 0.5']);
  assert.deepEqual(axesAt([{ tag: "wght", value: 700 }], [0], { strength: 0.5, font_weight: 400, axes: [{ tag: "wght", value: 300 }] }), ['"wght" 500']);
  assert.deepEqual(axesAt([{ tag: "wght", value: 900 }], [0], { strength: 0.5, font_weight: 700, axes: [{ tag: "wght", value: 400 }] }), ['"wght" 650']);
  // Axes of one group apply in file order, a repeated tag included.
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }, { tag: "wdth", value: 200 }], [0], { strength: 0.5 }), [WDTH(162.75)]);
  // No start of the axis in the style: only full coverage can move it, as a
  // font's default is not the host's to assume.
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0, 1], { strength: 0.5, axes: [] }), [null, null]);
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0], { axes: [] }), [WDTH(151)]);
  // Every group styles from the style's font: the last to reach a character
  // replaces what an earlier one moved, and keeps the axes of the style.
  const plan = prepareTextModifiers(
    { styles: [STYLE], modifiers: modifiersOf(
      { variations: [{ tag: "wdth", value: 151 }] },
      { variations: [{ tag: "wght", value: 300 }] },
    ) }, linesOf("abcd"), [true]);
  assert.equal(variationAt(plan, 0, 0, 1), `${BASE}, "wght" 300`);
  // A strength that overflows changes nothing a host can take.
  assert.deepEqual(axesAt([{ tag: "wdth", value: 151 }], [0, 1], { strength: 1e308 }), [null, null]);
  // An axis a host cannot set, or no host that can set one, leaves the group inert.
  const inert = (variations, hosts) => prepareTextModifiers(
    { styles: [STYLE], modifiers: modifiersOf({ variations }) }, linesOf("abcd"), hosts);
  assert.equal(inert([{ tag: 'a"b', value: 1 }, { tag: "wdth", value: NaN }], [true]), null);
  assert.equal(inert([{ tag: "wdth", value: 151 }]), null);
  // Every axis of a group is asked at every character, as every range is: a
  // group of many axes over a long text is beyond the budget of that work.
  const many = (axes, length) => prepareTextModifiers(
    { styles: [STYLE], modifiers: modifiersOf({ variations: Array.from({ length: axes }, () => ({ tag: "wdth", value: 151 })) }) },
    linesOf("a".repeat(length)), [true]);
  assert.equal(many(2047, 2048)?.total, 2048);
  assert.equal(many(2048, 2048), null);
});

test("runs that change axes inside a word follow each other and keep the width the layout measured", () => {
  // text_fit_modifier_test.cpp: the last two W of "WWWW" take wdth 151 and the
  // others stay. The second run starts where the first one ends.
  const half = [range({ modify_from: 0.5, falloff_from: 0.5 })];
  const td = text("WWWW", { size: 79, ranges: half });
  const before = structuredClone(td);
  const { runs, data, ctx } = draw(td);
  assert.deepEqual(runs.map(({ run, size, axes }) => [run, size, axes]), [["WW", 79, BASE], ["WW", 79, WDTH(151)]]);
  const first = width("WW", 79), second = width("WW", 79, WDTH(151));
  assert.ok(Math.abs(runs[1].x - runs[0].x - first) < 1e-6, `second run at ${runs[1].x - runs[0].x}, after ${first}`);
  assert.ok(Math.abs(inkRight(data) - runs[0].x - first - second) <= 1.5, `ink ends at ${inkRight(data)}, the runs at ${first + second}`);
  // The original style ends exactly as far short as its run is narrower.
  const plain = draw(text("WWWW", { size: 79, ranges: [range({ strength: 0 })] }));
  assert.ok(Math.abs(inkRight(data) - inkRight(plain.data) - (first + second - width("WWWW", 79))) <= 1.5, `ink of the varied text ends ${inkRight(data) - inkRight(plain.data)} further, its runs ${(first + second - width("WWWW", 79)).toFixed(3)}`);
  assert.deepEqual(td, before, "the payload is input alone");
  assert.deepEqual([ctx.font, ctx.fontVariationSettings], ["10px sans-serif", "normal"], "the context is as it was");

  // A range from the third character of "Weighted" widens the rest of the word.
  const rest = draw(text("Weighted", { ranges: [range({ modify_from: 0.25 })] })).runs;
  assert.deepEqual(rest.map(({ run, axes }) => [run, axes]), [["We", BASE], ["ighted", WDTH(151)]]);
  assert.ok(Math.abs(rest[1].x - rest[0].x - width("We", 40)) < 1e-6);
});

test("a wider variant wraps, fits to a smaller size and is cut by what it measures", () => {
  // One line without the axes, two with them, in a box between the two widths.
  const box = { sizing: 1, width: (width("WW WW", 40) + width("WW WW", 40, WDTH(151))) / 2, height: 300 };
  const plain = draw(text("WW WW", { box, ranges: [range({ strength: 0 })] })).runs;
  assert.equal(plain[0].y, plain[1].y);
  const wrapped = draw(text("WW WW", { box })).runs;
  assert.deepEqual(wrapped.map(({ run, axes }) => [run, axes]), [["WW", WDTH(151)], ["WW", WDTH(151)]]);
  assert.notEqual(wrapped[0].y, wrapped[1].y);

  // fitFontSize probes each size with the axes of its characters, in the same
  // order as before: the largest whose line fits the box.
  const fit = (ranges) => draw(text("WWWW", { size: 200, ranges, box: { sizing: 2, overflow: 5, wrap: 1, width: 300, height: 600 } })).runs;
  const largest = (line) => { let size = 200; while (size > 1 && line(size) > 300) size--; return size; };
  const sized = (runs) => [...new Set(runs.map(({ size }) => size))];
  const original = sized(fit([range({ strength: 0 })]));
  assert.deepEqual(original, [largest((size) => width("WWWW", size))]);
  const varied = sized(fit([range({ modify_from: 0.5, falloff_from: 0.5 })]));
  assert.deepEqual(varied, [largest((size) => width("WW", size) + width("WW", size, WDTH(151)))]);
  assert.ok(varied[0] < original[0]);

  // An ellipsis measures the characters it keeps with their own axes: by the
  // widths of the original style one W more would stay. The ellipsis itself is
  // a run of the style, as upstream styles it.
  const td = text("WWWWWW", { ranges: [range({ modify_to: 2, falloff_to: 2 })], box: { sizing: 2, overflow: 3, wrap: 1, width: width("WWW", 40) + width("...", 40) + 1, height: 100 } });
  const cut = draw(td).runs;
  assert.deepEqual(cut.map(({ run, axes }) => [run, axes]), [["WW", WDTH(151)], ["...", BASE]]);
  assert.ok(cut.at(-1).x + width("...", 40) <= td.width && cut.every(({ x }) => Number.isFinite(x)));
});

test("characters keep their numbers across runs, combined sequences, dropped spaces and broken words", () => {
  const last = (from) => [range({ run: [from, 8] })];
  // "A", then "e" with its mark: the mark is no character of its own.
  const mark = String.fromCodePoint(0x301);
  const marked = `Ae${mark}`;
  assert.equal(Array.from(marked).length, 3);
  // "Ae" with its mark, "b", two spaces, then "WW" of another run: scalars 6
  // and 7, after a line break that drops the spaces.
  const whole = width(`${marked}b`, 40) + width("  ", 40) + width("WW", 40, WDTH(151));
  const wrapped = draw(text([marked, "b  WW"], { ranges: last(6), box: { sizing: 1, width: whole - 2, height: 300 } })).runs;
  assert.deepEqual(wrapped.map(({ run, axes }) => [run, axes]), [[`${marked}b`, BASE], ["WW", WDTH(151)]]);
  assert.notEqual(wrapped[0].y, wrapped[1].y);
  assert.ok(Math.abs(wrapped[1].x - wrapped[0].x) < 1e-9, "the second line starts at the left");
  // The range from "b" leaves the marked letter alone.
  const split = draw(text([marked, "bWW"], { ranges: last(3) })).runs;
  assert.deepEqual(split.map(({ run, axes }) => [run, axes]), [[marked, BASE], ["bWW", WDTH(151)]]);

  // breakAll splits a word over two lines; the characters after the break
  // keep theirs. The box holds "abc" and the widened "def", but not "abcd".
  const column = Math.max(width("abc", 40), width("def", 40, WDTH(151))) + 0.5;
  assert.ok(width("abcd", 40) > column);
  const broken = draw(text("abcdef", { ranges: last(3), box: { sizing: 1, word_break: 2, width: column, height: 300 } })).runs;
  assert.deepEqual(broken.map(({ run, axes }) => [run, axes]), [["abc", BASE], ["def", WDTH(151)]]);
  assert.notEqual(broken[0].y, broken[1].y);
  assert.ok(Math.abs(broken[1].x - broken[0].x) < 1e-9);

  // A combining mark right before the break is a character of its own: "def"
  // begins at scalar 4 of "abc", the mark, "def". breakAll measures per character.
  const dotted = `abc${mark}def`;
  assert.equal(Array.from(dotted).length, 7);
  const summed = (run, axes) => Array.from(run).reduce((sum, ch) => sum + width(ch, 40, axes), 0);
  const room = Math.max(summed(`abc${mark}`, BASE), summed("def", WDTH(151))) + 0.5;
  assert.ok(summed(`abc${mark}d`, BASE) > room);
  const afterMark = draw(text(dotted, { ranges: last(4), box: { sizing: 1, word_break: 2, width: room, height: 300 } })).runs;
  assert.deepEqual(afterMark.map(({ run, axes }) => [run, axes]), [[`abc${mark}`, BASE], ["def", WDTH(151)]]);
});

test("past the budget of varied runs a text keeps the layout of its original style", () => {
  // A falloff over more characters than the budget of 4096 makes every one a run of its own.
  const { runs } = draw(text("W".repeat(4100), { ranges: [range({ falloff_from: 1 })] }));
  assert.deepEqual(runs.map(({ run, axes }) => [run.length, axes]), [[4100, BASE]]);
  assert.ok(runs.every(({ x, y }) => Number.isFinite(x) && Number.isFinite(y)));
});

test("a canvas without the settings property varies this movie's own face and leaves it as loaded", async () => {
  const previous = { FontFace: globalThis.FontFace, document: globalThis.document };
  const events = [];
  const face = {
    settings: "normal",
    load: () => Promise.resolve(face),
    set variationSettings(value) {
      this.settings = value;
      events.push(["face", value]);
    },
    get variationSettings() {
      return this.settings;
    },
  };
  globalThis.FontFace = function () { return face; };
  globalThis.document = { fonts: { add() {}, delete() {} } };
  try {
    const movie = { info: { fonts: [{ index: 0, name: "AdventPro", embedded: true }] }, fontBytes: () => hug.fontBytes(0) };
    const fonts = prepareFonts(movie);
    await fonts.ready;
    const varied = text("Weighted", { ranges: [range({ modify_from: 0.25 })] });
    const { runs } = draw(varied, { fonts: fonts.families, browser: true, events });
    assert.deepEqual(runs.map(({ run, axes }) => [run, axes]), [["We", "normal"], ["ighted", "normal"]], "the canvas itself varied nothing");
    // A face whose axes the host will not let change is no face to vary with.
    const sealed = {};
    Object.defineProperty(sealed, "variationSettings", { get: () => "normal" });
    sealed.load = () => Promise.resolve(sealed);
    globalThis.FontFace = function () { return sealed; };
    const sealedFonts = prepareFonts({ ...movie });
    await sealedFonts.ready;
    const unvaried = [];
    const still = draw(varied, { fonts: sealedFonts.families, browser: true, events: unvaried }).runs;
    assert.deepEqual(still.map(({ run }) => run), ["Weighted"]);
    assert.equal(unvaried.some(([kind]) => kind === "face"), false);
  } finally {
    globalThis.FontFace = previous.FontFace;
    globalThis.document = previous.document;
  }
  // The axes in effect for a run are those the face last took.
  const axes = [];
  for (const [kind, value] of events) {
    if (kind === "face") axes.push(value);
    if (kind === "fill") assert.equal(axes.pop() ?? null, value === "We" ? BASE : WDTH(151), value);
  }
  // The style's own axes reach the face before anything else, each change
  // comes right before the font that resolves it and only when the axes
  // change, and the face ends as it was loaded.
  const changes = events.flatMap((event, at) => event[0] === "face" ? [at] : []);
  assert.equal(changes[0], 0);
  for (const [i, at] of changes.entries()) {
    if (i > 0) assert.notEqual(events[at][1], events[changes[i - 1]][1], "only when its axes change");
    if (i === changes.length - 1) break;
    assert.deepEqual(events[at + 1], ["font"], "a face changes right before its font is set");
  }
  assert.deepEqual(events.at(-1), ["face", "normal"]);

  // Neither the property nor a face of its own: the basic layout, nothing told to a face.
  const told = events.length;
  const basic = draw(text("Weighted"), { fonts: new Map([[0, "sans-serif"]]), browser: true, events }).runs;
  assert.deepEqual(basic.map(({ run }) => run), ["Weighted"]);
  assert.equal(events.slice(told).some(([kind]) => kind === "face"), false);
});
