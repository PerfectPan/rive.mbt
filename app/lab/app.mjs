import { standalonePage } from "../../packages/aot/page.mjs";
import { CompileError } from "../../packages/aot/source.mjs";
import { RIV_EXTENSION_MESSAGE, aotRejection } from "./error-copy.mjs";
import { backend } from "../../packages/host/runtime.mjs";
import { decodeBase64, MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { fallbackMode, modeFromValue, modeNotice, modeValue, unsupportedLabel } from "../../packages/host/mode-guidance.mjs";
import { mountControls } from "./controls.mjs";
import { MAX_STEPS, MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";
import { hint, installAnalysis } from "./analysis.mjs";
import { examples, describeAsset, selection, engineFor, titles, download, compileAot } from "./documents.mjs";
import { byId as $, showDialog, size } from "./elements.mjs";
import { inputControls, mountInspectorRuntime, showValues } from "./inputs.mjs";
import { stage } from "./stage.mjs";
import { sceneLighting, trackLight } from "./material.mjs";
import { showPixels } from "./pixels.mjs";
import { checkedTrace, packPage, unpackPage } from "./reproduction.mjs";
import { canAutoFallback, checkSelection, labMode, playback } from "./timeline.mjs";
import { mountWorkbench } from "./workbench.mjs";
import { enhanceSelect, syncPicker } from "../shared/picker.mjs";
import { bindView } from "./view.mjs";
import { mountSamples, mountSceneHeader } from "./ui/_build/js/release/build/lab.js";
import { connectSiteHome } from "./navigation.mjs";

let live, localAsset, busy = false;
let workbench = null;
let workbenchUpdate = 0;
const gatePair = (typeof LAB_GATE_PAIR !== "undefined" ? LAB_GATE_PAIR : []).map(decodeBase64);
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
const catalog = examples.map(({ id, name, topic, image, featured }) => ({ id, name, topic, image, featured }));
const presentSamples = bindView(subscribe => mountSamples(JSON.stringify(catalog), subscribe, openSample));
const presentScene = bindView(subscribe => mountSceneHeader(subscribe, syncSelection));
const presentRuntime = mountInspectorRuntime();
const controls = mountControls($("controls"), send);
const { pause, animate, drawTimeline } = playback(() => live, seek, send, showError);
const scene = () => ({ primary: live.views[0], trace: live.views[0].trace() });
const reflect = sceneLighting($("surround"));
trackLight(document.querySelector("main"), reducedMotion);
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
  $("workbench").hidden = true;
  const note = $("workbenchFailure");
  note.textContent = "验证工具暂时不可用。请重新载入页面后再试。\n原始诊断：" + (error?.message || String(error));
  note.hidden = false;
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
    if (live && error?.cause instanceof CompileError) {
      syncRuntime(aotRejection(error.cause.message));
    } else {
      showError(error);
    }
    if (live) {
      syncSelection();
      drawTimeline();
    }
    return false;
  } finally {
    document.querySelector("main").inert = false;
    $("busy").textContent = "";
    busy = false;
    updateWorkbench(true);
  }
}

function syncSelection() {
  if (!live) return;
  $("board").value = live.log.board;
  $("mode").value = modeValue(live.log);
  $("split").checked = live.pair;
  syncPicker($("board"));
  syncPicker($("mode"));
}

function syncNavigation() {
  const { asset, log, runtime, views, pair } = live;
  const board = asset.boards[log.board];
  const moonbit = runtime === "moonbit";
  if (asset.id === "local") {
    const { id, name, topic, bytes } = asset;
    localAsset = { id, name, topic, bytes };
  }
  presentSamples(asset.id, localAsset?.name ?? "", localAsset?.topic ?? "");
  presentScene(JSON.stringify({
    title: asset.name,
    digest: asset.sha256,
    meta: board.width + " × " + board.height + "  ·  " + size(asset.bytes.length),
    boards: asset.boards.map(b => b.name),
    board: log.board,
    machines: board.machines.map(m => [m.name, moonbit && m.unsupported ? unsupportedLabel(m.unsupported) : ""]),
    clips: board.timelines.map(c => c.name),
    mode: modeValue(log),
    notice: moonbit ? modeNotice(board, log, log.board) : "",
    pair,
  }));
  $("hoverControl").hidden = !views.every(v => v.driver.capabilities.includes("pointerMove"));
  syncRuntime();
  $("explore").disabled = log.machine === -1;
  $("sweep").disabled = log.machine === -1;
}

function syncRuntime(rejection = "") {
  const { runtime } = live;
  const details = {
    moonbit: "MoonBit · " + (backend === "wasm-gc" ? "Wasm-GC" : "JavaScript"),
    official: "官方 SDK · Rive Canvas Advanced 2.59.0",
    aot: live.asset.artifact?.module?.info?.layoutOnly
      ? "画板只有布局数据。导出控件页即可查看布局框。"
      : "仅使用本次编译的独立 JS 模块",
  };
  const note = rejection ? `${rejection}\n已保留当前运行时和记录。\n${details[runtime]}` : details[runtime];
  presentRuntime(runtime, note, runtime === "aot" ? size(live.module.size) + " · 未压缩" : "");
}

