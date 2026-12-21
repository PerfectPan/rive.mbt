import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { coverage as coverageAt, glyphState, modifierParts, prepareTextModifiers } from "../packages/host/text-modifier.mjs";
import { Board } from "../tools/artboards/format.mjs";

function pixels(movie, picture) {
  const w = Math.round(movie.board.width);
  const h = Math.round(movie.board.height);
  const ctx = createCanvas(w, h).getContext("2d");
  drawFrame(ctx, movie.board, picture);
  return { data: ctx.getImageData(0, 0, w, h).data, w, h };
}

function unmodified(picture) {
  const copy = structuredClone(picture);
  for (const draw of copy.draws) if (draw.text) delete draw.text.modifiers;
  return copy;
}

// The pixels that pass `matches`, and where they are. `region` is `[x0, y0, x1, y1]`.
function ink(img, matches = (_r, _g, _b, a) => a > 100, region = [0, 0, img.w, img.h]) {
  const [x0, y0, x1, y1] = region;
  const out = { count: 0, left: Infinity, top: Infinity, right: -Infinity, bottom: -Infinity, sumX: 0, sumY: 0, peak: 0 };
  for (let y = Math.max(0, y0); y < Math.min(img.h, y1); y++) {
    for (let x = Math.max(0, x0); x < Math.min(img.w, x1); x++) {
      const i = (y * img.w + x) * 4;
      const [r, g, b, a] = img.data.subarray(i, i + 4);
      out.peak = Math.max(out.peak, a);
      if (!matches(r, g, b, a)) continue;
      out.count++;
      out.sumX += x;
      out.sumY += y;
      out.left = Math.min(out.left, x);
      out.right = Math.max(out.right, x);
      out.top = Math.min(out.top, y);
      out.bottom = Math.max(out.bottom, y);
    }
  }
  out.cx = out.count ? out.sumX / out.count : NaN;
  out.cy = out.count ? out.sumY / out.count : NaN;
  return out;
}

// The greatest alpha among the pixels that pass `matches`.
function peakOf(img, matches, region) {
  let peak = 0;
  ink(img, (r, g, b, a) => {
    if (matches(r, g, b, a)) peak = Math.max(peak, a);
    return false;
  }, region);
  return peak;
}

const black = (r, g, b, a) => a > 100 && r < 60 && g < 60 && b < 60;
const green = (r, g, b, a) => a > 100 && g > 150 && r < 90 && b < 90;
const red = (r, g, b, a) => a > 100 && r > 150 && g < 90 && b < 90;

// The middle of the widest gap between the two words of a line.
function splitX(img) {
  const filled = [];
  for (let x = 0; x < img.w; x++) filled[x] = ink(img, black, [x, 0, x + 1, img.h]).count > 0;
  let best = null;
  for (let x = filled.indexOf(true), run = 0; x <= filled.lastIndexOf(true); x++) {
    run = filled[x] ? 0 : run + 1;
    if (run && (!best || run > best.run)) best = { run, end: x };
  }
  assert.ok(best, "the two words of the text must not touch");
  return best.end - best.run / 2;
}

const leftOf = (img, x) => [0, 0, Math.ceil(x), img.h];
const rightOf = (img, x) => [Math.ceil(x), 0, img.w, img.h];

// A one-style text whose modifier group has one range.
function board(name, { content = "ab cd", text = {}, style = {}, group = {}, range = {}, adorn = false, glyphs = true, width = 360, height = 160, size = 80 } = {}) {
  // `adorn` is "background", "line" or "both".
  const b = new Board(name, width, height);
  const t = b.add(134, { 5: 0, 13: 20, 14: 20, ...text });
  const s = b.add(137, { 5: t, 274: size, ...style });
  b.ids = { text: t, style: s };
  if (glyphs) {
    const color = b.paint(s, "000000");
    // A record sits one past its component: the backboard comes first.
    b.ids.fill = b.records[color + 1][1][5];
  }
  if (adorn === "background" || adorn === "both") {
    b.paint(b.add(1069, { 5: s, 1071: 0 }), "00ff00");
  }
  if (adorn === "line" || adorn === "both") {
    b.paint(b.add(207, { 5: s, 1149: 0, 1150: 4 }), "ff0000");
  }
  if (group) {
    const g = b.add(159, { 5: t, ...group });
    b.ids.group = g;
    if (range) b.add(158, { 5: g, ...range });
  }
  b.add(135, { 5: t, 272: s, 268: content });
  return b;
}

