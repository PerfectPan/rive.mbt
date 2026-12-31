import assert from "node:assert/strict";
import test from "node:test";
import { mountControls } from "../app/lab/controls.mjs";
import { createBackend, replay } from "../packages/lab/session.mjs";
import { assetDigest } from "../packages/lab/trace.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { labDOM, flush } from "./fixtures/lab-dom.mjs";
import { inputControls, mountInspectorRuntime, showValues } from "../app/lab/inputs.mjs";
import { hint, installAnalysis } from "../app/lab/analysis.mjs";
import { renderLab } from "../app/lab/ui/_build/js/release/build/lab.js";
import { load } from "./upstream/snapshot.mjs";

const panel = t => labDOM(t, '<div id="controls"></div>').getElementById("controls");
const buttons = root => Array.from(root.querySelectorAll("button"));

// LinkeDOM has no focus model; emulate the native activeElement and move blur.
function focus(button) {
  button.focus = () => { button.ownerDocument.activeElement = button; };
  button.focus();
}

test("named controls select a sky and a nested tab in either runtime with one recorded action", async t => {
  const official = await nodeOfficial();
  const root = panel(t);
  for (const runtime of ["moonbit", "official"]) {
    for (const [bytes, path, labels, start] of [
      [skyBytes(), "mode", ["Dawn", "Day", "Night"], "Dawn"],
      [load("semantic/tabtest.riv"), "enumProperty", ["Child", "Parent", "All"], "All"],
    ]) {
      const backend = await createBackend(runtime, bytes, { official });
      const session = await replay(backend, { version: 1, watch: [{ path, kind: "enum" }], steps: [] });
      t.after(session.dispose);
      const controls = mountControls(root, steps => {
        for (const step of steps) session.record(step);
        controls.update(session.driver.read());
      });
      controls.update(session.driver.read());
      await flush();
      assert.deepEqual(buttons(root).map(b => b.textContent), labels);
      assert.ok(buttons(root).every(b => b.localName === "button" && b.getAttribute("type") === "button"));
      const selected = () => buttons(root).filter(b => b.getAttribute("aria-pressed") === "true").map(b => b.textContent);
      assert.deepEqual(selected(), [start]);
      const button = buttons(root)[1];
      focus(button);
      button.click();
      await flush();
      assert.deepEqual(session.trace().steps, [
        { op: "act", action: "tap", target: { role: 12, label: labels[1] } },
        { op: "advance", seconds: 0 },
      ]);
      assert.equal(session.driver.read().values[path], labels[1]);
      assert.deepEqual(selected(), [labels[1]]);
      assert.equal(root.ownerDocument.activeElement, button);
      controls.dispose();
      await flush();
    }
  }
});

test("controls keep focus through a reorder and resolve duplicate labels against the latest snapshot", async t => {
  const root = panel(t), sent = [];
  const controls = mountControls(root, steps => sent.push(steps));
  const first = { key: "a", parentKey: null, label: "量", role: 5, actions: ["increase", "decrease"] };
  const second = { ...first, key: "b" };
  controls.update({ nodes: [first, second] });
  await flush();
  const plus = buttons(root).find(b => b.dataset.action === "increase");
  focus(plus);
  controls.update({ nodes: [second, first] });
  root.ownerDocument.activeElement = root.ownerDocument.body;
  await flush();
  assert.equal(buttons(root)[2], plus);
  assert.equal(root.ownerDocument.activeElement, plus);
  plus.click();
  assert.deepEqual(sent[0][0], {
    op: "act", action: "increase", target: { role: 5, label: "量", ancestors: [], occurrence: 1 },
  });
  const renamed = { ...first, label: "<em>声音</em>", actions: ["decrease"] };
  controls.update({ nodes: [renamed] });
  await flush();
  plus.click();
  const [minus] = buttons(root);
  assert.match(minus.textContent, /减少/);
  assert.ok(minus.textContent.includes(renamed.label));
  minus.click();
  assert.deepEqual(sent[1][0], { op: "act", action: "decrease", target: { role: 5, label: renamed.label } });
  controls.update({ nodes: [{ ...renamed, key: "replacement" }] });
  await flush();
  minus.click();
  const replacement = buttons(root)[0];
  controls.dispose();
  await flush();
  replacement.click();
  assert.equal(sent.length, 2);
  assert.equal(root.children.length, 0);
});

