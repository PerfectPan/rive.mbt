import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { drawFrame } from "../../web/canvas.mjs";
import { compare } from "../reference.mjs";

function count(pixels, width, top, bottom, matches) {
  let total = 0;
  for (let i = 4 * width * top; i < 4 * width * bottom; i += 4) {
    if (matches(pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])) total++;
  }
  return total;
}

const green = (r, g, b, a) => a > 200 && g > 200 && r < 40 && b < 40;
const magenta = (r, g, b, a) => a > 120 && r > 150 && b > 150 && g < 120;
const glyph = (r, g, b, a) => a > 200 && r > 80 && r < 180 && Math.abs(r - b) < 30 && g < 180;
const strikeColor = (r, g, b, a) => a > 180 && r > 180 && g < 80 && b < 80;
const underlineColor = (r, g, b, a) => a > 150 && g > 140 && r < 100;
const paints = item => item.paints.map(p => [p.width, p.stops[0].argb]);

export async function verifyBackground(load) {
  const bytes = load("text_style_background.riv");
  const peer = new Movie(bytes);
  try {
    peer.select(0);
    const inspect = ({ movie, picture, pixels, canvas, fonts }) => {
      assert.deepEqual(movie.board.warnings, []);
      assert.deepEqual(movie.picture(), picture);
      assert.deepEqual(peer.picture().draws, picture.draws);
      const [style] = picture.draws[0].text.styles;
      assert.equal(style.background.corner_radius, 8);
      assert.deepEqual(paints(style.background), [[0, 0xff00ff00], [1, 0xffff00ff]]);
      assert.deepEqual(style.decorations, []);
      const { width, height } = canvas;
      assert.ok(count(pixels, width, 0, 50, green) > 1500);
      assert.ok(count(pixels, width, 0, 50, magenta) > 80);
      assert.ok(count(pixels, width, 0, 50, glyph) > 100);

      const id = movie.board.text_runs[0].id;
      assert.ok(movie.setTextRunById(id, "Short"));
      const ctx = canvas.getContext("2d");
      drawFrame(ctx, movie.board, movie.picture(), fonts);
      const short = ctx.getImageData(0, 0, width, height).data;
      assert.ok(count(short, width, 0, 20, green) > 50);
      assert.equal(count(short, width, 20, 50, green), 0);
      assert.ok(movie.setTextRunById(id, ""));
      assert.equal(movie.picture().draws.length, 0);
      assert.deepEqual(peer.picture().draws, picture.draws);
    };
    const [frame] = await compare(bytes, { embeddedFonts: true, steps: [{ inspect }] });
    assert.ok(frame.mean < 0.35 && frame.fraction < 0.005, JSON.stringify(frame));
  } finally {
    peer.dispose();
  }
}

export async function verifyDecoration(load) {
  function inspect({ movie, picture, pixels, canvas }) {
    assert.deepEqual(movie.board.warnings, []);
    assert.deepEqual(movie.picture(), picture);
    const [style] = picture.draws[0].text.styles;
    assert.equal(style.background, undefined);
    assert.deepEqual(style.decorations.map(d => [d.kind, d.offset, d.thickness]), [[0, 1, -1], [1, 0, 2]]);
    assert.deepEqual(paints(style.decorations[0]), [[0, 0xff0000ff], [1, 0xff00ff00]]);
    assert.deepEqual(paints(style.decorations[1]), [[0, 0xffff0000]]);
    for (const y of [12, 27, 42]) {
      assert.ok(count(pixels, canvas.width, y - 6, y, strikeColor) > 40, "strike above " + y);
      assert.ok(count(pixels, canvas.width, y, y + 6, underlineColor) > 40, "underline below " + y);
    }
  }
  const [frame] = await compare(load("text_style_decoration.riv"), { embeddedFonts: true, steps: [{ inspect }] });
  assert.ok(frame.mean < 0.25 && frame.fraction < 0.004, JSON.stringify(frame));
}

export function verifyWarnings(load) {
  for (const [file, board, effect] of [
    ["text_background_feather_test.riv", 0, "Feather"],
    ["text_adornment_modifiers.riv", 0, "PaintImage"],
    ["text_style_global_decoration.riv", 1, "DashPath"],
  ]) {
    const m = new Movie(load(file));
    try {
      m.select(board);
      assert.ok(m.board.warnings.includes(effect), file);
      assert.ok(!m.board.warnings.includes("TextStyleBackground"), file);
      if (!board) assert.ok(!m.board.warnings.includes("TextStyleDecoration"), file);
      if (effect === "Feather") {
        const texts = m.picture().draws.filter(d => d.text);
        assert.equal(texts.length, 3);
        assert.ok(texts.every(d => d.text.styles[0].background));
      }
    } finally {
      m.dispose();
    }
  }
}
