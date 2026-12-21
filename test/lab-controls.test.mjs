import assert from "node:assert/strict";
import test from "node:test";
import { mountControls } from "../packages/lab/controls.mjs";
import { createBackend, replay } from "../packages/lab/session.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { load } from "./upstream/snapshot.mjs";

function panel() {
  const clicks = new Set();
  const ownerDocument = {
    createElement(tagName) {
      return {
        tagName, dataset: {},
        focus() { ownerDocument.activeElement = this; },
        click() { for (const fn of clicks) fn({ target: this }); },
      };
    },
  };
  return {
    ownerDocument, children: [],
    addEventListener(type, fn) { assert.equal(type, "click"); clicks.add(fn); },
    removeEventListener(type, fn) { assert.equal(type, "click"); clicks.delete(fn); },
    replaceChildren(...children) { this.children = children; ownerDocument.activeElement = null; },
  };
}

test("named controls select a sky and a nested tab in either runtime with one recorded action", async t => {
  const official = await nodeOfficial();
  for (const runtime of ["moonbit", "official"]) {
    for (const [bytes, path, labels, start] of [
      [skyBytes(), "mode", ["Dawn", "Day", "Night"], "Dawn"],
      [load("semantic/tabtest.riv"), "enumProperty", ["Child", "Parent", "All"], "All"],
    ]) {
      const backend = await createBackend(runtime, bytes, { official });
      const session = await replay(backend, { version: 1, watch: [{ path, kind: "enum" }], steps: [] });
      t.after(session.dispose);
      const root = panel();
      const controls = mountControls(root, steps => {
        for (const step of steps) session.record(step);
        controls.update(session.driver.read());
      });
      controls.update(session.driver.read());
      assert.deepEqual(root.children.map(b => b.textContent), labels);
      assert.ok(root.children.every(b => b.tagName === "button" && b.type === "button"));
      const selected = () => root.children.filter(b => b.ariaPressed === "true").map(b => b.textContent);
      assert.deepEqual(selected(), [start]);
      const button = root.children[1];
      button.focus();
      button.click();
      assert.deepEqual(session.trace().steps, [
        { op: "act", action: "tap", target: { role: 12, label: labels[1] } },
        { op: "advance", seconds: 0 },
      ]);
      assert.equal(session.driver.read().values[path], labels[1]);
      assert.deepEqual(selected(), [labels[1]]);
      assert.equal(root.ownerDocument.activeElement, button);
      controls.dispose();
    }
  }
});

test("controls keep focus through a reorder and resolve duplicate labels against the latest snapshot", () => {
  const root = panel(), sent = [];
  const controls = mountControls(root, steps => sent.push(steps));
  const first = { key: "a", parentKey: null, label: "量", role: 5, actions: ["increase", "decrease"] };
  const second = { ...first, key: "b" };
  controls.update({ nodes: [first, second] });
  const plus = root.children.find(b => b.dataset.action === "increase");
  plus.focus();
  controls.update({ nodes: [second, first] });
  assert.equal(root.ownerDocument.activeElement, plus);
  plus.click();
  assert.deepEqual(sent[0][0], {
    op: "act", action: "increase", target: { role: 5, label: "量", ancestors: [], occurrence: 1 },
  });
  const renamed = { ...first, label: "<em>声音</em>", actions: ["decrease"] };
  controls.update({ nodes: [renamed] });
  plus.click();
  const [minus] = root.children;
  assert.match(minus.textContent, /减少/);
  assert.ok(minus.textContent.includes(renamed.label));
  minus.click();
  assert.deepEqual(sent[1][0], { op: "act", action: "decrease", target: { role: 5, label: renamed.label } });
  controls.update({ nodes: [{ ...renamed, key: "replacement" }] });
  minus.click();
  const replacement = root.children[0];
  controls.dispose();
  replacement.click();
  assert.equal(sent.length, 2);
  assert.deepEqual(root.children, []);
});

test("hidden, disabled and unsupported nodes cannot dispatch, and an empty panel can recover", () => {
  const root = panel(), sent = [];
  const controls = mountControls(root, steps => sent.push(steps));
  const button = { key: "x", parentKey: null, label: "菜单", role: 1, actions: null, traitFlags: 33 };
  controls.update({ nodes: [] });
  assert.equal(root.children[0].tagName, "p");
  controls.update({ nodes: [
    { ...button, key: "unknown", role: 99 },
    { ...button, key: "list", role: 11, traitFlags: 0 },
    { ...button, key: "tab", role: 12, traitFlags: 0 },
    { ...button, key: "hidden", stateFlags: 256 },
    { ...button, key: "missing", actions: [] },
    { ...button, key: "other", actions: ["drag"] },
  ] });
  assert.equal(root.children[0].tagName, "p");
  controls.update({ nodes: [{ ...button, stateFlags: 65 }] });
  const [menu] = root.children;
  assert.equal(menu.ariaExpanded, "true");
  assert.equal(menu.disabled, true);
  menu.click();
  assert.equal(sent.length, 0);
  controls.update({ nodes: [button] });
  assert.equal(menu.ariaExpanded, "false");
  assert.equal(menu.disabled, false);
  controls.update({ nodes: [{ ...button, stateFlags: 65, traitFlags: 0 }] });
  assert.equal(menu.ariaExpanded, null);
  assert.equal(menu.disabled, false);
  menu.click();
  assert.equal(sent.length, 1);
  controls.update({ nodes: [] });
  menu.click();
  assert.equal(sent.length, 1);
  assert.equal(root.children[0].tagName, "p");
});

test("a focusable list row with no tap exposes a focus operation only", () => {
  const root = panel(), sent = [];
  const controls = mountControls(root, batch => sent.push(batch));
  const row = { key: "row", parentKey: null, role: 11, label: "Item", actions: [], stateFlags: 0, traitFlags: 64 };
  for (const actions of [null, []]) {
    controls.update({ nodes: [{ ...row, actions }] });
    assert.equal(root.children.length, 1);
    assert.equal(root.children[0].textContent, "聚焦 Item");
    root.children[0].click();
    assert.deepEqual(sent.at(-1), [
      { op: "focus", target: { label: "Item", role: 11 } }, { op: "advance", seconds: 0 },
    ]);
  }
  controls.dispose();
});
