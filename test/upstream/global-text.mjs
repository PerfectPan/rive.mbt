import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import {
  applyViewModelEdit,
  collectViewModelFields,
  dropdownChoices,
  dropdownValue,
} from "../../packages/host/preview-logic.mjs";
import { Movie } from "../../packages/host/runtime.mjs";

const BLACK = 0xff000000;
const WHITE = 0xffffffff;
const RED = 0xffb40000;
const BLUE = 0xff0000ff;
const GREEN = 0xff00b400;
const TEAL = 0xff009eb9;
const GRAY = 0xff747474;

// Every run of the text draw with component `id`, as [text, font size, first color].
function segments(movie, id) {
  const draw = movie.picture().draws.find((d) => d.id === id && d.text);
  if (!draw) return [];
  return draw.text.paragraphs
    .flatMap((p) => p.lines)
    .flatMap((l) => l.segments)
    .map((s) => [s.text, draw.text.styles[s.style].font_size, draw.text.styles[s.style].paints[0]?.stops[0]?.argb]);
}

// Advance, then check that reading the same frame again changes nothing.
function step(movie, seconds = 0) {
  const first = movie.picture(seconds);
  assert.deepEqual(movie.picture(), first);
  return first;
}

// The font sizes of the nested "Card" of the sharing file, smallest first.
function cardSizes(movie) {
  return movie.picture().draws
    .filter((d) => d.id === -1 && d.text)
    .map((d) => d.text.styles[0].font_size)
    .sort((a, b) => a - b);
}

