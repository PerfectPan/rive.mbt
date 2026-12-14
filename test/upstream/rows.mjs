import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

function scene(bytes, check, board = 0) {
  const movie = new Movie(bytes);
  try {
    movie.select(board, -1, 0);
    check(movie, movie.picture(0));
  } finally {
    movie.dispose();
  }
}

const labels = frame => frame.draws.filter(d => d.text).map(d => d.text.paragraphs
  .flatMap(p => p.lines).flatMap(l => l.segments).map(s => s.text).join(""));
const buttons = frame => frame.layouts.filter(b => b.name === "Button");
const content = frame => frame.layouts.find(b => b.name === "ScrollContent");

export function verifyRows(load) {
  const bytes = load("component_list_1.riv");
  const names = ["ONE", "TWO", "THREE", "THREE", "THREE", "THREE", "TWO", "ONE"];
  scene(bytes, (m, frame) => {
    assert.deepEqual(m.board.warnings, []);
    assert.deepEqual([content(frame).width, content(frame).height], [460, 470]);
    assert.deepEqual(buttons(frame).map(b => [b.x, b.y, b.width, b.height]),
      names.map((_, i) => [0, i * 60, 200, 50]));
    assert.deepEqual(labels(frame), names);
    assert.deepEqual(m.picture().layouts, frame.layouts);

    // Why: the first and last row refer to one model instance. Their hover
    // state belongs to the two placements and must follow them through a swap.
    const color = (p, y) => p.draws.find(d => d.id === -1 && !d.text &&
      Math.abs(d.transform.y - y) < 0.01 && d.paints.length).paints[0].stops[0].argb;
    const settled = m.picture(0.25);
    const idle = color(settled, 0);
    assert.equal(color(settled, 420), idle);
    m.pointerMove(100, 30);
    const hovered = m.picture(0.25);
    const active = color(hovered, 0);
    assert.notEqual(active, idle);
    assert.equal(color(hovered, 420), idle);
    assert.ok(m.vmListSwap("Buttons", 0, 7));
    const moved = m.picture(0);
    assert.deepEqual([color(moved, 0), color(moved, 420)], [idle, active]);

    assert.ok(m.vmListSwap("Buttons", 0, 1));
    assert.deepEqual(labels(m.picture(0)), ["TWO", "ONE", ...names.slice(2)]);
    assert.ok(m.vmListRemove("Buttons", 0));
    assert.equal(content(m.picture(0)).height, 410);
    assert.equal(buttons(m.picture()).length, 7);
    assert.ok(m.vmListInsert("Buttons", 0, "ItemVM", "Instance 1"));
    assert.equal(buttons(m.picture(0)).length, 8);
    assert.ok(m.scroll(100, 100, 0, -50));
    assert.deepEqual(buttons(m.picture()).map(b => b.y), names.map((_, i) => i * 60 - 50));
    for (let i = 0; i < names.length; i++) assert.ok(m.vmListRemove("Buttons", 0));
    assert.equal(buttons(m.picture(0)).length, 0);
    scene(bytes, (_, peer) => assert.deepEqual(labels(peer), names));
    m.resetViewModel();
    assert.deepEqual(labels(m.picture(0)), names);
  });

  scene(load("component_list_2.riv"), (m, frame) => {
    assert.deepEqual(m.board.warnings, []);
    assert.deepEqual(labels(frame), Array.from({ length: 12 }, (_, i) => String(i)));
    for (const [i, d] of frame.draws.filter(d => d.text).entries()) {
      assert.ok(Math.abs(d.transform.x - 35.5 - i % 4 * 110) < 0.5);
      assert.ok(Math.abs(d.transform.y - 77.5 - Math.floor(i / 4) * 110) < 0.5);
    }
    // Why: retaining all removed instances would exhaust the model store.
    function resize(n) {
      m.vmSetNumber("ItemCount", n);
      return labels(m.picture(0)).length;
    }
    for (let i = 0; i < 50; i++) {
      assert.equal(resize(0), 0);
      assert.equal(resize(12), 12);
    }
    assert.equal(resize(-5), 0);
    const bounded = resize(1e20);
    assert.ok(bounded > 0 && bounded <= 512);
    assert.equal(resize(4), 4);
  });
}

