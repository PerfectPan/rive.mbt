import test from "node:test";
import assert from "node:assert/strict";
import { packPage, unpackPage } from "../app/lab/reproduction.mjs";
import { highlight } from "../app/lab/pixels.mjs";
import { createBackend, replay } from "../packages/lab/session.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";

test("an offline report preserves its trace and bytes and treats all input as data", async () => {
  const program = 'console.log("$&")';
  const name = '</script><b>$&</b>天色';
  const asset = { id: "local", bytes: skyBytes(), name };
  const runtime = "moonbit", pair = true;
  const engine = await createBackend(runtime, asset.bytes);
  const trace = { version: 1, sha256: engine.sha256, steps: [
    { op: "set", path: "mode", kind: "enum", value: "Night" }, { op: "advance", seconds: 0 },
  ], watch: [{ path: "mode", kind: "enum" }] };
  const page = packPage('<script id="recording">null</script><script>/* SCRIPT */</script>',
    program, { asset, runtime, pair, trace });
  assert.equal(page.match(/<\/script>/gi).length, 2);
  assert.ok(page.endsWith("<script>" + program + "</script>"));
  const raw = JSON.parse(page.slice(page.indexOf(">") + 1, page.indexOf("</script>")));
  const state = unpackPage(raw, []);
  assert.equal(state.item.name, name);
  assert.deepEqual(state.item.bytes, asset.bytes);
  const s = await replay(await createBackend(state.runtime, state.item.bytes), state.log);
  try { assert.equal(s.driver.read().values.mode, "Night"); }
  finally { s.dispose(); }
  assert.throws(() => unpackPage({ ...raw, trace: { ...trace, sha256: undefined } }, []), /摘要/);
  assert.throws(() => unpackPage({ ...raw, runtime: "other" }, []));
});

test("the pixel inspector includes alpha and uses a strict greater-than-eight threshold", () => {
  const frame = new Uint8ClampedArray(12);
  const changed = new Uint8ClampedArray([8,0,0,0, 0,0,0,9, 0,255,0,0]);
  const result = new Uint8ClampedArray(12);
  assert.deepEqual(highlight(frame, changed, result), { changed: 2, max: 255 });
  assert.equal(result[0], result[1]);
  assert.deepEqual([...result.slice(4, 8)], [255,82,29,255]);
  assert.deepEqual([...result.slice(8)], [255,82,29,255]);
  assert.deepEqual([...frame], Array(12).fill(0));
});

test("playback batches untimed operations but observes explicit time and a frame work limit", async () => {
  const { dueSteps } = await import("../app/lab/timeline.mjs");
  const zero = { op: "advance", seconds: 0 };
  const entries = [...Array(120).fill(zero), { op: "advance", seconds: .125 }, { op: "observe" }];
  const first = dueSteps(entries, 0, .0625);
  assert.equal(first.batch.length, 120);
  assert.equal(first.remaining, .0625);
  assert.deepEqual(dueSteps(entries, 120, first.remaining + .0625), { batch: entries.slice(120), remaining: 0 });
  assert.equal(dueSteps(Array(2048).fill(zero), 0, 0).batch.length, 128);
});

test("Ordinary wheel and touch pan add zero trace steps", async () => {
  const { connect } = await import("../app/lab/input-events.mjs");
  const actions = [];
  const surface = {
    getBoundingClientRect: () => ({ width: 500, height: 250, left: 5, top: 25 }),
    setPointerCapture() {}, releasePointerCapture() {},
  };
  const driver = {
    width: 100, height: 100,
    capabilities: ["pointerDown", "pointerExit", "scroll", "key"],
  };
  connect(surface, driver, steps => { actions.push(...steps); return true; }, () => true);
  let prevented = 0;
  const wheel = {
    clientX: 255, clientY: 150, deltaX: 0, deltaY: 100, deltaMode: 0,
    altKey: false, ctrlKey: false, preventDefault() { prevented++; },
  };
  surface.onwheel(wheel);
  assert.equal(actions.length, 0);
  assert.equal(prevented, 0);
  surface.onwheel({ ...wheel, altKey: true });
  assert.equal(prevented, 1);
  assert.deepEqual(actions.map(s => s.op), ["scroll", "advance"]);
  actions.length = 0;
  surface.onwheel({ ...wheel, altKey: true, metaKey: true });
  surface.onwheel({ ...wheel, altKey: true, ctrlKey: true });
  assert.equal(actions.length, 0);
  assert.equal(prevented, 1);
  const touch = { pointerId: 7, pointerType: "touch", isPrimary: true, button: 0, clientX: 255, clientY: 150 };
  surface.onpointerdown(touch);
  surface.onpointermove({ ...touch, clientX: 300, clientY: 220 });
  surface.onpointercancel({ ...touch, clientX: 300, clientY: 220 });
  assert.equal(actions.length, 0);
  // A fast vertical movement released without a move is still a pan.
  surface.onpointerdown({ ...touch, clientX: 155, clientY: 80 });
  surface.onpointerup({ ...touch, clientX: 151, clientY: 130 });
  assert.equal(actions.length, 0);
  // A secondary finger must not clear or cancel the primary touch state.
  surface.onpointerdown(touch);
  surface.onpointerdown({ ...touch, pointerId: 8, isPrimary: false });
  surface.onpointercancel({ ...touch, pointerId: 8, isPrimary: false });
  surface.onpointerup(touch);
  assert.deepEqual(actions.map(s => s.op), ["pointerDown", "advance", "pointerUp", "advance"]);
  actions.length = 0;
  surface.onpointerdown(touch);
  surface.onpointermove({ ...touch, clientX: 315, clientY: 151 });
  surface.onpointermove({ ...touch, clientX: 325, clientY: 151 });
  surface.onpointerup({ ...touch, clientX: 325, clientY: 151 });
  assert.deepEqual(actions.map(s => s.op), ["pointerDown", "advance", "pointerMove", "pointerMove", "pointerUp", "advance"]);
});