// text_style_global_binding.riv: one run through a handle authored against
// "Heading" (48 from the handle's own instance), bound to the main view
// model's artboard property. "Body" is 30, "Plain" has no text style and
// "Main" is the host.
export function verifyHandleSwap(load) {
  const bytes = load("text_style_global_binding.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    for (const movie of [m, peer]) {
      movie.select(0);
      step(movie);
    }
    const styled = [["Styled", 48, GRAY]];
    assert.deepEqual(segments(m, 1), styled);
    const style = m.vmGet("style");
    assert.equal(style.kind, "artboard");
    assert.equal(style.number, 1);
    assert.equal(m.vmProperties().find((p) => p.name === "style").value.number, 1);
    assert.equal(m.vmGet("n").number, 7);

    // [index, size]: another style, an artboard without one, the cleared
    // property, the host itself, and the authored one by its index.
    for (const [index, size] of [[2, 30], [3, 30], [-1, 48], [0, 48], [2, 30], [1, 48]]) {
      m.vmSetArtboard("style", index);
      step(m);
      assert.deepEqual(segments(m, 1), [["Styled", size, GRAY]]);
      assert.equal(m.vmGet("style").number, index);
      assert.deepEqual(segments(peer, 1), styled);
    }

    for (const [path, value] of [["style", 4], ["style", -2], ["style", 1.5], ["style", "2"], ["n", 1], ["missing", 1]]) {
      assert.throws(() => m.vmSetArtboard(path, value));
      assert.equal(m.vmGet("style").number, 1);
      assert.equal(m.vmGet("n").number, 7);
    }

    // Swapping back and forth far beyond the view model instance budget.
    for (let i = 0; i < 300; i++) {
      m.vmSetArtboard("style", 2);
      assert.equal(step(m).draws[0].text.styles[0].font_size, 30);
      m.vmSetArtboard("style", 1);
      assert.equal(step(m).draws[0].text.styles[0].font_size, 48);
    }

    m.resetViewModel();
    step(m);
    assert.deepEqual(segments(m, 1), styled);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

// text_style_global_sharing.riv: ten texts, one handle each. "ReadsHost"
// reads the host's `size`; the "Exposed" handle's own value is bound to the
// host's `exposedSize`. The nested "Card" draws a static style and "ReadsHost".
export function verifyHostData(load) {
  const bytes = load("text_style_global_sharing.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    for (const movie of [m, peer]) {
      movie.select(0);
      step(movie);
    }
    const ids = [1, 6, 11, 16, 21, 26, 31, 36, 41, 46];
    const sizes = (movie) => ids.map((id) => segments(movie, id)[0][1]);
    const initial = [30, 30, 25, 50, 12, 26, 22, 24, 28, 32];
    assert.deepEqual(sizes(m), initial);
    // One run with both a fill and a stroke from the style artboard.
    assert.deepEqual(segments(m, 41), [["Styled", 28, BLACK]]);
    const withStroke = m.picture().draws.find((d) => d.id === 41 && d.text);
    assert.deepEqual(
      withStroke.text.styles[0].paints.map((p) => p.stops[0].argb),
      [BLACK, GRAY],
    );
    assert.deepEqual(cardSizes(m), [25, 30]);

    // The host's values reach the styles that read them in the same frame.
    m.vmSetNumber("size", 54);
    step(m);
    assert.deepEqual(sizes(m), [30, 30, 54, 50, 12, 26, 22, 24, 28, 32]);
    assert.deepEqual(cardSizes(m), [30, 54]);
    m.vmSetNumber("exposedSize", 73);
    step(m);
    assert.deepEqual(sizes(m), [30, 30, 54, 73, 12, 26, 22, 24, 28, 32]);
    m.vmSetNumber("size", 17);
    step(m);
    assert.deepEqual(sizes(m), [30, 30, 17, 73, 12, 26, 22, 24, 28, 32]);
    assert.deepEqual(cardSizes(m), [17, 30]);
    assert.deepEqual(sizes(peer), initial);
    assert.deepEqual(cardSizes(peer), [25, 30]);

    // Time moves none of these styles.
    step(m, 0.1);
    step(m, 1);
    assert.deepEqual(sizes(m), [30, 30, 17, 73, 12, 26, 22, 24, 28, 32]);

    m.resetViewModel();
    step(m);
    assert.deepEqual(sizes(m), initial);
    assert.deepEqual(cardSizes(m), [25, 30]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

// text_style_global_bound_run.riv: runs A and B bind their styleId to
// `styleA`, C to `styleB`, D is unbound; all are authored with the local
// white style. "Stateful" is red and blue once its own `pressed` is set by a
// targetless down listener; "Plain" is green, "Plain2" yellow, "Empty" no style.
export function verifyBoundRuns(load) {
  const m = new Movie(load("text_style_global_bound_run.riv"));
  try {
    m.select(0, -1, 0);
    const idle = [["aaa ", 20, RED], ["bbb ", 20, RED], ["ccc ", 20, GREEN], ["ddd", 20, WHITE]];
    const pressedA = [["aaa ", 20, BLUE], ["bbb ", 20, RED], ["ccc ", 20, GREEN], ["ddd", 20, WHITE]];
    const check = (expected) => assert.deepEqual(segments(m, 1), expected);
    const tap = (x, y) => {
      m.pointerDown(x, y);
      m.pointerUp(x, y);
    };
    check(idle);
    step(m, 0.016);
    check(idle);
    step(m, 0.016);
    check(idle);

    // Each run bound to the stateful style keeps what its own listener writes.
    tap(29, 56);
    check(pressedA);
    step(m, 0.016);
    check(pressedA);
    step(m, 0.016);
    check(pressedA);

    // A style without a state machine is shared by the runs naming it.
    m.vmSetArtboard("styleA", 3);
    step(m, 0.016);
    check([["aaa ", 20, 0xffffc800], ["bbb ", 20, 0xffffc800], ["ccc ", 20, GREEN], ["ddd", 20, WHITE]]);
    m.vmSetArtboard("styleB", 3);
    step(m, 0.016);
    check([["aaa ", 20, 0xffffc800], ["bbb ", 20, 0xffffc800], ["ccc ", 20, 0xffffc800], ["ddd", 20, WHITE]]);

    // Clearing, and an artboard that is no style, fall back to the authored one.
    m.vmSetArtboard("styleA", -1);
    step(m, 0.016);
    check([["aaa ", 20, WHITE], ["bbb ", 20, WHITE], ["ccc ", 20, 0xffffc800], ["ddd", 20, WHITE]]);
    m.vmSetArtboard("styleB", 4);
    step(m, 0.016);
    check([["aaa ", 20, WHITE], ["bbb ", 20, WHITE], ["ccc ", 20, WHITE], ["ddd", 20, WHITE]]);

    // Back to the stateful style: an instance each, starting unpressed. The
    // run that named no text style stays on its authored one.
    m.vmSetArtboard("styleA", 1);
    step(m, 0.016);
    check([["aaa ", 20, RED], ["bbb ", 20, RED], ["ccc ", 20, WHITE], ["ddd", 20, WHITE]]);
    tap(73, 57);
    const pressedB = [["aaa ", 20, RED], ["bbb ", 20, BLUE], ["ccc ", 20, WHITE], ["ddd", 20, WHITE]];
    check(pressedB);
    step(m, 0.016);
    check(pressedB);
  } finally {
    m.dispose();
  }
}

// text_style_global_listeners.riv: "Link" has a state machine whose targetless
// listeners set `hover` and `clicked`; Idle is black, Hover blue. "one" and
// "two" share a handle whose size follows the host's `linkSize`, "three" has a
// handle of its own, and `linkStyle` swaps the first handle's artboard.
export function verifyStyleListeners(load) {
  const m = new Movie(load("text_style_global_listeners.riv"));
  try {
    m.select(0, -1, 0);
    // Colors of the two runs on the first handle and of "three"; its size
    // follows `linkSize`, the other handle keeps 30.
    const run = (links, three, size = 30) => [
      ["one ", size, links],
      ["two ", size, links],
      ["plain", 20, 0xff00ff00],
      ["three", 30, three],
    ];
    const check = (expected) => assert.deepEqual(segments(m, 1), expected);
    check(run(BLACK, BLACK));
    step(m, 0.016);
    check(run(BLACK, BLACK));

    // Hovering one run restyles every run on its handle and no other.
    m.pointerMove(24, 17);
    step(m, 0.016);
    check(run(BLUE, BLACK));
    m.pointerMove(82, 17);
    step(m, 0.016);
    check(run(BLUE, BLACK));
    m.pointerMove(210, 17);
    step(m, 0.016);
    check(run(BLACK, BLUE));
    m.pointerMove(131, 17);
    step(m, 0.016);
    check(run(BLACK, BLACK));
    const card = () => segments(m, -1);
    m.pointerMove(315, 211);
    step(m, 0.016);
    check(run(BLACK, BLACK));
    assert.deepEqual(card(), [["card", 24, BLUE]]);
    m.pointerExit(315, 211);
    step(m, 0.016);
    assert.deepEqual(card(), [["card", 24, BLACK]]);

    m.pointerDown(80, 17);
    m.pointerUp(80, 17);
    check(run(BLUE, BLACK));

    // The host's value reaches the shared instance, which keeps its state.
    m.vmSetNumber("linkSize", 44);
    step(m, 0.016);
    check(run(BLUE, BLACK, 44));

    // A style without listeners takes over, then the listening one returns
    // with a fresh instance that is not hovered.
    m.vmSetArtboard("linkStyle", 3);
    step(m, 0.016);
    check([["one ", 0, BLACK], ["two ", 0, BLACK], ["plain", 20, 0xff00ff00], ["three", 30, BLACK]]);
    step(m, 0.016);
    m.vmSetArtboard("linkStyle", -1);
    step(m, 0.016);
    check(run(BLACK, BLACK, 44));
    m.pointerMove(590, 390);
    step(m, 0.016);
    check(run(BLACK, BLACK, 44));
    m.pointerMove(87, 18);
    step(m, 0.016);
    check(run(BLUE, BLACK, 44));
  } finally {
    m.dispose();
  }
}

// text_style_global_list.riv: two texts driven by the `items` list. "Text A"
// has a local style "Local" (12), "Text B" only a "Heading" handle exposing 48.
export function verifyListRuns(load) {
  const m = new Movie(load("text_style_global_list.riv"));
  try {
    m.select(0);
    // Text and font size of each run of a text.
    const brief = (id) => segments(m, id).map(([text, size]) => [text, size]);
    const both = (a, b) => assert.deepEqual([brief(1), brief(4)], [a, b]);
    const body = ["Body ", 30];
    step(m);
    both([body], [body]);

    // A new item: its global style, then the named style of each text.
    assert.ok(m.vmListInsert("items", 1, "ItemVM"));
    m.vmSetString("items/1/textContent", "Title");
    m.vmSetString("items/1/textStyle", "Local");
    m.vmSetArtboard("items/1/globalTextStyle", 3);
    step(m);
    // Text A has no handle for "Heading", so the run gets the style's default
    // size; Text B's handle keeps its own exposed value.
    both([body, ["Title", 20]], [body, ["Title", 48]]);

    assert.ok(m.vmListSwap("items", 0, 1));
    step(m);
    both([["Title", 20], body], [["Title", 48], body]);

    // Cleared, then an artboard that is no style: the item's style name wins
    // where the text has it, else its first style.
    for (const index of [-1, 2]) {
      m.vmSetArtboard("items/0/globalTextStyle", index);
      step(m);
      both([["Title", 12], body], [["Title", 48], body]);
    }

    assert.ok(m.vmListRemove("items", 0));
    step(m);
    both([body], [body]);
    assert.ok(m.vmListRemove("items", 0));
    step(m);
    assert.deepEqual(m.picture().draws.filter((d) => d.text), []);

    m.resetViewModel();
    step(m);
    both([body], [body]);
  } finally {
    m.dispose();
  }
}

// text_style_global_list_item.riv: two runs, one per item, each reading its
// item's `urlState`. non-visited is teal, visited red.
export function verifyListItems(load) {
  const m = new Movie(load("text_style_global_list_item.riv"));
  try {
    m.select(0, -1, 0);
    const visited = [["visited ", 20, RED], ["non visited ", 20, TEAL]];
    const check = (expected) => assert.deepEqual(segments(m, 1), expected);
    const settle = () => {
      for (let i = 0; i < 4; i++) step(m, 0.016);
    };
    check(visited);
    settle();
    check(visited);

    // Each run's instance follows its own item.
    m.vmSetEnum("listProperty1/0/urlState", 1);
    settle();
    check([["visited ", 20, TEAL], ["non visited ", 20, TEAL]]);
    m.vmSetEnum("listProperty1/1/urlState", 0);
    settle();
    check([["visited ", 20, TEAL], ["non visited ", 20, RED]]);
    m.vmSetEnum("listProperty1/0/urlState", 0);
    settle();
    check([["visited ", 20, RED], ["non visited ", 20, RED]]);
    m.vmSetEnum("listProperty1/1/urlState", 1);
    settle();
    check(visited);

    // A press on a run reaches that run's instance only: neither color moves.
    for (const x of [40, 155]) {
      m.pointerDown(x, 54);
      m.pointerUp(x, 54);
      settle();
      check(visited);
    }
  } finally {
    m.dispose();
  }
}

export async function verifyDecorationText(load) {
  const inspect = ({ movie, picture, canvas, pixels }) => {
    assert.deepEqual(segments(movie, 1), [["underlined", 20, GREEN]]);
    const line = picture.draws.find(d => d.text).text.styles[0].decorations[0];
    assert.equal(line.kind, 0);
    assert.equal(line.thickness, 2);
    assert.deepEqual(line.paints.map(p => [p.width, p.stops[0].argb]), [[0, GREEN], [1, 0xff0000b4]]);
    // Why: the text comes from a different board than the underline. Its
    // glyphs alone can pass a whole-frame comparison against the dark fill.
    let fill = 0, stroke = 0;
    for (let i = 4 * 40 * canvas.width; i < 4 * 47 * canvas.width; i += 4) {
      if (pixels[i + 1] > 90 && pixels[i] < 65) fill++;
      if (pixels[i + 2] > 90 && pixels[i] < 65) stroke++;
    }
    assert.ok(fill > 70 && stroke > 90, JSON.stringify({ fill, stroke }));
  };
  const [frame] = await compare(load("text_style_global_decoration.riv"), {
    embeddedFonts: true, steps: [{ inspect }],
  });
  assert.ok(frame.mean < 0.25 && frame.fraction < 0.008, JSON.stringify(frame));
}

export function verifyStyleControl(load) {
  const movie = new Movie(load("text_style_global_binding.riv"));
  try {
    movie.select(0);
    const fontSize = () =>
      movie.picture().draws.find((d) => d.text)?.text.styles[0].font_size;
    const fields = collectViewModelFields(movie);
    assert.deepEqual(fields.map((f) => f.path + ":" + f.kind).sort(), ["n:number", "style:artboard"]);
    const style = fields.find((f) => f.path === "style");
    assert.deepEqual(dropdownChoices(style), [
      { value: -1, label: "清空" },
      { value: 0, label: "Main" },
      { value: 1, label: "Heading" },
      { value: 2, label: "Body" },
      { value: 3, label: "Plain" },
    ]);
    assert.equal(dropdownValue("artboard", style.value), "1");
    assert.equal(fontSize(), 48);
    // A plain artboard keeps the current style rather than clearing the text.
    // The page reads a frame at zero seconds after an edit, paused or not.
    for (const [index, expected] of [[2, 30], [3, 30], [-1, 48], [2, 30]]) {
      assert.equal(applyViewModelEdit(movie, "artboard", "style", index), true);
      movie.picture(0);
      assert.equal(dropdownValue("artboard", movie.vmGet("style")), String(index));
      assert.equal(fontSize(), expected);
    }
    for (const bad of [1.5, -2, 4, NaN, Infinity, "1", null, undefined, 2 ** 31]) {
      assert.equal(applyViewModelEdit(movie, "artboard", "style", bad), false);
      assert.equal(movie.vmGet("style").number, 2);
    }
    // The runtime's own rejection, an unknown property, is not written either.
    assert.equal(applyViewModelEdit(movie, "artboard", "missing", 1), false);

    // Resetting the view model restores the authored choice once a frame is read.
    movie.resetViewModel();
    movie.picture(0);
    assert.equal(fontSize(), 48);
    assert.equal(dropdownValue("artboard", movie.vmGet("style")), "1");
    // The other kinds keep their dropdown values.
    assert.deepEqual(dropdownChoices({ kind: "enum", enumValues: ["Idle", ""] }), [
      { value: 0, label: "Idle" },
      { value: 1, label: "选项 2" },
    ]);
    assert.equal(dropdownValue("enum", { enum_index: 1 }), "1");
  } finally {
    movie.dispose();
  }
}

// quiet_rows_test.cpp drives a style with a per-item input and an exposed
// input on the host. The row that owns the handle can change between frames.
export function verifyStyleRows(load) {
  const m = new Movie(load("quiet_style_rows.riv"));
  try {
    m.select(0, -1, 0);
    const idle = 0xff444444, active = 0xff0b57d0, note = 0xff777777;
    const unseen = 0xff888888, visited = 0xff00aaaa, strong = 0xffaa00aa;
    function row(current, pressed, ink) {
      return [current ? active : idle, note, pressed ? 0xffff0000 : BLACK, ink];
    }
    function check(count, first, second) {
      for (let i = 0; i < count; i++) m.picture(1 / 60);
      const frame = m.picture();
      const colors = frame.draws.filter(d => d.text).map(d => d.text.styles[0].paints[0].stops[0].argb);
      assert.deepEqual(colors, [...first].reverse().concat([...second].reverse()));
      assert.deepEqual(m.picture(), frame);
    }
    check(90, row(false, false, unseen), row(false, false, unseen));
    m.vmSetBoolean("items/0/current", true);
    check(32, row(true, false, unseen), row(false, false, unseen));
    m.pointerDown(210, 112);
    m.pointerUp(210, 112);
    check(32, row(true, false, unseen), row(false, true, unseen));
    m.vmSetBoolean("items/1/runs/0/visited", true);
    check(32, row(true, false, unseen), row(false, true, visited));
    m.vmSetBoolean("items/1/current", true);
    check(32, row(true, false, unseen), row(true, true, strong));
    m.vmSetBoolean("items/1/current", false);
    check(32, row(true, false, unseen), row(false, true, visited));
    m.vmSetBoolean("items/0/runs/0/visited", true);
    check(32, row(true, false, strong), row(false, true, visited));
    assert.ok(m.vmListSwap("items", 0, 1));
    check(32, row(false, true, visited), row(true, false, strong));
  } finally {
    m.dispose();
  }
}
