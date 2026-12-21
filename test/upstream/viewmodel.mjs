// Mirrors verifiable assertions from upstream runtime tests:
// - data_binding_test.cpp:
//   - "artboard with bound properties" (lines 39-110)
//   - "state machine led by enums and triggers" (lines 112-185)
//   - "advanceAndApply does not reset the view model trigger counter" (lines 190-218)
//   - "view model trigger counter is monotonic across advances" (lines 222-258)
//   - "calculate and to string converters with numbers" (lines 260-301)
//   - "trim string converter" (lines 303-362)
//   - "To string converter with color formatters" (lines 364-420)
//   - "Pad String" & "Boolean Toggle" (lines 680-777)
//   - "Instance is shared / not shared / blank instance" (lines 779-960)
// - state_machine_event_test.cpp:
//   - "event fired by a view model listener is visible to the host" (lines 432-464)
// - view_model_change_window_test.cpp:
//   - nested_trigger_relay.riv (lines 346-374)
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const approx = (a, b, eps = 1e-3) =>
  assert.ok(Math.abs(a - b) <= eps, `expected ${a} ≈ ${b} (±${eps})`);

const argb = (a, r, g, b) =>
  (((a & 255) << 24) | ((r & 255) << 16) | ((g & 255) << 8) | (b & 255)) >>> 0;

function boardIndex(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return idx;
}

