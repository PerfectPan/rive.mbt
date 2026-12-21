import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { prepareFonts, getFontState } from "../packages/host/text.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

function renderAndMeasure(movie, width, height, fonts, dt = 0) {
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext("2d");
  const pic = dt === null ? movie.picture() : movie.picture(dt);
  drawFrame(ctx, movie.board, pic, fonts);
  const { data } = ctx.getImageData(0, 0, width, height);
  let count = 0;
  let sumX = 0;
  let sumY = 0;
  let minX = width;
  let minY = height;
  let maxX = -1;
  let maxY = -1;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const a = data[(y * width + x) * 4 + 3];
      if (a > 10) {
        count++;
        sumX += x;
        sumY += y;
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  return {
    pic,
    data,
    count,
    cx: count ? sumX / count : -1,
    cy: count ? sumY / count : -1,
    bbox: count ? [minX, minY, maxX, maxY] : null,
  };
}

function pixelDiff(a, b) {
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

test("embedded FontAsset indexing, no per-frame bytes, FontFace lifecycle/dispose and fallback warnings", async () => {
  // Minimal TrueType header bytes (valid magic 0x00010000) + invalid font bytes + unembedded font
  const fakeTtf = new Uint8Array([0x00, 0x01, 0x00, 0x00, 0x00, 0x04, 0x00, 0x40, 0xde, 0xad, 0xbe, 0xef]);
  const badFont = new Uint8Array([0xde, 0xad, 0xbe, 0xef, 0x00, 0x00]);
  const b = new Board("Fonts", 240, 120);
  const t = b.add(134, { 5: 0, 13: 20, 14: 20 });
  const s = b.add(137, { 5: t, 274: 24, 279: 1 });
  b.paint(s, "112233");
  b.add(135, { 4: "Hello", 5: t, 272: s, 268: "Hello 字体" });

  const riv = packBoards([b], [
    // global index 0: ImageAsset (not a font, shifts font index to 1)
    [105, { 203: "Pic", 204: 10 }],
    [106, { 212: new Uint8Array([0x89, 0x50, 0x4e, 0x47]) }],
    // global index 1: embedded valid-magic FontAsset
    [141, { 203: "MainFont", 204: 11 }],
    [106, { 212: fakeTtf }],
    // global index 2: embedded corrupt FontAsset
    [141, { 203: "CorruptFont", 204: 12 }],
    [106, { 212: badFont }],
    // global index 3: unembedded (CDN-only) FontAsset
    [141, { 203: "CdnFont", 204: 13 }],
  ]);

  const movie = new Movie(riv);
  assert.equal(movie.info.fonts.length, 3);
  assert.equal(movie.info.fonts[0].index, 1);
  assert.equal(movie.info.fonts[0].embedded, true);
  assert.equal(movie.info.fonts[0].byte_length, fakeTtf.length);
  assert.equal(movie.info.fonts[1].index, 2);
  assert.equal(movie.info.fonts[2].index, 3);
  assert.equal(movie.info.fonts[2].embedded, false);

  // Fetch bytes once by global index; bad / non-font indices return empty bytes.
  assert.deepEqual(Array.from(movie.fontBytes(1)), Array.from(fakeTtf));
  assert.equal(movie.fontBytes(0).length, 0);
  assert.equal(movie.fontBytes(3).length, 0);
  assert.equal(movie.fontBytes(99).length, 0);

  // Per-frame picture never contains font binary bytes.
  movie.select(0);
  const pic = movie.picture();
  const serialized = JSON.stringify(pic);
  assert.ok(!serialized.includes("deadbeef"));
  assert.equal(pic.draws[0].text.styles[0].font_asset_id, 1);

  // Simulate browser FontFace + document.fonts lifecycle (async ready, no duplicate register, dispose, stale callback ignored).
  const prevFontFace = globalThis.FontFace;
  const prevDocument = globalThis.document;
  const addedFaces = new Set();
  const deletedFaces = [];
  let createdCount = 0;
  const pendingResolvers = [];

  class MockFontFace {
    constructor(family, source) {
      this.family = family;
      this.source = source;
      createdCount++;
    }
    load() {
      return new Promise((resolve) => {
        pendingResolvers.push(() => resolve(this));
      });
    }
  }

  try {
    globalThis.FontFace = MockFontFace;
    globalThis.document = {
      fonts: {
        add(face) { addedFaces.add(face); },
        delete(face) { addedFaces.delete(face); deletedFaces.push(face); },
      },
    };

    let repainted = 0;
    const state1 = prepareFonts(movie, { onReady: () => { repainted++; } });
    // Calling prepareFonts again for the same live movie must NOT register duplicate FontFaces.
    const state1Again = prepareFonts(movie);
    assert.equal(state1Again, state1);
    assert.equal(createdCount, 1);
    assert.equal(state1.warnings.length, 2); // CorruptFont + CdnFont fallback notices

    // Complete async load while paused -> adds to document.fonts and triggers repaint callback.
    pendingResolvers.shift()();
    await state1.ready;
    assert.equal(addedFaces.size, 1);
    assert.equal(repainted, 1);
    assert.ok(state1.families.has(1));
    assert.equal(getFontState(movie), state1);

    // Dispose deletes FontFace from document.fonts.
    state1.dispose();
    assert.equal(addedFaces.size, 0);
    assert.equal(deletedFaces.length, 1);
    assert.equal(getFontState(movie), null);

    // Stale async completion after dispose must be ignored (no leak into document.fonts, no repaint).
    let staleRepaint = 0;
    const state2 = prepareFonts(movie, { onReady: () => { staleRepaint++; } });
    assert.equal(createdCount, 2);
    state2.dispose();
    pendingResolvers.shift()();
    await state2.ready;
    assert.equal(addedFaces.size, 0);
    assert.equal(staleRepaint, 0);
  } finally {
    globalThis.FontFace = prevFontFace;
    globalThis.document = prevDocument;
  }
});

test("a malformed axis tag cannot keep the preceding style's optical size", () => {
  const b = new Board("Axes", 400, 80);
  const text = b.add(134, { 5: 0 });
  for (const [i, tag] of ["opsz", 'a"bc', "opsz"].entries()) {
    const style = b.add(137, { 5: text, 274: 28 });
    b.paint(style, "288674");
    b.add(144, { 5: style, 289: Buffer.from(tag).readUInt32BE(), 288: 20 + i });
    b.add(135, { 5: text, 272: style, 268: "word" + i });
  }
  const m = new Movie(b.bytes());
  try {
    m.select(0);
    const ctx = createCanvas(400, 80).getContext("2d");
    const axes = [];
    ctx.fillText = () => axes.push(ctx.fontVariationSettings);
    drawFrame(ctx, m.board, m.picture());
    assert.deepEqual(axes, ['"opsz" 20', "normal", '"opsz" 22']);
    assert.equal(ctx.fontVariationSettings, "normal");
  } finally {
    m.dispose();
  }
});

test("text layout modes: alignment, origin, lineHeight, letterSpacing, wrap, clip, ellipsis, fit, fitFontSize, multi-style, stroke, Unicode/CJK and RTL", () => {
  const makeAlignMovie = (align) => {
    const b = new Board("Align", 300, 100);
    const t = b.add(134, { 5: 0, 13: 20, 14: 20, 281: align, 284: 2, 285: 260, 286: 60 });
    const s = b.add(137, { 5: t, 274: 24 });
    b.paint(s, "111111");
    b.add(135, { 5: t, 272: s, 268: "Hi" });
    const m = new Movie(b.bytes());
    m.select(0);
    return renderAndMeasure(m, 300, 100, null, null);
  };
  const left = makeAlignMovie(0);
  const right = makeAlignMovie(1);
  const center = makeAlignMovie(2);
  assert.ok(left.count > 0 && center.count > 0 && right.count > 0);
  assert.ok(left.cx < center.cx - 40 && center.cx < right.cx - 40, `Expected left < center < right, got ${left.cx}, ${center.cx}, ${right.cx}`);

  // OriginX/OriginY shifts anchor; verticalAlign bottom moves text down inside fixed box.
  const makeBoxMovie = (extraTextProps, styleProps = {}, content = "Alpha\nBeta") => {
    const b = new Board("Box", 320, 200);
    const t = b.add(134, { 5: 0, 13: 160, 14: 100, 284: 2, 285: 140, 286: 120, ...extraTextProps });
    const s = b.add(137, { 5: t, 274: 20, ...styleProps });
    b.paint(s, "0f172a");
    b.add(135, { 5: t, 272: s, 268: content });
    const m = new Movie(b.bytes());
    m.select(0);
    return renderAndMeasure(m, 320, 200, null, null);
  };
  const topLeftOrigin = makeBoxMovie({ 366: 0, 367: 0 });
  const centeredOrigin = makeBoxMovie({ 366: 0.5, 367: 0.5 });
  assert.ok(centeredOrigin.cx < topLeftOrigin.cx - 40);
  assert.ok(centeredOrigin.cy < topLeftOrigin.cy - 40);

  const vTop = makeBoxMovie({ 13: 20, 14: 20, 685: 0 }, {}, "Single");
  const vMid = makeBoxMovie({ 13: 20, 14: 20, 685: 1 }, {}, "Single");
  const vBot = makeBoxMovie({ 13: 20, 14: 20, 685: 2 }, {}, "Single");
  assert.ok(vTop.cy < vMid.cy - 20 && vMid.cy < vBot.cy - 20);

  // lineHeight and letterSpacing change vertical/horizontal extents.
  const tightLH = makeBoxMovie({ 13: 20, 14: 20 }, { 370: 18 }, "Line1\nLine2");
  const looseLH = makeBoxMovie({ 13: 20, 14: 20 }, { 370: 54 }, "Line1\nLine2");
  assert.ok(looseLH.bbox[3] > tightLH.bbox[3] + 20);

  const zeroLS = makeBoxMovie({ 13: 20, 14: 20, 284: 0 }, { 390: 0 }, "WIDE");
  const wideLS = makeBoxMovie({ 13: 20, 14: 20, 284: 0 }, { 390: 12 }, "WIDE");
  assert.ok(wideLS.bbox[2] > zeroLS.bbox[2] + 25);

  // Wrap vs noWrap + Clipped overflow keeps ink strictly inside clip box.
  const wrapped = makeBoxMovie({ 13: 20, 14: 20, 284: 1, 285: 80, 683: 0 }, {}, "one two three four five");
  const unwrapped = makeBoxMovie({ 13: 20, 14: 20, 284: 1, 285: 80, 683: 1 }, {}, "one two three four five");
  assert.ok(wrapped.bbox[3] > unwrapped.bbox[3] + 15);
  assert.ok(unwrapped.bbox[2] > wrapped.bbox[2] + 30);

  const clipped = makeBoxMovie({ 13: 20, 14: 20, 284: 2, 285: 60, 286: 26, 287: 2, 683: 1 }, { 274: 32 }, "CLIPPING OVERFLOW TEXT");
  assert.ok(clipped.count > 0);
  assert.ok(clipped.bbox[2] <= 81 && clipped.bbox[3] <= 47, `Clipped overflow escaped box: ${clipped.bbox}`);

  // Ellipsis, Fit (fitFromBaseline true & false), and FitFontSize stay bounded within fixed box.
  for (const [mode, extra] of [
    [3, { 286: 40 }],
    [4, { 286: 56, 703: true }],
    [4, { 286: 36, 703: false }],
    [5, { 286: 40 }],
  ]) {
    const fitted = makeBoxMovie(
      { 13: 20, 14: 20, 284: 2, 285: 100, 287: mode, ...extra },
      { 274: 44 },
      "Overflowing headline text",
    );
    assert.ok(fitted.count > 0, `Overflow mode ${mode} rendered empty`);
    assert.ok(fitted.bbox[2] <= 128, `Overflow mode ${mode} exceeded box width: ${fitted.bbox}`);
  }

  // Official text.cpp:1309 behavior: when fitFromBaseline is true and boxHeight < baseline,
  // yScale becomes negative and clamps scale to 0 (produces zero ink instead of drawing inverted).
  const collapsedFit = makeBoxMovie(
    { 13: 20, 14: 20, 284: 2, 285: 100, 286: 1, 287: 4, 703: true },
    { 274: 44 },
    "Overflowing headline text",
  );
  assert.equal(collapsedFit.count, 0);

  // Multi-style (TextStylePaint 137 + TextStyle 573), gradient, stroke, ClippingShape mask, Unicode/CJK + RTL.
  const b = new Board("Rich", 360, 200);
  const maskShape = b.add(3, { 5: 0, 13: 180, 14: 100 });
  b.add(7, { 5: maskShape, 20: 300, 21: 150 });
  const t = b.add(134, { 5: 0, 13: 36, 14: 34, 15: 0.05, 18: 0.9, 284: 1, 285: 280, 371: 8 });
  const s1 = b.add(137, { 5: t, 274: 26 });
  b.paint(s1, [0, 0, 140, 0, "ff2266", "2266ff"]);
  b.paint(s1, "111827", 2);
  const s2 = b.add(573, { 5: t, 274: 22 });
  b.paint(s2, "047857");
  b.add(135, { 4: "CJK", 5: t, 272: s1, 268: "你好世界\u{2028}Rive " });
  b.add(135, { 4: "RTL", 5: t, 272: s2, 268: "🔥\nمرحبا بالعالم" });
  b.add(42, { 5: t, 92: maskShape, 93: 0, 94: 1 });

  const richMovie = new Movie(b.bytes());
  assert.deepEqual(richMovie.info.boards[0].warnings, []);
  richMovie.select(0);
  const rich = renderAndMeasure(richMovie, 360, 200, null, null);
  assert.ok(rich.count > 100);
  const td = rich.pic.draws[0].text;
  assert.equal(td.styles.length, 2);
  assert.equal(td.styles[0].paints.length, 2);
  assert.equal(td.paragraphs.length, 2);
  assert.equal(td.paragraphs[0].lines.length, 2);
  assert.equal(td.paragraphs[0].direction, "ltr");
  assert.equal(td.paragraphs[1].direction, "rtl");
  assert.equal(rich.pic.draws[0].masks.length, 1);
});

test("text animation (KeyFrameString + fontSize) and independent nested text run overrides", () => {
  // Child artboard (index 1) has a named TextValueRun "Label"
  const child = new Board("Card", 160, 60);
  const ct = child.add(134, { 5: 0, 13: 10, 14: 12 });
  const cs = child.add(137, { 5: ct, 274: 22 });
  child.paint(cs, "0f172a");
  child.add(135, { 4: "Label", 5: ct, 272: cs, 268: "Default" });

  // Root artboard (index 0) has animated Text + two NestedArtboard instances of Card
  const root = new Board("Stage", 360, 200);
  const rt = root.add(134, { 5: 0, 13: 20, 14: 16 });
  const rs = root.add(137, { 5: rt, 274: 18 });
  root.paint(rs, "1d4ed8");
  const rr = root.add(135, { 4: "Headline", 5: rt, 272: rs, 268: "Start" });
  root.add(92, { 4: "CardA", 5: 0, 13: 10, 14: 70, 197: 1 });
  root.add(92, { 4: "CardB", 5: 0, 13: 185, 14: 70, 197: 1 });
  root.clip("Anim", 60, [
    [rr, 268, [[0, "Start"], [30, "Updated 动画"]]],
    [rs, 274, [[0, 18], [30, 34]]],
  ], 0);

  const movie = new Movie(packBoards([root, child]));
  movie.select(0, 0, -1);

  const f0 = renderAndMeasure(movie, 360, 200, null, 0);
  assert.equal(movie.textRun("Headline"), "Start");
  const fMid = renderAndMeasure(movie, 360, 200, null, 0.6);
  assert.equal(movie.textRun("Headline"), "Updated 动画");
  assert.ok(pixelDiff(f0.data, fMid.data) > 50, "Animated text & fontSize must change pixels");

  // Independent overrides on same-source nested instances
  assert.equal(movie.textRun("Label", ["CardA"]), "Default");
  assert.equal(movie.textRun("Label", "CardB"), "Default");
  assert.equal(movie.setTextRun("Label", "甲实例", ["CardA"]), true);
  assert.equal(movie.setTextRun("Label", "Beta Instance", "CardB"), true);
  assert.equal(movie.textRun("Label", ["CardA"]), "甲实例");
  assert.equal(movie.textRun("Label", ["CardB"]), "Beta Instance");

  // Bad names / bad paths / bad IDs return null / false safely
  assert.equal(movie.textRun("Missing"), null);
  assert.equal(movie.textRun("Label", ["NoSuchBoard"]), null);
  assert.equal(movie.setTextRun("Missing", "x"), false);
  assert.equal(movie.setTextRun("Label", "x", ["NoSuchBoard"]), false);
  assert.equal(movie.setTextRunById(9999, "x"), false);

  // Dynamic override updates rendered pixels and survives seek()
  const afterNested = renderAndMeasure(movie, 360, 200, null, null);
  assert.ok(pixelDiff(fMid.data, afterNested.data) > 40);
  assert.equal(movie.setTextRunById(rr, "手动覆盖文本"), true);
  assert.equal(movie.textRun("Headline"), "手动覆盖文本");
  const afterSeek = renderAndMeasure(movie, 360, 200, null, 0);
  assert.equal(movie.textRun("Headline"), "手动覆盖文本");
  assert.ok(pixelDiff(afterNested.data, afterSeek.data) > 30);

  // Clearing a run to empty removes its TextDraw safely
  assert.equal(movie.setTextRun("Label", "", ["CardA"]), true);
  assert.equal(movie.setTextRun("Label", "", ["CardB"]), true);
  assert.equal(movie.setTextRun("Headline", ""), true);
  const cleared = renderAndMeasure(movie, 360, 200, null, null);
  assert.equal(cleared.count, 0);
});
