// @ts-check
import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { createBackend, observation, replay } from "../packages/lab/session.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";
import { featuredSamples } from "../tools/artboards/featured.mjs";

const EXPECTED = [
  ["aurora", "极光观测站", "层叠光幕 · 状态切换"],
  ["reef", "珊瑚潮汐", "骨骼游动 · 触发反馈"],
  ["foundry", "铸造车间", "数值控制 · 独立编译"],
];

function render(movie, dt = 0) {
  const { width, height } = movie.board;
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext("2d");
  drawFrame(ctx, movie.board, movie.picture(dt));
  return { pixels: ctx.getImageData(0, 0, width, height).data, width, height };
}

function diffCount(a, b, threshold = 10) {
  let far = 0;
  for (let i = 0; i < a.length; i += 4) {
    if (Math.abs(a[i] - b[i]) > threshold ||
      Math.abs(a[i + 1] - b[i + 1]) > threshold ||
      Math.abs(a[i + 2] - b[i + 2]) > threshold ||
      Math.abs(a[i + 3] - b[i + 3]) > threshold) far++;
  }
  return far;
}

function visible(pixels) {
  let count = 0;
  for (let i = 3; i < pixels.length; i += 4) if (pixels[i] > 0) count++;
  return count;
}

const byId = new Map(featuredSamples().map((item) => [item.id, item]));

test("featuredSamples exposes the exact ordered, fresh, deterministic contract", () => {
  const first = featuredSamples();
  const second = featuredSamples();
  assert.deepEqual(first.map((s) => [s.id, s.name, s.topic]), EXPECTED);
  assert.notEqual(first, second);
  let total = 0;
  for (const [i, item] of first.entries()) {
    assert.ok(item.bytes instanceof Uint8Array);
    assert.ok(item.bytes.byteLength <= 192 * 1024, item.id + " budget");
    assert.ok(item.bytes.byteLength > 512, item.id + " non-trivial bytes");
    assert.notEqual(item.bytes, second[i].bytes);
    assert.deepEqual(item.bytes, second[i].bytes);
    assert.deepEqual(checkedBytes(item.bytes), item.bytes);
    total += item.bytes.byteLength;
    const movie = new Movie(item.bytes);
    try {
      const board = movie.info.boards[0];
      assert.deepEqual(board.warnings, []);
      assert.deepEqual(movie.info.assets ?? [], []);
      assert.deepEqual(movie.info.fonts ?? [], []);
      assert.equal(board.width, 800);
      assert.equal(board.height, 480);
      assert.ok(board.machines.length >= 1);
      assert.equal(board.machines[0].unsupported, "");
    } finally {
      movie.dispose();
    }
  }
  assert.ok(total <= 512 * 1024, "combined budget");
  assert.deepEqual(new Set(first.map((s) => s.id)), new Set(EXPECTED.map((e) => e[0])));
});

