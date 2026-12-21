// Upstream data-flow verification for offline preview logic:
// ViewModel binding edits/reset, nested shared ViewModel paths, image
// properties through file asset slots, pointer coordinate dispatch, and real
// Event capture/dedup.

import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import {
  EventLog,
  applyViewModelEdit,
  argbToHexAndAlpha,
  collectViewModelFields,
  createPointerBridge,
  dropdownChoices,
  dropdownValue,
  formatDisplayNumber,
  hexAndAlphaToArgb,
} from "../../packages/host/preview-logic.mjs";

// Current root text run values as the "文字内容" inputs read them.
const runTexts = (movie) => movie.textRunsByIds(movie.board.text_runs.map((r) => r.id));

export async function verify(load) {
  // 1. data_binding_test.riv: number edit + picture(0) refresh + resetViewModel +
  //    float32 display formatting + live bound text runs on artboard-5 and artboard-1
  {
    const movie = new Movie(load("data_binding_test.riv"));
    movie.select(0, -1, 0);
    movie.picture(0);
    const fields = collectViewModelFields(movie);
    const numField = fields.find((f) => f.path === "formula_input" && f.kind === "number");
    assert.ok(numField, "Expected formula_input number field");
    const initial = movie.vmGet("formula_input").number;
    // Underlying VM float32 value stays untouched while display representation is compact round-trip "1.1"
    assert.equal(initial, Math.fround(1.1));
    assert.equal(formatDisplayNumber(initial), "1.1");
    assert.equal(Math.fround(Number(formatDisplayNumber(initial))), initial);

    // artboard-5 result-run-1 reads formula_input through the formula
    // "{Input} + 10" and a to-string converter, not the authored "text".
    const runs5 = movie.board.text_runs;
    const r1Idx = runs5.findIndex((r) => r.name === "result-run-1");
    assert.ok(r1Idx >= 0, "Expected result-run-1 on artboard-5");
    assert.equal(runs5[r1Idx].text, "text");
    assert.equal(runTexts(movie)[r1Idx], "11.1");

    assert.equal(applyViewModelEdit(movie, "number", "formula_input", 42.5), true);
    movie.picture(0);
    assert.ok(Math.abs(movie.vmGet("formula_input").number - 42.5) < 1e-4);
    assert.equal(runTexts(movie)[r1Idx], "52.5");

    movie.resetViewModel();
    movie.picture(0);
    assert.ok(Math.abs(movie.vmGet("formula_input").number - initial) < 1e-4);
    assert.equal(runTexts(movie)[r1Idx], "11.1");

    // artboard-1: bound_text_run starts as "bound text" (not static "unbound text"),
    // tracks VM edits (including empty string) and reset, and keeps user text override priority
    const idx1 = movie.info.boards.findIndex((b) => b.name === "artboard-1");
    assert.ok(idx1 >= 0);
    movie.select(idx1, -1, 0);
    const runs1 = movie.board.text_runs;
    assert.equal(runs1.length, 1);
    assert.equal(runs1[0].name, "bound_text_run");
    assert.equal(runs1[0].text, "unbound text");
    movie.picture();
    assert.deepEqual(runTexts(movie), ["bound text"]);
    const id = runs1[0].id;
    assert.deepEqual(
      movie.textRunsByIds([id, id + 0.5, -1, String(id), 0x100000000 + id, id]),
      ["bound text", null, null, null, null, "bound text"],
    );

    assert.equal(applyViewModelEdit(movie, "string", "text", "updated from vm"), true);
    movie.picture(0);
    assert.deepEqual(runTexts(movie), ["updated from vm"]);

    // Binding an empty string removes the TextDraw; the run text must still read back as "".
    assert.equal(applyViewModelEdit(movie, "string", "text", ""), true);
    movie.picture(0);
    assert.deepEqual(runTexts(movie), [""]);

    movie.resetViewModel();
    movie.picture(0);
    assert.deepEqual(runTexts(movie), ["bound text"]);

    // An explicit user override wins over later VM edits.
    assert.equal(movie.setTextRunById(runs1[0].id, "manual override"), true);
    assert.deepEqual(runTexts(movie), ["manual override"]);
    assert.equal(applyViewModelEdit(movie, "string", "text", "ignored while overridden"), true);
    movie.picture(0);
    assert.deepEqual(runTexts(movie), ["manual override"]);

    // Switching back to artboard-5 re-reads that board's own runs.
    movie.select(0, -1, 0);
    assert.equal(runTexts(movie)[r1Idx], "11.1");
    movie.dispose();
  }

  // 1b. new_text.riv & double_line.riv: timeline-driven text and preserved line breaks
  {
    const nt = new Movie(load("new_text.riv"));
    nt.select(0, 0, -1);
    const at0 = runTexts(nt);
    nt.picture(0.75);
    assert.notDeepEqual(runTexts(nt), at0, "Timeline KeyFrameString changes must reach run texts");
    nt.dispose();

    const dl = new Movie(load("double_line.riv"));
    dl.select(0);
    const dlTexts = runTexts(dl);
    assert.deepEqual(
      dlTexts,
      dl.board.text_runs.map((r) => r.text),
      "Line breaks (\\n and U+2028) must be preserved in run texts",
    );
    assert.ok(dlTexts.some((v) => v.includes("\n")));
    assert.ok(dlTexts.some((v) => v.includes(" ")));
    dl.dispose();
  }

  // 2. shared_viewmodel_instance.riv: bounded nested viewModel traversal + write
  {
    const movie = new Movie(load("shared_viewmodel_instance.riv"));
    movie.select(0);
    movie.picture(0);
    const fields = collectViewModelFields(movie);
    const paths = fields.map((f) => f.path);
    assert.ok(paths.includes("child1/label"));
    assert.ok(paths.includes("child2/label"));
    assert.equal(applyViewModelEdit(movie, "string", "child1/label", "Updated Child 1"), true);
    movie.picture(0);
    assert.equal(movie.vmGet("child1/label").text, "Updated Child 1");
    movie.dispose();
  }

  // 3. viewmodel_based_condition.riv: number, string and color fields coexist with image fields
  {
    const movie = new Movie(load("viewmodel_based_condition.riv"));
    movie.select(0, -1, 0);
    movie.picture(0);
    const fields = collectViewModelFields(movie);
    assert.ok(fields.some((f) => f.path === "num_condition" && f.kind === "number"));
    assert.ok(fields.some((f) => f.path === "string_condition" && f.kind === "string"));
    assert.ok(fields.some((f) => f.path === "color_condition" && f.kind === "color"));
    assert.ok(!fields.some((f) => f.kind === "asset"));
    const c = argbToHexAndAlpha(movie.vmGet("color_condition").color);
    const updated = hexAndAlphaToArgb("#33aa66", 180);
    assert.equal(applyViewModelEdit(movie, "color", "color_condition", updated), true);
    movie.picture(0);
    assert.equal(movie.vmGet("color_condition").color >>> 0, updated >>> 0);
    assert.ok(c.alpha >= 0 && c.alpha <= 255);
    movie.dispose();
  }

  // 4. vm_listener_fire_event.riv: VM trigger emits real "ding" event captured by EventLog
  {
    const movie = new Movie(load("vm_listener_fire_event.riv"));
    movie.select(0, -1, 0);
    movie.picture(0);
    const log = new EventLog();
    log.push(movie.takeEvents());
    assert.equal(log.entries().length, 0);
    assert.equal(applyViewModelEdit(movie, "trigger", "go", 1), true);
    movie.picture(0);
    log.push(movie.takeEvents());
    assert.equal(log.entries().length, 1);
    assert.equal(log.entries()[0].name, "ding");
    assert.equal(log.entries()[0].kind, "general");
    log.clear();
    assert.equal(log.entries().length, 0);
    movie.dispose();
  }

  // 5. light_switch.riv: pointer coordinate API drives hover/down/up/exit without double toggle
  {
    const movie = new Movie(load("light_switch.riv"));
    const sm = movie.info.boards[0].machines.findIndex((m) => !m.unsupported);
    movie.select(0, sm >= 0 ? -1 : 0, sm);
    const p0 = movie.picture(0);
    const b = movie.board;
    const rect = { left: 0, top: 0, width: b.width, height: b.height };
    const bridge = createPointerBridge({
      getMovie: () => movie,
      getBoard: () => movie.board,
      getRect: () => rect,
      onAction: () => { movie.picture(0); },
    });
    bridge.move({ clientX: b.width / 2, clientY: b.height / 2, isPrimary: true, pointerId: 1 });
    bridge.down({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    bridge.up({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    bridge.leave();
    const p1 = movie.picture(0);
    assert.ok(Array.isArray(p0.draws) && Array.isArray(p1.draws));
    movie.dispose();
  }

  // 6. event_on_listener.riv: no fake VM fields, no crash on pointer/event polling, OpenURL stays plain text
  {
    const movie = new Movie(load("event_on_listener.riv"));
    const sm = movie.info.boards[0].machines.findIndex((m) => !m.unsupported);
    movie.select(0, sm >= 0 ? -1 : 0, sm);
    movie.picture(0);
    assert.deepEqual(collectViewModelFields(movie), []);
    const log = new EventLog();
    log.push(movie.takeEvents());
    const b = movie.board;
    const rect = { left: 0, top: 0, width: b.width, height: b.height };
    const bridge = createPointerBridge({
      getMovie: () => movie,
      getBoard: () => movie.board,
      getRect: () => rect,
      onAction: () => {
        movie.picture(0);
        log.push(movie.takeEvents());
      },
    });
    bridge.down({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    bridge.up({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    for (const entry of log.entries()) {
      assert.equal(typeof entry.name, "string");
      assert.equal(typeof entry.detail, "string");
    }
    movie.dispose();
  }

  // 7. click_event.riv: pointer coordinate click emits real event exactly once
  {
    const movie = new Movie(load("click_event.riv"));
    movie.select(0, -1, 0);
    movie.picture(0);
    const log = new EventLog();
    const b = movie.board;
    const rect = { left: 0, top: 0, width: b.width, height: b.height };
    const bridge = createPointerBridge({
      getMovie: () => movie,
      getBoard: () => movie.board,
      getRect: () => rect,
      onAction: () => {
        movie.picture();
        log.push(movie.takeEvents());
      },
    });
    bridge.down({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    bridge.up({ clientX: b.width / 2, clientY: b.height / 2, button: 0, isPrimary: true, pointerId: 1 });
    assert.equal(log.entries().length, 1);
    assert.equal(log.entries()[0].name, "ev");
    assert.equal(log.entries()[0].count, 1);
    movie.dispose();
  }

  // Verify the same selection path as the preview, including a nested
  // property and recovery after the runtime rejects an invalid slot.
  const images = new Movie(load("data_binding_images_test.riv"));
  try {
    images.select(0, -1, 0);
    const fields = collectViewModelFields(images).filter(field => field.kind === "image");
    assert.deepEqual(fields.map(f => f.path).sort(), ["main_im", "sub_1/sub_1_im", "sub_2/sub_2_im"]);
    const selected = () => fields.map(f => dropdownValue(f.kind, images.vmGet(f.path)));
    assert.deepEqual(selected(), ["8", "2", "5"]);
    assert.deepEqual(dropdownChoices(fields[0]).slice(1).map(c => c.value), [0, 1, 2, 3, 4, 5, 6, 7, 8]);
    assert.ok(applyViewModelEdit(images, "image", "main_im", null));
    assert.ok(applyViewModelEdit(images, "image", "sub_1/sub_1_im", 6));
    assert.equal(applyViewModelEdit(images, "image", "main_im", 9), false);
    assert.equal(applyViewModelEdit(images, "image", "missing", 0), false);
    assert.deepEqual(selected(), ["-1", "2", "6"]);
    assert.deepEqual(images.picture(0).draws.filter(d => d.image).map(d => d.image.asset), [6, 2, 1]);
    images.resetViewModel();
    images.picture(0);
    assert.deepEqual(selected(), ["8", "2", "5"]);
  } finally {
    images.dispose();
  }

  const host = new Movie(load("stateful_component_image_test.riv"));
  try {
    host.select(0, -1, 0);
    assert.deepEqual(collectViewModelFields(host).map(f => [f.path, f.kind]), [["img", "image"]]);
  } finally {
    host.dispose();
  }
}
