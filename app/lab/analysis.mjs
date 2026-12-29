import { compare } from "../../packages/lab/compare.mjs";
import { describeDifference } from "./workbench-logic.mjs";
import { explore, sweep } from "../../packages/lab/explore.mjs";
import { selectorFor } from "../../packages/lab/selector.mjs";
import { byId as $, button, tag } from "./elements.mjs";
import { titles } from "./documents.mjs";
import { enhanceSelect } from "../shared/picker.mjs";

const output = $("results");
let scanPicker = null;

function destroyScanPicker() {
  scanPicker?.destroy();
  scanPicker = null;
}

function clearOutput(...nodes) {
  destroyScanPicker();
  output.replaceChildren(...nodes);
}

export function hint(id) {
  clearOutput(tag("p", ({
    aurora: "点击画面里的光幕模式按钮，观察状态切换。可在「静态编译」中生成独立控件。",
    reef: "点击平静、涌流、风暴或投喂，观察画面变化。",
    foundry: "调整速度或切换点火、停机，再用「静态编译」下载独立模块。",
    sky: "点击画面下方的图标，或探索三种天色之间的切换路径。",
    pulse: "点击「扫描时序」，找出同一位置在 MoonBit 与官方 SDK 中结果不同的时刻。",
    radio: "调整频率，再切到 AOT。重放记录，检查调频动画和指针。",
    airship: "点击艇身切换昼夜，按播放查看过渡。飞行和光照使用独立的时钟。",
    signal: "点击开关，再按播放查看过渡。可切到 AOT 下载独立模块。",
    orbit: "按播放查看旋转与星光。可以在任意记录位置切换运行时。",
    koi: "切到 AOT，与官方 SDK 并排查看三条鱼的动作，或导出独立模块。",
  })[id] ?? "探索路径会从起点尝试可用控件和有限的点击位置。定位分歧会从头重放当前记录。"));
}

function describeState(state) {
  const selected = state.nodes.filter(n => n.stateFlags & 2);
  return selected.map(n => n.label).join(" / ") || Object.values(state.values).map(String).join(" / ");
}

function transitions(report, load, trace) {
  const { states, edges, limitedBy } = report;
  clearOutput(tag("h3", states.length + " 个状态，" + edges.length + " 条操作"));
  const follow = edge => load({ ...trace, steps: [...states[edge.from].steps, ...edge.steps] });
  const names = states.map(s => describeState(s.state));
  const headers = [...new Set(edges.filter(e => e.target?.role === 12).map(e => e.target.label))];
  const matrix = headers.length === 3 && names.length <= 6 && names.every(Boolean) &&
    edges.length === names.length * headers.length * 2 &&
    names.every((_, i) => headers.every(h => ["tap", "pointer"].every(via =>
      edges.some(e => e.from === i && e.target?.label === h && e.via === via))));
  if (matrix) {
    output.append(tag("p", "行是起点，列是目标。点击格子重放实际指针操作。"));
    const grid = tag("div", undefined, "grid grid-cols-4 items-center gap-1 text-center [&>span]:truncate [&>span]:text-fine");
    for (const label of ["起点", ...headers]) grid.append(tag("span", label));
    for (const [i, name] of names.entries()) {
      grid.append(tag("span", name));
      for (const label of headers) {
        const pair = edges.filter(e => e.from === i && e.target.label === label);
        const pointer = pair.find(e => e.via === "pointer");
        const match = pair.every(e => e.selected);
        const b = button(match ? "✓" : "!", () => follow(pointer),
          "min-h-[30px] border-transparent p-1 text-caption enabled:hover:bg-accent-soft enabled:hover:text-accent-text " +
          (match ? "bg-[#dfeee7] text-[#145a47]" : "bg-[#f7dfd3] text-bad"));
        b.title = name + " → " + label + (match ? "，两条路径都选中目标" : "，未全部选中");
        b.setAttribute("aria-label", b.title);
        grid.append(b);
      }
    }
    output.append(grid, tag("small", "✓ 表示语义操作和指针操作后都选中了目标。"));
  } else {
    const list = tag("div", undefined, "grid gap-[5px]");
    const shown = edges.filter(e => e.change || e.selected === false);
    for (const e of shown) {
      const target = e.target?.label || e.name || (e.via === "grid"
        ? Math.round(e.steps[0].x) + ", " + Math.round(e.steps[0].y) : "");
      const end = e.to === null ? "未展开" : names[e.to] || "状态 " + e.to;
      const via = { pointer: "指针", semantic: "语义", tap: "点击", input: "输入", grid: "网格", wait: "等待" }[e.via] || e.via;
      list.append(button(e.from + " · " + via + " " + target + " → " + end, () => follow(e), "px-2 py-1.5 text-left"));
    }
    output.append(shown.length ? list : tag("p", "本轮没有观察到变化。可尝试其他控件或指定时序。"));
  }
  if (limitedBy.length) output.append(tag("small", "已达到本轮探索上限，仍可能有其他路径。"));
}

