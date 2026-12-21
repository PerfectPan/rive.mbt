import test from "node:test";
import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { hit } from "../packages/host/canvas.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

const validPixels = (results) => {
  for (const [i, sample] of results.entries()) {
    assert.ok(sample.mean < .12 && sample.fraction < .003, JSON.stringify({ i, ...sample }));
  }
};

function addSimpleMachine(board, clipIndex = 0) {
  board.add(53, { 55: "SM" });
  board.add(57, { 138: "Layer 1" });
  board.add(61, { 149: clipIndex });
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
}

test("nested transforms, origin, clip, opacity, draw order and child masks match official pixels", async () => {
  // Child board (index 1) has origin (0.5, 0.5), background fill, clipping, and a masked shape.
  const child = new Board("Child", 100, 80);
  child.records[1][1][11] = 0.5;
  child.records[1][1][12] = 0.5;
  child.records[1][1][196] = 1;
  child.paint(0, "1E3A5F");
  const maskCircle = child.oval(0, 0, 0, 70, 56, "00000000");
  // Make mask shape paint invisible so only the clipped stripe renders.
  child.records[maskCircle.color][1][41] = 0;
  const stripe = child.rect(0, 12, 0, 120, 44, 6, "F97316");
  child.add(42, { 5: stripe.id, 92: maskCircle.id, 93: 0, 94: 1 });
  const badge = child.oval(0, -34, -22, 26, 26, "22C55E");
  child.clip("Move", 60, [[stripe.id, 13, [[0, -24], [60, 24]]]], 1);

  // Parent board (index 0): back shape, two transformed/semi-transparent nested instances, front shape.
  const parent = new Board("Parent", 320, 220);
  parent.paint(0, "F8FAFC");
  // Reverse draw order: later component IDs draw behind earlier ones.
  parent.rect(0, 250, 110, 56, 56, 8, "3B82F6");
  const n1 = parent.add(92, { 5: 0, 13: 90, 14: 110, 15: 0.35, 16: 1.15, 17: 0.9, 18: 0.85, 197: 1 });
  parent.add(96, { 5: n1, 198: 0, 199: 1.5, 200: 1, 201: 1 });
  const n2 = parent.add(92, { 5: 0, 13: 225, 14: 115, 15: -0.25, 16: 0.9, 17: 1.1, 18: 0.55, 197: 1 });
  parent.add(96, { 5: n2, 198: 0, 199: 0.5, 200: 1, 201: 1 });
  parent.rect(0, 80, 110, 120, 120, 12, "CBD5E1");
  // Verify child badge is not lost.
  assert.ok(badge.id > 0);

  const bytes = packBoards([parent, child]);
  const m = new Movie(bytes);
  assert.equal(m.info.boards[0].nested_playing, true);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, -1, -1);
  const p0 = m.picture();
  // Every nested draw must carry id === -1 so it cannot collide with parent hit targets.
  const nestedDraws = p0.draws.filter((d) => d.id === -1);
  assert.ok(nestedDraws.length >= 4);
  validPixels(await compare(bytes, { board: 0, steps: [{}, { dt: .15 }, { dt: .22 }, { dt: .35 }] }));
});

test("ComponentOrigin overrides child artboard anchor accurately", async () => {
  const child = new Board("Card", 100, 80);
  child.paint(0, "0EA5E9");
  child.rect(0, 30, 25, 36, 26, 4, "FDE047");

  const parent = new Board("Host", 280, 200);
  parent.paint(0, "0F172A");
  const n1 = parent.add(92, { 5: 0, 13: 140, 14: 100, 15: 0.25, 197: 1 });
  parent.add(1039, { 5: n1, 1040: 0.5, 1041: 0.5 });

  const bytes = packBoards([parent, child]);
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  validPixels(await compare(bytes, { board: 0, steps: [{}] }));
});

