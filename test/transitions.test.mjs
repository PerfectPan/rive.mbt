import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { encode } from "./riv-writer.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";

const artboard = (name, width, height, props = {}) => [1, { 4: name, 7: width, 8: height, ...props }];
const backdrop = (id, x, y, w, h, argb) => [
  [3, { 5: 0, 13: x, 14: y }],
  [7, { 5: id, 20: w, 21: h }],
  [20, { 5: 0 }],
  [18, { 5: id + 2, 37: argb }],
];
const boxShape = (id, name, x, y, size, argb) => [
  [3, { 4: name, 5: 0, 13: x, 14: y }],
  [7, { 5: id, 20: size, 21: size }],
  [20, { 5: id }],
  [18, { 5: id + 2, 37: argb }],
];
const xClip = (name, id, x) => [
  [31, { 55: name, 56: 60, 57: 60, 59: 0 }],
  [25, { 51: id }],
  [26, { 53: 13 }],
  [30, { 67: 0, 68: 0, 70: x }],
];
const machineEnd = [
  [62, {}],
  [63, {}],
  [65, { 151: 0 }],
  [64, {}],
];
const animKey = (frame, value, mode = 1, extra = {}) => [30, { 67: frame, 68: mode, ...extra, 70: value }];
const keyTrack = (prop, ...keys) => [[26, { 53: prop }], ...keys];

test("cubic and elastic transition curves with early-exit reversal match official pixels", async () => {
  for (const mode of ["cubic", "elastic"]) {
    const isElastic = mode === "elastic";
    const records = [
      [23, {}],
      artboard("CurveBoard", 260, 100, { 236: 0 }),
      // Paint the artboard behind the moving square so bad interpolation cannot hide.
      ...backdrop(1, 130, 50, 260, 100, 0xff0f172a),
      ...boxShape(5, "box", 40, 50, 36, 0xff38bdf8),
      // Slot 9: CubicEaseInterpolator (28) or ElasticInterpolator (174).
      isElastic
        ? [174, { 5: 0, 405: 1, 406: 1.2, 407: 0.4 }]
        : [28, { 5: 0, 63: 0.25, 64: 0.9, 65: 0.2, 66: 1.0 }],
      ...xClip("Left", 5, 40),
      ...xClip("Right", 5, 200),
      // SM 0: bool "go" drives 500ms transitions with enableEarlyExit (flags=32).
      [53, { 55: "SM" }],
      [59, { 138: "go", 141: 0 }],
      [57, {}],
      [61, { 149: 0 }],
      [65, { 151: 1, 152: 32, 158: 500, 349: isElastic ? 3 : 2, 350: 9 }],
      [71, { 155: 0, 156: 0 }],
      [61, { 149: 1 }],
      [65, { 151: 0, 152: 32, 158: 500, 349: isElastic ? 3 : 2, 350: 9 }],
      [71, { 155: 0, 156: 1 }],
      ...machineEnd,
    ];
    const bytes = encode(records);
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, []);
    assert.equal(m.info.boards[0].machines[0].unsupported, "");
    const metrics = await compare(bytes, {
      machine: 0,
      steps: [
        { dt: 0.05 },
        { dt: 0.12, input: [0, 1] },
        { dt: 0.1 },
        { dt: 0.08, input: [0, 0] },
        { dt: 0.15 },
        { dt: 0.35 },
      ],
    });
    validPixels(metrics, { mode });
  }
});

