import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { hit } from "../packages/host/canvas.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

const validPixels = (results) => {
  for (const [i, sample] of results.entries()) {
    assert.ok(sample.mean < .12 && sample.fraction < .003, JSON.stringify({ i, ...sample }));
  }
};

test("only the visible part of a trimmed stroke receives pointer hits", () => {
  const b = new Board("Trim", 200, 100);
  const wire = b.path(0, "102644", [[0, 50], [200, 50]], 6);
  b.trim(wire, .25, .6);
  const m = new Movie(b.bytes());
  m.select();
  const picture = m.picture();
  const ctx = createCanvas(200, 100).getContext("2d"), targets = new Set([wire.id]);
  assert.equal(hit(ctx, picture, targets, 20, 50), -1);
  assert.equal(hit(ctx, picture, targets, 77, 50), wire.id);
  assert.equal(hit(ctx, picture, targets, 144, 50), -1);
});

test("trimmed cubic strokes preserve curvature through offset wrapping", async () => {
  for (
    const [closed, offset, mode] of [[false, 0, 1], [false, -.3, 1], [false, .38, 2], [true, .7, 1], [
      true,
      -.25,
      2,
    ]]
  ) {
    const b = new Board("Wave", 500, 320);
    const stroke = b.path(0, "E55111", [[12, 160], [90, 10, 180, 25, 250, 160], [
      320,
      295,
      405,
      310,
      487,
      160,
    ]], 8);
    b.records[stroke.path + 1][1][32] = Number(closed);
    const trim = b.trim(stroke, .08, .7, offset, mode);
    b.rect(0, 250, 160, 500, 320, 0, "FFFCFC");
    b.clip("Reveal", 60, [[trim, 115, [[0, .2], [60, .93]]]], 0);
    const bytes = b.bytes();
    const m = new Movie(bytes);
    m.select(0, 0);
    assert.ok(
      m.picture(.2).draws.at(-1).paints[0].paths.some((p) => p.segments.some((s) => s.length === 6)),
    );
    validPixels(
      await compare(bytes, { clip: 0, steps: [{}, { dt: .15 }, { dt: .25 }, { dt: .27 }, { dt: .33 }] }),
    );
  }
});
