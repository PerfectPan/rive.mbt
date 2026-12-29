import assert from "node:assert/strict";
import test from "node:test";
import {
  enhanceSelect,
  syncPicker,
} from "../app/shared/picker.mjs";
import {
  EMPTY_LABEL,
  TYPEAHEAD_TIMEOUT,
  findSelectedIndex,
  firstEnabledIndex,
  initialActiveIndex,
  lastEnabledIndex,
  matchTypeahead,
  normalizePickerOptions,
  readSelectModel,
  readSelectOptions,
  stepEnabledIndex,
} from "../app/shared/picker-state.mjs";
import {
  PICKER_GAP,
  PICKER_VIEWPORT_MARGIN,
  computeMenuGeometry,
  isTriggerVisible,
} from "../app/shared/picker-geometry.mjs";
import {
  dropdownChoices,
  syncDropdownControl,
} from "../packages/host/preview-logic.mjs";

class FakeClassList {
  constructor(element) {
    this.element = element;
  }
  set() {
    return new Set(this.element._className.split(/\s+/).filter(Boolean));
  }
  add(...names) {
    const set = this.set();
    for (const name of names) if (name) set.add(name);
    this.element._className = [...set].join(" ");
  }
  remove(...names) {
    const set = this.set();
    for (const name of names) set.delete(name);
    this.element._className = [...set].join(" ");
  }
  toggle(name, force) {
    const set = this.set();
    const has = set.has(name);
    const next = force === undefined ? !has : Boolean(force);
    if (next) set.add(name);
    else set.delete(name);
    this.element._className = [...set].join(" ");
    return next;
  }
  contains(name) {
    return this.set().has(name);
  }
}

