// Mirrors verifiable assertions from upstream runtime tests:
// - state_machine_event_test.cpp (130-336)
// - linear_animation_test.cpp (179-215)
// - nested_artboard_test.cpp (60-88)
// - pointer_button_test.cpp (21-57, 451-485)
// - nested_input_test.cpp (14-150)
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

export async function verify(load) {
  // 1. event_on_listener.riv (state_machine_event_test.cpp:130-193)
  {
    const m = new Movie(load("event_on_listener.riv"));
    assert.deepEqual(m.info.boards[0].warnings, []);
    assert.equal(m.info.boards[0].events.length, 4);
    assert.equal(m.info.boards[0].events[0].name, "Somewhere.com");
    assert.equal(m.info.boards[0].events[0].kind, "open_url");
    assert.equal(m.info.boards[0].events[0].url, "http://rive.app/delete-me");

    m.select(0, -1, 0);
    assert.equal(m.events().length, 0);

    m.pointerDown(343, 116);
    m.pointerUp(343, 116);
    const evs = m.events();
    assert.equal(evs.length, 2);
    assert.equal(evs[0].name, "Footstep");
    assert.equal(evs[0].kind, "general");
    assert.equal(evs[0].artboard, "New Artboard");
    assert.equal(evs[0].source_path, "");
    const propByName = Object.fromEntries(evs[0].properties.map((p) => [p.name, p]));
    assert.equal(propByName.Stereo.kind, "boolean");
    assert.equal(propByName.Stereo.boolean, false);
    assert.equal(propByName.AudioFile.kind, "string");
    assert.equal(propByName.AudioFile.text, "step.wav");
    assert.equal(propByName.Volume.kind, "number");
    assert.equal(propByName.Volume.number, 80);

    assert.equal(evs[1].name, "Event 3");
    assert.equal(evs[1].kind, "open_url");

    // Repeated picture() must neither duplicate nor clear reported events.
    m.picture();
    m.picture();
    assert.deepEqual(m.events().map((e) => e.name), ["Footstep", "Event 3"]);

    // Advancing again clears the previous tick's reported events.
    m.picture(0);
    assert.equal(m.events().length, 0);
  }

  // 2. events_on_states.riv (state_machine_event_test.cpp:195-244)
  {
    const m = new Movie(load("events_on_states.riv"));
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, -1, 0);

    // Entry immediately transitions to Timeline 1 -> First fires atStart.
    assert.deepEqual(m.events().map((e) => e.name), ["First"]);

    // Exits after 2 seconds so 1s in yields no events.
    m.picture(1.0);
    assert.deepEqual(m.events().map((e) => e.name), []);

    // At 2s: exiting state fires Second, entering transition fires Third.
    m.picture(1.0);
    assert.deepEqual(m.events().map((e) => e.name), ["Second", "Third"]);

    // At 3s: 1s transition completes -> Fourth fires atEnd.
    m.picture(1.0);
    assert.deepEqual(m.events().map((e) => e.name), ["Fourth"]);
  }

  // 3. timeline_event_test.riv (state_machine_event_test.cpp:246-271)
  {
    const m = new Movie(load("timeline_event_test.riv"));
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, -1, 0);
    assert.equal(m.events().length, 0);

    m.picture(0.4);
    assert.equal(m.events().length, 0);

    m.picture(0.2);
    const evs = m.events();
    assert.equal(evs.length, 1);
    assert.equal(evs[0].name, "Half");
    assert.ok(Math.abs(evs[0].delay - 0.1) < 1e-5, `expected delay ~0.1, got ${evs[0].delay}`);

    // Seeking across the event frame must not replay the event.
    m.picture(0.6, true);
    assert.equal(m.events().length, 0);
  }

  // 4. looping_timeline_events.riv (linear_animation_test.cpp:179-215)
  {
    const m = new Movie(load("looping_timeline_events.riv"));
    m.select(0, 0);
    const expected = [
      [0.1, 1],
      [0.32, 2],
      [0.3, 2],
      [0.28, 3],
      [1.01, 7],
    ];
    let total = 0;
    for (const [dt, wantTotal] of expected) {
      m.picture(dt);
      total += m.takeEvents().length;
      assert.equal(total, wantTotal);
      assert.equal(m.events().length, 0);
    }
  }

  // 5. nested_event_test.riv (state_machine_event_test.cpp:273-336)
  {
    const m = new Movie(load("nested_event_test.riv"));
    assert.deepEqual(m.info.boards[0].warnings, []);
    assert.deepEqual(m.info.boards[1].warnings, []);
    m.select(0, -1, 0);
    assert.deepEqual(m.picture().inputs, [0]);

    m.pointerDown(250, 100);
    const evs = m.events();
    assert.equal(evs.length, 1);
    assert.equal(evs[0].name, "NestedEvent");
    assert.equal(evs[0].artboard, "Nested");
    assert.equal(evs[0].source_path, "Nested");

    // Parent listener updated Boolean 1 on the main artboard.
    assert.deepEqual(m.picture().inputs, [1]);

    // Next advance clears reported events while preserving the updated input.
    m.picture(0);
    assert.equal(m.events().length, 0);
    assert.deepEqual(m.picture().inputs, [1]);
  }

  // 6. ball_test.riv (nested_artboard_test.cpp:60-88)
  {
    const m = new Movie(load("ball_test.riv"));
    for (const b of m.info.boards) {
      assert.deepEqual(b.warnings, []);
    }
    const art1 = m.info.boards.findIndex((b) => b.name === "Artboard");
    assert.ok(art1 >= 0);
    m.select(art1, -1, 0);
    m.picture(0.5);
    assert.equal(m.events().length, 0);
    m.picture(0.6);
    const evs1 = m.events();
    assert.deepEqual(
      evs1.map((e) => [e.name, e.artboard, e.source_path]),
      [
        ["Nested Event", "Nested Artboard", "Nested Artboard"],
        ["Event", "Artboard", ""],
      ],
    );

    const art2 = m.info.boards.findIndex((b) => b.name === "Artboard 2");
    assert.ok(art2 >= 0);
    m.select(art2, -1, 0);
    m.picture(0.9);
    assert.equal(m.events().length, 0);
    m.picture(0.1);
    assert.deepEqual(
      m.events().map((e) => [e.name, e.artboard, e.source_path]),
      [
        ["Nested Event", "Nested Artboard 2", "Nested Artboard 2"],
        ["Event", "Artboard 2", ""],
      ],
    );
    // One-shot nested timeline ended: no further events.
    m.picture(0.1);
    assert.equal(m.events().length, 0);
  }

  // 7. click_event.riv (pointer_button_test.cpp:21-57)
  {
    const m = new Movie(load("click_event.riv"));
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, -1, 0);
    assert.equal(m.events().length, 0);

    // Primary click on group child rect fires the group's click listener.
    m.pointerDown(75, 75, 0);
    m.pointerUp(75, 75, 0);
    assert.deepEqual(m.events().map((e) => e.name), ["ev"]);

    m.picture(0);
    assert.equal(m.events().length, 0);

    // Secondary button does not fire primary click listener.
    m.pointerDown(75, 75, 1);
    m.pointerUp(75, 75, 1);
    assert.equal(m.events().length, 0);

    // Down inside, up outside does not fire click.
    m.pointerDown(75, 75, 0);
    m.pointerUp(400, 400, 0);
    assert.equal(m.events().length, 0);
  }

  // 8. pointer_button_nested.riv (pointer_button_test.cpp:451-485)
  {
    const m = new Movie(load("pointer_button_nested.riv"));
    m.select(0, -1, 0);
    m.pointerDown(200, 200, 0);
    m.pointerUp(200, 200, 0);
    assert.equal(m.events().length, 0);

    m.pointerDown(200, 200, 1);
    m.pointerUp(200, 200, 1);
    const evs = m.events();
    assert.equal(evs.length, 1);
    assert.equal(evs[0].name, "Boom");
    assert.equal(evs[0].artboard, "Inner");
    assert.equal(evs[0].source_path, "Inner");
  }

  // 9. runtime_nested_inputs.riv (nested_input_test.cpp:14-150)
  {
    const m = new Movie(load("runtime_nested_inputs.riv"));
    const mainIdx = m.info.boards.findIndex((b) => b.name === "MainArtboard");
    assert.ok(mainIdx >= 0);
    assert.ok(!m.info.boards[mainIdx].warnings.includes("NestedTrigger"));
    m.select(mainIdx, -1, 0);

    assert.equal(m.nestedInput("CircleOuter", "CircleOuterState"), 0);
    m.setNestedInput("CircleOuter", "CircleOuterState", 1);
    assert.equal(m.nestedInput("CircleOuter", "CircleOuterState"), 1);
    m.setNestedInput("CircleOuter", "CircleOuterState", 0);
    assert.equal(m.nestedInput("CircleOuter", "CircleOuterState"), 0);

    assert.equal(m.nestedInput("CircleOuter", "CircleOuterNumber"), 0);
    m.setNestedInput("CircleOuter", "CircleOuterNumber", 10);
    assert.equal(m.nestedInput("CircleOuter", "CircleOuterNumber"), 10);

    assert.equal(m.nestedInput("CircleOuter", "CircleOuterTrigger"), 0);
    m.fireNestedTrigger("CircleOuter", "CircleOuterTrigger");
    assert.equal(m.nestedInput("CircleOuter", "CircleOuterTrigger"), 1);

    assert.equal(m.nestedInput("CircleOuter/CircleInner", "CircleInnerState"), 0);
    m.setNestedInput("CircleOuter/CircleInner", "CircleInnerState", 1);
    assert.equal(m.nestedInput("CircleOuter/CircleInner", "CircleInnerState"), 1);
  }
}
