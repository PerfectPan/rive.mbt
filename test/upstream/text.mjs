// Ported upstream runtime text assertions from rive-runtime unit tests
// (text_test.cpp and nested_text_run_test.cpp).
//
// Verification boundary:
// - Exact checks: object counts (Text / TextStyle / TextValueRun), embedded
//   FontAsset metadata & global indexing, initial/animated/overridden run text,
//   independent per-instance nested run overrides, empty-run suppression, and
//   Canvas pixel changes on text/animation updates.
// - Approximate checks: Canvas2D text rasterization uses browser/host font
//   shaping rather than HarfBuzz glyph outlines, so rendered pixels are verified
//   for non-empty output, bounding alignment and differential response rather
//   than claiming exact glyph-outline identity with the official renderer.

import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { prepareFonts } from "../../packages/host/text.mjs";
import { compare, official } from "../reference.mjs";

export async function verifyEmbeddedFonts(load) {
  // Why: a fallback face can still paint a legible word. Compare the same
  // outlines and advances as the reference, allowing for rasterization.
  for (const name of ["hello_world.riv", "text_stroke_test.riv"]) {
    const [frame] = await compare(load(name), { embeddedFonts: true });
    assert.ok(frame.mean < 1.2 && frame.fraction < 0.02, name + " " + JSON.stringify(frame));
  }
}

export async function verifyFontFit(load) {
  const update = (vm, m) => {
    vm.trigger("trigger").trigger();
    m.vmTrigger("trigger");
  };
  // Why: each trigger changes a different combination of text, box height
  // and overflow. A single seek never exercises the refit after a change.
  const steps = [{ dt: 0.1 }, ...Array.from({ length: 7 }, () => ({ dt: 0.1, update }))];
  const frames = await compare(load("fit_font_size_test.riv"), {
    machine: 0, bind: true, embeddedFonts: true, steps,
  });
  for (const [i, frame] of frames.entries()) {
    assert.ok(frame.mean < 2 && frame.fraction < 0.06, "fit step " + i + " " + JSON.stringify(frame));
  }
}

