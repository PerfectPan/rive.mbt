import assert from "node:assert/strict";
import { createCanvas, GlobalFonts } from "@napi-rs/canvas";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { Movie } from "../../packages/host/runtime.mjs";
import { prepareTestFonts } from "../reference.mjs";

// Why: the official Canvas renderer can omit feathered paths without WebGL.
// Check the native paint values and the host's falloff separately.
export function verifyButton(load) {
  const m = new Movie(load("feather_render_test.riv"));
  try {
    m.select(0, -1, 0);
    assert.equal(m.board.name, "button 2");
    const ctx = createCanvas(800, 200).getContext("2d");
    for (const [dt, x, y, haloX, haloY] of [
      [0, 389.5456, 127.991, 360, 110],
      [0.125, 389.5456, 172.2411, 360, 110],
      [0.125, 656.2605, 162.7789, 650, 43],
    ]) {
      const frame = m.picture(dt);
      assert.deepEqual(m.picture(), frame);
      const [stroke, fill] = frame.draws[0].paints;
      assert.equal(stroke.width, 4);
      assert.deepEqual(stroke.feather, {
        strength: 31, offset_x: 0, offset_y: 0, inner: false, local_offset: false,
      });
      assert.deepEqual(fill.feather, {
        strength: 1, offset_x: 1, offset_y: 2, inner: true, local_offset: false,
      });
      const [u, v] = stroke.paths[0].segments[0];
      assert.ok(Math.hypot(u - x, v - y) < 0.001);
      drawFrame(ctx, m.board, frame);
      const alpha = ctx.getImageData(haloX, haloY, 1, 1).data[3];
      assert.ok(alpha > 5 && alpha < 45, `outer stroke alpha ${alpha}`);
    }
  } finally {
    m.dispose();
  }
}

async function withText(bytes, clip, inspect) {
  const m = new Movie(bytes);
  const keys = [];
  let fonts;
  try {
    m.select(0, clip, clip < 0 ? 0 : -1);
    fonts = prepareTestFonts(m, keys);
    await fonts.ready;
    assert.equal(fonts.failed.size, 0);
    assert.ok(fonts.families.size);
    const ctx = createCanvas(500, 500).getContext("2d");
    inspect(m, frame => {
      drawFrame(ctx, m.board, frame, fonts);
      return ctx.getImageData(0, 0, 500, 500).data;
    });
  } finally {
    fonts?.dispose();
    if (keys.length) GlobalFonts.removeBatch(keys);
    m.dispose();
  }
}

export function verifyBackgrounds(load) {
  return withText(load("text_background_feather_test.riv"), -1, (m, pixels) => {
    // The recording in text_test.cpp has a clipped fill, a regular fill
    // and a one-unit stroke. Sample the blue paint above the white glyphs.
    const frame = m.picture(0.032);
    const texts = frame.draws.filter(d => d.text);
    assert.equal(texts.length, 3);
    assert.deepEqual(texts.map(d => {
      const [paint] = d.text.styles[0].background.paints;
      assert.ok(paint.feather);
      return [d.id, paint.width, paint.feather.strength, paint.feather.inner];
    }), [[19, 0, 10, true], [10, 0, 10, false], [1, 1, 10, false]]);
    const image = pixels(frame);
    const blue = (x, y) => image[(500 * y + x) * 4 + 2];
    assert.equal(blue(227, 220), 40);
    assert.ok(blue(227, 222) > 90 && blue(227, 222) < 160);
    assert.ok(blue(227, 226) < blue(227, 222));
    assert.ok(blue(230, 120) > 100 && blue(230, 120) < 160);
    assert.ok(blue(230, 125) > 200);
    assert.ok(blue(190, 321) > 45 && blue(190, 321) < 80);
    assert.deepEqual(m.board.warnings, []);
  });
}

export function verifyFalloff(load) {
  return withText(load("text_feather_falloff.riv"), 0, (m, pixels) => {
    // Keep the solid glyphs as a control. The modifier erases the halo
    // in the bottom row over one second while the two control rows stay fixed.
    const halo = [];
    for (const dt of [0, 0.5, 0.5]) {
      const frame = m.picture(dt);
      const soft = pixels(frame);
      const plain = m.picture();
      for (const draw of plain.draws.filter(d => d.text)) {
        const paints = draw.text.styles[0].paints;
        assert.equal(paints.length, 2);
        assert.equal(paints[0].feather, undefined);
        assert.equal(paints[1].feather?.strength, 5);
        paints.pop();
      }
      const solid = pixels(plain);
      halo.push([177, 237, 307].map(y => {
        let total = 0;
        for (let i = (y - 10) * 500 * 4; i < (y + 36) * 500 * 4; i += 4) {
          if (solid[i] === 40 && soft[i] > 55) total++;
        }
        return total;
      }));
    }
    const [first, middle, last] = halo;
    assert.ok(first[0] > 2000 && first[1] > 1500 && first[2] > 1500);
    assert.ok(first[2] > middle[2] && middle[2] > 0);
    assert.deepEqual(last, [first[0], first[1], 0]);
  });
}
