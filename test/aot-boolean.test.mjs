import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { generate } from "../packages/aot/source.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { openCompiled } from "../packages/lab/runtime/compiled.mjs";
import { createBackend, observation, replay } from "../packages/lab/session.mjs";
import { assetDigest } from "../packages/lab/trace.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, stored, write } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const boolWrite = records =>
  write(records, id => [593, 647, 634].includes(id) ? "bool" : id === 350 ? "uint" : stored(id));

function model({
  initial = false, duration = 500, path = "on", anim = true, label = "Slider",
  flags = 32, alter, off = 20, on = 280, fill = "0A6074", extra, shapeX = 20, visual = true,
} = {}) {
  const b = new Board(label, 300, 60, { 196: false, 583: 0 });
  if (visual) {
    const id = b.add(20, { 5: 0 });
    b.add(18, { 5: id, 37: 0xffffffff });
  }
  const box = b.rect(0, shapeX, 30, 20, 20, 0, fill, { 4: "box" });
  if (extra) extra(b, box.id);
  if (anim) {
    b.clip("Off", 1, [[box.id, 13, [[0, off, 0]]]], 0);
    b.clip("On", 1, [[box.id, 13, [[0, on, 0]]]], 0);
  } else {
    b.clip("Idle", 60, [], 0);
  }
  b.add(53, { 55: "SM" });
  b.add(57, { 138: "L" });
  b.add(62);
  b.add(64);
  b.add(63);
  b.add(65, { 151: 3 });
  for (let i = 0; i < (anim ? 2 : 1); i++) {
    b.add(61, { 149: i });
    if (anim) {
      b.add(65, { 151: i ? 3 : 4, 152: flags, 158: duration });
      b.add(482);
      b.add(472);
      b.add(447, { 586: 634, 588: [0, 0] });
      b.add(479);
      b.add(481, i ? {} : { 647: true });
    }
  }
  b.records.splice(1, 0,
    [435, { 557: "VM" }], [448, { 557: path }],
    [437, { 4: "Default", 566: 0 }], [449, { 554: 0, ...(initial ? { 593: true } : {}) }]);
  if (alter) alter(b);
  return b;
}

const boolBytes = options => boolWrite(model(options).records);
const record = (b, kind, index = 0) => b.records.filter(([k]) => k === kind)[index][1];
const frameKeys = ["clips", "frames", "rates", "inputs", "contributions"];
function assertFrame(actual, expected, label) {
  for (const key of frameKeys) {
    assert.deepEqual(actual[key], expected[key], `${label} ${key}`);
  }
}

async function drivePair(bytes, {
  label, path = "on", tokens, painted = false, inspect,
}) {
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const player = createPlayer(), movie = new Movie(bytes);
  movie.select(0, -1, 0);
  movie.advance(0);
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctx = createCanvas(width, height).getContext("2d");
  const reference = createCanvas(width, height).getContext("2d");
  try {
    for (const [index, token] of tokens.entries()) {
      if (typeof token === "boolean") {
        player.vmSetBoolean(path, token);
        movie.vmSetBoolean(path, token);
      } else {
        player.advance(token);
        movie.advance(token);
      }
      const picture = movie.picture();
      const current = player.current();
      assert.equal(player.vmGet(path), movie.vmGet(path).boolean,
        `${label} step ${index} value`);
      assertFrame(current, picture, `${label} step ${index}`);
      inspect?.(index, movie, current);
      if (painted) {
        player.draw(ctx);
        drawFrame(reference, movie.board, picture);
        const actual = Buffer.from(ctx.getImageData(0, 0, width, height).data);
        const expected = Buffer.from(reference.getImageData(0, 0, width, height).data);
        assert.ok(actual.equals(expected), `${label} step ${index} pixels`);
        assert.ok(actual.some((byte, i) => i % 4 === 3 && byte !== 0),
          `${label} step ${index} nonempty pixels`);
      }
    }
  } finally {
    player.dispose();
    movie.dispose();
  }
  return info;
}

function compareBound(bytes, path, tokens) {
  const steps = [{ dt: 0 }];
  let pending;
  for (const token of tokens) {
    if (typeof token === "boolean") {
      pending = token;
      continue;
    }
    const value = pending;
    pending = undefined;
    steps.push({
      dt: token,
      update(vm, movie) {
        if (value === undefined) return;
        movie.vmSetBoolean(path, value);
        vm.boolean(path).value = value;
      },
    });
  }
  return compare(bytes, { machine: 0, bind: true, steps });
}

