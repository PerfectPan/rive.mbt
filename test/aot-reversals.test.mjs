import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { generate } from "../packages/aot/source.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards, stored, write } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const raw = board => write(board.records, id => id === 350 ? "uint" : stored(id));
const rawBoards = boards => {
  const records = [[23, {}]];
  for (const board of boards) records.push(...board.records.slice(1));
  return write(records, id => id === 350 ? "uint" : stored(id));
};

function block({
  elastic = false, name = "Dial", duration = 500, on = 50, base = 20, lo = 100, hi = 300,
  paint = true, reset = 2, curve = {}, decorate, change, flags = 32, prop = 13,
  more = [],
} = {}) {
  const b = new Board(name, 300, 60);
  const shape = b.add(3, { 4: "box", 5: 0, 13: base, 14: 30 });
  b.add(7, { 4: "R", 5: shape, 20: 20, 21: 20 });
  const ease = elastic ? b.add(174, { 405: 0, ...curve }) : null;
  if (paint) {
    b.paint(shape, "EF7052");
    b.rect(0, 150, 30, 300, 60, 0, "123653");
  }
  if (decorate) decorate(b, shape);
  const values = [base, lo, hi, ...more];
  for (const [i, value] of values.entries()) {
    b.clip(["Off", "B0", "B1"][i] ?? `B${i}`, 1, [[shape, prop, [[0, value, 0]]]], 0);
  }
  b.add(53, { 55: "SM" });
  b.add(59, { 138: "on" });
  b.add(56, { 138: "v", 140: on });
  b.add(57, { 138: "L" });
  b.add(62);
  b.add(64);
  b.add(63);
  b.add(65, { 151: 3 });
  b.add(61, { 149: 0 });
  b.add(65, { 151: 4, 152: flags, 158: duration });
  b.add(71, { 155: 0, 156: 0 });
  b.add(76, { 167: 1, 536: reset });
  for (let i = 1; i < values.length; i++) b.add(75, { 165: i, 166: (i - 1) * 100 });
  b.add(65, { 151: 3, 152: flags, 158: duration, ...(elastic ? { 350: ease } : {}) });
  b.add(71, { 155: 0, 156: 1 });
  if (change) change(b, shape, ease);
  return b;
}

const twin = options => raw(block(options));
const set = (b, kind, props, index = 0) => {
  Object.assign(b.records.filter(([type]) => type === kind)[index][1], props);
};
const arc = (frames = 15) => [
  { dt: 1 / 60 },
  { input: [0, 1], dt: 0 },
  ...Array.from({ length: frames }, () => ({ dt: 1 / 60 })),
  { input: [0, 0], dt: 0 },
  ...Array.from({ length: 45 }, () => ({ dt: 1 / 60 })),
];
const approx = (a, b, eps = 1e-2) =>
  assert.ok(Math.abs(a - b) <= eps, `expected ${a} ≈ ${b} (±${eps})`);

async function drivePair(bytes, {
  label, painted = false, steps = arc(), checkpoints = {},
} = {}) {
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const player = createPlayer(), movie = new Movie(bytes);
  movie.select(0, -1, 0);
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctx = createCanvas(width, height).getContext("2d");
  const reference = createCanvas(width, height).getContext("2d");
  try {
    for (const [index, step] of steps.entries()) {
      if (step.input) {
        player.input(...step.input);
        movie.input(...step.input);
      }
      player.advance(step.dt);
      const picture = movie.picture(step.dt);
      const current = player.current();
      for (const key of ["clips", "frames", "rates", "inputs", "contributions"]) {
        assert.deepEqual(current[key], picture[key], `${label} step ${index} ${key}`);
      }
      const checkpoint = checkpoints[index];
      if (checkpoint) {
        approx(movie.componentProp("box", 13), checkpoint.x);
        if (checkpoint.clips) {
          assert.deepEqual(picture.clips, checkpoint.clips, `${label} step ${index} clips`);
        }
        if (checkpoint.contributions) {
          assert.equal(picture.contributions.length, checkpoint.contributions.length,
            `${label} step ${index} contribution count`);
          for (const [i, expected] of checkpoint.contributions.entries()) {
            const actual = picture.contributions[i];
            assert.equal(actual.layer, 0);
            assert.equal(actual.clip, expected.clip, `${label} step ${index} clip ${i}`);
            approx(actual.weight, expected.weight, 1e-3);
            approx(actual.frame, expected.frame, 1e-3);
          }
        }
      }
      if (painted) {
        player.draw(ctx);
        drawFrame(reference, movie.board, picture);
        const actual = Buffer.from(ctx.getImageData(0, 0, width, height).data);
        const expected = Buffer.from(reference.getImageData(0, 0, width, height).data);
        assert.ok(actual.equals(expected), `${label} step ${index} pixels`);
        assert.ok(actual.some((byte, i) => i % 4 === 3 && byte !== 0),
          `${label} step ${index} nonempty pixels`);
      } else {
        player.draw(ctx);
        const pixels = ctx.getImageData(0, 0, width, height).data;
        assert.ok(pixels.every(byte => byte === 0), `${label} step ${index} transparent pixels`);
        assert.equal(picture.draws.length, 0, `${label} step ${index} zero draws`);
      }
    }
  } finally {
    player.dispose();
    movie.dispose();
  }
}