function open(bytes) {
  const m = new Movie(bytes);
  m.select(0);
  return m;
}

// The pixels of a board at its current frame.
function shot(bytes) {
  const movie = open(bytes);
  const picture = movie.picture();
  return { movie, picture, ...pixels(movie, picture) };
}

// Lines of known text, apart from the host's font. An entry is the text of a
// line, or `[text, whitespace the layout dropped after it]`.
function layoutOf(texts) {
  return texts.map((entry, explicit) => {
    const [text, droppedAfter = 0] = Array.isArray(entry) ? entry : [entry];
    return {
      explicit,
      droppedAfter,
      chunks: [{ text, style: 0, isSpace: false, width: 0 }],
    };
  });
}

// Resolve a payload over lines of known text, apart from the host's font.
function planOf(modifiers, texts) {
  return prepareTextModifiers({ modifiers }, layoutOf(texts));
}

const rounded = (values) => values.map((v) => +v.toFixed(6));

function coverage(modifiers, texts) {
  const plan = planOf(modifiers, texts);
  return rounded(Array.from({ length: plan.total }, (_, i) => coverageAt(plan, 0, i)));
}

test("text and character opacity share one final alpha rounding", () => {
  const img = shot(board("Opacity", {
    content: "MMMM",
    text: { 18: 0.1 },
    group: { 335: 32, 324: 0.75 },
    range: { 327: 0, 336: 1 },
  }).bytes());
  assert.equal(ink(img).peak, 19);
  img.movie.dispose();
});

test("an opacity range fades only the characters it selects, and inverts to the rest", () => {
  const plain = open(board("Plain", { group: null }).bytes());
  const base = pixels(plain, plain.picture());
  const x = splitX(base);
  assert.equal(ink(base, black, leftOf(base, x)).peak, 255);

  const fade = (flags, range) => shot(board("Fade", { group: { 335: flags, 324: 0.4 }, range }).bytes());
  const selected = fade(32, { 327: 0, 336: 0.4 });
  assert.ok(Math.abs(ink(selected, black, leftOf(selected, x)).peak - 102) <= 8, "the selected characters are at 40%");
  assert.equal(ink(selected, black, rightOf(selected, x)).count, 0, "the rest is hidden");

  const inverted = fade(96, { 327: 0, 336: 0.4 });
  assert.ok(Math.abs(ink(inverted, black, leftOf(inverted, x)).peak - 102) <= 8);
  assert.equal(ink(inverted, black, rightOf(inverted, x)).peak, 255, "the rest stays opaque");

  // A falloff scales the opacity of each character.
  const falloff = open(board("Falloff", {
    group: { 335: 32, 324: 0.4 },
    range: { 327: 0, 336: 0.5, 317: 0.25, 318: 0.5 },
  }).bytes());
  const img = pixels(falloff, falloff.picture());
  const columns = [];
  for (let c = 0; c < img.w; c++) columns[c] = ink(img, (_r, _g, _b, a) => a > 20, [c, 0, c + 1, img.h]).count > 0;
  const first = columns.indexOf(true);
  const second = columns.indexOf(true, columns.indexOf(false, first));
  const letter = (from) => {
    let to = from;
    while (columns[to + 1]) to++;
    return [from, 0, to + 1, img.h];
  };
  assert.ok(second > first && second < x, "two separate letters precede the gap");
  assert.equal(columns.lastIndexOf(true) < x, true, "nothing after the gap is visible");
  assert.ok(Math.abs(ink(img, (_r, _g, _b, a) => a > 20, letter(first)).peak - 41) <= 7, "40% coverage is 16%");
  assert.ok(Math.abs(ink(img, (_r, _g, _b, a) => a > 20, letter(second)).peak - 102) <= 7, "full coverage is 40%");
});

