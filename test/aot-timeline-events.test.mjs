import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile } from "../packages/aot/compile.mjs";
import { generate } from "../packages/aot/source.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards, stored, varuints, write } from "../tools/artboards/format.mjs";
import { moduleFor, rejectsBoard } from "./aot-fixtures.mjs";
import { load } from "./upstream/snapshot.mjs";

function callbackBoard({
  name = "Cue", frames = [30], property = 395, target, loop = 0,
  clipOptions = {}, eventProps, after,
} = {}) {
  const b = new Board("Callback", 120, 60);
  const box = b.rect(0, 10, 10, 40, 40, 0, "3366CC");
  const event = b.add(128, eventProps ?? { 4: name, 5: 0 });
  b.clip("Timeline", 60, [[box.id, 13, [[0, 10], [60, 30]]]], loop, clipOptions);
  b.add(25, { 51: target ?? event });
  b.add(26, { 53: property });
  for (const frame of frames) b.add(171, frame === 0 ? {} : { 67: frame });
  after?.(b, event, box);
  return b;
}

function sameFrame(p, ctx, movie, picture, width, height, label = "pixel mismatch") {
  p.draw(ctx);
  const reference = createCanvas(width, height).getContext("2d");
  drawFrame(reference, movie.board, picture);
  const actual = Buffer.from(ctx.getImageData(0, 0, width, height).data);
  const expected = Buffer.from(reference.getImageData(0, 0, width, height).data);
  assert.ok(actual.equals(expected), label);
  return actual;
}

function selectMode(movie, options) {
  movie.select(0, options.clip ?? -1, options.machine ?? -1);
}

test("AOT timeline_event_test reports Half while moving the rectangle", async () => {
  const bytes = load("timeline_event_test.riv");
  for (const options of [{ machine: 0 }, { clip: 0 }]) {
    const label = options.machine !== undefined ? "machine" : "clip";
    const { createPlayer, info } = await moduleFor(bytes, options);
    const p = createPlayer(), movie = new Movie(bytes);
    selectMode(movie, options);
    const width = Math.round(info.width), height = Math.round(info.height);
    const actx = createCanvas(width, height).getContext("2d");
    try {
      let initial, moved;
      for (const [dt, expected] of [[0, []], [.4, []], [.2, ["Half"]], [0, []]]) {
        p.advance(dt);
        const picture = movie.picture(dt);
        const names = movie.events().map(event => event.name);
        assert.deepEqual(p.current().events, expected, `${label} ${dt} events`);
        assert.deepEqual(names, expected, `${label} ${dt} host events`);
        assert.deepEqual(p.current().frames, picture.frames, `${label} ${dt} frames`);
        assert.deepEqual(p.current().clips, picture.clips, `${label} ${dt} clips`);
        const actual = sameFrame(p, actx, movie, picture, width, height, `${label} ${dt} pixels`);
        assert.deepEqual(p.current().events, expected, `${label} repeated reads`);
        if (dt === 0 && initial === undefined) initial = actual;
        if (dt === .4) moved = actual;
      }
      assert.ok(initial && moved && !initial.equals(moved), "the rectangle should move");
      p.draw(actx);
      assert.deepEqual(p.current().events, [], "zero advance clears the batch");

      const a = createPlayer(), b = createPlayer();
      try {
        a.advance(.5);
        assert.deepEqual(a.current().events, ["Half"], "exact callback frame");
        assert.deepEqual(b.current().events, [], "players keep separate event queues");
        a.draw(actx);
        assert.deepEqual(a.current().events, ["Half"], "draw keeps the batch");
        a.advance(0);
        assert.deepEqual(a.current().events, [], "zero advance clears without refiring");
        a.advance(0);
        assert.deepEqual(a.current().events, [], "repeated zero advances stay empty");
      } finally {
        a.dispose();
        b.dispose();
      }
    } finally {
      p.dispose();
      movie.dispose();
    }
  }
});

test("AOT looping_timeline_events matches the portable wrapping counts", async () => {
  const bytes = load("looping_timeline_events.riv");
  const expected = [[.1, 1], [.32, 2], [.3, 2], [.28, 3], [1.01, 7]];
  for (const options of [{ machine: 0 }, { clip: 0 }]) {
    const label = options.machine !== undefined ? "machine" : "clip";
    const { createPlayer, info } = await moduleFor(bytes, options);
    const p = createPlayer(), movie = new Movie(bytes);
    selectMode(movie, options);
    const width = Math.round(info.width), height = Math.round(info.height);
    const actx = createCanvas(width, height).getContext("2d");
    let total = 0;
    try {
      for (const [dt, wanted] of expected) {
        p.advance(dt);
        const picture = movie.picture(dt);
        const events = movie.events().map(event => event.name);
        assert.deepEqual(p.current().events, events, `${label} ${dt} events`);
        assert.ok(events.every(name => name === ""), "callback keeps the empty name");
        total += events.length;
        assert.equal(total, wanted, `${label} ${dt} cumulative events`);
        assert.deepEqual(p.current().frames, picture.frames, `${label} ${dt} frames`);
        assert.deepEqual(p.current().clips, picture.clips, `${label} ${dt} clips`);
        sameFrame(p, actx, movie, picture, width, height, `${label} ${dt} pixels`);
        assert.deepEqual(p.current().events, events, `${label} draws keep the batch`);
      }
      p.advance(0);
      assert.deepEqual(p.current().events, [], "zero advance clears loop events");
    } finally {
      p.dispose();
      movie.dispose();
    }
  }

  const { createPlayer } = await moduleFor(bytes, { clip: 0 });
  const p = createPlayer();
  try {
    p.advance(86400);
    assert.ok(p.current().events.length <= 256, "a large step stays bounded");
    p.advance(0);
    assert.deepEqual(p.current().events, [], "large step does not leave stale events");
  } finally {
    p.dispose();
  }
});

