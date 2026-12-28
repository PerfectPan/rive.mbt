import { standalonePage } from "../../packages/aot/page.mjs";
import { backend } from "../../packages/host/runtime.mjs";
import { MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { fallbackMode, modeNotice, unsupportedLabel } from "../../packages/host/mode-guidance.mjs";
import { mountControls } from "../../packages/lab/controls.mjs";
import { MAX_STEPS, MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";
import { hint, installAnalysis } from "./analysis.mjs";
import { examples, describeAsset, selection, engineFor, titles, download } from "./documents.mjs";
import { byId as $, button, tag, size } from "./elements.mjs";
import { inputControls, showValues } from "./inputs.mjs";
import { stage } from "./stage.mjs";
import { showPixels } from "./pixels.mjs";
import { checkedTrace, packPage, unpackPage } from "./reproduction.mjs";
import { canAutoFallback, checkSelection, drawTimeline, labMode, playback } from "./timeline.mjs";

let live, busy = false;
const controls = mountControls($("controls"), send);
const { pause, animate } = playback(() => live, seek, send, showError);
const scene = () => ({ primary: live.views[0], trace: live.views[0].trace() });

function showError(error) {
  $("errorText").textContent = error.message || String(error);
  $("alert").hidden = false;
}

async function task(fn, caption = "加载中") {
  if (busy) return;
  pause();
  busy = true;
  $("alert").hidden = true;
  $("busy").textContent = caption;
  document.querySelector("main").inert = true;
  try {
    if (caption !== "加载中") await new Promise(resolve => setTimeout(resolve, 24));
    await fn();
  } catch (error) {
    showError(error);
    if (live) {
      syncNavigation();
      drawTimeline(live, seek);
    }
  } finally {
    document.querySelector("main").inert = false;
    $("busy").textContent = "";
    busy = false;
  }
}

function syncNavigation() {
  const { asset, log, runtime, views } = live;
  const board = asset.boards[log.board];
  $("title").textContent = asset.name;
  $("meta").textContent = board.width + " × " + board.height + "  ·  " + size(asset.bytes.length);
  $("board").replaceChildren(...asset.boards.map((b, i) => new Option(b.name || "画板 " + (i + 1), String(i))));
  $("board").value = log.board;
  $("board").hidden = asset.boards.length === 1;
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
  const notice = moonbit ? modeNotice(board, { machine: log.machine, clip: log.clip }, log.board) : "";
  $("modeNotice").textContent = notice;
  $("modeNotice").hidden = !notice;
  $("split").checked = views.length > 1;
  $("pixels").hidden = !live.pair;
  $("settleControl").hidden = !views[0].driver.inputs.length;
  $("hoverControl").hidden = !views.every(v => v.driver.capabilities.includes("pointerMove"));
  for (const el of $("engines").children) el.setAttribute("aria-pressed", String(el.dataset.engine === runtime));
  for (const el of $("samples").children) el.setAttribute("aria-pressed", String(el.dataset.id === asset.id));
  const details = {
    moonbit: "MoonBit · " + (backend === "wasm-gc" ? "Wasm-GC" : "JavaScript"),
    official: "Rive Canvas Advanced · 2.59.0",
    aot: "仅使用本次编译的独立 JS 模块",
  };
  $("engineNote").textContent = details[runtime];
  $("moduleBox").hidden = runtime !== "aot";
  if (runtime === "aot") $("moduleSize").textContent = size(live.module.size) + " · 未压缩";
  $("explore").disabled = log.machine === -1;
  $("sweep").disabled = log.machine === -1;
}

function refresh() {
  const [first, peer] = live.views.map(view => view.render());
  controls.update(first);
  showValues(live.views[0].driver, first, peer);
  drawTimeline(live, seek);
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
  $("screens").classList.toggle("dual", pair);
  for (const view of old?.views ?? []) view.dispose();
  syncNavigation();
  inputControls(views[0].driver, send);
  refresh();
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
    if (count > MAX_STEPS) throw Error("已达记录上限，请导出后清空记录。");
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
    refresh();
    if (!playing && $("settle").checked && !$("settleControl").hidden &&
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

function sampleButton(item) {
  const b = button("", () => task(() => selectAsset(item)), "sample");
  b.dataset.id = item.id;
  b.setAttribute("aria-label", item.name);
  if (item.image) {
    const img = tag("img");
    img.src = item.image;
    img.alt = "";
    b.append(img);
  } else b.append(tag("span", ".riv", "own"));
  const text = tag("div");
  text.append(tag("b", item.name), tag("small", item.topic));
  b.append(text);
  return b;
}

function insertLocal(item) {
  $("samples").querySelector('[data-id="local"]')?.remove();
  const b = sampleButton(item);
  b.setAttribute("aria-pressed", "true");
  $("samples").prepend(b);
  $("total").textContent = $("samples").children.length;
}

function loadFile(file) {
  if (!file) return;
  task(async () => {
    if (!file.name.toLowerCase().endsWith(".riv") || file.size > MAX_FILE_BYTES) {
      throw Error("请选择不超过 16 MiB 的 .riv 文件");
    }
    const item = { id: "local", bytes: new Uint8Array(await file.arrayBuffer()), name: file.name, topic: "本地文件" };
    await selectAsset(item);
    insertLocal(item);
  });
}

$("samples").replaceChildren(...examples.map(sampleButton));
$("total").textContent = examples.length;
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
$("undo").onclick = () => task(() => install({
  ...live, ...live.backup, backup: { log: live.log, position: live.position },
}));
$("loadTrace").onclick = () => $("traceFile").click();
$("traceFile").onchange = e => {
  const file = e.target.files[0];
  e.target.value = "";
  if (!file) return;
  task(async () => {
    if (file.size > MAX_TRACE_BYTES) throw Error("记录不能超过 1 MiB");
    await replace(parseTrace(JSON.parse(await file.text())));
    hint(live.asset.id);
  });
};
$("saveTrace").onclick = () => {
  if (!live || busy) return;
  try {
    const data = checkedTrace(scene().trace);
    download(live.asset.id + ".trace.json", new Blob([data], { type: "application/json" }));
  } catch (error) { showError(error); }
};
$("savePage").onclick = () => {
  pause();
  $("confirmPage").showModal();
};
$("confirmPage").querySelector("form").onsubmit = event => {
  if (event.submitter?.value !== "save") return;
  try {
    const html = packPage(LAB_SHELL, $("program").textContent, { ...live, trace: scene().trace });
    download(live.asset.id + "-replay.html", new Blob([html], { type: "text/html" }));
  } catch (error) { showError(error); }
};
$("saveModule").onclick = () => download(live.asset.id + ".mjs", live.module);
$("saveControl").onclick = () => task(async () => {
  const html = standalonePage(new Uint8Array(await live.module.arrayBuffer()));
  download(live.asset.id + "-control.html", new Blob([html], { type: "text/html" }));
});
installAnalysis({
  current: scene,
  engine: name => engineFor(name, live.asset, live.log),
  replace, task,
});

await task(async () => {
  const record = JSON.parse($("recording").textContent);
  if (!record) return selectAsset(examples[0]);
  const { item, runtime, pair, log } = unpackPage(record, examples);
  const asset = await describeAsset(item);
  await install({ asset, log, runtime, pair });
  if (item.id === "local") insertLocal(item);
  hint(asset.id);
});
