import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";

const STR_PROPS = new Set([4, 55, 138, 557]);
const COLOR_PROPS = new Set([37, 38, 88]);
const BLOB_PROPS = new Set([588]);
const UINT_PROPS = new Set([
  5, 51, 53, 56, 57, 59, 67, 68, 69, 141, 149, 151, 152, 155, 156, 158, 160,
  165, 167, 168, 236, 298, 349, 350, 405, 536, 554, 566, 583, 586, 587,
]);

function varuintBytes(ids) {
  const out = [];
  for (const n of ids) {
    let v = n >>> 0;
    do {
      const b = v & 127;
      v >>>= 7;
      out.push(v ? b | 128 : b);
    } while (v);
  }
  return Uint8Array.from(out);
}

function encodeRiv(records) {
  const data = [82, 73, 86, 69, 7, 0, 0, 0];
  const f32 = Buffer.alloc(4);
  const uint = (n) => {
    let v = n >>> 0;
    do {
      const b = v & 127;
      v >>>= 7;
      data.push(v ? b | 128 : b);
    } while (v);
  };
  for (const [kind, props = {}] of records) {
    uint(kind);
    for (const [k, value] of Object.entries(props)) {
      if (value === undefined) continue;
      const id = Number(k);
      uint(id);
      if (STR_PROPS.has(id)) {
        const s = new TextEncoder().encode(value);
        uint(s.length);
        data.push(...s);
      } else if (BLOB_PROPS.has(id)) {
        const b = value instanceof Uint8Array ? value : varuintBytes(value);
        uint(b.length);
        data.push(...b);
      } else if (UINT_PROPS.has(id)) {
        uint(value);
      } else if (COLOR_PROPS.has(id)) {
        f32.writeUInt32LE(value >>> 0);
        data.push(...f32);
      } else {
        f32.writeFloatLE(value);
        data.push(...f32);
      }
    }
    uint(0);
  }
  return Uint8Array.from(data);
}

test("cubic and elastic transition curves with early-exit reversal match official pixels", async () => {
  for (const mode of ["cubic", "elastic"]) {
    const isElastic = mode === "elastic";
    const records = [
      [23, {}],
      [1, { 4: "CurveBoard", 7: 260, 8: 100, 236: 0 }],
      // Paint the artboard behind the moving square. A foreground rectangle
      // would hide bad interpolation, and elastic overshoot can leave the board.
      [3, { 5: 0, 13: 130, 14: 50 }],
      [7, { 5: 1, 20: 260, 21: 100 }],
      [20, { 5: 0 }],
      [18, { 5: 3, 37: 0xff0f172a }],
      // Slot 5..8: animated square ("box")
      [3, { 4: "box", 5: 0, 13: 40, 14: 50 }],
      [7, { 5: 5, 20: 36, 21: 36 }],
      [20, { 5: 5 }],
      [18, { 5: 7, 37: 0xff38bdf8 }],
      // Slot 9: CubicEaseInterpolator (28) or ElasticInterpolator (174)
      isElastic
        ? [174, { 5: 0, 405: 1, 406: 1.2, 407: 0.4 }]
        : [28, { 5: 0, 63: 0.25, 64: 0.9, 65: 0.2, 66: 1.0 }],
      // Clip 0: Left (x=40)
      [31, { 55: "Left", 56: 60, 57: 60, 59: 0 }],
      [25, { 51: 5 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: 0, 70: 40 }],
      // Clip 1: Right (x=200)
      [31, { 55: "Right", 56: 60, 57: 60, 59: 0 }],
      [25, { 51: 5 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: 0, 70: 200 }],
      // SM 0: bool "go" drives 500ms interpolated transitions with enableEarlyExit (flags=32)
      [53, { 55: "SM" }],
      [59, { 138: "go", 141: 0 }],
      [57, {}],
      [61, { 149: 0 }],
      [65, { 151: 1, 152: 32, 158: 500, 349: isElastic ? 3 : 2, 350: 9 }],
      [71, { 155: 0, 156: 0 }],
      [61, { 149: 1 }],
      [65, { 151: 0, 152: 32, 158: 500, 349: isElastic ? 3 : 2, 350: 9 }],
      [71, { 155: 0, 156: 1 }],
      [62, {}],
      [63, {}],
      [65, { 151: 0 }],
      [64, {}],
    ];
    const bytes = encodeRiv(records);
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
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ mode, i, ...r }));
    }
  }
});

