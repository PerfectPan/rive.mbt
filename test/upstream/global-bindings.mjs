import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";
import { Movie } from "../../packages/host/runtime.mjs";

const labels = p => p.draws.filter(d => d.text).map(d => d.text.paragraphs
  .flatMap(p => p.lines).flatMap(l => l.segments).map(s => s.text).join(""));

function step(m, n = 1) {
  for (let i = 0; i < n; i++) m.picture(1 / 60);
}

export function verifyGlobalSignal(load) {
  const bytes = load("virtualized_row_hover_exit.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    for (const movie of [m, peer]) {
      movie.select(0, -1, 0);
      step(movie, 10);
      assert.deepEqual(movie.picture().clips, [0]);
    }
    m.pointerMove(120, 30);
    step(m);
    assert.ok(m.vmGet("virtualItems/0/hover").boolean);
    assert.ok(m.vmGet("virtualItems/0/badgeHover").boolean);
    m.pointerMove(320, 30);
    step(m, 10);
    assert.equal(m.vmGet("virtualItems/0/hover").boolean, false);
    assert.ok(m.vmGet("virtualItems/0/leftEvent").boolean);
    assert.ok(m.vmGet("virtualItems/0/badgeSawLeft").boolean);
    assert.deepEqual(m.picture().clips, [1]);
    step(peer, 10);
    assert.equal(peer.vmGet("virtualItems/0/leftEvent").boolean, false);
    assert.deepEqual(peer.picture().clips, [0]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

export function verifyGlobalDefaults(load) {
  const bytes = load("global_viewmodels_test.riv");
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    step(m, 4);
    const initial = m.picture();
    const runs = labels(initial);
    assert.deepEqual(runs.slice().sort(),
      ["main label", "from-global-s2", "s2-override", "from-global-s1", "from-global-s1"].sort());
    const colors = initial.draws.filter(d => d.text)
      .map(d => d.text.styles[0].paints[0]?.stops[0]?.argb);
    const colorFor = label => colors[runs.indexOf(label)];
    assert.equal(colorFor("s2-override"), 0xff000099);
    assert.equal(colorFor("from-global-s2"), 0xff009900);
    assert.deepEqual(colors.filter((_, i) => runs[i] === "from-global-s1"), [0xff990000, 0xff990000]);
    m.vmSetString("label", "updated");
    step(m);
    assert.deepEqual(labels(m.picture()).sort(), runs.map(v => v === "main label" ? "updated" : v).sort());
    m.resetViewModel();
    step(m, 2);
    assert.deepEqual(labels(m.picture()), runs);
    assert.deepEqual(m.picture().draws, initial.draws);
  } finally {
    m.dispose();
  }
}

export function verifyGlobalRows(load) {
  const m = new Movie(load("global_variables_test.riv"));
  try {
    m.select(0, -1, 0);
    step(m, 10);
    const frame = m.picture();
    const expected = [...Array(7).fill("€ 25"), "¥ 25", "# 100", "€ 100", "€ 50"];
    assert.deepEqual(labels(frame).sort(), expected.sort());
    const colors = frame.draws.filter(d => d.text).map(d => d.text.styles[0].paints[0].stops[0].argb);
    assert.deepEqual(colors.sort(), [...Array(10).fill(0xff3f3f3f), 0xffad0000].sort());
    const fills = frame.draws.filter(d => !d.text).map(d => d.paints[0]?.stops[0]?.argb);
    assert.equal(fills.filter(v => v === 0xff0da200).length, 5);
    assert.equal(fills.filter(v => v === 0xffdfdfdf).length, 6);
    assert.ok(m.vmListSwap("listProperty", 0, 1));
    step(m, 2);
    assert.deepEqual(labels(m.picture()).sort(), expected);
    m.resetViewModel();
    step(m, 10);
    assert.deepEqual(labels(m.picture()), labels(frame));
  } finally {
    m.dispose();
  }
}

export function verifyRelativePaths(load) {
  const m = new Movie(load("relative_data_bind_path.riv"));
  try {
    m.select(0, -1, 0);
    assert.ok(m.info.boards[1].warnings.includes("ScriptedDrawable"));
    m.vmSetNumber("vm4/yPos", 12);
    m.vmSetNumber("vm4/vm5/xPos", 88);
    const child = m.picture(0.1).draws.at(-1);
    assert.deepEqual([child.transform.x, child.transform.y], [238, 112]);
    assert.equal(child.paints[0].stops[0].argb, 0xff1c0077);

    m.select(5, -1, 0);
    m.picture(0.1);
    assert.deepEqual(m.textRunsByIds([6]), ["Initial value"]);
    m.vmSetNumber("num", 100);
    m.picture(0.1);
    assert.equal(m.vmGet("label").text, "test");
    assert.deepEqual(m.textRunsByIds([6]), ["test"]);

    m.select(4, -1, 0);
    const color = () => m.picture(0.1).draws.find(d => d.id === 1).paints[0].stops[0].argb;
    assert.equal(color(), 0xff047d00);
    assert.equal(color(), 0xff047d00);
    m.vmTrigger("reset");
    assert.equal(color(), 0xff870000);
    assert.equal(color(), 0xff047d00);
    assert.equal(m.vmGet("tri").trigger_count, 2);
  } finally {
    m.dispose();
  }
}

// data_binding_test.cpp, "Relative data binding". Several exported name
// paths include additional IDs, even on bindings in a nested artboard.
export async function verifyRelativeBinds(load) {
  const bytes = load("relative_data_binding.riv");
  function check(frame, label, x, color) {
    assert.deepEqual(labels(frame), [label]);
    const fills = frame.draws.filter(d => d.paints.length);
    const square = fills.find(d => d.paints[0].stops[0].argb === 0xff747474);
    assert.equal(square.transform.x, x);
    assert.equal(fills.at(-1).paints[0].stops[0].argb, color);
  }
  let initial;
  const steps = [
    { dt: 0.1, inspect({ movie, picture }) {
      initial = picture.draws;
      check(picture, "replaced", 153.5, 0xff0000ff);
      assert.deepEqual(movie.info.boards.flatMap(b => b.warnings), []);
    } },
    { update(vm, movie) {
      vm.number("child2/xPos").value = 40;
      vm.color("colorPath/col").value = 0xff279b7a;
      vm.string("str").value = "edited";
      movie.vmSetNumber("child2/xPos", 40);
      movie.vmSetColor("colorPath/col", 0xff279b7a);
      movie.vmSetString("str", "edited");
    }, inspect({ movie, picture }) {
      check(picture, "edited", 193.5, 0xff279b7a);
      assert.deepEqual(movie.picture(), picture);
    } },
    // Isolate the changed shapes from host-specific glyph rasterization.
    { update(vm, movie) {
      vm.string("str").value = "";
      movie.vmSetString("str", "");
    }, inspect({ movie }) {
      movie.resetViewModel();
      assert.deepEqual(movie.picture(0).draws, initial);
    } },
  ];
  const [start, edited, shapes] = await compare(bytes, {
    machine: 0, bind: true, embeddedFonts: true, steps,
  });
  for (const sample of [start, edited]) {
    assert.ok(sample.mean < 1.2 && sample.fraction < 0.02, JSON.stringify(sample));
  }
  assertStrictPixels("relative shape bindings", [shapes]);
}

export function verifyLocalValues(load) {
  const first = new Movie(load("component_stateful_vm_instance.riv"));
  try {
    first.select(0, -1, 0);
    first.picture(0.1);
    const heights = () => first.picture().draws.filter(d => d.paints[0]?.stops[0]?.argb === 0xff01ff00)
      .map(d => d.paths[0].segments[2].at(-1) - d.paths[0].segments[0].at(-1));
    assert.deepEqual(heights(), [100, 10]);
    for (const h of [200, 50]) {
      first.vmSetNumber("h", h);
      step(first, 30);
      assert.deepEqual(heights(), [h, 10]);
    }
  } finally {
    first.dispose();
  }
  const second = new Movie(load("component_stateful_vm_instance_2.riv"));
  try {
    second.select(0, -1, 0);
    assert.deepEqual(labels(second.picture(0.1)), ["Star"]);
    second.vmSetString("label", "海🌙");
    step(second, 30);
    assert.deepEqual(labels(second.picture()), ["海🌙"]);
    second.resetViewModel();
    step(second, 2);
    assert.deepEqual(labels(second.picture()), ["Star"]);
  } finally {
    second.dispose();
  }
}

export async function verifyKeyedTrigger(load) {
  const bytes = load("stateful_keyed_trigger.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  const steps = [{ dt: 0 }, { dt: 0.1 }];
  try {
    m.select(0, -1, 0);
    peer.select(0, -1, 0);
    const color = (scene = m) => scene.picture().draws.find(d => d.id < 0).paints[0].stops[0].argb;
    assert.equal(color(), 0xffff0000);
    m.picture(0.1);
    assert.equal(color(), 0xff07fb5a);
    for (const next of [0xff0058e5, 0xff0058e5, 0xffd3e500, 0xffff0000, 0xffff0000, 0xff07fb5a]) {
      for (let i = 0; i < 10; i++) m.picture(0.016);
      steps.push({ dt: 0.16 });
      assert.equal(color(), next);
      assert.equal(color(peer), 0xffff0000);
    }
    assert.deepEqual(m.takeEvents(), []);
    assert.equal(m.vmGet("triggerProperty").trigger_count, 0);
  } finally {
    m.dispose();
    peer.dispose();
  }
  assertStrictPixels("stateful trigger", await compare(bytes, { machine: 0, bind: true, steps }));
}

export function verifyNestedWriteback(load) {
  const bytes = load("bidirectional_stateful_property.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    for (const player of [m, peer]) {
      player.select(0, -1, 0);
      player.picture(0.1);
      player.picture(0.1);
    }
    const check = (expected, player = m) => {
      assert.equal(player.vmGet("boundNum").number, expected);
      assert.deepEqual(player.textRunsByIds([9]), [String(expected)]);
      assert.deepEqual(player.picture().draws, player.picture().draws);
    };
    check(12);
    // Why: pointer delivery settles immediately. Advance the reference by
    // zero after each pointer event before comparing the timed update.
    for (const [x, y, immediate, after] of [
      [175, 175, 100, 100], [450, 450, 150, 150],
      [175, 175, 100, 100], [450, 450, 150, 150],
      [450, 50, 50, 60],
    ]) {
      m.pointerDown(x, y);
      m.pointerUp(x, y);
      check(immediate);
      m.picture(0.1);
      check(after);
    }
    assert.equal(m.vmGet("outerBool").boolean, true);
    for (const value of [80, 100, 120, 140, 150]) {
      m.picture(0.2);
      check(value);
    }
    for (const [t, value] of [[0.25, 75], [0.75, 125], [0, 50]]) {
      m.picture(t, true);
      check(value);
    }
    check(12, peer);
    peer.pointerDown(175, 175);
    peer.pointerUp(175, 175);
    check(100, peer);
    // Why: rebuilding the pose for a seek must not look like an edit to a
    // property that has no track in the current state.
    for (const t of [0.2, 0, 0.35]) {
      peer.picture(t, true);
      check(100, peer);
      peer.picture(0.1);
      check(100, peer);
    }
    m.resetViewModel();
    check(12);
    assert.equal(m.vmGet("outerBool").boolean, false);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

// Why: the second press writes the same labels as the first. Clear them
// between presses to tell a new notification from a stale display value.
export function verifyPressTriggers(load) {
  const m = new Movie(load("trigger_based_listeners.riv"));
  try {
    m.select(0, -1, 0);
    for (const count of [1, 2, 3]) {
      m.vmSetString("vm1/str1", "waiting");
      m.vmSetString("vm1/str2", "waiting");
      m.pointerDown(25, 25);
      assert.deepEqual(labels(m.picture(0.016)), ["waiting", "waiting"]);
      m.pointerUp(25, 25);
      assert.deepEqual(labels(m.picture(0.016)), ["changed-text-1", "changed-text-2"]);
      for (const path of ["vm1/tri1", "vm1/tri2"]) {
        assert.equal(m.vmGet(path).trigger_count, count);
      }
    }
    m.resetViewModel();
    assert.deepEqual(labels(m.picture(0)), ["Initial value", "Initial value"]);
    m.vmTrigger("vm1/tri1");
    assert.deepEqual(labels(m.picture(0.016)), ["changed-text-1", "Initial value"]);
  } finally {
    m.dispose();
  }
}

// Why: the three drawings in data_binding_test.cpp skip the advance that
// fires the triggers. Observe it too, before the listeners edit the labels.
export function verifyTransitionTriggers(load) {
  const bytes = load("state_transition_fire_trigger.riv");
  const paths = ["vm3-tr1", "propVm2/vm2-tr1", "propVm2/vm2-tr2", "propVm2/propVm1/vm1-tr1"];
  const initial = ["vm1-text", "vm2-text", "vm3-string", "vm3-str-2"];
  const exited = ["changed-from-main", "vm2-text", "updated-from-child-2", "changed-from-child-3"];
  const entered = ["changed-from-child", "child-text", "updated-from-child-2", "changed-from-child-3"];
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    const check = (dt, counts, expected, events = []) => {
      const frame = movie.picture(dt);
      assert.deepEqual(paths.map(path => movie.vmGet(path).trigger_count), counts);
      assert.deepEqual(labels(frame), expected);
      // The host reads an event in the step it fired in and is not told again.
      assert.deepEqual(movie.events().map(e => [e.artboard, e.name]), events);
      assert.deepEqual(movie.picture(), frame);
    };
    check(0, [0, 0, 0, 0], initial);
    check(0.016, [0, 0, 0, 0], initial);
    check(0.1, [0, 0, 0, 0], initial);
    // The counts are at once; the listeners wait for the next advance.
    check(1, [1, 0, 0, 1], initial, [["child3", "exitEvent"]]);
    check(0.1, [1, 0, 0, 1], exited);
    check(1, [1, 1, 1, 1], exited);
    check(0.1, [1, 1, 1, 1], entered);
    check(1, [1, 1, 1, 1], entered);
    check(0, [1, 1, 1, 1], entered);
    check(1, [1, 1, 1, 1], entered);
  } finally {
    movie.dispose();
  }
  // One long step takes every transition. Their reports still wait for the
  // next advance, which needs no time.
  const once = new Movie(bytes);
  try {
    once.select(0, -1, 0);
    assert.deepEqual(labels(once.picture(3.25)), initial);
    once.picture(0);
    const rows = labels(once.picture());
    assert.equal(rows[0], "changed-from-child");
    assert.equal(rows[1], "child-text");
  } finally {
    once.dispose();
  }
}
