import { describePairStatus, formatValue } from "./workbench-logic.mjs";

// Presentational DOM helpers shared by the workbench shell and result views.
export function createDom(doc) {
  function make(tag, attrs = {}, children = []) {
    const node = doc.createElement(tag);
    for (const [name, value] of Object.entries(attrs)) {
      if (value === undefined || value === null || value === false) continue;
      if (name === "class") node.className = value;
      else if (name === "text") node.textContent = String(value);
      else if (name === "hidden") node.hidden = Boolean(value);
      else if (name === "disabled") node.disabled = Boolean(value);
      else if (name === "dataset") {
        for (const [key, val] of Object.entries(value)) node.dataset[key] = String(val);
      } else node.setAttribute(name, String(value));
    }
    const append = child => {
      if (child === null || child === undefined || child === false) return;
      if (Array.isArray(child)) {
        for (const item of child) append(item);
      } else {
        node.append(typeof child === "string" ? doc.createTextNode(child) : child);
      }
    };
    append(children);
    return node;
  }

  function setText(node, text) {
    const value = String(text);
    if (node.textContent !== value) node.textContent = value;
  }

  function setDisabled(node, disabled) {
    const value = Boolean(disabled);
    if (node.disabled !== value) node.disabled = value;
  }

  function setHidden(node, hidden) {
    const value = Boolean(hidden);
    if (node.hidden !== value) node.hidden = value;
  }

  const tones = {
    ok: "border-ok-edge bg-ok-soft text-ok",
    warn: "border-warn-edge bg-warn-soft text-warn",
    bad: "border-bad-edge bg-bad-soft text-bad",
  };

  function statusChip(status, label = null) {
    const info = describePairStatus(status);
    return make("span", {
      class: "wb-chip " + tones[info.tone],
      text: label ?? info.label,
    });
  }

  function factsList() {
    const dl = make("dl", { class: "wb-facts" });
    return {
      dl,
      add(label, value, mono = false) {
        const dd = make("dd", mono ? { class: "wb-mono" } : {}, String(value));
        dl.append(make("dt", {}, label), dd);
      },
    };
  }

  function diffBlock(first, leftLabel = "左", rightLabel = "右") {
    const block = make("div", { class: "grid min-w-0 gap-1.5 border-t border-line pt-[7px] group-data-[stale=true]/result:opacity-55" });
    block.append(
      make("p", {}, [
        make("strong", { text: `第 ${first.index} 步 · ${first.op} · ${first.field}` }),
      ]),
      make("p", { class: "wb-mono", text: `${leftLabel}：${formatValue(first.left)}` }),
      make("p", { class: "wb-mono", text: `${rightLabel}：${formatValue(first.right)}` }),
    );
    if (Array.isArray(first.targets) && first.targets.length) {
      const labels = first.targets.map(chain => Array.isArray(chain)
        ? chain.map(part => part.label).filter(Boolean).join(" / ")
        : "").filter(Boolean);
      if (labels.length) block.append(make("p", { class: "text-caption text-muted", text: "目标：" + labels.join(" | ") }));
    }
    return block;
  }

  function stepsDetails(title, steps) {
    const details = make("details", { class: "wb-details" });
    details.append(make("summary", { text: `${title}（${steps.length} 步）` }));
    const list = make("ol", { class: "wb-steps" });
    for (const step of steps) list.append(make("li", { class: "wb-mono", text: JSON.stringify(step) }));
    details.append(list);
    return details;
  }

  function outcomeFigure(caption) {
    const canvas = make("canvas", { class: "h-auto cursor-default rounded-md border border-line bg-paper", "aria-label": caption });
    const title = make("figcaption", { class: "text-fine leading-[1.4] text-muted", text: caption });
    const figure = make("figure", { class: "grid min-w-0 gap-[5px] rounded-lg border border-line bg-surface p-[7px] group-data-[stale=true]/result:opacity-55" }, [title, canvas]);
    return { figure, canvas, title };
  }

  // Every result starts with a hidden stale notice in the same place.
  function resultShell(resultEl) {
    resultEl.replaceChildren();
    const stale = make("p", { class: "wb-stale", hidden: true });
    resultEl.append(stale);
    resultEl.dataset.stale = "false";
    return { stale };
  }

  return {
    make,
    setText,
    setDisabled,
    setHidden,
    statusChip,
    factsList,
    diffBlock,
    stepsDetails,
    outcomeFigure,
    resultShell,
  };
}