test("the Lab input bridge opts into non-primary buttons without changing primary defaults", async () => {
  const { connect } = await import("../app/lab/input-events.mjs");
  const pointer = button => {
    const event = {
      pointerId: 1, pointerType: "mouse", isPrimary: true, button,
      clientX: 50, clientY: 50, prevented: 0,
    };
    event.preventDefault = () => { event.prevented++; };
    return event;
  };
  const setup = buttonMask => {
    const actions = [], menus = [];
    const surface = {
      getBoundingClientRect: () => ({ width: 100, height: 100, left: 0, top: 0 }),
      setPointerCapture() {}, releasePointerCapture() {},
      addEventListener(type, fn) { if (type === "contextmenu") menus.push(fn); },
    };
    const driver = {
      width: 100, height: 100, capabilities: ["pointerDown", "pointerExit"],
      ...(buttonMask === undefined ? {} : { buttonMask }),
    };
    connect(surface, driver, steps => { actions.push(...steps); return true; }, () => true);
    const trace = () => actions.filter(step => step.op.startsWith("pointer"))
      .map(step => [step.op, step.button]);
    const fire = (kind, event) => (kind === "down" ? surface.onpointerdown : surface.onpointerup)(event);
    return { surface, actions, menus, trace, fire };
  };
  const optIn = setup(7);
  assert.equal(optIn.menus.length, 1);
  for (const [dom, rive, suppressed] of [[0, 0, false], [2, 1, true], [1, 2, true]]) {
    optIn.actions.length = 0;
    const down = pointer(dom), up = pointer(dom);
    optIn.fire("down", down);
    optIn.fire("up", up);
    assert.equal(down.prevented, suppressed ? 1 : 0);
    assert.equal(up.prevented, suppressed ? 1 : 0);
    assert.deepEqual(optIn.trace(), [["pointerDown", rive], ["pointerUp", rive]]);
  }
  const menu = pointer(2), primaryMenu = pointer(0);
  optIn.menus[0](menu);
  optIn.menus[0](primaryMenu);
  assert.equal(menu.prevented, 1);
  assert.equal(primaryMenu.prevented, 0);
  optIn.actions.length = 0;
  const touch = { pointerId: 7, pointerType: "touch", isPrimary: true, button: 0, clientX: 50, clientY: 50 };
  optIn.surface.onpointerdown(touch);
  optIn.surface.onpointermove({ ...touch, clientY: 140 });
  optIn.surface.onpointercancel({ ...touch, clientY: 140 });
  assert.deepEqual(optIn.trace(), []);
  optIn.surface.onpointerdown(touch);
  optIn.surface.onpointerup(touch);
  assert.deepEqual(optIn.trace(), [["pointerDown", 0], ["pointerUp", 0]]);

  const defaults = setup(undefined);
  assert.equal(defaults.menus.length, 0);
  for (const button of [2, 1]) {
    const down = pointer(button), up = pointer(button);
    defaults.fire("down", down);
    defaults.fire("up", up);
    assert.equal(down.prevented, 0);
    assert.equal(up.prevented, 0);
  }
  assert.equal(defaults.actions.length, 0);
  const down = pointer(0), up = pointer(0);
  defaults.fire("down", down);
  defaults.fire("up", up);
  assert.equal(down.prevented, 0);
  assert.equal(up.prevented, 0);
  assert.deepEqual(defaults.trace(), [["pointerDown", 0], ["pointerUp", 0]]);
});