test("a translation lifts its characters alone, follows keyframes, seeks and leaves other players alone", () => {
  const plain = open(board("Plain", { group: null }).bytes());
  const base = pixels(plain, plain.picture());
  const x = splitX(base);

  // A positive y moves down, as everywhere in a board.
  const img = shot(board("Lift", {
    group: { 335: 4, 323: 30 },
    range: { 327: 0.6, 336: 1 },
  }).bytes());
  assert.deepEqual(ink(img, black, leftOf(img, x)), ink(base, black, leftOf(base, x)));
  const before = ink(base, black, rightOf(base, x));
  const after = ink(img, black, rightOf(img, x));
  assert.ok(Math.abs(after.top - (before.top + 30)) <= 1, `moved ${after.top - before.top}`);
  assert.ok(Math.abs(after.left - before.left) <= 1 && after.count === before.count);

  // Keyframes on the group's y move the same characters by the animated distance.
  const b = board("Animated", { text: { 14: 60 }, group: { 335: 4 }, range: { 327: 0.6, 336: 1 } });
  b.clip("Lift", 60, [[b.ids.group, 323, [[0, 0], [60, -60]]]], 0);
  const bytes = b.bytes();
  const movie = new Movie(bytes);
  const peer = new Movie(bytes);
  movie.select(0, 0, -1);
  peer.select(0, 0, -1);
  const group = (pic) => pic.draws.find((d) => d.text).text.modifiers.groups[0];
  assert.equal(group(movie.picture(0, true)).y, 0);
  const start = ink(pixels(movie, movie.picture(0, true)), black, rightOf(base, x)).top;
  const middlePicture = movie.picture(0.5);
  const middle = pixels(movie, middlePicture);
  assert.equal(group(middlePicture).y, -30);
  assert.ok(Math.abs(ink(middle, black, rightOf(middle, x)).top - (start - 30)) <= 1);
  assert.deepEqual(movie.picture().draws.find((d) => d.text), middlePicture.draws.find((d) => d.text));
  assert.equal(group(peer.picture()).y, 0);
  assert.equal(group(movie.picture(0, true)).y, 0);
});

test("rotation, scale and origin act about the center of each character's advance", () => {
  const glyph = (group) => shot(board("Glyph", { content: "H", group, range: { 327: 0, 336: 1 }, text: { 14: 100 }, width: 300, height: 400 }).bytes());
  const base = ink(glyph(null));
  const width = base.right - base.left;
  const height = base.bottom - base.top;
  const moved = (a, b) => [a.cx - b.cx, a.cy - b.cy];

  // The pivot sits on the baseline, so a quarter turn carries the ink half the
  // cap height right and as far down.
  const turned = ink(glyph({ 335: 8, 332: Math.PI / 2 }));
  assert.ok(Math.abs((turned.right - turned.left) - height) <= 3, "a quarter turn swaps the extents");
  assert.ok(Math.abs((turned.bottom - turned.top) - width) <= 3);
  const [dx, dy] = moved(turned, base);
  assert.ok(Math.abs(dx - height / 2) <= 3 && Math.abs(dy - height / 2) <= 3, `turned by ${[dx, dy]}`);

  const scaled = ink(glyph({ 335: 16, 330: 2, 331: 2 }));
  assert.ok(Math.abs((scaled.right - scaled.left) - 2 * width) <= 5);
  assert.ok(Math.abs((scaled.bottom - scaled.top) - 2 * height) <= 5);
  // Scaling about the baseline leaves the ink's bottom where it was.
  assert.ok(Math.abs(scaled.bottom - base.bottom) <= 3 && Math.abs(scaled.cx - base.cx) <= 3);

  // An origin 40 to the right of the pivot moves a quarter turn's ink 40 left
  // and 40 down from where it lands without one.
  const [px, py] = moved(ink(glyph({ 335: 9, 332: Math.PI / 2, 328: 40 })), turned);
  assert.ok(Math.abs(px + 40) <= 3 && Math.abs(py - 40) <= 3, `origin moved it by ${[px, py]}`);
});

