import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Movie } from "../web/runtime.mjs";
import {
  EventLog,
  applyViewModelEdit,
  argbToHexAndAlpha,
  clientToBoard,
  collectViewModelFields,
  createPointerBridge,
  formatDisplayNumber,
  hexAndAlphaToArgb,
  syncTextRunControls,
  wheelToBoardScroll,
} from "../web/preview-logic.mjs";

function example(id) {
  return new Uint8Array(readFileSync(new URL("../examples/" + id + ".riv", import.meta.url)));
}

test("wheel coordinates and units follow the scaled canvas without intercepting zoom", () => {
  const rect = { left: 30, top: 20, width: 1200, height: 1000 };
  const event = { clientX: 630, clientY: 520, deltaX: 0, deltaY: 100, deltaMode: 0 };
  const map = changes => wheelToBoardScroll({ ...event, ...changes }, rect, 500, 500);
  assert.deepEqual(map({}), { x: 250, y: 250, dx: 0, dy: -50 });
  assert.deepEqual(map({ deltaX: 2, deltaY: 3, deltaMode: 1 }), { x: 250, y: 250, dx: -16, dy: -24 });
  assert.deepEqual(map({ deltaY: 1, deltaMode: 2 }), { x: 250, y: 250, dx: 0, dy: -500 });
  for (const change of [{ ctrlKey: true }, { clientX: 50 }, { deltaY: 0 }, { deltaX: NaN }, { deltaY: Infinity }]) {
    assert.equal(map(change), null);
  }
});

test("ARGB color conversion preserves byte order and alpha channel", () => {
  assert.deepEqual(argbToHexAndAlpha(0xff00ff00), { hex: "#00ff00", alpha: 255 });
  assert.deepEqual(argbToHexAndAlpha(0x80123456), { hex: "#123456", alpha: 128 });
  assert.deepEqual(argbToHexAndAlpha(0x00abcdef), { hex: "#abcdef", alpha: 0 });
  assert.equal(hexAndAlphaToArgb("#00ff00", 255), 0xff00ff00);
  assert.equal(hexAndAlphaToArgb("#123456", 128), 0x80123456);
  assert.equal(hexAndAlphaToArgb("#abcdef", 0), 0x00abcdef);
  // Clamping and shorthand safety
  assert.equal(hexAndAlphaToArgb("#0f8", 300), 0xff00ff88);
  assert.equal(hexAndAlphaToArgb("invalid", -10), 0x00000000);
});

test("clientToBoard handles scaling, horizontal/vertical letterbox and zero-sized bounds", () => {
  // 100x50 board inside 400x100 rect -> scale=2, drawn 200x100 centered at x=[100, 300]
  const rectH = { left: 10, top: 20, width: 400, height: 100 };
  const centerH = clientToBoard(210, 70, rectH, 100, 50);
  assert.equal(centerH.inside, true);
  assert.ok(Math.abs(centerH.x - 50) < 1e-6);
  assert.ok(Math.abs(centerH.y - 25) < 1e-6);
  const leftMargin = clientToBoard(50, 70, rectH, 100, 50);
  assert.equal(leftMargin.inside, false);
  assert.ok(leftMargin.x < 0);

  // 100x50 board inside 200x300 rect -> scale=2, drawn 200x100 centered at y=[100, 200]
  const rectV = { left: 0, top: 0, width: 200, height: 300 };
  const topLeftV = clientToBoard(0, 100, rectV, 100, 50);
  assert.equal(topLeftV.inside, true);
  assert.ok(Math.abs(topLeftV.x) < 1e-6);
  assert.ok(Math.abs(topLeftV.y) < 1e-6);
  const aboveV = clientToBoard(100, 50, rectV, 100, 50);
  assert.equal(aboveV.inside, false);
  assert.ok(aboveV.y < 0);

  // Zero-sized board or rect returns null without NaN/div0
  assert.equal(clientToBoard(10, 10, rectH, 0, 0), null);
  assert.equal(clientToBoard(10, 10, { left: 0, top: 0, width: 0, height: 100 }, 100, 50), null);
});