const seq = [
  0, true, true, 0,
  ...Array(15).fill(1 / 60), false, 0,
  ...Array(45).fill(1 / 60), false, .2, true, .2, false, .08, 0, true, 0, .22,
  false, .27, true, .02, false, 0, true, 1, 0, false, .05, .59, 132.37, 0,
  true, false, true, false, true, .31, .22, 0,
];

test("AOT pinned Boolean reversal matches Movie frames, values and painted pixels", async () => {
  const bytes = load("early_exit_reversal.riv");
  const info = await drivePair(bytes, {
    label: "early_exit_reversal", path: "on", tokens: seq, painted: true,
    inspect(index, movie, current) {
      if (index <= 2) {
        assert.deepEqual(current.clips, [0], `write or initial advance at ${index}`);
      }
      if (index === 3) {
        assert.deepEqual(current.clips, [1], "zero advance enters On");
      }
      if (index === 18) {
        assert.ok(Math.abs(movie.componentProp("box", 13) - 150) < 0.5,
          `displaced midpoint x=${movie.componentProp("box", 13)}`);
      }
      if (index === 65) {
        assert.ok(Math.abs(movie.componentProp("box", 13) - 20) < 0.5,
          `settled return x=${movie.componentProp("box", 13)}`);
      }
    },
  });
  assert.deepEqual(info.boolean, { path: "on", initial: false });
  assert.equal(Object.isFrozen(info.boolean), true);
  assert.equal(Object.isFrozen(info), true);
  assertStrictPixels("early_exit_reversal", await compareBound(bytes, "on", seq));
});

test("AOT Boolean switches match both renderers over immediate and deferred writes", async () => {
  for (const [label, path, tokens] of [
    ["early_exit_reversal", "on", [0, true, .25, false, 0, .25, true, 0, .02, .002]],
    ["scripted_boolean", "BoolProp", [0, true, 0, .25, false, 0, .25]],
  ]) {
    const bytes = load(label + ".riv");
    const info = await drivePair(bytes, { label, path, tokens, painted: true });
    assert.deepEqual(info.boolean, { path, initial: false }, label);
    assertStrictPixels(label, await compareBound(bytes, path, tokens));
  }
});

test("AOT Boolean write and advance timing matches the portable clock", async () => {
  const bytes = load("early_exit_reversal.riv");
  for (const [seconds, frame, offset] of [[.02, .2, 20], [.25, 1, 20], [0, 0, 20]]) {
    const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
    const player = createPlayer(), movie = new Movie(bytes);
    movie.select(0, -1, 0);
    movie.advance(0);
    try {
      player.vmSetBoolean("on", true);
      movie.vmSetBoolean("on", true);
      assert.equal(player.vmGet("on"), true);
      assertFrame(player.current(), movie.picture(), `${seconds} write only`);
      player.advance(seconds);
      movie.advance(seconds);
      const picture = movie.picture(), current = player.current();
      assertFrame(current, picture, `${seconds}`);
      assert.deepEqual(current.clips, [1]);
      assert.ok(Math.abs(current.frames[0] - frame) < 1e-3,
        `${seconds}: frame ${current.frames[0]} vs ${frame}`);
      assert.ok(Math.abs(movie.componentProp("box", 13) - offset) < 1e-2,
        `${seconds}: x ${movie.componentProp("box", 13)} vs ${offset}`);
      if (seconds === 0) {
        player.advance(.002);
        movie.advance(.002);
        assertFrame(player.current(), movie.picture(), "zero then spill");
        assert.ok(Math.abs(player.current().frames[0] - .12) < 1e-3);
      }
      if (seconds === .02) {
        player.advance(.002);
        movie.advance(.002);
        assertFrame(player.current(), movie.picture(), ".02 then .002 spill");
        assert.ok(Math.abs(player.current().frames[0] - .32) < 1e-3,
          `.02 + .002 frame ${player.current().frames[0]} vs .32`);
        player.advance(.002);
        movie.advance(.002);
        assertFrame(player.current(), movie.picture(), ".02 + .002 + .002 spill");
        assert.ok(Math.abs(player.current().frames[0] - .44) < 1e-3,
          `.02 + .002 + .002 frame ${player.current().frames[0]} vs .44`);
      }
      assert.equal(info.width, 300);
      assert.equal(info.height, 60);
    } finally {
      player.dispose();
      movie.dispose();
    }
  }
});

