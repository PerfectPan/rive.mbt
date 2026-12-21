import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";

function validPixels(results, label) {
  for (const [i, s] of results.entries()) {
    assert.ok(
      s.mean < 0.12 && s.fraction < 0.003,
      `${label} frame ${i}: ${JSON.stringify(s)}`,
    );
  }
}

// Upstream behavioral assertions ported from rive-runtime:
// - draw_order_test.cpp (draw_rule_cycle.riv, draw_target_missing_drawable.riv, bullet_man.riv)
// - clip_test.cpp (circle_clips.riv, artboardclipping.riv, clipping_and_draw_order.riv, animated_clipping.riv)
// - dash_test.cpp & path_test.cpp (stacked_path_effects.riv, fill_trim_path.riv)
export async function verify(load) {
  // 1) draw_rule_cycle.riv: animated draw rules with cycle protection match official pixels
  {
    const bytes = load("draw_rule_cycle.riv");
    const m = new Movie(bytes);
    assert.ok(!m.info.boards[0].warnings.includes("DrawRules"));
    assert.ok(!m.info.boards[0].warnings.includes("DrawTarget"));
    m.dispose();
    const steps = Array.from({ length: 10 }, (_, i) => ({ dt: i === 0 ? 0 : 0.25 }));
    validPixels(await compare(bytes, { clip: 0, steps }), "draw_rule_cycle.riv");
  }

  // 2) draw_target_missing_drawable.riv: invalid targets dropped safely, matches official pixels
  {
    const bytes = load("draw_target_missing_drawable.riv");
    const m = new Movie(bytes);
    assert.ok(!m.info.boards[0].warnings.includes("DrawRules"));
    assert.ok(!m.info.boards[0].warnings.includes("DrawTarget"));
    m.dispose();
    const steps = Array.from({ length: 6 }, (_, i) => ({ dt: i === 0 ? 0 : 0.35 }));
    validPixels(
      await compare(bytes, { clip: 0, steps }),
      "draw_target_missing_drawable.riv",
    );
  }

  // 3) bullet_man.riv: chained DrawRules/DrawTarget dependency graph loads without DrawRules/DrawTarget warnings
  {
    const bytes = load("bullet_man.riv");
    const m = new Movie(bytes);
    const idx = m.info.boards.findIndex((b) => b.name === "Bullet Man");
    assert.ok(idx >= 0, "Bullet Man artboard missing");
    assert.ok(!m.info.boards[idx].warnings.includes("DrawRules"));
    assert.ok(!m.info.boards[idx].warnings.includes("DrawTarget"));
    m.select(idx, 0, -1);
    const p0 = m.picture(0);
    assert.ok(p0.draws.length > 5);
    m.dispose();
  }

  // 4) circle_clips.riv & artboardclipping.riv: multi-mask clipping and artboard origin clipping
  {
    const circleBytes = load("circle_clips.riv");
    const m = new Movie(circleBytes);
    m.select(0, 0, -1);
    const pic = m.picture(0);
    assert.ok(
      pic.draws.some((d) => d.masks.length === 2),
      "expected TopEllipse to carry 2 clipping masks",
    );
    m.dispose();
    validPixels(
      await compare(circleBytes, { clip: 0, steps: [{}, { dt: 0.2 }, { dt: 0.3 }] }),
      "circle_clips.riv",
    );

    const abBytes = load("artboardclipping.riv");
    for (let board = 0; board < 4; board++) {
      validPixels(
        await compare(abBytes, { board, steps: [{}] }),
        `artboardclipping.riv board ${board}`,
      );
    }
  }

  // 5) clipping_and_draw_order.riv: GroupClip + DrawRules applied even when reordered out of hierarchy
  {
    const bytes = load("clipping_and_draw_order.riv");
    const m = new Movie(bytes);
    const b0 = m.info.boards[0];
    assert.ok(!b0.warnings.includes("GroupClip"), `unexpected GroupClip warning: ${b0.warnings}`);
    assert.ok(!b0.warnings.includes("DrawRules"), `unexpected DrawRules warning: ${b0.warnings}`);
    assert.ok(!b0.warnings.includes("DrawTarget"), `unexpected DrawTarget warning: ${b0.warnings}`);
    m.select(0, -1, 0);
    const p0 = m.picture(0);
    const p1 = m.picture(0.32);
    assert.ok(p0.draws.some((d) => d.masks.length > 0), "expected reordered drawables to inherit ancestor masks");
    assert.ok(p1.draws.some((d) => d.masks.length > 0), "expected animated masks to remain attached");
    m.dispose();
  }

  // 6) animated_clipping.riv (main-nodes): ancestor node clipping toggles across timeline without GroupClip warning
  {
    const bytes = load("animated_clipping.riv");
    const m = new Movie(bytes);
    const idx = m.info.boards.findIndex((b) => b.name === "main-nodes");
    assert.ok(idx >= 0, "main-nodes artboard missing");
    assert.ok(!m.info.boards[idx].warnings.includes("GroupClip"));
    m.select(idx, -1, 0);
    const counts = [0, 0.5, 0.75, 1.0].map((t) =>
      m.picture(t, true).draws.reduce((max, d) => Math.max(max, d.masks.length), 0)
    );
    assert.deepEqual(counts, [2, 1, 0, 2]);
    m.dispose();
  }

  // 7) stacked_path_effects.riv: DashPath + Dash + TrimPath match official pixels across animation
  {
    const bytes = load("stacked_path_effects.riv");
    const m = new Movie(bytes);
    assert.ok(!m.info.boards[0].warnings.includes("DashPath"));
    assert.ok(!m.info.boards[0].warnings.includes("Dash"));
    m.dispose();
    const steps = [{}, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.32 }, { dt: 0.28 }];
    validPixels(
      await compare(bytes, { machine: 0, steps }),
      "stacked_path_effects.riv",
    );
  }

  // 8) fill_trim_path.riv: TrimPath on Fill matches official pixels across animation
  {
    const bytes = load("fill_trim_path.riv");
    const steps = [{}, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.32 }, { dt: 0.28 }];
    validPixels(
      await compare(bytes, { machine: 0, steps }),
      "fill_trim_path.riv",
    );
  }
}

// "Nested artboard needs advance" in nested_artboard_test.cpp. The child
// scales its ellipse along two axes while the stroke stays eight units wide.
export async function verifyWorldStroke(load) {
  const bytes = load("nested_needs_advance.riv");
  const steps = [{ dt: 0.1 }, ...Array(120).fill({ dt: 0.016 })];
  validPixels(await compare(bytes, { machine: 0, steps }), "nested world stroke");
}
