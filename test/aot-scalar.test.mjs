import assert from "node:assert/strict";
import test from "node:test";
import { runInNewContext } from "node:vm";
import { parseHTML } from "linkedom";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { generate } from "../packages/aot/source.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, stored, write } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const scalarWrite = records =>
  write(records, id => id === 555 ? "color"
    : id === 593 ? "bool"
    : id === 757 || id === 758 ? "uint"
    : stored(id));
const record = (b, kind, index = 0) => b.records.filter(([k]) => k === kind)[index][1];

function insertDirectives(b, entries) {
  const ordered = entries.map(({ after, props }) => ({ index: after + 2, props }))
    .sort((a, b) => b.index - a.index);
  for (const { index, props } of ordered) b.records.splice(index, 0, [447, props]);
}

function finishModel(board, prefix, alter, ids) {
  board.records.splice(1, 0, ...prefix);
  if (alter) alter(board, ids);
  return scalarWrite(board.records);
}

function addMachine(b) {
  b.add(53, { 55: "State Machine 1" });
  b.add(57, { 138: "Layer 1" });
  b.add(62);
  b.add(63);
  b.add(65, { 151: 2 });
  b.add(61, { 149: 0 });
  b.add(64);
}

function colorBoard({
  path = "col", initial = 0xff223344, model = "VM", instance = "",
  name = "Scalar color", view = 0, alter, omitInitial = false,
} = {}) {
  const b = new Board(name, 180, 100, { 196: false, 236: 0, 583: view });
  const box = b.rect(0, 20, 15, 80, 50, 4, "3355AA");
  b.clip("Timeline 1", 60, [], 0);
  addMachine(b);
  insertDirectives(b, [{ after: box.color, props: { 586: 37, 588: [0, 0] } }]);
  const instanceProps = { 566: 0 };
  if (instance !== undefined) instanceProps[4] = instance;
  const value = { 554: 0 };
  if (!omitInitial) value[555] = initial;
  const prefix = [
    [435, { 557: model }],
    [440, { 557: path }],
    [437, instanceProps],
    [426, value],
  ];
  return finishModel(b, prefix, alter, { box });
}

function soloBoard({
  colorPath = "col", numberPath = "soloIndex", colorInitial = 0xff000000,
  numberInitial = 0, numberFirst = true, multiPaint = false, active = 0,
  name = "Scalar solo", alter,
} = {}) {
  const b = new Board(name, 240, 180, { 196: false, 236: 0, 583: 0 });
  const solo = b.add(147, { 4: "Solo", 5: 0, 13: 20, 14: 20 });
  const first = b.add(3, { 5: solo, 13: 20, 14: 20 });
  b.add(7, { 5: first, 20: 60, 21: 60 });
  const fill = b.add(20, { 5: first });
  const firstColor = b.add(18, { 5: fill, 37: 0xffcc3333 });
  let extraPaint = null;
  if (multiPaint) {
    const secondFill = b.add(20, { 5: first });
    extraPaint = b.add(18, { 5: secondFill, 37: 0xff33aa66 });
  }
  const second = b.add(3, { 5: solo, 13: 110, 14: 20 });
  b.add(7, { 5: second, 20: 60, 21: 60 });
  const secondFill = b.add(20, { 5: second });
  const secondColor = b.add(18, { 5: secondFill, 37: 0xff3366cc });
  b.records[solo + 1][1][296] = active === 0 ? first : second;
  b.clip("Timeline 1", 60, [], 0);
  addMachine(b);
  const numberIndex = numberFirst ? 0 : 1;
  const colorIndex = numberFirst ? 1 : 0;
  insertDirectives(b, [
    { after: solo, props: { 586: 296, 588: [0, numberIndex] } },
    { after: firstColor, props: { 586: 37, 588: [0, colorIndex] } },
    { after: secondColor, props: { 586: 37, 588: [0, colorIndex] } },
  ]);
  const properties = numberFirst
    ? [[431, { 557: numberPath }], [440, { 557: colorPath }]]
    : [[440, { 557: colorPath }], [431, { 557: numberPath }]];
  const prefix = [
    [435, { 557: "Main" }],
    ...properties,
    [437, { 4: "Instance", 566: 0 }],
    [426, { 554: colorIndex, 555: colorInitial }],
    [442, { 554: numberIndex, 575: numberInitial }],
  ];
  return finishModel(b, prefix, alter, {
    solo, first, second, firstColor, secondColor, extraPaint,
  });
}

