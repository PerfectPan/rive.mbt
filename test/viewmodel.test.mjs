import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";

const STR_PROPS = new Set([4, 55, 138, 246, 248, 268, 557, 561, 572, 578, 579, 635, 654, 744, 766]);
const COLOR_PROPS = new Set([37, 38, 88, 555, 638, 651]);
const BLOB_PROPS = new Set([582, 588, 711, 868, 871, 920, 963]);
const UINT_PROPS = new Set([
  5, 23, 32, 40, 41, 48, 49, 51, 53, 56, 57, 59, 67, 68, 69, 129, 141, 149,
  151, 152, 155, 156, 158, 160, 181, 196, 197, 198, 201, 224, 225, 227, 228,
  236, 237, 238, 245, 249, 296, 389, 392, 393, 399, 400, 408, 453, 468, 494,
  535, 554, 560, 565, 566, 574, 577, 583, 586, 587, 593, 634, 637, 647, 650,
  653, 655, 656, 660, 667, 668, 669, 679, 682, 687, 689, 713, 714, 715, 743, 745, 746,
  764, 765, 962, 965, 980,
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

function boundCard(...fileObjects) {
  return encodeRiv([
    [23, {}],
    ...fileObjects,
    // ViewModel 0 ("Card"): x (number), fill (color)
    [435, { 557: "Card" }],
    [431, { 557: "x" }],
    [440, { 557: "fill" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 45 }],
    [426, { 554: 1, 555: 0xff22c55e }],
    // Artboard 0 (200x120, viewModelId=0)
    [1, { 4: "CardBoard", 7: 200, 8: 120, 236: 0, 583: 0 }],
    // Leave the background transparent so translation and color mistakes
    // both change the reference pixels.
    [3, { 4: "Badge", 5: 0, 13: 10, 14: 60 }],
    [447, { 586: 13, 587: 0, 660: 0, 588: [0, 0] }],
    [7, { 5: 1, 20: 48, 21: 48 }],
    [20, { 5: 1 }],
    [18, { 5: 3, 37: 0xffef4444 }],
    [447, { 586: 37, 587: 0, 588: [0, 1] }],
    // Clip 0 + simple SM 0
    [31, { 55: "Idle", 56: 60, 57: 60, 59: 0 }],
    [53, { 55: "SM" }],
    [57, {}],
    [61, { 149: 0 }],
    [62, {}],
    [63, {}],
    [65, { 151: 0 }],
    [64, {}],
  ]);
}

test("ViewModel data bindings affect rendered pixels and match official runtime", async () => {
  const bytes = boundCard([500, { 682: 2, 681: 2 }]);
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  assert.equal(m.info.view_models.length, 1);
  assert.equal(m.info.view_models[0].name, "Card");

  m.select(0, -1, 0);
  const p0 = m.picture(0);
  const b0 = p0.draws.find((d) => d.id === 1);
  assert.equal(b0.transform.x, 90);
  assert.equal(b0.paints[0].stops[0].argb >>> 0, 0xff22c55e);

  m.vmSetNumber("x", 75);
  m.vmSetColor("fill", 0xff38bdf8);
  const p1 = m.picture(0);
  const b1 = p1.draws.find((d) => d.id === 1);
  assert.equal(b1.transform.x, 150);
  assert.equal(b1.paints[0].stops[0].argb >>> 0, 0xff38bdf8);

  // Both engines consume the original bindings and the same live edits.
  const samples = await compare(bytes, {
    machine: 0,
    bind: true,
    steps: [
      {},
      {
        update(vm, movie) {
          vm.number("x").value = 75;
          vm.color("fill").value = 0xff38bdf8;
          movie.vmSetNumber("x", 75);
          movie.vmSetColor("fill", 0xff38bdf8);
        },
      },
    ],
  });
  for (const sample of samples) {
    assert.ok(sample.mean < 0.12 && sample.fraction < 0.003, JSON.stringify(sample));
  }
  m.dispose();
});

test("range-mapped positions match the official renderer across live input changes", async () => {
  const bounds = { 716: 0, 717: 100, 718: 50, 719: 150 };
  const easeIn = [28, { 63: 0.42, 64: 0, 65: 1, 66: 1 }];
  for (const [name, bytes, values] of [
    ["upper clamp and reverse", boundCard([519, { ...bounds, 715: 10 }]), [25, 100, 125, -15]],
    ["wrap", boundCard([519, { ...bounds, 715: 4 }]), [100, 125, -25]],
    ["hold", boundCard([519, { ...bounds, 713: 0 }]), [0, 0.5, 25]],
    ["file curve", boundCard(easeIn, [519, { ...bounds, 713: 2, 714: 0 }]), [25, 50, 75]],
  ]) {
    const frames = await compare(bytes, {
      machine: 0,
      bind: true,
      steps: values.map((value) => ({
        update(vm, movie) {
          vm.number("x").value = value;
          movie.vmSetNumber("x", value);
        },
      })),
    });
    assert.equal(frames.length, values.length, name);
    for (const [i, sample] of frames.entries()) {
      assert.ok(sample.mean < 0.12 && sample.fraction < 0.003, JSON.stringify({ name, x: values[i], ...sample }));
    }
  }
});

test("ViewModel pointer listener and nested VM sharing isolate separate Movie handles", () => {
  const records = [
    [23, {}],
    // ViewModel 0 ("Child"): text "title"
    [435, { 557: "Child" }],
    [443, { 557: "title" }],
    [437, { 4: "C0", 566: 0 }],
    [433, { 554: 0, 561: "initial" }],
    // ViewModel 1 ("Parent"): vm "a" -> Child, vm "b" -> Child
    [435, { 557: "Parent" }],
    [436, { 557: "a", 565: 0 }],
    [436, { 557: "b", 565: 0 }],
    [437, { 4: "P0", 566: 1 }],
    [444, { 554: 0, 577: 0 }],
    [444, { 554: 1, 577: 0 }],
    // Board 0 ("Host", vm=1): nests Board 1 twice bound to a and b
    [1, { 4: "Host", 7: 200, 8: 100, 583: 1 }],
    [92, { 4: "N1", 5: 0, 13: 0, 14: 0, 197: 1, 582: [1, 0] }],
    [92, { 4: "N2", 5: 0, 13: 100, 14: 0, 197: 1, 582: [1, 1] }],
    // Board 1 ("Leaf", vm=0): CustomPropertyString bound to Child.title
    [1, { 4: "Leaf", 7: 100, 8: 100, 583: 0 }],
    [130, { 4: "Out", 5: 0, 246: "orig" }],
    [447, { 586: 246, 587: 0, 588: [0, 0] }],
  ];
  const bytes = encodeRiv(records);
  const m1 = new Movie(bytes);
  const m2 = new Movie(bytes);
  m1.select(0);
  m2.select(0);
  m1.picture(0);
  m2.picture(0);

  assert.equal(m1.componentProp("Out", 246, "N1"), "initial");
  assert.equal(m1.componentProp("Out", 246, "N2"), "initial");
  // Shared within m1
  m1.vmSetString("a/title", "shared-val");
  m1.picture(0);
  assert.equal(m1.componentProp("Out", 246, "N1"), "shared-val");
  assert.equal(m1.componentProp("Out", 246, "N2"), "shared-val");
  // Isolated in m2
  assert.equal(m2.componentProp("Out", 246, "N1"), "initial");
  assert.equal(m2.componentProp("Out", 246, "N2"), "initial");

  // Blank reset splits a and b into distinct instances
  m1.resetViewModel({ blank: true });
  m1.picture(0);
  assert.equal(m1.componentProp("Out", 246, "N1"), "");
  assert.equal(m1.componentProp("Out", 246, "N2"), "");
  m1.vmSetString("a/title", "only-a");
  m1.picture(0);
  assert.equal(m1.componentProp("Out", 246, "N1"), "only-a");
  assert.equal(m1.componentProp("Out", 246, "N2"), "");
});

test("Solo data binding resolves index/name/enum in both directions and relayouts nested pages", () => {
  // Board 0: 400x300 Host -> Solo -> FocusData(skipped) + NestedArtboardLayout A(200x100) + B(200x100)
  // Plus a second Solo bound two-way to enum ("alpha"/"beta") to verify enum <-> Solo sync.
  const records = [
    [23, {}],
    [438, { 572: "Choice" }],
    [445, { 578: "alpha" }],
    [445, { 578: "beta" }],
    [435, { 557: "Pages" }],
    [431, { 557: "index" }],
    [439, { 557: "choice", 574: 0 }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 0, 575: 0 }],
    [432, { 554: 1, 560: 1 }],
    // Artboard 0 ("Main", 400x300, vm=0)
    [1, { 4: "Main", 7: 400, 8: 300, 583: 0 }],
    [420, { 5: 0 }], // slot 1: Host style
    [409, { 4: "Host", 5: 0, 7: 400, 8: 300, 494: 1 }], // slot 2
    [147, { 4: "PageSolo", 5: 2, 296: 5 }], // slot 3
    [447, { 586: 296, 587: 0, 588: [0, 0] }],
    [653, { 5: 3 }], // slot 4: FocusData (must be skipped!)
    [452, { 4: "A", 5: 3, 197: 1, 667: 1, 668: 1 }], // slot 5
    [452, { 4: "B", 5: 3, 197: 2, 667: 1, 668: 1 }], // slot 6
    // Solo 2 (slot 7) bound ToSource -> Pages.choice (enum), active = slot 8 ("alpha")
    [147, { 4: "EnumSolo", 5: 0, 296: 8 }], // slot 7
    [447, { 586: 296, 587: 1, 588: [0, 1] }],
    [2, { 4: "alpha", 5: 7 }], // slot 8
    [2, { 4: "beta", 5: 7 }], // slot 9
    // Artboard 1 ("A", 200x100)
    [1, { 4: "A", 7: 200, 8: 100 }],
    [420, { 5: 0, 655: 1, 656: 1 }],
    [409, { 4: "Pane", 5: 0, 7: 200, 8: 100, 494: 1 }],
    [20, { 5: 2 }],
    [18, { 5: 3, 37: 0xffff0000 }],
    // Artboard 2 ("B", 200x100)
    [1, { 4: "B", 7: 200, 8: 100 }],
    [420, { 5: 0, 655: 1, 656: 1 }],
    [409, { 4: "Pane", 5: 0, 7: 200, 8: 100, 494: 1 }],
    [20, { 5: 2 }],
    [18, { 5: 3, 37: 0xff00ff00 }],
  ];
  const m = new Movie(encodeRiv(records));
  m.select(0);
  const p0 = m.picture(0);
  assert.equal(p0.draws.length, 1);
  assert.equal(p0.draws[0].paints[0].stops[0].argb >>> 0, 0xffff0000);
  assert.equal(p0.layouts.filter((b) => b.name === "Pane").length, 1);
  assert.equal(p0.layouts.find((b) => b.name === "Pane").width, 400);
  assert.equal(p0.layouts.find((b) => b.name === "Pane").height, 300);
  // EnumSolo active child "alpha" synced ToSource -> Pages.choice = 0 ("alpha")
  assert.equal(m.vmGet("choice").enum_index, 0);
  assert.equal(m.vmGet("choice").enum_value, "alpha");

  // Switch PageSolo 0 -> 1 -> 0
  m.vmSetNumber("index", 1);
  const p1 = m.picture(0.016);
  assert.equal(p1.draws.length, 1);
  assert.equal(p1.draws[0].paints[0].stops[0].argb >>> 0, 0xff00ff00);
  assert.equal(p1.layouts.find((b) => b.name === "Pane").width, 400);
  assert.equal(p1.layouts.find((b) => b.name === "Pane").height, 300);

  m.vmSetNumber("index", 0);
  const p2 = m.picture(0.016);
  assert.equal(p2.draws.length, 1);
  assert.equal(p2.draws[0].paints[0].stops[0].argb >>> 0, 0xffff0000);
  assert.equal(p2.layouts.find((b) => b.name === "Pane").width, 400);
  assert.equal(p2.layouts.find((b) => b.name === "Pane").height, 300);
});

test("rebinding refreshes deeply nested bindings without restarting the active machine", () => {
  // Why: the leaf has its own instance, a one-shot title and a two-way status.
  // Both templates start at sequence zero, so stale bookkeeping can hide the switch.
  const pose = (x) => [[31, { 56: 60, 57: 60 }], [25, { 51: 4 }], [26, { 53: 13 }], [30, { 67: 0, 70: x }]];
  const state = (clip, to) => [
    [61, { 149: clip }], [65, { 151: to }], [482, { 650: 0 }], [503],
    [447, { 586: 688, 588: [0, 1] }], [479], [593],
  ];
  const m = new Movie(encodeRiv([
    [23],
    [435, { 557: "Root" }], [443, { 557: "title" }], [502, { 557: "go" }], [443, { 557: "status" }],
    [437, { 4: "A", 566: 0 }], [433, { 554: 0, 561: "initial" }], [433, { 554: 2, 561: "first" }],
    [437, { 4: "B", 566: 0 }], [433, { 554: 0, 561: "next" }], [433, { 554: 2, 561: "second" }],
    [435, { 557: "Local" }], [443, { 557: "tag" }],
    [437, { 4: "C", 566: 1 }], [433, { 554: 0, 561: "local" }],
    [1, { 4: "Host", 7: 100, 8: 100, 583: 0 }], [92, { 4: "Mid", 5: 0, 197: 1 }],
    [31, { 56: 60, 57: 60 }], [53, { 55: "HostSM" }], [56, { 138: "level" }],
    [57], [61, { 149: 0 }], [62], [63], [65, { 151: 0 }], [64],
    [1, { 4: "Middle", 7: 100, 8: 100 }], [92, { 4: "Leaf", 5: 0, 197: 2 }],
    [95, { 5: 1, 198: 0 }],
    [1, { 4: "Child", 7: 100, 8: 100, 583: 1 }],
    [130, { 4: "Own", 5: 0, 246: "missing" }], [447, { 586: 246, 588: [1, 0] }],
    [130, { 4: "Once", 5: 0, 246: "missing" }], [447, { 586: 246, 587: 4, 588: [0, 0] }],
    [128, { 5: 0, 4: "Ack" }],
    [3, { 5: 0, 13: 10, 14: 10 }], [7, { 5: 4, 20: 10, 21: 10 }],
    [20, { 5: 4 }], [18, { 5: 6, 37: 0xff112233 }],
    [130, { 4: "Sync", 5: 0, 246: "missing" }], [447, { 586: 246, 587: 2, 588: [0, 2] }],
    ...pose(10), ...pose(90),
    [53, { 55: "Toggle" }], [57], ...state(0, 1), ...state(1, 0),
    [62], [63], [65, { 151: 0 }], [64],
    [654, { 224: 0 }], [660, { 963: [0, 1] }], [168, { 389: 3 }],
    [471, { 635: "changed" }], [447, { 586: 635, 587: 1, 588: [1, 0] }], [487],
  ]));
  m.select(0, -1, 0);
  m.input(0, 42);
  const start = m.picture(0.25);
  assert.equal(start.frames[0], 15);
  const text = (name) => m.componentProp(name, 246, "Mid/Leaf");
  const x = () => m.picture(0).draws[0].transform.x;
  assert.equal(x(), 10);
  assert.equal(text("Own"), "local");
  assert.equal(text("Once"), "initial");
  assert.equal(text("Sync"), "first");
  m.vmSetString("title", "edited");
  m.vmTrigger("go");
  assert.equal(x(), 90);
  assert.equal(text("Own"), "changed");
  assert.equal(text("Once"), "initial");
  assert.throws(() => m.resetViewModel({ name: "missing" }), /unknown view model instance/);
  assert.equal(m.vmGet("title").text, "edited");
  assert.equal(m.picture().draws[0].transform.x, 90);

  m.resetViewModel({ name: "B" });
  assert.deepEqual(m.picture().inputs, [42]);
  assert.deepEqual(m.picture().frames, start.frames);
  assert.deepEqual(m.takeEvents().map((e) => e.name), ["Ack"]);
  assert.equal(x(), 90);
  assert.deepEqual(m.events(), []);
  assert.equal(text("Own"), "local");
  assert.equal(text("Once"), "next");
  assert.equal(text("Sync"), "second");
  assert.equal(m.picture(1 / 60).frames[0], 16);
  m.vmTrigger("go");
  assert.equal(x(), 10);
  assert.deepEqual(m.takeEvents().map((e) => e.name), ["Ack"]);
  m.dispose();
});

function listenerScene() {
  const listen = (property, event) => [
    [654, { 224: 0 }], [660, { 965: 11, 963: [0, property] }], [168, { 389: event }],
  ];
  const movie = new Movie(encodeRiv([
    [23], [435, { 557: "Root" }], [502, { 557: "go" }], [502, { 557: "reset" }],
    [431, { 557: "level" }], [437, { 566: 0 }],
    [501, { 554: 0 }], [501, { 554: 1 }], [442, { 554: 2 }],
    [1, { 7: 100, 8: 100, 583: 0 }],
    [128, { 4: "A", 5: 0 }], [128, { 4: "B", 5: 0 }], [128, { 4: "C", 5: 0 }],
    [128, { 4: "D", 5: 0 }], [53], [57], [62], [64], [63],
    ...listen(0, 1), ...listen(1, 2), ...listen(0, 3), ...listen(2, 4),
  ]));
  movie.select(0, -1, 0);
  return movie;
}

test("model listeners receive every fire in source order, including shared inputs", () => {
  const m = listenerScene();
  try {
    for (const name of ["go", "reset", "go"]) m.vmTrigger(name);
    m.picture(0);
    const events = () => m.events().map(e => e.name);
    assert.deepEqual(events(), ["A", "C", "B", "A", "C"]);
    assert.equal(m.vmGet("go").trigger_count, 2);
    m.picture(0.016);
    assert.deepEqual(events(), []);

    m.vmSetNumber("level", 1);
    m.vmSetNumber("level", 1);
    m.vmTrigger("go");
    m.vmTrigger("go");
    m.vmSetNumber("level", 2);
    m.picture(0.016);
    assert.deepEqual(events(), ["D", "A", "C", "A", "C", "D"]);
  } finally {
    m.dispose();
  }
});

test("a burst after rebinding cannot displace the first report of the next step", () => {
  const m = listenerScene();
  try {
    m.vmTrigger("reset");
    m.resetViewModel();
    for (let i = 0; i < 5000; i++) m.vmTrigger(i % 2 ? "reset" : "go");
    m.picture(0);
    const events = () => m.events().map(e => e.name);
    assert.deepEqual(events(), Array.from({ length: 256 }, (_, i) => ["A", "C", "B"][i % 3]));
    m.vmTrigger("reset");
    m.picture(0);
    assert.deepEqual(events(), ["B"]);
  } finally {
    m.dispose();
  }
});
