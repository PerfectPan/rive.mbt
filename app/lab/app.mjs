import { standalonePage } from "../../packages/aot/page.mjs";
import { RIV_EXTENSION_MESSAGE } from "./error-copy.mjs";
import { backend } from "../../packages/host/runtime.mjs";
import { decodeBase64, MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { fallbackMode, modeNotice, unsupportedLabel } from "../../packages/host/mode-guidance.mjs";
import { mountControls } from "../../packages/lab/controls.mjs";
import { MAX_STEPS, MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";
import { hint, installAnalysis } from "./analysis.mjs";
import { examples, describeAsset, selection, engineFor, titles, download, compileAot } from "./documents.mjs";
import { byId as $, button, tag, size } from "./elements.mjs";
import { inputControls, showValues } from "./inputs.mjs";
import { stage } from "./stage.mjs";
import { showPixels } from "./pixels.mjs";
import { checkedTrace, packPage, unpackPage } from "./reproduction.mjs";
import { canAutoFallback, checkSelection, drawTimeline, labMode, playback } from "./timeline.mjs";
import { mountWorkbench } from "./workbench.mjs";
import { enhanceSelect, syncPicker } from "../shared/picker.mjs";
import { toggleClassicList } from "./sample-disclosure.mjs";
import { connectSiteHome } from "./navigation.mjs";

let live, busy = false;
let workbench = null;
let workbenchUpdate = 0;
const gatePair = (typeof LAB_GATE_PAIR !== "undefined" ? LAB_GATE_PAIR : []).map(decodeBase64);
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
const controls = mountControls($("controls"), send);
const { pause, animate } = playback(() => live, seek, send, showError);
const scene = () => ({ primary: live.views[0], trace: live.views[0].trace() });
enhanceSelect($("board"));
enhanceSelect($("mode"));

function showError(error) {
  $("errorText").textContent = error.message || String(error);
  $("alert").hidden = false;
}

function workbenchSnapshot() {
  return {
    asset: live?.asset ?? null,
    trace: live?.log ?? { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] },
    position: live?.position ?? 0,
    runtime: live?.runtime ?? "moonbit",
    pair: live?.pair ?? false,
    backup: Boolean(live?.backup),
    busy,
  };
}

function workbenchFailure(error) {
  const root = $("workbench");
  if (!root) return;
  const note = tag("p", "验证工具暂时不可用。请重新载入页面后再试。\n原始诊断：" + (error?.message || String(error)),
    "rounded-[10px] border border-[#e5b9aa] bg-[#f9ded3] px-[13px] py-[11px] text-label text-[#7c241d]");
  note.setAttribute("role", "alert");
  root.replaceChildren(note);
}

function updateWorkbench(immediate = false) {
  if (!workbench) return;
  const apply = () => {
    if (!workbench) return;
    try {
      workbench.update(workbenchSnapshot());
    } catch (error) {
      workbench = null;
      workbenchFailure(error);
    }
  };
  if (immediate) {
    clearTimeout(workbenchUpdate);
    workbenchUpdate = 0;
    apply();
    return;
  }
  // Continuous playback can update the scene many times per second. Keep
  // the workbench current without rebuilding focused controls every tick.
  if (workbenchUpdate) return;
  workbenchUpdate = setTimeout(() => { workbenchUpdate = 0; apply(); }, 120);
}

async function task(fn, caption = "加载中") {
  if (busy) return false;
  pause();
  busy = true;
  updateWorkbench(true);
  $("alert").hidden = true;
  $("busy").textContent = caption;
  document.querySelector("main").inert = true;
  try {
    if (caption !== "加载中") await new Promise(resolve => setTimeout(resolve, 24));
    await fn();
    return true;
  } catch (error) {
    showError(error);
    if (live) {
      syncNavigation();
      drawTimeline(live, seek);
    }
    return false;
  } finally {
    document.querySelector("main").inert = false;
    $("busy").textContent = "";
    busy = false;
    updateWorkbench(true);
  }
}

function syncNavigation() {
  const { asset, log, runtime, views } = live;
  const board = asset.boards[log.board];
  $("title").textContent = asset.name;
  $("meta").textContent = board.width + " × " + board.height + "  ·  " + size(asset.bytes.length);
  $("board").replaceChildren(...asset.boards.map((b, i) => new Option(b.name || "画板 " + (i + 1), String(i))));
  $("board").value = log.board;
  const singleBoard = asset.boards.length === 1;
  $("board").hidden = singleBoard;
  $("boardField").hidden = singleBoard;
  syncPicker($("board"));
  const moonbit = runtime === "moonbit";
  $("mode").replaceChildren(
    ...board.machines.map((m, i) => {
      const name = m.name || "状态机 " + (i + 1);
      const detail = moonbit && m.unsupported ? "（" + unsupportedLabel(m.unsupported) + "，暂不可用）" : "";
      const item = new Option("状态机 · " + name + detail, "m" + i);
      item.disabled = moonbit && !!m.unsupported;
      return item;
    }),
    ...board.timelines.map((c, i) => new Option("时间线 · " + c.name, "c" + i)),
    new Option("静态画板", "static"));
  $("mode").value = log.machine >= 0 ? "m" + log.machine : log.clip >= 0 ? "c" + log.clip : "static";
  syncPicker($("mode"));
  const notice = moonbit ? modeNotice(board, { machine: log.machine, clip: log.clip }, log.board) : "";
  $("modeNotice").textContent = notice;
  $("modeNotice").hidden = !notice;
  $("split").checked = views.length > 1;
  $("pixels").hidden = !live.pair;
  $("settleControl").hidden = !views[0].driver.inputs.length;
  $("hoverControl").hidden = !views.every(v => v.driver.capabilities.includes("pointerMove"));
  for (const el of $("engines").children) el.setAttribute("aria-pressed", String(el.dataset.engine === runtime));
  for (const el of $("samples").querySelectorAll(".sample")) el.setAttribute("aria-pressed", String(el.dataset.id === asset.id));
  const details = {
    moonbit: "MoonBit · " + (backend === "wasm-gc" ? "Wasm-GC" : "JavaScript"),
    official: "官方 SDK · Rive Canvas Advanced 2.59.0",
    aot: "仅使用本次编译的独立 JS 模块",
  };
  $("engineNote").textContent = details[runtime];
  $("moduleBox").hidden = runtime !== "aot";
  if (runtime === "aot") $("moduleSize").textContent = size(live.module.size) + " · 未压缩";
  $("explore").disabled = log.machine === -1;
  $("sweep").disabled = log.machine === -1;
}

function refresh(markStep = false) {
  const [first, peer] = live.views.map(view => view.render());
  controls.update(first);
  showValues(live.views[0].driver, first, peer);
  drawTimeline(live, seek, markStep);
  const interactionCount = $("controls").children.length + $("inputs").children.length;
  $("responseHint").hidden = interactionCount === 0;
  if (interactionCount) {
    $("responseJump").textContent = "交互 " + interactionCount + " ↓";
    $("responseJump").setAttribute("aria-label", "查看语义与输入（" + interactionCount + " 项）");
  }
}

async function install({ asset, log, runtime, pair = false, position = log.steps.length, backup = null }) {
  const trace = parseTrace(log);
  checkSelection(asset, trace, runtime);
  const views = [];
  const runtimes = pair ? [runtime, runtime === "official" ? "moonbit" : "official"] : [runtime];
  let pending;
  try {
    for (const name of runtimes) {
      pending = name;
      const engine = await engineFor(name, asset, trace);
      const view = await stage(engine, trace, position, asset.boards[trace.board], send);
      views.push(view);
      view.caption.hidden = !pair;
      view.render();
    }
  } catch (error) {
    for (const view of views) view.dispose();
    throw Error(titles[pending] + " · " + error.message, { cause: error });
  }
  const old = live;
  if (old?.asset !== asset) $("settle").checked = ["signal", "airship"].includes(asset.id);
  if (old?.asset !== asset || old.log.board !== log.board || old.log.machine !== log.machine) {
    const machine = asset.boards[log.board].machines[log.machine];
    $("hover").checked = Boolean(machine?.listeners.some(l => [0, 1, 4].includes(l.event)));
  }
  live = { asset, log: trace, position, runtime, pair, backup, views,
    module: runtime === "aot" ? asset.artifact.blob : null };
  $("screens").replaceChildren(...views.map(v => v.figure));
  $("screens").toggleAttribute("data-dual", pair);
  for (const view of old?.views ?? []) view.dispose();
  syncNavigation();
  inputControls(views[0].driver, send);
  refresh(old?.asset === asset && old.position !== position);
  updateWorkbench(true);
}

function seek(position) {
  return task(() => install({ ...live, position }));
}

async function replace(log, pair = live.pair) {
  const backup = { log: live.log, position: live.position };
  await install({ ...live, log, position: log.steps.length, pair, backup });
}

function send(steps, playing = false) {
  if (busy) return false;
  const { log, position, views } = live;
  if (!playing && position < log.steps.length) pause();
  const count = position + steps.length;
  try {
    if (count > MAX_STEPS) throw Error(`已达 ${MAX_STEPS} 步记录上限，请导出记录后清空再继续。`);
    let handled;
    for (const step of steps) {
      for (const [i, view] of views.entries()) {
        const result = view.record(step);
        if (i === 0 && handled === undefined) handled = result;
      }
    }
    if (!playing && position < log.steps.length) {
      live.backup = { log, position };
      live.log = { ...log, steps: log.steps.slice(0, position) };
    }
    if (count > live.log.steps.length) live.log.steps.push(...steps);
    live.position = count;
    refresh(!playing && steps[0]?.op !== "pointerMove" && steps[0]?.op !== "scroll");
    updateWorkbench(!playing);
    if (!playing && !reducedMotion.matches && $("settle").checked && !$("settleControl").hidden &&
        steps.some(s => s.op === "input" || s.op === "pointerUp")) animate();
    return handled !== false;
  } catch (error) {
    // If a secondary backend rejected an action, both instances must go
    // back to the last shared prefix before more commands are accepted.
    task(async () => {
      await install({ ...live, log, position });
      showError(error);
    });
    return false;
  }
}

async function selectAsset(item) {
  const asset = await describeAsset(item);
  const log = selection(asset, 0, fallbackMode(asset.boards[0]));
  await install({ asset, log, runtime: "moonbit" });
  hint(asset.id);
}

function confirmSwitch(action = "切换") {
  if (!live?.log.steps.length && !live?.backup) return true;
  pause();
  return window.confirm(`${action}后会清除当前操作记录和备份分支。若要保留，请取消并先导出记录。确定${action}？`);
}

function chooseSample(item) {
  if (busy || live?.asset.id === item.id || !confirmSwitch()) return false;
  return task(() => selectAsset(item));
}

async function openSample(id) {
  const item = examples.find(entry => entry.id === id);
  if (!item) throw Error("找不到这个样本，请从样本区重新选择。");
  return chooseSample(item);
}

function sampleButton(item) {
  const classic = item.featured === false;
  const b = button("", () => chooseSample(item),
    "sample group relative flex w-full items-center gap-2.5 overflow-hidden rounded-[10px] text-left " +
    "aria-pressed:border-accent aria-pressed:bg-accent-soft mobile:gap-1 " +
    (classic
      ? "min-h-[60px] bg-transparent p-1.5 enabled:hover:bg-accent-soft"
      : "min-h-[62px] p-2 mobile:min-h-0 mobile:flex-col mobile:items-stretch mobile:p-1"));
  b.dataset.id = item.id;
  b.setAttribute("aria-label", item.name + " · " + item.topic);
  const thumbnail = "aspect-[16/10] w-auto max-w-[76px] flex-none rounded-md bg-[#e6dfd1] object-cover mobile:h-11 " +
    (classic ? "basis-[26%] mobile:max-w-16 mobile:basis-[28%]" : "basis-[30%] mobile:w-full mobile:max-w-none mobile:basis-auto");
  if (item.image) {
    const img = tag("img", undefined, thumbnail +
      " motion-safe:transition-transform motion-safe:duration-160 motion-safe:ease-out motion-safe:group-hover:scale-104");
    img.src = item.image;
    img.alt = "";
    b.append(img);
  } else b.append(tag("span", ".riv", thumbnail + " grid place-items-center font-mono text-label"));
  const check = tag("span", "",
    "check-mark pointer-events-none absolute top-1.5 left-1.5 z-1 grid size-[18px] place-items-center rounded-full " +
    "bg-accent text-surface opacity-0 ring-2 ring-surface group-aria-pressed:opacity-100 mobile:top-1 mobile:left-1 mobile:size-4 " +
    "motion-safe:scale-60 motion-safe:group-aria-pressed:scale-100 motion-safe:[transition:opacity_110ms,scale_180ms_var(--ease-out)]");
  check.setAttribute("aria-hidden", "true");
  const text = tag("div", undefined, "grid min-w-0 gap-[3px]");
  text.append(
    tag("b", item.name, "line-clamp-2 text-label leading-[1.3] font-[650] mobile:line-clamp-1 mobile:leading-tight" +
      (classic ? "" : " mobile:text-caption")),
    tag("small", item.topic, "truncate text-fine mobile:hidden"),
  );
  b.append(check, text);
  return b;
}

function syncSampleCount() {
  const featured = $("featured").querySelectorAll(".sample:not([data-id=\"local\"])").length;
  const classic = $("classicList").children.length;
  const local = $("featured").querySelector('[data-id="local"]') ? " · 本地文件" : "";
  $("total").textContent = featured + " 个精选 · " + classic + " 个经典" + local;
}

function insertLocal(item) {
  $("samples").querySelector('[data-id="local"]')?.remove();
  const b = sampleButton(item);
  for (const el of $("samples").querySelectorAll(".sample")) el.setAttribute("aria-pressed", "false");
  b.setAttribute("aria-pressed", "true");
  $("featured").prepend(b);
  syncSampleCount();
}

function loadFile(file) {
  if (!file) return;
  task(async () => {
    if (!file.name.toLowerCase().endsWith(".riv")) {
      throw Error(RIV_EXTENSION_MESSAGE);
    }
    if (file.size > MAX_FILE_BYTES) {
      throw Error("文件超过 16 MiB 上限，无法打开。请换用更小的 .riv 文件。");
    }
    const item = { id: "local", bytes: new Uint8Array(await file.arrayBuffer()), name: file.name, topic: "本地文件" };
    if (!confirmSwitch()) return;
    await selectAsset(item);
    insertLocal(item);
  });
}

const featured = examples.filter(item => item.featured);
const legacy = examples.filter(item => !item.featured);
$("featured").replaceChildren(...featured.map(sampleButton));
$("classicList").replaceChildren(...legacy.map(sampleButton));
syncSampleCount();
connectSiteHome($("siteHome"), location, () => confirmSwitch("返回首页"));
$("moreSamples").onclick = () => toggleClassicList($("classicList"), $("moreSamples"));
$("pick").onclick = () => $("file").click();
$("file").onchange = e => { loadFile(e.target.files[0]); e.target.value = ""; };
document.ondragover = e => e.preventDefault();
document.ondrop = e => { e.preventDefault(); loadFile(e.dataTransfer.files[0]); };
$("pixels").onclick = () => {
  pause();
  try { showPixels(live.views); } catch (error) { showError(error); }
};
$("help").onclick = () => $("guide").showModal();
$("dismiss").onclick = () => { $("alert").hidden = true; };

function selectMode(board, requested) {
  task(async () => {
    const automatic = canAutoFallback({
      runtime: live.runtime, pair: live.pair, steps: live.log.steps.length, backup: live.backup,
    });
    const mode = labMode(live.asset.boards[board], requested, automatic);
    const current = live.log;
    if (current.board === board && current.machine === mode.machine && current.clip === mode.clip) return;
    if (!confirmSwitch()) return syncNavigation();
    const log = selection(live.asset, board, mode);
    await install({ ...live, log, position: 0, backup: null });
    hint(live.asset.id);
  });
}
$("board").onchange = e => selectMode(+e.target.value);
$("mode").onchange = e => {
  const v = e.target.value;
  selectMode(live.log.board, {
    machine: v[0] === "m" ? +v.slice(1) : -1,
    clip: v[0] === "c" ? +v.slice(1) : -1,
  });
};

for (const el of $("engines").children) el.onclick = () => task(async () => {
  await install({ ...live, runtime: el.dataset.engine });
  hint(live.asset.id);
});
$("split").onchange = e => task(() => install({ ...live, pair: e.target.checked }));
$("clear").onclick = () => task(() => replace({ ...live.log, steps: [] }));
function restoreBackup() {
  if (!live?.backup || busy) return Promise.resolve(false);
  return task(() => install({
    ...live, ...live.backup, backup: { log: live.log, position: live.position },
  }));
}
$("undo").onclick = () => { restoreBackup(); };
$("loadTrace").onclick = () => $("traceFile").click();
$("traceFile").onchange = e => {
  const file = e.target.files[0];
  e.target.value = "";
  if (!file) return;
  task(async () => {
    if (file.size > MAX_TRACE_BYTES) {
      throw Error("记录文件超过 1 MiB 上限，请换用较小的记录，或先回到较早步骤再导出。");
    }
    let text;
    try {
      text = await file.text();
    } catch (error) {
      throw Error("无法读取记录，请重新选择 JSON 文件。", { cause: error });
    }
    let log;
    try {
      log = parseTrace(JSON.parse(text));
    } catch (error) {
      throw Error("记录格式不符，请选择由 Rive Lab 导出的 JSON 文件。", { cause: error });
    }
    await replace(log);
    hint(live.asset.id);
  });
};
function exportTrace() {
  if (!live) throw Error("当前没有已加载素材，无法导出记录。");
  if (busy) throw Error("正在处理其他操作，请稍后再导出记录。");
  const data = checkedTrace(scene().trace);
  const name = live.asset.id + ".trace.json";
  download(name, new Blob([data], { type: "application/json" }));
  return name;
}
let pageNotify = null;
$("confirmPage").addEventListener("close", () => {
  const dialog = $("confirmPage");
  const value = dialog.returnValue || "";
  const outcome = value.startsWith("started:") ? "started" : value === "failed" ? "failed" : "cancelled";
  const name = outcome === "started" ? value.slice(8) : "";
  const notify = pageNotify;
  pageNotify = null;
  notify?.({ outcome, name });
});
$("confirmPage").querySelector("form").onsubmit = event => {
  event.preventDefault();
  const dialog = $("confirmPage");
  if (event.submitter?.value !== "save") {
    dialog.close("cancelled");
    return;
  }
  try {
    const html = packPage(LAB_SHELL, $("program").textContent, { ...live, trace: scene().trace });
    const name = live.asset.id + "-replay.html";
    download(name, new Blob([html], { type: "text/html" }));
    dialog.close("started:" + name);
  } catch (error) {
    showError(error);
    dialog.close("failed");
  }
};
function exportPage(notify = null) {
  if (!live) {
    showError(Error("当前没有已加载素材，无法保存复现页。"));
    notify?.({ outcome: "unavailable" });
    return;
  }
  if (busy) {
    notify?.({ outcome: "unavailable" });
    return;
  }
  pause();
  const dialog = $("confirmPage");
  dialog.returnValue = "";
  pageNotify = notify;
  try {
    dialog.showModal();
  } catch (error) {
    pageNotify = null;
    showError(error);
    notify?.({ outcome: "unavailable" });
  }
}
$("saveTrace").onclick = () => {
  try { exportTrace(); } catch (error) { showError(error); }
};
$("savePage").onclick = () => exportPage();
$("saveModule").onclick = () => download(live.asset.id + ".mjs", live.module);
$("saveControl").onclick = () => task(async () => {
  const html = standalonePage(new Uint8Array(await live.module.arrayBuffer()));
  download(live.asset.id + "-control.html", new Blob([html], { type: "text/html" }));
});
try {
  workbench = mountWorkbench($("workbench"), {
    current: workbenchSnapshot,
    gatePair,
    engineFor,
    compileAot: async (asset, trace) => compileAot(asset, trace),
    download,
    restoreBackup,
    exportTrace,
    exportPage,
    openSample,
  });
} catch (error) {
  workbenchFailure(error);
}
installAnalysis({
  current: scene,
  engine: name => engineFor(name, live.asset, live.log),
  replace, task,
});

const initialRecord = JSON.parse($("recording").textContent);
await task(async () => {
  if (!initialRecord) return selectAsset(examples.find(item => item.featured) ?? examples[0]);
  const { item, runtime, pair, log } = unpackPage(initialRecord, examples);
  const asset = await describeAsset(item);
  await install({ asset, log, runtime, pair });
  if (item.id === "local") insertLocal(item);
  hint(asset.id);
});
