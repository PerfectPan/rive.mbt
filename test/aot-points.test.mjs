import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile } from "../packages/aot/compile.mjs";
import { Board, packBoards, rgb } from "../tools/artboards/format.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { load } from "./upstream/snapshot.mjs";

async function referenceFrames(label, bytes, options, steps) {
  const { createPlayer, info } = await moduleFor(bytes, options);
  const p = createPlayer();
  const width = Math.round(info.width), height = Math.round(info.height);
  const ctx = createCanvas(width, height).getContext("2d");
  const frames = [], states = [];
  let index = 0;
  const samples = await compare(bytes, {
    board: info.board, machine: info.machine, clip: info.clip,
    steps: steps.map(({ dt = 0 } = {}) => ({
      dt,
      update(_, movie) {
        if (options.static && index === 0) movie.selectStatic(info.board);
      },
      inspect({ pixels: expected }) {
        p.advance(dt);
        states.push(p.current());
        p.draw(ctx);
        const actual = ctx.getImageData(0, 0, width, height).data;
        assert.ok(Buffer.from(actual).equals(Buffer.from(expected)),
          `${label}: AOT pixels differ at step ${index}`);
        frames.push(Buffer.from(actual));
        index++;
      },
    })),
  });
  assertStrictPixels(label, samples);
  p.dispose();
  return { width, height, frames, states };
}

function movement(label, frames, minimum = 2) {
  const unique = [];
  for (const frame of frames) {
    if (!unique.some(previous => previous.equals(frame))) unique.push(frame);
  }
  assert.ok(unique.length >= minimum,
    `${label}: expected at least ${minimum} distinct frames, got ${unique.length}`);
}

function plume({
  kind = 6, prop = 86, head = 0, rotate = 0, scale = 1, tilt = 0,
  curve = false, loop = 1, mix = false, sibling = false, group = false,
  stroke = 0, closed = true, start = 0, end = 97, duration = 97,
  rootStyle = false, extra, post,
} = {}) {
  const b = new Board("Points", 220, 140);
  let style;
  if (rootStyle) {
    style = b.add(420, {
      5: 0, 613: 1, 614: 1, 615: 1, 616: 1, 617: 1,
      618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
    });
    b.records[1][1][494] = style;
  }
  const holder = b.group("Holder", 0, 0);
  const body = b.add(3, { 5: holder, 13: 110, 14: 70, 15: tilt });
  const owner = group ? b.group("Turn", 0, 0, body) : body;
  if (sibling) b.add(7, { 5: body, 13: -72, 14: 16, 20: 12, 21: 18 });
  const path = b.add(16, { 5: owner, 13: head, 14: 1, 15: rotate, 16: scale, 32: Number(closed) });
  const startVertex = b.add(5, { 5: path, 24: -70, 25: 26, 26: 10 });
  const corner = b.add(6, { 5: path, 24: -52, 25: -18, 84: 1.82, 85: 12, 86: -0.31, 87: 24 });
  const values = kind === 6 ? { 84: 3.3, 85: 26, 86: -0.7, 87: 26 }
    : kind === 34 ? { 79: -0.2, 80: 21, 81: 30 }
    : kind === 35 ? { 82: .28, 83: 30 } : {};
  const tip = b.add(kind, { 5: path, 24: 4, 25: -27, ...values });
  const endVertex = b.add(5, { 5: path, 24: 66, 25: 13, 26: 8 });
  b.add(5, { 5: path, 24: 38, 25: 35 });
  if (sibling) {
    const fixed = b.add(16, { 5: body, 13: 34, 14: -26, 32: 1 });
    b.add(5, { 5: fixed, 24: -9, 25: 0 });
    b.add(6, { 5: fixed, 24: 12, 25: -6, 84: .5, 85: 6, 86: -.4, 87: 8 });
    b.add(5, { 5: fixed, 24: 7, 25: 12 });
  }
  const color = b.paint(body, "54CBB2", stroke);
  let interp;
  if (curve) interp = b.add(28, { 5: 0, 63: .25, 64: .135, 65: .2, 66: .99 });
  const initial = b.records[tip + 1][1][prop] ?? 0;
  const next = prop === 24 ? 25 : prop === 25 ? 18
    : prop === 82 ? initial + .8 : prop === 83 ? 42
    : [79, 84, 86].includes(prop) ? initial + 1.2
    : prop === 85 ? 36 : prop === 87 ? 18 : prop === 80 ? 32 : 38;
  const mid = start + Math.round((end - start) * .4);
  const tracks = [[tip, prop, [[start, initial, curve ? 2 : 1, interp], [mid, next, 1], [end, initial, 1]]]];
  if (mix) {
    tracks.push([holder, 13, [[start, -6], [mid, 9], [end, -6]]]);
    tracks.push([holder, 15, [[start, -.08], [end, .12]]]);
    tracks.push([body, 13, [[start, 0], [end, 6]]]);
    tracks.push([body, 16, [[start, 1], [end, .9]]]);
    tracks.push([color, 37, [[start, rgb("C79BFC")], [end, rgb("83DDBF")]]]);
    tracks.push([startVertex, 25, [[start, 26], [end, 6]]]);
    tracks.push([corner, 87, [[start, 24], [end, 46]]]);
  }
  const context = {
    b, body, holder, owner, path, startVertex, corner, tip, endVertex,
    color, style, tracks, start, end,
  };
  extra?.(context);
  const options = start !== 0 || end !== duration ? { 60: start, 61: end, 62: 1 } : {};
  b.clip("Tide", duration, tracks, loop, options);
  post?.(context);
  return b;
}