test("the stage records hover, exit, captured drag and physical keys only in the active frame", async () => {
  const { connect } = await import("../app/lab/input-events.mjs");
  const actions = [];
  const surface = {
    getBoundingClientRect: () => ({ width: 500, height: 250, left: 5, top: 25 }),
    setPointerCapture() {}, releasePointerCapture() {},
  };
  const driver = { width: 100, height: 100, capabilities: ["pointerDown", "pointerExit", "key"] };
  let hover = true;
  connect(surface, driver, steps => { actions.push(...steps); return true; }, () => hover);
  const e = { pointerId: 5, clientX: 255, clientY: 150, isPrimary: true, button: 0 };
  surface.onpointermove(e);
  assert.deepEqual(actions, [{ op: "pointerMove", x: 50, y: 50 }]);
  surface.onpointerleave();
  surface.onpointerleave();
  assert.deepEqual(actions.map(s => s.op), ["pointerMove", "pointerExit", "advance"]);
  actions.length = 0;
  hover = false;
  surface.onpointermove(e);
  surface.onpointerdown(e);
  surface.onpointermove({ ...e, clientX: 5 });
  surface.onpointerup(e);
  surface.onlostpointercapture(e);
  assert.deepEqual(actions.map(s => s.op), ["pointerDown", "advance", "pointerMove", "pointerUp", "advance"]);
  actions.length = 0;
  for (const key of ["Tab", "F5"]) surface.onkeydown({ type: "keydown", key, code: key });
  let prevented = 0;
  const key = { code: "Backspace", key: "Backspace", shiftKey: true, preventDefault() { prevented++; } };
  surface.onkeydown({ type: "keydown", ...key });
  surface.onkeyup({ type: "keyup", ...key });
  assert.equal(prevented, 2);
  assert.deepEqual(actions.filter(x => x.op === "key").map(x => [x.key, x.modifiers, x.down]), [[259, 1, true], [259, 1, false]]);
});

test("the built replay opens the same trace as the CLI without a server or a previous session", async () => {
  const { readFileSync } = await import("node:fs");
  const file = name => readFileSync(new URL("../_build/lab/" + name, import.meta.url), "utf8");
  const read = html => JSON.parse(html.match(/<script type="application\/json" id="recording">([^<]+)<\/script>/)[1]);
  const lab = file("index.html"), report = file("pulse-replay.html");
  const styles = file("../lab-ui.css");
  assert.equal(read(lab), null);
  // Why: missing component classes still produce a valid Tailwind stylesheet.
  assert.match(styles, /position:\s*sticky/, "Lab header");
  assert.match(styles, /@keyframes offer-download\b/, "MoonBit compiler controls");
  assert.match(styles, /@keyframes mark-step\b/, "MoonBit timeline controls");
  assert.ok(styles.includes(".rv-picker-menu"), "shared picker");
  assert.match(styles, /\.rv-picker-option[^{]*:hover\s*\{[^}]*background/, "option hover");
  assert.match(styles, /html:has\(dialog:modal\)\s*\{[^}]*overflow:\s*hidden/, "modal scroll lock");
  assert.match(styles, /\.dialog-heading\s*\{[^}]*position:\s*sticky/, "reachable dialog close button");
  for (const page of [lab, report]) {
    assert.ok(page.includes(`<style>${styles}</style>`), "inline the compiled stylesheet in each offline page");
    assert.equal(page.match(/<\/script>/gi).length, 2);
    assert.doesNotMatch(page, /<script\s[^>]*src=/i);
    assert.ok(page.includes("Copyright (c) Fabian Hiller"));
    assert.ok(page.includes("Copyright (c) 2020-2021 Rive"));
  }
  const { pulseBytes } = await import("../tools/artboards/pulse.mjs");
  const item = { id: "pulse", bytes: pulseBytes() };
  const { log, pair } = unpackPage(read(report), [item]);
  assert.equal(pair, true);
  assert.deepEqual(log, JSON.parse(file("pulse.json")));
  const instance = await replay(await createBackend("moonbit", item.bytes), log);
  try {
    assert.deepEqual(instance.trace(), log);
    assert.ok(Object.hasOwn(instance.driver.read().values, "lastPressed"));
  } finally { instance.dispose(); }
});

test("Lab auto playback ignores missing or invalid default machines", async () => {
  const { playbackFor } = await import("../app/lab/timeline.mjs");
  const board = (machines, timelines, default_machine = -1) => ({
    default_machine, machines: Array(machines), timelines: Array(timelines),
  });
  assert.deepEqual(playbackFor(board(0, 1, 0)), { machine: -1, clip: 0 });
  assert.deepEqual(playbackFor(board(0, 0, 0)), { machine: -1, clip: -1 });
  assert.deepEqual(playbackFor(board(3, 1, 2)), { machine: 2, clip: -1 });
  assert.deepEqual(playbackFor(board(2, 3, 5)), { machine: 0, clip: -1 });
  assert.deepEqual(playbackFor(board(2, 3)), { machine: 0, clip: -1 });
  assert.deepEqual(playbackFor(board(0, 2, 3)), { machine: -1, clip: 0 });
});
