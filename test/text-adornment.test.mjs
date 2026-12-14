import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../web/runtime.mjs";
import { drawFrame } from "../web/canvas.mjs";
import {
  mergeRectsToContours,
  readDecorationMetrics,
  traceRoundedContours,
} from "../web/text-adornment.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { load } from "./upstream/snapshot.mjs";

function render(movie, dt) {
  const w = Math.round(movie.board.width);
  const h = Math.round(movie.board.height);
  const canvas = createCanvas(w, h);
  const ctx = canvas.getContext("2d");
  const pic = dt === undefined ? movie.picture() : movie.picture(dt);
  drawFrame(ctx, movie.board, pic);
  const data = ctx.getImageData(0, 0, w, h).data;
  return { pic, data, w, h };
}

function pixelAt(img, x, y) {
  const i = (y * img.w + x) * 4;
  return [img.data[i], img.data[i + 1], img.data[i + 2], img.data[i + 3]];
}

function countWhere(img, pred, x0 = 0, y0 = 0, x1 = img.w, y1 = img.h) {
  let n = 0;
  for (let y = Math.max(0, y0); y < Math.min(img.h, y1); y++) {
    for (let x = Math.max(0, x0); x < Math.min(img.w, x1); x++) {
      const i = (y * img.w + x) * 4;
      if (pred(img.data[i], img.data[i + 1], img.data[i + 2], img.data[i + 3], x, y)) n++;
    }
  }
  return n;
}

test("text contours join shared edges, round corners and preserve holes", () => {
  const signedArea = (contour) => {
    let sum = 0;
    for (let i = 0; i < contour.length; i++) {
      const [x0, y0] = contour[i];
      const [x1, y1] = contour[(i + 1) % contour.length];
      sum += x0 * y1 - x1 * y0;
    }
    return sum * 0.5;
  };

  const merged = mergeRectsToContours([
    [0, 0, 100, 20],
    [0, 20, 60, 40],
  ]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].length, 6);
  assert.equal(signedArea(merged[0]), 3200);

  const ops = [];
  const recorder = {
    beginPath: () => ops.push("begin"),
    moveTo: (x, y) => ops.push(["move", x, y]),
    lineTo: (x, y) => ops.push(["line", x, y]),
    bezierCurveTo: (...args) => ops.push(["cubic", ...args]),
    closePath: () => ops.push("close"),
  };
  traceRoundedContours(recorder, merged, 0);
  assert.equal(ops.filter((o) => Array.isArray(o) && o[0] === "cubic").length, 0);
  ops.length = 0;
  traceRoundedContours(recorder, merged, 6);
  const cubics = ops.filter((o) => Array.isArray(o) && o[0] === "cubic");
  assert.equal(cubics.length, 6);
  for (const [, cx1, cy1, cx2, cy2, x, y] of cubics) {
    for (const px of [cx1, cx2, x]) assert.ok(px >= 0 && px <= 100);
    for (const py of [cy1, cy2, y]) assert.ok(py >= 0 && py <= 40);
  }

  assert.equal(mergeRectsToContours([[0, 0, 100, 20], [0, 30, 60, 50]]).length, 2);

  const ring = mergeRectsToContours([
    [0, 0, 60, 20],
    [0, 20, 20, 40],
    [40, 20, 60, 40],
    [0, 40, 60, 60],
  ]);
  assert.equal(ring.length, 2);
  const areas = ring.map(signedArea).sort((a, b) => b - a);
  assert.equal(areas[0], 3600);
  assert.equal(areas[1], -400);

  const diag = mergeRectsToContours([[0, 0, 20, 20], [20, 20, 40, 40]]);
  assert.equal(diag.length, 2);
  assert.deepEqual(diag.map(signedArea), [400, 400]);

  assert.deepEqual(mergeRectsToContours([]), []);
  assert.deepEqual(mergeRectsToContours([[0, 0, 0, 10], [0, 0, NaN, 10]]), []);
});

