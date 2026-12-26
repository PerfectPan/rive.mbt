// Ported upstream import capacity and zero-sized asset artboard assertions
// (including library_asset_test.cpp expectations for LA Rocket / SM Rocket).

import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { drawBones, drawFrame, hit } from "../../packages/host/canvas.mjs";
import { official } from "../reference.mjs";
import { makeCanvas } from "./pixels.mjs";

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

  for (const [name, count] of [["matrix", 433], ["matrix_font", 130]]) {
    const movie = new Movie(load(`layout/matrix/${name}.riv`));
    assert.equal(movie.info.boards.length, count);
    assert.equal(movie.info.boards[0].name, "SourceZero");
    assert.equal(movie.info.boards[0].width, 60);
    assert.equal(movie.info.boards[0].height, 40);
    movie.select(0);
    const first = movie.picture(0);
    assertPictureFinite(first, `${name}[0]`);
    if (name === "matrix") assert.deepEqual(movie.picture(), first);
    safeRenderAndHit(movie, first);
    if (name === "matrix") {
      movie.select(count - 1);
      const last = movie.picture(0);
      assertPictureFinite(last, `${name}[${count - 1}]`);
      assert.throws(() => movie.select(count), /artboard/);
      assert.deepEqual(movie.picture(), last);
    }
  }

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

  // The library's 0 × 0 board must be safe both when nested and played directly.
  for (const [kind, prefix, collection] of [
    ["animation", "LA", "timelines"],
    ["state_machine", "SM", "machines"],
  ]) {
    const movie = new Movie(load(`library_export_${kind}_test.riv`));
    assert.equal(movie.info.boards.length, 2);
    const [host, asset] = movie.info.boards;
    assert.equal(host.name, "My Artboard");
    assert.equal(host.width, 1920);
    assert.equal(host.height, 1080);
    assert.equal(asset.name, `${prefix} parent`);
    assert.equal(asset.width, 0);
    assert.equal(asset.height, 0);
    assert.equal(asset[collection].length, 1);
    assert.equal(asset[collection][0].name, `${prefix} Rocket`);

    movie.select(0);
    const first = movie.picture(0);
    if (kind === "animation") {
      const next = movie.picture(0.1);
      assertPictureFinite(first, "library_export_animation[0]@0");
      assertPictureFinite(next, "library_export_animation[0]@0.1");
      safeRenderAndHit(movie, next);
      movie.select(1, 0, -1);
      const picture = movie.picture(0);
      assertPictureFinite(picture, "library_export_animation[1]");
      safeRenderAndHit(movie, picture);
      assert.throws(() => movie.picture(-1), /time/);
      assert.throws(() => movie.picture(NaN, true), /seek/);
      assert.deepEqual(movie.picture(), picture);
    } else {
      assertPictureFinite(first, "library_export_sm[0]");
      safeRenderAndHit(movie, first);
      if (asset.machines[0].unsupported) movie.select(1);
      else movie.select(1, -1, 0);
      const picture = movie.picture(0);
      const next = movie.picture(0.1);
      assertPictureFinite(picture, "library_export_sm[1]@0");
      assertPictureFinite(next, "library_export_sm[1]@0.1");
      safeRenderAndHit(movie, next);
    }
  }

  {
    const movie = new Movie(load("reset_phase.riv"));
    assert.ok(movie.info.boards.length >= 3);
    const part = movie.info.boards[2];
    assert.equal(part.name, "part");
    assert.equal(part.width, 0);
    assert.equal(part.height, 0);
    assert.equal(part.timelines.length, 4);
    assert.equal(part.machines.length, 1);

    for (let i = 0; i < movie.info.boards.length; i++) {
      movie.select(i);
      const p = movie.picture(0);
      assertPictureFinite(p, `reset_phase[${i}]`);
      safeRenderAndHit(movie, p);
    }
    for (let clip = 0; clip < part.timelines.length; clip++) {
      movie.select(2, clip, -1);
      const pt = movie.picture(0.1);
      assertPictureFinite(pt, `reset_phase[2].clip${clip}`);
      safeRenderAndHit(movie, pt);
    }
    const beforeSm = movie.picture();
    if (part.machines[0].unsupported) {
      assert.throws(() => movie.select(2, -1, 0), /unsupported state machine/);
      assert.deepEqual(movie.picture(), beforeSm);
    } else {
      movie.select(2, -1, 0);
      const pm = movie.picture(0.1);
      assertPictureFinite(pm, "reset_phase[2].sm0");
      safeRenderAndHit(movie, pm);
    }
  }
}