test("coverage follows line separators, combined sequences and range modes", () => {
  // Upstream counts every separator. Three fifths of the six characters of
  // "ab\r\ncd" reach the second separator; of five, only the first.
  const lines = (separator) => open(board("Lines", { content: `ab${separator}cd`, group: { 335: 4 }, range: { 327: 0, 336: 0.6 } }).bytes()).picture().draws[0].text.modifiers;
  const crlf = lines("\r\n");
  assert.deepEqual(crlf.line_breaks, [0, 2]);
  assert.deepEqual(coverage(crlf, ["ab", "cd"]), [1, 1, 1, 1, 0, 0]);
  const lf = lines("\n");
  assert.deepEqual(lf.line_breaks, [0, 1]);
  assert.deepEqual(coverage(lf, ["ab", "cd"]), [1, 1, 1, 0, 0]);
  const soft = lines("\u{2028}");
  assert.deepEqual(soft.line_breaks, [0, 1]);
  assert.deepEqual(coverage(soft, ["ab", "cd"]), [1, 1, 1, 0, 0]);
  // A run restricted to the second paragraph starts after both separators.
  const paragraphs = new Board("Paragraphs", 360, 160);
  const t = paragraphs.add(134, { 5: 0, 13: 20, 14: 20 });
  const s = paragraphs.add(137, { 5: t, 274: 80 });
  paragraphs.paint(s, "000000");
  const g = paragraphs.add(159, { 5: t, 335: 4 });
  paragraphs.add(135, { 5: t, 272: s, 268: "ab" });
  paragraphs.add(135, { 5: t, 272: s, 268: "\r\n" });
  const second = paragraphs.add(135, { 5: t, 272: s, 268: "ef gh" });
  paragraphs.add(158, { 5: g, 327: 0, 336: 1, 378: second });
  assert.deepEqual(open(paragraphs.bytes()).picture().draws[0].text.modifiers.groups[0].ranges[0].run, [4, 9]);

  // A flag and a base with its mark are one character each. The invert flag
  // leaves every character outside the units at full opacity.
  const units = (to) => planOf({
    groups: [{ flags: 96, opacity: 0.5, ranges: [{ units: 0, measure: 1, mode: 0, modify_from: 0, modify_to: to, falloff_from: 0, falloff_to: to }] }],
    line_breaks: [0],
  }, ["🇺🇳e\u{301}f"]);
  assert.equal(units(1).total, 5);
  const opacityAt = (plan) => [0, 1, 2, 3, 4].map((i) => glyphState(plan, i, 1)?.opacity ?? 1);
  assert.deepEqual(opacityAt(units(1)), [0.5, 0.5, 1, 1, 1], "the first unit is the whole flag");
  assert.deepEqual(opacityAt(units(2)), [0.5, 0.5, 0.5, 0.5, 1], "the second is the letter with its mark");

  // Modes combine two ranges of one group; clamp holds the sum to one.
  const combined = (mode, clamp = false) => coverage({
    groups: [{ flags: 4, x: 1, ranges: [
      { units: 0, measure: 0, mode: 0, modify_from: 0, modify_to: 0.75, strength: 0.75 },
      { units: 0, measure: 0, mode, clamp, modify_from: 0.25, modify_to: 1, strength: 0.75 },
    ] }],
    line_breaks: [0],
  }, ["abcdef"]);
  assert.deepEqual(combined(0), [0.75, 1.5, 1.5, 1.5, 1.5, 0.75]);
  assert.deepEqual(combined(0, true), [0.75, 1, 1, 1, 1, 0.75]);
  assert.deepEqual(combined(1), [0.75, 0, 0, 0, 0, -0.75]);
  assert.deepEqual(combined(2), [0, 0.5625, 0.5625, 0.5625, 0.5625, 0]);
  assert.deepEqual(combined(3), [0, 0.75, 0.75, 0.75, 0.75, 0]);
  assert.deepEqual(combined(4), [0.75, 0.75, 0.75, 0.75, 0.75, 0.75]);
  assert.deepEqual(combined(5), [0.75, 0, 0, 0, 0, 0.75]);
  // An empty or reversed range selects nothing. An opacity group stays active
  // then, and hides every character.
  const empty = (range) => coverage({ groups: [{ flags: 32, ranges: [{ units: 0, mode: 0, ...range }] }], line_breaks: [0] }, ["ab"]);
  assert.deepEqual(empty({ measure: 0, modify_from: 0.8, modify_to: 0.8 }), [0, 0]);
  assert.deepEqual(empty({ measure: 1, modify_from: 3, modify_to: 1 }), [0, 0]);
  assert.deepEqual(empty({ measure: 0, modify_from: 0, modify_to: 1, strength: 0 }), [0, 0]);
});

