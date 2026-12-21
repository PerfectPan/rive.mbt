import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import {
  createSceneInputController, createSemanticActionBridge, resolveGlobalShortcut,
} from "../../app/preview/preview-input.mjs";

function withScene(bytes, index, check) {
  const movie = new Movie(bytes);
  try {
    movie.select(index, -1, 0);
    movie.picture(0);
    const proxy = { value: "" };
    const updates = [];
    const ctrl = createSceneInputController({
      getMovie: () => movie,
      getProxy: () => proxy,
      onRefresh: change => updates.push(change),
    });
    check(movie, ctrl, proxy, updates);
  } finally {
    movie.dispose();
  }
}

function event(key, props = {}) {
  return { key, defaultPrevented: false, preventDefault() { this.defaultPrevented = true; }, ...props };
}

export function verifyNavigation(load) {
  withScene(load("focus_traversal.riv"), 0, (movie, ctrl) => {
    const boxes = [[0, 0, 250, 70], [250, 0, 500, 70], [0, 70, 250, 140], [250, 70, 500, 140]];
    for (const reverse of [false, true]) {
      ctrl.focus({ reverse });
      for (const box of reverse ? [...boxes].reverse() : boxes) {
        assert.deepEqual(movie.focusBounds(), box);
        const tab = event("Tab", { shiftKey: reverse });
        const stays = ctrl.keydown(tab);
        assert.equal(stays, box !== boxes[reverse ? 0 : boxes.length - 1]);
        assert.equal(tab.defaultPrevented, stays);
      }
      ctrl.blur();
      assert.equal(movie.hasFocus(), false);
    }
  });
  withScene(load("keyboard_listener.riv"), 0, (movie, ctrl) => {
    const space = event(" ");
    assert.equal(ctrl.keydown(space), false);
    ctrl.focus();
    assert.ok(ctrl.keydown(space));
    assert.ok(movie.vmGet("hasKeyPressed").boolean);
    assert.equal(resolveGlobalShortcut(space), null);
    assert.ok(ctrl.keyup(event(" ")));
    ctrl.keydown(event("b"));
    ctrl.reset({ clearSceneFocus: true });
    movie.select(3, -1, 0);
    ctrl.focus();
    assert.equal(ctrl.keyup(event("b")), false);
    assert.equal(ctrl.keydown(event("b")), false);
    assert.ok(ctrl.keydown(event("b", { repeat: true })));
    assert.ok(ctrl.keyup(event("b")));
    assert.ok(ctrl.keydown(event("D", { metaKey: true, shiftKey: true })));
    ctrl.blur();
    assert.equal(movie.vmGet("isFocused").boolean, false);
  });
}

export function verifyCommittedText(load) {
  withScene(load("text_input_tray.riv"), 3, (movie, ctrl, proxy, updates) => {
    ctrl.focus();
    const insert = (data, inputType = "insertText") => ctrl.beforeinput({ inputType, data });
    const space = event(" ", { target: proxy });
    assert.equal(ctrl.keydown(space), false);
    assert.equal(resolveGlobalShortcut(space, { sceneProxy: proxy, sceneFocused: movie.hasFocus() }), null);
    insert(" ");
    ctrl.keyup(event(" "));
    ctrl.compositionstart();
    proxy.value = "yu";
    insert("yu", "insertCompositionText");
    assert.equal(movie.vmGet("first").text, " ");
    ctrl.compositionend({ data: "鱼" });
    insert("鱼");
    proxy.value = "鱼";
    ctrl.input({ inputType: "insertText", data: "鱼" });
    assert.equal(movie.vmGet("first").text, " 鱼");
    assert.equal(proxy.value, "");
    insert("鱼", "insertFromPaste");
    assert.equal(movie.vmGet("first").text, " 鱼鱼");
    assert.ok(ctrl.keydown(event("Tab")));
    insert("🌙", "insertFromPaste");
    assert.equal(movie.vmGet("second").text, "🌙");
    assert.equal(movie.vmGet("first").text, " 鱼鱼");
    ctrl.compositionstart();
    ctrl.blur();
    ctrl.compositionend({ data: "lost" });
    assert.equal(movie.vmGet("second").text, "🌙");
    assert.doesNotMatch(JSON.stringify(updates), /鱼|🌙|lost/u);
  });
}