export async function verify(load) {
  const dbBytes = load("data_binding_test.riv");

  // 1. artboard-1: bound properties (width, rotation w/ system converter, color, text run 268, orient)
  {
    const m = new Movie(dbBytes);
    const idx = boardIndex(m, "artboard-1");
    m.select(idx, -1, 0);
    m.picture(0);

    approx(m.componentProp("bound_rect", 20), 100);
    approx(m.componentProp("bound_rect_shape", 15), 1.5708, 2e-3);
    assert.equal(m.componentProp("bound_text_run", 268), "bound text");
    assert.equal(m.componentProp("", 364), false);

    // Verify draw paint color is red (255, 255, 0, 0)
    const pic0 = m.picture();
    function renderedText(picture) {
      return picture.draws.flatMap((draw) => draw.text?.paragraphs ?? [])
        .flatMap((paragraph) => paragraph.lines)
        .flatMap((line) => line.segments)
        .map((segment) => segment.text)
        .join("");
    }
    assert.equal(renderedText(pic0), "bound text");
    const hasRed = pic0.draws.some((d) =>
      d.paints.some((p) => p.stops.some((s) => (s.argb >>> 0) === argb(255, 255, 0, 0)))
    );
    assert.ok(hasRed, "expected red bound fill color initially");

    assert.equal(m.vmGet("width").kind, "number");
    assert.equal(m.vmGet("rotation").kind, "number");
    assert.equal(m.vmGet("color").kind, "color");
    assert.equal(m.vmGet("text").kind, "string");
    assert.equal(m.vmGet("orient").kind, "boolean");

    m.vmSetNumber("width", 200);
    m.vmSetNumber("rotation", 180);
    m.vmSetColor("color", argb(255, 0, 255, 0));
    m.vmSetString("text", "New text");
    m.vmSetBoolean("orient", true);
    m.picture(0);

    approx(m.componentProp("bound_rect", 20), 200);
    approx(m.componentProp("bound_rect_shape", 15), 3.14159, 2e-3);
    assert.equal(m.componentProp("bound_text_run", 268), "New text");
    assert.equal(m.componentProp("", 364), true);

    const pic1 = m.picture();
    assert.equal(renderedText(pic1), "New text");
    assert.equal(m.textRun("bound_text_run"), "New text");
    const hasGreen = pic1.draws.some((d) =>
      d.paints.some((p) => p.stops.some((s) => (s.argb >>> 0) === argb(255, 0, 255, 0)))
    );
    assert.ok(hasGreen, "expected green bound fill color after update");
  }

  // 2. artboard-2: state machine led by enums and monotonic triggers
  {
    const m = new Movie(dbBytes);
    const idx = boardIndex(m, "artboard-2");
    m.select(idx, -1, 0);
    assert.equal(m.vmGet("state").kind, "enum");
    assert.equal(m.vmGet("trigger-prop").kind, "trigger");
    assert.equal(m.vmGet("trigger-prop").trigger_count, 0);

    const rectColor = (pic) => {
      const d = pic.draws.find((dr) => dr.id > 0);
      assert.ok(d, "missing color_rectangle draw");
      return d.paints[0].stops[0].argb >>> 0;
    };
    const rectPos = (pic) => {
      const d = pic.draws.find((dr) => dr.id > 0);
      return [d.transform.x, d.transform.y];
    };

    const p0 = m.picture(0);
    assert.equal(rectColor(p0), argb(255, 255, 0, 0));

    // Update enum by index
    m.vmSetEnum("state", 1);
    const p1 = m.picture(0);
    assert.equal(rectColor(p1), argb(255, 0, 255, 0));
    assert.deepEqual(rectPos(p1), [150, 250]);

    // Update enum by name + fire trigger
    m.vmSetEnum("state", "state-blue");
    m.vmTrigger("trigger-prop");
    assert.equal(m.vmGet("trigger-prop").trigger_count, 1);
    const p2 = m.picture(0);
    assert.equal(rectColor(p2), argb(255, 0, 0, 255));
    assert.deepEqual(rectPos(p2), [350, 250]);
    // Trigger counter must never reset on advance
    assert.equal(m.vmGet("trigger-prop").trigger_count, 1);

    // Fire trigger again
    m.vmTrigger("trigger-prop");
    assert.equal(m.vmGet("trigger-prop").trigger_count, 2);
    const p3 = m.picture(0);
    assert.deepEqual(rectPos(p3), [350, 350]);
    assert.equal(m.vmGet("trigger-prop").trigger_count, 2);

    // Monotonicity across multiple advances & double fire
    m.vmTrigger("trigger-prop");
    m.vmTrigger("trigger-prop");
    assert.equal(m.vmGet("trigger-prop").trigger_count, 4);
    m.picture(0.016);
    assert.equal(m.vmGet("trigger-prop").trigger_count, 4);
  }

  // 3. artboard-3: calculate, group + to-string, and trim string converters
  {
    const m = new Movie(dbBytes);
    const idx = boardIndex(m, "artboard-3");
    m.select(idx, -1, 0);
    m.picture(0);

    approx(m.componentProp("num_prop", 243), 34);
    assert.equal(m.componentProp("text_run_bound", 268), "6");
    assert.equal(m.componentProp("second_text_run_trim_both", 268), "abc");
    assert.equal(m.componentProp("second_text_run_no_trim", 268), "     abc    ");
    assert.equal(m.componentProp("second_text_run_trim_start", 268), "abc    ");
    assert.equal(m.componentProp("second_text_run_trim_end", 268), "     abc");

    m.vmSetNumber("num1", -10);
    m.vmSetString("text", "a b c ");
    m.picture(0);

    approx(m.componentProp("num_prop", 243), -20);
    assert.equal(m.componentProp("text_run_bound", 268), "-3");
    assert.equal(m.componentProp("second_text_run_no_trim", 268), "a b c ");
    assert.equal(m.componentProp("second_text_run_trim_both", 268), "a b c");
    assert.equal(m.componentProp("second_text_run_trim_start", 268), "a b c ");
    assert.equal(m.componentProp("second_text_run_trim_end", 268), "a b c");
  }

  // 4. artboard-4: color formatters in DataConverterToString
  {
    const m = new Movie(dbBytes);
    const idx = boardIndex(m, "artboard-4");
    m.select(idx, -1, 0);
    m.picture(0);

    assert.equal(
      m.componentProp("RGBA_formatted_color_run", 268),
      "color: {red: 1E, green: 5A, blue: C8, alpha: FF}",
    );
    assert.equal(
      m.componentProp("rgba_formatted_color_run", 268),
      "color: {red: 30, green: 90, blue: 200, alpha: 255}",
    );
    assert.equal(
      m.componentProp("hls_formatted_color_run", 268),
      "color: {hue: 219, luminance: 45, saturation: 74}",
    );
    assert.equal(
      m.componentProp("escaped_characters_run", 268),
      "%r %g %b %a \\a",
    );
  }

  // 5. data_binding_test_2.riv: pad string & boolean negate converters
  {
    const m = new Movie(load("data_binding_test_2.riv"));
    const idx = boardIndex(m, "artboard-3");
    m.select(idx, -1, 0);
    m.picture(0);

    assert.equal(m.componentProp("pad-string-1", 246), "abcabcatext");
    assert.equal(m.componentProp("pad-string-2", 246), "textabcabcab");
    assert.equal(m.componentProp("pad-string-3", 246), "");
    assert.equal(m.componentProp("negate-bool-1", 245), true);

    m.vmSetString("pad-string", "text-text-text");
    m.vmSetBoolean("bool-prop", true);
    m.picture(0);
    assert.equal(m.componentProp("pad-string-1", 246), "text-text-text");
    assert.equal(m.componentProp("pad-string-2", 246), "text-text-text");
    assert.equal(m.componentProp("negate-bool-1", 245), false);

    m.vmSetString("pad-string", "");
    m.picture(0);
    assert.equal(m.componentProp("pad-string-1", 246), "abcabcabcab");
    assert.equal(m.componentProp("pad-string-2", 246), "abcabcabcabc");
  }

  // 6. shared_viewmodel_instance.riv: shared vs distinct vs blank nested VM instances
  {
    const sharedBytes = load("shared_viewmodel_instance.riv");
    const m1 = new Movie(sharedBytes);
    m1.select(boardIndex(m1, "main"), -1, 0);
    m1.picture(0);
    assert.equal(m1.componentProp("text_run", 268, "child1"), "label-vmi-1");
    assert.equal(m1.componentProp("text_run", 268, "child2"), "label-vmi-1");
    m1.vmSetString("child1/label", "label-update");
    m1.picture(0);
    assert.equal(m1.componentProp("text_run", 268, "child1"), "label-update");
    assert.equal(m1.componentProp("text_run", 268, "child2"), "label-update");

    // Why: an exhausted store can still return a root with a missing child.
    // Alternate separate blank children and a shared template on one handle.
    for (let i = 0; i < 128; i++) {
      m1.resetViewModel({ blank: true });
      m1.vmSetString("child1/label", "one");
      m1.picture(0);
      assert.equal(m1.componentProp("text_run", 268, "child1"), "one");
      assert.equal(m1.componentProp("text_run", 268, "child2"), "");

      m1.resetViewModel();
      m1.vmSetString("child1/label", "both");
      m1.picture(0);
      assert.equal(m1.componentProp("text_run", 268, "child2"), "both");
    }
    m1.dispose();

    const m2 = new Movie(sharedBytes);
    m2.select(boardIndex(m2, "main_2"), -1, 0);
    m2.picture(0);
    assert.equal(m2.componentProp("text_run", 268, "child1"), "label-vmi-1");
    assert.equal(m2.componentProp("text_run", 268, "child2"), "label-vmi-2");
    m2.vmSetString("vm_2_child1/label", "label-update");
    m2.picture(0);
    assert.equal(m2.componentProp("text_run", 268, "child1"), "label-update");
    assert.equal(m2.componentProp("text_run", 268, "child2"), "label-vmi-2");

    // Blank instance isolates both child text runs to "" initially.
    m2.resetViewModel({ blank: true });
    m2.picture(0);
    assert.equal(m2.componentProp("text_run", 268, "child1"), "");
    assert.equal(m2.componentProp("text_run", 268, "child2"), "");
    m2.vmSetString("vm_2_child1/label", "label-update");
    m2.picture(0);
    assert.equal(m2.componentProp("text_run", 268, "child1"), "label-update");
    assert.equal(m2.componentProp("text_run", 268, "child2"), "");
  }

  // 7. vm_listener_fire_event.riv: VM trigger fires ListenerInputTypeViewModel -> ListenerFireEvent
  {
    const m = new Movie(load("vm_listener_fire_event.riv"));
    m.select(0, -1, 0);
    assert.equal(m.events().length, 0);
    m.vmTrigger("go");
    m.picture(0.016);
    assert.deepEqual(m.events().map((e) => e.name), ["ding"]);
    m.picture(0.016);
    assert.equal(m.events().length, 0);
  }

  // 8. viewmodel_based_condition.riv: VM number/string/color conditions drive transitions
  {
    const m = new Movie(load("viewmodel_based_condition.riv"));
    const idx = boardIndex(m, "viewmodel_conditions");
    assert.equal(m.info.boards[idx].machines[0].unsupported, "");
    m.select(idx, -1, 0);
    const props = m.vmProperties();
    assert.ok(props.length >= 5);
    assert.equal(m.vmGet("num_condition").number, -5);
    assert.equal(m.vmGet("string_condition").text, "yellow");
    const c0 = m.picture(0).clips;

    m.vmSetNumber("num_condition", 20);
    m.vmSetString("string_condition", "green");
    m.vmSetColor("color_condition", argb(255, 0, 255, 0));
    const c1 = m.picture(0).clips;
    assert.notDeepEqual(c1, c0, "expected VM conditions to transition state machine layers");
  }

  // 9. nested_trigger_relay.riv: Producer1 fires a1, Producer2 fires relay in same tick
  {
    const m = new Movie(load("nested_trigger_relay.riv"));
    const mainIdx = boardIndex(m, "Main");
    m.select(mainIdx, -1, 0);
    assert.equal(m.vmGet("a1").trigger_count, 0);
    assert.equal(m.vmGet("relay").trigger_count, 0);

    m.vmTrigger("go");
    m.picture(0.016);
    assert.equal(m.vmGet("go").trigger_count, 1);
    assert.equal(m.vmGet("a1").trigger_count, 1);
    assert.equal(m.vmGet("relay").trigger_count, 1);
  }

  // 10. data_binding_test_triggers.riv: child event fires VM trigger driving root state color
  {
    const m = new Movie(load("data_binding_test_triggers.riv"));
    m.select(boardIndex(m, "root"), -1, 0);
    const mainColor = (pic) => {
      const d = pic.draws.find((dr) => dr.id > 0);
      assert.ok(d);
      return d.paints[0].stops[0].argb >>> 0;
    };
    assert.equal(mainColor(m.picture(0)), argb(255, 255, 0, 0));
    assert.equal(mainColor(m.picture(0.5)), argb(255, 0, 255, 0));
  }

  // 11. event_trigger_event.riv: click fires EventStart -> VM/event listener fires EventComplete
  {
    const m = new Movie(load("event_trigger_event.riv"));
    m.select(0, -1, 0);
    m.picture(0.1);
    m.pointerDown(475, 25);
    m.pointerUp(475, 25);
    assert.deepEqual(m.events().map((e) => e.name), ["EventStart", "EventComplete"]);
    m.picture(0.1);
    assert.equal(m.events().length, 0);
  }

  // 12. viewmodel_access.riv: enumerate & mutate root/nested VM properties safely
  {
    const m = new Movie(load("viewmodel_access.riv"));
    m.select(0, -1, 0);
    assert.equal(m.vmGet("num").number, 0);
    assert.equal(m.vmGet("enu").enum_value, "aa");
    assert.equal(m.vmGet("childprop").kind, "viewModel");
    m.vmSetNumber("num", 42);
    assert.equal(m.vmGet("num").number, 42);
    // Reading must never mutate or fire events.
    assert.equal(m.events().length, 0);
    // Wrong type & unknown path are safely rejected.
    assert.throws(() => m.vmSetString("num", "bad"), /not a string/);
    assert.throws(() => m.vmSetNumber("no_such_prop", 1), /unknown view model property/);
  }
}