test("BlendState1DViewModel (528) and direct VM blend (77 source=2) match official pixels", async () => {
  const records = [
    [23, {}],
    // ViewModel 0 ("Drive"): prop 0 number "pos", prop 1 number "mix"
    [435, { 557: "Drive" }],
    [431, { 557: "pos" }],
    [431, { 557: "mix" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 25 }],
    [442, { 554: 1, 575: 50 }],
    // Artboard 0 (200x120, vm=0)
    [1, { 4: "VmBlend", 7: 200, 8: 120, 236: 0, 583: 0 }],
    [3, { 5: 0, 13: 100, 14: 60 }],
    [7, { 5: 1, 20: 200, 21: 120 }],
    [20, { 5: 0 }],
    [18, { 5: 3, 37: 0xff0f172a }],
    // Slot 5..8: boxA (driven by 1D VM blend on x)
    [3, { 4: "boxA", 5: 0, 13: 30, 14: 35 }],
    [7, { 5: 5, 20: 28, 21: 28 }],
    [20, { 5: 5 }],
    [18, { 5: 7, 37: 0xff22c55e }],
    // Slot 9..12: boxB (driven by Direct VM blend on x)
    [3, { 4: "boxB", 5: 0, 13: 30, 14: 85 }],
    [7, { 5: 9, 20: 28, 21: 28 }],
    [20, { 5: 9 }],
    [18, { 5: 11, 37: 0xfff59e0b }],
    // Clips 0..2
    [31, { 55: "A0", 56: 60, 57: 60, 59: 0 }],
    [25, { 51: 5 }],
    [26, { 53: 13 }],
    [30, { 67: 0, 68: 0, 70: 30 }],
    [31, { 55: "A100", 56: 60, 57: 60, 59: 0 }],
    [25, { 51: 5 }],
    [26, { 53: 13 }],
    [30, { 67: 0, 68: 0, 70: 170 }],
    [31, { 55: "B100", 56: 60, 57: 60, 59: 0 }],
    [25, { 51: 9 }],
    [26, { 53: 13 }],
    [30, { 67: 0, 68: 0, 70: 170 }],
    // SM 0 with 2 layers: Layer 0 = BlendState1DViewModel (528), Layer 1 = BlendStateDirect (73) with source=2
    [53, { 55: "SM" }],
    // Layer 0
    [57, {}],
    [473, {}],
    [447, { 586: 636, 587: 0, 588: [0, 0] }],
    [528, {}],
    [75, { 165: 0, 166: 0 }],
    [75, { 165: 1, 166: 100 }],
    [62, {}],
    [63, {}],
    [65, { 151: 0 }],
    [64, {}],
    // Layer 1
    [57, {}],
    [73, {}],
    [473, {}],
    [447, { 586: 636, 587: 0, 588: [0, 1] }],
    [77, { 165: 2, 298: 2 }],
    [62, {}],
    [63, {}],
    [65, { 151: 0 }],
    [64, {}],
  ];

  const bytes = encodeRiv(records);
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
  for (const [i, r] of metrics.entries()) {
    assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ i, ...r }));
  }
});

