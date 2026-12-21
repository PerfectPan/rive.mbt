import test from "node:test";
import assert from "node:assert/strict";
import { Board } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";

// Two poses and the transitions between them. Each transition takes 500 ms
// and fires once `go` holds the value the other pose was left for. Flag 32 on
// a transition lets the mix it starts be cut short.
function reversible(forward, backward) {
  const b = new Board("Interrupted", 240, 100);
  const { id } = b.rect(0, 40, 50, 24, 24, 0, "42b883");
  const rightEnd = b.add(128, { 4: "Right complete", 5: 0 });
  const leftStart = b.add(128, { 4: "Left started", 5: 0 });
  b.clip("Left", 60, [[id, 13, [[0, 40]]]]);
  b.clip("Right", 60, [[id, 13, [[0, 200]]]]);
  b.add(53, { 55: "Toggle" });
  b.add(59, { 138: "go" });
  b.add(57);
  for (const [i, early] of [forward, backward].entries()) {
    b.add(61, { 149: i });
    b.add(65, { 151: 1 - i, 152: early ? 32 : 0, 158: 500 });
    b.add(71, { 155: 0, 156: i });
    b.add(169, { 392: i ? leftStart : rightEnd, 393: i ? 0 : 1 });
  }
  b.add(62);
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  return b.bytes();
}

test("only the transition in progress may allow a reversal", async () => {
  // `go` turns on before the first step and off before the second. Each
  // entry is the selected clip and x after a step.
  const expected = [
    // Left to Right cannot exit early. Its mix runs to the end although the
    // way back can exit early, so the return waits and starts from x = 200.
    [[1, 80], [1, 120], [1, 160], [0, 200], [0, 160], [0, 40]],
    // Left to Right exits early. The return starts from the pose mixed so
    // far and is already over by the last step.
    [[1, 80], [0, 70], [0, 60], [0, 50], [0, 40], [0, 40]],
  ];
  const steps = [
    { dt: 0.125, input: [0, 1] },
    { dt: 0.125, input: [0, 0] },
    { dt: 0.125 },
    { dt: 0.125 },
    { dt: 0.125 },
    { dt: 0.5 },
  ];
  for (const [i, early] of [false, true].entries()) {
    const bytes = reversible(early, !early);
    const frames = await compare(bytes, {
      machine: 0,
      steps: steps.map((step, frame) => ({
        ...step,
        inspect({ movie, picture }) {
          assert.deepEqual(movie.picture(), picture);
          assert.deepEqual(
            [picture.clips[0], picture.draws[0].transform.x],
            expected[i][frame],
          );
        },
      })),
    });
    assertStrictPixels("early=" + early, frames);
  }
});

test("a blocked reversal reports completion before the return starts", () => {
  for (const early of [false, true]) {
    const movie = new Movie(reversible(early, !early));
    try {
      movie.select(0, -1, 0);
      movie.input(0, 1);
      movie.picture(0.125);
      movie.input(0, 0);
      // Input can start the return before another timed advance.
      const events = () => movie.takeEvents().map(e => e.name);
      assert.deepEqual(events(), early ? ["Left started"] : []);
      for (let step = 1; step <= 4; step++) {
        const frame = movie.picture(0.125);
        assert.deepEqual(movie.picture(), frame);
        const expected = !early && step === 3 ? ["Right complete", "Left started"] : [];
        assert.deepEqual(events(), expected);
        assert.deepEqual(events(), []);
      }
    } finally {
      movie.dispose();
    }
  }
});