function timedBoard({
  numberFirst = false, colorPath = "col", numberPath = "xPos",
  colorInitial, numberInitial = 20, converter = {}, alter,
} = {}) {
  const b = new Board("Timed scalar", 240, 120, { 196: false, 236: 0, 583: 0 });
  const box = b.rect(0, 20, 15, 80, 50, 4, "3355AA");
  b.clip("Timeline 1", 60, [], 0);
  addMachine(b);
  const colorIndex = numberFirst ? 1 : 0;
  const numberIndex = numberFirst ? 0 : 1;
  insertDirectives(b, [
    { after: box.id, props: { 586: 13, 588: [0, numberIndex], 660: 0 } },
    { after: box.color, props: { 586: 37, 588: [0, colorIndex], 660: 0 } },
  ]);
  const properties = numberFirst
    ? [[431, { 557: numberPath }], [440, { 557: colorPath }]]
    : [[440, { 557: colorPath }], [431, { 557: numberPath }]];
  const colorValue = { 554: colorIndex };
  if (colorInitial !== undefined) colorValue[555] = colorInitial;
  const prefix = [
    [534, { 662: "time-interpolator", ...converter }],
    [435, { 557: "vm" }],
    ...properties,
    [437, { 4: "Instance", 566: 0 }],
    [442, { 554: numberIndex, 575: numberInitial }],
    [426, colorValue],
  ];
  b.records.splice(1, 0, ...prefix);
  if (alter) alter(b, { shape: box.id, color: box.color });
  return scalarWrite(b.records);
}

const frameKeys = ["clips", "frames", "rates", "inputs", "contributions"];
function assertFrame(actual, expected, label) {
  for (const key of frameKeys) assert.deepEqual(actual[key], expected[key], `${label} ${key}`);
}

async function drivePair(bytes, { label, tokens, paths = null, painted = true, empty = [], inspect }) {
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const player = createPlayer(), movie = new Movie(bytes);
  movie.select(0, -1, 0);
  movie.advance(0);
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctx = createCanvas(width, height).getContext("2d");
  const reference = createCanvas(width, height).getContext("2d");
  const emptyFrames = new Set(empty);
  const allPaths = paths ?? [info.color && { path: info.color.path, kind: "color" },
    info.number && { path: info.number.path, kind: "number" }].filter(Boolean);
  try {
    for (const [index, token] of tokens.entries()) {
      if (token.color) {
        const { path, value } = token.color;
        player.vmSetColor(path, value);
        movie.vmSetColor(path, value);
      }
      if (token.number) {
        const { path, value } = token.number;
        player.vmSetNumber(path, value);
        movie.vmSetNumber(path, value);
      }
      if (!token.color && !token.number) {
        player.advance(token.advance ?? token);
        movie.advance(token.advance ?? token);
      }
      const picture = movie.picture(), current = player.current();
      for (const { path, kind } of allPaths) {
        const expected = movie.vmGet(path)[kind];
        assert.equal(player.vmGet(path), expected, `${label} step ${index} ${path}`);
      }
      assertFrame(current, picture, `${label} step ${index}`);
      inspect?.(index, movie, current);
      if (painted) {
        player.draw(ctx);
        drawFrame(reference, movie.board, picture);
        const actual = Buffer.from(ctx.getImageData(0, 0, width, height).data);
        const expected = Buffer.from(reference.getImageData(0, 0, width, height).data);
        assert.ok(actual.equals(expected), `${label} step ${index} pixels`);
        if (emptyFrames.has(index)) {
          assert.ok(actual.every(byte => byte === 0), `${label} step ${index} transparent pixels`);
        } else {
          assert.ok(actual.some((byte, i) => i % 4 === 3 && byte !== 0),
            `${label} step ${index} nonempty pixels`);
        }
      }
    }
  } finally {
    player.dispose();
    movie.dispose();
  }
  return info;
}

function compareSteps(path, entries) {
  return [{ dt: 0 }, ...entries.map(({ kind, value, dt = 0 }) => ({
    dt,
    update(vm, movie) {
      if (kind === "color") {
        vm.color(path).value = value >>> 0;
        movie.vmSetColor(path, value);
      } else {
        vm.number(path).value = value;
        movie.vmSetNumber(path, value);
      }
    },
  }))];
}

