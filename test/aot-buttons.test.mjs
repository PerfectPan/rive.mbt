import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { openCompiled } from "../packages/lab/runtime/compiled.mjs";
import { createPointerBridge } from "../packages/host/preview-logic.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards, stored, write } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

const inputString = player => player.current().inputs.join("");

async function compareGestures(bytes, board, machine, gestures) {
  const { createPlayer } = await moduleFor(bytes, { board, machine });
  for (const { label, steps } of gestures) {
    const player = createPlayer(), movie = new Movie(bytes);
    movie.select(board, -1, machine);
    try {
      for (const [op, x, y, button = 0] of steps) {
        if (op === "exit") {
          assert.equal(player.pointerExit(x, y), movie.pointerExit(x, y), `${label} exit`);
        } else if (op === "down") {
          player.pointerDown(x, y, button);
          movie.pointerDown(x, y, button);
        } else {
          player.pointerUp(x, y, button);
          movie.pointerUp(x, y, button);
        }
        assert.deepEqual(player.current().inputs, movie.inputs(),
          `${label} after ${op} ${button}`);
      }
    } finally {
      player.dispose();
      movie.dispose();
    }
  }
}

function buttonBoard(name, build, {
  inputs = [{ kind: 59, name: "flag" }], eventName = "Boom",
} = {}) {
  const b = new Board(name, 100, 100);
  const shape = b.rect(0, 50, 50, 80, 80, 0, "3366CC");
  const event = b.add(128, { 4: eventName, 5: 0 });
  b.clip("Idle", 60, [[shape.id, 13, [[0, 50], [60, 50]]]], 0);
  b.add(53, { 55: "SM" });
  for (const input of inputs) b.add(input.kind, { 138: input.name });
  b.add(57, { 138: "Layer" });
  b.add(62);
  b.add(64);
  b.add(63);
  b.add(65, { 151: 3 });
  b.add(61, { 149: 0 });
  build(b, { shape, event });
  return b;
}

function cleanBoard(name = "Clean") {
  const b = new Board(name, 100, 100);
  const shape = b.rect(0, 50, 50, 80, 80, 0, "3366CC");
  b.clip("Idle", 60, [[shape.id, 13, [[0, 50], [60, 50]]]], 0);
  b.add(53, { 55: "SM" });
  b.add(57, { 138: "Layer" });
  b.add(62);
  b.add(64);
  b.add(63);
  b.add(65, { 151: 3 });
  b.add(61, { 149: 0 });
  return b;
}

function validButtonBoard(name = "Valid sibling") {
  return buttonBoard(name, (b, { shape, event }) => {
    b.add(654, { 138: "Secondary", 224: shape.id });
    b.add(155, { 468: 1, 965: 6 });
    b.add(168, { 389: event });
    b.add(117, { 227: 0 });
  });
}

function backboardBytes(board, props) {
  const records = [[23, props], ...board.records.slice(1)];
  return write(records, id => id === 1148 ? "uint" : stored(id));
}

function combinedTimelineBoard(style) {
  const b = new Board("Combined", 100, 100);
  const pad = b.rect(0, 50, 50, 80, 80, 0, "3366CC");
  const timeEvent = b.add(128, { 4: "West", 5: 0 });
  const clickEvent = b.add(128, { 4: "Tap", 5: 0 });
  b.clip("Idle", 60, [[pad.id, 13, [[0, 50], [60, 50]]]], 0);
  b.add(25, { 51: timeEvent });
  b.add(26, { 53: 395 });
  b.add(171, { 67: 10 });
  b.add(53, { 55: "SM" });
  if (style !== "legacy-click") b.add(59, { 138: "on" });
  b.add(57, { 138: "Layer" });
  b.add(62);
  b.add(64);
  b.add(63);
  b.add(65, { 151: 3 });
  b.add(61, { 149: 0 });
  if (style.startsWith("modern")) {
    b.add(654, { 138: "Click", 224: pad.id });
    b.add(155, { 468: 1, 965: 6 });
  } else b.add(114, { 138: "Click", 224: pad.id, 225: 6 });
  if (style.endsWith("click")) b.add(168, { 389: clickEvent });
  if (style !== "legacy-click") b.add(117, { 227: 0 });
  return b;
}

