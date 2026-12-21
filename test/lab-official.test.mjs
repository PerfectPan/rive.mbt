import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { openOfficial } from "../packages/lab/runtime/official.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { official } from "./official-runtime.mjs";
import { load } from "./upstream/snapshot.mjs";

const defaults = { board: 0, machine: 0, clip: -1, watch: [] };
const zero = { op: "advance", seconds: 0 };
const tap = key => ({ op: "act", key, action: "tap" });
const node = (scene, label) => scene.read().nodes.find(n => n.label === label);
const R = await nodeOfficial();

async function open(t, file, options = {}, sdk = R) {
  const driver = await openOfficial(sdk, load(file + ".riv"), { ...defaults, ...options });
  t.after(driver.dispose);
  return driver;
}

test("official semantic actions wait for an explicit advance, unlike pointer reports", async t => {
  const options = { watch: [{ path: "enumProperty", kind: "enum" }] };
  const scene = await open(t, "semantic/tabtest", options);
  const peer = await open(t, "semantic/tabtest", options);
  const first = scene.read();
  const [group, ...tabs] = first.nodes;
  assert.equal(group.role, 13);
  assert.deepEqual(tabs.map(n => n.label), ["Child", "Parent", "All"]);
  assert.ok(tabs.every(n => n.role === 12 && n.parentKey === group.key && n.actions === null));
  const parent = node(scene, "Parent");
  assert.throws(() => peer.do(tap(parent.key)), /stale/);
  assert.equal(scene.do(tap(parent.key)), null);
  assert.deepEqual(scene.read(), first);
  scene.do(zero);
  assert.equal(scene.read().values.enumProperty, "Parent");
  assert.equal(node(scene, "Parent").stateFlags & 2, 2);
  assert.equal(node(scene, "All").stateFlags & 2, 0);
  assert.equal(peer.read().values.enumProperty, "All");
  const { x, y, width, height } = node(scene, "Child");
  for (const op of ["pointerDown", "pointerUp"]) {
    assert.equal(scene.do({ op, x: x + width / 2, y: y + height / 2, button: 0 }), null);
  }
  assert.equal(scene.read().values.enumProperty, "Child");
  const set = { op: "set", ...options.watch[0] };
  assert.throws(() => scene.do({ ...set, value: "missing" }), /enum value/);
  scene.do({ ...set, value: "All" });
  scene.do(zero);
  assert.equal(node(scene, "All").stateFlags & 2, 2);
  first.nodes[0].role = 42;
  assert.equal(scene.read().nodes[0].role, 13);
});

test("official diffs retain every root and update visibility, order, identity and bounds", async t => {
  const scene = await open(t, "semantic/nested_collapse", {
    watch: ["visible", "outer/tapped"].map(path => ({ path, kind: "boolean" })),
  });
  const initial = scene.read().nodes;
  const [toggle, screen] = initial.filter(n => n.parentKey === null);
  const outer = node(scene, "Outer");
  assert.equal(toggle.label, "Hide or show");
  assert.equal(screen.label, "Screen");
  assert.equal(outer.parentKey, screen.key);
  scene.do(tap(toggle.key));
  scene.do(zero);
  assert.deepEqual(scene.read().nodes, [toggle]);
  assert.equal(scene.read().values.visible, false);
  assert.throws(() => scene.do(tap(outer.key)), /stale/);
  scene.do(tap(toggle.key));
  scene.do(zero);
  assert.deepEqual(scene.read().nodes.map(n => n.label), initial.map(n => n.label));
  assert.throws(() => scene.do(tap(outer.key)), /stale/);
  assert.equal(scene.read().values["outer/tapped"], false);
  scene.do(tap(node(scene, "Outer").key));
  scene.do(zero);
  assert.equal(scene.read().values["outer/tapped"], true);
  const solo = node(scene, "Solo active");
  scene.do({ op: "set", kind: "boolean", path: "outer/details", value: true });
  scene.do(zero);
  const children = scene.read().nodes.filter(n => n.parentKey === solo.parentKey);
  assert.equal(children[0].label, "Outer details");
  assert.equal(children[1].key, solo.key);
  assert.ok(children[1].y > solo.y);
});