class FakeElement {
  constructor(doc, tagName) {
    this.ownerDocument = doc;
    this.tagName = String(tagName).toUpperCase();
    this._className = "";
    this._attrs = new Map();
    this._listeners = new Map();
    this.children = [];
    this.parentNode = null;
    this._textContent = "";
    this.style = {};
    this.dataset = {};
    this.value = "";
    this.disabled = false;
    this.hidden = false;
    this.selected = false;
    this.id = "";
    this.title = "";
    this.type = "";
    this.tabIndex = 0;
    this.classList = new FakeClassList(this);
  }
  get className() {
    return this._className;
  }
  set className(value) {
    this._className = String(value || "");
  }
  get textContent() {
    if (this._textContent) return this._textContent;
    return this.children.map((child) => child.textContent).join("");
  }
  set textContent(value) {
    this._textContent = String(value ?? "");
    for (const child of this.children) child.parentNode = null;
    this.children = [];
  }
  get htmlFor() {
    return this.getAttribute("for") || "";
  }
  set htmlFor(value) {
    this.setAttribute("for", value);
  }
  get isConnected() {
    let node = this;
    while (node) {
      if (node === this.ownerDocument.body || node === this.ownerDocument.documentElement) {
        return true;
      }
      node = node.parentNode;
    }
    return false;
  }
  setAttribute(name, value) {
    const string = String(value);
    this._attrs.set(name, string);
    if (name === "id") this.id = string;
    if (name === "title") this.title = string;
    if (name === "class") this._className = string;
    if (name === "hidden") this.hidden = true;
    if (name === "disabled") this.disabled = true;
    if (name.startsWith("data-")) {
      const key = name.slice(5).replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());
      this.dataset[key] = string;
    }
  }
  getAttribute(name) {
    if (name === "id" && this.id) return this.id;
    return this._attrs.has(name) ? this._attrs.get(name) : null;
  }
  removeAttribute(name) {
    this._attrs.delete(name);
    if (name === "hidden") this.hidden = false;
    if (name === "disabled") this.disabled = false;
  }
  hasAttribute(name) {
    return this._attrs.has(name);
  }
  appendChild(node) {
    return this.insertBefore(node, null);
  }
  append(...nodes) {
    for (const node of nodes) {
      if (node !== null && node !== undefined) this.appendChild(node);
    }
  }
  insertBefore(node, reference) {
    if (node.parentNode) node.parentNode.removeChild(node);
    const index = reference
      ? this.children.indexOf(reference)
      : this.children.length;
    if (index < 0) this.children.push(node);
    else this.children.splice(index, 0, node);
    node.parentNode = this;
    return node;
  }
  removeChild(node) {
    const index = this.children.indexOf(node);
    if (index >= 0) this.children.splice(index, 1);
    node.parentNode = null;
    return node;
  }
  replaceChildren(...nodes) {
    for (const child of this.children) child.parentNode = null;
    this.children = [];
    this._textContent = "";
    this.append(...nodes);
  }
  contains(node) {
    let current = node;
    while (current) {
      if (current === this) return true;
      current = current.parentNode;
    }
    return false;
  }
  remove() {
    if (this.parentNode) this.parentNode.removeChild(this);
  }
  matches(selector) {
    if (selector.startsWith(".")) return this.classList.contains(selector.slice(1));
    if (selector.startsWith("#")) return this.id === selector.slice(1);
    return this.tagName.toLowerCase() === selector.toLowerCase();
  }
  closest(selector) {
    let node = this;
    while (node) {
      if (node.matches?.(selector)) return node;
      node = node.parentNode;
    }
    return null;
  }
  querySelectorAll(selector) {
    const found = [];
    const visit = (node) => {
      for (const child of node.children) {
        if (child.matches?.(selector)) found.push(child);
        visit(child);
      }
    };
    visit(this);
    return found;
  }
  getBoundingClientRect() {
    if (this._rect) return this._rect;
    if (this.classList.contains("rv-picker-menu")) {
      return { left: 8, top: 40, width: 220, height: 240, right: 228, bottom: 280 };
    }
    return { left: 40, top: 80, width: 180, height: 36, right: 220, bottom: 116 };
  }
  addEventListener(type, fn) {
    if (!this._listeners.has(type)) this._listeners.set(type, []);
    this._listeners.get(type).push(fn);
  }
  removeEventListener(type, fn) {
    const list = this._listeners.get(type);
    if (!list) return;
    const index = list.indexOf(fn);
    if (index >= 0) list.splice(index, 1);
  }
  dispatchEvent(event) {
    const assign = (key, value) => {
      try {
        if (event[key] !== value) event[key] = value;
      } catch {
        // Native Event target/currentTarget are read-only; listeners here do
        // not need them for the change event.
      }
    };
    assign("target", this);
    if (typeof event.preventDefault !== "function") {
      event.defaultPrevented = Boolean(event.defaultPrevented);
      event.preventDefault = () => { event.defaultPrevented = true; };
    }
    if (typeof event.stopPropagation !== "function") {
      event._stopped = false;
      event.stopPropagation = () => { event._stopped = true; };
    }
    let node = this;
    while (node) {
      assign("currentTarget", node);
      for (const listener of [...(node._listeners.get(event.type) || [])]) {
        listener.call(node, event);
      }
      if (event._stopped || !event.bubbles) break;
      node = node.parentNode;
    }
    return !event.defaultPrevented;
  }
  click(detail = 1) {
    return this.dispatchEvent({ type: "click", bubbles: true, detail });
  }
  focus() {
    this.ownerDocument.activeElement = this;
  }
}

class FakeSelect extends FakeElement {
  constructor(doc) {
    super(doc, "select");
    this._value = "";
  }
  get options() {
    return this.querySelectorAll("option");
  }
  get value() {
    return this._value;
  }
  set value(next) {
    const value = String(next ?? "");
    const exists = this.options.some((option) =>
      String(option.value ?? "") === value
    );
    this._value = exists ? value : "";
  }
  replaceChildren(...nodes) {
    super.replaceChildren(...nodes);
    const first = this.options[0];
    this._value = first ? String(first.value ?? "") : "";
  }
}