test("AOT pointer_buttons board 0 handles primary, secondary, middle and plain clicks", async () => {
  const bytes = load("pointer_buttons.riv");
  const { createPlayer, info } = await moduleFor(bytes, { board: 0, machine: 0 });
  assert.equal(info.board, 0);
  assert.equal(info.machine, 0);
  assert.equal(info.pointer, true);
  assert.equal(info.buttonMask, 7);
  assert.deepEqual(info.inputs.map(input => input.name), [
    "primaryDown", "secondaryDown", "middleDown", "primaryUp",
    "secondaryUp", "primaryClick", "plainClick",
  ]);

  for (const [label, x, y, button, down, up] of [
    ["primary pad", 75, 75, 0, "1000000", "1001010"],
    ["secondary pad", 75, 75, 1, "0100000", "0100100"],
    ["middle pad", 75, 75, 2, "0010000", "0010000"],
    ["plain primary", 249, 75, 0, "0000000", "0000001"],
    ["plain secondary", 249, 75, 1, "0000000", "0000000"],
    ["plain middle", 249, 75, 2, "0000000", "0000000"],
  ]) {
    const player = createPlayer();
    player.pointerDown(x, y, button);
    assert.equal(inputString(player), down, `${label} down`);
    player.pointerUp(x, y, button);
    assert.equal(inputString(player), up, `${label} up`);
    player.dispose();
  }

  await compareGestures(bytes, 0, 0, [
    { label: "primary pad", steps: [["down", 75, 75, 0], ["up", 75, 75, 0]] },
    { label: "secondary pad", steps: [["down", 75, 75, 1], ["up", 75, 75, 1]] },
    { label: "middle pad", steps: [["down", 75, 75, 2], ["up", 75, 75, 2]] },
    { label: "plain primary", steps: [["down", 249, 75, 0], ["up", 249, 75, 0]] },
    { label: "plain secondary", steps: [["down", 249, 75, 1], ["up", 249, 75, 1]] },
    { label: "outside", steps: [["down", 250, 250, 0], ["up", 250, 250, 0]] },
    {
      label: "release outside",
      steps: [["down", 75, 75, 0], ["up", 260, 260, 0]],
    },
    {
      label: "pointer exit cancels click",
      steps: [["down", 75, 75, 0], ["exit", 75, 75], ["up", 75, 75, 0]],
    },
    {
      label: "mismatched release",
      steps: [["down", 75, 75, 0], ["up", 75, 75, 1], ["up", 75, 75, 0]],
    },
    {
      label: "interleaved buttons",
      steps: [
        ["down", 75, 75, 0], ["down", 75, 75, 1], ["up", 75, 75, 1],
        ["up", 75, 75, 0], ["down", 75, 75, 2], ["up", 75, 75, 2],
      ],
    },
    {
      label: "mixed pad clicks",
      steps: [
        ["down", 75, 75, 1], ["up", 75, 75, 1],
        ["down", 75, 75, 0], ["up", 75, 75, 0],
        ["down", 249, 75, 0], ["up", 249, 75, 0],
      ],
    },
  ]);
});