test("aurora defaults to 涌动 with live semantic and pointer selection plus pixel parity", async () => {
  const bytes = byId.get("aurora").bytes;
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    assert.equal(movie.info.boards[0].machines[0].name, "Aurora Observatory");
    assert.equal(movie.vmGet("mood").enum_value, "涌动");
    const nodes = movie.semanticNodes();
    assert.deepEqual(nodes.map((n) => n.label).sort(), ["微光", "涌动", "爆发"].sort());
    assert.deepEqual(new Set(nodes.map((n) => n.label)), new Set(["微光", "涌动", "爆发"]));
    assert.deepEqual(nodes.length, 3);
    for (const node of nodes) assert.deepEqual(node.actions, ["tap"]);
    assert.equal(nodes.find((n) => n.selected).label, "涌动");
    const base = render(movie, 0);
    assert.ok(visible(base.pixels) > base.width * base.height * 0.9);
    const later = render(movie, 0.6);
    assert.ok(diffCount(base.pixels, later.pixels) > 400, "ambient light motion");
    // Semantic tap to 爆发.
    const burst = nodes.find((n) => n.label === "爆发");
    assert.equal(movie.semanticAction(burst.key, "tap"), true);
    assert.equal(movie.vmGet("mood").enum_value, "爆发");
    assert.equal(movie.semanticNodes().find((n) => n.selected).label, "爆发");
    movie.picture(0);
    const burstFrame = render(movie, 0.1);
    assert.ok(diffCount(base.pixels, burstFrame.pixels) > 1200, "state changes pixels");
    // Pointer click on 微光.
    const calm = movie.semanticNodes().find((n) => n.label === "微光");
    const cx = calm.x + calm.width / 2, cy = calm.y + calm.height / 2;
    assert.equal(movie.pointerDown(cx, cy), false);
    assert.equal(movie.pointerUp(cx, cy), true);
    assert.equal(movie.vmGet("mood").enum_value, "微光");
    assert.equal(movie.semanticNodes().find((n) => n.selected).label, "微光");
  } finally {
    movie.dispose();
  }
  // Independent instances do not leak selection.
  const a = new Movie(bytes), b = new Movie(bytes);
  try {
    a.select(0, -1, 0);
    b.select(0, -1, 0);
    const target = a.semanticNodes().find((n) => n.label === "爆发");
    assert.equal(a.semanticAction(target.key, "tap"), true);
    assert.equal(a.vmGet("mood").enum_value, "爆发");
    assert.equal(b.vmGet("mood").enum_value, "涌动");
  } finally {
    a.dispose();
    b.dispose();
  }
  const metrics = await compare(bytes, {
    machine: 0,
    bind: true,
    steps: [
      { dt: 0, inspect(frame) {
        assert.equal(frame.movie.vmGet("mood").enum_value, "涌动");
      } },
      { dt: 0.35 },
      { dt: 0, update(vm, m) {
        vm.enum("mood").value = "爆发";
        m.vmSetEnum("mood", "爆发");
      } },
      { dt: 0.4, inspect(frame) {
        assert.equal(frame.movie.vmGet("mood").enum_value, "爆发");
      } },
      { dt: 0, update(vm, m) {
        vm.enum("mood").value = "微光";
        m.vmSetEnum("mood", "微光");
      } },
      { dt: 0.35 },
      { dt: 0, update(vm, m) {
        vm.enum("mood").value = "涌动";
        m.vmSetEnum("mood", "涌动");
      } },
      { dt: 0.5 },
    ],
  });
  validPixels(metrics);
});

test("reef motion, semantic controls, feeding trigger and official pixels", async () => {
  const bytes = byId.get("reef").bytes;
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    assert.equal(movie.info.boards[0].machines[0].name, "Tideglass Grotto");
    assert.deepEqual(movie.info.boards[0].machines[0].inputs.map((i) => [i.name, i.kind]), [["tide", "number"], ["feed", "trigger"]]);
    const nodes = movie.semanticNodes();
    assert.deepEqual(nodes.map((n) => n.label).sort(), ["平静", "涌流", "风暴", "投喂"].sort());
    assert.deepEqual(nodes.length, 4);
    for (const node of nodes) assert.deepEqual(node.actions, ["tap"]);
    assert.equal(nodes.find((n) => n.selected).label, "涌流");
    const base = render(movie, 0);
    assert.ok(visible(base.pixels) > base.width * base.height * 0.85);
    const moving = render(movie, 0.5);
    assert.ok(diffCount(base.pixels, moving.pixels) > 600, "ambient reef motion");
    // Semantic state changes.
    const calm = nodes.find((n) => n.label === "平静");
    assert.equal(movie.semanticAction(calm.key, "tap"), true);
    assert.equal(movie.inputs()[0], 0);
    assert.equal(movie.semanticNodes().find((n) => n.selected).label, "平静");
    movie.picture(0);
    const calmFrame = render(movie, 0.2);
    assert.ok(diffCount(base.pixels, calmFrame.pixels) > 800, "tide state changes pixels");
    // Pointer click on 风暴.
    const storm = movie.semanticNodes().find((n) => n.label === "风暴");
    const sx = storm.x + storm.width / 2, sy = storm.y + storm.height / 2;
    assert.equal(movie.pointerDown(sx, sy), false);
    assert.equal(movie.pointerUp(sx, sy), true);
    assert.equal(movie.inputs()[0], 2);
    assert.equal(movie.semanticNodes().find((n) => n.selected).label, "风暴");
    // Feed trigger through pointer produces an observable burst and returns.
    const feed = movie.semanticNodes().find((n) => n.label === "投喂");
    const fx = feed.x + feed.width / 2, fy = feed.y + feed.height / 2;
    const beforeFeed = render(movie, 0);
    assert.equal(movie.pointerDown(fx, fy), false);
    assert.equal(movie.pointerUp(fx, fy), true);
    const during = movie.picture(0.15);
    assert.ok(during.clips.includes(5), "feed layer starts: " + during.clips);
    const feedFrame = render(movie, 0.2);
    assert.ok(diffCount(beforeFeed.pixels, feedFrame.pixels) > 500, "feed burst visible");
    const after = movie.picture(2.4);
    assert.equal(after.clips.includes(5), false, "feed layer returns to idle");
  } finally {
    movie.dispose();
  }
  // Instance isolation.
  const a = new Movie(bytes), b = new Movie(bytes);
  try {
    a.select(0, -1, 0);
    b.select(0, -1, 0);
    const calm = a.semanticNodes().find((n) => n.label === "平静");
    assert.equal(a.semanticAction(calm.key, "tap"), true);
    assert.equal(a.inputs()[0], 0);
    assert.equal(b.inputs()[0], 1);
  } finally {
    a.dispose();
    b.dispose();
  }
  const metrics = await compare(bytes, {
    machine: 0,
    steps: [
      { dt: 0 },
      { dt: 0.3 },
      { dt: 0, input: [0, 0] },
      { dt: 0.35 },
      { dt: 0, input: [0, 2] },
      { dt: 0.3 },
      { dt: 0, input: [1, 1] },
      { dt: 0.2 },
      { dt: 1.9 },
      { dt: 0, input: [0, 1] },
      { dt: 0.3 },
    ],
  });
  validPixels(metrics);
});

