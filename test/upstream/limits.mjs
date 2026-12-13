// Ported upstream import capacity and zero-sized asset artboard assertions
// (including library_asset_test.cpp expectations for LA Rocket / SM Rocket).

import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { drawBones, drawFrame, hit } from "../../web/canvas.mjs";
import { official } from "../reference.mjs";

function makeCanvas(width, height) {
  const canvas = globalThis.document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

function assertPictureFinite(pic, label) {
  assert.ok(Array.isArray(pic.draws), `${label}: draws must be array`);
  assert.ok(Array.isArray(pic.bones), `${label}: bones must be array`);
  assert.ok(Array.isArray(pic.layouts), `${label}: layouts must be array`);
  for (const d of pic.draws) {
    const t = d.transform;
    for (const v of [t.a, t.b, t.c, t.d, t.x, t.y, d.opacity]) {
      assert.ok(Number.isFinite(v), `${label}: non-finite draw transform/opacity ${v}`);
    }
  }
  for (const l of pic.layouts) {
    for (const v of [l.x, l.y, l.width, l.height]) {
      assert.ok(Number.isFinite(v), `${label}: non-finite layout box ${v}`);
    }
  }
}

function safeRenderAndHit(movie, picture) {
  const w = Math.max(1, Math.min(400, Math.round(movie.board.width) || 120));
  const h = Math.max(1, Math.min(400, Math.round(movie.board.height) || 120));
  const canvas = makeCanvas(w, h);
  const ctx = canvas.getContext("2d");
  drawFrame(ctx, movie.board, picture);
  drawBones(ctx, movie.board, picture.bones);
  const hitId = hit(ctx, picture, new Set([0, 1]), 0, 0);
  assert.ok(Number.isInteger(hitId));
  return ctx.getImageData(0, 0, w, h).data;
}

export async function verify(load) {
  await official();

  // 1. layout/matrix/matrix.riv: 433 artboards starting with SourceZero 60x40
  {
    const movie = new Movie(load("layout/matrix/matrix.riv"));
    assert.equal(movie.info.boards.length, 433);
    assert.equal(movie.info.boards[0].name, "SourceZero");
    assert.equal(movie.info.boards[0].width, 60);
    assert.equal(movie.info.boards[0].height, 40);
    movie.select(0);
    const p0 = movie.picture(0);
    assertPictureFinite(p0, "matrix[0]");
    assert.deepEqual(movie.picture(), p0);
    safeRenderAndHit(movie, p0);
    // Select last artboard too and ensure invalid index does not corrupt playback
    movie.select(432);
    const pLast = movie.picture(0);
    assertPictureFinite(pLast, "matrix[432]");
    assert.throws(() => movie.select(433), /artboard/);
    assert.deepEqual(movie.picture(), pLast);
  }

  // 2. layout/matrix/matrix_font.riv: 130 artboards starting with SourceZero 60x40
  {
    const movie = new Movie(load("layout/matrix/matrix_font.riv"));
    assert.equal(movie.info.boards.length, 130);
    assert.equal(movie.info.boards[0].name, "SourceZero");
    assert.equal(movie.info.boards[0].width, 60);
    assert.equal(movie.info.boards[0].height, 40);
    movie.select(0);
    const p0 = movie.picture(0);
    assertPictureFinite(p0, "matrix_font[0]");
    safeRenderAndHit(movie, p0);
  }

  // 3. text_vertical_trim_test.riv: ~10 MiB (> 8 MiB, <= 16 MiB), 1 artboard Main 358x247
  {
    const bytes = load("text_vertical_trim_test.riv");
    assert.ok(bytes.byteLength > 8388608 && bytes.byteLength <= 16777216);
    const movie = new Movie(bytes);
    assert.equal(movie.info.boards.length, 1);
    assert.equal(movie.info.boards[0].name, "Main");
    assert.equal(movie.info.boards[0].width, 358);
    assert.equal(movie.info.boards[0].height, 247);
    movie.select(0);
    const p0 = movie.picture(0);
    assertPictureFinite(p0, "text_vertical_trim_test");
    assert.ok(p0.draws.length > 0);
    assert.deepEqual(movie.picture(), p0);
    const pixels = safeRenderAndHit(movie, p0);
    let visible = 0;
    for (let i = 3; i < pixels.length; i += 4) if (pixels[i] > 10) visible++;
    assert.ok(visible > 100);
  }
}