test("AOT pointer_buttons Hop selection keeps secondary input and board isolation", async () => {
  const bytes = load("pointer_buttons.riv");
  const hop = await moduleFor(bytes, { board: 1, machine: 0 });
  assert.equal(hop.info.board, 1);
  assert.equal(hop.info.machine, 0);
  assert.equal(hop.info.pointer, true);
  assert.equal(hop.info.buttonMask, 2);
  assert.deepEqual(hop.info.inputs.map(input => input.name), ["hopped"]);
  const main = await moduleFor(bytes, { board: 0, machine: 0 });
  assert.equal(main.info.buttonMask, 7);

  const idle = hop.createPlayer();
  idle.pointerDown(75, 75, 0);
  idle.pointerUp(75, 75, 0);
  assert.deepEqual(idle.current().inputs, [0], "primary must not trigger Hop");
  idle.dispose();

  const player = hop.createPlayer(), movie = new Movie(bytes);
  movie.select(1, -1, 0);
  const width = Math.round(hop.info.width), height = Math.round(hop.info.height);
  const context = createCanvas(width, height).getContext("2d");
  const reference = createCanvas(width, height).getContext("2d");
  const snapshot = (ctx, paint) => {
    paint();
    return Buffer.from(ctx.getImageData(0, 0, width, height).data);
  };
  try {
    const start = snapshot(context, () => player.draw(context));
    const startReference = snapshot(reference, () => drawFrame(reference, movie.board, movie.picture(0)));
    assert.ok(start.equals(startReference), "initial Hop frame");

    player.pointerDown(75, 75, 1);
    movie.pointerDown(75, 75, 1);
    assert.deepEqual(player.current().inputs, [1]);
    assert.deepEqual(movie.inputs(), [1]);

    player.advance(.1);
    const picture = movie.picture(.1);
    assert.deepEqual(player.current().clips, picture.clips);
    assert.deepEqual(player.current().frames, picture.frames);
    const moved = snapshot(context, () => player.draw(context));
    const movedReference = snapshot(reference, () => drawFrame(reference, movie.board, picture));
    assert.ok(moved.equals(movedReference), "Hop frame matches the pinned runtime");
    assert.ok(!moved.equals(start), "secondary press moves the Hop target");
  } finally {
    player.dispose();
    movie.dispose();
  }
});

test("AOT pointer_button_secondary appends Boom per click until advance clears it", async () => {
  const bytes = load("pointer_button_secondary.riv");
  const { createPlayer, info } = await moduleFor(bytes, { board: 0, machine: 0 });
  assert.equal(info.pointer, true);
  assert.equal(info.buttonMask, 2);
  assert.deepEqual(info.inputs.map(input => input.name), ["clicked"]);

  let player = createPlayer();
  assert.deepEqual(player.current().inputs, [0]);
  player.pointerDown(250, 250, 1);
  assert.deepEqual(player.current().inputs, [0]);
  assert.deepEqual(player.current().events, []);
  player.pointerUp(250, 250, 1);
  assert.deepEqual(player.current().inputs, [1]);
  assert.deepEqual(player.current().events, ["Boom"]);
  assert.deepEqual(player.current().events, ["Boom"], "reads keep the event batch");
  player.input(0, 0);
  assert.deepEqual(player.current().inputs, [0]);
  assert.deepEqual(player.current().events, ["Boom"], "input writes keep reports");
  player.advance(0);
  assert.deepEqual(player.current().events, []);
  assert.deepEqual(player.current().inputs, [0]);
  player.advance(0);
  assert.deepEqual(player.current().events, []);
  player.dispose();

  player = createPlayer();
  for (let i = 0; i < 3; i++) {
    player.pointerDown(250, 250, 1);
    player.pointerUp(250, 250, 1);
  }
  assert.deepEqual(player.current().events, ["Boom", "Boom", "Boom"]);
  assert.deepEqual(player.current().inputs, [1]);
  player.advance(0);
  assert.deepEqual(player.current().events, []);
  assert.deepEqual(player.current().inputs, [1]);
  player.dispose();

  for (const button of [0, 2]) {
    player = createPlayer();
    player.pointerDown(250, 250, button);
    player.pointerUp(250, 250, button);
    assert.deepEqual(player.current().inputs, [0], `button ${button} input`);
    assert.deepEqual(player.current().events, [], `button ${button} events`);
    player.dispose();
  }

  player = createPlayer();
  for (let i = 0; i < 260; i++) {
    player.pointerDown(250, 250, 1);
    player.pointerUp(250, 250, 1);
  }
  assert.equal(player.current().events.length, 256);
  assert.ok(player.current().events.every(name => name === "Boom"));
  player.advance(0);
  assert.deepEqual(player.current().events, []);
  player.dispose();

  const first = createPlayer(), second = createPlayer();
  first.pointerDown(250, 250, 1);
  first.pointerUp(250, 250, 1);
  assert.deepEqual(first.current().events, ["Boom"]);
  assert.deepEqual(second.current().events, []);
  first.dispose();
  assert.throws(() => first.input(0, 0), /disposed/);
  second.dispose();
});

