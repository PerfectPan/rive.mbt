import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { aotRejection } from "../app/lab/error-copy.mjs";
import { createCanvas } from "@napi-rs/canvas";
import { compile } from "../packages/aot/compile.mjs";
import { CompileError } from "../packages/aot/source.mjs";
import { compileTarget, openCompiled } from "../packages/lab/runtime/compiled.mjs";
import { createBackend, observation, replay } from "../packages/lab/session.mjs";
import { assetDigest } from "../packages/lab/trace.mjs";
import { fallbackMode } from "../packages/host/mode-guidance.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { featuredSamples } from "../tools/artboards/featured.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { tideBytes } from "../tools/artboards/tide.mjs";
import { atlasBytes } from "../tools/artboards/atlas.mjs";
import { floristBytes } from "../tools/artboards/florist.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

function hasMintRing(pixels) {
  for (let i = 0; i < pixels.length; i += 4) {
    if (pixels[i] < 140 && pixels[i + 1] > 220 && pixels[i + 2] < 210) return true;
  }
  return false;
}

function controlFixture({
  noneName = "none", pulseName = "pulse", initial = "none", literal = "pulse",
  label = "Tap", setup, afterClips,
} = {}) {
  const b = new Board("Control", 240, 180, { 583: 0 });
  const target = b.add(3, { 5: 0, 13: 120, 14: 90 });
  const path = b.add(7, { 5: target, 20: 60, 21: 30, 31: 6 });
  const fill = b.add(20, { 5: target });
  b.add(18, { 5: fill, 37: 0xffff9475 });
  const semantic = b.add(668, { 5: target, 982: 1, 983: label });
  const solo = b.add(147, { 5: 0 });
  const idle = b.group(noneName, 0, 0, solo);
  const pressed = b.group(pulseName, 0, 0, solo);
  b.records[solo + 1][1][296] = idle;
  const idleShape = b.rect(idle, 40, 40, 30, 30, 0, "FF755F");
  const pressedShape = b.rect(pressed, 40, 40, 30, 30, 0, "66F4BF");
  const ids = {
    target, path, fill, semantic, solo, idle, pressed,
    idleShape: idleShape.id, pressedShape: pressedShape.id,
  };
  setup?.(b, ids);
  b.clip("Pulse", 180, [[target, 13, [[0, 120], [180, 120]]]], 0);
  afterClips?.(b, ids);
  b.add(53, { 55: "Pulse" });
  b.add(57);
  b.add(61, { 149: 0 });
  b.add(62);
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  b.add(654, { 138: "Pulse", 224: target });
  b.add(658, { 965: 6 });
  b.add(669, { 965: 16 });
  b.add(670);
  b.add(471, { 635: literal });
  b.add(447, { 586: 635, 587: 1, 588: [0, 0] });
  b.add(487);
  b.records.splice(solo + 2, 0, [447, { 586: 296, 588: [0, 0] }]);
  b.records.splice(1, 0, [435, { 557: "Beacon" }], [443, { 557: "lastPressed" }],
    [437, { 4: "Default", 566: 0 }], [433, { 554: 0, 561: initial }]);
  return { b, ids };
}

function record(b, kind) {
  return b.records.find(([entry]) => entry === kind);
}

test("constructed string/Solo fixture compiles with altered names and writes", async () => {
  const { b } = controlFixture({
    noneName: "off", pulseName: "on", initial: "on", literal: "off", label: "Toggle",
  });
  const { info, createPlayer } = await moduleFor(b.bytes(), { board: 0, machine: 0 });
  assert.deepEqual(info.string, { path: "lastPressed", initial: "on" });
  const p = createPlayer();
  try {
    assert.equal(p.vmGet("lastPressed"), "on");
    const [node] = p.semanticNodes();
    assert.deepEqual([node.label, node.role, node.actions], ["Toggle", 1, ["tap"]]);
    assert.equal(p.semanticAction(node.key, "tap"), true);
    assert.equal(p.vmGet("lastPressed"), "off");
    p.vmSetString("lastPressed", "on");
    assert.equal(p.vmGet("lastPressed"), "on");
    p.advance(0);
    assert.equal(p.vmGet("lastPressed"), "on");
  } finally {
    p.dispose();
  }
});