test("AOT animates point vertex kinds and rounded corners", async () => {
  const cases = [
    { kind: 6, prop: 86, curve: true },
    { kind: 6, prop: 84 },
    { kind: 34, prop: 80 },
    { kind: 35, prop: 82 },
    { kind: 35, prop: 83 },
    { kind: 5, prop: 24 },
    { kind: 5, prop: 25 },
  ];
  for (const options of cases) {
    const label = `point ${options.kind} property ${options.prop}`;
    const { frames } = await referenceFrames(label, plume(options).bytes(), { clip: 0 }, [
      {}, { dt: .05 }, { dt: .12 }, { dt: .25 },
    ]);
    movement(label, frames);
  }
});

test("AOT combines point animation with path transforms, ancestor transforms and static siblings", async () => {
  const bytes = plume({
    kind: 6, prop: 86, head: 9, rotate: -.12, scale: 1.15,
    group: true, sibling: true, mix: true, curve: true, rootStyle: true,
    extra: ({ b, tip }) => { b.records[tip + 1][1][87] = 18; },
  }).bytes();
  const { frames } = await referenceFrames("point transforms", bytes, { clip: 0 }, [
    {}, { dt: .05 }, { dt: .13 }, { dt: .3 },
  ]);
  movement("point transforms", frames, 3);
});

test("AOT preserves every clip in juice", async () => {
  const bytes = load("juice.riv");
  const movie = new Movie(bytes);
  const count = movie.info.boards[0].timelines.length;
  movie.dispose();
  assert.equal(count, 13);
  for (let clip = 0; clip < count; clip++) {
    const label = `juice clip ${clip}`;
    const { frames } = await referenceFrames(label, bytes, { clip }, [{}, { dt: .2 }]);
    movement(label, frames);
  }
});

test("AOT respects point clip work ranges and validates hidden clips in static mode", async () => {
  const board = plume({ kind: 6, prop: 86, start: 12, end: 80, duration: 96 });
  const bytes = board.bytes();
  const moving = await referenceFrames("point progress", bytes, { clip: 0 }, [
    {}, { dt: 1.2 },
  ]);
  assert.deepEqual(moving.states[0].frames, [12]);
  assert.ok(Math.abs(moving.states[1].frames[0] - 16) < 0.001,
    `expected wrap near frame 16, got ${moving.states[1].frames[0]}`);
  movement("point progress", moving.frames);
  const still = await referenceFrames("point static", bytes, { static: true }, [{}]);
  assert.equal(still.frames.length, 1);

  const broken = plume({
    kind: 5, prop: 24,
    post: ({ b, startVertex }) => {
      b.clip("Broken", 60, [[startVertex, 84, [[0, 1], [20, 2]]]]);
    },
  }).bytes();
  for (const options of [{ clip: 0 }, { static: true }]) {
    await assert.rejects(compile(broken, options), /unsupported animated property 84/);
  }
});

test("AOT refuses invalid animated point paths and unsupported combinations", async () => {
  const reject = (bytes, pattern, options = { clip: 0 }) =>
    assert.rejects(compile(bytes, options), pattern);
  await reject(plume({ kind: 5, prop: 84 }).bytes(), /unsupported animated property 84/);
  await reject(plume({
    kind: 6, prop: 86,
    post: ({ b, body }) => b.clip("Wrong", 60, [[body, 24, [[0, 1], [20, 2]]]]),
  }).bytes(), /unsupported animated property 24/);
  await reject(plume({
    kind: 6, prop: 86,
    post: ({ b, path }) => b.clip("Path transform", 60, [[path, 15, [[0, .1], [20, .2]]]]),
  }).bytes(), /unsupported animated property 15/);
  await reject(plume({
    kind: 6, prop: 86,
    extra: ({ b, tip }) => b.add(5, { 5: tip, 24: 5, 25: 5 }),
  }).bytes(), /unsupported parent|unsupported animated point path/);
  await reject(plume({
    kind: 6, prop: 86, extra: ({ b, tip }) => { b.records[tip + 1][1][82] = 1; },
  }).bytes(), /unsupported property 82/);
  await reject(plume({
    kind: 5, prop: 24, extra: ({ b, color }) => { b.records[color][1][40] = 2; },
  }).bytes(), /trim or winding overrides/);
  await reject(plume({
    kind: 5, prop: 24, rootStyle: true,
    post: ({ b, style }) => b.clip("Style", 60, [[style, 613, [[0, 1], [20, 1]]]]),
  }).bytes(), /unsupported animated property 613/);
  await reject(plume({
    kind: 5, prop: 24, extra: ({ b }) => b.add(128, { 4: "Tap", 5: 0 }),
  }).bytes(), /interactive controls/);
  await reject(plume({
    kind: 6, prop: 86,
    extra: ({ b, body }) => {
      const maskOwner = b.rect(0, 110, 70, 100, 40, 0, "152C45");
      b.add(42, { 5: maskOwner.id, 92: body });
    },
  }).bytes(), /animated clipping source/);
  await reject(packBoards([plume({ kind: 6, prop: 86 }), new Board("Other", 40, 40)]),
    /unsupported animated property 86/, { clip: 0 });
  const root = new Board("Root host", 60, 40);
  root.add(92, { 5: 0, 197: 1 });
  await reject(packBoards([root, plume({ kind: 6, prop: 86 })]),
    /unsupported animated property 86/, { static: true });
});