function makeCanvas(width, height) {
  const canvas = globalThis.document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

function renderPixels(movie, picture, fonts = null) {
  const w = Math.round(movie.board.width);
  const h = Math.round(movie.board.height);
  const canvas = makeCanvas(w, h);
  const ctx = canvas.getContext("2d");
  drawFrame(ctx, movie.board, picture, fonts);
  return ctx.getImageData(0, 0, w, h).data;
}

function countVisiblePixels(data) {
  let n = 0;
  for (let i = 3; i < data.length; i += 4) {
    if (data[i] > 10) n++;
  }
  return n;
}

function countDiffPixels(a, b) {
  let diff = 0;
  for (let i = 0; i < a.length; i += 4) {
    if (
      Math.abs(a[i] - b[i]) > 8 ||
      Math.abs(a[i + 1] - b[i + 1]) > 8 ||
      Math.abs(a[i + 2] - b[i + 2]) > 8 ||
      Math.abs(a[i + 3] - b[i + 3]) > 8
    ) {
      diff++;
    }
  }
  return diff;
}

function collectTextDraws(picture) {
  return picture.draws.filter((d) => d.text);
}

function flattenParagraphText(textDraw) {
  return textDraw.paragraphs
    .map((p) => p.lines.map((l) => l.segments.map((s) => s.text).join(" ")).join(" "))
    .join("\n");
}

export async function verify(load) {
  // Ensure reference canvas shim (document.createElement("canvas")) is initialized.
  await official();

  // 1. new_text.riv (text_test.cpp:30-42, 157-164)
  {
    const movie = new Movie(load("new_text.riv"));
    assert.equal(movie.info.boards.length, 1);
    const board = movie.info.boards[0];
    assert.equal(board.texts, 5);
    assert.equal(board.text_styles, 13);
    assert.equal(board.text_runs.length, 22);
    assert.equal(movie.info.fonts.length, 5);
    for (const f of movie.info.fonts) {
      assert.equal(f.embedded, true);
      assert.ok(f.byte_length > 1000);
      assert.equal(movie.fontBytes(f.index).byteLength, f.byte_length);
    }

    movie.select(0, 0, -1);
    const p0 = movie.picture(0);
    // Font payloads must never be serialized into per-frame Picture JSON.
    assert.ok(JSON.stringify(p0).length < 50000);
    assert.ok(collectTextDraws(p0).length >= 2);
    const img0 = renderPixels(movie, p0);
    assert.ok(countVisiblePixels(img0) > 100);

    // Timeline drives KeyFrameString ("ok" -> "ok!" -> "ok!!" -> "OK.") and fontSize.
    const pLate = movie.picture(0.75);
    const joined0 = collectTextDraws(p0).map((d) => flattenParagraphText(d.text)).join("|");
    const joinedLate = collectTextDraws(pLate).map((d) => flattenParagraphText(d.text)).join("|");
    assert.notEqual(joined0, joinedLate);
    const imgLate = renderPixels(movie, pLate);
    assert.ok(countDiffPixels(img0, imgLate) > 50);
  }

  // 2. hello_world.riv (text_test.cpp:166-229)
  {
    const movie = new Movie(load("hello_world.riv"));
    const board = movie.info.boards[0];
    assert.equal(board.texts, 1);
    assert.equal(board.text_styles, 1);
    assert.equal(board.text_runs.length, 1);
    assert.equal(board.text_runs[0].text, "Hello World!");

    movie.select(0);
    const p0 = movie.picture();
    const tDraws0 = collectTextDraws(p0);
    assert.equal(tDraws0.length, 1);
    assert.equal(flattenParagraphText(tDraws0[0].text), "Hello World!");
    const img0 = renderPixels(movie, p0);
    assert.ok(countVisiblePixels(img0) > 500);

    // Changing to empty string suppresses TextDraw without error.
    const runId = board.text_runs[0].id;
    assert.equal(movie.setTextRunById(runId, ""), true);
    const pEmpty = movie.picture();
    assert.equal(collectTextDraws(pEmpty).length, 0);

    // Updating to Unicode / CJK restores TextDraw and changes pixels.
    assert.equal(movie.setTextRunById(runId, "你好 Rive!"), true);
    const pUpdated = movie.picture();
    const tDrawsUp = collectTextDraws(pUpdated);
    assert.equal(tDrawsUp.length, 1);
    assert.equal(flattenParagraphText(tDrawsUp[0].text), "你好 Rive!");
    const imgUp = renderPixels(movie, pUpdated);
    assert.ok(countVisiblePixels(imgUp) > 100);
    assert.ok(countDiffPixels(img0, imgUp) > 100);
  }

  // 3. runtime_nested_text_runs.riv (nested_text_run_test.cpp:11-71)
  {
    const movie = new Movie(load("runtime_nested_text_runs.riv"));
    assert.equal(movie.info.boards.length, 3);
    assert.equal(movie.info.boards[0].name, "ArtboardA");
    assert.equal(movie.info.boards[0].machines.length, 1);

    movie.select(0, -1, 0);
    // 1-level nested paths
    assert.equal(movie.textRun("ArtboardBRun", "ArtboardB-1"), "Artboard B Run");
    assert.equal(movie.textRun("ArtboardBRun", "ArtboardB-2"), "Artboard B Run");
    // 2-level nested paths
    assert.equal(movie.textRun("ArtboardCRun", "ArtboardB-1/ArtboardC-1"), "Artboard C Run");
    assert.equal(movie.textRun("ArtboardCRun", "ArtboardB-1/ArtboardC-2"), "Artboard C Run");
    assert.equal(movie.textRun("ArtboardCRun", "ArtboardB-2/ArtboardC-1"), "Artboard C Run");
    assert.equal(movie.textRun("ArtboardCRun", "ArtboardB-2/ArtboardC-2"), "Artboard C Run");

    const imgBefore = renderPixels(movie, movie.picture());

    // Independent per-instance overrides on same-source nested artboards
    const updates = [
      ["ArtboardBRun", "ArtboardB-1", "Artboard B1 Run Updated"],
      ["ArtboardBRun", "ArtboardB-2", "Artboard B2 Run Updated"],
      ["ArtboardCRun", "ArtboardB-1/ArtboardC-1", "Artboard B1C1 Run Updated"],
      ["ArtboardCRun", "ArtboardB-1/ArtboardC-2", "Artboard B1C2 Run Updated"],
      ["ArtboardCRun", "ArtboardB-2/ArtboardC-1", "Artboard B2C1 Run Updated"],
      ["ArtboardCRun", "ArtboardB-2/ArtboardC-2", "Artboard B2C2 Run Updated"],
    ];
    for (const [runName, path, nextVal] of updates) {
      assert.equal(movie.setTextRun(runName, nextVal, path), true);
    }
    for (const [runName, path, expected] of updates) {
      assert.equal(movie.textRun(runName, path), expected);
    }
    // Invalid nested path / run name fails cleanly.
    assert.equal(movie.textRun("ArtboardCRun", "ArtboardB-1/NoSuch"), null);
    assert.equal(movie.setTextRun("NoSuchRun", "x", "ArtboardB-1"), false);

    const pAfter = movie.picture();
    const emittedTexts = new Set(collectTextDraws(pAfter).map((d) => flattenParagraphText(d.text)));
    for (const [, , expected] of updates) {
      assert.ok(emittedTexts.has(expected), `Missing emitted nested text: ${expected}`);
    }
    const imgAfter = renderPixels(movie, pAfter);
    assert.ok(countDiffPixels(imgBefore, imgAfter) > 200);
  }

  // 4. text_stroke_test.riv (Fill + Stroke on TextStylePaint)
  {
    const movie = new Movie(load("text_stroke_test.riv"));
    movie.select(0);
    const pic = movie.picture();
    const tDraws = collectTextDraws(pic);
    assert.equal(tDraws.length, 1);
    const paints = tDraws[0].text.styles[0].paints;
    assert.ok(paints.some((p) => p.width === 0), "Expected text fill paint");
    assert.ok(paints.some((p) => p.width > 0), "Expected text stroke paint");
    assert.ok(countVisiblePixels(renderPixels(movie, pic)) > 500);
  }

  // 5. double_line.riv & ellipsis.riv (multiline & ellipsis overflow)
  {
    const dbl = new Movie(load("double_line.riv"));
    dbl.select(0);
    const dblPic = dbl.picture();
    const dblTexts = collectTextDraws(dblPic);
    assert.equal(dblTexts.length, 1);
    assert.ok(countVisiblePixels(renderPixels(dbl, dblPic)) > 200);

    const ell = new Movie(load("ellipsis.riv"));
    ell.select(0);
    const ellPic = ell.picture();
    const ellTexts = collectTextDraws(ellPic);
    assert.equal(ellTexts.length, 1);
    assert.equal(ellTexts[0].text.overflow, 3);
    assert.ok(countVisiblePixels(renderPixels(ell, ellPic)) > 100);
  }

  // 6. text_language_no_assets.riv (no embedded font assets, CJK runs, graceful fallback)
  {
    const movie = new Movie(load("text_language_no_assets.riv"));
    assert.equal(movie.info.fonts.length, 0);
    const board = movie.info.boards[0];
    assert.ok(board.texts >= 4);
    assert.ok(board.text_runs.some((r) => r.text === "直"));
    assert.ok(board.text_runs.some((r) => r.text === "直骨角"));

    const fonts = prepareFonts(movie);
    assert.equal(fonts.families.size, 0);
    movie.select(0);
    const pic = movie.picture();
    assert.ok(collectTextDraws(pic).length >= 4);
    assert.ok(countVisiblePixels(renderPixels(movie, pic, fonts)) > 200);
    fonts.dispose();
  }
}
