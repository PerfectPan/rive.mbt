import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { official } from "../reference.mjs";

const next = ["focusNext"], previous = ["focusPrevious"], clear = ["clearFocus"];
const key = (code, mods = 0, down = true, repeat = false) => ["keyInput", code, mods, down, repeat];

function send(player, action) {
  if (typeof action === "string") return player.textInput(action);
  const [method, ...args] = action;
  if (method === "click") {
    player.pointerDown(...args, 0);
    player.pointerUp(...args, 0);
    return;
  }
  return player[method](...args);
}

async function replay(R, bytes, board, actions, strings = [], booleans = []) {
  const source = await R.load(bytes, undefined, false);
  const art = source.artboardByIndex(board);
  const state = new R.StateMachineInstance(art.stateMachineByIndex(0), art);
  const movie = new Movie(bytes);
  let vm;
  try {
    movie.select(board, -1, 0);
    if (strings.length || booleans.length) {
      vm = source.defaultArtboardViewModel(art).defaultInstance();
      state.bindViewModelInstance(vm);
    }
    const step = () => {
      state.advanceAndApply(0.016);
      movie.picture(0.016);
    };
    step();
    step();
    for (const [i, action] of actions.entries()) {
      const reason = `${movie.board.name} step ${i} ${JSON.stringify(action)}`;
      assert.equal(send(movie, action), send(state, action), reason);
      step();
      assert.equal(movie.hasFocus(), state.focusState().hasFocus, reason);
      for (const name of strings) assert.equal(movie.vmGet(name).text, vm.string(name).value, reason);
      for (const name of booleans) assert.equal(movie.vmGet(name).boolean, vm.boolean(name).value, reason);
    }
  } finally {
    movie.dispose();
    state.delete();
    vm?.delete();
    art.delete();
    source.delete();
  }
}

export async function verifyEdits(load) {
  const R = await official();
  const tray = load("text_input_tray.riv");
  for (const board of [0, 1, 2, 3]) {
    const props = board === 3 ? ["first", "second"] : ["text"];
    await replay(R, tray, board, [
      "no focus", next, "Moon 🌙", key(259), "汉字", key(263), "中", key(262), key(263, 1),
      "X", key(268), key(261), key(269), "!", key(257), "end", clear, "no focus",
    ], props);
    await replay(R, tray, board, [
      next, "A🐬B", key(269), key(263), key(263, 1), key(261), "a\nb\rc", key(268), key(262, 1),
      key(262, 1), "YZ", next, "another", previous, "final",
    ], props);
    await replay(R, tray, board, [
      next, "abcd", key(65, 2), "好", key(65, 8), "hi", key(259, 0, false),
      key(259, 0, true, true), key(90, 2), key(90, 3),
    ], props);
  }
  await replay(R, load("text_input_event.riv"), 0, [
    "b", next, key(66), key(65), "b", clear, "a",
  ], [], ["isFocused", "hasKeyed", "hasTexted"]);
  await replay(R, load("listener_input_values.riv"), 0, [
    "hi", "世界🐬", key(65), key(65, 0, false), "", clear, "after", next, "again",
  ], ["typed"], ["keyDown", "focused"]);
  await replay(R, load("capture_listeners.riv"), 0, [
    ["click", 100, 44], key(257), key(264), key(257, 0, false), "A", key(259), next, key(265), "B",
  ]);
}

function open(bytes, board = 0) {
  const m = new Movie(bytes);
  m.select(board, -1, 0);
  m.picture(0.016);
  m.picture(0.016);
  return m;
}

function lines(picture) {
  return picture.draws.filter(d => d.text).flatMap(d => d.text.paragraphs)
    .flatMap(p => p.lines).map(l => l.segments.map(s => s.text).join(""));
}

function hasColor(picture, color) {
  return picture.draws.some(d => !d.text && !d.image &&
    d.paints.some(p => p.stops.some(stop => stop.argb === color)));
}