test("hidden, disabled and unsupported nodes cannot dispatch, and an empty panel can recover", async t => {
  const root = panel(t), sent = [];
  const controls = mountControls(root, steps => sent.push(steps));
  const button = { key: "x", parentKey: null, label: "菜单", role: 1, actions: null, traitFlags: 33 };
  controls.update({ nodes: [] });
  await flush();
  assert.ok(root.querySelector("p.semantic-empty"));
  controls.update({ nodes: [
    { ...button, key: "unknown", role: 99 },
    { ...button, key: "list", role: 11, traitFlags: 0 },
    { ...button, key: "tab", role: 12, traitFlags: 0 },
    { ...button, key: "hidden", stateFlags: 256 },
    { ...button, key: "missing", actions: [] },
    { ...button, key: "other", actions: ["drag"] },
  ] });
  await flush();
  assert.ok(root.querySelector("p.semantic-empty"));
  controls.update({ nodes: [{ ...button, stateFlags: 65 }] });
  await flush();
  const [menu] = buttons(root);
  assert.equal(menu.getAttribute("aria-expanded"), "true");
  assert.equal(menu.disabled, true);
  menu.click();
  assert.equal(sent.length, 0);
  controls.update({ nodes: [button] });
  await flush();
  assert.equal(menu.getAttribute("aria-expanded"), "false");
  assert.equal(menu.disabled, false);
  controls.update({ nodes: [{ ...button, stateFlags: 65, traitFlags: 0 }] });
  await flush();
  assert.equal(menu.getAttribute("aria-expanded"), null);
  assert.equal(menu.disabled, false);
  menu.click();
  assert.equal(sent.length, 1);
  controls.update({ nodes: [] });
  await flush();
  menu.click();
  assert.equal(sent.length, 1);
  assert.ok(root.querySelector("p.semantic-empty"));
});

test("a focusable list row with no tap exposes a focus operation only", async t => {
  const root = panel(t), sent = [];
  const controls = mountControls(root, batch => sent.push(batch));
  const row = { key: "row", parentKey: null, role: 11, label: "Item", actions: [], stateFlags: 0, traitFlags: 64 };
  for (const actions of [null, []]) {
    controls.update({ nodes: [{ ...row, actions }] });
    await flush();
    assert.equal(buttons(root).length, 1);
    assert.equal(buttons(root)[0].textContent, "聚焦 Item");
    buttons(root)[0].click();
    assert.deepEqual(sent.at(-1), [
      { op: "focus", target: { label: "Item", role: 11 } }, { op: "advance", seconds: 0 },
    ]);
  }
  controls.dispose();
  await flush();
});

test("frame and runtime updates preserve numeric drafts; change dispatches once and blur restores the current frame", async t => {
  const document = labDOM(t, renderLab());
  const sent = [];
  const first = { values: {}, nodes: [], inputs: [3], events: [], focus: null };
  const driver = { read: () => first, inputs: [{ name: "<speed>", kind: "number" }], capabilities: [] };
  const presentRuntime = mountInspectorRuntime();
  assert.equal(inputControls(driver, steps => sent.push(steps)), 1);
  showValues(driver, first);
  await flush();
  const field = document.querySelector("#inputs input");
  assert.equal(field.value, "3");
  focus(field);
  field.value = "6.25";
  first.inputs = [8];
  showValues(driver, first);
  presentRuntime("aot", "检查", "42 B");
  await flush();
  assert.equal(field.value, "6.25");
  assert.equal(document.activeElement, document.querySelector("#inputs input"));
  assert.equal(document.querySelector("#readouts b").textContent, "8");
  assert.equal(document.querySelector("#moduleSize").textContent, "42 B");
  assert.equal(document.querySelector('[data-engine="aot"]').getAttribute("aria-pressed"), "true");
  Object.defineProperty(field, "valueAsNumber", { get() { return Number(this.value); } });
  field.dispatchEvent(new document.defaultView.Event("change", { bubbles: true }));
  assert.deepEqual(sent, [[{ op: "input", index: 0, value: 6.25 }, { op: "advance", seconds: 0 }]]);
  document.activeElement = document.body;
  field.dispatchEvent(new document.defaultView.Event("focusout", { bubbles: true }));
  assert.equal(field.value, "8");
});

