import { difference } from "../../packages/lab/compare.mjs";
import { observation } from "../../packages/lab/session.mjs";
import { byId as $, format } from "./elements.mjs";
import { bindView } from "./view.mjs";
import { mountInputFields, mountResponseFacts, mountRuntimePane } from "./ui/_build/js/release/build/lab.js";

export const mountInspectorRuntime = () => bindView(mountRuntimePane);
let presentFacts, presentInputs, activeInputs;

export function showValues(driver, first, peer) {
  const rows = Object.entries(first.values).map(([name, value]) => [name, format(value)]);
  first.inputs.forEach((v, i) => { if (v !== null) rows.push([driver.inputs[i].name, format(v)]); });
  if (first.events.length) rows.push(["事件", first.events.join("、")]);
  if (first.focus) rows.push(["键盘焦点", "已进入画板"]);
  if (!rows.length) rows.push(["语义节点", String(first.nodes.length)]);
  const diff = peer && difference(observation(first), observation(peer));
  presentFacts ??= bindView(mountResponseFacts);
  presentFacts(JSON.stringify(rows), diff ? "差异 · " + diff.field : peer ? "当前观测一致" : "", Boolean(diff));
  activeInputs = first.inputs;
  for (const field of $("inputs").querySelectorAll("input[data-slot]")) {
    const value = first.inputs[Number(field.dataset.slot)];
    if (field !== document.activeElement && value != null && field.value !== String(value)) field.value = String(value);
  }
}

export function inputControls(driver, send) {
  const zero = { op: "advance", seconds: 0 };
  const root = $("inputs");
  activeInputs = driver.read().inputs;
  if (!presentInputs) {
    presentInputs = bindView(mountInputFields);
    root.addEventListener("focusout", ({ target }) => {
      if (target.matches("input[data-slot]")) target.value = String(activeInputs[Number(target.dataset.slot)] ?? "");
    });
  }
  presentInputs(JSON.stringify(driver.inputs.map(({ kind, name, range }, index) => ({
    kind, name, value: String(activeInputs[index] ?? ""), range: (range ?? []).map(String),
  }))));
  const change = (index, value) => send([{ op: "input", index, value }, zero]);
  root.onchange = ({ target }) => {
    if (target.matches("input[data-slot]")) change(Number(target.dataset.slot), target.valueAsNumber);
  };
  root.onclick = ({ target }) => {
    const button = target.closest("button[data-input]");
    if (!button) return;
    const index = Number(button.dataset.input);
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
  return driver.inputs.length;
}
