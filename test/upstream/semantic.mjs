import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare, official } from "../reference.mjs";

const byLabel = (nodes, label) => nodes.find(n => n.label === label);
const items = nodes => nodes.filter(n => n.role === 11);
const selected = nodes => nodes.filter(n => n.role === 12 && n.selected).map(n => n.label);

function scene(bytes, check) {
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    check(movie, movie.semanticNodes());
  } finally {
    movie.dispose();
  }
}

export async function verifyTabs(load) {
  const bytes = load("semantic/tabtest.riv");
  scene(bytes, (movie, initial) => {
    assert.ok(!movie.board.warnings.includes("SemanticData"));
    assert.ok(!movie.board.warnings.includes("Listener"));
    const group = initial.find(n => n.role === 13);
    const tabs = initial.filter(n => n.role === 12);
    assert.equal(tabs.length, 3);
    for (const tab of tabs) {
      assert.equal(tab.parent_key, group.key);
      assert.deepEqual(tab.actions, ["tap"]);
    }
    assert.deepEqual(selected(initial), ["All"]);
    assert.deepEqual(movie.semanticNodes(), initial);
    for (const name of ["Parent", "Child", "All"]) {
      assert.equal(movie.semanticAction(byLabel(tabs, name).key, "tap"), true);
      assert.equal(movie.vmGet("enumProperty").enum_value, name);
      assert.deepEqual(selected(movie.semanticNodes()), [name]);
    }
    const child = byLabel(tabs, "Child");
    for (const key of [group.key, "missing", "", null]) assert.equal(movie.semanticAction(key, "tap"), false);
    for (const action of ["increase", "bogus", null]) assert.equal(movie.semanticAction(child.key, action), false);
    assert.deepEqual(movie.semanticNodes(), initial);
    assert.equal(movie.vmGet("enumProperty").enum_value, "All");
  });

  // Why: each runtime owns its IDs. Dispatch the same action by label and
  // compare the rendered selection, including the transition after the tap.
  const samples = await compare(bytes, {
    machine: 0, bind: true,
    steps: [
      { dt: 0.016, update: (_, movie, state) => state.enableSemantics() },
      { dt: 0.016, update(_, movie, state) {
        const parent = byLabel(state.drainSemanticsDiff().added, "Parent");
        const key = byLabel(movie.semanticNodes(), "Parent").key;
        assert.equal(state.focusSemanticNode(parent.id), false);
        assert.equal(movie.focusSemantic(key), false);
        state.fireSemanticAction(parent.id, 0);
        assert.equal(movie.semanticAction(key, "tap"), true);
      } },
      { dt: 0.25 },
    ],
  });
  for (const { mean, fraction } of samples) assert.ok(mean < 0.12 && fraction < 0.003, `${mean}, ${fraction}`);

  const cards = load("semantic/simpsons.riv");
  scene(cards, (movie, initial) => {
    const tabs = initial.filter(n => n.role === 12);
    assert.deepEqual(tabs.map(t => t.label).sort(), ["ALL", "CHILD", "PARENT"]);
    assert.deepEqual(selected(initial), ["ALL"]);
    assert.equal(initial.filter(n => n.role === 7 && byLabel(tabs, n.label)).length, 0);
    const list = initial.find(n => n.role === 10);
    const all = items(initial);
    assert.equal(new Set(all.map(n => n.key)).size, 5);
    for (const item of all) assert.equal(item.parent_key, list.key);
    for (const [tab, names] of [
      ["PARENT", ["Homer", "Marge"]],
      ["CHILD", ["Bart", "Lisa", "Maggie"]],
      ["ALL", ["Bart", "Homer", "Lisa", "Maggie", "Marge"]],
    ]) {
      assert.equal(movie.semanticAction(byLabel(tabs, tab).key, "tap"), true);
      assert.equal(movie.vmGet("filter").enum_value, tab.toLowerCase());
      const current = movie.semanticNodes();
      assert.deepEqual(selected(current), [tab]);
      assert.deepEqual(items(current).map(n => n.label).sort(), names.map(name => name + " Simpson"));
      for (const item of items(current)) assert.equal(item.key, byLabel(all, item.label).key);
    }
  });
  scene(cards, (movie, nodes) => {
    const tab = byLabel(nodes, "PARENT");
    const x = tab.x + tab.width / 2, y = tab.y + tab.height / 2;
    assert.ok(tab.width > 0 && tab.height > 0);
    movie.pointerDown(x, y);
    assert.equal(movie.vmGet("filter").enum_value, "all");
    assert.equal(movie.pointerUp(x, y), true);
    assert.equal(movie.vmGet("filter").enum_value, "parent");
    assert.deepEqual(selected(movie.semanticNodes()), ["PARENT"]);
  });
}