test("AOT Boolean model accepts initial true, unicode paths and empty timelines", async () => {
  const cases = [
    {
      label: "initial true", bytes: boolBytes({ initial: true }), path: "on", initial: true,
    },
    {
      label: "unicode", bytes: boolBytes({ path: "开关 🌙" }), path: "开关 🌙", initial: false,
    },
    {
      label: "duration", bytes: boolBytes({ duration: 43 }), path: "on", initial: false,
    },
    {
      label: "steady", bytes: boolBytes({ anim: false }), path: "on", initial: false,
    },
  ];
  for (const { label, bytes, path, initial } of cases) {
    const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
    assert.deepEqual(info.boolean, { path, initial }, label);
    const player = createPlayer();
    assert.equal(player.vmGet(path), initial, label);
    assert.equal(player.vmGet("_missing"), null, label);
    assert.throws(() => player.vmSetBoolean("_missing", true), RangeError, label);
    for (const value of [1, null, "false", {}, undefined]) {
      assert.throws(() => player.vmSetBoolean(path, value), RangeError, label);
    }
    player.vmSetBoolean(path, !initial);
    assert.equal(player.vmGet(path), !initial, label);
    player.advance(0);
    assert.equal(player.vmGet(path), !initial, label);
    player.dispose();

    const tokens = [0, !initial, 0, 1 / 60, initial, 0, .25];
    if (label === "initial true") tokens.unshift(true);
    await drivePair(bytes, { label, path, tokens, painted: label !== "steady" });
    if (label === "initial true") {
      const steps = [{ dt: 0 }, {
        dt: 0,
        update(vm, movie) {
          vm.boolean(path).value = true;
          movie.vmSetBoolean(path, true);
        },
      }, { dt: .25 }, { dt: .25 }];
      assertStrictPixels("boolean initial true",
        await compare(bytes, { machine: 0, bind: true, steps }));
    }
  }
});