test("compiled watched Boolean renders a separate switch and logs typed set plus zero advance", async t => {
  const bytes = load("scripted_boolean.riv");
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const sha256 = await assetDigest(bytes);
  const backend = await createBackend("aot", bytes, { compiled: { module, sha256 } });
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "BoolProp", kind: "boolean" }], steps: [],
  };
  const session = await replay(backend, trace);
  t.after(session.dispose);
  const document = labDOM(t, renderLab());
  const root = document.getElementById("inputs");
  const sent = [];
  const driver = session.driver;
  const send = steps => {
    sent.push(steps);
    for (const step of steps) session.record(step);
    showValues(driver, driver.read());
  };
  assert.equal(inputControls(driver, send), 1);
  showValues(driver, driver.read());
  await flush();
  const button = root.querySelector('button[data-boolean-path="BoolProp"]');
  assert.ok(button, "watched Boolean switch");
  assert.equal(button.textContent, "切换 BoolProp");
  assert.equal(button.getAttribute("aria-pressed"), "false");
  assert.equal(button.hasAttribute("data-input"), false, "VM property stays separate from machine slots");
  assert.equal(root.querySelectorAll("button[data-boolean-path]").length, 1);
  focus(button);
  button.click();
  await flush();
  assert.deepEqual(sent, [[
    { op: "set", kind: "boolean", path: "BoolProp", value: true },
    { op: "advance", seconds: 0 },
  ]]);
  assert.equal(driver.read().values.BoolProp, true);
  assert.equal(button.getAttribute("aria-pressed"), "true");
  assert.equal(document.activeElement, button);
  button.click();
  await flush();
  assert.equal(driver.read().values.BoolProp, false);
  assert.equal(button.getAttribute("aria-pressed"), "false");
  assert.equal(sent.length, 2);
  assert.deepEqual(sent[1], [
    { op: "set", kind: "boolean", path: "BoolProp", value: false },
    { op: "advance", seconds: 0 },
  ]);
});

