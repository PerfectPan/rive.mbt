import assert from "node:assert/strict";
import { compare } from "../reference.mjs";

function near(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 0.02, `${actual} vs ${expected}`);
}

export async function verifyTrim(load) {
  // Why: the first run animates the packed trim edges. Its height changes
  // the position of every sibling in the centered column, including the
  // two-line run and the glyph drawn with a different embedded typeface.
  const bands = [
    [0, 0, 48.398, 26.862],
    [0, 0, 48.398, 26.862],
    [0, 1, 38.750, 31.686],
    [1, 1, 29.102, 36.510],
    [1, 1, 29.102, 36.510],
    [2, 1, 21.836, 40.143],
    [0, 0, 48.398, 26.862],
  ];
  const steps = bands.map(([top, bottom, height, y], i) => ({
    dt: i ? 0.16 : 0.1,
    inspect({ movie, picture }) {
      const text = picture.draws.find(d => d.id === 2).text;
      assert.equal(text.vertical_trim_top, top);
      assert.equal(text.vertical_trim_bottom, bottom);
      const siblings = [
        [2, 265.293, height],
        [12, 271.924, 62.949],
        [21, 58.926, 14.551],
        [30, 51, 37.378],
      ];
      let row = y;
      for (const [id, w, h] of siblings) {
        const box = picture.layouts.find(l => l.id === id - 1);
        near(box.width, w);
        near(box.height, h);
        near(box.y, row);
        near(picture.draws.find(d => d.id === id).transform.y, row);
        row += h + 10;
      }
      assert.deepEqual(movie.picture(), picture);
    },
  }));
  const frames = await compare(load("text_vertical_trim_test.riv"), {
    machine: 0, bind: true, embeddedFonts: true, steps,
  });
  for (const frame of frames) {
    assert.ok(frame.mean < 3 && frame.fraction < 0.065, JSON.stringify(frame));
  }
}