test("createPointerBridge drives signal and airship clicks exactly once and handles exit/cancel cleanly", () => {
  // Airship: boolean toggle input 0 must flip 0 -> 1 on a single click (never double-flip back to 0)
  {
    const movie = new Movie(example("airship"));
    movie.select(0, -1, 0);
    movie.picture(0);
    assert.deepEqual(movie.picture().inputs, [0]);
    const rect = { left: 0, top: 0, width: 960, height: 600 };
    let changes = 0;
    let captured = null;
    let released = null;
    const bridge = createPointerBridge({
      getMovie: () => movie,
      getBoard: () => movie.board,
      getRect: () => rect,
      capture: (id) => { captured = id; },
      release: (id) => { released = id; },
      onAction: () => { changes++; },
    });

    bridge.move({ clientX: 480, clientY: 300, isPrimary: true, pointerId: 1 });
    bridge.down({ clientX: 480, clientY: 300, button: 0, isPrimary: true, pointerId: 1 });
    assert.equal(captured, 1);
    bridge.up({ clientX: 480, clientY: 300, button: 0, isPrimary: true, pointerId: 1 });
    assert.equal(released, 1);
    assert.equal(changes, 1);
    assert.deepEqual(movie.picture().inputs, [1], "Single click must flip airship input exactly once");

    // Cancel after down must not trigger click
    bridge.down({ clientX: 480, clientY: 300, button: 0, isPrimary: true, pointerId: 2 });
    bridge.cancel({ pointerId: 2 });
    assert.deepEqual(movie.picture().inputs, [1], "Cancelled pointer must not fire click");

    // Move outside letterbox area triggers exit cleanly without throwing
    bridge.move({ clientX: -50, clientY: 300, isPrimary: true, pointerId: 1 });
    bridge.leave();
    movie.dispose();
  }

  // Signal: trigger input fires once on click
  {
    const movie = new Movie(example("signal"));
    movie.select(0, -1, 0);
    const startPic = movie.picture(0);
    const rect = { left: 0, top: 0, width: 960, height: 600 };
    let fired = 0;
    const bridge = createPointerBridge({
      getMovie: () => movie,
      getBoard: () => movie.board,
      getRect: () => rect,
      onAction: () => { fired++; },
    });
    bridge.down({ clientX: 480, clientY: 300, button: 0, isPrimary: true, pointerId: 1 });
    bridge.up({ clientX: 480, clientY: 300, button: 0, isPrimary: true, pointerId: 1 });
    assert.equal(fired, 1);
    const afterPic = movie.picture(0.2);
    assert.notDeepEqual(afterPic.draws, startPic.draws);
    movie.dispose();
  }
});

test("collectViewModelFields skips unsupported kinds, stays bounded on deep/cyclic trees and returns empty for koi.riv", () => {
  const koi = new Movie(example("koi"));
  koi.select(0, -1, 0);
  assert.deepEqual(collectViewModelFields(koi), []);
  koi.dispose();

  // Synthetic boundedness + enum + unsupported kind filtering check
  const calls = [];
  const fakeMovie = {
    info: {
      view_models: [
        {
          name: "Root",
          properties: [
            { name: "mode", kind: "enum", enum_values: ["Idle", "Run"], ref_view_model: -1 },
            { name: "child", kind: "viewModel", enum_values: [], ref_view_model: 0 },
            { name: "img", kind: "asset", enum_values: [], ref_view_model: -1 },
            { name: "tint", kind: "color", enum_values: [], ref_view_model: -1 },
          ],
        },
      ],
    },
    board: { view_model_id: 0 },
    vmProperties(path = "") {
      calls.push(path);
      return [
        { name: "mode", kind: "enum", value: { kind: "enum", enum_index: 1, enum_value: "Run" } },
        { name: "img", kind: "asset", value: { kind: "asset" } },
        { name: "tint", kind: "color", value: { kind: "color", color: 0x80ff00aa } },
        { name: "child", kind: "viewModel", value: { kind: "viewModel" } },
      ];
    },
    vmSetEnum(path, idx) { this.last = ["enum", path, idx]; },
    vmSetColor(path, argb) { this.last = ["color", path, argb]; },
  };
  const fields = collectViewModelFields(fakeMovie, { maxDepth: 2, maxFields: 10 });
  assert.ok(fields.length > 0 && fields.length <= 10);
  assert.ok(!fields.some((f) => f.kind === "asset"), "Unknown/unsupported kind must not emit editable control");
  const modeField = fields.find((f) => f.path === "mode");
  assert.deepEqual(modeField.enumValues, ["Idle", "Run"]);
  assert.equal(applyViewModelEdit(fakeMovie, "enum", "mode", 0), true);
  assert.deepEqual(fakeMovie.last, ["enum", "mode", 0]);
  assert.equal(applyViewModelEdit(fakeMovie, "color", "tint", 0x80112233), true);
  assert.deepEqual(fakeMovie.last, ["color", "tint", 0x80112233]);
});