test("AOT callback batches are capped at 256 and are emitted only on demand", async () => {
  const b = new Board("Cue queue", 120, 60);
  const box = b.rect(0, 10, 10, 40, 40, 0, "3366CC");
  const event = b.add(128, { 4: "Cue", 5: 0 });
  b.clip("Timeline", 600, [[box.id, 13, [[0, 10], [600, 30]]]], 0);
  b.add(25, { 51: event });
  b.add(26, { 53: 395 });
  for (let i = 0; i < 300; i++) b.add(171, { 67: i });
  const { createPlayer } = await moduleFor(b.bytes(), { clip: 0 });
  const p = createPlayer();
  try {
    p.advance(10);
    assert.equal(p.current().events.length, 256);
    assert.ok(p.current().events.every(name => name === "Cue"));
  } finally {
    p.dispose();
  }

  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const prelude = { core: "/*core*/", callbacks: "/*events*/" };
  const plainCode = generate(plain.bytes(), { static: true }, prelude).contents;
  assert.ok(plainCode.includes("/*core*/"));
  assert.ok(!plainCode.includes("/*events*/"), "plain modules omit callback support");
  assert.ok(!plainCode.includes("advanceTimeline"), "plain modules keep the old prelude");
  const callbackCode = generate(load("timeline_event_test.riv"), { machine: 0 }, prelude).contents;
  assert.ok(callbackCode.includes("/*core*/"));
  assert.ok(callbackCode.includes("/*events*/"));
  assert.ok(callbackCode.includes("advanceTimeline"));
  assert.ok(/const k\d+=\[\{"name":"Half","frames":\[30\]\}\];/.test(callbackCode),
    "callback data is hoisted to a module constant");
  assert.ok(/advanceTimeline\(advance,time0,dt,c0,1,k\d+,events\)/.test(callbackCode),
    "the callback track is sampled from the shared constant");
});

test("AOT rejects malformed callback records and unsupported callback playback", async () => {
  await rejectsBoard(callbackBoard({ property: 401 }), /unsupported animated property 401/);
  await rejectsBoard(callbackBoard({ target: 1 }), /invalid callback event reference/);
  await rejectsBoard(callbackBoard({ target: 999 }), /invalid animation target/);
  await rejectsBoard(callbackBoard({ frames: [40, 20] }), /unordered callback keyframes/);
  await rejectsBoard(callbackBoard({ frames: [20, 20] }), /unordered callback keyframes/);
  await rejectsBoard(callbackBoard({ frames: [61] }), /invalid callback frame/);
  await rejectsBoard(callbackBoard({ frames: [] }), /empty callback track/);
  await rejectsBoard(callbackBoard({ loop: 2 }), /unsupported callback loop mode/);
  await rejectsBoard(callbackBoard({ clipOptions: { 58: -1 } }), /invalid callback clip speed/);
  await rejectsBoard(callbackBoard({
    after: b => {
      b.add(53, { 55: "SM" });
      b.add(57);
      b.add(63);
      b.add(65, { 151: 1, 158: 100 });
      b.add(61, { 149: 0 });
      b.add(64);
      b.add(62);
    },
  }), /unsupported timeline callback transitions/, { machine: 0 });

  const noName = new Board("No name", 120, 60);
  const rect = noName.rect(0, 10, 10, 40, 40, 0, "3366CC");
  noName.add(128, { 5: 0 });
  noName.clip("Timeline", 60, [[rect.id, 13, [[0, 10]]]], 0);
  await rejectsBoard(noName, /invalid event name/);

  const coords = new Board("Coordinates", 120, 60);
  const shape = coords.rect(0, 10, 10, 40, 40, 0, "3366CC");
  coords.add(128, { 4: "Hit", 5: 0, 396: 10, 397: 20 });
  coords.clip("Timeline", 60, [[shape.id, 13, [[0, 10]]]], 0);
  const raw = coords.bytes();
  const data = Uint8Array.from([
    ...raw.slice(0, 7), ...varuints([396, 397, 0]), 10, 0, 0, 0, ...raw.slice(8),
  ]);
  await assert.rejects(compile(data), /unsupported property 396 on Event/);

  const typed = callbackBoard({ eventProps: { 4: "Cue", 5: 0, 396: 10, 397: 20 } });
  const typedRaw = write(typed.records,
    id => id === 396 || id === 397 ? "uint" : stored(id));
  const typedData = Uint8Array.from([
    ...typedRaw.slice(0, 7), ...varuints([396, 397, 0]), 0, 0, 0, 0, ...typedRaw.slice(8),
  ]);
  await assert.rejects(compile(typedData), /unsupported property 396 on Event/);

  const keyed = callbackBoard({ frames: [] });
  keyed.records.splice(keyed.records.length - 2, 2);
  keyed.add(26, { 53: 395 });
  keyed.add(30, { 67: 10, 68: 1, 70: 20 });
  await rejectsBoard(keyed, /unsupported callback keyframe 30/);

  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const callback = new Board("Second callback", 120, 60);
  const box = callback.rect(0, 10, 10, 40, 40, 0, "3366CC");
  const event = callback.add(128, { 4: "Cue", 5: 0 });
  callback.clip("Timeline", 60, [[box.id, 13, [[0, 10]]]], 0);
  callback.add(25, { 51: event });
  callback.add(26, { 53: 395 });
  callback.add(171, { 67: 30 });
  await assert.rejects(compile(packBoards([plain, callback]), { board: 0 }),
    /timeline callbacks require a single artboard/);
});