test("background and lines follow the transform and opacity of their characters", () => {
  const base = shot(board("Adorn", { group: null, adorn: "both" }).bytes());
  const x = splitX(base);
  // The space between the words is outside the range and keeps its place, so
  // the two words end and begin a little short of the middle of the gap.
  const first = (img) => [0, 0, Math.floor(x) - 16, img.h];
  const second = (img) => [Math.ceil(x) + 16, 0, img.w, img.h];

  const img = shot(board("Adorn", {
    adorn: "both", group: { 335: 4, 323: 28 }, range: { 327: 0.6, 336: 1 },
  }).bytes());
  for (const [name, matches] of [["glyph", black], ["background", green], ["line", red]]) {
    assert.ok(ink(base, matches, second(base)).count > 20, `${name} must be visible`);
    assert.deepEqual(ink(img, matches, first(img)), ink(base, matches, first(base)), `${name} outside the range stays`);
    assert.ok(Math.abs(ink(img, matches, second(img)).top - (ink(base, matches, second(base)).top + 28)) <= 1, `${name} inside the range moves`);
  }

  for (const [adorn, matches] of [["background", green], ["line", red]]) {
    const fade = shot(board("Adorn", {
      adorn, glyphs: false, group: { 335: 96, 324: 0.5 }, range: { 327: 0, 336: 0.4 },
    }).bytes());
    const inside = peakOf(fade, matches, first(fade));
    assert.ok(Math.abs(inside - 127.5) <= 10, `${adorn} inside the range is at half opacity, got ${inside}`);
    assert.ok(Math.abs(peakOf(fade, matches, second(fade)) - 255) <= 1, `${adorn} outside the range stays opaque`);
  }
});

test("modifiers leave layout alone, keep letter spacing and stay inside a clipped box", () => {
  const box = { 284: 2, 285: 400, 286: 150, 287: 2 };
  const make = (group, range) => shot(board("Box", { text: box, style: { 390: 10 }, group, range, width: 420 }).bytes());
  const withModifiers = make({ 335: 4, 323: -150, 322: 5 }, { 327: 0, 336: 0.4 });
  const base = make(null);
  // The box and the lines, down to which style each run uses.
  const layout = (td) => JSON.stringify([
    td.width, td.height, td.overflow,
    td.paragraphs.map((p) => [p.direction, p.lines.map((l) => l.segments.map((s) => [s.text, s.style]))]),
  ]);
  assert.equal(layout(withModifiers.picture.draws[0].text), layout(base.picture.draws[0].text));

  // "ab" lifted above the box is clipped away; "cd" keeps its letter-spaced place.
  const img = withModifiers;
  const x = splitX(base);
  assert.equal(ink(img, black, leftOf(img, x)).count, 0, "the lifted characters leave the box");
  assert.deepEqual(ink(img, black, rightOf(img, x)), ink(base, black, rightOf(base, x)));
  assert.equal(ink(img, (_r, _g, _b, a) => a > 0, [0, 0, img.w, 20]).count, 0, "nothing draws above the box");
  assert.ok(ink(base, black, leftOf(base, x)).count > 100, "the unmodified text is visible");

  // Text the modifiers do not reach keeps the ordinary path, pixel for pixel.
  const untouched = make({ 335: 4 }, { 327: 0.8, 336: 0.8 });
  assert.equal(untouched.picture.draws[0].text.modifiers.groups.length, 1);
  assert.deepEqual(untouched.data, base.data);
  assert.deepEqual(pixels(withModifiers.movie, unmodified(withModifiers.picture)).data, base.data);
});

