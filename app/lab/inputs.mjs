import { difference } from "../../packages/lab/compare.mjs";
import { observation } from "../../packages/lab/session.mjs";
import { isColorCss } from "../../packages/lab/trace.mjs";
import { byId as $, format } from "./elements.mjs";
import { bindView } from "./view.mjs";
import { mountInputFields, mountResponseFacts, mountRuntimePane } from "./ui/_build/js/release/build/lab.js";

export const mountInspectorRuntime = () => bindView(mountRuntimePane);
let presentFacts, presentInputs, activeInputs, activeValues = {}, factsRoot, inputRoot;

function syncField(field) {
  const slot = field.getAttribute("data-slot");
  const swatch = field.getAttribute("data-color-swatch");
  const path = swatch ?? field.getAttribute("data-color-path") ?? field.getAttribute("data-number-path");
  if (slot === null && (path === null || !Object.hasOwn(activeValues, path))) return;
  const value = slot === null ? activeValues[path] : activeInputs[Number(slot)];
  if (swatch !== null && !isColorCss(value)) return;
  const text = swatch === null ? String(value ?? "") : value.slice(0, 7);
  if (field.value !== text) field.value = text;
}

export function showValues(driver, first, peer) {
  const rows = Object.entries(first.values).map(([name, value]) => [name, format(value)]);
  first.inputs.forEach((v, i) => { if (v !== null) rows.push([driver.inputs[i].name, format(v)]); });
  if (first.events.length) rows.push(["事件", first.events.join("、")]);
  if (first.focus) rows.push(["键盘焦点", "已进入画板"]);
  if (!rows.length) rows.push(["语义节点", String(first.nodes.length)]);
  const diff = peer && difference(observation(first), observation(peer));
  const facts = $("responseFacts");
  if (!presentFacts || factsRoot !== facts) {
    presentFacts = bindView(mountResponseFacts);
    factsRoot = facts;
  }
  presentFacts(JSON.stringify(rows), diff ? "差异 · " + diff.field : peer ? "当前观测一致" : "", Boolean(diff));
  activeInputs = first.inputs;
  activeValues = first.values;
  for (const field of $("inputs").querySelectorAll("input")) {
    if (field !== document.activeElement) syncField(field);
  }
  for (const button of $("inputs").querySelectorAll("button[data-boolean-path]")) {
    const value = first.values[button.getAttribute("data-boolean-path")];
    if (typeof value === "boolean") button.setAttribute("aria-pressed", String(value));
  }
}

export function inputControls(driver, send) {
  const zero = { op: "advance", seconds: 0 };
  const root = $("inputs");
  if (!presentInputs || inputRoot !== root) {
    presentInputs = bindView(mountInputFields);
    inputRoot = root;
    root.addEventListener("focusout", ({ target }) => {
      if (target.matches("input")) syncField(target);
    });
  }
  const snapshot = driver.read();
  activeInputs = snapshot.inputs;
  activeValues = snapshot.values;
  function watched(paths, accepts) {
    if (!driver.capabilities.includes("set") || !Array.isArray(paths)) return [];
    return paths.filter(path =>
      Object.hasOwn(snapshot.values, path) && accepts(snapshot.values[path]));
  }
  const booleanPaths = watched(driver.booleanPaths, value => typeof value === "boolean");
  const colorPaths = watched(driver.colorPaths, isColorCss);
  const numberPaths = watched(driver.numberPaths, Number.isFinite);
  const optionsFor = path => Object.hasOwn(driver.numberOptions ?? {}, path)
    ? driver.numberOptions[path] : undefined;
  const specs = driver.inputs.map(({ kind, name, range }, index) => ({
    kind, name, value: String(activeInputs[index] ?? ""), range: (range ?? []).map(String),
  }));
  for (const path of booleanPaths) {
    specs.push({
      kind: "boolean-property", name: path,
      value: String(snapshot.values[path]), range: [],
    });
  }
  for (const path of colorPaths) {
    const value = snapshot.values[path];
    specs.push({
      kind: "color-property", name: path, value, swatch: value.slice(0, 7), range: [],
    });
  }
  for (const path of numberPaths) {
    const options = optionsFor(path);
    specs.push({
      kind: "number-property", name: path, value: String(snapshot.values[path]), range: [],
      ...(Number.isInteger(options) ? { options } : {}),
    });
  }
  presentInputs(JSON.stringify(specs));
  const change = (index, value) => send([{ op: "input", index, value }, zero]);
  const advertised = (key, path) => driver.capabilities.includes("set") &&
    Array.isArray(driver[key]) && driver[key].includes(path);
  function commitNumber(field) {
    const path = field.getAttribute("data-number-path");
    if (!advertised("numberPaths", path) || field.value === "") return;
    const values = driver.read().values;
    if (!Object.hasOwn(values, path) || !Number.isFinite(values[path])) return;
    const value = field.valueAsNumber;
    if (!Number.isFinite(value) || !Number.isFinite(Math.fround(value))) return;
    if (Number.isInteger(optionsFor(path)) &&
        (!Number.isInteger(value) || value < 0 || value > 2147483647)) return;
    send([{ op: "set", kind: "number", path, value }, zero]);
  }
  function commitColor(field) {
    const swatch = field.getAttribute("data-color-swatch");
    const path = swatch ?? field.getAttribute("data-color-path");
    if (!advertised("colorPaths", path)) return;
    const values = driver.read().values;
    if (!Object.hasOwn(values, path) || !isColorCss(values[path])) return;
    const current = values[path];
    // Why: native color inputs expose RGB only and can emit both input and change.
    const value = swatch === null ? field.value : field.value.toLowerCase() + current.slice(7);
    if (!isColorCss(value) || value === current) return;
    send([{ op: "set", kind: "color", path, value }, zero]);
  }
  root.onchange = ({ target }) => {
    if (target.matches("input[data-slot]")) change(Number(target.dataset.slot), target.valueAsNumber);
    else if (target.matches("input[data-number-path]")) commitNumber(target);
    else if (target.matches("input[data-color-path],input[data-color-swatch]")) commitColor(target);
  };
  root.oninput = ({ target }) => {
    if (target.matches("input[data-color-swatch]")) commitColor(target);
  };
  root.onclick = ({ target }) => {
    const button = target.closest("button[data-boolean-path]");
    if (button) {
      const path = button.getAttribute("data-boolean-path");
      if (!advertised("booleanPaths", path)) return;
      const values = driver.read().values;
      const current = values[path];
      if (!Object.hasOwn(values, path) || typeof current !== "boolean") return;
      send([{ op: "set", kind: "boolean", path, value: !current }, zero]);
      return;
    }
    const machine = target.closest("button[data-input]");
    if (!machine) return;
    const index = Number(machine.dataset.input);
    const kind = driver.inputs[index]?.kind;
    if (kind && kind !== "number") change(index, kind === "trigger" || !driver.read().inputs[index] ? 1 : 0);
  };
  $("extra").hidden = !driver.capabilities.includes("focusNext");
  for (const [id, op] of [["focusBack", "focusPrevious"], ["focusForward", "focusNext"], ["blur", "clearFocus"]]) {
    $(id).onclick = () => send([{ op }, zero]);
  }
  $("entry").onsubmit = e => {
    e.preventDefault();
    const field = $("text");
    if (!field.value) return;
    send([{ op: "text", text: field.value }, zero]);
    field.value = "";
  };
  return specs.length;
}
