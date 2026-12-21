import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";

function assertBoxClose(actual, expected, label, tol = 0.01) {
  assert.ok(actual, `${label}: missing layout box`);
  for (let i = 0; i < 4; i++) {
    assert.ok(
      Math.abs(actual[i] - expected[i]) <= tol,
      `${label}: expected [${expected.join(", ")}], got [${actual.join(", ")}]`,
    );
  }
}

function boxTuple(entry) {
  return [entry.x, entry.y, entry.width, entry.height];
}

test("painted shape participants in grid, group, solo and display:none match official pixels, hits and semantics", async () => {
  const b = new Board("ParticipantVisual", 240, 120);
  b.paint(0, "0f172a");
  const grid = addLayoutBox(b, 0, "Grid", {
    width: 240, height: 120,
    style: { 1059: 1, 498: 0, 499: 0 },
  });
  b.add(1058, { 5: grid.id, 1062: 1, 1063: 100 });
  b.add(1058, { 5: grid.id, 1062: 1, 1063: 140 });
  b.add(1058, { 5: grid.id, 1061: 1, 1062: 1, 1063: 120 });

  const grp = b.group("GroupWrap", 0, 0, grid.id);
  const fixedShape = b.rect(grp, 0, 0, 10, 10, 0, "f97316", { 4: "FixedHit" });
  b.add(1066, { 5: fixedShape.id, 1066: 60, 1067: 40 });
  b.add(1068, { 5: fixedShape.id, 1047: 4, 1048: 2 });
  b.add(668, { 5: fixedShape.id, 982: 1, 983: "FixedButton" });

  const hiddenShape = b.rect(grid.id, 0, 0, 10, 10, 0, "ef4444", { 4: "HiddenPart" });
  b.add(1066, { 5: hiddenShape.id, 596: 1, 655: 1, 656: 1 });
  b.add(668, { 5: hiddenShape.id, 982: 1, 983: "HiddenButton" });

  const zeroShape = b.rect(grid.id, 0, 0, 10, 10, 0, "facc15", { 4: "ZeroPart" });
  b.add(1066, { 5: zeroShape.id, 1066: 0, 1067: 0 });
  b.add(1068, { 5: zeroShape.id, 1047: 4, 1048: 4 });

  const solo = b.add(147, { 4: "SoloWrap", 5: grid.id });
  const activeShape = b.rect(solo, 0, 0, 10, 10, 0, "38bdf8", { 4: "SoloActive" });
  b.add(1066, { 5: activeShape.id, 655: 1, 656: 1 });
  const inactiveShape = b.rect(solo, 0, 0, 10, 10, 0, "22c55e", { 4: "SoloInactive" });
  b.add(1066, { 5: inactiveShape.id, 655: 1, 656: 1 });
  b.records[solo + 1][1][296] = activeShape.id;

  b.add(53, { 55: "Hit" });
  b.add(59, { 138: "fixedHit", 141: 0 });
  b.add(59, { 138: "hiddenHit", 141: 0 });
  b.add(59, { 138: "inactiveHit", 141: 0 });
  b.add(59, { 138: "zeroHit", 141: 0 });
  b.add(59, { 138: "semanticTap", 141: 0 });
  b.add(57);
  b.add(63);
  b.add(114, { 224: fixedShape.id, 225: 2 });
  b.add(117, { 227: 0, 228: 1 });
  b.add(114, { 224: hiddenShape.id, 225: 2 });
  b.add(117, { 227: 1, 228: 1 });
  b.add(114, { 224: inactiveShape.id, 225: 2 });
  b.add(117, { 227: 2, 228: 1 });
  b.add(114, { 224: zeroShape.id, 225: 2 });
  b.add(117, { 227: 3, 228: 1 });
  b.add(654, { 224: fixedShape.id });
  b.add(669, { 965: 16 });
  b.add(670, { 1010: 0 });
  b.add(117, { 227: 4, 228: 1 });

  const bytes = b.bytes();
  const movie = new Movie(bytes);
  try {
    assert.deepEqual(movie.info.boards[0].warnings, []);
    movie.select(0, -1, 0);
    const pic = movie.picture(0);
    const fixedBox = pic.layouts.find((l) => l.name === "FixedHit");
    const activeBox = pic.layouts.find((l) => l.name === "SoloActive");
    assertBoxClose(fixedBox && boxTuple(fixedBox), [100, 0, 60, 40], "FixedHit box");
    assertBoxClose(activeBox && boxTuple(activeBox), [0, 0, 100, 120], "SoloActive box");
    assert.ok(!pic.layouts.some((l) => l.name === "HiddenPart" || l.name === "SoloInactive"));

    const fixedDraw = pic.draws.find((d) => d.id === fixedShape.id);
    assert.ok(fixedDraw);
    assert.ok(Math.abs(fixedDraw.transform.x - 130) < 0.01 && Math.abs(fixedDraw.transform.y - 20) < 0.01);
    assert.ok(Math.abs(fixedDraw.transform.a - 6) < 0.01 && Math.abs(fixedDraw.transform.d - 4) < 0.01);

    assertStrictPixels("participant-visual", await compare(bytes, { machine: 0 }));

    assert.equal(movie.pointerDown(2, 2), false);
    movie.pointerUp(2, 2);
    assert.equal(movie.pointerDown(50, 60), false);
    movie.pointerUp(50, 60);
    assert.deepEqual(movie.picture().inputs, [0, 0, 0, 0, 0]);

    assert.equal(movie.pointerDown(170, 20), false);
    movie.pointerUp(170, 20);
    assert.equal(movie.picture().inputs[0], 0);
    assert.equal(movie.pointerDown(130, 20), true);
    assert.equal(movie.picture().inputs[0], 1);

    const sem = movie.semanticNodes();
    assert.ok(!sem.some((n) => n.label === "HiddenButton"));
    const btn = sem.find((n) => n.label === "FixedButton");
    assert.ok(btn && btn.actions.includes("tap"));
    assert.equal(movie.semanticAction(btn.key, "tap"), true);
    assert.equal(movie.picture().inputs[4], 1);
  } finally {
    movie.dispose();
  }
});

