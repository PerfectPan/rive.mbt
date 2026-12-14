// Mirrors verifiable assertions for data-bound transition durations from
// state_machine_test.cpp:
// - "Transition duration in nested state machines is bindable"
//   (transition_duration_bind_nested.riv)
// - "Transition duration in artboard list state machines is bindable"
//   (transition_duration_bind_list.riv)
import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

// Frame, of 86 steps of 16 ms, at which each icon's opacity first rises above
// its authored 0.3. Icons run left to right and top to bottom. Each binds the
// same transition to its own view model instance's `delay`, 100 ms apart, so
// they reveal in sequence rather than together.
const FIRST_REVEAL = [7, 13, 19, 25, 32, 38, 44, 51, 57, 62, 69, 76];

export async function verify(load) {
  for (const name of ["nested", "list"]) {
    const bytes = load("transition_duration_bind_" + name + ".riv");
    const first = Array(12).fill(-1);
    const steps = Array.from({ length: 86 }, (_, frame) => ({
      dt: 0.016,
      inspect({ picture, movie }) {
        if (!frame) {
          assert.deepEqual(movie.board.warnings, [], name);
          assert.equal(movie.board.machines[0].unsupported, "", name);
        }
        assert.deepEqual(movie.picture(), picture);
        const icons = picture.draws
          .filter(d => d.id === -1 && !d.text)
          .sort((a, b) => a.transform.y - b.transform.y || a.transform.x - b.transform.x);
        assert.equal(icons.length, first.length, name);
        for (const [i, icon] of icons.entries()) {
          if (first[i] < 0 && icon.opacity > 0.31) first[i] = frame;
        }
      },
    }));
    assertStrictPixels(name, await compare(bytes, { machine: 0, bind: true, steps }));
    assert.deepEqual(first, FIRST_REVEAL, name);
  }
}
