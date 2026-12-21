import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";

function scene(bytes, check) {
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    m.picture(0);
    check(m);
  } finally {
    m.dispose();
  }
}

function box(m, name) {
  const found = m.picture().layouts.find(l => (typeof name === "number" ? l.id : l.name) === name);
  assert.ok(found, `Missing layout box ${name}`);
  return found;
}

function near(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 0.05, `expected ${expected}, got ${actual}`);
}

export function verifyMovement(load) {
  for (const [file, axis] of [["vertical", "y"], ["horizontal", "x"]]) {
    const bytes = load(`layout/layout_scroll_${file}.riv`);
    scene(bytes, m => {
      assert.deepEqual(m.board.warnings, []);
      const wheel = d => axis === "y" ? m.scroll(50, 250, 0, d) : m.scroll(250, 200, d, 0);
      assert.equal(wheel(50), false);
      assert.equal(wheel(0), false);
      assert.equal(m.scroll(-500, -500, -50, -50), false);
      assert.equal(m.scroll(50, 250, NaN, -50), false);
      assert.equal(m.scroll(50, 250, -50, Infinity), false);
      assert.equal(m.scroll(undefined, 250, -50, -50), false);
      assert.equal(m.scroll(250, 250, axis === "y" ? -50 : 0, axis === "x" ? -50 : 0), false);
      near(box(m, "Item 1")[axis], 10);
      assert.ok(wheel(-50));
      near(box(m, "Item 1")[axis], -40);
      assert.ok(wheel(-70));
      near(box(m, "Content")[axis], 10);
      near(box(m, "Item 1")[axis], -110);
      near(box(m, "Item 2")[axis], 0);
      assert.deepEqual(m.picture().layouts, m.picture().layouts);
      scene(bytes, peer => near(box(peer, "Item 1")[axis], 10));
      assert.ok(wheel(-1000));
      near(box(m, "Item 1")[axis], -600);
      near(box(m, "Item 10")[axis], 390);
      m.picture(0.2);
      assert.equal(wheel(-50), false);
      assert.ok(wheel(35));
      near(box(m, "Item 1")[axis], -565);
      m.pointerDown(100, 250);
      const point = axis === "y" ? [100, 375] : [225, 250];
      assert.ok(m.pointerMove(...point));
      m.pointerUp(...point);
      near(box(m, "Item 1")[axis], -440);
      near(box(m, "Content")[axis], 10);
    });
  }

  const nested = load("layout/scroll_nested.riv");
  scene(nested, m => {
    assert.ok(m.scroll(60, 271, -100, -9));
    near(box(m, "Row 1").y, 9);
    near(box(m, "Card 1").x, 26);
  });
  scene(nested, m => {
    assert.ok(m.scroll(60, 271, -100, 0));
    near(box(m, "Card 1").x, -74);
    near(box(m, "Row 1").y, 18);
    m.picture(0.25);
    assert.ok(m.scroll(60, 271, 0, -200));
    near(box(m, "Strip Viewport").y, 52);
    near(box(m, "Card 1").y, 60);
    m.picture(0.25);
    assert.equal(m.scroll(60, 271, -80, 0), false);
    assert.ok(m.scroll(60, 100, -600, 0));
    near(box(m, "Card 1").x, -622);
    // Why: the strip owns the ongoing gesture even at its edge. Only a
    // new gesture after idle may pass the vertical delta to the parent.
    assert.ok(m.scroll(60, 100, -100, -50));
    near(box(m, "Strip Viewport").y, 52);
    m.picture(0.25);
    assert.ok(m.scroll(60, 100, 0, -50));
    near(box(m, "Strip Viewport").y, 2);
  });
}

export function verifyHitTargets(load) {
  scene(load("scroll_threshold.riv"), m => {
    function drag(from, to) {
      m.pointerDown(250, from);
      m.pointerMove(250, to);
      m.pointerUp(250, to);
      m.picture(0);
      return m.vmGet("selected").boolean;
    }
    assert.equal(m.vmGet("selected").boolean, false);
    assert.equal(drag(70, 40), true);
    assert.equal(drag(70, 10), true);
    near(box(m, 6).y, -60);
    assert.ok(m.scroll(250, 250, 0, -100));
    assert.equal(drag(20, 20), true);
    assert.ok(m.scroll(250, 250, 0, 120));
    assert.equal(drag(30, 30), false);
  });
  scene(load("scroll_test.riv"), m => {
    const item = (min, max) => m.picture().layouts.find(l => l.x > min && l.x < max).y;
    const before = [item(40, 60), item(260, 330)];
    assert.ok(m.scroll(280, 300, 0, -120));
    near(item(40, 60), before[0]);
    near(item(260, 330), before[1] - 120);
  });
  scene(load("interactive_scrolling.riv"), m => {
    assert.equal(m.vmGet("isInteractive").boolean, false);
    assert.equal(m.scroll(250, 250, 0, -100), false);
    m.pointerDown(250, 300);
    m.pointerMove(250, 150);
    m.pointerUp(250, 150);
    near(box(m, 5).y, 0);
    m.vmSetBoolean("isInteractive", true);
    m.picture(0);
    assert.ok(m.scroll(250, 250, 0, -100));
    near(box(m, 5).y, -100);
  });
}