test("quantized nested state machine matches official pixels across static, clip and machine hosts", async () => {
  const steps = [0, .034, .102, .241, .277, .123, .122, .362, .139, .23, .201].map((dt) => ({ dt }));

  function buildQuantScene(mode) {
    const child = new Board("Child", 160, 100);
    child.paint(0, "1E293B");
    const box = child.rect(0, 28, 50, 24, 24, 3, "F43F5E");
    child.clip("Slide", 45, [[box.id, 13, [[0, 17], [45, 110]]]], 1);
    addSimpleMachine(child, 0);

    const parent = new Board("Parent", 200, 120);
    parent.paint(0, "F1F5F9");
    const marker = parent.rect(0, 10, 10, 10, 10, 0, "64748B");
    const nested = parent.add(92, { 5: 0, 13: 20, 14: 10, 197: 1, 907: 1.2, 908: 6 });
    parent.add(95, { 5: nested, 198: 0 });
    if (mode === "clip" || mode === "machine") {
      parent.clip("Idle", 60, [[marker.id, 13, [[0, 10], [60, 22]]]], 1);
    }
    if (mode === "machine") {
      addSimpleMachine(parent, 0);
    }
    return packBoards([parent, child]);
  }

  for (const [mode, cfg] of [["static", {}], ["clip", { clip: 0 }], ["machine", { machine: 0 }]]) {
    const bytes = buildQuantScene(mode);
    const m = new Movie(bytes);
    assert.equal(m.info.boards[0].nested_playing, true);
    validPixels(await compare(bytes, { ...cfg, steps }));
  }
});

test("state machine host advances nested state machine once per step (double-advance regression)", async () => {
  const child = new Board("Dial", 120, 120);
  child.paint(0, "0F172A");
  const bar = child.rect(0, 10, 60, 22, 60, 4, "38BDF8");
  child.clip("Sweep", 60, [[bar.id, 13, [[0, 15], [60, 105]]]], 1);
  addSimpleMachine(child, 0);

  const parent = new Board("Panel", 200, 160);
  parent.paint(0, "E2E8F0");
  const n = parent.add(92, { 5: 0, 13: 40, 14: 20, 197: 1, 907: 1.5 });
  parent.add(95, { 5: n, 198: 0 });
  parent.clip("Hold", 60, []);
  addSimpleMachine(parent, 0);

  const bytes = packBoards([parent, child]);
  // 86ms step catches any double-advance in reference.mjs or runtime immediately.
  validPixels(await compare(bytes, { machine: 0, steps: [{}, { dt: .086 }, { dt: .086 }, { dt: .172 }] }));
});

test("NestedSimpleAnimation workArea/speed/pause and NestedRemapAnimation match official pixels", async () => {
  const child = new Board("Meter", 160, 80);
  child.paint(0, "111827");
  const needle = child.rect(0, 20, 40, 20, 30, 3, "10B981");
  // Authored speed 1.5 with workArea [12, 72] and pingPong loop.
  child.clip("Swing", 90, [[needle.id, 13, [[0, 10], [90, 150]]]], 2, {
    58: 1.5,
    60: 12,
    61: 72,
    62: 1,
  });

  const parent = new Board("Deck", 240, 200);
  parent.paint(0, "F8FAFC");
  // Instance A: NestedSimpleAnimation with speed 0.8 and host pause toggled by parent clip.
  const instA = parent.add(92, { 5: 0, 13: 40, 14: 15, 197: 1 });
  parent.add(96, { 5: instA, 198: 0, 199: 0.8, 200: 1, 201: 1 });
  // Instance B: NestedRemapAnimation driven from time 0 -> 1.5 by parent clip.
  const instB = parent.add(92, { 5: 0, 13: 40, 14: 105, 197: 1 });
  const remap = parent.add(98, { 5: instB, 198: 0, 200: 1, 202: 0 });
  parent.clip("Drive", 60, [
    [remap, 202, [[0, 0], [60, 1.5]]],
    [instA, 895, [[0, 0], [30, 1], [45, 0]]],
  ], 1);

  const bytes = packBoards([parent, child]);
  validPixels(
    await compare(bytes, {
      clip: 0,
      steps: [{}, { dt: .12 }, { dt: .2 }, { dt: .25 }, { dt: .22 }, { dt: .3 }],
    }),
  );
});