test("an absent strike thickness leaves the font's underline metrics intact", () => {
  const globalMovie = new Movie(load("text_style_global_decoration.riv"));
  try {
    const interBytes = Uint8Array.from(globalMovie.fontBytes(0));
    const metrics = readDecorationMetrics(interBytes);
    assert.ok(Math.abs(metrics.underlinePosition - 317 / 2048) < 1e-6);
    assert.ok(Math.abs(metrics.underlineThickness - 140 / 2048) < 1e-6);
    assert.ok(Math.abs(metrics.strikeoutPosition + 663 / 2048) < 1e-6);
    assert.ok(Math.abs(metrics.strikeoutThickness - 140 / 2048) < 1e-6);

    const view = new DataView(interBytes.buffer, interBytes.byteOffset, interBytes.byteLength);
    const numTables = view.getUint16(4, false);
    for (let i = 0; i < numTables; i++) {
      const rec = 12 + i * 16;
      if (view.getUint32(rec, false) === 0x4f532f32) {
        const off = view.getUint32(rec + 8, false);
        view.setInt16(off + 26, 0, false);
        break;
      }
    }
    const patched = readDecorationMetrics(interBytes);
    assert.ok(Math.abs(patched.underlineThickness - 140 / 2048) < 1e-6);
    assert.equal(patched.strikeoutThickness, undefined);
    assert.equal(patched.strikeoutPosition, undefined);
    assert.equal(readDecorationMetrics(new Uint8Array([1, 2, 3, 4])), null);
  } finally {
    globalMovie.dispose();
  }
});

test("each style paints its own text, background and lines in order", () => {
  const b = new Board("Text", 260, 140);
  const t = b.add(134, { 5: 0, 13: 20, 14: 20, 284: 0, 371: 0 });
  const s1 = b.add(137, { 5: t, 274: 32 });
  b.paint(s1, "000000");
  const bg1 = b.add(1069, { 5: s1, 1071: 8 });
  b.paint(bg1, "00ff00");
  b.paint(bg1, "ff00ff", 2);
  const u1 = b.add(207, { 5: s1, 1149: 0, 1150: 4, 1151: -2 }); // blue underline behind glyphs
  b.paint(u1, "0000ff");
  const st1 = b.add(207, { 5: s1, 1149: 1, 1150: 4, 1151: 0 }); // red strike over glyphs
  b.paint(st1, "ff0000");

  const s2 = b.add(137, { 5: t, 274: 32 });
  b.paint(s2, "ffffff");
  const bg2 = b.add(1069, { 5: s2, 1071: 0 });
  b.paint(bg2, "0088ff");

  // Why: style paint order is independent of which run refers to a style first.
  b.add(135, { 5: t, 272: s2, 268: "AB" });
  b.add(135, { 5: t, 272: s1, 268: " gg HH\nMM" });

  const m = new Movie(b.bytes());
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0);
  const img = render(m);
  const td = img.pic.draws[0].text;
  assert.equal(td.styles.length, 2);
  assert.equal(td.styles[0].id, s1);
  assert.equal(td.styles[1].id, s2);

  assert.ok(countWhere(img, (r, g, b, a) => a > 200 && g > 200 && r < 40 && b < 40) > 500);
  assert.ok(countWhere(img, (r, g, b, a) => a > 150 && r > 180 && b > 180 && g < 100) > 60);
  assert.ok(countWhere(img, (r, g, b, a) => a > 200 && b > 200 && r < 40 && g < 40) > 80);
  assert.ok(countWhere(img, (r, g, b, a) => a > 200 && r > 200 && g < 40 && b < 40) > 80);
  assert.ok(countWhere(img, (r, g, b, a) => a > 200 && r < 30 && g > 110 && g < 160 && b > 220) > 300);

  m.dispose();
});

test("paragraph spacing leaves a transparent gap between backgrounds", () => {
  const bGap = new Board("Text", 260, 160);
  const tg = bGap.add(134, { 5: 0, 13: 20, 14: 20, 284: 0, 371: 24 });
  const sg = bGap.add(137, { 5: tg, 274: 20 });
  bGap.paint(sg, "000000");
  const bgg = bGap.add(1069, { 5: sg, 1071: 0 });
  bGap.paint(bgg, "00ff00");
  bGap.add(135, { 5: tg, 272: sg, 268: "Line One\nLine Two" });
  const mg = new Movie(bGap.bytes());
  mg.select(0);
  const gapImg = render(mg);
  const rowHasGreen = [];
  for (let y = 0; y < gapImg.h; y++) {
    rowHasGreen.push(
      countWhere(gapImg, (r, g, b, a) => a > 200 && g > 200 && r < 40 && b < 40, 0, y, gapImg.w, y + 1) > 10,
    );
  }
  const firstOn = rowHasGreen.indexOf(true);
  const lastOn = rowHasGreen.lastIndexOf(true);
  const gapRows = rowHasGreen.slice(firstOn, lastOn + 1).filter((v) => !v).length;
  assert.ok(gapRows >= 15, `Expected transparent paragraph gap >= 15px, got ${gapRows}`);

  mg.dispose();
});