test("switching reef to AOT preserves tide actions, the feeding burst and the animated manta", async t => {
  const { bytes } = byId.get("reef");
  const moonbit = await createBackend("moonbit", bytes);
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const aot = await createBackend("aot", bytes, { compiled: { module, sha256: moonbit.sha256 } });
  const trace = { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
  const open = async (backend, log) => {
    const canvas = createCanvas(800, 480);
    const session = await replay(backend, log, { canvas });
    t.after(session.dispose);
    return {
      ...session,
      pixels() {
        session.driver.draw();
        return Buffer.from(canvas.getContext("2d").getImageData(0, 0, 800, 480).data);
      },
    };
  };
  const reference = await open(moonbit, trace);
  const compiled = await open(aot, trace);
  const tap = label => ({ op: "act", action: "tap", target: { role: 12, label } });
  const advance = seconds => ({ op: "advance", seconds });
  function compareFrame(session, label) {
    assert.deepEqual(observation(session.driver.read(), { geometry: true }),
      observation(reference.driver.read(), { geometry: true }), label);
    assert.ok(session.pixels().equals(reference.pixels()), label + " pixels");
  }
  compareFrame(compiled, "initial");
  for (const step of [
    tap("平静"), advance(0.25),
    { op: "pointerDown", x: 238, y: 408 }, { op: "pointerUp", x: 238, y: 408 },
    tap("投喂"), advance(0.25),
  ]) {
    assert.equal(compiled.record(step), reference.record(step));
    compareFrame(compiled, JSON.stringify(step));
  }
  const restored = await open(aot, reference.trace());
  compareFrame(restored, "switch during feeding");
  for (const step of [advance(1.75), { op: "input", index: 1, value: 1 }, advance(0.125), advance(2.25)]) {
    assert.equal(restored.record(step), reference.record(step));
    compareFrame(restored, JSON.stringify(step));
  }
});

test("foundry speed, ignition and shutdown drive the real player and AOT player", async () => {
  const bytes = byId.get("foundry").bytes;
  const movie = new Movie(bytes);
  try {
    movie.select(0, -1, 0);
    assert.equal(movie.info.boards[0].machines[0].name, "Foundry");
    assert.deepEqual(movie.info.boards[0].machines[0].inputs.map((i) => [i.name, i.kind]), [["速度", "number"], ["运行", "boolean"]]);
    assert.deepEqual(movie.info.boards[0].machines[0].inputs.map((i) => i.initial), [1, 1]);
    const initial = movie.picture(0);
    assert.deepEqual(initial.clips, [2], "default Mid state");
    const midFrame = render(movie, 0);
    assert.ok(visible(midFrame.pixels) > midFrame.width * midFrame.height * 0.85);
    const moving = render(movie, 0.45);
    assert.ok(diffCount(midFrame.pixels, moving.pixels) > 500, "machine moves");
    // Number input changes visible driven state.
    movie.input(0, 0.4);
    movie.picture(0.05);
    assert.deepEqual(movie.picture(0).clips, [1], "Low state");
    const lowFrame = render(movie, 0.2);
    assert.ok(diffCount(midFrame.pixels, lowFrame.pixels) > 500, "speed state visible");
    movie.input(0, 1.9);
    movie.picture(0.05);
    assert.deepEqual(movie.picture(0).clips, [3], "High state");
    const highFrame = render(movie, 0.1);
    assert.ok(diffCount(lowFrame.pixels, highFrame.pixels) > 500, "high speed visible");
    // On-art stop button click.
    assert.equal(movie.pointerDown(640 + 24, 412), false);
    assert.equal(movie.pointerUp(640 + 24, 412), true);
    assert.equal(movie.inputs()[1], 0);
    assert.deepEqual(movie.picture(0.05).clips, [0], "Off state");
    const offFrame = render(movie, 0.2);
    assert.ok(diffCount(highFrame.pixels, offFrame.pixels) > 700, "off state visible");
    const offStill = render(movie, 0.4);
    assert.ok(diffCount(offFrame.pixels, offStill.pixels) < diffCount(midFrame.pixels, moving.pixels) + 200);
    // Re-ignite resumes the state matching current speed (1.9 -> High).
    assert.equal(movie.pointerDown(540 + 24, 412), false);
    assert.equal(movie.pointerUp(540 + 24, 412), true);
    assert.equal(movie.inputs()[1], 1);
    assert.deepEqual(movie.picture(0.05).clips, [3], "returns to High");
    // Mutually exclusive bands stay stable at 0/0.75/1.5 and while moving across them.
    for (const [speed, clip] of [
      [0, 1], [0.75, 1], [0.76, 2], [1.5, 2], [1.51, 3], [1.9, 3],
      [1.5, 2], [1, 2], [0.75, 1], [0.4, 1], [0, 1],
    ]) {
      movie.input(0, speed);
      movie.picture(0.05);
      assert.deepEqual(movie.picture(0).clips, [clip], "speed " + speed);
      for (let i = 0; i < 3; i++) {
        assert.deepEqual(movie.picture(0).clips, [clip], "stable at speed " + speed);
      }
    }
  } finally {
    movie.dispose();
  }
  // AOT compilation of both foundry and aurora, with live input responses.
  const aotFoundry = await moduleFor(bytes, { machine: 0 });
  assert.deepEqual(aotFoundry.info.inputs.map((i) => [i.name, i.kind]),
    [["速度", "number"], ["运行", "boolean"]]);
  const p = aotFoundry.createPlayer();
  try {
    p.advance(0);
    assert.deepEqual(p.current().clips, [2]);
    p.input(0, 0.4);
    p.advance(0.05);
    assert.deepEqual(p.current().clips, [1]);
    p.input(0, 1.8);
    p.advance(0.05);
    assert.deepEqual(p.current().clips, [3]);
    assert.equal(p.pointerDown(640 + 24, 412), false);
    assert.equal(p.pointerUp(640 + 24, 412), true);
    p.advance(0);
    assert.equal(p.current().inputs[1], 0);
    assert.deepEqual(p.current().clips, [0]);
    assert.equal(p.pointerDown(540 + 24, 412), false);
    assert.equal(p.pointerUp(540 + 24, 412), true);
    p.advance(0);
    assert.equal(p.current().inputs[1], 1);
    assert.deepEqual(p.current().clips, [3]);
    for (const [speed, clip] of [
      [0, 1], [0.75, 1], [0.76, 2], [1.5, 2], [1.51, 3], [1.9, 3],
      [1.5, 2], [1, 2], [0.75, 1], [0.4, 1], [0, 1],
    ]) {
      p.input(0, speed);
      p.advance(0.05);
      assert.deepEqual(p.current().clips, [clip], "AOT speed " + speed);
      for (let i = 0; i < 3; i++) {
        p.advance(0);
        assert.deepEqual(p.current().clips, [clip], "AOT stable at speed " + speed);
      }
    }
  } finally {
    p.dispose();
  }
  const aotAurora = await moduleFor(byId.get("aurora").bytes, { machine: 0 });
  const pa = aotAurora.createPlayer();
  try {
    pa.advance(0);
    assert.equal(pa.vmGet("mood"), "涌动");
    const calm = pa.semanticNodes().find((n) => n.label === "微光");
    assert.equal(pa.semanticAction(calm.key, "tap"), true);
    pa.advance(0);
    assert.equal(pa.vmGet("mood"), "微光");
  } finally {
    pa.dispose();
  }
  const metrics = await compare(bytes, {
    machine: 0,
    steps: [
      { dt: 0 },
      { dt: 0.3 },
      { dt: 0, input: [0, 0.4] },
      { dt: 0.25 },
      { dt: 0, input: [0, 0.75] },
      { dt: 0.25 },
      { dt: 0, input: [0, 1.5] },
      { dt: 0.25 },
      { dt: 0, input: [0, 1.9] },
      { dt: 0.3 },
      { dt: 0, input: [1, 0] },
      { dt: 0.3 },
      { dt: 0, input: [1, 1] },
      { dt: 0.3 },
    ],
  });
  validPixels(metrics);
});