test("chained instant transitions settle on the very first step and match official pixels", async () => {
  const records = [
    [23, {}],
    [1, { 4: "ChainBoard", 7: 160, 8: 100, 236: 0 }],
    [3, { 5: 0, 13: 80, 14: 50 }],
    [7, { 5: 1, 20: 160, 21: 100 }],
    [20, { 5: 0 }],
    [18, { 5: 3, 37: 0xff0f172a }],
    [3, { 4: "dot", 5: 0, 13: 30, 14: 50 }],
    [7, { 5: 5, 20: 32, 21: 32 }],
    [20, { 5: 5 }],
    [18, { 5: 7, 37: 0xff22c55e }],
    // Clip 0: x=30, Clip 1: x=130
    [31, { 55: "Init", 56: 60, 57: 60, 59: 0 }],
    [25, { 51: 5 }],
    [26, { 53: 13 }],
    [30, { 67: 0, 68: 0, 70: 30 }],
    [31, { 55: "Target", 56: 60, 57: 60, 59: 0 }],
    [25, { 51: 5 }],
    [26, { 53: 13 }],
    [30, { 67: 0, 68: 0, 70: 130 }],
    // SM 0: Entry -> State 0 (Clip 0) --(bool off==false, dur=0)--> State 1 (Clip 1)
    [53, { 55: "SM" }],
    [59, { 138: "off", 141: 0 }],
    [57, {}],
    [61, { 149: 0 }],
    [65, { 151: 1 }],
    [71, { 155: 0, 156: 1 }],
    [61, { 149: 1 }],
    [62, {}],
    [63, {}],
    [65, { 151: 0 }],
    [64, {}],
  ];
  const target = records.findIndex(([kind, props]) => kind === 61 && props[149] === 1);
  const chain = Array.from({ length: 32 }, (_, i) => [
    [61, { 149: 0 }], [65, { 151: i + 2 }],
  ]).flat();
  for (const extra of [[], chain]) {
    const bytes = encodeRiv([...records.slice(0, target), ...extra, ...records.slice(target)]);
    const movie = new Movie(bytes);
    movie.select(0, -1, 0);
    assert.deepEqual(movie.picture().clips, [1]);
    assert.equal(movie.picture().draws.at(-1).transform.x, 130);
    movie.dispose();
    const metrics = await compare(bytes, {
      machine: 0,
      steps: [0.173, 0.057, 0.231].map((dt) => ({ dt })),
    });
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ i, ...r }));
    }
  }
});