test("background-only and decoration-only styles draw without glyph paints, and zero thickness suppresses decoration", () => {
  const bBg = new Board("Text", 200, 80);
  const tBg = bBg.add(134, { 5: 0, 13: 10, 14: 10 });
  const sBg = bBg.add(137, { 5: tBg, 274: 24 });
  const hidden = bBg.add(20, { 5: sBg, 41: 0 });
  bBg.add(18, { 5: hidden, 37: 0xff000000 });
  const bg = bBg.add(1069, { 5: sBg, 1071: 4 });
  bBg.paint(bg, "00cc44");
  bBg.add(135, { 5: tBg, 272: sBg, 268: "BackgroundOnly" });

  const mBg = new Movie(bBg.bytes());
  mBg.select(0);
  const bgImg = render(mBg);
  assert.equal(bgImg.pic.draws.filter((d) => d.text).length, 1);
  assert.equal(bgImg.pic.draws[0].text.styles[0].paints.length, 0);
  assert.ok(countWhere(bgImg, (r, g, b, a) => a > 200 && g > 180 && r < 30) > 400);
  assert.equal(countWhere(bgImg, (r, g, b, a) => a > 200 && r < 20 && g < 20 && b < 20), 0);

  const bDec = new Board("Text", 200, 80);
  const tDec = bDec.add(134, { 5: 0, 13: 10, 14: 10 });
  const sDec = bDec.add(137, { 5: tDec, 274: 24 });
  const dec = bDec.add(207, { 5: sDec, 1149: 1, 1150: 4, 1151: 0 });
  bDec.paint(dec, "ff2200");
  bDec.add(135, { 5: tDec, 272: sDec, 268: "StrikeOnly" });

  const mDec = new Movie(bDec.bytes());
  mDec.select(0);
  const decImg = render(mDec);
  assert.equal(decImg.pic.draws.filter((d) => d.text).length, 1);
  assert.ok(countWhere(decImg, (r, g, b, a) => a > 200 && r > 220 && g < 60 && b < 40) > 100);

  const bZero = new Board("Text", 200, 80);
  const tZero = bZero.add(134, { 5: 0, 13: 10, 14: 10 });
  const sZero = bZero.add(137, { 5: tZero, 274: 24 });
  const zDec = bZero.add(207, { 5: sZero, 1149: 0, 1150: 0, 1151: 0 });
  bZero.paint(zDec, "0000ff");
  bZero.add(135, { 5: tZero, 272: sZero, 268: "Hidden" });

  const mZero = new Movie(bZero.bytes());
  mZero.select(0);
  const zeroImg = render(mZero);
  assert.equal(zeroImg.pic.draws.filter((d) => d.text).length, 0);
  assert.equal(countWhere(zeroImg, (_r, _g, _b, a) => a > 0), 0);

  mBg.dispose();
  mDec.dispose();
  mZero.dispose();
});