test("NestedBool and NestedNumber drive child state machine while child IDs stay isolated from parent hits", async () => {
  const child = new Board("Lamp", 100, 100);
  child.paint(0, "1E293B");
  const bulb = child.oval(0, 50, 50, 48, 48, "475569");
  child.clip("Off", 30, [[bulb.id, 13, [[0, 25], [30, 25]]], [bulb.color, 37, [[0, 0xff475569]]]], 0);
  child.clip("On", 30, [[bulb.id, 13, [[0, 75], [30, 75]]], [bulb.color, 37, [[0, 0xfffacc15]]]], 0);
  child.add(53, { 55: "LampSM" });
  child.add(59, { 138: "active", 141: 0 }); // input 0: bool
  child.add(56, { 138: "level", 140: 0 }); // input 1: number
  child.add(57, { 138: "L1" });
  child.add(61, { 149: 0 }); // state 0: Off
  child.add(65, { 151: 1 }); // transition 0 -> 1 when active==true && level>=5
  child.add(71, { 155: 0, 156: 0 });
  child.add(70, { 155: 1, 156: 3, 157: 5 });
  child.add(61, { 149: 1 }); // state 1: On
  child.add(62);
  child.add(63);
  child.add(65, { 151: 0 });
  child.add(64);

  const parent = new Board("Switchboard", 240, 140);
  parent.paint(0, "F8FAFC");
  // Parent shape at slot 1 with a listener on slot 1.
  const button = parent.rect(0, 195, 70, 40, 40, 6, "2563EB");
  const n = parent.add(92, { 5: 0, 13: 20, 14: 20, 197: 1 });
  const nsm = parent.add(95, { 5: n, 198: 0 });
  const nb = parent.add(123, { 5: nsm, 237: 0, 238: 0 });
  const nn = parent.add(124, { 5: nsm, 237: 1, 239: 0 });
  parent.clip("Activate", 60, [
    [nb, 238, [[0, 0], [20, 1]]],
    [nn, 239, [[0, 1], [30, 8]]],
  ], 0);
  parent.add(53, { 55: "HostSM" });
  parent.add(59, { 138: "armed", 141: 0 });
  parent.add(57, { 138: "L1" });
  parent.add(61, { 149: 0 });
  parent.add(62);
  parent.add(63);
  parent.add(65, { 151: 0 });
  parent.add(64);
  parent.add(114, { 224: button.id, 225: 6 });
  parent.add(117, { 227: 0, 228: 1 });

  const bytes = packBoards([parent, child]);
  const m = new Movie(bytes);
  m.select(0, -1, 0);
  const pic = m.picture();
  const ctx = createCanvas(240, 140).getContext("2d");
  const targets = new Set([button.id]);
  // Clicking over the nested child shape (which internally also sits at child slot 1) must NOT hit parent slot 1.
  assert.equal(hit(ctx, pic, targets, 45, 70), -1);
  // Clicking the actual parent button hits parent slot 1.
  assert.equal(hit(ctx, pic, targets, 195, 70), button.id);

  validPixels(
    await compare(bytes, {
      machine: 0,
      steps: [{}, { dt: .2 }, { dt: .2 }, { dt: .25 }, { dt: .3 }],
    }),
  );
});

test("deep 3-level nesting with forward artboard references matches official pixels", async () => {
  // Board 0 -> Board 2 (forward ref) -> Board 1
  const root = new Board("Root", 220, 160);
  root.paint(0, "F1F5F9");
  const nMid = root.add(92, { 5: 0, 13: 20, 14: 20, 197: 2 });
  root.add(96, { 5: nMid, 198: 0, 200: 1, 201: 1 });

  const leaf = new Board("Leaf", 60, 60);
  leaf.paint(0, "10B981");
  const dot = leaf.oval(0, 15, 30, 20, 20, "FFFFFF");
  leaf.clip("Pulse", 60, [[dot.id, 13, [[0, 15], [60, 45]]]], 1);

  const mid = new Board("Mid", 160, 120);
  mid.paint(0, "334155");
  const nLeaf = mid.add(92, { 5: 0, 13: 15, 14: 30, 197: 1 });
  mid.add(96, { 5: nLeaf, 198: 0, 199: 2, 200: 1, 201: 1 });
  mid.clip("Shift", 60, [[nLeaf, 13, [[0, 15], [60, 80]]]], 1);

  const bytes = packBoards([root, leaf, mid]);
  validPixels(await compare(bytes, { board: 0, steps: [{}, { dt: .15 }, { dt: .25 }, { dt: .35 }] }));
});