test("official text and focus work with no DOM and no semantic nodes", async t => {
  assert.equal(globalThis.document, undefined);
  const scene = await open(t, "text_input_tray", { watch: [{ path: "text", kind: "string" }] });
  assert.deepEqual(scene.read(), { nodes: [], focus: false, inputs: [], values: { text: "" }, events: [] });
  assert.equal(scene.do({ op: "text", text: "ignored" }), false);
  assert.equal(scene.do({ op: "focusNext" }), true);
  assert.equal(scene.read().focus, true);
  assert.equal(scene.do({ op: "text", text: "月 🌙" }), true);
  assert.equal(scene.read().values.text, "");
  scene.do(zero);
  assert.equal(scene.read().values.text, "月 🌙");
  assert.equal(scene.do({ op: "key", key: 259, down: true, repeat: false, modifiers: 0 }), true);
  scene.do(zero);
  assert.equal(scene.read().values.text, "月 ");
  assert.equal(scene.do({ op: "clearFocus" }), null);
  assert.equal(scene.read().focus, false);
  assert.equal(scene.do({ op: "focusPrevious" }), true);
  assert.equal(globalThis.document, undefined);
});

test("official input readings follow immediate and deferred pointer changes without semantics", async t => {
  for (const [file, x, y, initial, down, settled] of [
    ["light_switch", 150, 258, 1, 0, 0],
    ["nested_event_test", 250, 100, 0, 0, 1],
  ]) {
    const scene = await open(t, file);
    assert.deepEqual(scene.read().nodes, []);
    assert.deepEqual(scene.read().inputs, [initial]);
    scene.do({ op: "pointerDown", x, y, button: 0 });
    assert.deepEqual(scene.read().inputs, [down]);
    scene.read().inputs.pop();
    assert.deepEqual(scene.read().inputs, [down]);
    scene.do(zero);
    assert.deepEqual(scene.read().inputs, [settled]);
    assert.equal(scene.inputs[0].initial, initial);
  }
});

test("official click events are visible immediately, survive reads and clear on zero", async t => {
  const scene = await open(t, "click_event");
  const position = { x: 75, y: 75 };
  scene.do({ op: "pointerMove", ...position });
  for (const button of [0, 1]) {
    scene.do({ op: "pointerDown", ...position, button });
    assert.deepEqual(scene.read().events, []);
    scene.do({ op: "pointerUp", ...position, button });
    const events = button === 0 ? ["ev"] : [];
    assert.deepEqual(scene.read().events, events);
    scene.read().events.pop();
    assert.deepEqual(scene.read().events, events);
    scene.do(zero);
    assert.deepEqual(scene.read().events, []);
  }
  scene.do({ op: "pointerExit", ...position });
  const scroll = await open(t, "layout/layout_scroll_vertical");
  assert.equal(scroll.do({ op: "scroll", x: 50, y: 250, dx: 0, dy: -50 }), true);
});

test("official headless view models support typed writes and reject unavailable properties", async t => {
  const watch = [{ path: "string_condition", kind: "string" }, { path: "num_condition", kind: "number" }];
  const scene = await open(t, "viewmodel_based_condition", { watch });
  scene.do({ op: "set", ...watch[0], value: "changed" });
  scene.do({ op: "set", ...watch[1], value: 12.5 });
  assert.deepEqual(scene.read().values, { string_condition: "changed", num_condition: 12.5 });
  assert.throws(() => scene.do({ op: "set", ...watch[1], kind: "string", value: "x" }), /num_condition/);
  await assert.rejects(open(t, "click_event", { watch }), /No default/);
  await assert.rejects(open(t, "semantic/tabtest", { watch }), /string_condition/);
});