test("an ellipsized line carries its kept characters and its ellipsis alike", () => {
  // A fixed box wide enough for "MMMM", the space, one more "M" and the
  // ellipsis, but not for the whole second word: the cut falls inside a word.
  const ctx = createCanvas(4, 4).getContext("2d");
  ctx.font = '80px system-ui, -apple-system, "PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei", sans-serif';
  const widthOf = (text) => ctx.measureText(text).width;
  const box = {
    284: 2, 286: 150, 287: 3, 683: 1,
    285: widthOf("MMMMM ") + widthOf("...") + 1,
  };
  const make = (group, range) => shot(board("Cut", { content: "MMMM MMMM", text: box, width: 520, group, range }).bytes());
  const plain = make(null);
  assert.equal(bands(plain).length, 1);
  // "MMMM M...": the second word loses three of its characters.
  const cut = ink(plain).right - ink(plain).left;
  assert.ok(widthOf("MMMM MMMM") - cut > 60 && cut > widthOf("MMMMM "), `cut to ${cut}`);

  // The translation must also move the truncated part of the second word.
  const lifted = make({ 335: 4, 323: 30 }, { 327: 0, 336: 1 });
  assert.deepEqual(bands(lifted), bands(plain).map(([top, bottom]) => [top + 30, bottom + 30]));
  assert.ok(Math.abs(ink(lifted).left - ink(plain).left) <= 1 && Math.abs(ink(lifted).right - ink(plain).right) <= 1);
  assert.equal(ink(lifted).count, ink(plain).count);
  plain.movie.dispose();
  lifted.movie.dispose();
});

test("unsupported modifiers, invalid parents and empty ranges stay inert and keep their diagnostics", () => {
  const b = new Board("Broken", 360, 160);
  const t = b.add(134, { 5: 0, 13: 20, 14: 20 });
  const s = b.add(137, { 5: t, 274: 80 });
  b.paint(s, "000000");
  const follow = b.add(159, { 5: t, 335: 4, 323: 40 });
  b.add(158, { 5: follow, 327: 0, 336: 1 });
  b.add(547, { 5: follow });
  const orphan = b.add(159, { 5: s, 335: 4, 323: 40 });
  b.add(158, { 5: orphan });
  b.add(158, { 5: t, 327: 0, 336: 1 });
  const empty = b.add(159, { 5: t, 335: 4 });
  b.add(158, { 5: empty, 327: 2, 336: 1 });
  const hidden = b.add(159, { 5: t, 335: 32 });
  b.add(135, { 5: t, 272: s, 268: "ab cd" });
  const broken = shot(b.bytes());
  assert.deepEqual([...broken.movie.info.boards[0].warnings].sort(), ["TextFollowPathModifier", "TextModifierGroup", "TextModifierRange"]);
  const groups = broken.picture.draws[0].text.modifiers.groups;
  // A follow-path modifier without a target is reported inert, in its group.
  assert.deepEqual(groups.map((g) => g.id), [follow, empty, hidden]);
  assert.deepEqual([groups[0].follow.length, groups[0].follow[0].length, groups[0].follow[0].spans], [1, 0, []]);
  assert.ok(groups.slice(1).every((g) => g.follow === undefined));
  // Without a range nothing is selected, so an opacity group hides the text.
  assert.equal(ink(broken).count, 0);

  // A range that names something other than a run covers the whole text.
  // The style is component 2 of the board, after the artboard and the text.
  const byRun = board("ByRun", { group: { 335: 4, 323: 30 }, range: { 327: 0, 336: 1, 378: 2 } });
  const moved = shot(byRun.bytes());
  assert.deepEqual(moved.movie.info.boards[0].warnings, ["TextModifierRange"]);
  assert.deepEqual(moved.picture.draws[0].text.modifiers.groups[0].ranges[0].run, []);
  const lifted = ink(moved);
  const flat = ink(shot(board("Visible", { group: null }).bytes()));
  assert.ok(Math.abs(lifted.top - (flat.top + 30)) <= 1 && lifted.count === flat.count);
});