export function verifyVisibility(load) {
  scene(load("semantic/zero_area_semantics.riv"), (movie, nodes) => {
    assert.equal(nodes.length, 9);
    for (const label of ["Hidden group", "Hidden button"]) assert.equal(byLabel(nodes, label), undefined);
    const { x, y, width, height } = byLabel(nodes, "Invisible group");
    assert.deepEqual([x, y, width, height], [40, 100, 260, 60]);
    assert.equal(movie.vmGet("lastPressed").text, "none");
    for (const [label, expected] of [["Button A", "A"], ["Button B", "B"], ["Root child button", "root-child"]]) {
      assert.equal(movie.semanticAction(byLabel(nodes, label).key, "tap"), true);
      assert.equal(movie.vmGet("lastPressed").text, expected);
    }
    for (let i = 0; i < 150; i++) movie.picture(0.01);
    const atZero = movie.semanticNodes();
    assert.ok(byLabel(atZero, "Scaled button").width < 2);
    for (const [label, expected] of [["Scaled button", "scaled"], ["Inside collapsing", "inside"]]) {
      assert.equal(movie.semanticAction(byLabel(atZero, label).key, "tap"), true);
      assert.equal(movie.vmGet("lastPressed").text, expected);
    }
  });

  scene(load("semantic/nested_collapse.riv"), (movie, initial) => {
    const order = initial.map(n => n.label);
    for (const label of ["Screen", "Solo active", "Outer", "Inner"]) assert.ok(order.includes(label), label);
    for (const label of ["Outer details", "Inner details", "Solo inactive"]) assert.ok(!order.includes(label), label);
    for (const [parent, labels] of [["Middle", ["Root A", "Root B", "Deep leaf"]], ["Inner", ["Sibling A", "Sibling B"]]]) {
      const group = byLabel(initial, parent);
      const children = labels.map(label => byLabel(initial, label));
      assert.equal(new Set(children.map(n => n.key)).size, labels.length);
      for (const child of children) assert.equal(child.parent_key, group.key);
    }
    assert.deepEqual(order.filter(s => s.startsWith("Bare ")), ["Bare header", "Bare leaf", "Bare footer"]);
    assert.deepEqual(order.filter(s => s.startsWith("Tie ")), ["Tie A", "Tie B"]);
    const toggle = byLabel(initial, "Hide or show"), outer = byLabel(initial, "Outer");
    const middle = byLabel(initial, "Middle");
    assert.ok(movie.focusSemantic(middle.key));
    assert.ok(byLabel(movie.semanticNodes(), "Middle").state_flags & 128);
    assert.ok(movie.focusSemantic(toggle.key));
    assert.deepEqual(toggle.actions, ["tap"]);
    assert.deepEqual(outer.actions, ["tap"]);
    assert.equal(movie.vmGet("visible").boolean, true);
    assert.equal(movie.semanticAction(toggle.key, "tap"), true);
    assert.equal(movie.vmGet("visible").boolean, false);
    const hidden = movie.semanticNodes();
    assert.deepEqual(hidden.map(n => n.label), ["Hide or show"]);
    for (const key of [middle.key, "", null, 42, "missing", "1".repeat(300)]) {
      assert.equal(movie.focusSemantic(key), false);
    }
    assert.deepEqual(movie.semanticNodes(), hidden);
    assert.ok(hidden[0].state_flags & 128);
    assert.equal(movie.semanticAction(outer.key, "tap"), false);
    assert.equal(movie.vmGet("outer/tapped").boolean, false);
    assert.equal(movie.semanticAction(toggle.key, "tap"), true);
    assert.equal(movie.vmGet("visible").boolean, true);
    assert.deepEqual(movie.semanticNodes().map(n => n.label), order);
    assert.equal(byLabel(movie.semanticNodes(), "Outer").key, outer.key);
    assert.equal(movie.semanticAction(outer.key, "tap"), true);
    assert.equal(movie.vmGet("outer/tapped").boolean, true);
    for (const [path, value, present, absent] of [
      ["details", true, ["Outer details"], []],
      ["details", false, [], ["Outer details"]],
      ["soloSwitched", true, ["Solo inactive"], ["Solo active"]],
      ["soloSwitched", false, ["Solo active"], ["Solo inactive"]],
      ["bare", false, [], ["Bare header", "Bare leaf", "Bare footer"]],
    ]) {
      movie.vmSetBoolean("outer/" + path, value);
      movie.picture(0.016);
      const visible = movie.semanticNodes().map(n => n.label);
      for (const name of present) assert.ok(visible.includes(name), name);
      for (const name of absent) assert.ok(!visible.includes(name), name);
    }
    movie.select(1, -1, 0);
    const direct = byLabel(movie.semanticNodes(), "Outer");
    assert.deepEqual(direct.actions, ["tap"]);
    assert.equal(movie.vmGet("tapped").boolean, false);
    assert.equal(movie.semanticAction(direct.key, "tap"), true);
    assert.equal(movie.vmGet("tapped").boolean, true);
  });
}