test("nested cycles and invalid references preserve valid siblings and emit warnings", () => {
  // Mutual cycle: boards stay loadable, cyclic edges isolated with warning.
  const a = new Board("A", 50, 50);
  a.add(92, { 5: 0, 197: 1 });
  const b = new Board("B", 50, 50);
  b.paint(0, "FF5544");
  b.add(92, { 5: 0, 197: 0 });
  const mutual = new Movie(packBoards([a, b]));
  assert.ok(mutual.info.boards[0].warnings.includes("NestedArtboardCycle"));
  assert.ok(mutual.info.boards[1].warnings.includes("NestedArtboardCycle"));
  mutual.select(0);
  assert.equal(mutual.picture().draws.length, 0);
  mutual.select(1);
  assert.equal(mutual.picture().draws.length, 1);

  // Self-loop with non-cyclic incoming edge: incoming edge renders, self-loop pruned.
  const root = new Board("Root", 80, 80);
  root.add(92, { 5: 0, 13: 10, 14: 10, 197: 1 });
  const selfLoop = new Board("Self", 40, 40);
  selfLoop.paint(0, "22AA66");
  selfLoop.add(92, { 5: 0, 197: 1 });
  const incoming = new Movie(packBoards([root, selfLoop]));
  assert.ok(!incoming.info.boards[0].warnings.includes("NestedArtboardCycle"));
  assert.ok(incoming.info.boards[1].warnings.includes("NestedArtboardCycle"));
  incoming.select(0);
  const d0 = incoming.picture().draws;
  assert.equal(d0.length, 1);
  assert.equal(d0[0].transform.x, 10);
  assert.equal(d0[0].transform.y, 10);
  incoming.select(1);
  assert.equal(incoming.picture().draws.length, 1);

  // Explicit out-of-range 197 is isolated with NestedArtboardMissing: keeps
  // host draws and valid sibling children, never maps to board 0 or inflates instances.
  const badHost = new Board("BadHost", 80, 80);
  badHost.rect(0, 20, 20, 16, 16, 0, "FF0000");
  badHost.add(92, { 5: 0, 197: 9 });
  badHost.add(92, { 5: 0, 13: 30, 14: 30, 197: 1 });
  const goodChild = new Board("GoodChild", 30, 30);
  goodChild.rect(0, 15, 15, 10, 10, 0, "0000FF");
  const isolated = new Movie(packBoards([badHost, goodChild]));
  assert.ok(isolated.info.boards[0].warnings.includes("NestedArtboardMissing"));
  isolated.select(0);
  const isoPic = isolated.picture();
  assert.equal(isoPic.draws.length, 2);
  assert.equal(isoPic.draws.filter((d) => d.id >= 0).length, 1);
  assert.equal(isoPic.draws.filter((d) => d.id === -1).length, 1);
  isolated.dispose();

  // Bottom-up depth 19 rejected
  const bottomUp = [];
  for (let i = 0; i < 20; i++) {
    const brd = new Board("L" + i, 50, 50);
    if (i > 0) brd.add(92, { 5: 0, 197: i - 1 });
    else brd.rect(0, 10, 10, 10, 10, 0, "FF0000");
    bottomUp.push(brd);
  }
  assert.throws(() => new Movie(packBoards(bottomUp)), /depth/);

  // Exponential DAG expansion rejected before allocation
  const dag = [];
  for (let i = 0; i < 10; i++) {
    const brd = new Board("D" + i, 50, 50);
    if (i < 9) {
      brd.add(92, { 5: 0, 197: i + 1 });
      brd.add(92, { 5: 0, 197: i + 1 });
    } else brd.rect(0, 10, 10, 10, 10, 0, "00FF00");
    dag.push(brd);
  }
  assert.throws(() => new Movie(packBoards(dag)), /instance limit/);

  // Warnings for NestedTrigger (122), non-default NestedBlendMode, and invalid NestedInput
  const leaf = new Board("Leaf", 60, 60);
  leaf.rect(0, 20, 20, 10, 10, 0, "FFFFFF");
  leaf.clip("Idle", 30, []);
  addSimpleMachine(leaf, 0);
  const host = new Board("Host", 80, 80);
  const nh = host.add(92, { 5: 0, 23: 14, 197: 1 });
  const nsm = host.add(95, { 5: nh, 198: 0 });
  host.add(122, { 5: nsm, 237: 0 });
  host.add(124, { 5: nsm, 237: 99, 239: 1 });
  const m = new Movie(packBoards([host, leaf]));
  const w = new Set(m.info.boards[0].warnings);
  assert.ok(w.has("NestedTrigger"));
  assert.ok(w.has("NestedBlendMode"));
  assert.ok(w.has("NestedInput"));
});