const cases = [
  ["early_exit_reversal_blend", false, {
    0: { x: 20, clips: [0], contributions: [] },
    1: { x: 20, clips: [1], contributions: [
      { clip: 1, weight: 0, frame: 0 }, { clip: 2, weight: 0, frame: 0 },
    ] },
    16: { x: 150, clips: [1], contributions: [
      { clip: 1, weight: 0.25, frame: 1 }, { clip: 2, weight: 0.25, frame: 1 },
    ] },
    17: { x: 150, clips: [0], contributions: [] },
    18: { x: 145.667, clips: [0], contributions: [] },
    24: { x: 119.667, clips: [0], contributions: [] },
    26: { x: 111, clips: [0], contributions: [] },
    45: { x: 28.667, clips: [0], contributions: [] },
    61: { x: 20, clips: [0], contributions: [] },
  }],
  ["early_exit_reversal_blend_elastic", true, {
    0: { x: 20, clips: [0], contributions: [] },
    1: { x: 20, clips: [1], contributions: [
      { clip: 1, weight: 0, frame: 0 }, { clip: 2, weight: 0, frame: 0 },
    ] },
    16: { x: 150, clips: [1], contributions: [
      { clip: 1, weight: 0.25, frame: 1 }, { clip: 2, weight: 0.25, frame: 1 },
    ] },
    17: { x: 149.873, clips: [0], contributions: [] },
    18: { x: 149.844, clips: [0], contributions: [] },
    24: { x: 149.933, clips: [0], contributions: [] },
    26: { x: 150.314, clips: [0], contributions: [] },
    45: { x: 75.185, clips: [0], contributions: [] },
    61: { x: 20, clips: [0], contributions: [] },
  }],
];

for (const [name, elastic, checkpoints] of cases) {
  test(`AOT ${name} matches the pin with zero draws, states and contribution timing`, async () => {
    const bytes = load(`${name}.riv`);
    const { info } = await moduleFor(bytes, { machine: 0 });
    assert.equal(info.machine, 0);
    assert.equal(info.pointer, false);
    assert.equal(info.inputs[0].kind, "boolean");
    assert.equal(info.inputs[0].initial, 0);
    assert.equal(info.inputs[1].kind, "number");
    assert.equal(info.inputs[1].initial, 50);
    assert.deepEqual(info.inputs[1].range, [0, 100]);
    await drivePair(bytes, { label: name, checkpoints });
  });

  test(`AOT painted ${name} matches Movie and the official renderer`, async () => {
    const bytes = twin({ elastic, paint: true });
    await drivePair(bytes, {
      label: `${name} painted`, painted: true, checkpoints,
    });
    assertStrictPixels(`${name} painted`, await compare(bytes, { machine: 0, steps: arc() }));
  });
}

test("AOT reversible transitions handle repeated reversals and boundary drivers", async () => {
  for (const elastic of [false, true]) {
    const steps = [
      { dt: 1 / 60 },
      { input: [0, 1], dt: 0 },
      ...Array.from({ length: 8 }, () => ({ dt: 1 / 60 })),
      { input: [0, 0], dt: 0 },
      ...Array.from({ length: 5 }, () => ({ dt: 1 / 60 })),
      { input: [0, 1], dt: 0 },
      ...Array.from({ length: 4 }, () => ({ dt: 1 / 60 })),
      { input: [1, -50], dt: 0 },
      ...Array.from({ length: 4 }, () => ({ dt: 1 / 60 })),
      { input: [1, 200], dt: 0 },
      ...Array.from({ length: 30 }, () => ({ dt: 1 / 60 })),
    ];
    const bytes = twin({ elastic, paint: true });
    await drivePair(bytes, { label: `reversals ${elastic}`, painted: true, steps });
    assertStrictPixels(`reversals ${elastic}`,
      await compare(bytes, { machine: 0, steps }));
  }
});