test("official import checks bytes before loading and releases resources on errors and disposal", async t => {
  const deleted = [];
  const sdk = Object.create(R);
  let allowLoad = false;
  sdk.CustomFileAssetLoader = class extends R.CustomFileAssetLoader {
    delete() { deleted.push("loader"); super.delete(); }
  };
  const data = load("click_event.riv");
  sdk.load = async (bytes, loader, cdn) => {
    assert.ok(allowLoad, "Unverified bytes reached the SDK");
    assert.equal(cdn, false);
    assert.notEqual(bytes.buffer, data.buffer);
    const file = await R.load(bytes, loader, cdn);
    const release = file.delete.bind(file);
    file.delete = () => { deleted.push("file"); release(); };
    return file;
  };
  await assert.rejects(openOfficial(sdk, load("viewmodel_access.riv"), defaults), /ScriptAsset/);
  await assert.rejects(openOfficial(sdk, data.subarray(0, 4), defaults), /Cannot open/);
  allowLoad = true;
  await assert.rejects(openOfficial(sdk, data, { ...defaults, board: 999 }), /artboard/);
  assert.deepEqual(deleted, ["file", "loader"]);
  const driver = await open(t, "click_event", {}, sdk);
  driver.dispose();
  driver.dispose();
  assert.deepEqual(deleted, ["file", "loader", "file", "loader"]);
  for (const fn of [driver.read, driver.draw, () => driver.do(zero)]) assert.throws(fn, /disposed/);
  await assert.rejects(open(t, "click_event", { machine: 1 }), /machine/);
  await assert.rejects(open(t, "click_event", { machine: -1, clip: 2 }), /clip/);
  await assert.rejects(open(t, "click_event", { clip: 0 }), /both/);
  const still = await open(t, "click_event", { machine: -1 });
  assert.deepEqual(still.capabilities, ["advance"]);
  assert.throws(() => still.do({ op: "focusNext" }), /Unsupported/);
  assert.throws(() => still.do({ op: "constructor" }), /Unsupported/);
});

test("official canvas draws without ticking, applies all three input kinds and honors clip selection", async t => {
  const sdk = await official();
  async function render(file, options = {}) {
    const canvas = createCanvas(210, 150);
    const scene = await open(t, file, { ...options, canvas }, sdk);
    return {
      scene,
      pixels() {
        scene.draw();
        return Buffer.from(canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data);
      },
    };
  }
  for (const [file, kind, value] of [
    ["light_switch", "boolean", 0], ["state_machine_triggers", "trigger", 1], ["blend_test", "number", 90],
  ]) {
    const target = await render(file), peer = await render(file);
    const { scene } = target;
    assert.equal(scene.inputs[0].kind, kind);
    assert.throws(() => scene.do({ op: "input", index: 42, value }), /input/);
    if (kind !== "number") assert.throws(() => scene.do({ op: "input", index: 0, value: 2 }), /require/);
    const before = target.pixels();
    assert.ok(before.equals(target.pixels()));
    assert.ok(before.equals(peer.pixels()));
    if (file === "light_switch") {
      assert.deepEqual(scene.inputs, [{ name: "On", kind: "boolean", initial: 1 }]);
      assert.equal(before[3], 0);
      assert.equal(before[4 * 105 + 3], 255);
    }
    scene.do({ op: "input", index: 0, value });
    assert.equal(scene.read().inputs[0], kind === "trigger" ? null : value);
    for (const step of [zero, { op: "advance", seconds: 0.1 }]) {
      scene.do(step);
      peer.scene.do(step);
    }
    assert.ok(!target.pixels().equals(peer.pixels()), kind);
  }
  for (const clip of [-1, 0]) {
    const { scene, pixels } = await render("state_machine_triggers", { machine: -1, clip });
    const before = pixels();
    scene.do({ op: "advance", seconds: 0.25 });
    assert.equal(before.equals(pixels()), clip === -1);
  }
});