export function verifyTextDrawing(load) {
  const bytes = load("text_input_tray.riv");
  const m = open(bytes), peer = open(bytes), masked = open(bytes, 2);
  const caret = 4294943772, selection = 2164237340;
  const system = process.platform === "win32" ? 2 : 8;
  try {
    assert.ok(!m.board.warnings.some(w => w.startsWith("TextInput")));
    assert.equal(hasColor(m.picture(), caret), false);
    assert.ok(m.focusNext());
    assert.ok(m.textInput("Moon 🌙"));
    assert.ok(lines(m.picture()).includes("Moon 🌙"));
    assert.equal(peer.vmGet("text").text, "");
    assert.ok(hasColor(m.picture(), caret));
    assert.deepEqual(m.picture().draws, m.picture().draws);
    assert.equal(hasColor(m.picture(0.5), caret), false);
    assert.ok(hasColor(m.picture(0.5), caret));
    assert.ok(m.keyInput(263, 1));
    assert.equal(hasColor(m.picture(), caret), false);
    assert.ok(hasColor(m.picture(), selection));
    assert.ok(m.textInput("!"));
    assert.equal(m.vmGet("text").text, "Moon !");
    assert.ok(m.keyInput(90, system));
    assert.equal(m.vmGet("text").text, "Moon 🌙");
    assert.ok(m.keyInput(90, system | 1));
    assert.equal(m.vmGet("text").text, "Moon !");
    assert.ok(lines(m.picture(0, true)).includes("Moon !"));
    m.vmSetString("text", "From VM");
    assert.ok(lines(m.picture(0.016)).includes("From VM"));
    send(m, ["click", 620, 380]);
    assert.equal(m.hasFocus(), false);
    assert.equal(hasColor(m.picture(), caret), false);

    assert.ok(masked.focusNext());
    assert.ok(masked.textInput("Moon 🌙"));
    assert.equal(masked.vmGet("text").text, "Moon 🌙");
    for (const size of [6, 5]) {
      assert.ok(lines(masked.picture()).includes("•".repeat(size)));
      assert.doesNotMatch(JSON.stringify([masked.picture(), masked.semanticNodes()]), /Moon|🌙/u);
      masked.keyInput(259);
    }
  } finally {
    m.dispose();
    peer.dispose();
    masked.dispose();
  }
}

export function verifyTextRouting(load) {
  const bytes = load("listener_input_values.riv");
  const m = open(bytes), peer = open(bytes);
  try {
    assert.equal(m.textInput("世界🐬"), false);
    assert.equal(m.vmGet("typed").text, "世界🐬");
    assert.equal(peer.vmGet("typed").text, "");
    for (const bad of [null, undefined, 42, true, {}, ["a"]]) assert.equal(m.textInput(bad), false);
    assert.equal(m.vmGet("typed").text, "世界🐬");
    assert.equal(m.textInput(""), false);
    assert.equal(m.vmGet("typed").text, "");
  } finally {
    m.dispose();
    peer.dispose();
  }
  const event = open(load("text_input_event.riv"));
  try {
    assert.ok(event.focusNext());
    for (const bad of [16, 2 ** 32, 2 ** 32 + 1]) assert.equal(event.keyInput(65, bad), false);
    assert.equal(event.vmGet("hasKeyed").boolean, false);
    assert.equal(event.textInput("b"), false);
    assert.equal(event.vmGet("hasTexted").boolean, true);
    assert.ok(event.keyInput(65));
  } finally {
    event.dispose();
  }
  const capture = load("capture_listeners.riv");
  const host = open(capture), field = open(capture, 1);
  try {
    send(host, ["click", 100, 44]);
    host.picture(0.016);
    assert.ok(host.keyInput(257));
    assert.equal(host.nestedInput("Field A", "fieldEnter"), 1);
    assert.equal(host.nestedInput("Field B", "fieldEnter"), 0);
    assert.ok(host.keyInput(264));
    assert.equal(host.keyInput(257, 0, false), false);
    assert.ok(host.textInput("Z"));
    assert.equal(host.componentProp("Input", 817, "Field A"), "ABZ");
    assert.equal(host.componentProp("Input", 817, "Field B"), "AB");
    assert.ok(host.keyInput(259));
    assert.ok(host.focusNext());
    assert.ok(host.keyInput(265));
    assert.ok(host.textInput("Q"));
    assert.equal(host.componentProp("Input", 817, "Field A"), "AB");
    assert.equal(host.componentProp("Input", 817, "Field B"), "QAB");
    assert.ok(field.focusNext());
    assert.ok(field.keyInput(269));
    assert.ok(field.keyInput(259));
    assert.equal(field.componentProp("Input", 817), "A");
    for (const code of [258, 256]) assert.equal(field.keyInput(code), false);
  } finally {
    host.dispose();
    field.dispose();
  }
}