test("Boolean switches require an advertised watched path and survive stale remounts", async t => {
  const document = labDOM(t, renderLab());
  const root = document.getElementById("inputs");
  const makeDriver = ({ booleanPaths, values = { on: false } }) => {
    const state = { values: { ...values }, inputs: [2] };
    return {
      inputs: [{ name: "speed", kind: "number" }],
      capabilities: ["set"],
      booleanPaths,
      state,
      read() {
        return {
          values: { ...state.values }, inputs: [...state.inputs],
          nodes: [], events: [], focus: null,
        };
      },
      do(step) {
        if (step.op === "set" && step.kind === "boolean" &&
          this.booleanPaths?.includes(step.path) && typeof step.value === "boolean") {
          state.values[step.path] = step.value;
        } else if (step.op === "input") {
          state.inputs[step.index] = step.value;
        }
      },
    };
  };
  const sent = [];
  let driver = makeDriver({ booleanPaths: undefined });
  const send = steps => {
    sent.push(steps);
    for (const step of steps) driver.do(step);
    showValues(driver, driver.read());
  };
  assert.equal(inputControls(driver, send), 1);
  showValues(driver, driver.read());
  await flush();
  assert.equal(root.querySelector("button[data-boolean-path]"), null,
    "other backends keep no Boolean switch");
  assert.ok(root.querySelector('input[data-slot="0"]'));

  driver = makeDriver({ booleanPaths: ["on"] });
  assert.equal(inputControls(driver, send), 2);
  showValues(driver, driver.read());
  await flush();
  const button = root.querySelector('button[data-boolean-path="on"]');
  assert.ok(button);
  assert.equal(button.hasAttribute("data-input"), false);
  assert.equal(button.getAttribute("aria-pressed"), "false");
  button.click();
  await flush();
  assert.deepEqual(sent, [[
    { op: "set", kind: "boolean", path: "on", value: true },
    { op: "advance", seconds: 0 },
  ]]);
  assert.equal(driver.read().values.on, true);

  driver = makeDriver({ booleanPaths: ["off"], values: { on: true, off: true } });
  assert.equal(inputControls(driver, send), 2);
  button.click();
  assert.equal(sent.length, 1, "stale advertised path is rejected before sending");
  showValues(driver, driver.read());
  await flush();
  const next = root.querySelector('button[data-boolean-path="off"]');
  assert.ok(next);
  assert.equal(next.getAttribute("aria-pressed"), "true");
  assert.equal(root.querySelector('button[data-boolean-path="on"]'), null);
  next.click();
  await flush();
  assert.equal(sent.length, 2);
  assert.deepEqual(sent[1][0], { op: "set", kind: "boolean", path: "off", value: false });

  driver = makeDriver({ booleanPaths: ["off"], values: { off: "pending" } });
  assert.equal(inputControls(driver, send), 1);
  await flush();
  assert.equal(root.querySelector("button[data-boolean-path]"), null,
    "unobserved Boolean properties are hidden");

  const replacement = document.createElement("div");
  replacement.id = "inputs";
  root.replaceWith(replacement);
  driver = makeDriver({ booleanPaths: ["on"] });
  assert.equal(inputControls(driver, send), 2);
  showValues(driver, driver.read());
  await flush();
  const remounted = replacement.querySelector('button[data-boolean-path="on"]');
  assert.ok(remounted);
  remounted.click();
  await flush();
  assert.equal(sent.length, 3);
  assert.deepEqual(sent[2][0], { op: "set", kind: "boolean", path: "on", value: true });
});

test("analysis replays the chosen path or scan point and a replacement hint cancels a pending scan", async t => {
  const official = await nodeOfficial();
  const [core, peer] = await Promise.all([createBackend("moonbit", skyBytes()), createBackend("official", skyBytes(), { official })]);
  const trace = { version: 1, watch: [{ path: "mode", kind: "enum" }], steps: [] };
  const session = await replay(core, trace);
  t.after(session.dispose);
  const document = labDOM(t, renderLab());
  const $ = id => document.getElementById(id);
  const primary = { driver: session.driver, engine: core };
  const loaded = [];
  let blocked, lastTask;
  installAnalysis({ current: () => ({ trace, primary }), engine: name => name === "official" ? blocked ?? peer : core,
    replace: (record, pair) => loaded.push({ record, pair }), task: run => lastTask = run() });
  await $("explore").onclick();
  await flush();
  const edge = $("results").querySelector('button[aria-label^="Dawn → Night"]');
  assert.ok(edge);
  edge.click();
  await flush();
  const followed = await replay(core, loaded[0].record);
  t.after(followed.dispose);
  assert.equal(followed.driver.read().values.mode, "Night");
  await $("sweep").onclick();
  await flush();
  assert.ok($("scanTargetPicker"));
  const start = $("scanStart");
  for (const [field, value] of [[start, "10"], [$("scanEnd"), "14"], [$("scanInterval"), "2"]]) {
    field.value = value;
    Object.defineProperty(field, "valueAsNumber", { get() { return Number(this.value); } });
  }
  buttons($("results")).find(b => b.textContent === "语义点击").click();
  await flush();
  await lastTask;
  await flush();
  assert.equal($("scanStart"), start);
  assert.equal(start.value, "10");
  const point = $("results").querySelector('button[title^="12 ms"]');
  assert.ok(point);
  point.click();
  await flush();
  assert.equal(point.getAttribute("aria-current"), "true");
  assert.equal(loaded[1].pair, true);
  assert.deepEqual(loaded[1].record.steps.slice(0, 2), [
    { op: "advance", seconds: .012 }, { op: "act", target: { role: 12, label: "Dawn" }, action: "tap" },
  ]);
  const delayed = Promise.withResolvers();
  blocked = delayed.promise;
  const pending = $("sweep").onclick();
  await flush();
  assert.equal($("scanStart").value, "1450");
  hint("reef");
  delayed.resolve(peer);
  await pending;
  await flush();
  assert.match($("results").textContent, /投喂/);
  assert.equal($("scanTargetPicker"), null);
  point.click();
  await flush();
  assert.equal(loaded.length, 2);
});