class FakeDocument {
  constructor() {
    this.documentElement = new FakeElement(this, "html");
    this.body = new FakeElement(this, "body");
    this.documentElement.appendChild(this.body);
    this._listeners = new Map();
    this._labels = [];
    this.activeElement = null;
    this.defaultView = {
      innerWidth: 390,
      innerHeight: 844,
      visualViewport: {
        width: 390,
        height: 844,
        offsetLeft: 0,
        offsetTop: 0,
        addEventListener() {},
        removeEventListener() {},
      },
      addEventListener() {},
      removeEventListener() {},
      requestAnimationFrame() { return 0; },
      cancelAnimationFrame() {},
      Event: globalThis.Event,
    };
  }
  createElement(tagName) {
    const tag = String(tagName);
    const lower = tag.toLowerCase();
    if (lower === "select") return new FakeSelect(this);
    const element = new FakeElement(this, tag);
    if (lower === "label") this._labels.push(element);
    return element;
  }
  querySelectorAll(selector) {
    if (selector === "label") return this._labels;
    return this.body.querySelectorAll(selector);
  }
  getElementById(id) {
    const visit = (node) => {
      if (node.id === id) return node;
      for (const child of node.children) {
        const found = visit(child);
        if (found) return found;
      }
      return null;
    };
    return visit(this.body) || visit(this.documentElement);
  }
  addEventListener(type, fn) {
    if (!this._listeners.has(type)) this._listeners.set(type, []);
    this._listeners.get(type).push(fn);
  }
  removeEventListener(type, fn) {
    const list = this._listeners.get(type);
    if (!list) return;
    const index = list.indexOf(fn);
    if (index >= 0) list.splice(index, 1);
  }
  dispatch(type, event = {}) {
    event.type = type;
    if (typeof event.preventDefault !== "function") {
      event.defaultPrevented = false;
      event.preventDefault = () => { event.defaultPrevented = true; };
    }
    if (typeof event.stopPropagation !== "function") {
      event._stopped = false;
      event.stopPropagation = () => { event._stopped = true; };
    }
    for (const listener of [...(this._listeners.get(type) || [])]) {
      listener.call(this, event);
    }
  }
}

function option(doc, value, label, disabled = false) {
  const element = doc.createElement("option");
  element.value = String(value);
  element.textContent = label;
  element.disabled = disabled;
  if (disabled) element.setAttribute("disabled", "");
  return element;
}

function makeSelect(doc, { id, options, value, disabled = false, hidden = false, label = null }) {
  const container = doc.createElement("div");
  doc.body.appendChild(container);
  let group = container;
  if (label !== null) {
    const labelElement = doc.createElement("label");
    labelElement.textContent = label;
    labelElement.htmlFor = id;
    container.appendChild(labelElement);
    group = doc.createElement("div");
    container.appendChild(group);
  }
  const select = doc.createElement("select");
  select.id = id;
  select.replaceChildren(...options.map((choice) => {
    if (choice.group !== undefined) {
      const optgroup = doc.createElement("optgroup");
      optgroup.label = choice.group;
      for (const item of choice.options) {
        optgroup.appendChild(option(doc, item.value, item.label, item.disabled));
      }
      return optgroup;
    }
    return option(doc, choice.value, choice.label, choice.disabled);
  }));
  select.value = value;
  select.disabled = disabled;
  select.hidden = hidden;
  group.appendChild(select);
  return { container, select, label: label === null ? null : container.children[0] };
}

function keydown(trigger, key, extra = {}) {
  const event = {
    type: "keydown",
    key,
    bubbles: true,
    defaultPrevented: false,
    _stopped: false,
    preventDefault() { this.defaultPrevented = true; },
    stopPropagation() { this._stopped = true; },
    ...extra,
  };
  trigger.dispatchEvent(event);
  return event;
}

test("option normalization preserves order, groups and disabled flags", () => {
  assert.deepEqual(normalizePickerOptions([
    { value: 1, label: "One", group: "G", disabled: 1 },
    { value: 2 },
    null,
    { value: "", label: "Clear" },
  ]), [
    { value: "1", label: "One", group: "G", disabled: true },
    { value: "2", label: "2", group: "", disabled: false },
    { value: "", label: "Clear", group: "", disabled: false },
  ]);
  assert.deepEqual(normalizePickerOptions(null), []);
});