test("transition 349=4 resolves ElasticInterpolator with visible overshoot, bad #350 falls back to linear, and 349=5 stays unsupported", async () => {
  // Artboard (320x100) paints its own background (Fill on slot 0), so the moving
  // cyan square (slot 3, 36x36) is always visible and stays inside [0, 320] even
  // during elastic overshoot past x=180!
  function buildScene({ interpType, interpolatorId, withFileInterp = false }) {
    const records = [[23, {}]];
    if (withFileInterp) {
      // Unrelated file-level elastic interpolator: bad #350 must NEVER hit this!
      records.push([174, { 405: 1, 406: 2.0, 407: 0.3 }]);
    }
    records.push(
      [1, { 4: "Elastic349", 7: 320, 8: 100, 236: 0 }],
      // Slot 1..2: Artboard background paint (behind all shapes)
      [20, { 5: 0 }],
      [18, { 5: 1, 37: 0xff0f172a }],
      // Slot 3..6: Visible moving square ("box"), stays well inside [0, 320]
      [3, { 4: "box", 5: 0, 13: 60, 14: 50 }],
      [7, { 5: 3, 20: 36, 21: 36 }],
      [20, { 5: 3 }],
      [18, { 5: 5, 37: 0xff38bdf8 }],
      // Slot 7: ElasticInterpolator (174, easeOut=1, amplitude=1.4, period=0.35 -> clear overshoot > 1.0)
      [174, { 5: 0, 405: 1, 406: 1.4, 407: 0.35 }],
      // Clip 0: x=60
      [31, { 55: "Start", 56: 60, 57: 60, 59: 0 }],
      [25, { 51: 3 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: 0, 70: 60 }],
      // Clip 1: x=180
      [31, { 55: "End", 56: 60, 57: 60, 59: 0 }],
      [25, { 51: 3 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: 0, 70: 180 }],
      // SM 0: bool "go" drives 600ms transition using interpType & interpolatorId
      [53, { 55: "SM" }],
      [59, { 138: "go", 141: 0 }],
      [57, {}],
      [61, { 149: 0 }],
      [65, { 151: 1, 158: 600, 349: interpType, ...(interpolatorId !== undefined ? { 350: interpolatorId } : {}) }],
      [71, { 155: 0, 156: 0 }],
      [61, { 149: 1 }],
      [62, {}],
      [63, {}],
      [65, { 151: 0 }],
      [64, {}],
    );
    return encodeRiv(records);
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
  for (const [i, r] of elasticMetrics.entries()) {
    assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ case: "elastic-349=4", i, ...r }));
  }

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
    return encodeRiv([
      [23, {}],
      // Unrelated file-level ElasticInterpolator (must NEVER be hit by artboard keyframe #69!)
      [174, { 405: 1, 406: 1.8, 407: 0.3 }],
      // Artboard 0 (320x120)
      [1, { 4: "KfElastic4", 7: 320, 8: 120 }],
      // Slot 1..2: Artboard background fill
      [20, { 5: 0 }],
      [18, { 5: 1, 37: 0xff0f172a }],
      // Slot 3..6: "box" (design x=100, y=35)
      [3, { 4: "box", 5: 0, 13: 100, 14: 35 }],
      [7, { 5: 3, 20: 32, 21: 32 }],
      [20, { 5: 3 }],
      [18, { 5: 5, 37: 0xff38bdf8 }],
      // Slot 7..10: sibling "peer" (design x=60, y=85) — must keep animating even when "box" drops
      [3, { 4: "peer", 5: 0, 13: 60, 14: 85 }],
      [7, { 5: 7, 20: 32, 21: 32 }],
      [20, { 5: 7 }],
      [18, { 5: 9, 37: 0xff22c55e }],
      // Slot 11: Artboard ElasticInterpolator (easeOut=1, amplitude=1.4, period=0.35)
      [174, { 5: 0, 405: 1, 406: 1.4, 407: 0.35 }],
      // Clip 0: Slide (60fps, 60 frames, oneShot)
      [31, { 55: "Slide", 56: 60, 57: 60, 59: 0 }],
      // KeyedObject 0: "box" (slot 3) with tested (#68, #69)
      [25, { 51: 3 }],
      [26, { 53: 14 }],
      [30, { 67: 0, 68: 1, 70: 27 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: interpType, ...(interpolatorId !== undefined ? { 69: interpolatorId } : {}), 70: 60 }],
      [30, { 67: 60, 68: 1, 70: 180 }],
      [26, { 53: 18 }],
      [30, { 67: 0, 68: 1, 70: 0.75 }],
      // KeyedObject 1: "peer" (slot 7) valid linear 60 -> 180
      [25, { 51: 7 }],
      [26, { 53: 13 }],
      [30, { 67: 0, 68: 1, 70: 60 }],
      [30, { 67: 60, 68: 1, 70: 180 }],
    ]);
  }

  const steps = [{ dt: 0.1 }, { dt: 0.15 }, { dt: 0.2 }, { dt: 0.3 }]; // t = 0.1, 0.25, 0.45, 0.75

  // 1. #68=4, #69=11 (valid artboard ElasticInterpolator): real elastic curve + official pixel match
  {
    const bytes = buildKfScene({ interpType: 4, interpolatorId: 11 });
    const metrics = await compare(bytes, { clip: 0, steps });
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ case: "valid-68=4-#69=11", i, ...r }));
    }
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
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ case: `omitted-#69-type=${interpType}`, i, ...r }));
    }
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
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ case: `invalid-#69=${badId}`, i, ...r }));
    }
  }
});