test("BlendState1DViewModel (528) and direct VM blend (77 source=2) match official pixels", async () => {
  const records = [
    [23, {}],
    // ViewModel 0 ("Drive"): prop 0 number "pos", prop 1 number "mix".
    [435, { 557: "Drive" }],
    [431, { 557: "pos" }],
    [431, { 557: "mix" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 25 }],
    [442, { 554: 1, 575: 50 }],
    artboard("VmBlend", 200, 120, { 236: 0, 583: 0 }),
    ...backdrop(1, 100, 60, 200, 120, 0xff0f172a),
    ...boxShape(5, "boxA", 30, 35, 28, 0xff22c55e),
    ...boxShape(9, "boxB", 30, 85, 28, 0xfff59e0b),
    ...xClip("A0", 5, 30),
    ...xClip("A100", 5, 170),
    ...xClip("B100", 9, 170),
    // SM 0: Layer 0 BlendState1DViewModel (528), Layer 1 BlendStateDirect (73) source=2.
    [53, { 55: "SM" }],
    [57, {}],
    [473, {}],
    [447, { 586: 636, 587: 0, 588: [0, 0] }],
    [528, {}],
    [75, { 165: 0, 166: 0 }],
    [75, { 165: 1, 166: 100 }],
    ...machineEnd,
    [57, {}],
    [73, {}],
    [473, {}],
    [447, { 586: 636, 587: 0, 588: [0, 1] }],
    [77, { 165: 2, 298: 2 }],
    ...machineEnd,
  ];

  const bytes = encode(records);
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  assert.equal(m.info.boards[0].machines[0].unsupported, "");

  const metrics = await compare(bytes, {
    machine: 0,
    bind: true,
    steps: [
      { dt: 0.05 },
      { dt: 0.05, update(vm, movie) { vm.number("pos").value = 75; vm.number("mix").value = 25; movie.vmSetNumber("pos", 75); movie.vmSetNumber("mix", 25); } },
      { dt: 0.05, update(vm, movie) { vm.number("pos").value = 100; vm.number("mix").value = 100; movie.vmSetNumber("pos", 100); movie.vmSetNumber("mix", 100); } },
    ],
  });
  validPixels(metrics);
});

test("chained instant transitions settle on the very first step and match official pixels", async () => {
  const records = [
    [23, {}],
    artboard("ChainBoard", 160, 100, { 236: 0 }),
    ...backdrop(1, 80, 50, 160, 100, 0xff0f172a),
    ...boxShape(5, "dot", 30, 50, 32, 0xff22c55e),
    ...xClip("Init", 5, 30),
    ...xClip("Target", 5, 130),
    // SM 0: Entry -> State 0 (Clip 0) --(bool off==false, dur=0)--> State 1 (Clip 1)
    [53, { 55: "SM" }],
    [59, { 138: "off", 141: 0 }],
    [57, {}],
    [61, { 149: 0 }],
    [65, { 151: 1 }],
    [71, { 155: 0, 156: 1 }],
    [61, { 149: 1 }],
    ...machineEnd,
  ];
  const target = records.findIndex(([kind, props]) => kind === 61 && props[149] === 1);
  const chain = Array.from({ length: 32 }, (_, i) => [
    [61, { 149: 0 }], [65, { 151: i + 2 }],
  ]).flat();
  for (const extra of [[], chain]) {
    const bytes = encode([...records.slice(0, target), ...extra, ...records.slice(target)]);
    const movie = new Movie(bytes);
    movie.select(0, -1, 0);
    assert.deepEqual(movie.picture().clips, [1]);
    assert.equal(movie.picture().draws.at(-1).transform.x, 130);
    movie.dispose();
    const metrics = await compare(bytes, {
      machine: 0,
      steps: [0.173, 0.057, 0.231].map((dt) => ({ dt })),
    });
    validPixels(metrics);
  }
});

