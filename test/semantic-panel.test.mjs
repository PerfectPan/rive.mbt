import test from "node:test";
import assert from "node:assert/strict";
import { createSemanticPanel } from "../app/preview/semantic-panel.mjs";

function node() {
  const attrs = new Map();
  const listeners = new Map();
  return {
    dataset: {},
    children: [],
    get childElementCount() { return this.children.length; },
    append(...nodes) { this.children.push(...nodes); },
    replaceChildren(...nodes) { this.children = nodes.flatMap(n => n.fragment ? n.children : [n]); },
    setAttribute(k, v) { attrs.set(k, String(v)); },
    getAttribute(k) { return attrs.get(k) ?? null; },
    removeAttribute(k) { attrs.delete(k); },
    addEventListener(type, fn) { listeners.set(type, fn); },
    click() { listeners.get("click")?.(); },
  };
}

test("an initially empty panel can reveal a control, update its accessible name and retire its handler", () => {
  const doc = { createElement: node, createDocumentFragment: () => ({ ...node(), fragment: true }) };
  const panel = node(), list = node();
  let nodes = [], scans = 0, clock = 0;
  const actions = [];
  const movie = {
    semanticNodes() { scans++; return nodes; },
    semanticAction(key, action) { actions.push([key, action]); return true; },
  };
  const controls = createSemanticPanel({
    panel, list, doc, getMovie: () => movie, now: () => clock, pollIntervalMs: 250,
  });
  controls.reset();
  controls.sync();
  assert.equal(panel.hidden, true);
  clock = 100;
  controls.sync({ inAnimationFrame: true });
  assert.equal(scans, 1);

  nodes = [{ key: "7", label: "Show", role: 12, trait_flags: 1, actions: ["tap"] }];
  controls.sync();
  assert.equal(panel.hidden, false);
  const button = () => list.children[0].children[1].children[0];
  const original = button();
  const state = () => ["aria-label", "aria-pressed", "aria-expanded"].map(k => original.getAttribute(k));
  assert.deepEqual(state(), ["Show · 点击", "false", "false"]);
  nodes = [{ ...nodes[0], label: "<b>更名</b>", selected: true, expanded: true }];
  clock = 400;
  controls.sync({ inAnimationFrame: true });
  assert.equal(scans, 3);
  assert.equal(button(), original);
  assert.deepEqual(state(), ["<b>更名</b> · 点击", "true", "true"]);
  original.click();
  nodes = [];
  controls.reset();
  original.click();
  assert.deepEqual(actions, [["7", "tap"]]);
  assert.equal(panel.hidden, true);
});
