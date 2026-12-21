import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile } from "../packages/aot/compile.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { openOfficial } from "../packages/lab/runtime/official.mjs";
import { official } from "./official-runtime.mjs";
import { load } from "./upstream/snapshot.mjs";

async function moduleFor(bytes, options) {
  const { code, info } = await compile(bytes, options);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

function addClickMachine(b, trackId, target, eventId, {
  type = 6, action = 168, ref = eventId, props = {}, input = false,
} = {}) {
  b.clip("Idle", 60, [[trackId, 18, [[0, 1]]]], 0);
  b.add(53, { 55: "Click" });
  if (input) b.add(59, { 138: "flag" });
  b.add(57);
  b.add(63);
  b.add(65, { 151: 1 });
  b.add(61, { 149: 0 });
  b.add(114, { 224: target, 225: type });
  if (action === 168) b.add(168, { 389: ref });
  else b.add(action, props);
  return b;
}

function singleShapeBoard(eventName) {
  const b = new Board("Single", 180, 120);
  const event = b.add(128, { 4: eventName, 5: 0 });
  const box = b.rect(0, 40, 30, 80, 50, 8, "3366CC");
  b.paint(box.id, "FFFFFF", 2);
  addClickMachine(b, box.id, box.id, event);
  return b.bytes();
}

function transformedGroupBoard(eventName) {
  const b = new Board("Transformed group", 300, 240);
  const event = b.add(128, { 4: eventName, 5: 0 });
  // Why: local (x, y) maps to (260 - 0.75y, 50 + 1.5x) below.
  const group = b.group("Moved", 260, 50, 0, { 15: Math.PI / 2, 16: 1.5, 17: 0.75 });
  // Why: Board.group returns the object id, not a component record.
  assert.ok(Number.isInteger(group));
  const first = b.rect(group, 10, 20, 30, 30, 0, "E76F51");
  const second = b.rect(group, 30, 40, 30, 30, 0, "2A9D8F");
  const third = b.rect(group, 80, 20, 20, 20, 0, "E9C46A");
  for (const box of [first, second, third]) b.paint(box.id, "FFFFFF", 2);
  addClickMachine(b, first.id, group, event);
  return b.bytes();
}

const press = (x, y, button = 0) => ({ op: "down", x, y, button });
const release = (x, y, button = 0) => ({ op: "up", x, y, button });
const exit = (x, y) => ({ op: "exit", x, y });

test("AOT click_event matches official outcomes across the group", async () => {
  const bytes = load("click_event.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  assert.equal(info.board, 0);
  assert.equal(info.machine, 0);
  assert.equal(info.pointer, true);
  assert.deepEqual(info.inputs, []);
  const R = await official();
  const config = { board: 0, machine: 0, clip: -1, watch: [] };
  const zero = { op: "advance", seconds: 0 };
  const gestures = [
    ["first child", [press(75, 75), release(75, 75)], ["ev"]],
    ["overlap", [press(150, 150), release(150, 150)], ["ev"]],
    ["second child", [press(275, 275), release(275, 275)], ["ev"]],
    ["cross child release", [press(75, 75), release(275, 275)], ["ev"]],
    ["reverse cross child release", [press(275, 275), release(75, 75)], ["ev"]],
    ["release outside", [press(75, 75), release(400, 400)], []],
    ["press outside", [press(400, 400), release(75, 75)], []],
    ["gap between children", [press(250, 35), release(250, 35)], []],
    ["outside corner", [press(40, 240), release(40, 240)], []],
    ["offscreen", [press(-2, 50), release(-2, 50)], []],
    ["far offscreen", [press(510, 510), release(510, 510)], []],
    ["secondary button one", [press(75, 75, 1), release(75, 75, 1)], []],
    ["secondary button two", [press(75, 75, 2), release(75, 75, 2)], []],
    ["mismatched release", [press(75, 75, 0), release(75, 75, 1)], []],
    ["mismatched press", [press(75, 75, 1), release(75, 75, 0)], []],
    ["pointer exit cancels", [press(75, 75), exit(75, 75), release(75, 75)], []],
  ];
  for (const [label, steps, expected] of gestures) {
    const driver = await openOfficial(R, bytes, config);
    const p = createPlayer();
    const movie = new Movie(bytes);
    movie.select(0, -1, 0);
    try {
      for (const step of steps) {
        if (step.op === "exit") {
          assert.equal(p.pointerExit(step.x, step.y), false, label);
          assert.equal(movie.pointerExit(step.x, step.y), false, label);
          driver.do({ op: "pointerExit", x: step.x, y: step.y });
          continue;
        }
        const method = step.op === "down" ? "pointerDown" : "pointerUp";
        const fired = step.op === "up" && expected.length > 0;
        assert.equal(p[method](step.x, step.y, step.button), fired, `${label} ${method}`);
        assert.equal(movie[method](step.x, step.y, step.button), fired, `${label} ${method}`);
        driver.do({ op: method, x: step.x, y: step.y, button: step.button });
      }
      assert.deepEqual(p.current().events, expected, label);
      assert.deepEqual(movie.events().map(event => event.name), expected, label);
      assert.deepEqual(driver.read().events, expected, label);
    } finally {
      driver.dispose();
      p.dispose();
      movie.dispose();
    }
  }
  {
    const driver = await openOfficial(R, bytes, config);
    const p = createPlayer();
    const movie = new Movie(bytes);
    movie.select(0, -1, 0);
    try {
      for (const [button, expected] of [[0, ["ev"]], [1, []], [0, ["ev"]]]) {
        driver.do(zero);
        p.advance(0);
        movie.picture(0);
        const x = 75, y = 75;
        assert.equal(p.pointerDown(x, y, button), false);
        assert.equal(p.pointerUp(x, y, button), expected.length > 0);
        assert.deepEqual(p.current().events, expected);
        assert.equal(movie.pointerDown(x, y, button), false);
        assert.equal(movie.pointerUp(x, y, button), expected.length > 0);
        assert.deepEqual(movie.events().map(event => event.name), expected);
        driver.do({ op: "pointerDown", x, y, button });
        driver.do({ op: "pointerUp", x, y, button });
        assert.deepEqual(driver.read().events, expected);
      }
    } finally {
      driver.dispose();
      p.dispose();
      movie.dispose();
    }
  }
});

test("AOT click_event matches official geometry and preserves the MoonBit stroke distinction", async () => {
  const bytes = load("click_event.riv");
  const { createPlayer } = await moduleFor(bytes, { machine: 0 });
  const driver = await openOfficial(await official(), bytes, {
    board: 0, machine: 0, clip: -1, watch: [],
  });
  const movie = new Movie(bytes);
  movie.select(0, -1, 0);
  const p = createPlayer();
  const zero = { op: "advance", seconds: 0 };
  try {
    for (const [x, y, aotAndOfficial, moonBit] of [
      [200, 50, true, true],
      [200.5, 50, false, true],
      [201.25, 50, false, false],
    ]) {
      driver.do(zero);
      p.advance(0);
      movie.picture(0);
      assert.equal(p.pointerDown(x, y), false);
      assert.equal(p.pointerUp(x, y), aotAndOfficial, `AOT (${x},${y})`);
      assert.deepEqual(p.current().events, aotAndOfficial ? ["ev"] : [], `AOT (${x},${y})`);
      driver.do({ op: "pointerDown", x, y, button: 0 });
      driver.do({ op: "pointerUp", x, y, button: 0 });
      assert.deepEqual(driver.read().events, aotAndOfficial ? ["ev"] : [], `official (${x},${y})`);
      movie.pointerDown(x, y);
      movie.pointerUp(x, y);
      assert.deepEqual(
        movie.events().map(event => event.name),
        moonBit ? ["ev"] : [],
        `MoonBit (${x},${y})`,
      );
    }
  } finally {
    p.dispose();
    movie.dispose();
    driver.dispose();
  }
});

test("AOT click_event keeps events across reads and draws and isolates instances", async () => {
  const bytes = load("click_event.riv");
  const { createPlayer, info } = await moduleFor(bytes, { machine: 0 });
  const a = createPlayer(), b = createPlayer();
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  assert.deepEqual(a.current().events, []);
  assert.deepEqual(b.current().events, []);
  assert.equal(a.pointerDown(NaN, 50), false);
  assert.equal(a.pointerDown(50, 50, 3), false);
  assert.equal(a.pointerMove(150, 150), false);
  assert.deepEqual(a.current().events, []);
  assert.equal(a.pointerDown(75, 75), false);
  assert.equal(a.pointerUp(75, 75), true);
  assert.deepEqual(a.current().events, ["ev"]);
  assert.deepEqual(b.current().events, []);
  assert.throws(() => a.input(0, 1), /unknown input/);
  assert.deepEqual(a.current().events, ["ev"]);
  const copied = a.current().events;
  copied.push("changed");
  assert.deepEqual(a.current().events, ["ev"]);
  a.draw(ctx);
  const first = Buffer.from(ctx.getImageData(0, 0, info.width, info.height).data);
  assert.ok(first.some(byte => byte !== 0));
  assert.deepEqual(a.current().events, ["ev"]);
  a.draw(ctx);
  const second = Buffer.from(ctx.getImageData(0, 0, info.width, info.height).data);
  assert.ok(first.equals(second));
  assert.deepEqual(a.current().events, ["ev"]);
  assert.equal(b.pointerDown(150, 150), false);
  assert.equal(a.pointerUp(150, 150), false);
  assert.equal(b.pointerUp(150, 150), true);
  assert.deepEqual(b.current().events, ["ev"]);
  assert.deepEqual(a.current().events, ["ev"]);
  a.advance(0);
  assert.deepEqual(a.current().events, []);
  assert.deepEqual(b.current().events, ["ev"]);
  b.advance(0);
  b.advance(0);
  assert.deepEqual(b.current().events, []);
  a.dispose();
  a.dispose();
  for (const call of [
    () => a.advance(0),
    () => a.current(),
    () => a.pointerDown(75, 75),
    () => a.pointerUp(75, 75),
    () => a.pointerMove(75, 75),
    () => a.pointerExit(75, 75),
    () => a.draw(ctx),
  ]) {
    assert.throws(call, /disposed/);
  }
  assert.equal(b.pointerDown(75, 75), false);
  assert.equal(b.pointerUp(75, 75), true);
  assert.deepEqual(b.current().events, ["ev"]);
  b.dispose();
});

test("AOT click compiles an independent name and a translated scaled group", async () => {
  globalThis.riveAotClickRan = undefined;
  const name = '";globalThis.riveAotClickRan=true;//</script> 点击';
  const single = await moduleFor(singleShapeBoard(name), { machine: 0 });
  assert.equal(single.info.pointer, true);
  const one = single.createPlayer();
  assert.equal(one.pointerDown(110, 30), false);
  assert.equal(one.pointerUp(110, 30), false);
  assert.equal(one.pointerDown(40, 30), false);
  assert.equal(one.pointerUp(40, 30), true);
  assert.deepEqual(one.current().events, [name]);
  one.advance(0);
  assert.equal(one.pointerDown(130, 90), false);
  assert.equal(one.pointerUp(130, 90), false);
  assert.deepEqual(one.current().events, []);
  one.dispose();
  assert.equal(globalThis.riveAotClickRan, undefined);

  const group = await moduleFor(transformedGroupBoard("Second"), { machine: 0 });
  assert.equal(group.info.pointer, true);
  const p = group.createPlayer();
  for (const [x, y] of [
    [245, 65],
    [237.5, 80],
    [226.25, 102.5],
    [245, 170],
  ]) {
    assert.equal(p.pointerDown(x, y), false, `down ${x},${y}`);
    assert.equal(p.pointerUp(x, y), true, `up ${x},${y}`);
    assert.deepEqual(p.current().events, ["Second"], `events ${x},${y}`);
    p.advance(0);
  }
  for (const [x, y] of [[245, 132.5], [260, 20]]) {
    assert.equal(p.pointerDown(x, y), false, `down ${x},${y}`);
    assert.equal(p.pointerUp(x, y), false, `up ${x},${y}`);
    assert.deepEqual(p.current().events, [], `events ${x},${y}`);
  }
  p.dispose();
});

test("AOT click rejects invalid references, unsupported actions and targets", async () => {
  const targetPattern = /listener.*(?:target|shape|fill)|single filled shape/i;
  for (const ref of [0, 999, "shape"]) {
    const b = new Board("Bad reference", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const box = b.rect(0, 20, 20, 60, 40, 4, "3366CC");
    addClickMachine(b, box.id, box.id, event, { ref: ref === "shape" ? box.id : ref });
    await assert.rejects(compile(b.bytes(), { machine: 0 }), /invalid event reference/);
  }
  {
    const b = new Board("Bad action", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const box = b.rect(0, 20, 20, 60, 40, 4, "3366CC");
    addClickMachine(b, box.id, box.id, event, {
      action: 117, props: { 227: 0, 228: 3 }, input: true,
    });
    await assert.rejects(compile(b.bytes(), { machine: 0 }), /unsupported listener action/);
  }
  {
    const b = new Board("Down event", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const box = b.rect(0, 20, 20, 60, 40, 4, "3366CC");
    addClickMachine(b, box.id, box.id, event, { type: 2 });
    await assert.rejects(compile(b.bytes(), { machine: 0 }),
      /unsupported (?:listener|pointer|event)|(?:primary|click).*(?:only|requires?)/i);
  }
  {
    const b = new Board("Stroke only", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const shape = b.add(3, { 5: 0, 13: 80, 14: 50 });
    b.add(7, { 5: shape, 20: 60, 21: 40 });
    b.paint(shape, "FFFFFF", 2);
    addClickMachine(b, shape, shape, event);
    await assert.rejects(compile(b.bytes(), { machine: 0 }), targetPattern);
  }
  {
    const b = new Board("Two fills", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const box = b.rect(0, 20, 20, 60, 40, 4, "3366CC");
    b.paint(box.id, "FF0000");
    addClickMachine(b, box.id, box.id, event);
    await assert.rejects(compile(b.bytes(), { machine: 0 }), targetPattern);
  }
  {
    const b = new Board("Missing target", 160, 100);
    const event = b.add(128, { 4: "Hit", 5: 0 });
    const box = b.rect(0, 20, 20, 60, 40, 4, "3366CC");
    addClickMachine(b, box.id, 999, event);
    await assert.rejects(compile(b.bytes(), { machine: 0 }), targetPattern);
  }
  {
    const b = new Board("Hit limit", 200, 200);
    const event = b.add(128, { 4: "Huge", 5: 0 });
    const segments = Array.from({ length: 1100 }, (_, i) => [(i % 40) * 4, Math.floor(i / 40) * 4]);
    const shape = b.path(0, "FF0000", segments);
    addClickMachine(b, shape.id, shape.id, event);
    await assert.rejects(compile(b.bytes(), { machine: 0 }), /hit geometry limit/);
  }
});