test("navigation skips disabled entries and stops at the arrow boundaries", () => {
  const options = normalizePickerOptions([
    { value: "a", disabled: true },
    { value: "b", label: "B" },
    { value: "c", disabled: true },
    { value: "d", label: "D" },
    { value: "e", disabled: true },
  ]);
  assert.equal(findSelectedIndex(options, "d"), 3);
  assert.equal(findSelectedIndex(options, "missing"), -1);
  assert.equal(firstEnabledIndex(options), 1);
  assert.equal(lastEnabledIndex(options), 3);
  assert.equal(initialActiveIndex(options, 0), 1);
  assert.equal(initialActiveIndex(options, 3), 3);
  assert.equal(initialActiveIndex(options, 0, true), 3);
  assert.equal(initialActiveIndex(options, 3, true), 3);
  assert.equal(stepEnabledIndex(options, 1, 1), 3);
  assert.equal(stepEnabledIndex(options, 3, 1), 3, "down stops at the last enabled option");
  assert.equal(stepEnabledIndex(options, 1, -1), 1, "up stops at the first enabled option");
  assert.equal(stepEnabledIndex(options, 3, -1), 1);
  assert.equal(stepEnabledIndex(options, -1, 1), 1);
  assert.equal(stepEnabledIndex(options, -1, -1), 3);
  assert.equal(stepEnabledIndex(normalizePickerOptions([{ value: "x", disabled: true }]), 0, 1), -1);
});

test("typeahead is case-insensitive, skips disabled entries and cycles repeated keys", () => {
  const options = normalizePickerOptions([
    { value: "n1", label: "North" },
    { value: "d", label: "Dormant", disabled: true },
    { value: "n2", label: "Night" },
    { value: "n3", label: "Nile" },
  ]);
  assert.equal(matchTypeahead(options, "n", -1), 0);
  assert.equal(matchTypeahead(options, "ni", 0), 2);
  assert.equal(matchTypeahead(options, "do", -1), -1);
  assert.equal(matchTypeahead(options, "nn", 0), 2, "second n cycles to the next match");
  assert.equal(matchTypeahead(options, "nnn", 2), 3);
  assert.equal(matchTypeahead(options, "nnnn", 3), 0);
  assert.equal(matchTypeahead(options, "z", 2), 2, "no match keeps the current active option");
  assert.equal(TYPEAHEAD_TIMEOUT, 500);
});

test("geometry clamps width, flips above and respects viewport offsets", () => {
  const viewport = { left: 0, top: 0, width: 390, height: 844 };
  const normal = computeMenuGeometry({
    trigger: { left: 30, top: 40, width: 120, height: 36 },
    viewport,
  });
  assert.equal(normal.width, 240);
  assert.equal(normal.left, 30);
  assert.equal(normal.top, 40 + 36 + PICKER_GAP);
  assert.equal(normal.placement, "below");
  assert.equal(normal.maxHeight, 844 - (40 + 36 + PICKER_GAP) - PICKER_VIEWPORT_MARGIN);

  const narrow = computeMenuGeometry({
    trigger: { left: 300, top: 30, width: 100, height: 36 },
    viewport: { width: 320, height: 600 },
  });
  assert.equal(narrow.width, 240);
  assert.equal(narrow.left, 320 - 240 - PICKER_VIEWPORT_MARGIN);
  assert.ok(narrow.left >= PICKER_VIEWPORT_MARGIN);

  const wideTrigger = computeMenuGeometry({
    trigger: { left: 10, top: 30, width: 400, height: 36 },
    viewport: { width: 320, height: 600 },
  });
  assert.equal(wideTrigger.width, 304);
  assert.equal(wideTrigger.left, PICKER_VIEWPORT_MARGIN);

  const flipped = computeMenuGeometry({
    trigger: { left: 20, top: 800, width: 140, height: 36 },
    viewport,
  });
  assert.equal(flipped.placement, "above");
  assert.equal(flipped.height, 800 - PICKER_GAP - PICKER_VIEWPORT_MARGIN);
  assert.equal(flipped.maxHeight, flipped.height);
  assert.ok(flipped.top >= PICKER_VIEWPORT_MARGIN);

  const desktop = computeMenuGeometry({
    trigger: { left: 900, top: 200, width: 180, height: 36 },
    viewport: { width: 1440, height: 900 },
  });
  assert.equal(desktop.width, 240);
  assert.equal(desktop.left, 900);
  assert.equal(desktop.placement, "below");

  const offset = computeMenuGeometry({
    trigger: { left: 310, top: 90, width: 80, height: 36 },
    viewport: { left: 10, top: 20, width: 320, height: 600 },
  });
  assert.equal(offset.left, 10 + 320 - 240 - PICKER_VIEWPORT_MARGIN);
  assert.equal(isTriggerVisible({ left: 0, top: 0, width: 10, height: 10 }, viewport), true);
  assert.equal(isTriggerVisible({ left: -30, top: 0, width: 20, height: 10 }, viewport), false);
  assert.equal(isTriggerVisible({ left: 10, top: 900, width: 20, height: 10 }, viewport), false);
  assert.equal(isTriggerVisible({ left: 0, top: 0, width: 0, height: 10 }, viewport), false);
});