function refresh(markStep = false) {
  const [first, peer] = live.views.map(view => view.render());
  reflect(live.asset.id, live.pair, live.views[0].figure, first);
  const operations = controls.update(first);
  showValues(live.views[0].driver, first, peer);
  drawTimeline(markStep, operations + live.inputCount);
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
  if (old?.asset !== asset) {
    $("settle").checked = ["signal", "airship"].includes(asset.id);
    if (old && !reducedMotion.matches) {
      $("screens").animate?.([{ opacity: .5 }, { opacity: 1 }], {
        duration: 240, easing: "cubic-bezier(.16,1,.3,1)",
      });
    }
  }
  const sameMachine = old?.asset === asset && old.log.board === log.board && old.log.machine === log.machine;
  const manualHover = sameMachine && old.manualHover;
  if (!sameMachine) {
    const machine = asset.boards[log.board].machines[log.machine];
    $("hover").checked = Boolean(machine?.listeners.some(l => [0, 1, 4].includes(l.event)));
  }
  // The compiler can discover enter/leave actions absent from the machine's
  // public listener list. Keep an explicit recording choice across rebuilds.
  if (!manualHover && runtime === "aot" && asset.artifact.module.info.hover) $("hover").checked = true;
  live = { asset, log: trace, position, runtime, pair, backup, views, manualHover,
    module: runtime === "aot" ? asset.artifact.blob : null };
  $("screens").replaceChildren(...views.map(v => v.figure));
  $("screens").toggleAttribute("data-dual", pair);
  if (!old) {
    for (const id of ["scene", "history", "inspector"]) $(id).hidden = false;
  }
  for (const view of old?.views ?? []) view.dispose();
  syncNavigation();
  live.inputCount = inputControls(views[0].driver, send);
  $("settleControl").hidden = !live.inputCount;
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
        steps.some(s => s.op === "input" || s.op === "pointerUp" ||
          (s.op === "set" && ["boolean", "color", "number"].includes(s.kind)))) animate();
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
  const item = id === "local" ? localAsset : examples.find(entry => entry.id === id);
  if (!item) throw Error("找不到这个样本，请从样本区重新选择。");
  return chooseSample(item);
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
  });
}

connectSiteHome($("siteHome"), location, () => confirmSwitch("返回首页"));
$("pick").onclick = () => $("file").click();
$("file").onchange = e => { loadFile(e.target.files[0]); e.target.value = ""; };
document.ondragover = e => e.preventDefault();
document.ondrop = e => { e.preventDefault(); loadFile(e.dataTransfer.files[0]); };
$("pixels").onclick = () => {
  pause();
  try { showPixels(live.views); } catch (error) { showError(error); }
};
$("help").onclick = () => showDialog($("guide"));
$("dismiss").onclick = () => { $("alert").hidden = true; };

function selectMode(board, requested) {
  task(async () => {
    const automatic = canAutoFallback({
      runtime: live.runtime, pair: live.pair, steps: live.log.steps.length, backup: live.backup,
    });
    const mode = labMode(live.asset.boards[board], requested, automatic);
    const current = live.log;
    if (current.board === board && current.machine === mode.machine && current.clip === mode.clip) return;
    if (!confirmSwitch()) return syncSelection();
    const log = selection(live.asset, board, mode);
    await install({ ...live, log, position: 0, backup: null });
    hint(live.asset.id);
  });
}
$("board").onchange = e => selectMode(+e.target.value);
$("mode").onchange = e => selectMode(live.log.board, modeFromValue(e.target.value));
$("hover").onchange = () => { live.manualHover = true; };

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
    showDialog(dialog);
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
  const { asset, module } = live;
  const { artifact } = asset;
  const info = artifact && artifact.blob === module && artifact.sha256 === asset.sha256
    ? artifact.module.info : undefined;
  const html = standalonePage(new Uint8Array(await module.arrayBuffer()), info);
  download(asset.id + "-control.html", new Blob([html], { type: "text/html" }));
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

await task(async () => {
  let initialRecord;
  try {
    initialRecord = JSON.parse($("recording").textContent);
  } catch (cause) {
    throw Error("复现页中的操作记录无法解析，请重新保存复现页。", { cause });
  }
  if (initialRecord === null) return selectAsset(examples.find(item => item.featured) ?? examples[0]);
  const { item, runtime, pair, log } = unpackPage(initialRecord, examples);
  const asset = await describeAsset(item);
  await install({ asset, log, runtime, pair });
  hint(asset.id);
});