function click(m, x, y) {
  m.pointerMove(x, y);
  m.pointerDown(x, y);
  m.pointerUp(x, y);
  return m.picture(0.1);
}

export function verifyRowHits(load) {
  scene(load("component_list_row_click.riv"), m => {
    const clicked = () => m.vmGet("rows/0/clicked").boolean;
    assert.equal(clicked(), false);
    click(m, 100, 20);
    assert.equal(clicked(), true);
    m.pointerDown(100, 20);
    m.picture(0.016);
    assert.ok(m.vmListRemove("rows", 0));
    assert.ok(m.vmListInsert("rows", 0, "Row"));
    m.picture(0.016);
    assert.equal(clicked(), false);
    m.pointerUp(100, 20);
    m.picture(0.016);
    assert.equal(clicked(), false);
    click(m, 100, 20);
    assert.equal(clicked(), true);
  });

  scene(load("component_list_hit_order.riv"), m => {
    const red = 0xffff0000, blue = 0xff0b00ff;
    const strokes = p => p.draws.filter(d => d.id === -1 && d.paints.length >= 2)
      .map(d => d.paints[1].stops[0].argb >>> 0);
    assert.deepEqual(strokes(m.picture(0.1)), [red, red, red]);
    assert.deepEqual(strokes(click(m, 175, 50)), [red, blue, red]);
    assert.deepEqual(strokes(click(m, 325, 50)), [red, blue, blue]);
    assert.deepEqual(strokes(click(m, 100, 50)), [blue, blue, blue]);
  });

  scene(load("component_list_grouped.riv"), (m, p) => {
    const centers = p.draws.filter(d => d.id === -1).map(d => [d.transform.x, d.transform.y]);
    assert.deepEqual(centers, [[300, 300], [350, 300], [400, 300]]);
    m.pointerMove(350, 300);
    m.picture(0);
    assert.deepEqual([0, 1, 2].map(i => m.vmGet(`List property/${i}/Hover`).boolean),
      [false, true, false]);
  });
}

export function verifyRowMapping(load) {
  scene(load("component_list_default_state_machine.riv"), (_, p) => {
    assert.ok(Math.abs(p.draws[0].paths[0].segments[1][0] - 150) < 0.5);
  });
  scene(load("component_list_rtl_host.riv"), (_, frame) => {
    const x = name => frame.layouts.find(l => l.name === name).x;
    assert.deepEqual([x("A"), x("B")], [390, 340]);
  });
  scene(load("artboard_list_map_rules.riv"), (_, frame) => {
    const rows = frame.draws.filter(d => d.id === -1);
    assert.equal(rows.length, 6);
    const ys = x => rows.filter(d => Math.abs(d.transform.x - x) < 0.5).map(d => d.transform.y);
    assert.deepEqual(ys(0), [0, 84, 199]);
    assert.deepEqual(ys(250), [0, 110, 225]);
  });
  scene(load("recursive_lists.riv"), m => {
    for (const name of ["Feed", "Chain", "Forest", "Shelf", "Album", "Wall", "Deep"]) {
      const index = m.info.boards.findIndex(b => b.name === name);
      assert.ok(index >= 0, name);
      m.select(index, -1, 0);
      const p = m.picture(0);
      assert.deepEqual(m.picture().layouts, p.layouts);
      assert.ok(p.draws.every(d => Number.isFinite(d.transform.y)));
    }
  });
  for (const [file, warnings] of [
    ["component_list_virtualized", ["ScrollConstraint", "ArtboardComponentList"]],
    ["artboard_list_overrides", ["ArtboardComponentListOverride", "ArtboardComponentList"]],
    ["component_list_follow_path", ["ListFollowPathConstraint", "ArtboardComponentList"]],
  ]) {
    scene(load(file + ".riv"), m => {
      for (const warning of warnings) assert.ok(m.board.warnings.includes(warning), file + ": " + warning);
    });
  }
}