test("animated participant sizes redistribute the remaining space", async () => {
  const anim = new Board("AnimPart", 200, 100);
  anim.paint(0, "0f172a");
  const row = addLayoutBox(anim, 0, "Row", { width: 200, height: 100, style: { 598: 2 } });
  const growShape = anim.rect(row.id, 0, 0, 10, 10, 0, "38bdf8", { 4: "Grow" });
  const growPart = anim.add(1066, { 5: growShape.id, 1066: 40, 1067: 60 });
  const fillShape = anim.rect(row.id, 0, 0, 10, 10, 0, "22c55e", { 4: "Remain" });
  anim.add(1066, { 5: fillShape.id, 655: 1, 656: 1 });
  anim.clip("Resize", 60, [
    [growPart, 1066, [[0, 40], [60, 120]]],
  ], 0);

  const animBytes = anim.bytes();
  const m1 = new Movie(animBytes);
  const m2 = new Movie(animBytes);
  try {
    m1.select(0, 0, -1);
    m2.select(0, 0, -1);
    const p0 = m1.picture(0);
    const pMid = m1.picture(0.5);
    assertBoxClose(boxTuple(p0.layouts.find((l) => l.name === "Grow")), [0, 0, 40, 60], "t=0 Grow");
    assertBoxClose(boxTuple(p0.layouts.find((l) => l.name === "Remain")), [40, 0, 160, 100], "t=0 Remain");
    assertBoxClose(boxTuple(pMid.layouts.find((l) => l.name === "Grow")), [0, 0, 80, 60], "t=0.5 Grow");
    assertBoxClose(boxTuple(pMid.layouts.find((l) => l.name === "Remain")), [80, 0, 120, 100], "t=0.5 Remain");
    assert.deepEqual(m1.picture().layouts, pMid.layouts);
    assertBoxClose(boxTuple(m2.picture(0).layouts.find((l) => l.name === "Grow")), [0, 0, 40, 60], "m2 isolated");
    assertStrictPixels("anim-participant", await compare(animBytes, {
      clip: 0,
      steps: [{ dt: 0 }, { dt: 0.5 }, { dt: 0.5 }],
    }));
  } finally {
    m1.dispose();
    m2.dispose();
  }
});