export function verifyTextListeners(load) {
  withScene(load("listener_input_values.riv"), 0, (movie, ctrl, proxy, updates) => {
    assert.ok(movie.hasFocus());
    ctrl.focus();
    assert.equal(ctrl.beforeinput({ inputType: "insertText", data: "世界🪐" }), false);
    assert.equal(movie.vmGet("typed").text, "世界🪐");
    assert.equal(updates.at(-1).kind, "text");
    assert.equal(updates.at(-1).handled, false);
    assert.doesNotMatch(JSON.stringify(updates), /世界/u);
    assert.equal(proxy.value, "");
  });
  withScene(load("text_input_event.riv"), 0, (movie, ctrl) => {
    ctrl.focus({ byPointer: true });
    assert.equal(movie.hasFocus(), false);
    assert.ok(ctrl.keydown(event("Tab")));
    assert.ok(ctrl.keydown(event("a")));
    assert.ok(movie.vmGet("hasKeyed").boolean);
    assert.equal(movie.vmGet("hasTexted").boolean, false);
    assert.equal(ctrl.keydown(event("b")), false);
    assert.equal(ctrl.beforeinput({ inputType: "insertText", data: "b" }), false);
    assert.ok(movie.vmGet("hasTexted").boolean);
  });
}

export function verifySemanticControls(load) {
  withScene(load("semantic/tabtest.riv"), 0, movie => {
    const bridge = createSemanticActionBridge({ getMovie: () => movie });
    const before = bridge.snapshot();
    const parent = before.items.find(item => item.label === "Parent");
    assert.equal(before.items.length, 3);
    assert.equal(parent.roleLabel, "标签");
    assert.equal(parent.selected, false);
    assert.ok(bridge.dispatch(before.token, parent.key, "tap"));
    assert.equal(movie.vmGet("enumProperty").enum_value, "Parent");
    const after = bridge.snapshot();
    assert.ok(after.items.find(item => item.key === parent.key).selected);
    assert.notEqual(after.signature, before.signature);
    assert.equal(after.signature, bridge.snapshot().signature);
    bridge.invalidate();
    movie.select(0, -1, 0);
    assert.equal(bridge.dispatch(before.token, parent.key, "tap"), false);
    assert.equal(movie.vmGet("enumProperty").enum_value, "All");
  });
  withScene(load("semantic/nested_collapse.riv"), 0, movie => {
    const bridge = createSemanticActionBridge({ getMovie: () => movie });
    const { token, items } = bridge.snapshot();
    const toggle = items.find(item => item.label === "Hide or show");
    const outer = items.find(item => item.label === "Outer");
    assert.ok(bridge.dispatch(token, toggle.key, "tap"));
    assert.equal(bridge.dispatch(token, outer.key, "tap"), false);
    assert.equal(movie.vmGet("outer/tapped").boolean, false);
    assert.ok(!bridge.snapshot().items.some(item => item.key === outer.key));
  });
  withScene(load("semantic/data_binding_lists.riv"), 0, movie => {
    const bridge = createSemanticActionBridge({ getMovie: () => movie });
    const { token, items } = bridge.snapshot();
    const menu = items.find(item => item.label === "Select a fandom");
    assert.deepEqual(menu.states, ["已展开"]);
    assert.ok(bridge.dispatch(token, menu.key, "tap"));
    assert.deepEqual(bridge.snapshot().items.find(item => item.key === menu.key).states, ["已收起"]);
  });
}

export function verifyPasteFallback(load) {
  for (const [file, field, handled] of [
    ["listener_input_values.riv", "typed", false], ["text_input_tray.riv", "text", true],
  ]) withScene(load(file), 0, (movie, ctrl, proxy, updates) => {
    ctrl.focus();
    for (const data of ["鱼", null]) {
      ctrl.keydown(event("v", { metaKey: true }));
      const paste = event("", { inputType: "insertFromPaste", data });
      ctrl.beforeinput(paste);
      if (!paste.defaultPrevented) {
        proxy.value = data ?? "🐬";
        ctrl.input(paste);
      }
      ctrl.keyup(event("v"));
      assert.equal(paste.defaultPrevented, data !== null && handled);
      assert.equal(proxy.value, "");
      const expected = data ?? (handled ? "鱼🐬" : "🐬");
      assert.equal(movie.vmGet(field).text, expected);
    }
    assert.equal(updates.filter(change => change.kind === "text").length, 2);
  });
}