function timeControls(targets, scan) {
  const which = tag("select", undefined, "min-w-0");
  which.id = "scanTarget";
  which.setAttribute("aria-label", "扫描对象");
  targets.forEach((n, i) => which.add(new Option(n.label || "控件 " + (i + 1), String(i))));
  const group = tag("div", undefined, "grid gap-[7px]");
  const methods = tag("div", undefined, "segmented *:px-0.5 *:py-[5px] *:text-fine");
  methods.setAttribute("role", "group");
  methods.setAttribute("aria-label", "扫描方式");
  let method = "pointer";
  for (const [id, text] of [["pointer", "指针点击"], ["hold", "按住 16 ms"], ["semantic", "语义点击"]]) {
    const pick = button(text, () => {
      method = id;
      for (const node of methods.children) node.setAttribute("aria-pressed", String(node === pick));
      refresh.click();
    });
    pick.setAttribute("aria-pressed", String(id === method));
    methods.append(pick);
  }
  if (targets.length > 1) group.append(which);
  group.append(methods);
  const range = tag("div", undefined, "grid grid-cols-3 gap-1.5");
  const fields = [["起点 ms", 1450], ["终点 ms", 1550], ["间隔 ms", 2]].map(([name, n]) => {
    const label = tag("label", name, "grid gap-[3px] text-fine text-muted");
    const input = tag("input", undefined, "w-full min-w-0 px-1.5 py-1");
    input.type = "number";
    input.min = name === "间隔 ms" ? "1" : "0";
    input.value = String(n);
    label.append(input);
    range.append(label);
    return input;
  });
  const refresh = button("重新扫描", () => {
    const [start, end, interval] = fields.map(f => f.valueAsNumber);
    scan(targets[+which.value], {
      start, end, interval, via: method === "semantic" ? "semantic" : "pointer",
      hold: method === "hold" ? 16 : 0,
    });
  });
  clearOutput(group, range, refresh);
  if (targets.length > 1) scanPicker = enhanceSelect(which);
}

function timing(report, load, trace) {
  const { samples } = report;
  const changed = samples.filter(s => s.change);
  const missing = samples.filter(s => s.missing).length;
  const status = tag("h3", samples.length + " 个时点，" + changed.length + " 处差异");
  const heat = tag("div", undefined, "flex gap-px");
  const detail = tag("p");
  const show = s => {
    detail.textContent = s.ms + " ms · " + (s.change
      ? describeDifference(s.change, { left: titles[report.left], right: titles[report.right] })
      : "可比结果一致");
    for (const [i, b] of [...heat.children].entries()) b.setAttribute("aria-current", String(samples[i] === s));
    load({ ...trace, steps: s.steps }, true);
  };
  for (const s of samples) {
    const b = button("", () => show(s),
      "min-h-[34px] min-w-0 flex-1 rounded-[3px] border-0 p-0 disabled:bg-[#b8b4aa] " +
      "outline-offset-1 outline-ink hover:z-1 hover:outline-2 aria-[current=true]:z-1 aria-[current=true]:outline-2 " +
      (s.change ? "bg-accent" : "bg-[#8fc9b5]"));
    b.title = s.ms + " ms" + (s.missing ? " 缺少目标" : s.change ? " 有差异" : " 一致");
    b.setAttribute("aria-label", b.title);
    b.disabled = Boolean(s.missing);
    heat.append(b);
  }
  output.append(status, heat, detail, tag("small", "橙色为有差异的时点，绿色为一致的时点。点击时点载入操作。" +
    (missing ? "有 " + missing + " 个时点缺少目标。" : "")));
  if (changed.length) {
    const first = changed[0];
    output.append(button("重放到首个差异（" + first.ms + " ms）", () => show(first), "primary-action"));
  } else if (!missing) detail.textContent = "当前范围内没有发现可观察差异。";
}

export function installAnalysis({ current, engine, replace, task }) {
  const load = (trace, pair) => task(() => replace(trace, pair));
  $("explore").onclick = () => task(async () => {
    const { trace, primary } = current();
    const seed = { ...trace, steps: [] };
    const grid = primary.driver.read().nodes.length ? 0 : 3;
    const report = await explore(primary.engine, seed, { grid, budget: 48 });
    transitions(report, load, seed);
  }, "探索中");
  function scan(target, options) {
    return task(async () => {
      const { trace } = current(), seed = { ...trace, steps: [] };
      const right = current().primary.engine.runtime === "aot" ? "aot" : "moonbit";
      for (const child of [...output.children].slice(3)) child.remove();
      const report = await sweep(await engine("official"), await engine(right), seed, target, options);
      timing(report, load, seed);
    }, "扫描中");
  }
  $("sweep").onclick = () => {
    const { nodes } = current().primary.driver.read();
    const targets = nodes.filter(n => n.actions?.includes("tap") || n.role === 1 || n.role === 12)
      .map(n => selectorFor(nodes, n));
    if (!targets.length) {
      clearOutput(tag("p", "没有可按名称定位的点击目标，请用脉冲信标或其他带语义按钮的文件。"));
      return;
    }
    timeControls(targets, scan);
    scan(targets[0]);
  };
  $("compare").onclick = () => task(async () => {
    const { trace, primary } = current();
    const peer = primary.engine.runtime === "official" ? "moonbit" : "official";
    const result = await compare(primary.engine, await engine(peer), trace, {
      shrink: true, budget: 48, everyStep: $("everyStep").checked,
    });
    clearOutput(tag("h3", titles[result.left] + " 与 " + titles[result.right]));
    if (result.equal) {
      output.append(tag("p", "当前记录的绑定、语义状态、焦点、输入和事件未发现差异。此处不比较像素。"));
      return;
    }
    const { first, reduced } = result;
    output.append(tag("p", describeDifference(first, { left: titles[result.left], right: titles[result.right] })),
      tag("small", "第 " + first.index + " 步 · " + first.op + " · " + first.field + "：" +
        JSON.stringify(first.left) + " / " + JSON.stringify(first.right)),
      tag("p", "复现从 " + trace.steps.length + " 步缩到 " + reduced.trace.steps.length + " 步。" +
        (reduced.minimal ? "逐项删除后无法保持同一差异。" : "已达到本次尝试上限。")),
      button("载入缩减记录", () => load(reduced.trace, true), "primary-action"));
  }, "比对中");
}