test("a comparison renders the difference as text and loads the reduced trace on both sides", async t => {
  const document = labDOM(t, renderLab());
  const results = document.getElementById("results"), loaded = [];
  const backend = (runtime, mode) => ({ runtime, open: () => ({
    read: () => ({ nodes: [], inputs: [], events: [], focus: null, values: { mode } }), dispose() {},
  }) });
  const primary = { engine: backend("moonbit", "Dawn") };
  const peer = backend("official", "<em>Night</em>");
  const trace = { version: 1, watch: [{ path: "mode", kind: "enum" }], steps: [{ op: "advance", seconds: 0 }] };
  installAnalysis({ current: () => ({ primary, trace }), engine: () => peer,
    replace: (record, pair) => loaded.push({ record, pair }), task: run => run() });
  await document.getElementById("compare").onclick();
  await flush();
  assert.match(results.textContent, /<em>Night<\/em>/);
  assert.equal(results.querySelector("em"), null);
  assert.match(results.textContent, /1 步缩到 0 步/);
  buttons(results).find(b => b.textContent === "载入缩减记录").click();
  await flush();
  assert.equal(loaded.length, 1);
  assert.equal(loaded[0].pair, true);
  assert.deepEqual(loaded[0].record.steps, []);
  assert.deepEqual(loaded[0].record.watch, trace.watch);
});

test("compiled watched color keeps canonical CSS, sends exact uint32 writes and restores drafts", async t => {
  const bytes = load("scripted_color.riv");
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const sha256 = await assetDigest(bytes);
  const backend = await createBackend("aot", bytes, { compiled: { module, sha256 } });
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "colorProp", kind: "color" }], steps: [],
  };
  const session = await replay(backend, trace);
  t.after(session.dispose);
  const document = labDOM(t, renderLab());
  const root = document.getElementById("inputs");
  const sent = [];
  const driver = session.driver;
  const send = steps => {
    sent.push(steps);
    for (const step of steps) session.record(step);
    showValues(driver, driver.read());
  };
  assert.equal(inputControls(driver, send), 1);
  showValues(driver, driver.read());
  await flush();
  const swatch = root.querySelector('input[data-color-swatch="colorProp"]');
  const text = root.querySelector('input[data-color-path="colorProp"]');
  assert.ok(swatch && text);
  assert.equal(swatch.type, "color");
  assert.equal(text.type, "text");
  assert.equal(swatch.value, "#101566");
  assert.equal(text.value, "#101566ff");
  assert.equal(swatch.getAttribute("aria-label"), "colorProp 颜色");
  assert.equal(text.getAttribute("aria-label"), "colorProp 颜色值");
  const row = text.closest('[role="group"]');
  assert.equal(swatch.closest('[role="group"]'), row);
  assert.equal(row.getAttribute("aria-label"), "colorProp");
  assert.equal(row.querySelectorAll("input").length, 2);
  assert.equal(row.querySelector("span").textContent, "colorProp");
  assert.equal(root.querySelectorAll("input[data-number-path]").length, 0);
  assert.equal(swatch.hasAttribute("data-input"), false);
  assert.equal(text.hasAttribute("data-input"), false);

  focus(text);
  text.value = "#ABCDEF01";
  showValues(driver, driver.read());
  await flush();
  assert.equal(text.value, "#ABCDEF01");
  text.dispatchEvent(new document.defaultView.Event("change", { bubbles: true }));
  assert.equal(sent.length, 0);
  text.value = "#00000001";
  text.dispatchEvent(new document.defaultView.Event("change", { bubbles: true }));
  assert.deepEqual(sent, [[
    { op: "set", kind: "color", path: "colorProp", value: "#00000001" },
    { op: "advance", seconds: 0 },
  ]]);
  assert.equal(driver.read().values.colorProp, "#00000001");
  assert.equal(swatch.value, "#000000");
  assert.equal(text.value, "#00000001");
  text.value = "#DEADBEEF";
  document.activeElement = document.body;
  text.dispatchEvent(new document.defaultView.Event("focusout", { bubbles: true }));
  assert.equal(text.value, "#00000001");

  focus(swatch);
  swatch.value = "#ff8800";
  swatch.dispatchEvent(new document.defaultView.Event("input", { bubbles: true }));
  assert.deepEqual(sent.at(-1), [
    { op: "set", kind: "color", path: "colorProp", value: "#ff880001" },
    { op: "advance", seconds: 0 },
  ]);
  assert.equal(driver.read().values.colorProp, "#ff880001");
  assert.equal(text.value, "#ff880001");
  const before = sent.length;
  swatch.dispatchEvent(new document.defaultView.Event("change", { bubbles: true }));
  assert.equal(sent.length, before);
  swatch.value = "#00ff00";
  document.activeElement = document.body;
  swatch.dispatchEvent(new document.defaultView.Event("focusout", { bubbles: true }));
  assert.equal(swatch.value, "#ff8800");
});

