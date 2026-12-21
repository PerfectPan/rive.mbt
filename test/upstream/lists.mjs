import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const gray = 0xff747474, red = 0xffb20000, blue = 0xff2b00b2;

function listColor(frame) {
  // Why: several nested machines change color independently. The list
  // indicator is the shape at (150, 134.5) in the host at (953, 441.5).
  const indicator = frame.draws.find(d =>
    Math.abs(d.transform.x - 1103) < 1 && Math.abs(d.transform.y - 576) < 1
  );
  assert.ok(indicator);
  return indicator.paints[0].stops[0].argb >>> 0;
}

export function verifyLists(load) {
  const bytes = load("transition_self_comparator_test.riv");
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    peer.select(0, -1, 0);
    assert.equal(listColor(m.picture(0.1)), gray);
    assert.equal(listColor(peer.picture(0.1)), gray);
    assert.equal(m.vmListLength("lis"), 0);
    assert.ok(m.vmListInsert("lis", 0, "child"));
    assert.ok(m.vmListInsert("lis", 1, "child"));
    assert.equal(m.vmListLength("lis"), 2);
    assert.equal(listColor(m.picture(0)), red);
    assert.equal(listColor(m.picture()), red);
    assert.equal(listColor(m.picture(0)), red);
    assert.equal(peer.vmListLength("lis"), 0);
    assert.equal(listColor(peer.picture(0)), gray);
    for (const [method, args, changed, size, color] of [
      ["vmListInsert", [2, "child"], true, 3, blue],
      ["vmListInsert", [0, "child"], true, 4, red],
      ["vmListInsert", [10, "child"], false, 4, red],
      ["vmListInsert", [-1, "child"], false, 4, red],
      ["vmListSwap", [0, 1], true, 4, blue],
      ["vmListSwap", [0, 4], false, 4, blue],
      ["vmListSwap", [-1, 0], false, 4, blue],
      ["vmListRemove", [0], true, 3, red],
      ["vmListRemove", [10], false, 3, red],
      ["vmListRemove", [-1], false, 3, red],
    ]) {
      assert.equal(m[method]("lis", ...args), changed, method);
      assert.equal(m.vmListLength("lis"), size);
      assert.equal(listColor(m.picture(0)), color);
    }
    m.resetViewModel();
    assert.equal(m.vmListLength("lis"), 0);
    assert.equal(listColor(m.picture(0)), red);
    assert.ok(m.vmListInsert("lis", 0, "child"));
    assert.equal(listColor(m.picture(0)), blue);
    peer.select(2, -1, 0);
    assert.deepEqual(peer.picture(0).clips, [2]);
  } finally {
    m.dispose();
    peer.dispose();
  }

  const menu = new Movie(load("semantic/data_binding_lists.riv"));
  try {
    menu.select(0, -1, 0);
    function rows(expected) {
      assert.equal(menu.vmListLength("menu"), expected.length);
      for (const [i, name] of expected.entries()) {
        assert.equal(menu.vmGet(`menu/${i}/label`).text, name);
        assert.equal(menu.vmGet(`menu/${i}/List Index`).number, i);
      }
    }
    rows(["War of the Stars", "Scufflestar Galactica", "Galaxy Hike", "Dino Planet"]);
    assert.deepEqual(menu.vmProperties("menu/0").map(p => p.name),
      ["List Index", "hoverColor", "isHovered", "label", "fontIcon"]);
    assert.equal(menu.vmGet("menu/0"), null);
    for (const path of ["menu", "menu/99", "menu/01", "menu/-1", "menu/4294967296"]) {
      assert.deepEqual(menu.vmProperties(path), []);
    }
    menu.vmSetString("menu/0/label", "Star Saga");
    menu.vmSetString("menu/2/label", "Shared Hike");
    assert.equal(menu.vmGet("property of listItem/label").text, "Shared Hike");
    assert.ok(menu.vmListSwap("menu", 0, 2));
    rows(["Shared Hike", "Scufflestar Galactica", "Star Saga", "Dino Planet"]);
    assert.ok(menu.vmListRemove("menu", 0));
    rows(["Scufflestar Galactica", "Star Saga", "Dino Planet"]);
    assert.equal(menu.vmGet("property of listItem/label").text, "Shared Hike");
    assert.ok(menu.vmListInsert("menu", 1, "listItem", "sw"));
    rows(["Scufflestar Galactica", "War of the Stars", "Star Saga", "Dino Planet"]);
  } finally {
    menu.dispose();
  }

  const forest = new Movie(load("recursive_lists.riv"));
  try {
    forest.select(forest.info.boards.findIndex(b => b.name === "Forest"), -1, 0);
    assert.equal(forest.vmListLength("roots"), 1);
    assert.equal(forest.vmListLength("roots/0/children"), 2);
    assert.equal(forest.vmListLength("roots/0/children/0/children"), 1);
    assert.equal(forest.vmListLength("roots/0/children/1/children"), 0);
  } finally {
    forest.dispose();
  }
}