test("AOT Pulse host writes, misses, cancellation, secondary buttons and instances", async t => {
  const bytes = pulseBytes();
  const { createPlayer, info } = await moduleFor(bytes, { board: 0, machine: 0 });
  const a = createPlayer(), b = createPlayer();
  t.after(() => { a.dispose(); b.dispose(); });
  const canvas = createCanvas(info.width, info.height);
  const ctx = canvas.getContext("2d");
  function mint(p) {
    p.draw(ctx);
    return hasMintRing(ctx.getImageData(0, 0, info.width, info.height).data);
  }
  assert.equal(a.vmGet("lastPressed"), "none");
  assert.equal(mint(a), false);
  a.vmSetString("lastPressed", "pulse");
  assert.equal(a.vmGet("lastPressed"), "pulse");
  assert.equal(mint(a), false);
  a.advance(0);
  assert.equal(mint(a), true);
  assert.equal(mint(b), false);
  assert.equal(b.vmGet("lastPressed"), "none");
  a.vmSetString("lastPressed", "missing");
  a.advance(0);
  assert.equal(a.vmGet("lastPressed"), "missing");
  assert.equal(mint(a), true);
  assert.throws(() => a.vmSetString("other", "pulse"), RangeError);
  assert.throws(() => a.vmSetString("lastPressed", 1), RangeError);
  const semantic = a.semanticNodes()[0];
  assert.equal(b.semanticAction(semantic.key, "tap"), false);
  assert.equal(b.vmGet("lastPressed"), "none");
  // Actual Pulse target center at time zero.
  a.vmSetString("lastPressed", "none");
  a.advance(0);
  assert.equal(a.pointerDown(400, 230), false);
  assert.equal(a.pointerExit(400, 230), false);
  assert.equal(a.pointerUp(400, 230), false);
  assert.equal(a.vmGet("lastPressed"), "none");
  assert.equal(a.pointerDown(400, 230, 1), false);
  assert.equal(a.pointerUp(400, 230, 1), false);
  assert.equal(a.vmGet("lastPressed"), "none");
  assert.equal(a.pointerDown(400, 230), false);
  assert.equal(a.pointerUp(400, 230), true);
  assert.equal(a.vmGet("lastPressed"), "pulse");
  const [node] = a.semanticNodes();
  assert.equal(a.semanticAction(node.key, "tap"), true);
  assert.equal(a.vmGet("lastPressed"), "pulse");
  assert.equal(b.vmGet("lastPressed"), "none");
  a.dispose();
  assert.throws(() => a.semanticNodes(), /disposed/);
  assert.throws(() => a.vmGet("lastPressed"), /disposed/);
  assert.throws(() => a.vmSetString("lastPressed", "pulse"), /disposed/);
  assert.throws(() => a.semanticAction(node.key, "tap"), /disposed/);
});