test("transition 349=4 resolves ElasticInterpolator with visible overshoot, bad #350 falls back to linear, and 349=5 stays unsupported", async () => {
  // Artboard (320x100) paints its own background (Fill on slot 0), so the moving
  // cyan square (slot 3, 36x36) is always visible and stays inside [0, 320] even
  // during elastic overshoot past x=180!
  function buildScene({ interpType, interpolatorId, withFileInterp = false }) {
    const records = [[23, {}]];
    if (withFileInterp) {
      // Unrelated file-level elastic interpolator: bad #350 must never hit this.
      records.push([174, { 405: 1, 406: 2.0, 407: 0.3 }]);
    }
    records.push(
      [1, { 4: "Elastic349", 7: 320, 8: 100, 236: 0 }],
      // Artboard background paint behind the moving square.
      [20, { 5: 0 }],
      [18, { 5: 1, 37: 0xff0f172a }],
      ...boxShape(3, "box", 60, 50, 36, 0xff38bdf8),
      // Slot 7: ElasticInterpolator (easeOut=1, amplitude=1.4, period=0.35).
      [174, { 5: 0, 405: 1, 406: 1.4, 407: 0.35 }],
      ...xClip("Start", 3, 60),
      ...xClip("End", 3, 180),
      // SM 0: bool "go" drives 600ms transition using interpType & interpolatorId.
      [53, { 55: "SM" }],
      [59, { 138: "go", 141: 0 }],
      [57, {}],
      [61, { 149: 0 }],
      [65, { 151: 1, 158: 600, 349: interpType, ...(interpolatorId !== undefined ? { 350: interpolatorId } : {}) }],
      [71, { 155: 0, 156: 0 }],
      [61, { 149: 1 }],
      ...machineEnd,
    );
    return encode(records);
  }

  // 1. 349=4 + #350=7 (ElasticInterpolator): real elastic overshoot past 180 while staying inside board, matching official pixels
  const elasticBytes = buildScene({ interpType: 4, interpolatorId: 7 });
  const m = new Movie(elasticBytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  assert.equal(m.info.boards[0].machines[0].unsupported, "");
  m.select(0, -1, 0);
  m.picture(0);
  m.input(0, 1);
  let maxX = 0;
  for (let i = 0; i < 36; i++) {
    const pic = m.picture(1 / 60);
    const box = pic.draws.find((d) => d.id === 3);
    assert.ok(box, "moving square must be visible above artboard fill");
    assert.ok(box.transform.x > 20 && box.transform.x < 300, `box left artboard: x=${box.transform.x}`);
    if (box.transform.x > maxX) maxX = box.transform.x;
  }
  assert.ok(maxX > 195, `expected elastic overshoot past 180, got maxX=${maxX}`);
  m.dispose();

  const elasticMetrics = await compare(elasticBytes, {
    machine: 0,
    steps: [
      { dt: 0 },
      { dt: 0.08, input: [0, 1] },
      { dt: 0.08 },
      { dt: 0.1 },
      { dt: 0.12 },
      { dt: 0.3 },
    ],
  });
  validPixels(elasticMetrics, { case: "elastic-349=4" });

  // 2. Bad #350 references (slot 0 artboard, slot 3 shape, slot 99 OOB) & omitted #350 with 349=4
  //    must fall back to linear mixing and NEVER hit an unrelated file-level interpolator!
  for (const badId of [undefined, 0, 3, 99]) {
    const linearFallback = buildScene({
      interpType: 4,
      interpolatorId: badId,
      withFileInterp: true,
    });
    const mf = new Movie(linearFallback);
    assert.equal(mf.info.boards[0].machines[0].unsupported, "");
    mf.select(0, -1, 0);
    mf.input(0, 1);
    const mid = mf.picture(0.3).draws.find((d) => d.id === 3);
    assert.ok(Math.abs(mid.transform.x - 120) < 0.5, `badId=${badId}: expected linear midpoint 120, got ${mid.transform.x}`);
    mf.dispose();
  }

  // 3. 349=5 (ScriptedInterpolator) and unknown 349=6 stay explicitly unsupported!
  const scripted = new Movie(buildScene({ interpType: 5, interpolatorId: undefined }));
  assert.equal(scripted.info.boards[0].machines[0].unsupported, "ScriptedInterpolator");
  scripted.dispose();
  const unknown = new Movie(buildScene({ interpType: 6, interpolatorId: undefined }));
  assert.equal(unknown.info.boards[0].machines[0].unsupported, "transition interpolation");
  unknown.dispose();
});

test("keyframes distinguish omitted curves from missing or foreign references", async () => {
  // Visible scene: 320x120 artboard painted on slot 0, moving "box" (slot 3, design x=100,
  // keyed 60 -> 180) and sibling "peer" (slot 7, design x=60, keyed 60 -> 180 linearly).
  // An unrelated file-level ElasticInterpolator sits right after Backboard so bad #69
  // references (0 or 99) can be tested against accidental cross-scope lookup.
  function buildKfScene({ interpType, interpolatorId }) {
    return encode([
      [23, {}],
      // Unrelated file-level ElasticInterpolator must never be hit by keyframe #69.
      [174, { 405: 1, 406: 1.8, 407: 0.3 }],
      [1, { 4: "KfElastic4", 7: 320, 8: 120 }],
      // Artboard background fill.
      [20, { 5: 0 }],
      [18, { 5: 1, 37: 0xff0f172a }],
      ...boxShape(3, "box", 100, 35, 32, 0xff38bdf8),
      // Sibling peer keeps animating when box drops its damaged KeyedObject.
      ...boxShape(7, "peer", 60, 85, 32, 0xff22c55e),
      // Artboard ElasticInterpolator (easeOut=1, amplitude=1.4, period=0.35).
      [174, { 5: 0, 405: 1, 406: 1.4, 407: 0.35 }],
      [31, { 55: "Slide", 56: 60, 57: 60, 59: 0 }],
      [25, { 51: 3 }],
      ...keyTrack(14, animKey(0, 27)),
      ...keyTrack(13,
        animKey(0, 60, interpType, interpolatorId !== undefined ? { 69: interpolatorId } : {}),
        animKey(60, 180),
      ),
      ...keyTrack(18, animKey(0, 0.75)),
      [25, { 51: 7 }],
      ...keyTrack(13, animKey(0, 60), animKey(60, 180)),
    ]);
  }

  const steps = [{ dt: 0.1 }, { dt: 0.15 }, { dt: 0.2 }, { dt: 0.3 }]; // t = 0.1, 0.25, 0.45, 0.75

  // 1. #68=4, #69=11 (valid artboard ElasticInterpolator): real elastic curve + official pixel match
  {
    const bytes = buildKfScene({ interpType: 4, interpolatorId: 11 });
    const metrics = await compare(bytes, { clip: 0, steps });
    validPixels(metrics, { case: "valid-68=4-#69=11" });
  }

  // 2. #68=4, #68=2, #68=3 with omitted #69: official linear x = 72, 90, 114, 150
  for (const interpType of [4, 2, 3]) {
    const bytes = buildKfScene({ interpType, interpolatorId: undefined });
    const m = new Movie(bytes);
    m.select(0, 0);
    const want = [72, 90, 114, 150];
    for (const [i, { dt }] of steps.entries()) {
      const box = m.picture(dt).draws.find((d) => d.id === 3);
      assert.ok(Math.abs(box.transform.x - want[i]) < 1e-3, `#68=${interpType} omitted #69 step ${i}: got ${box.transform.x}, want ${want[i]}`);
    }
    m.dispose();
    const metrics = await compare(bytes, { clip: 0, steps });
    validPixels(metrics, { case: `omitted-#69-type=${interpType}` });
  }

  // 3. #68=4 with invalid #69 (0 = Artboard, 99 = OOB): drops only damaged KeyedObject,
  //    so "box" retains design x=100 while sibling "peer" animates linearly 72, 90, 114, 150!
  for (const badId of [0, 99]) {
    const bytes = buildKfScene({ interpType: 4, interpolatorId: badId });
    const m = new Movie(bytes);
    m.select(0, 0);
    const wantPeer = [72, 90, 114, 150];
    for (const [i, { dt }] of steps.entries()) {
      const pic = m.picture(dt);
      const box = pic.draws.find((d) => d.id === 3);
      const peer = pic.draws.find((d) => d.id === 7);
      assert.ok(Math.abs(box.transform.x - 100) < 1e-3, `bad #69=${badId} step ${i}: expected design x=100, got ${box.transform.x}`);
      assert.ok(Math.abs(peer.transform.x - wantPeer[i]) < 1e-3, `bad #69=${badId} step ${i}: peer x=${peer.transform.x}`);
    }
    m.dispose();
    const metrics = await compare(bytes, { clip: 0, steps });
    validPixels(metrics, { case: `invalid-#69=${badId}` });
  }
});