test("EventLog deduplicates consecutive events, caps length, clears cleanly and formats OpenURL/audio safely as plain text", () => {
  const log = new EventLog({ limit: 3 });
  assert.equal(log.entries().length, 0);

  log.push([
    { id: 1, name: "<img onerror=alert(1)>", kind: "general", url: "", asset_id: -1, source_path: "", properties: [{ name: "score", kind: "number", number: 42 }] },
    { id: 1, name: "<img onerror=alert(1)>", kind: "general", url: "", asset_id: -1, source_path: "", properties: [{ name: "score", kind: "number", number: 42 }] },
  ]);
  assert.equal(log.entries().length, 1);
  assert.equal(log.entries()[0].count, 2);
  assert.ok(log.entries()[0].detail.includes("score=42"));

  log.push([
    { id: 2, name: "Link", kind: "open_url", url: "javascript:alert(1)", asset_id: -1, source_path: "CardA", properties: [] },
    { id: 3, name: "Beep", kind: "audio", url: "", asset_id: 7, source_path: "", properties: [] },
    { id: 4, name: "Done", kind: "general", url: "", asset_id: -1, source_path: "", properties: [] },
  ]);
  const entries = log.entries();
  assert.equal(entries.length, 3, "EventLog must enforce max length cap");
  assert.equal(entries[0].name, "Done");
  assert.equal(entries[1].badge, "音频");
  assert.ok(entries[1].detail.includes("#7"));
  assert.equal(entries[2].badge, "链接");
  assert.equal(entries[2].detail, "javascript:alert(1)");

  log.clear();
  assert.equal(log.entries().length, 0);
});

test("uneditable view-model branches cannot exhaust the inspector's traversal budget", () => {
  let inspected = 0;
  const children = Array.from({ length: 5 }, (_, i) => ({ name: "child" + i, kind: "viewModel" }));
  const movie = {
    vmProperties() {
      inspected++;
      return [...children, { name: "image", kind: "asset" }];
    },
  };
  assert.deepEqual(collectViewModelFields(movie), []);
  assert.ok(inspected <= 64, "expanded " + inspected + " nested models");
});

test("formatDisplayNumber shows shortest float32 round-trip while preserving full double precision", () => {
  // float32-quantized values from .riv files
  for (const n of [1.1, 0.1, 0.2, -0.3, 12.34, 0.005, 1 / 3, 100, 0]) {
    const f32 = Math.fround(n);
    const formatted = formatDisplayNumber(f32);
    assert.equal(Math.fround(Number(formatted)), f32, `round-trip failed for ${n}`);
  }
  assert.equal(formatDisplayNumber(Math.fround(1.1)), "1.1");
  assert.equal(formatDisplayNumber(Math.fround(0.1)), "0.1");
  assert.equal(formatDisplayNumber(Math.fround(-0.3)), "-0.3");
  assert.equal(formatDisplayNumber(-0), "0");

  // User-entered double precision values that are not float32 must keep full precision
  assert.equal(formatDisplayNumber(1.123456789012), "1.123456789012");
  assert.equal(formatDisplayNumber(3.141592653589793), "3.141592653589793");
  assert.equal(formatDisplayNumber(0.000123456789), "0.000123456789");
});

test("syncTextRunControls leaves the focused (or IME-composing) input alone and does not rewrite unchanged text", () => {
  // Mimics <input type="text">: the browser drops line breaks when a value is assigned.
  function makeInput(initial) {
    let raw = initial;
    let writes = 0;
    return {
      get writes() { return writes; },
      get value() { return raw; },
      set value(v) {
        writes++;
        raw = String(v).replace(/[\r\n]/g, "");
      },
    };
  }
  const editing = makeInput("ni'hao"); // focused, mid-composition
  const multiline = makeInput("authored");
  const bound = makeInput("unbound");
  const stale = makeInput("old");
  const controls = [
    { id: 1, control: editing, text: "" },
    { id: 2, control: multiline, text: "authored" },
    { id: 3, control: bound, text: "unbound" },
    { id: 4, control: stale, text: "old" },
  ];
  const texts = ["bound text", "line1\nline2", "bound text", null];

  syncTextRunControls(controls, texts, editing);
  assert.equal(editing.value, "ni'hao", "Focused input must not be overwritten");
  assert.equal(editing.writes, 0);
  assert.equal(multiline.value, "line1line2");
  assert.equal(bound.value, "bound text");
  assert.equal(stale.value, "old", "Unknown runs (null) must be skipped");

  // Same values again: nothing is written, so caret/scroll never reset.
  syncTextRunControls(controls, texts, editing);
  assert.equal(multiline.writes, 1);
  assert.equal(bound.writes, 1);

  // A line-broken run keeps its real text; nothing writes the sanitized value back.
  assert.equal(controls[1].text, "line1\nline2");

  // After blur the input catches up with the current run text.
  syncTextRunControls(controls, ["bound text", "line1\nline2", "", null], null);
  assert.equal(editing.value, "bound text");
  assert.equal(bound.value, "");
  assert.equal(bound.writes, 2);
});
