import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const RED_TOP_BOT = 0xffac0000;
const GREEN_TOP_BOT = 0xff24ac00;
const SOLO_GREEN = 0xff00b511;
const SOLO_RED = 0xffc80000;

function indicatorColors(pic) {
  return {
    top: pic.draws.find((d) => d.id === 5)?.paints[0]?.stops[0]?.argb ?? 0,
    bot: pic.draws.find((d) => d.id === 2)?.paints[0]?.stops[0]?.argb ?? 0,
  };
}

// Upstream pointer hit-test + layout + solo assertions ported from:
// - layout_test.cpp ("layout_order_pointer_test.riv")
// - hittest_test.cpp ("hittest_collapsed_layouts.riv")
// - solo_test.cpp ("hit_test_solos.riv", "pointer_events_nested_artboards_in_solos.riv")
export async function verify(load) {
  // 1) layout_order_pointer_test.riv (layout_test.cpp:935-1009)
  // Top square (layout) and bottom square (rectangle) toggle red <-> green:
  //   frame 0:      (red,   red)
  //   (25, 25):     (green, red)   - child inside layout, outside bottom rect
  //   (60, 60):     (red,   green) - child inside layout AND inside bottom rect
  //   (150, 150):   (green, red)   - direct on layout AND inside bottom rect
  //   (300, 300):   (green, green) - child shape extends BEYOND layout bounds -> layout must NOT trigger!
  //   (450, 450):   (green, red)   - bottom rect only
  {
    const bytes = load("layout_order_pointer_test.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    assert.deepEqual(indicatorColors(m.picture(0)), { top: RED_TOP_BOT, bot: RED_TOP_BOT });

    const steps = [
      [[25, 25], { top: GREEN_TOP_BOT, bot: RED_TOP_BOT }],
      [[60, 60], { top: RED_TOP_BOT, bot: GREEN_TOP_BOT }],
      [[150, 150], { top: GREEN_TOP_BOT, bot: RED_TOP_BOT }],
      [[300, 300], { top: GREEN_TOP_BOT, bot: GREEN_TOP_BOT }],
      [[450, 450], { top: GREEN_TOP_BOT, bot: RED_TOP_BOT }],
    ];
    for (const [[x, y], expected] of steps) {
      m.pointerDown(x, y);
      m.pointerUp(x, y);
      const actual = indicatorColors(m.picture(0.1));
      assert.deepEqual(
        actual,
        expected,
        `layout_order_pointer_test after (${x},${y}): got ${JSON.stringify(actual)}`,
      );
    }
    m.dispose();
  }

  // 2) hittest_collapsed_layouts.riv (hittest_test.cpp:1481-1514)
  // Click at (250, 50) hides the text; a second click at (250, 50) must NOT hit
  // the collapsed layout and must NOT bring the text back.
  {
    const bytes = load("hittest_collapsed_layouts.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    const hasText = (pic) => pic.draws.some((d) => !!d.text);

    assert.equal(hasText(m.picture(0.016)), true, "text should be visible initially");

    m.pointerDown(250, 50);
    m.pointerUp(250, 50);
    assert.equal(hasText(m.picture(0.016)), false, "first click at (250,50) must hide text");

    m.pointerDown(250, 50);
    m.pointerUp(250, 50);
    assert.equal(hasText(m.picture(0.016)), false, "second click at (250,50) must not unhide collapsed text");
    m.dispose();
  }

  // 3) hit_test_solos.riv (solo_test.cpp:282-343)
  {
    const bytes = load("hit_test_solos.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    const hovered = () => m.picture().inputs[0];

    m.pointerMove(200, 100);
    assert.equal(hovered(), 1);
    m.pointerMove(200, 300);
    assert.equal(hovered(), 0);
    m.pointerMove(200, 400);
    assert.equal(hovered(), 0);

    m.picture(1.5);
    m.pointerMove(200, 100);
    assert.equal(hovered(), 0);
    m.pointerMove(200, 300);
    assert.equal(hovered(), 1);
    m.pointerMove(200, 400);
    assert.equal(hovered(), 0);

    m.picture(1.0);
    m.pointerMove(200, 100);
    assert.equal(hovered(), 0);
    m.pointerMove(200, 300);
    assert.equal(hovered(), 0);
    m.pointerMove(200, 400);
    assert.equal(hovered(), 1);
    m.dispose();
  }

  // 4) pointer_events_nested_artboards_in_solos.riv (solo_test.cpp:345-439)
  {
    const bytes = load("pointer_events_nested_artboards_in_solos.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    const rectColor = (pic) =>
      pic.draws.find((d) => d.id === -1 && d.paints.length > 0)?.paints[0]?.stops[0]?.argb ?? 0;

    // t=0: Active nested artboard is green.
    assert.equal(rectColor(m.picture(0)), SOLO_GREEN);
    // t=0.1: Inactive nested artboard becomes active and initializes to green.
    assert.equal(rectColor(m.picture(0.1)), SOLO_GREEN);
    // t=0.2: Active nested artboard is visible again; pointerUp(200,200) must turn ONLY Active red.
    assert.equal(rectColor(m.picture(0.1)), SOLO_GREEN);
    m.pointerUp(200, 200);
    assert.equal(rectColor(m.picture(0)), SOLO_RED, "Active nested artboard should turn red after pointerUp(200,200)");
    // t=0.3: Switch back to Inactive nested artboard -> must still be green (did not get hit while collapsed!).
    assert.equal(rectColor(m.picture(0.1)), SOLO_GREEN, "Inactive collapsed nested artboard must remain green");
    m.dispose();
  }

  // 5) hidden_hit_targets.riv ("NestedHost", hittest_test.cpp:1520-1553)
  // Hidden NestedArtboard declared over Visible must not intercept pointer hits.
  {
    const bytes = load("hidden_hit_targets.riv");
    const m = new Movie(bytes);
    const idx = m.info.boards.findIndex((b) => b.name === "NestedHost");
    assert.ok(idx >= 0, "NestedHost artboard missing");
    m.select(idx, -1, 0);
    assert.equal(m.nestedInput("HiddenOver", "Clicked"), 0);
    assert.equal(m.nestedInput("Visible", "Clicked"), 0);
    m.pointerDown(100, 100);
    m.pointerUp(100, 100);
    m.picture(0);
    assert.equal(m.nestedInput("Visible", "Clicked"), 1, "Visible nested artboard must receive click");
    assert.equal(m.nestedInput("HiddenOver", "Clicked"), 0, "Hidden nested artboard must not receive click");
    m.dispose();
  }
}