test("opacity multiplication, gradient paints, animated adornment properties, seek and isolation", () => {
  const b = new Board("Text", 260, 100);
  const t = b.add(134, { 5: 0, 13: 20, 14: 20, 18: 0.5 }); // Text opacity 0.5
  const s = b.add(137, { 5: t, 274: 28 });
  b.paint(s, "111111");
  const bg = b.add(1069, { 5: s, 1071: 0 });
  const fill = b.add(20, { 5: bg });
  const gradient = b.add(22, { 5: fill, 34: 160, 46: 0.5 });
  b.add(19, { 5: gradient, 38: 0xffff0000, 39: 0 });
  b.add(19, { 5: gradient, 38: 0xff0000ff, 39: 1 });
  const dec = b.add(207, { 5: s, 1149: 0, 1150: 2, 1151: 0 });
  const lineColor = b.paint(dec, "00ff00");
  b.add(135, { 5: t, 272: s, 268: "Animated Bar" });

  b.clip("Update", 60, [
    [bg, 1071, [[0, 0], [30, 12]]],
    [dec, 1149, [[0, 0], [30, 1]]],
    [dec, 1150, [[0, 2], [30, 6]]],
    [dec, 1151, [[0, 0], [30, 4]]],
    [lineColor, 37, [[0, 0xff00ff00], [30, 0xffff00ff]]],
  ], 0);

  const raw = b.bytes();
  const m1 = new Movie(raw);
  const m2 = new Movie(raw);
  m1.select(0, 0, -1);
  m2.select(0, 0, -1);

  const f0 = render(m1, 0);
  const st0 = f0.pic.draws[0].text.styles[0];
  assert.equal(st0.background.corner_radius, 0);
  assert.equal(st0.decorations[0].kind, 0);
  assert.equal(st0.decorations[0].thickness, 2);
  assert.equal(st0.decorations[0].offset, 0);
  assert.equal(st0.decorations[0].paints[0].stops[0].argb, 0xff00ff00);

  const leftBgAlpha = pixelAt(f0, 22, 22)[3];
  assert.ok(leftBgAlpha > 40 && leftBgAlpha < 90, `Expected combined alpha ~64, got ${leftBgAlpha}`);

  const fMid = render(m1, 0.5);
  const stMid = fMid.pic.draws[0].text.styles[0];
  assert.equal(stMid.background.corner_radius, 12);
  assert.equal(stMid.decorations[0].kind, 1);
  assert.equal(stMid.decorations[0].thickness, 6);
  assert.equal(stMid.decorations[0].offset, 4);
  assert.equal(stMid.decorations[0].paints[0].stops[0].argb, 0xffff00ff);
  assert.equal(pixelAt(fMid, 20, 20)[3], 0, "Rounded corner must carve out outer corner pixel");

  const peer0 = m2.picture(0);
  assert.equal(peer0.draws[0].text.styles[0].background.corner_radius, 0);
  assert.equal(peer0.draws[0].text.styles[0].decorations[0].kind, 0);

  const back0 = m1.picture(0, true);
  assert.deepEqual(back0.draws[0].text.styles[0], st0);

  m1.dispose();
  m2.dispose();
});

test("fixed box clipping clips backgrounds and decorations, and legacy payloads without adornment fields still draw", () => {
  const b = new Board("Text", 200, 120);
  const t = b.add(134, { 5: 0, 13: 30, 14: 20, 284: 2, 285: 70, 286: 26, 287: 2, 683: 1 });
  const s = b.add(137, { 5: t, 274: 28 });
  b.paint(s, "000000");
  const bg = b.add(1069, { 5: s, 1071: 0 });
  b.paint(bg, "00ff00");
  const dec = b.add(207, { 5: s, 1149: 0, 1150: 4, 1151: 0 });
  b.paint(dec, "ff0000");
  b.add(135, { 5: t, 272: s, 268: "VERY LONG OVERFLOWING TEXT" });

  const m = new Movie(b.bytes());
  m.select(0);
  const img = render(m);
  const inside = countWhere(img, (_r, _g, _b, a) => a > 10, 30, 20, 100, 46);
  const outsideRight = countWhere(img, (_r, _g, _b, a) => a > 10, 102, 0, img.w, img.h);
  const outsideBottom = countWhere(img, (_r, _g, _b, a) => a > 10, 0, 48, img.w, img.h);
  assert.ok(inside > 500, `Expected clipped ink inside box, got ${inside}`);
  assert.equal(outsideRight, 0, "Background/decoration must not escape right clip edge");
  assert.equal(outsideBottom, 0, "Background/decoration must not escape bottom clip edge");

  const legacyPic = structuredClone(img.pic);
  delete legacyPic.draws[0].text.styles[0].background;
  delete legacyPic.draws[0].text.styles[0].decorations;
  const legacyCanvas = createCanvas(img.w, img.h);
  drawFrame(legacyCanvas.getContext("2d"), m.board, legacyPic);
  const legacyData = legacyCanvas.getContext("2d").getImageData(0, 0, img.w, img.h).data;
  const legacyInk = countWhere({ data: legacyData, w: img.w, h: img.h }, (_r, _g, _b, a) => a > 10);
  assert.ok(legacyInk > 100, "Legacy TextStyleDraw without adornment fields must render glyphs");

  m.dispose();
});