test("a short picker opening above anchors its lower edge to the trigger", () => {
  const doc = new FakeDocument();
  const { select } = makeSelect(doc, {
    id: "mode", value: "a",
    options: [{ value: "a", label: "Alpha" }, { value: "b", label: "Beta" }],
  });
  const picker = enhanceSelect(select);
  picker.trigger._rect = { left: 20, top: 800, width: 140, height: 36 };
  picker.open();
  assert.equal(picker.menu.dataset.placement, "above");
  assert.equal(picker.menu.style.top, `${800 - PICKER_GAP}px`);
  picker.destroy();
});

test("enhanceSelect hides the source, moves its label and commits one change", () => {
  const doc = new FakeDocument();
  const { select, label } = makeSelect(doc, {
    id: "boards",
    label: "画板",
    value: "b",
    options: [
      { value: "a", label: "Alpha" },
      { value: "b", label: "Beta" },
      { value: "c", label: "Gamma", disabled: true },
      { value: "d", label: "Delta" },
    ],
  });
  let changes = 0;
  select.addEventListener("change", () => { changes += 1; });
  select._rect = { left: 20, top: 30, width: 160, height: 36, right: 180, bottom: 66 };
  const picker = enhanceSelect(select);
  assert.equal(picker.element, picker.trigger);
  assert.equal(picker.trigger.id, "boardsPicker");
  assert.equal(picker.trigger.getAttribute("role"), "combobox");
  assert.equal(picker.trigger.getAttribute("aria-haspopup"), "listbox");
  assert.equal(picker.trigger.getAttribute("aria-expanded"), "false");
  assert.equal(picker.trigger.getAttribute("aria-controls"), "boardsPickerMenu");
  assert.equal(label.htmlFor, "boardsPicker");
  assert.ok(select.classList.contains("rv-picker-source"));
  assert.equal(select.id, "boards");
  assert.equal(select.value, "b");
  assert.equal(picker.value, "b");
  assert.equal(picker.trigger.children[0].textContent, "Beta");
  assert.equal(syncPicker(select), false, "unchanged sync is a no-op");

  picker.open();
  assert.equal(picker.isOpen, true);
  assert.equal(picker.trigger.getAttribute("aria-expanded"), "true");
  assert.ok(doc.body.children.includes(picker.menu));
  assert.equal(picker.menu.children.length, 4);
  const optionNodes = picker.menu.children;
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), optionNodes[1].id);
  assert.equal(optionNodes[1].getAttribute("aria-selected"), "true");
  assert.equal(optionNodes[2].getAttribute("aria-disabled"), "true");
  assert.equal(optionNodes[2].className.includes("is-disabled"), true);

  optionNodes[2].dispatchEvent({ type: "click", bubbles: true });
  assert.equal(picker.isOpen, true);
  assert.equal(changes, 0);
  optionNodes[3].dispatchEvent({ type: "click", bubbles: true });
  assert.equal(picker.isOpen, false);
  assert.equal(select.value, "d");
  assert.equal(picker.value, "d");
  assert.equal(picker.trigger.children[0].textContent, "Delta");
  assert.equal(changes, 1);
  assert.equal(doc.activeElement, picker.trigger);
  assert.equal(doc.body.children.includes(picker.menu), false);

  picker.value = "a";
  assert.equal(select.value, "a");
  assert.equal(changes, 1, "programmatic value never dispatches change");
  assert.equal(picker.trigger.children[0].textContent, "Alpha");

  picker.value = "missing";
  assert.equal(select.value, "");
  assert.equal(picker.value, "");
  assert.equal(picker.trigger.children[0].textContent, EMPTY_LABEL);
  assert.equal(changes, 1);

  select.replaceChildren(
    option(doc, "x", "Xray"),
    option(doc, "y", "Yankee"),
  );
  select.value = "y";
  assert.equal(picker.sync(), true);
  assert.equal(picker.trigger.children[0].textContent, "Yankee");
  assert.equal(changes, 1);
  picker.trigger.hidden = false;

  picker.open();
  assert.equal(picker.isOpen, true);
  select.disabled = true;
  assert.equal(picker.sync(), true);
  assert.equal(picker.isOpen, false, "disabling the source closes the menu");
  assert.equal(picker.trigger.disabled, true);
  select.disabled = false;
  select.hidden = true;
  picker.sync();
  assert.equal(picker.trigger.hidden, true);
  select.hidden = false;
  picker.sync();
  assert.equal(picker.trigger.hidden, false);

  picker.destroy();
  assert.equal(label.htmlFor, "boards");
  assert.equal(select.classList.contains("rv-picker-source"), false);
  assert.equal(doc.body.children.includes(picker.menu), false);
  assert.equal(picker.trigger.parentNode, null);
});