export function verifyTextInteraction(load) {
  const tray = open(load("text_input_tray.riv"));
  try {
    assert.ok(tray.focusNext());
    assert.ok(tray.textInput("ABCD"));
    const field = tray.picture(0.016).layouts.find(l => l.name === "Input Field");
    const y = field.y + field.height / 2;
    send(tray, ["click", field.x + 35, y]);
    assert.ok(tray.textInput("X"));
    assert.equal(tray.vmGet("text").text, "ABXCD");
    tray.pointerDown(field.x + 24, y);
    tray.pointerMove(field.x + 58, y);
    tray.pointerUp(field.x + 58, y);
    assert.ok(tray.textInput("!"));
    assert.equal(tray.vmGet("text").text, "A!D");
    for (let i = 0; i < 2; i++) assert.ok(tray.textInput("🐬".repeat(50000)));
    const chars = Array.from(tray.vmGet("text").text);
    assert.equal(chars.length, 65536);
    assert.equal(chars.at(-2), "🐬");
    assert.equal(chars.at(-1), "D");
  } finally {
    tray.dispose();
  }
  const field = open(load("text_input.riv"), 1);
  try {
    assert.ok(lines(field.picture()).join(" ").includes("text input one very very long line"));
    send(field, ["click", 90, 22]);
    assert.ok(field.hasFocus());
    assert.ok(field.keyInput(65, process.platform === "win32" ? 2 : 8));
    assert.ok(field.textInput("fresh"));
    assert.equal(field.componentProp("", 817), "fresh");
    assert.ok(lines(field.picture()).includes("fresh"));
  } finally {
    field.dispose();
  }
}

export function verifyFieldViewports(load) {
  const viewport = load("text_input_viewport.riv");
  const host = open(viewport);
  try {
    for (const [x, y, top] of [
      [318, 44, 20], [700, 50, null], [318, 44, 20], [318, 244, 220], [-10, -10, null],
    ]) {
      send(host, ["click", x, y]);
      host.picture(0.016);
      assert.equal(host.hasFocus(), top !== null, `host at ${x},${y}`);
      assert.equal(host.focusBounds()?.[1] ?? null, top);
    }
  } finally {
    host.dispose();
  }

  for (const [board, y] of [[1, 46], [2, 118]]) {
    const m = open(viewport, board);
    try {
      const caretX = () => {
        const caret = m.picture().draws.find(d => !d.text && !d.image && d.paths?.length &&
          d.paints.some(p => p.stops.some(s => s.argb === 0xff000000)));
        return caret ? caret.transform.x + caret.paths[0].segments[0][0] : undefined;
      };
      send(m, ["click", 1, 10]);
      assert.ok(caretX() < 5);
      // Why: the viewport accepts clicks past the text container, up to its clip.
      send(m, ["click", 298, y]);
      assert.ok(m.hasFocus());
      assert.ok(caretX() > 40);
      m.pointerDown(320, 24, 2);
      m.pointerUp(320, 24, 2);
      assert.ok(m.hasFocus());
      send(m, ["click", 305, 24]);
      assert.equal(m.hasFocus(), false);
      assert.equal(caretX(), undefined);
    } finally {
      m.dispose();
    }
  }

  const scroll = load("text_input_scroll.riv");
  for (const [board, name] of [[0, "Field Row"], [2, "Cell"]]) {
    const m = open(scroll, board);
    try {
      const row = () => m.picture().layouts.find(b => b.name === name);
      assert.equal(row().y, 0);
      send(m, ["click", 20, 20]);
      assert.ok(m.hasFocus());
      assert.ok(m.scroll(20, 20, 0, -50));
      assert.equal(row().y, -50);
    } finally {
      m.dispose();
    }
  }
}