test("malformed button listener groups on a sibling artboard reject while valid boards select", async () => {
  const clean = cleanBoard();
  const valid = validButtonBoard();
  const validBytes = packBoards([clean, valid]);
  await compile(validBytes, { board: 0, machine: 0 });
  await compile(validBytes, { board: 1, machine: 0 });

  const cases = [
    ["missing listener input", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
    }, /button listener requires one input/],
    ["missing action", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
    }, /button listener requires an action/],
    ["action before input", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(117, { 227: 0 });
      b.add(658, { 965: 6 });
    }, /button listener action before input/],
    ["duplicate trigger", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(155, { 468: 1, 965: 6 });
      b.add(117, { 227: 0 });
    }, /duplicate button listener input/],
    ["bad button value", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(155, { 468: 3, 965: 6 });
      b.add(117, { 227: 0 });
    }, /artboard 1: unsupported Listener/],
    ["unsupported listener input", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(155, { 468: 1, 965: 12 });
      b.add(117, { 227: 0 });
    }, /unsupported button listener input/],
    ["invalid target", (b, { event }) => {
      b.add(654, { 138: "Bad", 224: event });
      b.add(658, { 965: 6 });
      b.add(117, { 227: 0 });
    }, /invalid button listener target/],
    ["duplicate action input", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(117, { 227: 0 });
      b.add(117, { 227: 0 });
    }, /duplicate listener input/],
    ["unsupported action value", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(117, { 227: 0, 228: 3 });
    }, /unsupported listener action/],
    ["wrong input binding", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(117, { 227: 0 });
    }, /artboard 1: unsupported Listener/, [{ kind: 58, name: "go" }]],
    ["mixed trigger action", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(115, { 227: 0 });
    }, /unsupported button listener action/, [{ kind: 58, name: "go" }]],
    ["mixed number action", (b, { shape }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(658, { 965: 6 });
      b.add(118, { 227: 0, 229: 1 });
    }, /unsupported button listener action/, [{ kind: 56, name: "pct" }]],
    ["event on down input", (b, { shape, event }) => {
      b.add(654, { 138: "Bad", 224: shape.id });
      b.add(155, { 468: 1, 965: 2 });
      b.add(168, { 389: event });
    }, /unsupported button listener event/],
  ];
  for (const [label, build, pattern, inputs] of cases) {
    const bad = buttonBoard("Bad sibling", build, inputs ? { inputs } : {});
    await assert.rejects(
      compile(packBoards([cleanBoard(), bad]), { board: 0, machine: 0 }),
      error => error instanceof CompileError && pattern.test(error.message),
      label,
    );
  }
});

test("backboard 1148 is accepted only as explicit zero without nested hosts", async () => {
  const valid = validButtonBoard();
  await compile(backboardBytes(valid, { 1148: 0 }), { board: 0, machine: 0 });
  await assert.rejects(
    compile(backboardBytes(valid, { 1148: 1 }), { board: 0, machine: 0 }),
    error => error instanceof CompileError &&
      /unsupported property 1148 on Backboard/.test(error.message),
  );
  await assert.rejects(
    compile(load("pointer_button_nested.riv"), { board: 0, machine: 0 }),
    error => error instanceof CompileError &&
      /unsupported property 1148 on Backboard/.test(error.message),
  );
});