test("invalid parents, invalid decoration types, negative corner radius and duplicate backgrounds", () => {
  const b = new Board("Text", 220, 100);
  const t = b.add(134, { 5: 0, 13: 10, 14: 10 });
  const baseStyle = b.add(573, { 5: t, 274: 20 });
  b.paint(baseStyle, "111111");
  const badBgParent = b.add(1069, { 5: baseStyle, 1071: 6 });
  b.paint(badBgParent, "ff0000");
  const badDecParent = b.add(207, { 5: t, 1149: 0, 1150: 3 });
  b.paint(badDecParent, "0000ff");

  const validStyle = b.add(137, { 5: t, 274: 20 });
  b.paint(validStyle, "222222");
  const bgFirst = b.add(1069, { 5: validStyle, 1071: 10 });
  b.paint(bgFirst, "ff0000");
  const bgSecond = b.add(1069, { 5: validStyle, 1071: -5 });
  b.paint(bgSecond, "00aa00");
  const badTypeDec = b.add(207, { 5: validStyle, 1149: 9, 1150: 2 });
  b.paint(badTypeDec, "0000ff");

  b.add(135, { 5: t, 272: baseStyle, 268: "Base " });
  b.add(135, { 5: t, 272: validStyle, 268: "Valid" });

  const m = new Movie(b.bytes());
  const w = m.info.boards[0].warnings;
  assert.ok(w.includes("TextStyleBackground"), `Invalid bg parent must warn: ${w}`);
  assert.ok(w.includes("TextStyleDecoration"), `Invalid dec parent/type must warn: ${w}`);

  m.select(0);
  const pic = m.picture();
  const styles = pic.draws[0].text.styles;
  const baseDraw = styles.find((s) => s.id === baseStyle);
  const validDraw = styles.find((s) => s.id === validStyle);
  assert.equal(baseDraw.background, undefined);
  assert.deepEqual(baseDraw.decorations, []);
  assert.equal(validDraw.background.corner_radius, 0);
  assert.equal(validDraw.background.paints[0].stops[0].argb, 0xff00aa00);
  const img = render(m);
  assert.ok(countWhere(img, (_r, _g, _b, a) => a > 10) > 100);

  m.dispose();
});

test("trimming the top shifts glyphs, background and strike by the same distance", () => {
  const b = new Board("Trim", 220, 120);
  const text = b.add(134, { 5: 0, 13: 20, 14: 36 });
  const style = b.add(137, { 5: text, 274: 36 });
  b.paint(style, "0000ff");
  b.paint(b.add(1069, { 5: style }), "00ff00");
  b.paint(b.add(207, { 5: style, 1149: 1, 1150: 3 }), "ff0000");
  b.add(135, { 5: text, 272: style, 268: "Head" });
  const m = new Movie(b.bytes());
  try {
    m.select(0);
    const pic = m.picture();
    const canvas = createCanvas(220, 120);
    const ctx = canvas.getContext("2d");
    function firstRows(trim) {
      pic.draws[0].text.vertical_trim_top = trim;
      drawFrame(ctx, m.board, pic);
      const { data } = ctx.getImageData(0, 0, canvas.width, canvas.height);
      return [0, 1, 2].map(channel => {
        for (let i = 0; i < data.length; i += 4) {
          if (data[i + channel] > 225 && data[i + 3] > 150) {
            return Math.floor(i / 4 / canvas.width);
          }
        }
        assert.fail("missing channel " + channel);
      });
    }
    const full = firstRows(0), trimmed = firstRows(2);
    const shifts = full.map((y, i) => y - trimmed[i]);
    assert.ok(Math.min(...shifts) > 2);
    assert.ok(Math.max(...shifts) - Math.min(...shifts) <= 1);
  } finally {
    m.dispose();
  }
});
