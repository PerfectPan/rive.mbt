import { byId as $, button, format, tag } from "./elements.mjs";
import { difference } from "../../packages/lab/compare.mjs";
import { observation } from "../../packages/lab/session.mjs";

export function showValues(driver, first, peer) {
  const rows = [];
  function add(label, value) {
    const row = tag("div", undefined, "flex items-baseline justify-between gap-[7px] text-caption wrap-anywhere text-muted");
    row.append(tag("span", label), tag("b", value, "max-w-[65%] text-right font-[620] text-ink"));
    rows.push(row);
  }
  for (const [name, value] of Object.entries(first.values)) add(name, format(value));
  first.inputs.forEach((v, i) => {
    if (v !== null) add(driver.inputs[i].name, format(v));
  });
  if (first.events.length) add("事件", first.events.join("、"));
  if (first.focus) add("键盘焦点", "已进入画板");
  if (!rows.length) add("语义节点", first.nodes.length);
  $("readouts").replaceChildren(...rows);
  for (const el of $("inputs").querySelectorAll("input[data-slot]")) {
    el.dataset.current = first.inputs[el.dataset.slot];
    if (el !== document.activeElement) el.value = el.dataset.current;
  }
  const diff = peer && difference(observation(first), observation(peer));
  $("indicator").toggleAttribute("data-diff", Boolean(diff));
  $("indicator").textContent = diff ? "差异 · " + diff.field : peer ? "当前观测一致" : "";
}

export function inputControls(driver, send) {
  const zero = { op: "advance", seconds: 0 };
  const slots = driver.read().inputs;
  const widgets = [];
  driver.inputs.forEach(({ kind, name, range }, index) => {
    const change = value => send([{ op: "input", index, value }, zero]);
    if (kind === "number") {
      const field = tag("input", undefined, "w-full min-w-[55px] accent-accent");
      field.type = range?.length === 2 ? "range" : "number";
      if (field.type === "range") [field.min, field.max] = range;
      field.step = "any";
      field.dataset.slot = index;
      field.value = slots[index];
      field.onblur = () => { field.value = field.dataset.current; };
      field.onchange = () => change(field.valueAsNumber);
      const label = tag("label", name, "heading");
      label.append(field);
      widgets.push(label);
    } else {
      widgets.push(button((kind === "trigger" ? "触发 " : "切换 ") + name,
        () => change(kind === "trigger" || !driver.read().inputs[index] ? 1 : 0)));
    }
  });
  $("inputs").replaceChildren(...widgets);
  $("extra").hidden = !driver.capabilities.includes("focusNext");
  for (const [id, op] of [["focusBack", "focusPrevious"], ["focusForward", "focusNext"], ["blur", "clearFocus"]]) {
    $(id).onclick = () => send([{ op }, zero]);
  }
  $("entry").onsubmit = e => {
    e.preventDefault();
    if (!$("text").value) return;
    send([{ op: "text", text: $("text").value }, zero]);
    $("text").value = "";
  };
}