test("primary-only button controls omit buttonMask and keep the primary default", async () => {
  const board = buttonBoard("Primary only", (b, { shape }) => {
    b.add(654, { 138: "Primary", 224: shape.id });
    b.add(658, { 965: 6 });
    b.add(117, { 227: 0 });
  });
  const module = await moduleFor(board.bytes(), { board: 0, machine: 0 });
  assert.equal(module.info.pointer, true);
  assert.equal(Object.hasOwn(module.info, "buttonMask"), false);
  assert.equal(module.info.buttonMask, undefined);
  const player = module.createPlayer();
  player.pointerDown(50, 50, 0);
  player.pointerUp(50, 50, 0);
  assert.deepEqual(player.current().inputs, [1]);
  player.dispose();

  const driver = openCompiled(module, { board: 0, machine: 0, clip: -1, watch: [] });
  assert.equal(Object.hasOwn(driver, "buttonMask"), false);
  driver.do({ op: "pointerDown", x: 50, y: 50, button: 0 });
  driver.do({ op: "pointerUp", x: 50, y: 50, button: 0 });
  assert.deepEqual(driver.read().inputs, [1]);
  driver.dispose();
});

test("compiled adapter exposes optional buttonMask and repeated button events", async () => {
  const bytes = load("pointer_button_secondary.riv");
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  assert.equal(module.info.buttonMask, 2);
  const driver = openCompiled(module, { board: 0, machine: 0, clip: -1, watch: [] });
  assert.equal(driver.buttonMask, 2);
  for (let i = 0; i < 2; i++) {
    driver.do({ op: "pointerDown", x: 250, y: 250, button: 1 });
    driver.do({ op: "pointerUp", x: 250, y: 250, button: 1 });
  }
  assert.deepEqual(driver.read().events, ["Boom", "Boom"]);
  assert.deepEqual(driver.read().inputs, [1]);
  driver.do({ op: "advance", seconds: 0 });
  assert.deepEqual(driver.read().events, []);
  assert.deepEqual(driver.read().inputs, [1]);
  driver.dispose();
});

test("pointer bridge maps DOM buttons to Rive only for opted-in masks", () => {
  const calls = [];
  const movie = {
    pointerDown: (...args) => { calls.push(["down", ...args]); return true; },
    pointerUp: (...args) => { calls.push(["up", ...args]); return true; },
    pointerMove: () => { calls.push(["move"]); return false; },
    pointerExit: () => { calls.push(["exit"]); return false; },
  };
  const getMovie = () => movie, getBoard = () => ({ width: 100, height: 100 });
  const getRect = () => ({ left: 0, top: 0, width: 100, height: 100 });
  const make = buttonMask => createPointerBridge({
    getMovie, getBoard, getRect,
    ...(buttonMask === undefined ? {} : { buttonMask }),
  });
  const event = (button, pointerId = 1) => ({
    button, clientX: 20, clientY: 30, isPrimary: true, pointerId,
  });

  const primary = make(undefined);
  assert.equal(primary.down(event(2)), -1);
  assert.equal(primary.up(event(2)), -1);
  assert.equal(primary.down(event(1)), -1);
  assert.deepEqual(calls, []);
  assert.equal(primary.down(event(0)), 0);
  assert.equal(primary.up(event(0)), 0);
  assert.deepEqual(calls, [["down", 20, 30, 0], ["up", 20, 30, 0]]);

  calls.length = 0;
  const all = make(7);
  assert.equal(all.down(event(2)), 1);
  assert.deepEqual(calls.at(-1), ["down", 20, 30, 1]);
  assert.equal(all.up(event(2)), 1);
  assert.deepEqual(calls.at(-1), ["up", 20, 30, 1]);
  assert.equal(all.down(event(1)), 2);
  assert.deepEqual(calls.at(-1), ["down", 20, 30, 2]);
  assert.equal(all.up(event(1)), 2);
  assert.deepEqual(calls.at(-1), ["up", 20, 30, 2]);
  assert.equal(all.down(event(0)), 0);
  assert.deepEqual(calls.at(-1), ["down", 20, 30, 0]);
  assert.equal(all.up(event(0)), 0);
  assert.deepEqual(calls.at(-1), ["up", 20, 30, 0]);

  calls.length = 0;
  const secondaryOnly = make(2);
  assert.equal(secondaryOnly.down(event(0)), -1);
  assert.equal(secondaryOnly.up(event(0)), -1);
  assert.equal(secondaryOnly.down(event(1)), -1);
  assert.deepEqual(calls, []);
  assert.equal(secondaryOnly.down(event(2)), 1);
  assert.equal(secondaryOnly.up(event(2)), 1);
  assert.deepEqual(calls, [["down", 20, 30, 1], ["up", 20, 30, 1]]);
});