test("damaged modifier values stay bounded", () => {
  const damaged = shot(board("Damage", {
    group: { 335: 127, 324: 1e30, 322: 1e30, 323: -1e30, 330: 1e20, 331: 1e-20, 332: 1e20, 328: 1e30, 329: -1e30 },
    range: { 316: 99, 325: 7, 326: 42, 333: 1, 327: -1e30, 336: 1e30, 317: 1e30, 318: -1e30, 334: 1e30, 319: 1e30 },
  }).bytes());
  assert.ok(Number.isInteger(ink(damaged).count));
  const far = shot(board("Far", { group: { 335: 4, 322: 1e9 }, range: { 327: 0, 336: 1 } }).bytes());
  assert.equal(ink(far).count, 0, "characters moved off the board draw nothing");

  // Values a host cannot read count as unset or linear.
  const lines = [{ explicit: 0, chunks: [{ text: "ab cd", style: 0 }] }];
  const plan = prepareTextModifiers({ modifiers: {
    groups: [{ flags: 4, x: NaN, y: Infinity, rotation: NaN, scale_x: "2", ranges: [
      { units: 1, measure: 0, mode: 0, modify_from: null, modify_to: "x", strength: NaN, offset: NaN, ease: [0, 0, 1] },
    ] }],
    line_breaks: "nope",
  } }, lines);
  assert.deepEqual([0, 2, 4].map((i) => coverageAt(plan, 0, i)), [1, 0, 1]);
  assert.deepEqual([0, 3].map((i) => glyphState(plan, i, 1)), [null, null]);
  assert.equal(prepareTextModifiers({ modifiers: { groups: [{ flags: 0 }] } }, lines), null);
  assert.equal(prepareTextModifiers({ modifiers: { groups: [{ flags: 4, x: 5, ranges: [] }] } }, lines), null);
  assert.equal(prepareTextModifiers({ modifiers: { groups: [{ flags: 4, x: 5 }] } }, [{ explicit: 0, chunks: [] }]), null);
  assert.equal(prepareTextModifiers({}, lines), null);
  // Two huge scales overflow: the character then draws nothing, in a finite state.
  const huge = planOf({
    groups: [
      { flags: 16, scale_x: 1e200, scale_y: 1e200, ranges: [{ units: 0, measure: 0, mode: 0 }] },
      { flags: 16, scale_x: 1e200, scale_y: 1e200, ranges: [{ units: 0, measure: 0, mode: 0 }] },
    ],
  }, ["ab"]);
  assert.deepEqual(glyphState(huge, 0, 1), { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, opacity: 0 });
});

// The row spans that hold glyph ink, from top to bottom.
function bands(img) {
  const out = [];
  for (let y = 0; y < img.h; y++) {
    if (ink(img, black, [0, y, img.w, y + 1]).count === 0) continue;
    const last = out.at(-1);
    if (last && last[1] === y - 1) last[1] = y;
    else out.push([y, y]);
  }
  return out;
}

test("the space a line break leaves out still counts as a character", () => {
  // "ab cd" wraps after "ab" in a box too narrow for both words.
  const wrap = (group, range, width = 120) => shot(board("Wrap", { height: 300, text: { 284: 1, 285: width }, group, range }).bytes());
  const base = wrap(null);
  assert.equal(bands(base).length, 2, "the second word wraps to a new line");
  assert.equal(bands(wrap(null, null, 500)).length, 1, "a wide box keeps one line");

  // Upstream numbers the dropped space, so characters 3 to 5 are "cd". The
  // falloffs of a range by index count units too.
  const img = wrap({ 335: 4, 323: -15 }, { 316: 0, 325: 1, 327: 3, 336: 5, 317: 3, 318: 5 });
  const [plain, moved] = [bands(base), bands(img)];
  assert.deepEqual(moved[0], plain[0], "the first word stays");
  assert.deepEqual(moved[1], [plain[1][0] - 15, plain[1][1] - 15], "both characters of the second word lift");
});