test("a nested participant uses the reflowed slot for painting and hits", async () => {
  const child = new Board("Card", 100, 60);
  child.paint(0, "1e293b");
  const childStyle = child.add(420, { 5: 0, 598: 2 });
  child.records[1][1][494] = childStyle;
  addLayoutBox(child, 0, "Left", { width: 20, height: 60, fill: "334155" });
  const nestedShape = child.rect(0, 0, 0, 10, 10, 0, "f97316", { 4: "NestedPart" });
  child.add(1066, { 5: nestedShape.id, 655: 1, 656: 1 });
  child.add(53, { 55: "CardHit" });
  child.add(59, { 138: "hit", 141: 0 });
  child.add(57);
  child.add(63);
  child.add(114, { 224: nestedShape.id, 225: 2 });
  child.add(117, { 227: 0, 228: 1 });

  const host = new Board("Host", 200, 120);
  host.paint(0, "0f172a");
  const hostStyle = host.add(420, { 5: 0, 512: 30, 617: 1, 514: 20, 619: 1 });
  host.records[1][1][494] = hostStyle;
  const hostNested = host.add(452, { 4: "CardSlot", 5: 0, 197: 1, 663: 140, 664: 80, 665: 1, 666: 1 });
  host.add(95, { 5: hostNested, 198: 0 });

  const nestedBytes = packBoards([host, child]);
  const nestedMovie = new Movie(nestedBytes);
  try {
    nestedMovie.select(0);
    const pic = nestedMovie.picture(0);
    const nestedPartBox = pic.layouts.find((l) => l.name === "NestedPart");
    assertBoxClose(nestedPartBox && boxTuple(nestedPartBox), [50, 20, 120, 80], "NestedPart root box");
    assertStrictPixels("nested-participant", await compare(nestedBytes));
    assert.equal(nestedMovie.pointerDown(40, 50), false);
    nestedMovie.pointerUp(40, 50);
    assert.equal(nestedMovie.pointerDown(150, 80), true);
  } finally {
    nestedMovie.dispose();
  }
});

test("an embedded PNG fits inside the remaining width of a row", async () => {
  const imgCanvas = createCanvas(40, 20);
  const ictx = imgCanvas.getContext("2d");
  ictx.fillStyle = "#38bdf8";
  ictx.fillRect(0, 0, 40, 20);
  const pngBytes = imgCanvas.toBuffer("image/png");
  const imgBoard = new Board("ImgPart", 160, 120);
  imgBoard.paint(0, "0f172a");
  const imgBox = addLayoutBox(imgBoard, 0, "Wrap", { width: 160, height: 120, style: { 598: 2 } });
  addLayoutBox(imgBoard, imgBox.id, "Side", { width: 40, height: 120, fill: "334155" });
  const imgNode = imgBoard.add(100, { 4: "Photo", 5: imgBox.id, 206: 0, 974: 1 });
  imgBoard.add(1066, { 5: imgNode, 655: 1, 656: 1 });
  const imgBytes = packBoards([imgBoard], [
    [105, { 203: "photo.png", 204: 1, 208: 40, 207: 20 }],
    [106, { 212: pngBytes }],
  ]);
  const imgMovie = new Movie(imgBytes);
  try {
    await imgMovie.ready();
    assert.deepEqual(imgMovie.info.boards[0].warnings, []);
    imgMovie.select(0);
    const pic = imgMovie.picture(0);
    assertBoxClose(boxTuple(pic.layouts.find((l) => l.name === "Photo")), [40, 0, 120, 120], "Photo box");
    assertStrictPixels("image-participant", await compare(imgBytes));
  } finally {
    imgMovie.dispose();
  }
});