test("AOT string controls reject malformed fixture variants at their intended guards", async () => {
  const variants = [
    [b => { delete record(b, 1)[1][583]; }, /invalid string control root reference/],
    [b => { record(b, 1)[1][583] = 1; }, /invalid string control root reference/],
    [b => { record(b, 443)[1][557] = "last/Pressed"; }, /invalid model path name/],
    [b => {
      b.records.find(([k, p]) => k === 2 && p[4] === "none")[1][4] = "pulse";
    }, /duplicate Solo option name/],
    [b => {
      b.records.find(([k, p]) => k === 2 && p[4] === "none")[1][5] = 0;
    }, /invalid Solo option count/],
    [b => { record(b, 147)[1][296] = 0; }, /invalid Solo active option/],
    [b => {
      b.records.find(([k, p]) => k === 2 && p[4] === "none")[1][18] = 0;
    }, /unsupported Solo option opacity/],
    [b => {
      const i = b.records.findIndex(([k, p]) => k === 447 && p[586] === 296);
      b.records.splice(i, 1);
    }, /invalid string binding count/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 296)[1][588] = [0, 1];
    }, /invalid string binding path/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 296)[1][587] = 1;
    }, /invalid string binding flags/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 296)[1][586] = 297;
    }, /invalid string binding property/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 635)[1][587] = 0;
    }, /invalid string listener binding flags/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 635)[1][588] = [0, 1];
    }, /invalid string binding path/],
    [b => {
      b.records.find(([k, p]) => k === 447 && p[586] === 635)[1][586] = 296;
    }, /invalid string listener binding property/],
    [b => {
      const i = b.records.findIndex(([k, p]) => k === 668 && p[5] === 1);
      b.records.splice(i, 1);
    }, /one semantic target/],
  ];
  for (const [edit, pattern] of variants) {
    const { b } = controlFixture();
    edit(b);
    await assert.rejects(compile(b.bytes(), { board: 0, machine: 0 }),
      e => e instanceof CompileError && pattern.test(e.message), String(pattern));
  }
  const extraSemantic = controlFixture({
    setup(b, ids) { b.add(668, { 5: ids.target, 982: 1, 983: "Extra" }); },
  });
  await assert.rejects(compile(extraSemantic.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /one semantic target/.test(e.message));
  const rig = controlFixture({ setup(b) { b.add(40, { 5: 0, 89: 10 }); } });
  await assert.rejects(compile(rig.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /unsupported rig component in string control/.test(e.message));
  const nested = controlFixture({ setup(b) { b.add(92, { 5: 0, 197: 0xffffffff }); } });
  await assert.rejects(compile(nested.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /unsupported string control component 92/.test(e.message));
  const groupTarget = controlFixture();
  record(groupTarget.b, 654)[1][224] = groupTarget.ids.idle;
  await assert.rejects(compile(groupTarget.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /invalid string control target/.test(e.message));
  const optionTarget = controlFixture();
  record(optionTarget.b, 654)[1][224] = optionTarget.ids.idleShape;
  await assert.rejects(compile(optionTarget.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /string control target must be outside Solo/.test(e.message));
  const stroke = controlFixture();
  record(stroke.b, 20)[0] = 24;
  await assert.rejects(compile(stroke.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /one filled rounded rectangle/.test(e.message));
  const optionAnimation = controlFixture({
    afterClips(b, ids) {
      b.clip("Option", 60, [[ids.idleShape, 13, [[0, 0], [60, 10]]]], 0);
    },
  });
  await assert.rejects(compile(optionAnimation.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /animated Solo option geometry/.test(e.message));
  const semanticAnimation = controlFixture({
    afterClips(b, ids) {
      b.clip("Semantic", 60, [[ids.semantic, 997, [[0, false]]]], 0);
    },
  });
  await assert.rejects(compile(semanticAnimation.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /animated semantic control/.test(e.message));
  const targetProperty = controlFixture();
  record(targetProperty.b, 26)[1][53] = 18;
  await assert.rejects(compile(targetProperty.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /unsupported animated target property 18/.test(e.message));
  const secondMachine = controlFixture();
  secondMachine.b.add(53, { 55: "Second" });
  secondMachine.b.add(57);
  secondMachine.b.add(61, { 149: 0 });
  secondMachine.b.add(63);
  secondMachine.b.add(65, { 151: 0 });
  secondMachine.b.add(64);
  await assert.rejects(compile(secondMachine.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /one state machine and one listener/.test(e.message));
  const secondListener = controlFixture();
  secondListener.b.add(654, { 138: "Second", 224: secondListener.ids.target });
  secondListener.b.add(658, { 965: 6 });
  secondListener.b.add(669, { 965: 16 });
  secondListener.b.add(670);
  secondListener.b.add(471, { 635: "pulse" });
  secondListener.b.add(447, { 586: 635, 587: 1, 588: [0, 0] });
  secondListener.b.add(487);
  await assert.rejects(compile(secondListener.b.bytes(), { board: 0, machine: 0 }),
    e => e instanceof CompileError && /one state machine and one listener/.test(e.message));
  await assert.rejects(compile(load("scripted_string.riv")),
    e => e instanceof CompileError && /unsupported record 435 ViewModel/.test(e.message));
});

test("AOT compiled adapter replays visits, string writes and rejects wrong types or paths", async t => {
  const bytes = pulseBytes();
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const config = { board: 0, machine: 0, clip: -1, watch: [{ path: "lastPressed", kind: "string" }] };
  const driver = openCompiled(module, config);
  assert.equal(driver.read().values.lastPressed, "none");
  assert.ok(driver.capabilities.includes("set"));
  driver.do({ op: "set", kind: "string", path: "lastPressed", value: "pulse" });
  assert.equal(driver.read().values.lastPressed, "pulse");
  driver.dispose();
  assert.throws(() => openCompiled(module, { ...config, watch: [{ path: "lastPressed", kind: "enum" }] }),
    /Unknown compiled property/);
  assert.throws(() => openCompiled(module, { ...config, watch: [{ path: "other", kind: "string" }] }),
    /Unknown compiled property/);
  assert.throws(() => openCompiled(module, { ...config, board: 1 }), /different board or playback mode/);
  const wrong = openCompiled(module, config);
  assert.throws(() => wrong.do({ op: "set", kind: "number", path: "lastPressed", value: 1 }),
    /string property requires a string value/);
  assert.throws(() => wrong.do({ op: "set", kind: "string", path: "other", value: "pulse" }),
    /Unknown compiled property/);
  wrong.dispose();
  const sha256 = await assetDigest(bytes);
  const moonbit = await createBackend("moonbit", bytes);
  const aot = await createBackend("aot", bytes, { compiled: { module, sha256 } });
  const base = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "lastPressed", kind: "string" }], steps: [],
  };
  const runs = [
    {
      partialValue: "none",
      steps: [
        { op: "advance", seconds: 1.48 },
        { op: "act", action: "tap", target: { role: 1, label: "Pulse" } },
        { op: "advance", seconds: 0 },
        { op: "expect", kind: "value", path: "lastPressed", equals: "pulse" },
      ],
    },
    {
      partialValue: "pulse",
      steps: [
        { op: "set", kind: "string", path: "lastPressed", value: "pulse" },
        { op: "advance", seconds: 0 },
        { op: "expect", kind: "value", path: "lastPressed", equals: "pulse" },
      ],
    },
  ];
  for (const { steps, partialValue } of runs) {
    const trace = { ...base, steps };
    const left = await replay(moonbit, trace);
    const right = await replay(aot, trace);
    t.after(() => { left.dispose(); right.dispose(); });
    assert.deepEqual(right.driver.read().values, left.driver.read().values);
    assert.deepEqual(observation(right.driver.read(), { geometry: true }),
      observation(left.driver.read(), { geometry: true }));
    const partial = await replay(aot, trace, { until: 1 });
    t.after(partial.dispose);
    assert.equal(partial.driver.read().values.lastPressed, partialValue);
  }
  const first = await replay(aot, { ...base, steps: [{ op: "advance", seconds: 0 }] });
  t.after(first.dispose);
  const second = await replay(aot, { ...base, steps: [{ op: "advance", seconds: 0 }] });
  t.after(second.dispose);
  const [anchor] = first.driver.read().nodes;
  assert.equal(second.driver.read().values.lastPressed, "none");
  assert.equal(first.driver.do({ op: "act", key: anchor.key, action: "tap" }), true);
  assert.equal(first.driver.read().values.lastPressed, "pulse");
  assert.equal(second.driver.read().values.lastPressed, "none");
});

test("Lab copy maps string-control and limit diagnostics", () => {
  const root = aotRejection("invalid string control root reference");
  assert.match(root, /根字符串路径/);
  assert.ok(root.includes("invalid string control root reference"));
  const path = aotRejection("invalid string binding path");
  assert.match(path, /根字符串路径/);
  assert.ok(path.includes("invalid string binding path"));
  const size = aotRejection("file exceeds 1 MiB");
  assert.match(size, /资源限制/);
  assert.ok(size.includes("file exceeds 1 MiB"));
  const record = aotRejection("record limit exceeded");
  assert.match(record, /资源限制/);
  assert.ok(record.includes("record limit exceeded"));
  assert.match(aotRejection("string controls require their state machine"), /播放模式/);
});

test("all built-in Lab samples compile in their default mode", async () => {
  const legacy = ["signal", "airship", "radio", "orbit", "koi"];
  const samples = [
    ...featuredSamples().map(({ id, bytes }) => [id, bytes]),
    ["tide", tideBytes()],
    ["atlas", atlasBytes()],
    ["florist", floristBytes()],
    ["sky", skyBytes()],
    ["pulse", pulseBytes()],
    ...legacy.map(id => [id, readFileSync(new URL(`../examples/${id}.riv`, import.meta.url))]),
  ];
  assert.equal(samples.length, 13);
  for (const [id, bytes] of samples) {
    assert.ok(bytes instanceof Uint8Array && bytes.length > 0, id);
    const movie = new Movie(bytes);
    let mode;
    try {
      mode = fallbackMode(movie.info.boards[0]);
    } finally {
      movie.dispose();
    }
    const { code, info } = await compile(bytes, compileTarget({ board: 0, ...mode }));
    assert.equal(info.board, 0, id);
    const compiled = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
    assert.deepEqual(compiled.info, info);
    const p = compiled.createPlayer();
    const canvas = createCanvas(info.width, info.height);
    try {
      p.advance(0);
      p.draw(canvas.getContext("2d"));
    } finally {
      p.dispose();
    }
  }
});