test("enhanceSelect reads optgroups and keeps no-match text without selecting the first option", () => {
  const doc = new FakeDocument();
  const { select } = makeSelect(doc, {
    id: "mode",
    value: "",
    options: [
      { value: "m0", label: "状态机 · Slow", disabled: true },
      { group: "时间线", options: [{ value: "c0", label: "时间线 · Main" }] },
      { value: "static", label: "静态画板" },
    ],
  });
  const picker = enhanceSelect(select);
  assert.equal(picker.trigger.children[0].textContent, EMPTY_LABEL);
  assert.equal(select.value, "", "initial no-match value is not rewritten to the first option");
  picker.open();
  const menu = picker.menu;
  assert.equal(menu.children.length, 3, "two ungrouped options around one group container");
  assert.equal(menu.children[0].textContent, "状态机 · Slow");
  assert.equal(menu.children[1].className, "rv-picker-group");
  assert.equal(menu.children[1].getAttribute("aria-label"), "时间线");
  assert.equal(menu.children[1].children.length, 2, "group heading plus its option");
  assert.equal(menu.children[2].textContent, "静态画板");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "modePickerOpt-1");
  picker.close();
});

test("keyboard opens without committing, moves and stops, Escape closes and Tab does not trap", () => {
  const doc = new FakeDocument();
  const { select } = makeSelect(doc, {
    id: "tracks",
    value: "a",
    options: [
      { value: "a", label: "Alpha" },
      { value: "b", label: "Bravo", disabled: true },
      { value: "c", label: "Charlie" },
      { value: "d", label: "Delta" },
    ],
  });
  let changes = 0;
  select.addEventListener("change", () => { changes += 1; });
  const picker = enhanceSelect(select);
  picker.trigger._rect = { left: 20, top: 30, width: 160, height: 36, right: 180, bottom: 66 };

  const down = keydown(picker.trigger, "ArrowDown");
  assert.equal(down.defaultPrevented, true);
  assert.equal(picker.isOpen, true);
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-0");

  keydown(picker.trigger, "ArrowDown");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-2");
  keydown(picker.trigger, "End");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-3");
  keydown(picker.trigger, "ArrowDown");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-3");
  keydown(picker.trigger, "Home");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-0");
  keydown(picker.trigger, "ArrowUp");
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-0");

  const escape = keydown(picker.trigger, "Escape");
  assert.equal(picker.isOpen, false);
  assert.equal(escape.defaultPrevented, true);
  assert.equal(escape._stopped, true);
  assert.equal(changes, 0);
  assert.equal(select.value, "a");
  assert.equal(doc.activeElement, picker.trigger);

  const printable = keydown(picker.trigger, "d");
  assert.equal(printable.defaultPrevented, true);
  assert.equal(picker.isOpen, true);
  assert.equal(picker.trigger.getAttribute("aria-activedescendant"), "tracksPickerOpt-3");
  assert.equal(changes, 0, "typing while closed opens without committing");
  const enter = keydown(picker.trigger, "Enter");
  assert.equal(enter.defaultPrevented, true);
  assert.equal(picker.isOpen, false);
  assert.equal(select.value, "d");
  assert.equal(changes, 1);

  picker.open();
  const tab = keydown(picker.trigger, "Tab");
  assert.equal(tab.defaultPrevented, false);
  assert.equal(picker.isOpen, false);
  assert.equal(changes, 1);

  keydown(picker.trigger, " ");
  assert.equal(picker.isOpen, true);
  assert.equal(changes, 1);
  keydown(picker.trigger, " ");
  assert.equal(picker.isOpen, false);
  assert.equal(changes, 2, "Space commits only when it is not part of typeahead");

  picker.open();
  picker.trigger.dispatchEvent({ type: "focusout", relatedTarget: doc.body });
  assert.equal(picker.isOpen, false);

  picker.open();
  doc.dispatch("pointerdown", { target: doc.body });
  assert.equal(picker.isOpen, false);
  picker.destroy();
});