test("resize keeps direct image offsets and places a participant at its image origin", async () => {
  const bitmap = createCanvas(40, 20);
  const ctx = bitmap.getContext("2d");
  ctx.fillStyle = "#38bdf8";
  ctx.fillRect(0, 0, 40, 20);
  const assets = [[105, { 203: "Panel", 204: 1, 207: 20, 208: 40 }], [106, { 212: bitmap.toBuffer("image/png") }]];
  for (const participant of [false, true]) {
    const b = new Board("Panel", 200, 140);
    const box = addLayoutBox(b, 0, "Box", { width: 120, height: 80 });
    const image = b.add(100, {
      5: box.id, 13: 36, 14: 24, 16: 0.5, 17: 0.75, 206: 0, 380: 0.25, 381: 0.25, 974: 0,
    });
    if (participant) b.add(1066, { 5: image, 655: 1, 656: 1 });
    b.add(668, { 5: image, 982: 1, 983: "Panel" });
    b.add(53, { 55: "Tap" });
    b.add(59, { 138: "Hit" });
    b.add(57);
    b.add(63);
    b.add(114, { 224: image, 225: 2 });
    b.add(117, { 227: 0, 228: 1 });
    for (const minor of [1, 2, 5]) {
      const bytes = packBoards([b], assets);
      bytes[5] = minor;
      const [x, y] = participant ? [66, 44] : [36, 24];
      const [width, height] = minor < 2 ? [120, 80] : [60, 60];
      const bounds = [x - width / 4, y - height / 4, width, height];
      const metrics = await compare(bytes, { machine: 0, steps: [{ dt: 0, inspect({ movie, picture }) {
        const m = picture.draws.find(d => d.id === image).transform;
        assertBoxClose([m.x, m.y, m.a * 40, m.d * 20], [x, y, width, height], "image");
        assertBoxClose(boxTuple(movie.semanticNodes()[0]), bounds, "image semantics");
        assert.equal(movie.pointerDown(bounds[0] + 2, bounds[1] + 2), minor >= 5);
        movie.pointerUp(bounds[0] + 2, bounds[1] + 2);
        assert.equal(movie.pointerDown(bounds[0] + width + 2, y), false);
      } }] });
      assertStrictPixels("resize 7." + minor, metrics);
    }
  }
});

test("invalid participant hosts and misplaced grid items retain warnings", () => {
  const b = new Board("BadPart", 200, 100);
  const box = addLayoutBox(b, 0, "Box", { width: 200, height: 100 });
  b.add(1066, { 5: box.id, 1066: 50, 1067: 50 });
  const plain = b.rect(box.id, 0, 0, 10, 10, 0, "38bdf8", { 4: "Plain" });
  b.add(1068, { 5: plain.id, 1047: 2, 1048: 2 });

  const movie = new Movie(b.bytes());
  try {
    const w = new Set(movie.info.boards[0].warnings);
    assert.ok(w.has("LayoutParticipant"), "Expected LayoutParticipant warning for invalid host");
    assert.ok(w.has("GridItemPlacement"), "Expected GridItemPlacement warning for non-participating shape");
    movie.select(0);
    const pic = movie.picture(0);
    assert.equal(pic.layouts.filter((l) => l.id === box.id).length, 1);
  } finally {
    movie.dispose();
  }
});

test("a text box with no usable style keeps its bounds and emits no glyphs", () => {
  for (const overflow of [0, 5]) {
    const b = new Board("No style", 400, 120);
    const row = addLayoutBox(b, 0, "Label", { style: { 655: 2, 656: 2 } });
    const text = b.add(134, { 5: row.id, 287: overflow, 683: 1 });
    b.add(135, { 5: text, 268: "Missing", 272: 27 });
    const bytes = b.bytes();
    bytes[5] = 4;
    const m = new Movie(bytes);
    try {
      m.select(0);
      const frame = m.picture(0);
      const box = frame.layouts.find(item => item.id === row.id);
      assertBoxClose([box.x, box.y, box.width, box.height], [0, 0, 48.72, 14.4], "unresolved style");
      assert.equal(frame.draws.length, 0);
      assert.deepEqual(m.picture(), frame);
    } finally {
      m.dispose();
    }
  }
});