test("compiled Solo and general number fields enforce options, preserve drafts and survive prototype names", async t => {
  const bytes = load("collapsable_data_binding.riv");
  const module = await moduleFor(bytes, { board: 0, machine: 0 });
  const sha256 = await assetDigest(bytes);
  const backend = await createBackend("aot", bytes, { compiled: { module, sha256 } });
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "col", kind: "color" }, { path: "soloIndex", kind: "number" }], steps: [],
  };
  const session = await replay(backend, trace);
  t.after(session.dispose);
  const document = labDOM(t, renderLab());
  const root = document.getElementById("inputs");
  const sent = [];
  const driver = session.driver;
  const send = steps => {
    sent.push(steps);
    for (const step of steps) session.record(step);
    showValues(driver, driver.read());
  };
  assert.equal(inputControls(driver, send), driver.inputs.length + 2);
  showValues(driver, driver.read());
  await flush();
  const color = root.querySelector('input[data-color-path="col"]');
  const number = root.querySelector('input[data-number-path="soloIndex"]');
  assert.ok(color && number);
  assert.equal(color.value, "#000000ff");
  assert.equal(number.value, "0");
  assert.equal(number.getAttribute("type"), "number");
  assert.equal(number.getAttribute("aria-label"), "soloIndex");
  assert.equal(number.getAttribute("step"), "1");
  assert.equal(number.getAttribute("min"), "0");
  const numberLabel = number.closest("label");
  assert.equal(numberLabel.querySelector("span").textContent, "soloIndex 0–1");
  Object.defineProperty(number, "valueAsNumber", {
    configurable: true, get() { return Number(this.value); },
  });
  const change = field => field.dispatchEvent(
    new document.defaultView.Event("change", { bubbles: true }),
  );
  focus(number);
  for (const invalid of ["", "-1", "0.5", "2147483648"]) {
    number.value = invalid;
    change(number);
  }
  assert.equal(sent.length, 0);
  number.value = "1";
  change(number);
  assert.deepEqual(sent, [[
    { op: "set", kind: "number", path: "soloIndex", value: 1 },
    { op: "advance", seconds: 0 },
  ]]);
  assert.equal(driver.read().values.soloIndex, 1);
  number.value = "9";
  showValues(driver, driver.read());
  await flush();
  assert.equal(number.value, "9");
  document.activeElement = document.body;
  number.dispatchEvent(new document.defaultView.Event("focusout", { bubbles: true }));
  assert.equal(number.value, "1");

  const values = Object.fromEntries([
    ["general", -1.5], ["constructor", 0.5], ["__proto__", 0],
  ]);
  const makeDriver = () => {
    const state = { values: { ...values } };
    return {
      inputs: [],
      capabilities: ["set"],
      numberPaths: ["general", "constructor", "__proto__"],
      numberOptions: Object.fromEntries([["__proto__", 2]]),
      state,
      read() {
        return {
          values: { ...state.values }, inputs: [], nodes: [], events: [], focus: null,
        };
      },
      do(step) {
        if (step.op === "set" && step.kind === "number") state.values[step.path] = step.value;
      },
    };
  };
  let synthetic = makeDriver();
  const genericSent = [];
  const genericSend = steps => {
    genericSent.push(steps);
    for (const step of steps) synthetic.do(step);
    showValues(synthetic, synthetic.read());
  };
  assert.equal(inputControls(synthetic, genericSend), 3);
  showValues(synthetic, synthetic.read());
  await flush();
  const field = path => root.querySelector(`input[data-number-path="${path}"]`);
  const general = field("general");
  const ctor = field("constructor");
  const proto = field("__proto__");
  assert.ok(general && ctor && proto);
  assert.equal(general.getAttribute("step"), "any");
  assert.equal(general.hasAttribute("min"), false);
  assert.equal(general.getAttribute("aria-label"), "general");
  assert.equal(general.closest("label").querySelector("span").textContent, "general");
  assert.equal(general.value, "-1.5");
  assert.equal(ctor.getAttribute("step"), "any");
  assert.equal(ctor.hasAttribute("min"), false);
  assert.equal(ctor.value, "0.5");
  assert.equal(proto.getAttribute("step"), "1");
  assert.equal(proto.getAttribute("min"), "0");
  assert.equal(proto.closest("label").querySelector("span").textContent, "__proto__ 0–1");
  for (const node of [general, ctor, proto]) {
    Object.defineProperty(node, "valueAsNumber", {
      configurable: true, get() { return Number(this.value); },
    });
  }
  focus(general);
  general.value = "-2.25";
  change(general);
  assert.deepEqual(genericSent.at(-1), [
    { op: "set", kind: "number", path: "general", value: -2.25 },
    { op: "advance", seconds: 0 },
  ]);
  assert.equal(synthetic.read().values.general, -2.25);
  general.value = "-7";
  showValues(synthetic, synthetic.read());
  await flush();
  assert.equal(general.value, "-7");
  document.activeElement = document.body;
  general.dispatchEvent(new document.defaultView.Event("focusout", { bubbles: true }));
  assert.equal(general.value, "-2.25");

  focus(ctor);
  ctor.value = "0.75";
  change(ctor);
  assert.deepEqual(genericSent.at(-1), [
    { op: "set", kind: "number", path: "constructor", value: 0.75 },
    { op: "advance", seconds: 0 },
  ]);

  const count = genericSent.length;
  focus(proto);
  proto.value = "0.5";
  change(proto);
  proto.value = "-1";
  change(proto);
  assert.equal(genericSent.length, count);
  proto.value = "1";
  change(proto);
  assert.equal(genericSent.length, count + 1);
  assert.deepEqual(genericSent.at(-1), [
    { op: "set", kind: "number", path: "__proto__", value: 1 },
    { op: "advance", seconds: 0 },
  ]);
  assert.equal(synthetic.read().values["__proto__"], 1);

  const readonly = {
    inputs: [],
    capabilities: [],
    colorPaths: ["col"],
    numberPaths: ["soloIndex"],
    read() {
      return {
        values: { col: "#000000ff", soloIndex: 0 },
        inputs: [], nodes: [], events: [], focus: null,
      };
    },
  };
  assert.equal(inputControls(readonly, () => { throw Error("must not send"); }), 0);
  await flush();
  assert.equal(root.querySelector("input[data-number-path]"), null);
  assert.equal(root.querySelector("input[data-color-path]"), null);
});