test("standalone page keeps DOM button mapping and context-menu suppression opt-in", async () => {
  const { code } = await compile(load("pointer_button_secondary.riv"), { board: 0, machine: 0 });
  const page = standalonePage(Buffer.from(code));
  assert.match(page, /info\.buttonMask\s*\?\?\s*1/);
  assert.match(page, /e\.button===0\?0:e\.button===2\?1:e\.button===1\?2:-1/);
  assert.match(page, /if\(mask&2\)canvas\.oncontextmenu/);
  assert.match(page, /p\.pointerDown\(\.\.\.point\(e\),button\)/);
});

test("new eventful modules preserve callback reports across clicks and input writes", async () => {
  for (const [style, button, actionEvent] of [
    ["modern", 1, null],
    ["modern-and-click", 1, "Tap"],
    ["legacy", 0, null],
    ["legacy-click", 0, "Tap"],
  ]) {
    const bytes = combinedTimelineBoard(style).bytes();
    const { createPlayer } = await moduleFor(bytes, { machine: 0 });
    const player = createPlayer(), movie = new Movie(bytes);
    movie.select(0, -1, 0);
    try {
      player.advance(.2);
      movie.picture(.2);
      assert.deepEqual(player.current().events, ["West"], `${style} time event`);
      assert.deepEqual(player.current().events, movie.events().map(event => event.name),
        `${style} time event matches runtime`);

      player.pointerDown(95, 95, button);
      movie.pointerDown(95, 95, button);
      player.pointerUp(95, 95, button);
      movie.pointerUp(95, 95, button);
      assert.deepEqual(player.current().events, ["West"], `${style} missed click keeps report`);

      player.pointerDown(50, 50, button);
      movie.pointerDown(50, 50, button);
      player.pointerUp(50, 50, button);
      movie.pointerUp(50, 50, button);
      const expected = actionEvent ? ["West", actionEvent] : ["West"];
      assert.deepEqual(player.current().events, expected, `${style} pointer keeps time event`);
      assert.deepEqual(player.current().events, movie.events().map(event => event.name),
        `${style} pointer report matches runtime`);
      if (style !== "legacy-click") {
        assert.deepEqual(player.current().inputs, [1]);
        assert.deepEqual(movie.inputs(), [1]);
        player.input(0, 0);
        movie.input(0, 0);
        assert.deepEqual(player.current().inputs, [0]);
        assert.deepEqual(player.current().events, expected, `${style} input keeps reports`);
        assert.deepEqual(player.current().events, movie.events().map(event => event.name),
          `${style} input report matches runtime`);
      }
      player.advance(0);
      movie.advance(0);
      assert.deepEqual(player.current().events, [], `${style} explicit advance clears`);
      assert.deepEqual(movie.events().map(event => event.name), [], `${style} runtime clears`);
    } finally {
      player.dispose();
      movie.dispose();
    }
  }
});