test("NestedSimpleAnimation ping-pong, reverse speeds, work area and large steps match official pixels", async () => {
  const steps = [0, .034, .102, .241, .277, .123, .122, .362, .139, .23, .201, 2.35, 5.17].map(
    (dt) => ({ dt }),
  );
  const cases = [
    { name: "pingpong +1/+1", loop: 2, clipSpeed: 1, instSpeed: 1, work: null },
    { name: "pingpong +1/+1 work", loop: 2, clipSpeed: 1, instSpeed: 1, work: [5, 22] },
    { name: "pingpong -1/+1", loop: 2, clipSpeed: -1, instSpeed: 1, work: null },
    { name: "pingpong -1/+1 work", loop: 2, clipSpeed: -1, instSpeed: 1, work: [5, 22] },
    { name: "pingpong -1/-1", loop: 2, clipSpeed: -1, instSpeed: -1, work: null },
    { name: "pingpong +1/-1", loop: 2, clipSpeed: 1, instSpeed: -1, work: null },
    { name: "loop -1/+1", loop: 1, clipSpeed: -1, instSpeed: 1, work: null },
    { name: "loop -1/+1 work", loop: 1, clipSpeed: -1, instSpeed: 1, work: [5, 22] },
    { name: "loop -1/-1", loop: 1, clipSpeed: -1, instSpeed: -1, work: null },
    { name: "loop +1/-1", loop: 1, clipSpeed: 1, instSpeed: -1, work: null },
    { name: "loop +1/+1 work", loop: 1, clipSpeed: 1, instSpeed: 1, work: [5, 22] },
  ];
  for (const cfg of cases) {
    const host = new Board("Host", 280, 160);
    const slot = host.add(92, { 5: 0, 13: 20, 14: 20, 197: 1 });
    host.add(96, { 5: slot, 198: 0, 199: cfg.instSpeed, 201: 1 });

    const child = new Board("Child", 215, 110);
    const box = child.rect(0, 26, 55, 31, 70, 0, "E11D48");
    const opts = { 58: cfg.clipSpeed };
    if (cfg.work) {
      opts[60] = cfg.work[0];
      opts[61] = cfg.work[1];
      opts[62] = 1;
    }
    child.clip("Slide", 30, [[box.id, 13, [[0, 26], [30, 190]]]], cfg.loop, opts);

    const bytes = packBoards([host, child]);
    const results = await compare(bytes, { steps });
    for (const [i, sample] of results.entries()) {
      assert.ok(
        sample.mean < .12 && sample.fraction < .003,
        JSON.stringify({ case: cfg.name, i, ...sample }),
      );
    }
  }
});

test("an unassigned artboard slot never falls back to the first artboard", () => {
  const child = new Board("Child", 32, 32);
  child.paint(0, "F37A34");
  const parent = new Board("Parent", 200, 100);
  parent.add(92, { 5: 0, 13: 120 });
  parent.add(92, { 5: 0, 13: 110, 197: 0xffffffff });
  parent.add(92, { 5: 0, 13: 40, 197: 0 });
  const movie = new Movie(packBoards([child, parent]));
  movie.select(1);
  assert.deepEqual(movie.picture().draws.map((draw) => draw.transform.x), [40]);
  movie.dispose();
});

test("explicit out-of-range NestedArtboard 197 is isolated without hijacking board 0, inflating budget, or hiding warnings", async () => {
  const host = new Board("Host", 160, 100);
  host.rect(0, 35, 50, 30, 30, 0, "D32F2F");
  // Explicit out-of-range 197=5 (must NOT map to board 0 or count against instance limit)
  host.add(92, { 5: 0, 13: 80, 14: 20, 197: 5 });
  // Sibling valid NestedArtboard pointing to board 1
  host.add(92, { 5: 0, 13: 95, 14: 30, 197: 1 });

  const child = new Board("Child", 40, 40);
  child.rect(0, 20, 20, 24, 24, 0, "1976D2");

  const bytes = packBoards([host, child]);
  validPixels(await compare(bytes, { steps: [{}] }));

  const m = new Movie(bytes);
  assert.ok(m.info.boards[0].warnings.includes("NestedArtboardMissing"));
  assert.ok(!m.info.boards[1].warnings.includes("NestedArtboardMissing"));
  m.select(0);
  const pic = m.picture();
  // Only host's red rect (id >= 0) and valid child's blue rect (id === -1) — zero fake draws.
  assert.equal(pic.draws.length, 2);
  assert.equal(pic.draws.filter((d) => d.id >= 0).length, 1);
  assert.equal(pic.draws.filter((d) => d.id === -1).length, 1);
  m.dispose();

  // Many missing references (300 > MAX_NESTED_INSTANCES=256) do NOT inflate valid instance budget.
  const many = new Board("ManyMissing", 80, 80);
  many.rect(0, 40, 40, 20, 20, 0, "388E3C");
  for (let i = 0; i < 300; i++) {
    many.add(92, { 5: 0, 197: 99 });
  }
  const mm = new Movie(many.bytes());
  assert.ok(mm.info.boards[0].warnings.includes("NestedArtboardMissing"));
  mm.select(0);
  assert.equal(mm.picture().draws.length, 1);
  mm.dispose();
});
