import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, packBoards, rgb } from "../tools/artboards/format.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { mat, mul, pack, skinProps, tendonProps } from "./rig-helpers.mjs";
import { compare } from "./reference.mjs";
import { load, corpus } from "./upstream/snapshot.mjs";

function example(name) {
  return readFileSync(new URL(`../examples/${name}.riv`, import.meta.url));
}

async function moduleFor(bytes, options) {
  const { code, info } = await compile(bytes, options);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

function equalFrame(p, ctx, picture, pixels, events) {
  const { clips, frames, rates, inputs, contributions } = picture;
  const before = p.current();
  const expected = { clips, frames, rates, inputs, contributions };
  if (events !== undefined) expected.events = events;
  assert.deepEqual(before, expected);
  const { width, height } = ctx.canvas;
  p.draw(ctx);
  const actual = ctx.getImageData(0, 0, width, height).data;
  assert.ok(Buffer.from(actual).equals(Buffer.from(pixels)), `pixel mismatch at frames ${frames}`);
  assert.deepEqual(p.current(), before);
}

function translucentLayers() {
  const b = new Board("Translucent", 64, 32);
  for (let i = 0; i < 8; i++) {
    b.rect(0, 16, 16, 32, 32, 0, "e099eb", { 18: 0.07, 23: 17 });
  }
  b.rect(0, 16, 16, 32, 32, 0, "135779");
  b.rect(0, 48, 16, 32, 32, 0, [-16, 0, 16, 0, "55d7af75", "ffa0b2c4"], { 18: 0.9 });
  return b;
}

function linearFallbackBoard() {
  const board = new Board("Fallback", 240, 90);
  const box = board.rect(0, 10, 25, 40, 40, 6, "F4A261");
  board.clip("Fallback", 80, [
    [box.id, 13, [
      [0, 10, 2], [20, 70, 3, 0xffffffff], [40, 130, 4], [60, 170, 1, 0xffffffff], [80, 10],
    ]],
  ], 1);
  return board;
}

function cubicEaseBoard() {
  const board = new Board("Ease", 240, 120);
  const curve = board.add(28, { 5: 0, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  const box = board.rect(0, 20, 20, 50, 40, 8, "E0663C");
  board.clip("Ease", 60, [
    [box.id, 13, [[0, 20, 1, curve], [15, 180, 1, curve], [30, 120, 0, curve], [45, 60, 1, curve], [60, 20]]],
    [box.color, 37, [[0, rgb("FF0000"), 1, curve], [30, rgb("00FF00"), 1, curve], [60, rgb("0000FF")]]],
  ], 2);
  return board;
}

function cubicValueBoard() {
  const board = new Board("Value", 260, 100);
  const curve = board.add(138, { 5: 0, 63: 0.25, 64: 0.1, 65: 0.25, 66: 1 });
  const box = board.rect(0, 10, 25, 40, 40, 4, "3B82F6");
  board.clip("Value", 60, [
    [box.id, 13, [[0, 10, 2, curve], [60, 210]]],
    [box.color, 37, [[0, rgb("112233"), 1, curve], [60, rgb("DDEEFF")]]],
  ], 1);
  return board;
}

function elasticBoard() {
  const board = new Board("Elastic", 300, 120);
  const easeIn = board.add(174, { 5: 0, 405: 0, 406: 1.2, 407: 0.4 });
  const easeOut = board.add(174, { 5: 0, 405: 1, 406: 0.8, 407: 0.3 });
  const easeInOut = board.add(174, { 5: 0, 405: 2, 406: 1, 407: 0 });
  const box = board.rect(0, 15, 30, 45, 45, 6, "22AA88");
  board.clip("Elastic", 90, [
    [box.id, 13, [[0, 15, 1, easeOut], [30, 230, 1, easeInOut], [60, 40, 0, easeIn], [90, 15]]],
    [box.color, 37, [[0, rgb("FFFFFF"), 1, easeIn], [45, rgb("FF3322"), 1, easeOut], [90, rgb("FFFFFF")]]],
  ], 0);
  return board;
}

function rootStyleBoard() {
  const board = new Board("Root style", 173, 97);
  const style = board.add(420, {
    5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
  });
  const box = board.rect(0, 14, 20, 40, 36, 6, "4F8CFF");
  board.records[1][1][494] = style;
  board.clip("Move", 60, [[box.id, 13, [[0, 14], [60, 110]]]], 1);
  return board;
}
function boneChainBoard() {
  const b = new Board("BoneChain", 260, 200);
  const group = b.group("Rig", 18, 12, 0, { 15: 0.1 });
  const mGroup = mat(18, 12, 0.1);
  const root = b.add(41, { 4: "Root", 5: group, 90: 20, 91: 30, 89: 50, 15: -0.2 });
  const mRoot = mul(mGroup, mat(20, 30, -0.2));
  const mid = b.add(40, { 5: root, 89: 45, 15: 0.35 });
  const mMid = mul(mRoot, mat(50, 0, 0.35));
  const tip = b.add(40, { 5: mid, 89: 40, 15: -0.25 });
  const mTip = mul(mMid, mat(45, 0, -0.25));
  const root2 = b.add(41, { 5: 0, 90: 180, 91: 90, 89: 40, 15: 0.4 });
  const mRoot2 = mat(180, 90, 0.4);
  const child2 = b.add(40, { 5: root2, 89: 35, 15: -0.5 });
  const mChild2 = mul(mRoot2, mat(40, 0, -0.5));
  function skinPath(shape, skinMatrix, bones, closed) {
    const path = b.add(16, { 5: shape, 32: closed ? 1 : 0 });
    const skin = b.add(43, skinProps(path, skinMatrix));
    for (const [bone, world] of bones) b.add(44, tendonProps(skin, bone, world));
    return path;
  }
  function vertex(path, x, y, inA, inD, outA, outD, pv, pi, iv, ii, ov, oi) {
    const id = b.add(6, { 5: path, 24: x, 25: y, 84: inA, 85: inD, 86: outA, 87: outD });
    b.add(46, { 5: id, 102: pv, 103: pi, 110: iv, 111: ii, 112: ov, 113: oi });
  }
  const shape1 = b.add(3, { 5: 0, 13: 30, 14: -8, 15: 0.25, 16: 1.1, 17: 0.9, 18: 0.85 });
  const path1 = skinPath(shape1, mat(55, 85, 0.15, 1.05, 0.95), [
    [root, mRoot], [mid, mMid], [tip, mTip],
  ], true);
  vertex(path1, 30, 85, 0, 0, 0.4, 14,
    pack(255), pack(1), pack(120, 135), pack(1, 2), pack(40, 215), pack(2, 3));
  vertex(path1, 95, 55, 2.6, 16, 5.2, 13,
    pack(25, 45, 55, 130), pack(0, 1, 2, 3), pack(200, 55), pack(2, 3), pack(255), pack(3));
  vertex(path1, 120, 110, 1, 12, 3.4, 15,
    pack(128, 127), pack(3, 1), pack(30, 110, 115), pack(0, 1, 2), pack(80, 175), pack(2, 3));
  b.paint(shape1, [30, 40, 120, 130, "FFE08A", "F4A261"]);
  b.paint(shape1, "1B3A57", 3);
  const shape2 = b.add(3, { 5: 0, 13: 12, 14: 10, 15: -0.15 });
  const path2 = skinPath(shape2, mat(3, -4, 0.05), [
    [root2, mRoot2], [child2, mChild2],
  ], false);
  vertex(path2, 180, 90, 0, 0, 0.2, 18,
    pack(255), pack(1), pack(180, 75), pack(1, 2), pack(60, 195), pack(2, 1));
  vertex(path2, 245, 120, 3.1, 20, 0, 0,
    pack(100, 155), pack(2, 1), pack(255), pack(2), pack(90, 165), pack(1, 2));
  b.paint(shape2, "E76F51", 4);
  b.clip("Wave", 60, [
    [group, 15, [[0, 0.1], [30, -0.12], [60, 0.1]]],
    [root, 15, [[0, -0.2], [30, 0.35], [60, -0.2]]],
    [root, 91, [[0, 30], [30, 38], [60, 30]]],
    [mid, 15, [[0, 0.35], [30, -0.55], [60, 0.35]]],
    [tip, 15, [[0, -0.25], [30, 0.45], [60, -0.25]]],
    [root2, 15, [[0, 0.4], [30, -0.3], [60, 0.4]]],
    [child2, 15, [[0, -0.5], [30, 0.25], [60, -0.5]]],
    [shape1, 13, [[0, 30], [30, 44], [60, 30]]],
    [shape1, 15, [[0, 0.25], [30, 0.55], [60, 0.25]]],
  ], 1);
  return b;
}

function nestedFixture({ curved = false, rot = 0, mask = false, loop = 1 } = {}) {
  const scene = new Board("Scene", 317, 208, { 196: true });
  scene.paint(0, "ECF0FD");
  scene.oval(0, 89, 94, 24, 30, "AB4576");
  const chain = scene.group("Chain", 12, 7, 0, { 18: .9, 15: .07, 16: .89 });
  const first = scene.add(92, {
    4: "Repeat", 5: chain, 13: 90, 14: 80, 15: rot, 16: 1.05, 17: .93, 18: .65, 197: 1,
  });
  scene.add(96, { 5: first, 198: 0, 199: 1.25, 201: true });
  scene.rect(0, 174, 97, 124, 19, 2, "6F7D96");
  const second = scene.add(92, {
    4: "Repeat2", 5: 0, 13: 228, 14: 121, 15: -rot / 2, 16: 1, 17: 1.07, 18: .92, 197: 1,
  });
  scene.add(96, { 5: second, 198: 0, 199: .5, 201: true });
  scene.rect(0, 154, 99, 280, 154, 8, "D3E5F1");
  scene.clip("Main", 90, [
    [first, 13, [[0, 90], [34, 120], [90, 90]]],
    [second, 18, [[0, .71], [78, .24], [90, .71]]],
    [second, 15, [[0, 0], [42, -.31], [90, 0]]],
    [chain, 14, [[0, 7], [90, 19]]],
  ], 1);
  const leaf = new Board("Leaf", 96, 68, { 11: .5, 12: .5, 196: mask });
  leaf.paint(0, "F5DEB0");
  const red = leaf.oval(0, -19, 5, 23, 24, "BD4730");
  const green = leaf.rect(0, 11, 0, 61, 35, 5, "1B7476");
  const interpolator = curved ? leaf.add(28, { 63: .22, 64: .5, 65: .62, 66: .94 }) : undefined;
  leaf.clip("Local", 60, [
    [red.id, 13, curved
      ? [[0, -19, 2, interpolator], [40, 29], [60, -19]]
      : [[0, -19], [40, 29], [60, -19]]],
    [green.id, 18, [[0, .4], [33, 1], [60, .4]]],
  ], loop);
  return packBoards([scene, leaf]);
}

// Why: the pointer timing, transition boundaries and successive zero-time
// blends below differ even when two animations have identical first pictures.
const cases = [
  ["signal", () => example("signal"), {}, [
    {}, { click: [480, 300], dt: .16 }, { dt: .16 }, { click: [480, 300], dt: .13 }, { dt: .2 },
  ]],
  ["light_switch", () => load("light_switch.riv"), {}, [
    {}, { click: [150, 258], dt: .1 }, { dt: .1 }, { click: [150, 258], dt: .1 }, { dt: .1 },
  ]],
  ["click_event", () => load("click_event.riv"), { machine: 0 }, [
    {}, { click: [75, 75] }, { click: [150, 150] }, { click: [275, 275] }, { dt: .1 },
  ], []],
  ["quantize_test", () => load("quantize_test.riv"), { clip: 0 }, [
    {}, { dt: .1 }, { dt: .4 }, { dt: .5 },
  ]],
  ["oneshotblend", () => load("oneshotblend.riv"), {}, [
    { dt: .5 }, { dt: 1 }, {}, { input: [0, 0], dt: .1 }, { input: [0, 50], dt: .3 }, { input: [0, 100], dt: .8 },
  ]],
  ["orbit", () => example("orbit"), { clip: 0 }, [{}, { dt: .11 }, { dt: .5 }, { dt: 7.39 }, { dt: .01 }]],
  ["airship", () => example("airship"), { machine: 0 }, [
    {}, { dt: .23 }, { click: [464, 273], dt: .33 }, { dt: .44 }, { input: [0, 0], dt: .17 }, { dt: .54 },
  ]],
  ["radio", () => example("radio"), {}, [
    {}, { input: [0, 88] }, { input: [0, 93] }, {}, { input: [0, 98], dt: .33 },
    { input: [0, 103], dt: .24 }, { input: [0, 108], dt: 1.29 },
  ]],
  ["stroke_name_test", () => load("stroke_name_test.riv"), {}, [
    { dt: .3 }, { input: [0, 1], dt: .8 }, { input: [0, 1], dt: .45 }, { input: [1, 1], dt: 1.4 },
  ]],
  ["artboardclipping", () => load("artboardclipping.riv"), { board: 1 }, [{}]],
  ["trim", () => load("trim.riv"), {}, [{}]],
  // Why: cubic_value_test.riv starts at frame 5, so upstream frames 11 and 15
  // are reached after 6/60 and 10/60 seconds; elastic_easing_test.cpp samples
  // its clip at frames 7 and 14.
  ["cubic_value_test", () => load("cubic_value_test.riv"), { clip: 0 }, [
    {}, { dt: 6 / 60 }, { dt: 4 / 60 }, { dt: 6 / 60 }, { dt: 12 / 60 }, { dt: 12 / 60 },
    { dt: 8 / 60 }, { dt: 10 / 60 }, { dt: 18 / 60 },
  ]],
  ["test_elastic", () => load("test_elastic.riv"), { clip: 0 }, [
    {}, { dt: 7 / 60 }, { dt: 7 / 60 }, { dt: 6 / 60 }, { dt: 13 / 60 }, { dt: 25 / 60 },
    { dt: 2 / 60 }, { dt: 30 / 60 }, { dt: 20 / 60 },
  ]],
  ["translucent_layers", () => translucentLayers().bytes(), { static: true }, [{}]],
  ["linear_fallback", () => linearFallbackBoard().bytes(), {}, [
    {}, { dt: .17 }, { dt: .15 }, { dt: .22 }, { dt: .3 }, { dt: .35 }, { dt: .2 }, { dt: .5 },
  ]],
  ["cubic_ease", () => cubicEaseBoard().bytes(), {}, [
    {}, { dt: .25 }, { dt: .25 }, { dt: .25 }, { dt: .25 }, { dt: .125 }, { dt: .375 },
    { dt: .25 }, { dt: .5 }, { dt: .2 },
  ]],
  ["cubic_value", () => cubicValueBoard().bytes(), {}, [
    {}, { dt: .12 }, { dt: .2 }, { dt: .3 }, { dt: .18 }, { dt: .35 }, { dt: .4 }, { dt: .25 },
    { dt: .2 }, { dt: .01 },
  ]],
  ["elastic", () => elasticBoard().bytes(), {}, [
    {}, { dt: .05 }, { dt: .1 }, { dt: .15 }, { dt: .2 }, { dt: .25 }, { dt: .3 }, { dt: .45 },
    { dt: .2 }, { dt: .6 },
  ]],
  ["root_style", () => rootStyleBoard().bytes(), {}, [
    {}, { dt: .25 }, { dt: .25 }, { dt: .125 }, { dt: .5 }, { dt: .4 },
  ]],
  ["nested_artboard_opacity", () => load("nested_artboard_opacity.riv"), {}, [{}]],
  ["library_export_test", () => load("library_export_test.riv"), {}, [{}]],
  ["nested_transform_precision", () => nestedFixture({ curved: true, rot: .2, loop: 2 }),
    { static: true }, [
    {}, { dt: .03 }, { dt: .12 }, { dt: .0045 }, { dt: .27 }, { dt: 0 }, { dt: .29 },
    { dt: .46 }, { dt: .318 }, { dt: .425 }, { dt: .07 }, { dt: .093 }, { dt: 1.018 },
    { dt: .01 }, { dt: .02 }, { dt: .14 }, { dt: 3.22 },
  ]],
  ["nested_clip_dynamic", () => nestedFixture({ mask: true }), { clip: 0 }, [
    {}, { dt: .03 }, { dt: .12 }, { dt: .0045 }, { dt: .27 }, { dt: 0 }, { dt: .29 },
    { dt: .46 }, { dt: .318 }, { dt: .425 }, { dt: .07 }, { dt: .093 }, { dt: 1.018 },
    { dt: .01 }, { dt: .02 }, { dt: .14 }, { dt: 3.22 },
  ]],
  ["bone_chain", () => boneChainBoard().bytes(), { clip: 0 }, [
    {}, { dt: .16 }, { dt: .24 }, { dt: .35 }, { dt: 1.2 }, { dt: .05 },
  ]],
  ["bone_chain_static", () => boneChainBoard().bytes(), { static: true }, [{}]],
  ["koi_pond", () => example("koi"), { machine: 0 }, [
    {}, { dt: .37 }, { dt: .52 }, { dt: 1.05 }, { dt: .37 }, { dt: 1.48 },
    { dt: .16 }, { dt: 2.7 }, { dt: 6.3 },
  ]],
  ["koi_pond_clip", () => example("koi"), { clip: 0 }, [
    {}, { dt: .37 }, { dt: .52 }, { dt: 1.05 }, { dt: .37 }, { dt: 1.48 }, { dt: 3.8 },
  ]],
  ["koi_pond_static", () => example("koi"), { static: true }, [
    {}, { dt: .37 }, { dt: 2.8 }, { dt: 6.4 },
  ]],
  ["koi_red", () => example("koi"), { board: 1, clip: 0 }, [
    {}, { dt: .73 }, { dt: 1.49 }, { dt: 1.15 }, { dt: 3.2 },
  ]],
  ["koi_red_static", () => example("koi"), { board: 1, static: true }, [{}]],
  ["koi_gold", () => example("koi"), { board: 2, clip: 0 }, [
    {}, { dt: .73 }, { dt: 1.49 }, { dt: 1.15 }, { dt: 3.2 },
  ]],
  ["koi_gold_static", () => example("koi"), { board: 2, static: true }, [{}]],
  ["settler", () => load("settler.riv"), { machine: 0 }, [
    {}, { dt: .1 }, { dt: .15 }, { dt: .25 }, { dt: .5 }, { dt: .2 }, { dt: .5 },
  ]],
  ["settler_clip", () => load("settler.riv"), { clip: 0 }, [
    {}, { dt: .25 }, { dt: .25 }, { dt: .25 }, { dt: .25 }, { dt: .15 }, { dt: .4 },
  ]],
  ["trim_path", () => load("trim_path.riv"), { board: 0, machine: 0 }, [
    {}, { dt: 1 }, { dt: 4 }, { dt: 5 }, { dt: .25 }, { dt: .5 },
  ]],
  ["trim_path_board1", () => load("trim_path.riv"), { board: 1, clip: 0 }, [
    {}, { dt: .5 }, { dt: .5 }, { dt: .2 },
  ]],
  ["trim_path_static", () => load("trim_path.riv"), { board: 1, static: true }, [{}]],
];

test("every compiled upstream asset has an independent renderer comparison", async () => {
  const covered = new Set(cases.map(([name]) => name + ".riv"));
  covered.add("semantic/tabtest.riv"); // covered by the enum controls suite
  for (const suite of corpus()) {
    for (const name of suite.files) {
      try {
        await compile(suite.read(name));
      } catch (error) {
        assert.ok(error instanceof CompileError, name + ": " + error);
        continue;
      }
      assert.ok(suite.name === "unit_tests" && covered.has(name),
        "Add a rendering case for newly accepted asset " + suite.name + "/" + name);
    }
  }
});

for (const [name, bytesFor, options, sequence, events] of cases) {
  test(`AOT ${name} matches the player and official renderer`, async () => {
    const bytes = bytesFor();
    const { info, createPlayer } = await moduleFor(bytes, options);
    const p = createPlayer();
    const canvas = createCanvas(info.width, info.height);
    const ctx = canvas.getContext("2d");
    const steps = sequence.map(({ dt = 0, click, input }, index) => ({
      dt, input,
      update(_, movie, state) {
        if (options.static && index === 0) movie.selectStatic(info.board);
        if (click) {
          assert.ok(info.pointer);
          for (const event of ["pointerDown", "pointerUp"]) {
            state[event](...click, 0);
            const fired = movie[event](...click);
            assert.equal(p[event](...click), fired);
            assert.equal(fired, event === (name === "light_switch" ? "pointerDown" : "pointerUp"));
          }
          state.advanceAndApply(0);
        }
        if (input) p.input(...input);
      },
      inspect({ picture, pixels }) {
        p.advance(dt);
        equalFrame(p, ctx, picture, pixels, events);
      },
    }));
    const samples = await compare(bytes, { board: info.board, machine: info.machine, clip: info.clip, steps });
    assertStrictPixels(name, samples);
    p.dispose();
  });
}

test("AOT preserves gesture boundaries, input isolation and disposal", async () => {
  const { createPlayer, info } = await moduleFor(example("signal"));
  assert.equal(info.inputs[0].kind, "trigger");
  const a = createPlayer(), b = createPlayer();
  assert.equal(a.pointerDown(480, 300), false);
  assert.equal(a.pointerExit(0, 0), false);
  assert.equal(a.pointerUp(480, 300), false);
  assert.equal(a.pointerDown(480, 300, 1), false);
  assert.equal(a.pointerUp(480, 300, 1), false);
  assert.equal(a.pointerDown(265, 205), false);
  assert.equal(a.pointerUp(265, 205), false);
  assert.deepEqual(a.current(), b.current());
  a.pointerDown(480, 300);
  a.pointerMove(481, 300);
  assert.equal(a.pointerUp(480, 300, 1), false);
  assert.equal(a.pointerUp(480, 300), true);
  assert.equal(a.pointerUp(480, 300), false);
  a.advance(.32);
  assert.deepEqual(a.current().inputs, [0]);
  assert.deepEqual(a.current().clips, [1]);
  assert.deepEqual(b.current().clips, [0]);
  a.current().clips[0] = 100;
  assert.deepEqual(a.current().clips, [1]);
  assert.throws(() => { info.inputs[0].initial = 4; }, TypeError);
  assert.throws(() => a.input(0, 2), /invalid input/);
  assert.throws(() => a.input(1, 1), /unknown input/);
  assert.throws(() => a.input(0, NaN), /invalid input/);
  for (const dt of [-1, Infinity, NaN, 86401]) assert.throws(() => a.advance(dt), /invalid time/);
  a.input(0, 1);
  assert.deepEqual(a.current().clips, [0]);
  a.dispose();
  a.dispose();
  assert.throws(() => a.advance(0), /disposed/);
  assert.throws(() => a.current(), /disposed/);
  b.advance(.1);
  assert.deepEqual(b.current().frames, [6]);
  b.dispose();
});

test("AOT point tolerance includes an edge without enlarging the shape", async () => {
  const { createPlayer } = await moduleFor(load("light_switch.riv"));
  const p = createPlayer();
  const left = 75.19921875;
  assert.equal(p.pointerDown(left - 1e-5, 258), false);
  assert.equal(p.pointerDown(left, 258), true);
  assert.deepEqual(p.current().inputs, [0]);
  p.dispose();
});

test("AOT follows transformed paths, changing opacity and an independent reverse work area", async () => {
  const b = new Board("Motion", 320, 90);
  const group = b.group("Initially hidden", 20, 45, 0, { 18: 0 });
  const box = b.rect(group, 0, 0, 24, 30, 5, "ef3044");
  b.clip("Move", 120, [[group, 13, [[0, 20], [120, 300]]], [group, 18, [[0, 1]]]],
    2, { 58: -1, 60: 12, 61: 90, 62: 1, 376: 1 });
  b.add(53);
  b.add(59, { 138: "Toggled" });
  b.add(57);
  b.add(61, { 149: 0 });
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(114, { 224: box.id, 225: 2 });
  b.add(117, { 227: 0, 228: 2 });
  const bytes = b.bytes();
  const movie = new Movie(bytes);
  for (const options of [{ machine: 0 }, { clip: 0 }]) {
    movie.select(0, options.clip ?? -1, options.machine ?? -1);
    const { createPlayer, info } = await moduleFor(bytes, options);
    const p = createPlayer();
    assert.equal(info.pointer, options.machine === 0);
    const ctx = createCanvas(257, 251).getContext("2d");
    const target = createCanvas(257, 251).getContext("2d");
    for (const dt of [.018, .149, .613, .7, 0, 1.3, 172.45]) {
      const picture = movie.picture(dt);
      p.advance(dt);
      drawFrame(target, movie.board, picture);
      equalFrame(p, ctx, picture, target.getImageData(0, 0, 257, 251).data);
      const { x, y } = picture.draws[0].transform;
      assert.equal(p.pointerDown(x, y), movie.pointerDown(x, y));
      assert.equal(p.pointerDown(x + 30, y), false);
      assert.deepEqual(p.current().inputs, movie.picture().inputs);
    }
    p.dispose();
  }
  movie.dispose();
});

test("AOT rejects unsupported semantics, malformed records and ambiguous selection before emission", async () => {
  const signal = example("signal");
  for (const [bytes, options, pattern] of [
    [new Uint8Array(1024 * 1024 + 1), {}, /1 MiB/],
    [signal.subarray(0, 7), {}, /EOF|end|eof/i],
    [signal, { board: 100 }, /unknown artboard/],
    [signal, { machine: 3 }, /unknown state machine/],
    [signal, { clip: 2 }, /unknown timeline/],
    [signal, { machine: 0, clip: 0 }, /either/],
    [signal, { board: 2 ** 32 }, /index/],
    [signal, { clip: -1 }, /index/],
    [signal, { machne: 0 }, /unknown option/],
  ]) {
    await assert.rejects(compile(bytes, options), e => e instanceof CompileError && pattern.test(e.message));
  }
  const first = new Board("Valid", 160, 100);
  first.rect(0, 30, 30, 30, 30, 0, "EEEEEE");
  for (const kind of [529, 972, 1071, 163, 65535]) {
    const other = new Board("Other", 50, 50);
    other.add(kind);
    await assert.rejects(compile(packBoards([first, other])), /unsupported record/);
  }
  const unsupported = new Board("Unsupported track", 160, 100);
  const shape = unsupported.oval(0, 15, 15, 25, 25, "EE4499");
  unsupported.clip("Morph", 60, [[shape.path, 20, [[0, 10], [60, 40]]]]);
  await assert.rejects(compile(unsupported.bytes()), /unsupported animated property/);
  const internal = new Board("Animated internal path", 120, 60);
  const owner = internal.add(3, { 5: 0 });
  const local = internal.group("Path", 50, 30, owner);
  internal.add(4, { 5: local, 20: 25, 21: 25 });
  internal.paint(owner, "abcdef");
  internal.clip("Move", 60, [[local, 13, [[0, 20], [60, 90]]]]);
  await assert.rejects(compile(internal.bytes()), /animated local path group/);
  const bent = new Board("Animated trim", 120, 60);
  const stroke = bent.path(0, "00FF00", [[5, 10], [10, 20], [25, 5]], 2);
  const trim = bent.trim(stroke, 0, 1);
  bent.clip("Trim", 60, [[trim, 115, [[0, 0], [60, 1]]]]);
  await assert.rejects(compile(bent.bytes()), /single straight open stroke/);
  const easing = new Board("Unsupported easing", 160, 100);
  const target = easing.oval(0, 20, 15, 40, 30, "FF55FF");
  easing.clip("Ease", 60, [[target.id, 13, [[0, 20, 5], [60, 120]]]]);
  await assert.rejects(compile(easing.bytes()), /unsupported interpolation/);
  const parent = new Board("Bad parent", 160, 100);
  const unattached = parent.add(28, { 5: 1, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  const moving = parent.oval(0, 20, 15, 40, 30, "FF55FF");
  parent.clip("Ease", 60, [[moving.id, 13, [[0, 20, 1, unattached], [60, 120]]]]);
  await assert.rejects(compile(parent.bytes()), /unsupported interpolator parent/);
  const extra = new Board("Interpolator property", 160, 100);
  extra.add(28, { 5: 0, 60: 1, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  extra.oval(0, 20, 15, 40, 30, "55FF55");
  await assert.rejects(compile(extra.bytes()), /unsupported property 60/);
  for (const reference of ["shape", 99]) {
    const bad = new Board("Bad reference", 160, 100);
    const moving = bad.oval(0, 20, 15, 40, 30, "FF55FF");
    bad.clip("Ease", 60, [[moving.id, 13, [[0, 20, 1, reference === "shape" ? moving.id : reference], [60, 120]]]]);
    await assert.rejects(compile(bad.bytes()), /invalid animation track/);
  }
  const huge = new Board("Frame sentinel", 160, 100);
  const still = huge.oval(0, 20, 15, 40, 30, "55AAFF");
  huge.clip("Ease", 60, [[still.id, 13, [[0, 20], [0xffffffff, 120]]]]);
  await assert.rejects(compile(huge.bytes()), /out-of-range property value/);
  const clean = new Board("Clean", 160, 100);
  clean.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  const overflow = new Board("Overflow target", 160, 100);
  overflow.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  overflow.clip("Move", 60, [[0x7fffffff, 13, [[0, 10], [60, 80]]]]);
  for (const board of [0, 1]) {
    await assert.rejects(compile(packBoards([clean, overflow]), { board }),
      e => e instanceof CompileError && /invalid animation target/.test(e.message));
  }
  const late = new Board("Late style", 160, 100);
  const lateBox = late.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  late.clip("Move", 60, [[lateBox.id, 13, [[0, 10], [60, 80]]]]);
  const lateStyle = late.add(420, { 5: 0, 613: 1 });
  late.records[1][1][494] = lateStyle;
  for (const board of [0, 1]) {
    await assert.rejects(compile(packBoards([clean, late]), { board }), /misplaced layout style/);
  }
  const orphanBoard = new Board("Orphan style", 160, 100);
  orphanBoard.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  orphanBoard.add(420, { 5: 0, 613: 1 });
  await assert.rejects(compile(packBoards([clean, orphanBoard]), { board: 0 }), /unmatched layout style/);
  const wrong = new Board("Wrong style", 160, 100);
  const wrongShape = wrong.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  wrong.records[1][1][494] = wrongShape.id;
  await assert.rejects(compile(wrong.bytes()), /invalid layout style reference/);
  const padded = new Board("Padded root", 160, 100);
  const paddedStyle = padded.add(420, { 5: 0, 512: 20 });
  padded.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  padded.records[1][1][494] = paddedStyle;
  await assert.rejects(compile(padded.bytes()), /unsupported property 512/);
  const percent = new Board("Percent units", 160, 100);
  const percentStyle = percent.add(420, { 5: 0, 613: 2 });
  percent.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  percent.records[1][1][494] = percentStyle;
  await assert.rejects(compile(percent.bytes()), /unsupported layout style units/);
  const childStyle = new Board("Child style parent", 160, 100);
  const childStyleNode = childStyle.add(420, { 5: 1, 613: 1 });
  childStyle.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  childStyle.records[1][1][494] = childStyleNode;
  await assert.rejects(compile(childStyle.bytes()), /unsupported layout style parent/);
  const styled = new Board("Styled", 160, 100);
  const sharedStyle = styled.add(420, { 5: 0, 613: 1 });
  styled.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  styled.records[1][1][494] = sharedStyle;
  const reuse = new Board("Reuse", 160, 100);
  reuse.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  reuse.records[1][1][494] = sharedStyle;
  await assert.rejects(compile(packBoards([styled, reuse]), { board: 0 }), /invalid layout style reference/);
  const afterMachine = new Board("Late after machine", 160, 100);
  afterMachine.rect(0, 10, 10, 20, 20, 2, "88CCFF");
  afterMachine.add(53, { 55: "SM" });
  const machineStyle = afterMachine.add(420, { 5: 0, 613: 1 });
  afterMachine.records[1][1][494] = machineStyle;
  await assert.rejects(compile(packBoards([clean, afterMachine]), { board: 0 }), /misplaced layout style/);
  const complex = new Board("Limit", 10, 10);
  for (let i = 0; i < 20; i++) complex.add(52, { 125: 512 });
  await assert.rejects(compile(complex.bytes()), /geometry limit/);
});

test("AOT treats names as data and the CLI writes a deterministic, standalone module only once", async t => {
  const dir = mkdtempSync(join(tmpdir(), "rive-aot-"));
  t.after(() => rmSync(dir, { force: true, recursive: true }));
  const name = '";globalThis.riveNameRan=true;//</script>\n$' + "{throw Error()}";
  const board = new Board(name, 120, 60);
  board.rect(0, 60, 30, 100, 40, 5, "FE1939");
  const { info } = await moduleFor(board.bytes());
  assert.equal(info.name, name);
  assert.equal(globalThis.riveNameRan, undefined);
  const cli = fileURLToPath(new URL("../tools/compile.mjs", import.meta.url));
  const input = fileURLToPath(new URL("../examples/signal.riv", import.meta.url));
  const output = join(dir, "player.mjs");
  const args = [cli, input, "-o", output, "--machine", "0"];
  execFileSync(process.execPath, args, { cwd: dir });
  const { code } = await compile(example("signal"), { machine: 0 });
  assert.equal(readFileSync(output, "utf8"), code);
  assert.doesNotMatch(code, /(?:\bimport\b|loadRive|selectRive|WebAssembly|fetch\(|eval\()/);
  assert.ok(!code.includes(example("signal").toString("base64")));
  assert.deepEqual(readdirSync(dir), ["player.mjs"]);
  // Why: the official test renderer installs browser globals in this process.
  // Start Node with only the one output file and a recording Canvas host.
  const isolated = execFileSync(process.execPath, ["--input-type=module", "--eval", `
    import { createPlayer } from "./player.mjs";
    const p = createPlayer();
    let x;
    const ctx = new Proxy({
      canvas: { width: 480, height: 300 },
      transform(a, b, c, d, tx) { x = tx; },
    }, { get: (obj, key) => obj[key] ?? (() => ctx) });
    p.draw(ctx);
    const before = x;
    p.pointerDown(480, 300);
    p.pointerUp(480, 300);
    p.advance(.32);
    p.draw(ctx);
    console.log(JSON.stringify([before, x, p.current().clips]));
  `], { cwd: dir, encoding: "utf8" });
  assert.deepEqual(JSON.parse(isolated), [360, 600, [1]]);
  const esm = await import(pathToFileURL(output));
  const p = esm.createPlayer();
  const ctx = createCanvas(480, 300).getContext("2d");
  p.draw(ctx);
  const off = ctx.getImageData(0, 0, 480, 300).data;
  p.input(0, 1);
  p.advance(.32);
  p.draw(ctx);
  assert.ok(!Buffer.from(off).equals(Buffer.from(ctx.getImageData(0, 0, 480, 300).data)));
  p.dispose();
  const repeat = spawnSync(process.execPath, args, { cwd: dir, encoding: "utf8" });
  assert.equal(repeat.status, 1);
  assert.match(repeat.stderr, /already exists/);
  assert.equal(readFileSync(output, "utf8"), code);
  const bad = join(dir, "bad.riv");
  writeFileSync(bad, "invalid");
  const failure = spawnSync(process.execPath, [cli, bad, "-o", join(dir, "bad.mjs")], { cwd: dir });
  assert.equal(failure.status, 1);
  assert.deepEqual(readdirSync(dir).sort(), ["bad.riv", "player.mjs"]);
});

test("the standalone page embeds only the compiled asset module and treats names as data", async t => {
  const dir = mkdtempSync(join(tmpdir(), "rive-page-"));
  t.after(() => rmSync(dir, { force: true, recursive: true }));
  const board = new Board("A </script> 湖", 120, 60);
  board.rect(0, 60, 30, 100, 40, 5, "FE1939");
  writeFileSync(join(dir, "demo.riv"), board.bytes());
  const cli = fileURLToPath(new URL("../tools/compile.mjs", import.meta.url));
  execFileSync(process.execPath, [cli, "demo.riv", "-o", "demo.html", "--html"], { cwd: dir });
  const page = readFileSync(join(dir, "demo.html"), "utf8");
  assert.equal(page.match(/<\/script>/gi).length, 1);
  const encoded = page.match(/data:text\/javascript;base64,([a-zA-Z\d+/=]+)"/)[1];
  const code = Buffer.from(encoded, "base64").toString();
  assert.equal(code, (await compile(board.bytes())).code);
  assert.ok(code.includes("MIT License"));
  assert.doesNotMatch(code, /loadRive|WebAssembly|fetch\(/);
  assert.ok(!page.includes(Buffer.from(board.bytes()).toString("base64")));
});

test("explicit static output skips the default timeline and machine", async () => {
  const bytes = example("radio");
  const m = new Movie(bytes);
  const { createPlayer, info } = await moduleFor(bytes, { static: true });
  const p = createPlayer();
  try {
    m.select(0, -1, -1);
    assert.deepEqual(m.picture(.3).clips, [0]);
    m.selectStatic();
    assert.throws(() => m.selectStatic(999), /unknown artboard/);
    const a = createCanvas(320, 200).getContext("2d");
    const b = createCanvas(320, 200).getContext("2d");
    assert.equal(info.machine, undefined);
    assert.equal(info.clip, undefined);
    p.advance(.3);
    const picture = m.picture(.3);
    drawFrame(a, m.board, picture);
    equalFrame(p, b, picture, a.getImageData(0, 0, 320, 200).data);
    await assert.rejects(compile(bytes, { machine: 0, static: true }), /static/);
  } finally {
    p.dispose();
    m.dispose();
  }
});

test("AOT validates nested graphs, tracks and expanded budgets", async () => {
  const leaf = new Board("Leaf", 40, 40);
  const leafShape = leaf.rect(0, 4, 4, 18, 18, 2, "EE8844");
  leaf.clip("Idle", 60, [[leafShape.id, 13, [[0, 4], [60, 10]]]], 1);
  const withHost = (props = {}, extra = []) => {
    const scene = new Board("Scene", 80, 60);
    scene.rect(0, 4, 4, 30, 20, 2, "4477EE");
    const host = scene.add(92, { 4: "Host", 5: 0, 13: 10, 14: 10, 197: 1, ...props });
    const ids = [];
    for (const [kind, values] of extra) {
      ids.push(scene.add(kind, typeof values === "function" ? values(host) : values));
    }
    return { scene, host, ids };
  };
  const { scene: cycle } = withHost({ 197: 0 });
  await assert.rejects(compile(cycle.bytes()), /nested artboard cycle/);
  await assert.rejects(compile(withHost({ 197: 0xffffffff }).scene.bytes()), /unassigned nested artboard/);
  await assert.rejects(compile(withHost({ 197: 5 }).scene.bytes()), /invalid nested artboard reference/);
  await assert.rejects(compile(packBoards([withHost({ 23: 1 }).scene, leaf])), /unsupported nested blend mode/);
  const many = withHost();
  many.ids.push(many.scene.add(96, { 5: many.host, 198: 0, 201: true }));
  many.ids.push(many.scene.add(96, { 5: many.host, 198: 0, 201: true }));
  await assert.rejects(compile(packBoards([many.scene, leaf])), /multiple nested animations/);
  const mix = withHost({}, [[96, host => ({ 5: host, 198: 0, 200: .5 })]]);
  await assert.rejects(compile(packBoards([mix.scene, leaf])), /unsupported nested mix/);
  const noHost = withHost({}, [[96, { 5: 1, 198: 0 }]]);
  await assert.rejects(compile(packBoards([noHost.scene, leaf])), /nested animation has no host/);
  const badClip = withHost({}, [[96, host => ({ 5: host, 198: 4 })]]);
  await assert.rejects(compile(packBoards([badClip.scene, leaf])), /invalid nested animation/);
  const machineLeaf = new Board("Machine leaf", 40, 40);
  machineLeaf.rect(0, 4, 4, 18, 18, 2, "EE8844");
  machineLeaf.add(53, { 55: "SM" });
  await assert.rejects(compile(packBoards([withHost().scene, machineLeaf])), /nested state machine/);
  const keyedAnim = withHost();
  const animation = keyedAnim.scene.add(96, { 5: keyedAnim.host, 198: 0, 201: true });
  keyedAnim.scene.clip("Bad", 60, [[animation, 199, [[0, 1], [60, 2]]]]);
  await assert.rejects(compile(packBoards([keyedAnim.scene, leaf])), /unsupported animated property 199/);
  const keyedHost = withHost();
  keyedHost.scene.clip("Bad", 60, [[keyedHost.host, 197, [[0, 1], [60, 2]]]]);
  await assert.rejects(compile(packBoards([keyedHost.scene, leaf])), /unsupported animated property 197/);
  const trackClean = new Board("Track clean", 40, 40);
  trackClean.rect(0, 4, 4, 18, 18, 2, "4477EE");
  const trackLeaf = new Board("Track leaf", 40, 40);
  const trackShape = trackLeaf.rect(0, 4, 4, 18, 18, 2, "EE8844");
  trackLeaf.clip("Idle", 60, [[trackShape.id, 13, [[0, 4], [60, 10]]]], 1);
  for (const property of [197, 199]) {
    const badTrack = new Board("Bad track " + property, 80, 60);
    badTrack.rect(0, 4, 4, 30, 20, 2, "4477EE");
    const host = badTrack.add(92, { 4: "Host", 5: 0, 13: 10, 14: 10, 197: 2 });
    const target = property === 199
      ? badTrack.add(96, { 5: host, 198: 0, 201: true })
      : host;
    badTrack.clip("Bad", 60, [[target, property, [[0, 1], [60, 2]]]], 1);
    await assert.rejects(compile(packBoards([trackClean, badTrack, trackLeaf]), { board: 0 }),
      new RegExp(`unsupported animated property ${property}`));
  }
  for (const kind of [95, 98]) {
    await assert.rejects(compile(withHost({}, [[kind, { 5: 0 }]]).scene.bytes()),
      new RegExp(`unsupported record ${kind}`));
  }
  const clean = new Board("Clean", 40, 40);
  clean.rect(0, 4, 4, 18, 18, 2, "4477EE");
  const broken = new Board("Broken", 40, 40);
  broken.add(92, { 5: 0, 197: 9 });
  await assert.rejects(compile(packBoards([clean, broken])), /invalid nested artboard reference/);
  const chain = Array.from({ length: 10 }, (_, i) => {
    const board = new Board("Chain " + i, 40, 40);
    if (i < 9) board.add(92, { 5: 0, 197: i + 1 });
    return board;
  });
  await assert.rejects(compile(packBoards(chain)), /nested artboard depth limit exceeded/);
  const wide = new Board("Wide", 40, 40);
  for (let i = 0; i < 129; i++) wide.add(92, { 5: 0, 197: 1 });
  await assert.rejects(compile(packBoards([wide, leaf])), /nested artboard instance limit exceeded/);
  const dense = new Board("Dense", 40, 40);
  for (let i = 0; i < 40; i++) dense.rect(0, i, 0, 4, 4, 1, "EE8844");
  const drawHosts = new Board("Draw hosts", 40, 40);
  for (let i = 0; i < 103; i++) drawHosts.add(92, { 5: 0, 197: 1 });
  await assert.rejects(compile(packBoards([drawHosts, dense])), /expanded draw budget exceeded/);
  const poseLeaf = new Board("Pose leaf", 40, 40);
  const poseTracks = [];
  for (let i = 0; i < 36; i++) {
    const box = poseLeaf.rect(0, 4 + i % 6 * 4, 4 + Math.floor(i / 6) * 4, 3, 3, 1, "EE8844");
    poseTracks.push([box.id, 13, [[0, 4 + i % 6 * 4], [60, 6 + i % 6 * 4]]]);
    poseTracks.push([box.id, 14, [[0, 4 + Math.floor(i / 6) * 4], [60, 6 + Math.floor(i / 6) * 4]]]);
    poseTracks.push([box.id, 15, [[0, 0], [60, 0.2]]]);
  }
  poseLeaf.clip("Move", 60, poseTracks, 1);
  const poseHosts = new Board("Pose hosts", 40, 40);
  for (let i = 0; i < 40; i++) {
    const host = poseHosts.add(92, { 5: 0, 13: 0, 14: 0, 197: 1 });
    poseHosts.add(96, { 5: host, 198: 0, 201: true });
  }
  await assert.rejects(compile(packBoards([poseHosts, poseLeaf])), /expanded pose budget exceeded/);
  const big = new Board("Big path", 40, 40);
  const points = Array.from({ length: 721 }, (_, i) => [i % 20, i % 17]);
  big.path(0, "00FF00", points);
  const geometryHosts = new Board("Geometry hosts", 40, 40);
  for (let i = 0; i < 60; i++) geometryHosts.add(92, { 5: 0, 197: 1 });
  await assert.rejects(compile(packBoards([geometryHosts, big])), /geometry limit exceeded/);
});

test("AOT nested child clocks stay isolated between players", async () => {
  const fixture = nestedFixture({ curved: true, rot: .2, loop: 2 });
  const { createPlayer, info } = await moduleFor(fixture, { static: true });
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  function snap(player) {
    player.draw(ctx);
    return Buffer.from(ctx.getImageData(0, 0, info.width, info.height).data);
  }
  const a = createPlayer(), b = createPlayer(), c = createPlayer();
  const initial = snap(a);
  assert.ok(initial.equals(snap(b)));
  a.advance(.37);
  const moved = snap(a);
  assert.ok(!moved.equals(initial));
  assert.ok(initial.equals(snap(c)));
  const same = createPlayer();
  same.advance(.37);
  assert.ok(moved.equals(snap(same)));
  b.advance(.11);
  const shifted = snap(b);
  assert.ok(!shifted.equals(initial));
  const matched = createPlayer();
  matched.advance(.11);
  assert.ok(shifted.equals(snap(matched)));
  a.dispose();
  b.advance(.2);
  assert.ok(!snap(b).equals(shifted));
  for (const p of [a, b, c, same, matched]) p.dispose();
});

test("AOT validates bone graphs, bindings, weights and budgets across boards", async () => {
  function rigBoard(extra) {
    const b = new Board("Rig", 120, 90);
    const root = b.add(41, { 5: 0, 90: 30, 91: 45, 89: 40, 15: 0 });
    const bone = b.add(40, { 5: root, 89: 30, 15: 0 });
    const shape = b.add(3, { 5: 0 });
    const path = b.add(16, { 5: shape, 32: 1 });
    const skin = b.add(43, skinProps(path, mat(2, 3, 0)));
    const t1 = b.add(44, tendonProps(skin, root, mat(30, 45, 0)));
    const t2 = b.add(44, tendonProps(skin, bone, mat(70, 45, 0)));
    const v1 = b.add(6, { 5: path, 24: 30, 25: 45, 84: 0, 85: 0, 86: 0, 87: 0 });
    const w1 = b.add(46, { 5: v1, 102: pack(255), 103: pack(1) });
    const v2 = b.add(6, { 5: path, 24: 50, 25: 45, 84: 0, 85: 0, 86: 0, 87: 0 });
    const w2 = b.add(46, { 5: v2, 102: pack(255), 103: pack(2) });
    b.paint(shape, "2D9CDB");
    if (extra) extra({ b, root, bone, shape, path, skin, t1, t2, v1, v2, w1, w2 });
    return b;
  }
  async function rejectsRig(build, pattern) {
    await assert.rejects(compile(build().bytes()),
      e => e instanceof CompileError && pattern.test(e.message));
  }
  const valid = rigBoard();
  const { createPlayer, info } = await moduleFor(valid.bytes(), { static: true });
  const player = createPlayer();
  player.draw(createCanvas(info.width, info.height).getContext("2d"));
  player.dispose();
  await rejectsRig(() => {
    const b = new Board("Bad bone parent", 80, 60);
    b.add(40, { 5: 0, 89: 10, 15: 0 });
    return b;
  }, /invalid bone parent/);
  await rejectsRig(() => {
    const b = new Board("Branch", 80, 60);
    const root = b.add(41, { 5: 0, 89: 20, 15: 0 });
    b.add(40, { 5: root, 89: 10, 15: 0 });
    b.add(40, { 5: root, 89: 10, 15: 0 });
    return b;
  }, /branching bone hierarchy/);
  await rejectsRig(() => {
    const b = new Board("Cycle", 80, 60);
    b.add(41, { 5: 2, 89: 20, 15: 0 });
    b.add(40, { 5: 1, 89: 10, 15: 0 });
    return b;
  }, /bone cycle/);
  await rejectsRig(() => {
    const b = new Board("Long chain", 80, 60);
    let parent = 0;
    for (let i = 0; i < 17; i++) {
      parent = b.add(i ? 40 : 41, i ? { 5: parent, 89: 10, 15: 0 } : { 5: 0, 89: 10, 15: 0 });
    }
    return b;
  }, /bone chain limit exceeded/);
  await rejectsRig(() => {
    const b = new Board("Too many bones", 80, 60);
    for (let i = 0; i < 129; i++) b.add(41, { 5: 0, 89: 10, 15: 0 });
    return b;
  }, /bone limit exceeded/);
  await rejectsRig(() => {
    const b = new Board("Too many tendons", 80, 60);
    const root = b.add(41, { 5: 0, 89: 10, 15: 0 });
    const shape = b.add(3, { 5: 0 });
    const path = b.add(16, { 5: shape, 32: 1 });
    const skin = b.add(43, skinProps(path, mat(0, 0, 0)));
    for (let i = 0; i < 65; i++) b.add(44, tendonProps(skin, root, mat(0, 0, 0)));
    return b;
  }, /tendon limit exceeded/);
  await rejectsRig(() => rigBoard(({ b, path, skin }) => {
    b.records[skin + 1][1] = { 5: path, 104: 0, 105: 0, 106: 0, 107: 0, 108: 0, 109: 0 };
  }), /singular skin transform/);
  await rejectsRig(() => rigBoard(({ b, t1 }) => {
    const p = b.records[t1 + 1][1];
    b.records[t1 + 1][1] = { 5: p[5], 95: p[95], 96: 0, 97: 0, 98: 0, 99: 0, 100: 0, 101: 0 };
  }), /singular tendon bind/);
  await rejectsRig(() => rigBoard(({ b, t1 }) => {
    b.records[t1 + 1][1][95] = 999;
  }), /invalid tendon bone/);
  await rejectsRig(() => rigBoard(({ b, w1 }) => {
    b.records[w1 + 1][1][103] = pack(3);
  }), /weight index out of range/);
  await rejectsRig(() => rigBoard(({ b, v1 }) => {
    b.add(46, { 5: v1, 102: pack(255), 103: pack(1) });
  }), /multiple weights on vertex/);
  await rejectsRig(() => rigBoard(({ b, path }) => {
    b.add(6, { 5: path, 24: 80, 25: 45, 84: 0, 85: 0, 86: 0, 87: 0 });
  }), /unweighted skinned vertex/);
  await rejectsRig(() => rigBoard(({ b, path }) => {
    b.add(5, { 5: path, 24: 80, 25: 45 });
  }), /unsupported skinned vertex/);
  await rejectsRig(() => rigBoard(({ b, path }) => {
    b.add(43, skinProps(path, mat(0, 0, 0)));
  }), /multiple skins on path/);
  await rejectsRig(() => rigBoard(({ b, shape }) => {
    b.add(4, { 5: shape, 20: 10, 21: 10 });
  }), /unsupported skinned shape/);
  await rejectsRig(() => rigBoard(({ b, v1 }) => {
    b.add(45, { 5: v1, 102: pack(255), 103: pack(1) });
  }), /unsupported record 45/);
  await rejectsRig(() => rigBoard(({ b, path }) => {
    const vertex = b.add(5, { 5: path, 24: 80, 25: 45 });
    b.add(46, { 5: vertex, 102: pack(255), 103: pack(1) });
  }), /unsupported cubic weight parent/);
  await rejectsRig(() => rigBoard(({ b, root }) => {
    b.clip("Bad", 60, [[root, 89, [[0, 40], [60, 50]]]]);
  }), /unsupported animated property 89/);
  await rejectsRig(() => rigBoard(({ b, bone }) => {
    b.clip("Bad", 60, [[bone, 91, [[0, 40], [60, 50]]]]);
  }), /unsupported animated property 91/);
  const clean = new Board("Clean", 40, 40);
  clean.rect(0, 4, 4, 18, 18, 2, "4477EE");
  const broken = new Board("Broken rig", 40, 40);
  broken.add(40, { 5: 0, 89: 10, 15: 0 });
  await assert.rejects(compile(packBoards([clean, broken]), { board: 0 }),
    e => e instanceof CompileError && /invalid bone parent/.test(e.message));
  const ik = new Board("IK", 80, 60);
  const ikBone = ik.add(41, { 5: 0, 89: 20, 15: 0 });
  ik.add(81, { 5: ikBone, 173: 0 });
  await assert.rejects(compile(ik.bytes()), /unsupported record 81/);
});

test("AOT skinned contours stay isolated between players", async () => {
  const fixture = boneChainBoard().bytes();
  const { createPlayer, info } = await moduleFor(fixture, { clip: 0 });
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  function snap(p) {
    p.draw(ctx);
    return Buffer.from(ctx.getImageData(0, 0, info.width, info.height).data);
  }
  const a = createPlayer(), b = createPlayer();
  const initial = snap(a);
  assert.ok(initial.equals(snap(b)));
  a.advance(.31);
  const moved = snap(a);
  assert.ok(!moved.equals(initial));
  assert.ok(initial.equals(snap(b)));
  const c = createPlayer();
  c.advance(.31);
  assert.ok(moved.equals(snap(c)));
  b.advance(.18);
  assert.ok(!snap(b).equals(initial));
  a.dispose();
  b.advance(.2);
  const after = snap(b);
  b.advance(.0);
  assert.ok(after.equals(snap(b)));
  for (const p of [a, b, c]) p.dispose();
});

test("AOT koi modules run without external files in an isolated directory", async t => {
  const dir = mkdtempSync(join(tmpdir(), "rive-koi-"));
  t.after(() => rmSync(dir, { force: true, recursive: true }));
  const cli = fileURLToPath(new URL("../tools/compile.mjs", import.meta.url));
  const input = fileURLToPath(new URL("../examples/koi.riv", import.meta.url));
  for (const [name, args] of [
    ["pond.mjs", ["--machine", "0"]],
    ["red.mjs", ["--board", "1", "--clip", "0"]],
  ]) {
    execFileSync(process.execPath, [cli, input, "-o", name, ...args], { cwd: dir });
  }
  assert.deepEqual(readdirSync(dir).sort(), ["pond.mjs", "red.mjs"]);
  const isolated = execFileSync(process.execPath, ["--input-type=module", "--eval", `
    import { createPlayer as pond } from "./pond.mjs";
    import { createPlayer as red } from "./red.mjs";
    let transforms = 0;
    const make = () => {
      const ctx = new Proxy({
        canvas: { width: 960, height: 600 },
        transform() { transforms++; },
      }, { get: (obj, key) => obj[key] ?? (() => ctx) });
      return ctx;
    };
    const p = pond(), q = red();
    p.advance(.89); p.draw(make());
    q.advance(.73); q.draw(make());
    const clips = [p.current().clips[0], q.current().clips[0]];
    p.dispose(); q.dispose();
    console.log(JSON.stringify([clips, transforms > 0]));
  `], { cwd: dir, encoding: "utf8" });
  const [clips, drew] = JSON.parse(isolated.trim());
  assert.deepEqual(clips, [0, 0]);
  assert.equal(drew, true);
});

function entryEventBoard(names, { mixed = false } = {}) {
  const b = new Board("Entry events", 160, 80);
  const box = b.rect(0, 10, 10, 60, 40, 0, "3366CC");
  const other = b.group("Other", 110, 50);
  b.rect(other, 0, 0, 20, 20, 0, "CC6633");
  const events = names.map(name => b.add(128, { 4: name, 5: 0 }));
  b.clip("Idle", 60, [[box.id, 13, [[0, 10]]]], 0);
  if (mixed) b.clip("Still", 60, [[other, 13, [[0, 110], [30, 120]]]], 1);
  b.add(53, { 55: "SM" });
  b.add(58, { 138: "next" });
  b.add(58, { 138: "back" });
  b.add(57);
  b.add(61, { 149: 0 });
  b.add(65, { 151: 1 });
  b.add(68, { 155: 0 });
  b.add(61, { 149: 0 });
  for (const id of events) b.add(169, { 392: id, 393: 0 });
  b.add(65, { 151: 0 });
  b.add(68, { 155: 1 });
  b.add(63);
  b.add(65, { 151: 0 });
  if (mixed) {
    b.add(57);
    b.add(61, { 149: 1 });
    b.add(65, { 151: 1 });
    b.add(68, { 155: 0 });
    b.add(61, { 149: 1 });
    b.add(63);
    b.add(65, { 151: 0 });
  }
  return b;
}

function eventMachineBoard(mutate) {
  const b = new Board("Event case", 120, 60);
  const shape = b.rect(0, 10, 10, 80, 30, 0, "3366CC");
  const event = b.add(128, { 4: "Hit", 5: 0 });
  b.clip("Idle", 60, [[shape.id, 13, [[0, 10]]]], 0);
  b.add(53, { 55: "SM" });
  b.add(58, { 138: "go" });
  b.add(57);
  b.add(61, { 149: 0 });
  b.add(65, { 151: 1 });
  b.add(68, { 155: 0 });
  b.add(61, { 149: 0 });
  mutate(b, event, shape);
  b.add(63);
  b.add(65, { 151: 0 });
  return b;
}

test("AOT compiles the gate event, endpoints, repeated reads and fresh instances", async () => {
  for (const [threshold, below] of [[0.75, 0.749], [0.9, 0.899]]) {
    const bytes = gateBytes(threshold);
    const { code } = await compile(bytes, { machine: 0 });
    assert.doesNotMatch(code, /(?:\bimport\b|loadRive|WebAssembly|fetch\(|eval\()/);
    assert.ok(!code.includes(bytes.toString("base64")));
    const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
    const a = createPlayer(), b = createPlayer();
    const ctx = createCanvas(info.width, info.height).getContext("2d");
    assert.deepEqual(a.current().events, []);
    assert.deepEqual(a.current().contributions, []);
    a.draw(ctx);
    a.draw(ctx);
    assert.deepEqual(a.current().events, []);
    a.input(0, below);
    a.input(1, 1);
    assert.deepEqual(a.current().events, []);
    a.advance(0);
    a.input(0, threshold);
    assert.deepEqual(a.current().events, []);
    a.input(1, 1);
    assert.deepEqual(a.current().events, ["Success"]);
    assert.deepEqual(a.current().contributions, []);
    assert.deepEqual(b.current().events, []);
    const copied = a.current().events;
    copied.push("Mutated");
    assert.deepEqual(a.current().events, ["Success"]);
    a.draw(ctx);
    assert.deepEqual(a.current().events, ["Success"]);
    a.advance(0);
    assert.deepEqual(a.current().events, []);
    b.input(0, threshold);
    b.input(1, 1);
    assert.deepEqual(b.current().events, ["Success"]);
    assert.deepEqual(a.current().events, []);
    a.dispose();
    b.dispose();
  }
});

test("AOT gate click matches trigger input and MoonBit immediate timing", async () => {
  const bytes = gateBytes(0.75);
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  const click = createPlayer();
  click.input(0, 0.75);
  assert.equal(click.pointerDown(160, 80), false);
  assert.equal(click.pointerUp(160, 80), true);
  assert.deepEqual(click.current().events, ["Success"]);
  assert.deepEqual(click.current().contributions, []);
  click.advance(0);
  assert.deepEqual(click.current().events, []);
  click.dispose();
  const low = createPlayer();
  low.input(0, 0.5);
  assert.equal(low.pointerDown(160, 80), false);
  assert.equal(low.pointerUp(160, 80), true);
  assert.deepEqual(low.current().events, []);
  low.dispose();
  const movie = new Movie(bytes);
  movie.select(0, -1, 0);
  const p = createPlayer();
  movie.input(0, 0.75);
  p.input(0, 0.75);
  assert.deepEqual(movie.events().map(event => event.name), []);
  assert.deepEqual(p.current().events, []);
  movie.input(1, 1);
  p.input(1, 1);
  assert.deepEqual(p.current().events, ["Success"]);
  assert.deepEqual(p.current().events, movie.events().map(event => event.name));
  p.advance(0);
  movie.advance(0);
  assert.deepEqual(p.current().events, []);
  assert.deepEqual(movie.events().map(event => event.name), []);
  p.dispose();
  movie.dispose();
});

test("AOT reports authored entry events with untrusted Unicode names on repeated entries", async () => {
  const names = ['";globalThis.riveEventRan=true;//</script> 成功', "第二次 \"quoted\""];
  const bytes = entryEventBoard(names).bytes();
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  assert.equal(globalThis.riveEventRan, undefined);
  const p = createPlayer();
  assert.deepEqual(p.current().events, []);
  p.input(0, 1);
  assert.deepEqual(p.current().events, names);
  assert.deepEqual(p.current().contributions, []);
  p.input(1, 1);
  assert.deepEqual(p.current().events, []);
  p.input(0, 1);
  assert.deepEqual(p.current().events, names);
  p.dispose();
  assert.equal(globalThis.riveEventRan, undefined);
});

test("AOT event layers keep plain layers and contribution arrays separate", async () => {
  const names = ["First", "Second"];
  const bytes = entryEventBoard(names, { mixed: true }).bytes();
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  const p = createPlayer();
  assert.deepEqual(p.current().events, []);
  assert.deepEqual(p.current().contributions, []);
  assert.deepEqual(p.current().clips, [0, 1]);
  p.input(0, 1);
  assert.deepEqual(p.current().events, names);
  assert.deepEqual(p.current().contributions, []);
  assert.deepEqual(p.current().clips, [0, 1]);
  p.advance(0.5);
  assert.deepEqual(p.current().events, []);
  assert.deepEqual(p.current().contributions, []);
  p.input(1, 1);
  assert.deepEqual(p.current().events, []);
  assert.deepEqual(p.current().contributions, []);
  p.input(0, 1);
  assert.deepEqual(p.current().events, names);
  p.dispose();
});

test("eventless AOT plans keep the old current shape", async () => {
  const b = new Board("Plain", 40, 40);
  b.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const bytes = b.bytes();
  const { createPlayer } = await moduleFor(bytes, { static: true });
  const p = createPlayer();
  assert.deepEqual(Object.keys(p.current()).sort(),
    ["clips", "contributions", "frames", "inputs", "rates"]);
  p.dispose();
});

test("AOT caps reported entry events at the player queue bound", async () => {
  const names = Array.from({ length: 257 }, (_, i) => `Event ${i}`);
  const bytes = entryEventBoard(names).bytes();
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  const a = createPlayer(), b = createPlayer();
  assert.deepEqual(a.current().events, []);
  a.input(0, 1);
  assert.equal(a.current().events.length, 256);
  assert.deepEqual(a.current().events, names.slice(0, 256));
  assert.deepEqual(a.current().contributions, []);
  assert.deepEqual(b.current().events, []);
  b.input(0, 1);
  assert.equal(b.current().events.length, 256);
  assert.deepEqual(b.current().events, names.slice(0, 256));
  a.dispose();
  b.dispose();
});

test("AOT rejects unsupported event records, scopes and firing rules", async () => {
  for (const kind of [131, 407]) {
    const b = new Board("Other event", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    b.add(kind, { 4: "Other", 5: 0 });
    await assert.rejects(compile(b.bytes()), new RegExp(`unsupported record ${kind}`));
  }
  for (const kind of [127, 129, 130, 592, 613, 616]) {
    const b = new Board("Payload", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    const event = b.add(128, { 4: "Payload", 5: 0 });
    b.add(kind, { 4: "p", 5: event });
    await assert.rejects(compile(b.bytes()), new RegExp(`unsupported record ${kind}`));
  }
  {
    const b = new Board("Listener fire", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    b.add(128, { 4: "Hit", 5: 0 });
    b.add(168, { 389: 0 });
    await assert.rejects(compile(b.bytes()), /unsupported\b.*\bListenerFireEvent\b/);
  }
  {
    const b = new Board("Parent", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    const group = b.group("Group", 0, 0);
    b.add(128, { 4: "Hit", 5: group });
    await assert.rejects(compile(b.bytes()), /unsupported event parent/);
  }
  {
    const b = new Board("Empty name", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    b.add(128, { 4: "", 5: 0 });
    await assert.rejects(compile(b.bytes()), /invalid event name/);
  }
  {
    const b = new Board("Long name", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    b.add(128, { 4: "x".repeat(4097), 5: 0 });
    await assert.rejects(compile(b.bytes()), /out-of-range property value/);
  }
  {
    const b = new Board("Extra prop", 120, 60);
    b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    b.add(128, { 4: "Hit", 5: 0, 13: 1 });
    await assert.rejects(compile(b.bytes()), /unsupported property 13/);
  }
  {
    const b = eventMachineBoard((board, event) => board.add(169, { 392: event, 393: 1 }));
    await assert.rejects(compile(b.bytes()), /unsupported exit fire event/);
  }
  {
    const b = eventMachineBoard((board, event) => {
      board.add(65, { 151: 0 });
      board.add(68, { 155: 0 });
      board.add(169, { 392: event, 393: 0 });
    });
    await assert.rejects(compile(b.bytes()), /unsupported transition fire event/);
  }
  {
    const b = eventMachineBoard((board, event, shape) => board.add(169, { 392: shape.id, 393: 0 }));
    await assert.rejects(compile(b.bytes()), /invalid event reference/);
  }
  for (const id of [0, 999]) {
    const b = eventMachineBoard(board => board.add(169, { 392: id, 393: 0 }));
    await assert.rejects(compile(b.bytes()), /invalid event reference/);
  }
  {
    const b = eventMachineBoard(board => board.add(169, { 393: 0 }));
    await assert.rejects(compile(b.bytes()), /invalid event reference/);
  }
  {
    const b = eventMachineBoard((board, event, shape) => {
      board.add(114, { 224: shape.id, 225: 6 });
      board.add(169, { 392: event, 393: 0 });
    });
    await assert.rejects(compile(b.bytes()), /unsupported listener fire event/);
  }
  {
    const b = eventMachineBoard((board, event, shape) => {
      board.add(114, { 224: shape.id, 225: 5 });
      board.add(169, { 392: event, 393: 0 });
    });
    await assert.rejects(compile(b.bytes()), /unsupported pointer listener/);
  }
  for (const kind of [62, 63]) {
    const b = new Board("Target state", 120, 60);
    const shape = b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    const event = b.add(128, { 4: "Hit", 5: 0 });
    b.clip("Idle", 60, [[shape.id, 13, [[0, 10]]]], 0);
    b.add(53, { 55: "SM" });
    b.add(57);
    b.add(61, { 149: 0 });
    b.add(kind);
    b.add(169, { 392: event, 393: 0 });
    if (kind !== 63) b.add(63);
    b.add(65, { 151: 0 });
    await assert.rejects(compile(b.bytes()), /unsupported event target state/);
  }
  const plain = new Board("Plain", 60, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const child = new Board("Child event", 40, 40);
  child.rect(0, 5, 5, 20, 20, 0, "3366CC");
  child.add(128, { 4: "Nested", 5: 0 });
  await assert.rejects(compile(packBoards([plain, child])),
    /unsupported event outside selected artboard/);
  const root = new Board("Root host", 80, 60);
  root.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  root.add(92, { 5: 0, 197: 1 });
  await assert.rejects(compile(packBoards([root, child]), { board: 0 }),
    /unsupported event outside selected artboard/);
  {
    const b = new Board("Machines", 120, 60);
    const shape = b.rect(0, 10, 10, 80, 30, 0, "3366CC");
    const event = b.add(128, { 4: "Hit", 5: 0 });
    b.clip("Idle", 60, [[shape.id, 13, [[0, 10]]]], 0);
    b.add(53, { 55: "First" });
    b.add(57);
    b.add(61, { 149: 0 });
    b.add(63);
    b.add(65, { 151: 0 });
    b.add(53, { 55: "Second" });
    b.add(57);
    b.add(61, { 149: 0 });
    b.add(169, { 392: event, 393: 0 });
    b.add(63);
    b.add(65, { 151: 0 });
    await assert.rejects(compile(b.bytes(), { machine: 0 }),
      /unsupported event outside selected machine/);
  }
  const childFire = new Board("Child fire", 40, 40);
  childFire.rect(0, 5, 5, 20, 20, 0, "3366CC");
  childFire.add(53, { 55: "SM" });
  childFire.add(57);
  childFire.add(61, { 149: 0 });
  childFire.add(63);
  childFire.add(65, { 151: 0 });
  childFire.add(169, { 392: 0, 393: 0 });
  await assert.rejects(compile(packBoards([plain, childFire])),
    /unsupported event outside selected artboard/);
});