export function verifyPhysics(load) {
  function settle(m) {
    for (let i = 0; i < 15; i++) m.picture(0.1);
  }
  scene(load("layout/layout_scroll_drag_multiplier.riv"), m => {
    assert.ok(m.scroll(250, 250, 0, -100));
    near(box(m, "Layout 2").y, -170);
    m.picture(0.2);
    near(box(m, "Layout 2").y, -180);
    m.pointerDown(250, 250);
    assert.ok(m.pointerMove(250, 150));
    near(box(m, "Layout 2").y, -380);
    m.pointerUp(250, 150);
    near(box(m, "Layout 2").y, -380);
    settle(m);
    near(box(m, "Layout 2").y, -390);
  });
  const padded = load("layout/layout_scroll_snap_padding.riv");
  scene(padded, m => {
    assert.ok(m.scroll(250, 250, 0, -125));
    near(box(m, "Layout 2").y, -95);
    settle(m);
    near(box(m, "Layout 2").y, -180);
    assert.ok(m.scroll(250, 250, 0, -990));
    settle(m);
    near(box(m, "Layout 2").y, -1210);
  });
  scene(padded, m => {
    assert.ok(m.scroll(250, 200, 0, -1100));
    m.picture(0.23);
    near(box(m, "Layout 2").y, -1020);
  });

  const velocity = load("layout/scroll_velocity.riv");
  scene(velocity, m => {
    const thumb = box(m, 40);
    assert.deepEqual([thumb.x, thumb.y, thumb.width], [455, 5, 40]);
    near(thumb.height, 490 * 490 / 1680);
    assert.ok(m.scroll(250, 250, 0, -100));
    near(box(m, 40).y, 33.9236);
    near(box(m, 40).height, thumb.height);
    m.pointerDown(475, 50);
    m.picture(0.05);
    assert.ok(m.pointerMove(475, 140));
    const dragged = box(m, "Layout 2").y;
    assert.ok(dragged < -350);
    m.pointerUp(475, 140);
    m.picture(0.1);
    near(box(m, "Layout 2").y, dragged);
    near(m.vmGet("scrollVelocity").number, 0);
    scene(velocity, peer => {
      near(box(peer, 40).y, 5);
      assert.ok(peer.pointerDown(475, 300));
      peer.pointerUp(475, 300);
      assert.ok(box(peer, "Layout 2").y < -500);
    });
  });
  // Why: velocity depends on the time between pointer events. These stamps
  // use the pinned C++ runtime in deterministic mode, in seconds.
  scene(velocity, m => {
    m.pointerDown(250, 250);
    m.picture(0.1);
    m.pointerMove(250, 150);
    m.picture(0.1);
    near(m.vmGet("scrollVelocity").number, -1000);
    m.pointerUp(250, 150);
    m.picture(0);
    settle(m);
    near(box(m, "Layout 2").y, -93.072);
    near(m.vmGet("scrollVelocity").number, 0);
    m.pointerDown(250, 250);
    m.picture(0.1);
    m.pointerMove(250, 200);
    m.picture(0.1);
    near(m.vmGet("scrollVelocity").number, -500);
    m.picture(0.1);
    near(m.vmGet("scrollVelocity").number, 0);
    m.pointerUp(250, 200);
  });
  scene(load("layout/layout_scroll_vertical.riv"), m => {
    m.pointerDown(250, 260);
    m.picture(0.025);
    m.pointerMove(250, 465);
    const y = box(m, "Item 1").y;
    assert.ok(y > 10 && y < 60);
    m.pointerUp(250, 465);
    m.picture(0);
    assert.deepEqual(m.picture().layouts, m.picture().layouts);
    for (let i = 0; i < 6; i++) m.picture(1 / 60);
    near(box(m, "Item 1").y, 23.564);
    for (let i = 0; i < 60; i++) m.picture(1 / 60);
    near(box(m, "Item 1").y, 10);
    m.pointerDown(250, 260);
    m.picture(0.025);
    m.pointerMove(250, 400);
    m.pointerExit(-1, -1);
    for (let i = 0; i < 3; i++) m.picture(86400);
    near(box(m, "Item 1").y, 10);
  });
}

export async function verifyPixels(load) {
  for (const [file, dx, dy] of [
    ["layout_scroll_vertical", 0, -75], ["layout_scroll_horizontal", -75, 0],
    ["scroll_nested", 0, -100], ["layout_scroll_snap_padding", 0, -125],
    ["layout_scroll_drag_multiplier", 0, -100],
  ]) {
    const samples = await compare(load(`layout/${file}.riv`), {
      machine: 0,
      steps: [{ dt: 0 }, { dt: 0, update(_, movie, sm) {
        const hit = sm.pointerScroll(250, 250, dx, dy, 1, false, 0, 0);
        assert.notEqual(hit, 0, file);
        assert.equal(movie.scroll(250, 250, dx, dy), true, file);
      } }, { dt: 0.25 }],
    });
    for (const { mean, fraction } of samples) assert.ok(mean < 0.12 && fraction < 0.003, `${file}: ${mean}, ${fraction}`);
  }
}