test("preview dynamic binding sync keeps empty values empty and refreshes changed options", () => {
  const doc = new FakeDocument();
  const boards = Array.from({ length: 70 }, (_, i) => ({ name: "画板" + (i + 1) }));
  const field = {
    kind: "artboard",
    boards,
    choices: [
      { value: -1, label: "清空" },
      ...boards.slice(0, 64).map((board, index) => ({
        value: index,
        label: board.name,
      })),
    ],
  };
  const { select } = makeSelect(doc, {
    id: "vm-field-0",
    value: "2",
    options: dropdownChoices(field),
  });
  let changes = 0;
  select.addEventListener("change", () => { changes += 1; });
  const picker = enhanceSelect(select);
  assert.equal(picker.trigger.id, "vm-field-0Picker");
  const makeOption = (label, value) => option(doc, value, label);
  assert.equal(picker.trigger.children[0].textContent, "画板3");

  const added = syncDropdownControl(select, field, { number: 69 }, makeOption);
  assert.equal(added, true);
  picker.sync();
  assert.equal(select.value, "69");
  assert.equal(picker.value, "69");
  assert.equal(picker.trigger.children[0].textContent, "画板70");
  assert.equal(changes, 0);
  assert.equal(select.options.length, 66, "one extra unlisted artboard choice at most");

  const replaced = syncDropdownControl(select, field, { number: 5 }, makeOption);
  assert.equal(replaced, true);
  picker.sync();
  assert.equal(select.value, "5");
  assert.equal(picker.trigger.children[0].textContent, "画板6");
  assert.equal(select.options.length, 65, "the temporary extra choice is removed");

  syncDropdownControl(select, field, { number: 150 }, makeOption);
  picker.sync();
  assert.equal(select.value, "");
  assert.equal(picker.value, "");
  assert.equal(picker.trigger.children[0].textContent, EMPTY_LABEL);
  assert.equal(changes, 0);
  picker.destroy();
});

test("readSelectOptions accepts plain arrays and document fragments", () => {
  const doc = new FakeDocument();
  const select = doc.createElement("select");
  const group = doc.createElement("optgroup");
  group.label = "Group";
  group.appendChild(option(doc, "one", "One"));
  select.appendChild(group);
  select.value = "one";
  assert.deepEqual(readSelectOptions(select), [
    { value: "one", label: "One", group: "Group", disabled: false },
  ]);
  assert.deepEqual(readSelectModel(select), {
    options: [{ value: "one", label: "One", group: "Group", disabled: false }],
    value: "one",
    disabled: false,
    hidden: false,
  });
});