export function verifyRowFocus(load) {
  scene(load("focus_traversal_test.riv"), m => {
    const bounds = y => assert.deepEqual(m.focusBounds(), [20, y, 480, y + 115]);
    for (const y of [20, 135, 250, 365]) {
      assert.ok(m.focusNext());
      bounds(y);
    }
    assert.ok(m.vmListSwap("layoutChildren", 0, 2));
    m.picture(0);
    bounds(135);
    assert.ok(m.vmListRemove("layoutChildren", 0));
    m.picture(0);
    assert.equal(m.hasFocus(), false);
    assert.equal(m.focusBounds(), null);
  });
  scene(load("keyboard_listener.riv"), m => {
    assert.ok(m.focusNext());
    m.picture(0.016);
    assert.deepEqual(m.focusBounds(), [0, 0, 100, 50]);
    assert.equal(m.vmGet("keyCount").number, 0);
    for (const [key, mod, down, repeat, handled, count] of [
      [65, 0, true, false, true, 1], [65, 0, true, true, false, 1],
      [65, 0, false, false, true, 2], [66, 0, false, false, true, 3],
      [66, 0, true, true, true, 4], [68, 9, true, false, true, 5],
      [67, 1, true, false, true, 6],
    ]) {
      assert.equal(m.keyInput(key, mod, down, repeat), handled);
      m.picture(0.016);
      assert.equal(m.vmGet("keyCount").number, count);
    }
  }, 2);
}

export function verifyRowSemantics(load) {
  scene(load("semantic/nested_collapse.riv"), m => {
    const nodes = m.semanticNodes();
    assert.equal(nodes.length, 18);
    const outer = nodes.find(n => n.label === "Outer");
    const rows = () => m.semanticNodes().filter(n => ["Row one", "Row two"].includes(n.label));
    assert.deepEqual(rows().map(n => n.parent_key), [outer.key, outer.key]);
    m.select(1, -1, 0);
    m.picture(0);
    assert.equal(m.semanticNodes().length, 16);
    assert.equal(new Set(rows().map(n => n.key)).size, 2);
    m.vmSetBoolean("listShown", false);
    m.picture(0.016);
    assert.deepEqual(rows(), []);
  });

  scene(load("semantic/data_binding_lists.riv"), m => {
    m.picture(0.3);
    const item = name => m.semanticNodes().find(n => n.label === name);
    const names = ["War of the Stars", "Scufflestar Galactica", "Galaxy Hike", "Dino Planet"];
    const keys = names.map(n => item(n).key);
    const toggle = item("Select a fandom");
    assert.equal(new Set(keys).size, 4);
    m.vmSetString("menu/0/label", "Star Saga");
    m.picture(0);
    assert.equal(item("Star Saga").key, keys[0]);
    for (const open of [false, true]) {
      assert.ok(m.semanticAction(toggle.key, "tap"));
      m.picture(0.3);
      assert.equal(Boolean(item("Star Saga")), open);
      assert.equal(Boolean(item(names[3])), open);
    }
    assert.ok(m.vmListSwap("menu", 0, 3));
    m.picture(0);
    assert.ok(item("Star Saga").y > item(names[3]).y);
    assert.equal(item("Star Saga").key, keys[0]);
    assert.ok(m.vmListRemove("menu", 3));
    m.picture(0);
    assert.ok(!m.semanticNodes().some(n => n.key === keys[0]));
    m.resetViewModel();
    m.picture(0.3);
    assert.notEqual(item(names[0]).key, keys[0]);
  });
}

export async function verifyRowPixels(load) {
  for (const file of ["component_list_hit_order", "component_list_row_click", "component_list_grouped",
    "component_list_default_state_machine", "artboard_list_map_rules", "semantic/nested_collapse"]) {
    const steps = [{ dt: 0 }, { dt: 0.016 }, { dt: 0.16 }];
    if (file === "component_list_hit_order" || file === "component_list_row_click") {
      const [x, y] = file.endsWith("_order") ? [175, 50] : [100, 20];
      steps.push({ dt: 0.1, update(_, m, sm) {
        sm.pointerMove(x, y, 0);
        sm.pointerDown(x, y, 0);
        sm.pointerUp(x, y, 0);
        m.pointerMove(x, y);
        m.pointerDown(x, y);
        m.pointerUp(x, y);
      } });
    }
    assertStrictPixels(file, await compare(load(file + ".riv"), { machine: 0, bind: true, steps }));
  }
}
