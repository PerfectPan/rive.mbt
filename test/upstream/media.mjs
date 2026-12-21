import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { compare, official } from "../reference.mjs";

function makeCanvas(w, h) {
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  return c;
}

function validPixels(results, label) {
  for (const [i, s] of results.entries()) {
    assert.ok(
      s.mean < 0.12 && s.fraction < 0.003,
      `${label} frame ${i}: ${JSON.stringify(s)}`,
    );
  }
}

function uniqueFilename(asset) {
  const dot = asset.name.lastIndexOf(".");
  const stem = dot >= 0 ? asset.name.slice(0, dot) : asset.name;
  return `${stem}-${asset.asset_id}.png`;
}

// Upstream behavioral assertions ported from rive-runtime:
// - image_mesh_test.cpp (tape.riv: 70,903-byte Tape body.png, 24 vertices, 31 triangles)
// - in_band_asset_load_test.cpp (in_band_asset.riv: 308 bytes, 1x1-45022.png, host override)
// - image_asset_test.cpp (walle.riv & out_of_band/walle.riv: 218,873 & 246,825 bytes, shared asset, pixels)
export async function verify(load) {
  await official();

  // 1) tape.riv (image_mesh_test.cpp)
  {
    const bytes = load("tape.riv");
    const m1 = new Movie(bytes);
    const m2 = new Movie(bytes);
    await Promise.all([m1.ready(), m2.ready()]);

    const bodyAssetIdx = m1.info.assets.findIndex((a) => a.name === "Tape body.png");
    assert.ok(bodyAssetIdx >= 0, "Tape body.png asset missing");
    assert.equal(m1.info.assets[bodyAssetIdx].image, true);
    assert.equal(m1.info.assets[bodyAssetIdx].bytes, 70903);
    assert.deepEqual(m1.imageIssues(), []);

    m1.select(0, 0, -1);
    m2.select(0, 0, -1);
    const p0 = m1.picture(0, true);
    const p0b = m2.picture(0, true);
    const body0 = p0.draws.find((d) => d.image?.asset === bodyAssetIdx);
    const body0b = p0b.draws.find((d) => d.image?.asset === bodyAssetIdx);
    assert.ok(body0?.image?.mesh, "Tape body.png mesh draw missing");
    assert.equal(body0.image.mesh.positions.length, 24);
    assert.equal(body0.image.mesh.triangles.length, 31 * 3);
    assert.equal(body0.image.mesh.skinned, true);
    assert.deepEqual(body0.image.mesh.triangles, body0b.image.mesh.triangles);

    // Render frame 0 and deformed frame 0.5s, confirming real rasterized pixels & mesh motion.
    const w = Math.round(m1.board.width);
    const h = Math.round(m1.board.height);
    const c0 = makeCanvas(w, h);
    const c1 = makeCanvas(w, h);
    drawFrame(c0.getContext("2d"), m1.board, p0);
    const p1 = m1.picture(0.5, true);
    drawFrame(c1.getContext("2d"), m1.board, p1);

    const body1 = p1.draws.find((d) => d.image?.asset === bodyAssetIdx);
    let maxVertexDelta = 0;
    for (let i = 0; i < body0.image.mesh.positions.length; i++) {
      const dx = body1.image.mesh.positions[i][0] - body0.image.mesh.positions[i][0];
      const dy = body1.image.mesh.positions[i][1] - body0.image.mesh.positions[i][1];
      maxVertexDelta = Math.max(maxVertexDelta, Math.hypot(dx, dy));
    }
    assert.ok(maxVertexDelta > 5, `expected tape mesh deformation, got ${maxVertexDelta}`);

    const d0 = c0.getContext("2d").getImageData(0, 0, w, h).data;
    const d1 = c1.getContext("2d").getImageData(0, 0, w, h).data;
    const bgR = d0[0], bgG = d0[1], bgB = d0[2];
    let nonBg = 0, changed = 0;
    for (let i = 0; i < d0.length; i += 4) {
      if (Math.abs(d0[i] - bgR) > 8 || Math.abs(d0[i + 1] - bgG) > 8 || Math.abs(d0[i + 2] - bgB) > 8) {
        nonBg++;
      }
      if (Math.abs(d0[i] - d1[i]) > 8 || Math.abs(d0[i + 1] - d1[i + 1]) > 8 || Math.abs(d0[i + 2] - d1[i + 2]) > 8) {
        changed++;
      }
    }
    assert.ok(nonBg > 5000, `expected rasterized tape mesh pixels, got ${nonBg}`);
    assert.ok(changed > 500, `expected animated tape pixels to move, got ${changed}`);

    // Second instance remained untouched at frame 0.
    assert.deepEqual(m2.picture().draws.find((d) => d.image?.asset === bodyAssetIdx).image.mesh.positions, body0.image.mesh.positions);

    m1.dispose();
    m2.dispose();
  }

  // 2) in_band_asset.riv (in_band_asset_load_test.cpp)
  {
    const bytes = load("in_band_asset.riv");
    const m = new Movie(bytes);
    await m.ready();
    assert.equal(m.info.assets.length, 1);
    assert.equal(m.info.assets[0].image, true);
    assert.equal(m.info.assets[0].bytes, 308);
    assert.equal(uniqueFilename(m.info.assets[0]), "1x1-45022.png");
    assert.deepEqual(m.imageIssues(), []);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.dispose();

    validPixels(await compare(bytes, { steps: [{}] }), "in_band_asset.riv");

    // Host override takes priority and renders supplied bitmap at the Image node.
    const patch = makeCanvas(20, 20);
    const pctx = patch.getContext("2d");
    pctx.fillStyle = "#00e050";
    pctx.fillRect(0, 0, 20, 20);
    const hosted = new Movie(bytes, { images: { 0: patch } });
    hosted.select(0, -1, -1);
    const pic = hosted.picture(0);
    const imgDraw = pic.draws.find((d) => d.image);
    const out = makeCanvas(Math.round(hosted.board.width), Math.round(hosted.board.height));
    drawFrame(out.getContext("2d"), hosted.board, pic);
    const px = out.getContext("2d").getImageData(
      Math.round(imgDraw.transform.x),
      Math.round(imgDraw.transform.y),
      1,
      1,
    ).data;
    assert.ok(px[1] > 180 && px[0] < 40, `expected green host override pixel, got ${[...px]}`);
    hosted.dispose();
  }

  // 3) walle.riv (image_asset_test.cpp): two embedded assets (JPEG + PNG), shared asset ref, exact pixels
  {
    const bytes = load("walle.riv");
    const m = new Movie(bytes);
    await m.ready();
    assert.equal(m.info.assets.length, 2);
    assert.equal(m.info.assets[0].bytes, 218873);
    assert.equal(m.info.assets[1].bytes, 246825);
    assert.deepEqual(m.imageIssues(), []);
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, -1, -1);
    const imgDraws = m.picture(0).draws.filter((d) => d.image);
    assert.equal(imgDraws.length, 3);
    const slotCounts = imgDraws.reduce((acc, d) => {
      acc[d.image.asset] = (acc[d.image.asset] || 0) + 1;
      return acc;
    }, {});
    assert.equal(slotCounts[0], 1); // walle
    assert.equal(slotCounts[1], 2); // eve_left & eve_right share one ImageAsset
    m.dispose();

    validPixels(await compare(bytes, { steps: [{}] }), "walle.riv");
  }

  // 4) hosted_image_file.riv: out-of-band asset reports missing offline without network, renders when supplied
  {
    const bytes = load("hosted_image_file.riv");
    const m = new Movie(bytes);
    await m.ready();
    assert.equal(m.info.assets.length, 1);
    assert.equal(m.info.assets[0].image, true);
    assert.equal(m.info.assets[0].bytes, 0);
    assert.equal(m.imageIssues().length, 1);
    assert.equal(m.imageIssues()[0].state, "missing");

    const ext = makeCanvas(40, 40);
    const ectx = ext.getContext("2d");
    ectx.fillStyle = "#ff4020";
    ectx.fillRect(0, 0, 40, 40);
    m.setImage(0, ext);
    assert.deepEqual(m.imageIssues(), []);
    m.select(0, -1, -1);
    const pic = m.picture(0);
    const imgDraw = pic.draws.find((d) => d.image);
    const out = makeCanvas(Math.round(m.board.width), Math.round(m.board.height));
    drawFrame(out.getContext("2d"), m.board, pic);
    const px = out.getContext("2d").getImageData(
      Math.round(imgDraw.transform.x),
      Math.round(imgDraw.transform.y),
      1,
      1,
    ).data;
    assert.ok(px[0] > 200 && px[1] < 100, `expected orange hosted image pixel, got ${[...px]}`);
    m.dispose();
  }
}
