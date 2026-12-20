import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../aot/compile.mjs";
import { Board, packBoards, rgb } from "../tools/artboards/format.mjs";
import { drawFrame } from "../web/canvas.mjs";
import { Movie } from "../web/runtime.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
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

function equalFrame(p, ctx, picture, pixels) {
  const { clips, frames, rates, inputs, contributions } = picture;
  const before = p.current();
  assert.deepEqual(before, { clips, frames, rates, inputs, contributions });
  const { width, height } = ctx.canvas;
  p.draw(ctx);
  const actual = ctx.getImageData(0, 0, width, height).data;
  assert.ok(Buffer.from(actual).equals(Buffer.from(pixels)), `pixel mismatch at frames ${frames}`);
  assert.deepEqual(p.current(), before);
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

// Why: the pointer timing, transition boundaries and successive zero-time
// blends below differ even when two animations have identical first pictures.
const cases = [
  ["signal", () => example("signal"), {}, [
    {}, { click: [480, 300], dt: .16 }, { dt: .16 }, { click: [480, 300], dt: .13 }, { dt: .2 },
  ]],
  ["light_switch", () => load("light_switch.riv"), {}, [
    {}, { click: [150, 258], dt: .1 }, { dt: .1 }, { click: [150, 258], dt: .1 }, { dt: .1 },
  ]],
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

for (const [name, bytesFor, options, sequence] of cases) {
  test(`AOT ${name} matches the player and official renderer`, async () => {
    const bytes = bytesFor();
    const { info, createPlayer } = await moduleFor(bytes, options);
    const p = createPlayer();
    const canvas = createCanvas(info.width, info.height);
    const ctx = canvas.getContext("2d");
    const steps = sequence.map(({ dt = 0, click, input }) => ({
      dt, input,
      update(_, movie, state) {
        if (options.static) movie.selectStatic(info.board);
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
        equalFrame(p, ctx, picture, pixels);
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
    [example("koi"), {}, /NestedArtboard/],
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