test("AOT pinned scripted Boolean property is accepted and independent per player", async () => {
  const bytes = load("scripted_boolean.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  assert.deepEqual(info.boolean, { path: "BoolProp", initial: false });
  const a = createPlayer(), b = createPlayer();
  try {
    assert.equal(a.vmGet("BoolProp"), false);
    assert.equal(a.vmGet("_missing"), null);
    assert.throws(() => a.vmSetBoolean("_missing", true), RangeError);
    assert.throws(() => a.vmSetBoolean("BoolProp", 1), RangeError);
    const before = a.current();
    a.vmSetBoolean("BoolProp", true);
    assert.equal(a.vmGet("BoolProp"), true);
    assert.deepEqual(a.current(), before, "write does not advance the scene");
    assert.equal(b.vmGet("BoolProp"), false);
    a.advance(0);
    assert.equal(a.vmGet("BoolProp"), true);
    assert.equal(b.vmGet("BoolProp"), false);
    const snapshot = a.current();
    a.current();
    a.vmGet("BoolProp");
    assert.deepEqual(a.current(), snapshot, "reads never advance");
    a.vmSetBoolean("BoolProp", false);
    assert.equal(a.vmGet("BoolProp"), false);
    b.vmSetBoolean("BoolProp", true);
    assert.equal(b.vmGet("BoolProp"), true);
  } finally {
    a.dispose();
    b.dispose();
  }
  for (const call of [() => a.advance(0), () => a.current(), () => a.vmGet("BoolProp"),
    () => a.vmSetBoolean("BoolProp", true)]) {
    assert.throws(call, /disposed/);
  }
  assertStrictPixels("scripted_boolean",
    await compareBound(bytes, "BoolProp", [true, 0, .25, false, 0, .2]));
});

test("AOT Boolean writes interleave with frames at 60 Hz and reverse mid-transition", async () => {
  const bytes = load("early_exit_reversal.riv");
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  const player = createPlayer();
  try {
    player.advance(1 / 60);
    player.vmSetBoolean("on", true);
    for (let i = 0; i < 15; i++) player.advance(1 / 60);
    const ascending = player.current();
    assert.deepEqual(ascending.clips, [1]);
    assert.ok(ascending.frames[0] > 0.2, "selected animation advances during the mix");
    player.vmSetBoolean("on", false);
    player.advance(0);
    assert.deepEqual(player.current().clips, [0], "zero-time reversal selects the return state");
    const mixed = player.current();
    assert.ok(mixed.contributions.length === 0, "plain animations report no contributions");
    for (let i = 0; i < 45; i++) player.advance(1 / 60);
    const settled = player.current();
    assert.deepEqual(settled.clips, [0]);
    player.advance(10);
    assert.equal(player.vmGet("on"), false);
  } finally {
    player.dispose();
  }
});

test("AOT Boolean helper is emitted only for Boolean programs", () => {
  const prelude = { core: "/*core*/", reversals: "/*reversals*/", boolean: "/*boolean*/" };
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const plainCode = generate(plain.bytes(), { static: true }, prelude).contents;
  assert.ok(!plainCode.includes("/*boolean*/"));
  assert.ok(!plainCode.includes("/*reversals*/"));
  assert.ok(!plainCode.includes("booleanControls"));
  const idle = generate(load("scripted_boolean.riv"), { machine: 0 }, prelude).contents;
  assert.ok(idle.includes("/*boolean*/"));
  assert.ok(!idle.includes("/*reversals*/"));
  assert.ok(!idle.includes("reversible("));
  assert.ok(idle.includes("booleanControls("));
  const active = generate(load("early_exit_reversal.riv"), { machine: 0 }, prelude).contents;
  assert.ok(active.includes("/*boolean*/"));
  assert.ok(active.includes("/*reversals*/"));
  assert.match(active, /reversible\(/);
  assert.ok(active.includes("booleanControls("));
});

test("AOT compiled Boolean adapter supports typed watch, set, replay and standalone HTML", async () => {
  const bytes = load("early_exit_reversal.riv");
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const config = { board: 0, machine: 0, clip: -1, watch: [{ path: "on", kind: "boolean" }] };
  const driver = openCompiled(module, config);
  assert.equal(driver.read().values.on, false);
  assert.ok(driver.capabilities.includes("set"));
  driver.do({ op: "set", kind: "boolean", path: "on", value: true });
  assert.equal(driver.read().values.on, true);
  driver.dispose();
  assert.throws(() => openCompiled(module, { ...config, watch: [{ path: "_missing", kind: "boolean" }] }),
    /Unknown compiled property/);
  assert.throws(() => openCompiled(module, { ...config, watch: [{ path: "on", kind: "number" }] }),
    /Unsupported compiled property kind number/);
  const wrong = openCompiled(module, config);
  assert.throws(() => wrong.do({ op: "set", kind: "number", path: "on", value: 1 }),
    /boolean property requires a boolean value/);
  assert.throws(() => wrong.do({ op: "set", kind: "boolean", path: "on", value: 1 }),
    /boolean property requires a boolean value/);
  assert.throws(() => wrong.do({ op: "set", kind: "boolean", path: "missing", value: true }),
    /Unknown compiled property/);
  wrong.dispose();

  const sha256 = await assetDigest(bytes);
  const moonbit = await createBackend("moonbit", bytes);
  const aot = await createBackend("aot", bytes, { compiled: { module, sha256 } });
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "on", kind: "boolean" }],
    steps: [
      { op: "advance", seconds: 0 },
      { op: "set", kind: "boolean", path: "on", value: true },
      { op: "expect", kind: "value", path: "on", equals: true },
      { op: "advance", seconds: 0 },
      { op: "advance", seconds: .25 },
      { op: "set", kind: "boolean", path: "on", value: false },
      { op: "advance", seconds: 0 },
      { op: "advance", seconds: .1 },
      { op: "expect", kind: "value", path: "on", equals: false },
    ],
  };
  const left = await replay(moonbit, trace), right = await replay(aot, trace);
  try {
    assert.deepEqual(right.driver.read().values, left.driver.read().values);
    assert.deepEqual(observation(right.driver.read(), { geometry: true }),
      observation(left.driver.read(), { geometry: true }));
  } finally {
    left.dispose();
    right.dispose();
  }

  const { code } = await compile(bytes, { machine: 0 });
  const page = standalonePage(Buffer.from(code));
  const match = /"(data:text\/javascript;base64,[\w+/=]+)"/.exec(page);
  assert.ok(match, "standalone module data URL");
  assert.equal(Buffer.from(match[1].split(",")[1], "base64").toString(), code);
  assert.ok(!page.includes(Buffer.from(bytes).toString("base64")));
  assert.doesNotMatch(code, /\b(?:import|fetch|require|WebAssembly|XMLHttpRequest)\s*[(\x7b]|@rive-app|\.wasm\b/);
  const scripts = [...page.matchAll(/<script\b[^>]*>/gi)].map(found => found[0]);
  assert.equal(scripts.length, 1);
  assert.match(scripts[0], /type="module"/);
  assert.doesNotMatch(scripts[0], /\bsrc\s*=/i);
  assert.doesNotMatch(page, /\.wasm\b|@rive-app|<(?:link|iframe|object|embed)\b/i);
  assert.doesNotMatch(page, /\b(?:fetch|XMLHttpRequest|WebAssembly)\s*[(\x7b]/);
  assert.doesNotMatch(page, /\b(?:src|href)\s*=\s*["']?(?:https?:|\/\/)/i);
  const imports = [...page.matchAll(/\bimport\s+(?:[^"'\n]*?\s+from\s+)?"([^"]+)"/g)].map(found => found[1]);
  assert.deepEqual(imports, [match[1]]);
  assert.match(page, /info\.boolean/);
  assert.match(page, /p\.vmSetBoolean\(/);
  assert.match(page, /p\.vmGet\(/);
});

test("AOT Boolean validation refuses malformed models, bindings and incompatible scenes", async () => {
  const mutations = {
    noVM: b => b.records.splice(1, 1),
    duplicate: b => b.records.splice(2, 0, [448, { 557: "x" }]),
    wrongOwner: b => { record(b, 437)[566] = 5; },
    wrongIndex: b => { record(b, 449)[554] = 3; },
    wrongModel: b => { b.records.find(([k]) => k === 1)[1][583] = 4; },
    emptyModel: b => { record(b, 448)[557] = ""; },
    badTarget: b => { record(b, 447)[586] = 20; },
    shortBlob: b => { record(b, 447)[588] = [0]; },
    extraBlob: b => { record(b, 447)[588] = [0, 0, 1]; },
    malformedRef: b => { record(b, 447)[588] = [1, 0]; },
    wrongProp: b => { record(b, 447)[588] = [0, 1]; },
    secondArm: b => { record(b, 447, 1)[588] = [0, 1]; },
    unknownBind: b => { record(b, 447)[587] = 107; },
    badComparison: b => { record(b, 482)[653] = 225; },
    invalidGuard: b => { record(b, 65, 2)[151] = 400; },
    action: b => { b.add(168, { 389: 0 }); },
    typeMismatch: b => { b.records.find(([k]) => k === 448)[0] = 431; },
    otherBoard: b => { b.add(1, { 7: 30, 8: 30, 236: 0, 583: 0 }); },
    extraInstance: b => { b.records.splice(5, 0, [437, { 566: 0 }], [449, { 554: 0 }]); },
    unknownFlags: b => { record(b, 65, 2)[152] = 0xff; },
    unrelated: b => { b.add(557, {}); },
    script: b => { b.add(972, {}); },
    constraint: b => { b.add(83, { 5: 0, 173: 10 }); },
    event: b => { b.add(128, { 4: "E", 5: 0 }); },
    extraBinding: b => { b.add(447, { 586: 634, 588: [0, 0] }); },
  };
  for (const [label, alter] of Object.entries(mutations)) {
    for (const options of [{ machine: 0 }, { static: true }, { clip: 0 }]) {
      await assert.rejects(
        compile(boolBytes({ alter }), options),
        error => error instanceof CompileError,
        `${label} ${JSON.stringify(options)}`,
      );
    }
  }
  for (const [label, options] of Object.entries({
    propertyOnlyBinding: { anim: false, alter: b => { b.add(447, { 586: 634, 588: [0, 0] }); } },
    propertyOnlyListener: {
      anim: false,
      alter: b => {
        b.add(654, { 224: 0 });
        b.add(658, { 965: 6 });
        b.add(669, { 965: 16 });
        b.add(670);
        b.add(115, { 227: 0 });
      },
    },
  })) {
    await assert.rejects(compile(boolBytes(options), { machine: 0 }),
      error => error instanceof CompileError, label);
  }
  await assert.rejects(compile(load("scripted_string.riv")),
    error => error instanceof CompileError &&
      /unsupported record 435 ViewModel/.test(error.message));
});