export async function verifyLists(load) {
  scene(load("semantic/data_binding_lists.riv"), (movie, nodes) => {
    const button = byLabel(nodes, "Select a fandom");
    assert.equal(button.role, 1);
    assert.equal(button.expanded, true);
    assert.deepEqual(button.actions, ["tap"]);
    assert.equal(movie.vmGet("menuOpen").boolean, true);
    for (const expanded of [false, true]) {
      assert.equal(movie.semanticAction(button.key, "tap"), true);
      assert.equal(movie.vmGet("menuOpen").boolean, expanded);
      const current = byLabel(movie.semanticNodes(), button.label);
      assert.equal(current.key, button.key);
      assert.equal(current.expanded, expanded);
    }
  });
  const bytes = load("semantic/semantic_list_scroll_focus_fixed.riv");
  const R = await official();
  const source = await R.load(bytes, undefined, false);
  const art = source.artboardByIndex(0);
  const state = new R.StateMachineInstance(art.stateMachineByIndex(0), art);
  const vm = source.defaultArtboardViewModel(art).defaultInstance();
  try {
    state.bindViewModelInstance(vm);
    state.enableSemantics();
    state.advanceAndApply(0);
    const initial = state.drainSemanticsDiff().added;
    scene(bytes, (movie, nodes) => {
      const list = nodes.find(n => n.role === 10);
      assert.equal(list.label, "A list of some element");
      const rows = items(nodes);
      assert.deepEqual(rows.map(n => n.label), [1, 2, 3, 4, 5].map(i => "Element " + i));
      assert.equal(new Set(rows.map(n => n.key)).size, 5);
      for (const item of rows) {
        assert.equal(item.parent_key, list.key);
        assert.ok(item.trait_flags & 64);
        assert.deepEqual(item.actions, []);
        assert.equal(movie.semanticAction(item.key, "tap"), false);
      }
      const target = byLabel(initial, "Element 5");
      const key = byLabel(rows, target.label).key;
      assert.equal(state.focusSemanticNode(target.id), true);
      assert.equal(movie.focusSemantic(key), true);
      state.advanceAndApply(0.016);
      movie.advance(0.016);
      const diff = state.drainSemanticsDiff();
      const current = items(movie.semanticNodes());
      assert.ok(state.focusState().hasFocus && movie.hasFocus());
      assert.deepEqual(diff.updatedSemantic.filter(n => n.stateFlags & 128).map(n => n.id), [target.id]);
      assert.deepEqual(current.filter(n => n.state_flags & 128).map(n => n.key), [key]);
      for (const row of current) {
        const before = byLabel(initial, row.label);
        const after = diff.updatedGeometry.find(n => n.id === before.id);
        assert.ok(after.minY < before.minY, row.label);
        assert.ok(Math.abs(after.minY - row.y) < 0.001, row.label);
      }
      assert.equal(movie.focusBounds()[1], byLabel(current, target.label).y);
    });
  } finally {
    state.delete();
    vm.delete();
    art.delete();
    source.delete();
  }
}

export function verifyWrappedCards(load) {
  scene(load("semantic/simpsons.riv"), movie => {
    for (const [filter, width, height, positions] of [
      [null, 1808, 1255.85, [[335, 842], [1056, 842], [335, 1218], [1056, 1218], [696, 1594]]],
      ["PARENT", 1455.84, 503.95, [[335, 842], [1056, 842]]],
      ["CHILD", 1808, 879.9, [[335, 842], [1056, 842], [696, 1218]]],
    ]) {
      if (filter) assert.ok(movie.semanticAction(byLabel(movie.semanticNodes(), filter).key, "tap"));
      for (let i = 0; i < 10; i++) movie.picture(0.1);
      const nodes = movie.semanticNodes();
      const list = nodes.find(n => n.role === 10);
      assert.ok(Math.abs(list.width - width) < 0.5 && Math.abs(list.height - height) < 0.5,
        `list ${filter ?? "initial"} is ${list.width} × ${list.height}`);
      const actual = items(nodes).map(n => [Math.round(n.x), Math.round(n.y)]);
      actual.sort(([ax, ay], [bx, by]) => ay - by || ax - bx);
      assert.deepEqual(actual, positions);
    }
  });
}