test("AOT reversible instances stay independent and reads never advance", async () => {
  const bytes = twin({ elastic: true, paint: true });
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const a = createPlayer(), b = createPlayer();
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  try {
    a.advance(1 / 60);
    a.input(0, 1);
    a.advance(1 / 60);
    const before = a.current();
    a.current();
    a.draw(ctx);
    assert.deepEqual(a.current(), before, "reads and draws do not advance");
    assert.deepEqual(b.current().inputs, [0, 50]);
    assert.deepEqual(b.current().clips, [0]);
    b.input(0, 1);
    assert.deepEqual(b.current().clips, [1]);
    assert.notDeepEqual(b.current().contributions, before.contributions);
    a.advance(0);
    assert.deepEqual(a.current().clips, before.clips, "zero time does not finish the mix");
  } finally {
    a.dispose();
    b.dispose();
  }
  for (const call of [() => a.advance(0), () => a.current(), () => a.input(0, 1)]) {
    assert.throws(call, /disposed/);
  }
});

test("AOT reversible helper is emitted only when needed", () => {
  const prelude = { core: "/*core*/", reversals: "/*reversals*/" };
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const plainCode = generate(plain.bytes(), { static: true }, prelude).contents;
  assert.ok(!plainCode.includes("/*reversals*/"));
  assert.ok(!plainCode.includes("reversible("));
  const reversalCode = generate(load("early_exit_reversal_blend.riv"), { machine: 0 }, prelude).contents;
  assert.ok(reversalCode.includes("/*reversals*/"));
  assert.match(reversalCode, /reversible\(/);
});

test("AOT reversible validation rejects malformed controls and keeps safe siblings", async () => {
  const rejects = (builder, pattern) => assert.rejects(
    compile(raw(builder()), { machine: 0 }),
    error => error instanceof CompileError && pattern.test(error.message),
  );
  await rejects(() => block({ reset: 0 }), /unsupported blend reset flags/);
  await rejects(() => block({ reset: 1 }), /unsupported blend reset flags/);
  await rejects(() => block({ flags: 0 }), /unsupported reversible transition flags/);
  await rejects(() => block({ duration: 0 }), /unsupported reversible transition duration/);
  await rejects(() => block({
    change: b => set(b, 71, { 156: 1 }, 0),
  }), /reversible transitions require opposite boolean tests/);
  await rejects(() => block({
    change: b => set(b, 75, { 166: 0 }, 1),
  }), /unsupported unordered blend thresholds/);
  await rejects(() => block({
    change: b => set(b, 75, { 165: 99 }, 0),
  }), /invalid blend animation/);
  await rejects(() => block({
    change: b => {
      const at = b.records.findIndex(([kind]) => kind === 30);
      b.records.splice(at + 1, 0, [30, { 67: 60, 70: 30 }]);
    },
  }), /reversible tracks require one key/);
  await rejects(() => block({
    elastic: true,
    change: (b, _shape, ease) => set(b, 65, { 350: ease }, 1),
  }), /unsupported transition interpolation/);
  await rejects(() => block({
    elastic: true,
    change: b => set(b, 65, { 350: 99 }, 2),
  }), /invalid transition interpolator/);
  await rejects(() => block({
    elastic: true,
    change: b => set(b, 174, { 405: 7 }),
  }), /invalid elastic interpolator/);
  await rejects(() => block({
    elastic: true,
    change: b => set(b, 174, { 406: -1 }),
  }), /invalid elastic interpolator/);

  const control = () => {
    const b = new Board("control", 80, 80);
    b.rect(0, 20, 20, 10, 10, 1, "24648A");
    return b;
  };
  const other = () => {
    const b = new Board("other control", 80, 80);
    const r = b.rect(0, 30, 30, 10, 20, 0, "416888");
    b.add(174, { 5: 0, 405: 0 });
    b.clip("resize", 60, [[r.path, 20, [[0, 11], [60, 24]]]], 0);
    return b;
  };
  await compile(packBoards([control(), other()]), { board: 0, static: true });
  const malformed = block({
    elastic: true,
    paint: false,
    change: b => set(b, 174, { 405: 7 }),
  });
  await assert.rejects(
    compile(rawBoards([control(), malformed]), { board: 0, static: true }),
    error => error instanceof CompileError && /artboard 1: invalid elastic interpolator/.test(error.message),
  );
  const malformedKeys = block({
    paint: false,
    change: b => {
      const at = b.records.findIndex(([kind]) => kind === 30);
      b.records.splice(at + 1, 0, [30, { 67: 60, 70: 30 }]);
    },
  });
  await assert.rejects(
    compile(rawBoards([control(), malformedKeys]), { board: 0, static: true }),
    error => error instanceof CompileError &&
      /artboard 1: reversible tracks require one key/.test(error.message),
  );
});