test("AOT pinned scripted color controls expose deferred unsigned writes", async () => {
  const bytes = load("scripted_color.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  assert.deepEqual(info.color, { path: "colorProp", initial: 4279244134 });
  assert.equal(info.number, undefined);
  assert.equal(Object.isFrozen(info.color), true);
  assert.equal(Object.isFrozen(info), true);
  const a = createPlayer(), b = createPlayer();
  try {
    assert.equal(a.vmGet("colorProp"), 4279244134);
    assert.equal(a.vmGet("_missing"), null);
    assert.throws(() => a.vmSetNumber("colorProp", 1), RangeError);
    assert.throws(() => a.vmSetNumber("_missing", 1), RangeError);
    assert.equal(a.vmGet("colorProp"), 4279244134);
    for (const value of [-1, 0x100000000, 1.5, NaN, Infinity, "0", null, undefined, true]) {
      assert.throws(() => a.vmSetColor("colorProp", value), RangeError);
      assert.equal(a.vmGet("colorProp"), 4279244134);
    }
    assert.throws(() => a.vmSetColor("_missing", 0), RangeError);
    const before = a.current();
    a.vmSetColor("colorProp", 0x80112233);
    assert.equal(a.vmGet("colorProp"), 0x80112233);
    assert.deepEqual(a.current(), before, "write does not advance the scene");
    assert.equal(b.vmGet("colorProp"), 4279244134);
    a.current();
    a.vmGet("colorProp");
    assert.deepEqual(a.current(), before, "reads do not consume pending writes");
    a.advance(0);
    assert.equal(a.vmGet("colorProp"), 0x80112233);
    assert.equal(b.vmGet("colorProp"), 4279244134);
    b.vmSetColor("colorProp", 0);
    assert.equal(b.vmGet("colorProp"), 0);
    b.vmSetColor("colorProp", 0xffffffff);
    assert.equal(b.vmGet("colorProp"), 0xffffffff);
  } finally {
    a.dispose();
    b.dispose();
  }
  for (const call of [() => a.advance(0), () => a.current(), () => a.vmGet("colorProp"),
    () => a.vmSetColor("colorProp", 1), () => a.vmSetNumber("colorProp", 1)]) {
    assert.throws(call, /disposed/);
  }
  const tokens = [
    { color: { path: "colorProp", value: 0xff445566 } },
    0,
    { color: { path: "colorProp", value: 0x00000000 } },
    0,
    { color: { path: "colorProp", value: 0x01000000 } },
    0,
    { color: { path: "colorProp", value: 0x80ffaa11 } },
    0,
    .05,
  ];
  await drivePair(bytes, { label: "scripted_color", tokens, empty: [3, 4] });
  const metrics = await compare(bytes, {
    machine: 0, bind: true,
    steps: compareSteps("colorProp", [
      { kind: "color", value: 0xff445566 },
      { kind: "color", value: 0x01000000, dt: 0 },
      { kind: "color", value: 0x80ffaa11, dt: .05 },
      { kind: "color", value: 0xffffffff, dt: 0 },
    ]),
  });
  assertStrictPixels("scripted_color", metrics);
});

test("AOT pinned collapsable Solo and color controls match both renderers", async () => {
  const bytes = load("collapsable_data_binding.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  assert.deepEqual(info.color, { path: "col", initial: 4278190080 });
  assert.deepEqual(info.number, { path: "soloIndex", initial: 0, options: 2 });
  assert.equal(Object.isFrozen(info.color), true);
  assert.equal(Object.isFrozen(info.number), true);
  const a = createPlayer(), b = createPlayer();
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctxA = createCanvas(width, height).getContext("2d");
  const ctxB = createCanvas(width, height).getContext("2d");
  const snap = (player, ctx) => {
    ctx.clearRect(0, 0, width, height);
    player.draw(ctx);
    return Buffer.from(ctx.getImageData(0, 0, width, height).data);
  };
  try {
    assert.equal(a.vmGet("soloIndex"), 0);
    assert.equal(a.vmGet("col"), 0xff000000);
    assert.equal(a.vmGet("_missing"), null);
    for (const value of [-1, -0.5, 1.5, 0.4999999999, 2147483648, Infinity, NaN, "1", null, true]) {
      assert.throws(() => a.vmSetNumber("soloIndex", value), RangeError);
      assert.equal(a.vmGet("soloIndex"), 0);
    }
    for (const value of [-1, 0x100000000, 0.5, NaN, "1", null, true]) {
      assert.throws(() => a.vmSetColor("col", value), RangeError);
      assert.equal(a.vmGet("col"), 0xff000000);
    }
    assert.throws(() => a.vmSetNumber("col", 1), RangeError);
    assert.throws(() => a.vmSetColor("soloIndex", 1), RangeError);
    const initial = snap(a, ctxA);
    a.vmSetNumber("soloIndex", 1);
    assert.equal(a.vmGet("soloIndex"), 1);
    assert.ok(snap(a, ctxA).equals(initial), "Solo write waits for advance");
    assert.equal(b.vmGet("soloIndex"), 0);
    a.advance(0);
    const second = snap(a, ctxA);
    assert.ok(!second.equals(initial), "zero advance selects the second option");
    assert.ok(snap(b, ctxB).equals(initial), "players keep separate Solo selection");
    a.vmSetNumber("soloIndex", 999);
    assert.equal(a.vmGet("soloIndex"), 999);
    a.advance(0);
    assert.ok(snap(a, ctxA).equals(second), "out-of-range positive index keeps prior selection");
    a.vmSetNumber("soloIndex", 2147483647);
    assert.equal(a.vmGet("soloIndex"), 2147483647);
    a.advance(0);
    assert.ok(snap(a, ctxA).equals(second), "signed Int32 miss keeps prior selection");
    a.vmSetColor("col", 0x8044aa22);
    b.vmSetNumber("soloIndex", 0);
    assert.equal(a.vmGet("col"), 0x8044aa22);
    assert.equal(b.vmGet("soloIndex"), 0);
    assert.ok(snap(a, ctxA).equals(second), "pending writes do not change prior drawing");
    a.vmSetNumber("soloIndex", 0);
    a.vmSetColor("col", 0xff33cc99);
    assert.equal(a.vmGet("soloIndex"), 0);
    assert.equal(a.vmGet("col"), 0xff33cc99);
    a.advance(0);
    const changed = snap(a, ctxA);
    assert.ok(!changed.equals(initial) && !changed.equals(second));
    b.advance(0);
    assert.ok(snap(b, ctxB).equals(initial), "independent player keeps its own writes");
  } finally {
    a.dispose();
    b.dispose();
  }
  for (const call of [() => a.advance(0), () => a.current(), () => a.vmGet("col"),
    () => a.vmSetColor("col", 1), () => a.vmSetNumber("soloIndex", 1)]) {
    assert.throws(call, /disposed/);
  }
  const tokens = [
    0,
    { color: { path: "col", value: 0x8044aa22 } },
    { number: { path: "soloIndex", value: 1 } },
    0, .05,
    { number: { path: "soloIndex", value: 999 } },
    0,
    { color: { path: "col", value: 0xff33cc99 }, number: { path: "soloIndex", value: 0 } },
    0, .05,
  ];
  await drivePair(bytes, { label: "collapsable_data_binding", tokens });
  const metrics = await compare(bytes, {
    machine: 0, bind: true,
    steps: [
      { dt: 0 },
      {
        dt: 0,
        update(vm, movie) {
          vm.color("col").value = 0x8044aa22;
          movie.vmSetColor("col", 0x8044aa22);
          vm.number("soloIndex").value = 1;
          movie.vmSetNumber("soloIndex", 1);
        },
      },
      { dt: .05 },
      {
        dt: 0,
        update(vm, movie) {
          vm.number("soloIndex").value = 99;
          movie.vmSetNumber("soloIndex", 99);
        },
      },
      { dt: 0 },
      {
        dt: 0,
        update(vm, movie) {
          vm.color("col").value = 0xff33cc99;
          movie.vmSetColor("col", 0xff33cc99);
          vm.number("soloIndex").value = 0;
          movie.vmSetNumber("soloIndex", 0);
        },
      },
      { dt: .05 },
    ],
  });
  assertStrictPixels("collapsable_data_binding", metrics);
});

test("AOT scalar templates accept unnamed Solo options, reversed property order and multiple paints", async () => {
  const cases = [
    {
      label: "color only", bytes: colorBoard({ path: "颜色", initial: 0x00000000 }),
      path: "颜色", initial: 0, number: undefined,
    },
    {
      label: "solo reversed properties", bytes: soloBoard({
        colorPath: "tint", numberPath: "choice", numberFirst: false,
        colorInitial: 0x80aa5511, numberInitial: 1, active: 0,
      }),
      path: "tint", initial: 0x80aa5511,
      number: { path: "choice", initial: 1, options: 2 },
    },
    {
      label: "solo multiple paints", bytes: soloBoard({
        multiPaint: true, numberInitial: 0,
      }),
      path: "col", initial: 0xff000000,
      number: { path: "soloIndex", initial: 0, options: 2 },
    },
    {
      label: "solo active second", bytes: soloBoard({ active: 1, numberInitial: 0 }),
      path: "col", initial: 0xff000000,
      number: { path: "soloIndex", initial: 0, options: 2 },
    },
  ];
  for (const { label, bytes, path, initial, number } of cases) {
    const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
    assert.deepEqual(info.color, { path, initial }, label);
    if (number === undefined) assert.equal(info.number, undefined, label);
    else assert.deepEqual(info.number, number, label);
    const p = createPlayer();
    try {
      assert.equal(p.vmGet(path), initial, label);
      p.vmSetColor(path, 0x80ff1122);
      p.advance(0);
      assert.equal(p.vmGet(path), 0x80ff1122, label);
      if (number) {
        assert.equal(p.vmGet(number.path), number.initial, label);
        p.vmSetNumber(number.path, 1);
        p.advance(0);
        assert.equal(p.vmGet(number.path), 1, label);
        p.vmSetNumber(number.path, 2);
        p.advance(0);
      }
    } finally {
      p.dispose();
    }
    const tokens = number
      ? [{ number: { path: number.path, value: 1 } }, 0,
        { color: { path, value: 0x80123456 } }, 0]
      : [{ color: { path, value: 0x80123456 } }, 0];
    await drivePair(bytes, {
      label, tokens, empty: !number && (initial >>> 24) === 0 ? [0] : [],
    });
  }
});

test("AOT scalar helper is emitted only for scalar programs", () => {
  const prelude = {
    core: "/*core*/", scalar: "/*scalar*/", boolean: "/*boolean*/", timed: "/*timed*/",
  };
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const plainCode = generate(plain.bytes(), { static: true }, prelude).contents;
  assert.ok(!plainCode.includes("/*scalar*/"));
  assert.ok(!plainCode.includes("/*timed*/"));
  assert.ok(!plainCode.includes("scalarControls"));
  assert.ok(!plainCode.includes("applyScalar"));
  const color = generate(load("scripted_color.riv"), { machine: 0 }, prelude).contents;
  assert.ok(color.includes("/*scalar*/"));
  assert.ok(!color.includes("/*boolean*/"));
  assert.ok(!color.includes("/*timed*/"));
  assert.ok(color.includes("scalarControls("));
  assert.ok(color.includes("applyScalar("));
  assert.ok(!color.includes("applyTimedScalar"));
  const solo = generate(load("collapsable_data_binding.riv"), { machine: 0 }, prelude).contents;
  assert.ok(solo.includes("/*scalar*/"));
  assert.ok(!solo.includes("/*timed*/"));
  assert.ok(solo.includes("scalarControls("));
  assert.ok(solo.includes("applyScalar("));
  assert.ok(!solo.includes("applyTimedScalar"));
  const timed = generate(load("data_converter_interpolator_reset.riv"), { machine: 0 }, prelude).contents;
  assert.ok(timed.includes("/*timed*/"));
  assert.ok(!timed.includes("/*scalar*/"));
  assert.ok(timed.includes("scalarControls("));
  assert.ok(timed.includes("applyTimedScalar("));
});

test("AOT standalone scalar page exposes labeled color alpha and Solo number fields", async () => {
  for (const [name, pathed] of [["scripted_color.riv", false], ["collapsable_data_binding.riv", true]]) {
    const bytes = load(name);
    const { code, info } = await compile(bytes, { machine: 0 });
    const page = standalonePage(Buffer.from(code), info);
    const match = /"(data:text\/javascript;base64,[\w+/=]+)"/.exec(page);
    assert.ok(match, `${name} module data URL`);
    assert.equal(Buffer.from(match[1].split(",")[1], "base64").toString(), code);
    assert.ok(!page.includes(Buffer.from(bytes).toString("base64")));
    assert.ok(!page.includes(String(info.color.initial)));
    if (info.number) assert.ok(!page.includes(info.number.path));
    else assert.ok(!page.includes(info.color.path));
    assert.match(page, /@media\(max-width:480px\)/);
    const scripts = [...page.matchAll(/<script\b[^>]*>/gi)].map(found => found[0]);
    assert.equal(scripts.length, 1);
    assert.match(scripts[0], /type="module"/);
    assert.doesNotMatch(scripts[0], /\bsrc\s*=/i);
    assert.doesNotMatch(page, /\.wasm\b|@rive-app|<(?:link|iframe|object|embed)\b/i);
    const imports = [...page.matchAll(/\bimport\s+(?:[^"'\n]*?\s+from\s+)?"([^"]+)"/g)].map(found => found[1]);
    assert.deepEqual(imports, [match[1]]);

    const { document } = parseHTML(page);
    const source = document.querySelector("script").textContent;
    const { createPlayer } = await import(match[1]);
    const player = createPlayer();
    const ctx = createCanvas(info.width, info.height).getContext("2d");
    document.querySelector("canvas").getContext = () => ctx;
    try {
      // Run the emitted controls with their real compiled player and no animation loop.
      runInNewContext(source.replace(/^import .*$/m, ""), {
        document, info, createPlayer: () => player, requestAnimationFrame: () => 1,
      });
      const [color, alpha, index] = document.querySelectorAll("input");
      assert.equal(color.getAttribute("aria-label"), info.color.path + " 颜色");
      assert.equal(alpha.getAttribute("aria-label"), info.color.path + " 不透明度");
      assert.equal(alpha.value, String(info.color.initial >>> 24));
      assert.equal(Boolean(index), pathed);
      const edit = (field, value, valid = true) => {
        field.value = String(value);
        field.valueAsNumber = value;
        field.validity = { valid };
        field.oninput();
      };
      edit(alpha, 0);
      color.value = "#ab5ade";
      color.oninput();
      assert.equal(player.vmGet(info.color.path), 0x00ab5ade);
      edit(alpha, 128);
      assert.equal(player.vmGet(info.color.path), 0x80ab5ade);
      assert.equal(document.querySelector("output").value, "#ab5ade80");
      edit(alpha, 256, false);
      alpha.onblur();
      assert.equal(alpha.value, "128");
      if (pathed) {
        assert.equal(index.getAttribute("aria-label"), "soloIndex (0-1)");
        assert.equal(String(index.min), "0");
        assert.equal(String(index.step), "1");
        edit(index, 1);
        assert.equal(player.vmGet("soloIndex"), 1);
        edit(index, -1, false);
        index.onblur();
        assert.equal(index.value, "1");
      }
    } finally {
      player.dispose();
    }
  }
});

test("AOT standalone page interpolates only needed feature markup from info booleans", async () => {
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const plainCompiled = await compile(plain.bytes(), { static: true });
  const compat = standalonePage(Buffer.from(plainCompiled.code));
  const lean = standalonePage(Buffer.from(plainCompiled.code), plainCompiled.info);
  for (const needle of ["p.vmSetBoolean", "p.vmSetColor", "p.vmSetNumber", "input.alpha",
    "@media(max-width:480px)", "颜色", "透明度"]) {
    assert.ok(compat.includes(needle), "compatibility includes " + needle);
    assert.ok(!lean.includes(needle), "lean omits " + needle);
  }
  assert.ok(lean.length < compat.length - 1000);
  const boolCompiled = await compile(load("scripted_boolean.riv"), { machine: 0 });
  const boolPage = standalonePage(Buffer.from(boolCompiled.code), boolCompiled.info);
  assert.ok(boolPage.includes("info.boolean"));
  assert.ok(boolPage.includes("p.vmSetBoolean("));
  assert.ok(!boolPage.includes("info.color"));
  assert.ok(!boolPage.includes("info.number"));
  assert.ok(!boolPage.includes("alpha"));
  const scalarBytes = colorBoard({ path: "uniqueScalarTint", initial: 0x12345678 });
  const scalarCompiled = await compile(scalarBytes, { machine: 0 });
  const scalarPage = standalonePage(Buffer.from(scalarCompiled.code), scalarCompiled.info);
  assert.ok(scalarPage.includes("info.color"));
  assert.ok(!scalarPage.includes("info.number"));
  assert.ok(!scalarPage.includes("info.boolean"));
  assert.ok(!scalarPage.includes("uniqueScalarTint"));
  assert.ok(!scalarPage.includes("305419896"));
  const fake = standalonePage(Buffer.from(plainCompiled.code), {
    color: { path: "SHOULD_NOT_APPEAR", initial: 123456789 },
  });
  assert.ok(fake.includes("info.color"));
  assert.ok(!fake.includes("SHOULD_NOT_APPEAR"));
  assert.ok(!fake.includes("123456789"));
});

test("AOT scalar validation rejects wrong models, paths, values and unsupported records", async () => {
  const removeBinding = b => {
    const index = b.records.findIndex(([k]) => k === 447);
    b.records.splice(index, 1);
  };
  const moveBinding = b => {
    const index = b.records.findIndex(([k]) => k === 447);
    const [directive] = b.records.splice(index, 1);
    b.records.splice(index - 1, 0, directive);
  };
  const colorMutations = {
    noVM: b => b.records.splice(1, 1),
    duplicateVM: b => b.records.splice(2, 0, [435, { 557: "x" }]),
    wrongModelRef: b => { record(b, 1)[583] = 1; },
    modelSlash: b => { record(b, 435)[557] = "bad/name"; },
    emptyModel: b => { record(b, 435)[557] = ""; },
    pathSlash: b => { record(b, 440)[557] = "bad/path"; },
    emptyPath: b => { record(b, 440)[557] = ""; },
    instanceSlash: b => { record(b, 437)[4] = "bad/name"; },
    wrongInstanceRef: b => { record(b, 437)[566] = 1; },
    wrongColorRef: b => { record(b, 426)[554] = 1; },
    missingPath: b => { delete record(b, 440)[557]; },
    wrongBindingProperty: b => { record(b, 447)[586] = 20; },
    wrongColorPath: b => { record(b, 447)[588] = [0, 1]; },
    shortPath: b => { record(b, 447)[588] = [0]; },
    extraPath: b => { record(b, 447)[588] = [0, 0, 1]; },
    bindingFlags: b => { record(b, 447)[587] = 1; },
    converterBinding: b => { record(b, 447)[660] = 0; },
    misplacedBinding: moveBinding,
    duplicateBinding: b => {
      const index = b.records.findIndex(([k]) => k === 447);
      b.records.splice(index, 0, [447, { 586: 37, 588: [0, 0] }]);
    },
    missingBinding: removeBinding,
    converterRecord: b => { b.records.splice(2, 0, [446, {}]); },
    conversionValue: b => { b.records.splice(2, 0, [643, {}]); },
    extraModel: b => { b.records.splice(1, 0, [443, { 557: "x" }]); },
    secondaryInstance: b => {
      const index = b.records.findIndex(([k]) => k === 437);
      b.records.splice(index + 1, 0, [437, { 4: "x", 566: 0 }], [426, { 554: 0 }]);
    },
    extraColorProperty: b => { record(b, 426)[593] = true; },
    script: b => b.records.push([972, {}]),
    event: b => b.records.push([128, { 4: "E", 5: 0 }]),
    listener: b => b.records.push([654, { 224: 0 }]),
    constraint: b => b.records.push([83, { 5: 0, 173: 1 }]),
    layout: b => b.records.push([409, { 5: 0, 494: 0 }]),
    mask: b => b.records.push([42, { 5: 0, 92: 0 }]),
    secondBoard: b => b.records.push([1, { 4: "Other", 7: 40, 8: 40, 236: 0, 583: 0 }]),
    boundTrack: (b, ids) => {
      const index = b.records.findIndex(([k]) => k === 31);
      b.records.splice(index + 1, 0,
        [25, { 51: ids.box.color }],
        [26, { 53: 37 }],
        [37, { 67: 0, 68: 1, 69: 0, 88: 0xff0000ff }],
        [37, { 67: 60, 68: 1, 69: 0, 88: 0xff00ff00 }]);
    },
  };
  for (const [label, alter] of Object.entries(colorMutations)) {
    for (const options of [{ machine: 0 }, { static: true }, { clip: 0 }]) {
      await assert.rejects(
        compile(colorBoard({ alter }), options),
        error => error instanceof CompileError,
        `${label} ${JSON.stringify(options)}`,
      );
    }
  }
  const soloMutations = {
    negativeDefault: b => { record(b, 442)[575] = -1; },
    fractionalDefault: b => { record(b, 442)[575] = 1.5; },
    oversizedDefault: b => { record(b, 442)[575] = 2147483648; },
    swappedColorRef: b => { record(b, 426)[554] = 0; },
    swappedNumberRef: b => { record(b, 442)[554] = 1; },
    numberPath: b => {
      const directive = b.records.filter(([k]) => k === 447)[0][1];
      directive[588] = [0, 1];
    },
    colorPath: b => {
      const directive = b.records.filter(([k]) => k === 447)[1][1];
      directive[588] = [0, 0];
    },
    missingNumberBinding: b => {
      const index = b.records.findIndex(([k, p]) => k === 447 && p[586] === 296);
      b.records.splice(index, 1);
    },
    invalidSoloActive: b => { record(b, 147)[296] = 999; },
    oneSoloOption: b => { record(b, 3, 1)[5] = 0; },
    nonShapeSoloChild: (b, ids) => {
      const index = b.records.findIndex(([k]) => k === 31);
      b.records.splice(index, 0, [2, { 4: "Group", 5: ids.solo }]);
    },
    zeroSoloActive: b => { record(b, 147)[296] = 0; },
  };
  for (const [label, alter] of Object.entries(soloMutations)) {
    for (const options of [{ machine: 0 }, { static: true }, { clip: 0 }]) {
      await assert.rejects(
        compile(soloBoard({ alter }), options),
        error => error instanceof CompileError,
        `${label} ${JSON.stringify(options)}`,
      );
    }
  }
  await assert.rejects(compile(load("bidirectional_precedence.riv"), { machine: 0 }),
    error => error instanceof CompileError);
});

test("AOT data converter interpolator reset matches Movie and official timing", async () => {
  const bytes = load("data_converter_interpolator_reset.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  assert.deepEqual(info.color, { path: "col", initial: 0xff000000 });
  assert.deepEqual(info.number, { path: "xPos", initial: 250 });
  assert.equal("options" in info.number, false);
  assert.equal(Object.isFrozen(info.color), true);
  assert.equal(Object.isFrozen(info.number), true);
  const player = createPlayer();
  try {
    assert.equal(player.vmGet("xPos"), 250);
    assert.equal(player.vmGet("col"), 0xff000000);
    assert.equal(player.vmGet("_missing"), null);
    assert.throws(() => player.vmSetColor("xPos", 0), RangeError);
    assert.throws(() => player.vmSetNumber("col", 1), RangeError);
    for (const value of [NaN, Infinity, -Infinity, 1e40, "1", null, undefined, true]) {
      assert.throws(() => player.vmSetNumber("xPos", value), RangeError);
    }
    for (const value of [-1, 0x100000000, 1.5, "1", null]) {
      assert.throws(() => player.vmSetColor("col", value), RangeError);
    }
    player.vmSetNumber("xPos", -0.1);
    assert.equal(player.vmGet("xPos"), -0.1, "timed numbers keep the raw double");
    player.vmSetNumber("xPos", 1.25);
    assert.equal(player.vmGet("xPos"), 1.25);
    player.vmSetColor("col", 0x8044aa22);
    assert.equal(player.vmGet("col"), 0x8044aa22);
  } finally {
    player.dispose();
  }
  const tokens = [
    0,
    { number: { path: "xPos", value: 37 } },
    0, 0.03, 0.02,
    { number: { path: "xPos", value: 110 } },
    0, 0, 1 / 60, 1 / 60,
    { number: { path: "xPos", value: 20 } },
    0.03, 0.03, 0.03,
    { color: { path: "col", value: 0x8044aa22 } },
    0, 0.04, 0.04,
    { number: { path: "xPos", value: 1 } },
    0.01, 0.1, 0.9,
    { color: { path: "col", value: 0x00ffffff } },
    0, 0.2, 0.8,
    0,
    { color: { path: "col", value: 0xff445566 }, number: { path: "xPos", value: 220 } },
    0, 0.5, 0.5,
  ];
  const expectedX = new Map([
    [1, 250],
    [2, 37],
    [5, 37],
    [6, 37],
    [8, 38.21666717529297],
    [9, 39.43333435058594],
    [11, 41.62333297729492],
    [12, 40.974632263183594],
    [27, 1],
    [28, 1],
    [29, 110.5],
    [30, 220],
  ]);
  await drivePair(bytes, {
    label: "data_converter_interpolator_reset",
    tokens,
    inspect(index, movie) {
      const expected = expectedX.get(index);
      if (expected === undefined) return;
      const draw = movie.picture().draws.find(item => item.id === 1);
      assert.ok(draw, `shape draw at token ${index}`);
      assert.equal(draw.transform.x, expected, `x at token ${index}`);
    },
  });
  const setNumber = value => ({ dt: 0, update(vm, movie) {
    vm.number("xPos").value = value;
    movie.vmSetNumber("xPos", value);
  } });
  const setColor = value => ({ dt: 0, update(vm, movie) {
    vm.color("col").value = value >>> 0;
    movie.vmSetColor("col", value);
  } });
  const compareSteps = [
    { dt: 0 },
    setNumber(37), { dt: 0 }, { dt: 0.03 }, { dt: 0.02 },
    setNumber(110), { dt: 0 }, { dt: 0 }, { dt: 1 / 60 }, { dt: 1 / 60 },
    setNumber(20), { dt: 0.03 }, { dt: 0.03 }, { dt: 0.03 },
    setColor(0x8044aa22), { dt: 0 }, { dt: 0.04 }, { dt: 0.04 },
    setNumber(1), { dt: 0.01 }, { dt: 0.1 }, { dt: 0.9 },
    setColor(0x00ffffff), { dt: 0 }, { dt: 0.2 }, { dt: 0.8 },
    { dt: 0 },
    { dt: 0, update(vm, movie) {
      vm.color("col").value = 0xff445566;
      movie.vmSetColor("col", 0xff445566);
      vm.number("xPos").value = 220;
      movie.vmSetNumber("xPos", 220);
    } },
    { dt: 0.5 }, { dt: 0.5 },
  ];
  const metrics = await compare(bytes, { machine: 0, bind: true, steps: compareSteps });
  assertStrictPixels("data_converter_interpolator_reset", metrics);
  for (const options of [{ static: true }, { clip: 0 }, { machine: 1 }]) {
    await assert.rejects(compile(bytes, options), error => error instanceof CompileError);
  }
});

test("AOT timed scalar accepts default linear one-second converters in both property orders", async () => {
  const defaults = [
    ["omitted", {}],
    ["duration", { 756: 1 }],
    ["interpolation", { 757: 1 }],
    ["empty easing", { 758: 0xffffffff }],
    ["all defaults", { 756: 1, 757: 1, 758: 0xffffffff }],
  ];
  const tokens = [
    { number: { path: "xPos", value: 37 } },
    0, 0.03, 0.02,
    { number: { path: "xPos", value: 110 } },
    0, 1 / 60, 1 / 60,
    { color: { path: "col", value: 0x8044aa22 } },
    0, 0.04,
  ];
  for (const [label, converter] of defaults) {
    for (const numberFirst of [false, true]) {
      const info = await drivePair(timedBoard({ numberFirst, converter }), {
        label: `timed ${label} ${numberFirst ? "number-first" : "color-first"}`,
        tokens,
      });
      assert.deepEqual(info.color, { path: "col", initial: 0xff000000 }, label);
      assert.deepEqual(info.number, { path: "xPos", initial: 20 }, label);
      assert.equal("options" in info.number, false, label);
      assert.equal(Object.isFrozen(info.color), true, label);
      assert.equal(Object.isFrozen(info.number), true, label);
    }
  }
});

test("AOT timed scalar rejects nondefault converters and invalid bindings", async () => {
  for (const [label, converter] of [
    ["duration zero", { 756: 0 }],
    ["duration short", { 756: 0.5 }],
    ["duration long", { 756: 2 }],
    ["interpolation zero", { 757: 0 }],
    ["interpolation two", { 757: 2 }],
    ["easing id zero", { 758: 0 }],
    ["easing real id", { 758: 5 }],
    ["converter extra property", { 679: 0 }],
  ]) {
    await assert.rejects(
      compile(timedBoard({ converter }), { machine: 0 }),
      error => error instanceof CompileError,
      label,
    );
  }
  const directives = b => b.records.filter(([k]) => k === 447).map(([, props]) => props);
  const directive = (b, property) => directives(b).find(props => props[586] === property);
  const removeDirective = (b, property) => {
    const index = b.records.findIndex(([k, props]) => k === 447 && props[586] === property);
    b.records.splice(index, 1);
  };
  const removeRecord = (b, kind) => {
    const index = b.records.findIndex(([k]) => k === kind);
    b.records.splice(index, 1);
  };
  const mutations = {
    secondConverter: b => { b.records.splice(2, 0, [534, {}]); },
    converterChain: b => { b.records.splice(2, 0, [499, {}]); },
    duplicatePath: b => { record(b, 431)[557] = "col"; },
    missingNumberProperty: b => { removeRecord(b, 431); },
    missingColorProperty: b => { removeRecord(b, 440); },
    swappedNumberIndex: b => { record(b, 442)[554] = 0; },
    swappedColorIndex: b => { record(b, 426)[554] = 1; },
    extraInstance: b => { b.records.splice(b.records.findIndex(([k]) => k === 426) + 1, 0, [426, { 554: 0 }]); },
    bindingFlags: b => { directive(b, 13)[587] = 1; },
    missingFlagsOkayButWrongId: b => { directive(b, 13)[660] = 1; },
    missingConverterId: b => { delete directive(b, 13)[660]; },
    shapePath: b => { directive(b, 13)[588] = [0, 0]; },
    colorPath: b => { directive(b, 37)[588] = [0, 1]; },
    wrongNumberTarget: b => { directive(b, 13)[586] = 37; },
    wrongColorTarget: b => { directive(b, 37)[586] = 13; },
    wrongNumberProperty: b => { directive(b, 13)[586] = 14; },
    wrongColorProperty: b => { directive(b, 37)[586] = 38; },
    missingNumberBinding: b => { removeDirective(b, 13); },
    missingColorBinding: b => { removeDirective(b, 37); },
    animationConflict: (b, ids) => {
      const index = b.records.findIndex(([k]) => k === 31);
      b.records.splice(index + 1, 0,
        [25, { 51: ids.shape }],
        [26, { 53: 13 }],
        [30, { 67: 0, 68: 1, 69: 0, 70: 250 }]);
    },
  };
  for (const [label, alter] of Object.entries(mutations)) {
    await assert.rejects(
      compile(timedBoard({ alter }), { machine: 0 }),
      error => error instanceof CompileError,
      label,
    );
  }
});
