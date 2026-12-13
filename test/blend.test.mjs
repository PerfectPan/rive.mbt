import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Movie, seekSeconds } from "../web/runtime.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

const radio = readFileSync(new URL("../examples/radio.riv", import.meta.url));
const validPixels = (results) => {
  for (const [i, sample] of results.entries()) {
    assert.ok(sample.mean < .12 && sample.fraction < .003, JSON.stringify({ i, ...sample }));
  }
};

test("tuner mixes neighboring poses, clamps endpoints and never advances on observation", () => {
  const m = new Movie(radio);
  m.select(0, -1, 0);
  assert.deepEqual(m.machine.inputs[0].range, [88, 108]);
  for (
    const [frequency, expected] of [[80, [1, 0, 0]], [93, [.5, .5, 0]], [98, [0, 1, 0]], [105.5, [
      0,
      .25,
      .75,
    ]], [119, [0, 0, 1]]]
  ) {
    m.input(0, frequency);
    const p = m.picture();
    assert.deepEqual(p.contributions.map((c) => c.weight), expected);
    assert.deepEqual(m.picture(), p);
  }
  const x = m.picture(.1);
  assert.equal(x.frames[0], 6);
  assert.equal(x.inputs[0], 119);
});

test("numeric input drives both geometry and the painted stroke in the real .riv", async () => {
  const steps = [
    {},
    ...[88, 93.3, 98, 104.2, 108, 105, 88, 77, 127].map((v) => ({ dt: .123, input: [0, v] })),
  ];
  validPixels(await compare(radio, { machine: 0, steps }));
});

function movingBox(speed, loop, quantized) {
  const b = new Board("Clock", 300, 100);
  const box = b.rect(0, 0, 50, 24, 28, 3, "1BC791");
  b.clip("Move", 120, [[box.id, 13, [[0, 20], [120, 280]]]], loop, {
    58: speed,
    60: 12,
    61: 90,
    62: 1,
    376: quantized,
  });
  return b.bytes();
}

test("work area, quantization, authored speed, reverse and bounce follow the reference clock", async () => {
  for (const [rate, loop, q] of [[2, 1, 1], [-1, 2, 1], [-1, 0, 0], [.5, 2, 0], [1, 0, 0], [0, 0, 0]]) {
    const data = movingBox(rate, loop, q);
    const m = new Movie(data);
    m.select(0, 0);
    assert.equal(m.picture().frames[0], rate < 0 ? 90 : 12);
    assert.equal(
      m.picture(.018).frames[0],
      q ? Math.floor((rate < 0 ? 90 : 12) + 1.08 * rate) : ((rate < 0 ? 90 : 12) + 1.08 * rate),
    );
    validPixels(
      await compare(data, {
        clip: 0,
        steps: [{}, { dt: .018 }, { dt: .149 }, { dt: .613 }, { dt: .7 }, { dt: .4 }, { dt: 1.3 }],
      }),
    );
  }
});

test("a missing driver is rejected before a state has a chance to index an input", () => {
  const b = new Board("Invalid", 40, 40);
  b.clip("base", 60, []);
  b.add(53);
  b.add(57);
  b.add(63);
  b.add(65, { 151: 1 });
  b.add(76, { 167: 7 });
  b.add(75, { 165: 0, 166: 1 });
  assert.throws(() => new Movie(b.bytes()), /numeric input/);
});

test("scrubbing respects each state's rate and reaches every quantized work-area frame", async () => {
  for (const [clipSpeed, stateSpeed] of [[1, 2], [1, -1], [0.5, 0.75], [1, 0]]) {
    const b = new Board("Rate", 200, 100);
    const square = b.rect(0, 20, 50, 34, 20, 5, "F75147");
    b.clip("Slide", 120, [[square.id, 13, [[0, 20], [120, 180]]]], 0, {
      58: clipSpeed,
      60: 12,
      61: 90,
      62: 1,
      376: 1,
    });
    b.add(53, { 55: "Controller" });
    b.add(57, { 138: "Slide" });
    b.add(61, { 149: 0, 292: stateSpeed });
    b.add(62);
    b.add(63);
    b.add(65, { 151: 0 });
    b.add(64);
    const m = new Movie(b.bytes());
    m.select(0, -1, 0);
    const rate = m.picture().rates[0];
    const track = m.board.timelines[0];
    assert.equal(rate, stateSpeed * clipSpeed);
    if (!rate) {
      assert.equal(seekSeconds(track, rate, 42), null);
    } else {
      for (let frame = 12; frame <= 90; frame++) {
        const time = seekSeconds(track, rate, frame);
        assert.equal(m.picture(time, true).frames[0], frame);
      }
    }
    validPixels(
      await compare(b.bytes(), { machine: 0, steps: [{}, { dt: .16 }, { dt: .11 }, { dt: .2 }] }),
    );
  }
});