test("a glyph paint with an outline effect draws once at the highest opacity", () => {
  const halves = (b) => {
    const img = shot(b.bytes());
    const x = splitX(img);
    return [ink(img, black, leftOf(img, x)).peak, ink(img, black, rightOf(img, x)).peak];
  };
  const faded = board("Trim", { group: { 335: 96, 324: 0.5 }, range: { 327: 0, 336: 0.4 } });
  const plain = halves(faded);
  assert.ok(Math.abs(plain[0] - 127.5) <= 2 && plain[1] === 255, `without an effect each half keeps its own opacity: ${plain}`);
  assert.deepEqual(shot(faded.bytes()).movie.info.boards[0].warnings, []);

  // The trim needs glyph outlines the host cannot cut, so it warns and the
  // fill draws every visible character once, at the highest opacity.
  faded.add(47, { 5: faded.ids.fill, 114: 0.2, 115: 0.8, 117: 1 });
  const trimmed = shot(faded.bytes());
  assert.deepEqual(trimmed.movie.info.boards[0].warnings, ["TrimPath"]);
  assert.deepEqual(halves(faded), [255, 255]);

  // A hidden character stays hidden under such a paint.
  const hidden = board("Hidden", { group: { 335: 32, 324: 1 }, range: { 327: 0, 336: 0.4 } });
  hidden.add(47, { 5: hidden.ids.fill, 114: 0.2, 115: 0.8, 117: 1 });
  const img = shot(hidden.bytes());
  const gap = splitX(shot(board("Whole", { group: null }).bytes()));
  assert.ok(ink(img, black, leftOf(img, gap)).count > 100);
  assert.equal(ink(img, black, rightOf(img, gap)).count, 0);
});

test("the work of the modifiers stays linear in the length of the text", () => {
  for (const n of [32, 100, 2048]) {
    const text = "a".repeat(n);
    const chunk = { text, style: 0, width: n * 10, isSpace: false };
    const plan = prepareTextModifiers({ modifiers: { line_breaks: [0], groups: [
      { flags: 32, opacity: 0.5, ranges: [{ units: 0, measure: 0, mode: 0, modify_from: 0, modify_to: 1 }] },
    ] } }, [{ explicit: 0, chunks: [chunk] }]);
    let measured = 0;
    const parts = modifierParts(plan, chunk, 0, false, (run) => {
      measured += run.length;
      return run.length * 10;
    }, 0);
    assert.ok(measured <= n * 64, `${n} characters measured ${measured}`);
    assert.ok(Math.abs(parts.at(-1).x + parts.at(-1).width - chunk.width) < 1e-6, "the chunk keeps the width the layout measured");
    assert.ok(parts.every((part, k) => k === 0 || part.x > parts[k - 1].x), "characters keep their order");
  }

  // Beyond the budget of characters times ranges the modifiers are skipped
  // altogether. The count is taken before any range is resolved, so ranges
  // that select little and groups that select nothing cannot slip past it.
  const lines = [{ explicit: 0, chunks: [{ text: "a".repeat(5000), style: 0 }] }];
  const range = { units: 0, measure: 0, mode: 0, modify_from: 0, modify_to: 1 };
  const plan = (groups) => prepareTextModifiers({ modifiers: { line_breaks: [0], groups } }, lines);
  const group = (count) => ({ flags: 32, opacity: 0.5, ranges: Array.from({ length: count }, () => range) });
  assert.equal(plan([group(838)])?.total, 5000);
  assert.ok(plan([group(839)]) === null);
  const short = [{ ...range, run: [0, 1] }];
  assert.ok(plan([{ flags: 4, x: 10, ranges: Array.from({ length: 2049 }, () => short) }]) === null);
  const empty = { flags: 4, x: 10, ranges: [] };
  assert.ok(plan([{ flags: 4, x: 10, ranges: [short] }, ...Array.from({ length: 2049 }, () => empty)]) === null);
});
