import { mountTools, mountCompiler } from "./ui/_build/js/release/build/lab.js";
import {
  runtimeLabel,
  staleFor,
  coverageKey,
  aotKey,
  historyKey,
  formatBytes,
  formatDuration,
  formatMode,
  gatePairAssets,
  validateLocalAsset,
  localPairKey,
  runBuiltinCompare,
  runLocalPair,
  runCoverage,
  runAotCompile,
  downloadAot,
  runHistoryReplay,
} from "./workbench-logic.mjs";
import { createDom } from "./workbench-ui.mjs";
import { createResults } from "./workbench-results.mjs";

const TOOLS = ["aot", "compare", "coverage", "history"];
const STALE_TEXT = "结果属于上一个文件/步骤，重新运行";

export function mountWorkbench(root, host) {
  if (!root || !root.ownerDocument) throw Error("工作台缺少挂载节点");
  if (!host || typeof host !== "object") throw Error("工作台缺少宿主接口");
  for (const name of ["current", "engineFor", "compileAot", "download", "restoreBackup", "exportTrace", "exportPage"]) {
    if (typeof host[name] !== "function") throw Error(`工作台宿主接口缺少 ${name}`);
  }
  gatePairAssets(host.gatePair);

  const doc = root.ownerDocument;
  const dom = createDom(doc);
  const { make, setText, setDisabled, setHidden } = dom;
  let snapshot = null;
  let active = "aot";
  let disposed = false;
  let coverageMode = "coverage";
  let goalKind = "target";
  let goalPath = "";
  let watchEntries = [];
  let lastWatchSignature = "";
  const local = { old: null, new: null };
  const ui = {};

  function setStatus(tool, text) {
    if (disposed) return;
    ui[tool].status = text;
    if (active === tool) {
      setText(statusEl, text);
      setHidden(statusEl, !text || text === "就绪");
    }
  }

  function setError(tool, error) {
    if (disposed) return;
    const message = error === null || error === undefined
      ? ""
      : typeof error === "string"
        ? error
        : error.message || String(error);
    ui[tool].error = message;
    if (active === tool) {
      setText(errorEl, message);
      setHidden(errorEl, !message);
    }
  }

  function clearError(tool) {
    setError(tool, null);
  }

  function actionButton(tool, label, action, handler, { primary = false, className = "" } = {}) {
    const node = make("button", {
      type: "button",
      class: "wb-btn" + (primary ? " primary-action" : "") + (className ? " " + className : ""),
      dataset: { wbAction: action },
      text: label,
    });
    node.addEventListener("click", () => {
      if (node.disabled || disposed) return;
      Promise.resolve()
        .then(handler)
        .catch(error => {
          if (!disposed) setError(tool, error);
        });
    });
    return node;
  }

  const header = make("div", { id: "wbHeader" });
  const panel = make("div", {
    id: "wbPanel",
    class: "group/panel grid min-w-0 content-start gap-2 [overflow-clip-margin:5px] motion-safe:data-resizing:animate-panel",
    role: "tabpanel",
    "aria-labelledby": "wbTab-aot",
  });
  panel.addEventListener("animationend", event => {
    if (event.animationName === "resize-panel") panel.removeAttribute("data-resizing");
  });
  const statusEl = make("p", {
    id: "wbStatus",
    class: "min-h-[1.45em] text-caption leading-[1.45] text-muted group-data-[wb-active=aot]/panel:order-1",
    role: "status",
    "aria-live": "polite",
    text: "就绪",
  });
  const errorEl = make("p", {
    id: "wbError", role: "alert", hidden: true,
    class: "rounded-md border border-bad-edge bg-bad-soft px-2.5 py-2 text-caption whitespace-pre-wrap text-bad",
  });
  const viewsSlot = make("div", { class: "grid min-w-0 gap-[7px]" });
  const actionsSlot = make("div", {
    id: "wbActions",
    class: "flex min-w-0 flex-wrap items-center gap-1.5 group-data-[wb-active=aot]/panel:hidden",
  });
  const resultSlot = make("div", {
    id: "wbResult",
    class: "grid min-w-0 gap-2 empty:hidden group-data-[wb-active=aot]/panel:hidden",
  });
  const extrasSlot = make("div", { hidden: true });
  panel.append(statusEl, errorEl, viewsSlot, actionsSlot, resultSlot, extrasSlot);
  root.replaceChildren(header, panel);

  mountTools(selectTab);
  header.addEventListener("keydown", event => {
    const current = event.target.dataset.wbTool;
    if (!current) return;
    const index = TOOLS.indexOf(current);
    let next;
    switch (event.key) {
      case "ArrowLeft": case "ArrowUp": next = (index + TOOLS.length - 1) % TOOLS.length; break;
      case "ArrowRight": case "ArrowDown": next = (index + 1) % TOOLS.length; break;
      case "Home": next = 0; break;
      case "End": next = TOOLS.length - 1; break;
      default: return;
    }
    event.preventDefault();
    const tab = doc.getElementById("wbTab-" + TOOLS[next]);
    tab.click();
    tab.focus();
  });

  for (const tool of TOOLS) {
    const viewEl = make("div", {
      class: "grid min-w-0 gap-[7px]",
      dataset: { wbView: tool },
      hidden: tool !== active,
    });
    const actionHost = make("div", { hidden: true });
    const resultHost = make("div", { hidden: true });
    viewEl.append(actionHost, resultHost);
    const actionsEl = make("div", { class: "contents" });
    const resultEl = make("div", { class: "group/result grid min-w-0 gap-2 empty:hidden" });
    ui[tool] = {
      id: tool,
      viewEl,
      actionHost,
      resultHost,
      actionsEl,
      resultEl,
      status: "就绪",
      error: "",
      extraEl: null,
      failedKey: null,
      result: null,
      stale: false,
      running: false,
      controller: null,
      runToken: 0,
      drawToken: 0,
    };
    viewsSlot.append(viewEl);
  }

  // ---- compare -----------------------------------------------------------

  const compareView = ui.compare.viewEl;
  const compareNote = make("p", {
    class: "text-caption text-muted",
    text: "独立示例使用两版结账控件，与当前画布无关。在进度达到 75% 时提交，查看哪一版触发 Success 事件。",
  });
  const localOldInfo = make("p", { class: "text-caption" });
  const localNewInfo = make("p", { class: "text-caption" });
  const localOldInput = make("input", { type: "file", id: "wbOldFile", accept: ".riv", hidden: true });
  const localNewInput = make("input", { type: "file", id: "wbNewFile", accept: ".riv", hidden: true });
  const compareRunButton = actionButton("compare", "对比内置示例", "compare-run", () => runBuiltinCompareAction(), { primary: true });
  const chooseOldButton = actionButton("compare", "选择旧版", "local-old", () => {
    if (!ui.compare.running) localOldInput.click();
  });
  const chooseNewButton = actionButton("compare", "选择新版", "local-new", () => {
    if (!ui.compare.running) localNewInput.click();
  });
  const localRunButton = actionButton("compare", "运行本地对照", "local-run", () => runLocalCompareAction());
  const localClearButton = actionButton("compare", "清除本地文件", "local-clear", () => clearLocal());
  const localDetails = make("details", { class: "wb-details grid gap-1.5" }, [
    make("summary", { text: "本地文件对照（可选）" }),
    make("p", { class: "text-caption text-muted", text: "两份 .riv 只在本机验证和比较，不上传，也不会修改当前场景与记录。每份不超过 16 MiB。" }),
    localOldInfo,
    localNewInfo,
    make("div", { class: "flex min-w-0 flex-wrap items-center gap-[5px]" }, [chooseOldButton, chooseNewButton, localRunButton, localClearButton]),
    make("p", { class: "text-caption text-muted", text: "每轮最多尝试 8 次，探索深度 1，不扫描指针网格。两份文件输入项一致时，会再尝试最多 3 组组合输入。" }),
    localOldInput,
    localNewInput,
  ]);
  compareView.append(compareNote);
  ui.compare.extraEl = localDetails;
  ui.compare.actionsEl.append(compareRunButton);

  localOldInput.addEventListener("change", () => {
    const file = localOldInput.files?.[0];
    localOldInput.value = "";
    if (file) chooseLocal("old", file);
  });
  localNewInput.addEventListener("change", () => {
    const file = localNewInput.files?.[0];
    localNewInput.value = "";
    if (file) chooseLocal("new", file);
  });

  // ---- coverage ----------------------------------------------------------

  const coverageView = ui.coverage.viewEl;
  const choiceStyle = "aria-pressed:border-accent aria-pressed:bg-accent-soft aria-pressed:text-accent-text";
  const fieldStyle = "grid min-w-0 gap-1 text-caption text-muted";
  const inputStyle = "min-h-[34px] w-full min-w-0 rounded-md px-[9px] py-1.5 text-ink pointer-coarse:min-h-10";
  const coverageCurrent = make("p", { class: "text-caption" });
  const coverageModeGroup = make("div", {
    class: "flex min-w-0 flex-wrap items-center gap-[5px]",
    role: "group",
    "aria-label": "覆盖检查方式",
  });
  const coverageModeButton = actionButton("coverage", "对照官方 SDK", "coverage-mode-coverage", () => {
    setCoverageMode("coverage");
  }, { className: choiceStyle });
  const goalModeButton = actionButton("coverage", "目标搜索", "coverage-mode-goal", () => {
    setCoverageMode("goal");
  }, { className: choiceStyle });
  coverageModeGroup.append(coverageModeButton, goalModeButton);
  const coverageBounds = make("p", {
    class: "text-caption text-muted",
    text: "使用新的 MoonBit 和官方 SDK 实例对照，每轮最多尝试 8 次。",
  });

  const goalForm = make("div", { class: "grid min-w-0 gap-1.5 border-t border-line pt-[7px]", hidden: true });
  const goalNote = make("p", {
    class: "text-caption text-muted",
    text: "从当前素材、模式和已有操作出发，寻找能让目标成立的操作。",
  });
  const goalKindGroup = make("div", { class: "flex min-w-0 flex-wrap items-center gap-[5px]", role: "group", "aria-label": "目标类型" });
  const goalKindButtons = {};
  for (const [kind, label] of [["target", "控件状态"], ["event", "事件"], ["value", "监视属性"]]) {
    const node = actionButton("coverage", label, "goal-kind-" + kind, () => setGoalKind(kind), { className: choiceStyle });
    goalKindButtons[kind] = node;
    goalKindGroup.append(node);
  }
  const targetInput = make("input", {
    type: "text", id: "wbGoalTarget", class: inputStyle, placeholder: "控件标签，例如 Night", autocomplete: "off",
  });
  const targetWrap = make("label", { class: fieldStyle }, [make("span", { text: "控件标签" }), targetInput]);
  const eventInput = make("input", {
    type: "text", id: "wbGoalEvent", class: inputStyle, placeholder: "事件名，例如 Success", autocomplete: "off",
  });
  const eventWrap = make("label", { class: fieldStyle, hidden: true }, [make("span", { text: "事件名" }), eventInput]);
  const watchChips = make("div", { class: "flex min-w-0 flex-wrap items-center gap-[5px]", id: "wbGoalWatch" });
  const goalPathText = make("span", { class: "text-caption text-muted" });
  const goalEqualsInput = make("input", {
    type: "text", id: "wbGoalEquals", class: inputStyle, placeholder: "期望值", autocomplete: "off",
  });
  const valueWrap = make("div", { class: fieldStyle, hidden: true }, [
    make("span", { text: "监视属性" }),
    watchChips,
    goalPathText,
    make("label", { class: fieldStyle }, [make("span", { text: "期望值" }), goalEqualsInput]),
  ]);
  const goalCandidates = make("div", { class: "flex min-w-0 flex-wrap items-center gap-[5px]", id: "wbGoalCandidates", hidden: true });
  goalForm.append(goalNote, goalKindGroup, targetWrap, eventWrap, valueWrap, goalCandidates);
  for (const input of [targetInput, eventInput, goalEqualsInput]) {
    input.addEventListener("input", () => clearCoverageFeedback());
  }
  coverageView.append(coverageCurrent, coverageModeGroup, coverageBounds, goalForm);

  const coverageRunButton = actionButton("coverage", "运行覆盖检查", "coverage-run", () => runCoverageAction(), { primary: true });
  const coverageCancelButton = actionButton("coverage", "取消", "coverage-cancel", () => {
    if (ui.coverage.running && ui.coverage.controller) {
      setStatus("coverage", "正在取消…");
      ui.coverage.controller.abort();
    }
  }, { className: "border-bad-edge text-bad" });
  coverageCancelButton.hidden = true;
  ui.coverage.actionsEl.append(coverageRunButton, coverageCancelButton);

  // ---- AOT ---------------------------------------------------------------

  const compiler = make("div", { id: "wbCompile" });
  ui.aot.viewEl.append(compiler);
  compiler.addEventListener("animationend", event => {
    if (event.animationName === "offer-download") compiler.classList.remove("wb-just-compiled");
  });
  let observeCompiler;
  mountCompiler(observe => {
    observeCompiler = observe;
    syncCompiler();
  }, action => {
    if (disposed || snapshot?.busy || ui.aot.running) return;
    switch (action) {
      case "aot-compile": return runAotAction();
      case "aot-download": return downloadAotAction("mjs");
      case "aot-html": return downloadAotAction("html");
      case "aot-example": return openExampleAction();
      case "aot-continue-moonbit": return continueMoonbitAction();
    }
  });

  // ---- history -----------------------------------------------------------

  const historyView = ui.history.viewEl;
  const historySummary = make("dl", { class: "wb-facts" });
  function factRow(label) {
    const value = make("dd");
    historySummary.append(make("dt", {}, label), value);
    return value;
  }
  const historyAsset = factRow("当前素材");
  const historyPosition = factRow("位置");
  const historyRuntime = factRow("运行时");
  const historyMode = factRow("模式");
  const historyBranch = factRow("原分支");
  const historyDigest = factRow("记录摘要");
  historyView.append(
    make("p", { class: "text-caption text-muted", text: "回放到当前步骤，不会改变画面和操作记录。" }),
    historySummary,
  );
  const historyReplayButton = actionButton("history", "重放记录", "history-replay", () => runHistoryReplayAction(), { primary: true });
  const historyRestoreButton = actionButton("history", "切回原分支", "history-restore", () => historyRestoreAction());
  const historyExportTraceButton = actionButton("history", "导出 JSON", "history-export-trace", () => historyExportTraceAction());
  const historyExportPageButton = actionButton("history", "保存复现页", "history-export-page", () => historyExportPageAction());
  ui.history.actionsEl.append(
    historyReplayButton,
    historyRestoreButton,
    historyExportTraceButton,
    historyExportPageButton,
  );

  // ---- shared state ------------------------------------------------------

  function selectTab(next) {
    if (disposed) return;
    if (!TOOLS.includes(next) || next === active) {
      renderChrome();
      return;
    }
    const animate = window.matchMedia?.("(prefers-reduced-motion: no-preference)").matches;
    const fromHeight = animate && panel.getBoundingClientRect().height;
    panel.removeAttribute("data-resizing");
    const previous = active;
    compiler.classList.remove("wb-just-compiled");
    ui[previous].viewEl.hidden = true;
    ui[previous].actionHost.append(ui[previous].actionsEl);
    ui[previous].resultHost.append(ui[previous].resultEl);
    active = next;
    ui[next].viewEl.hidden = false;
    actionsSlot.replaceChildren(ui[next].actionsEl);
    resultSlot.replaceChildren(ui[next].resultEl);
    if (ui[next].extraEl) {
      extrasSlot.replaceChildren(ui[next].extraEl);
      setHidden(extrasSlot, false);
    } else {
      extrasSlot.replaceChildren();
      setHidden(extrasSlot, true);
    }
    renderChrome();
    if (animate) {
      const toHeight = panel.getBoundingClientRect().height;
      if (fromHeight !== toHeight) {
        panel.style.setProperty("--panel-from", fromHeight + "px");
        panel.style.setProperty("--panel-to", toHeight + "px");
        panel.setAttribute("data-resizing", "");
      }
    }
  }

  function renderChrome() {
    const state = ui[active];
    setText(statusEl, state.status);
    setHidden(statusEl, !state.status || state.status === "就绪");
    setText(errorEl, state.error);
    setHidden(errorEl, !state.error);
    panel.setAttribute("aria-labelledby", "wbTab-" + active);
    panel.dataset.wbActive = active;
  }

  function syncStale(tool) {
    const state = ui[tool];
    const stale = staleFor(tool, state.result, snapshot);
    state.stale = stale;
    state.resultEl.dataset.stale = stale ? "true" : "false";
    const notice = state.resultEl.querySelector(".wb-stale");
    if (notice) {
      setText(notice, stale ? STALE_TEXT : "");
      setHidden(notice, !stale);
    }
  }

  function finishResult(tool) {
    syncStale(tool);
    updateControls();
  }

  function updateControls() {
    const asset = snapshot?.asset ?? null;
    const busy = Boolean(snapshot?.busy);
    setDisabled(compareRunButton, ui.compare.running);
    setDisabled(chooseOldButton, ui.compare.running);
    setDisabled(chooseNewButton, ui.compare.running);
    setDisabled(localRunButton, ui.compare.running || !local.old || !local.new);
    setDisabled(localClearButton, ui.compare.running || (!local.old && !local.new));

    setDisabled(coverageRunButton, ui.coverage.running || busy || !asset);
    setText(coverageRunButton, coverageMode === "goal" ? "运行目标搜索" : "运行覆盖检查");
    setHidden(coverageCancelButton, !ui.coverage.running);
    setDisabled(coverageCancelButton, !ui.coverage.running);
    setDisabled(coverageModeButton, ui.coverage.running);
    setDisabled(goalModeButton, ui.coverage.running);
    coverageModeButton.setAttribute("aria-pressed", coverageMode === "coverage" ? "true" : "false");
    goalModeButton.setAttribute("aria-pressed", coverageMode === "goal" ? "true" : "false");
    for (const node of goalForm.querySelectorAll("input, button")) node.disabled = ui.coverage.running;

    syncCompiler();

    setDisabled(historyReplayButton, ui.history.running || busy || !asset);
    setDisabled(historyRestoreButton, busy || !asset || !snapshot?.backup);
    setDisabled(historyExportTraceButton, busy || !asset);
    setDisabled(historyExportPageButton, busy || !asset);
  }

  function syncHistorySummary() {
    const total = snapshot?.trace?.steps?.length ?? 0;
    const position = Number.isInteger(snapshot?.position) ? snapshot.position : 0;
    const digest = snapshot?.trace?.sha256 || snapshot?.asset?.sha256 || "";
    setText(historyAsset, snapshot?.asset ? snapshot.asset.name : "未加载素材");
    setText(historyPosition, `${position} / ${total} 步`);
    setText(historyRuntime, runtimeLabel(snapshot?.runtime));
    setText(historyMode, formatMode(snapshot?.trace));
    setText(historyBranch, snapshot?.backup ? "可切回原分支" : "没有可切回的分支");
    setText(historyDigest, digest ? digest.slice(0, 12) + "…" : "—");
  }

  function syncCoverageCurrent() {
    const asset = snapshot?.asset;
    if (!asset) {
      setText(coverageCurrent, "当前没有已加载素材，覆盖检查不可用。");
      return;
    }
    const total = snapshot?.trace?.steps?.length ?? 0;
    const position = Math.min(total, Math.max(0, Number.isInteger(snapshot?.position) ? snapshot.position : total));
    const scope = position > 0 ? `使用前 ${position} 步（共 ${total} 步）` : "从起点开始";
    setText(
      coverageCurrent,
      `当前素材：${asset.name} · ${formatMode(snapshot.trace)} · ${scope}`,
    );
  }

  function syncCompiler() {
    if (!observeCompiler || disposed) return;
    const asset = snapshot?.asset;
    const { result, failedKey, running } = ui.aot;
    const failed = Boolean(asset && failedKey && failedKey === aotKey(snapshot));
    const stale = Boolean(result && staleFor("aot", result, snapshot));
    if (stale) compiler.classList.remove("wb-just-compiled");
    observeCompiler(
      asset?.name ?? "", asset ? formatMode(snapshot.trace) : "",
      asset ? formatBytes(asset.bytes.length) : "",
      Boolean(snapshot?.busy || running), failed, asset?.id !== "foundry", stale,
      result ? formatBytes(result.utf8Bytes) : "", result ? formatDuration(result.elapsedMs) : "",
      result?.details ?? "",
    );
  }

  function syncLocalInfo() {
    const describe = asset => asset
      ? `${asset.name} · ${formatBytes(asset.bytes.length)} · ${formatMode(asset)} · ${asset.sha256.slice(0, 12)}…`
      : "未选择";
    setText(localOldInfo, "旧版：" + describe(local.old));
    setText(localNewInfo, "新版：" + describe(local.new));
  }

  // ---- local pair selection ---------------------------------------------

  async function chooseLocal(side, file) {
    if (ui.compare.running) return;
    setStatus("compare", "正在验证本地文件…");
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      const asset = await validateLocalAsset({ name: file.name, size: file.size, bytes });
      if (disposed) return;
      local[side] = asset;
      clearError("compare");
      const key = localPairKey(local.old, local.new);
      if (ui.compare.result?.kind === "local" && ui.compare.result.pairKey !== key) {
        ui.compare.result = null;
        ui.compare.builtinRan = false;
        results.compare(ui.compare);
      }
      syncLocalInfo();
      setStatus("compare", local.old && local.new ? "本地文件已验证，可运行本地对照" : "本地文件已验证，请选择另一份");
      updateControls();
    } catch (error) {
      if (!disposed) {
        setError("compare", error);
        setStatus("compare", "本地文件验证失败");
      }
    }
  }

  function clearLocal() {
    if (ui.compare.running) return;
    local.old = null;
    local.new = null;
    if (ui.compare.result?.kind === "local") {
      ui.compare.result = null;
      ui.compare.builtinRan = false;
      results.compare(ui.compare);
    }
    clearError("compare");
    syncLocalInfo();
    setStatus("compare", "已清除本地文件");
    updateControls();
  }

  async function runBuiltinCompareAction() {
    if (ui.compare.running) return;
    clearError("compare");
    const state = ui.compare;
    const token = ++state.runToken;
    const controller = new AbortController();
    state.controller = controller;
    state.running = true;
    setStatus("compare", "正在比较内置示例…");
    updateControls();
    try {
      const result = await runBuiltinCompare({ host, signal: controller.signal, runtime: "official" });
      if (disposed || token !== state.runToken) return;
      state.result = result;
      state.builtinRan = true;
      setStatus("compare", result.status === "different" ? "内置示例比较完成：发现差异" : "内置示例比较完成：未发现差异");
      results.compare(state);
    } catch (error) {
      if (disposed || token !== state.runToken) return;
      if (controller.signal.aborted || error?.name === "AbortError") setStatus("compare", "已取消");
      else {
        setError("compare", error);
        setStatus("compare", "内置示例比较失败");
      }
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        state.controller = null;
        updateControls();
      }
    }
  }

  async function runLocalCompareAction() {
    if (ui.compare.running) return;
    if (!local.old || !local.new) {
      setError("compare", "请先选择旧版和新版 .riv 文件");
      return;
    }
    clearError("compare");
    const state = ui.compare;
    const token = ++state.runToken;
    const controller = new AbortController();
    state.controller = controller;
    state.running = true;
    setStatus("compare", "正在比较本地文件…");
    updateControls();
    try {
      const result = await runLocalPair({ host, left: local.old, right: local.new, signal: controller.signal });
      if (disposed || token !== state.runToken) return;
      state.result = result;
      state.builtinRan = false;
      setStatus("compare", result.status === "different" ? "本地对照完成：发现差异" : "本地对照完成：限定范围内未发现差异");
      results.compare(state);
    } catch (error) {
      if (disposed || token !== state.runToken) return;
      if (controller.signal.aborted || error?.name === "AbortError") {
        setStatus("compare", "已取消");
      } else {
        const pairKey = localPairKey(local.old, local.new);
        if (state.result?.kind === "local" && state.result.pairKey !== pairKey) {
          state.result = null;
          results.compare(state);
        }
        setError("compare", error);
        setStatus("compare", "本地对照失败");
      }
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        state.controller = null;
        updateControls();
      }
    }
  }

  // ---- coverage and goal -------------------------------------------------

  function clearCoverageFeedback() {
    if (ui.coverage.running) return;
    clearError("coverage");
    if (ui.coverage.status && ui.coverage.status !== "就绪") setStatus("coverage", "");
  }

  function setCoverageMode(mode) {
    if (ui.coverage.running) return;
    coverageMode = mode === "goal" ? "goal" : "coverage";
    setHidden(goalForm, coverageMode !== "goal");
    setText(
      coverageBounds,
      coverageMode === "goal"
        ? "使用新的 MoonBit 实例搜索，每轮最多尝试 8 次。"
        : "使用新的 MoonBit 和官方 SDK 实例对照，每轮最多尝试 8 次。",
    );
    clearCoverageFeedback();
    updateControls();
    if (!ui.coverage.result) results.coverage(ui.coverage, coverageMode);
  }

  function setGoalKind(kind) {
    if (!["target", "event", "value"].includes(kind)) return;
    goalKind = kind;
    syncGoalKind();
    clearCoverageFeedback();
  }

  function syncGoalKind() {
    for (const [kind, node] of Object.entries(goalKindButtons)) {
      node.setAttribute("aria-pressed", kind === goalKind ? "true" : "false");
    }
    setHidden(targetWrap, goalKind !== "target");
    setHidden(eventWrap, goalKind !== "event");
    setHidden(valueWrap, goalKind !== "value");
    const prop = watchEntries.find(item => item.path === goalPath);
    setText(goalPathText, prop ? `当前属性：${prop.path}（${prop.kind}）` : "当前记录没有监视属性");
    goalEqualsInput.placeholder = prop?.kind === "boolean"
      ? "true 或 false"
      : prop?.kind === "number"
        ? "数值，例如 0.5"
        : "文本或枚举值";
    for (const node of watchChips.querySelectorAll("button")) {
      node.setAttribute("aria-pressed", node.dataset.path === goalPath ? "true" : "false");
    }
  }

  function renderWatchChips() {
    watchChips.replaceChildren();
    if (!watchEntries.length) {
      watchChips.append(make("span", { class: "text-caption text-muted", text: "当前记录没有监视属性，可以改用控件状态或事件搜索。" }));
      syncGoalKind();
      return;
    }
    if (!watchEntries.some(item => item.path === goalPath)) goalPath = watchEntries[0].path;
    for (const item of watchEntries) {
      const node = make("button", {
        type: "button",
        class: "wb-choice",
        dataset: { wbAction: "goal-path", path: item.path },
        "aria-pressed": item.path === goalPath ? "true" : "false",
        text: `${item.path} · ${item.kind}`,
      });
      node.addEventListener("click", () => {
        goalPath = item.path;
        syncGoalKind();
        clearCoverageFeedback();
      });
      watchChips.append(node);
    }
    syncGoalKind();
  }

  function syncGoalWatch() {
    const watch = Array.isArray(snapshot?.trace?.watch) ? snapshot.trace.watch : [];
    const signature = JSON.stringify(watch);
    if (signature === lastWatchSignature) return;
    lastWatchSignature = signature;
    watchEntries = watch.map(item => ({ ...item }));
    if (!watchEntries.some(item => item.path === goalPath)) goalPath = watchEntries[0]?.path ?? "";
    renderWatchChips();
  }

  function buildGoal() {
    const hasCandidates = !goalCandidates.hidden && goalCandidates.children.length > 0;
    if (goalKind === "target") {
      const label = targetInput.value.trim();
      if (!label) {
        throw Error(hasCandidates ? "请输入画面中的控件标签，或选择下方候选。" : "请输入画面中的控件标签。");
      }
      return { op: "expect", kind: "selected", target: { label }, equals: true };
    }
    if (goalKind === "event") {
      const name = eventInput.value.trim();
      if (!name) {
        throw Error(hasCandidates ? "请输入画面中的事件名，或选择下方候选。" : "请输入画面中的事件名。");
      }
      return { op: "expect", kind: "event", name, equals: true };
    }
    if (!goalPath) throw Error("当前记录没有可用的监视属性，请改用控件状态或事件搜索。");
    const prop = watchEntries.find(item => item.path === goalPath);
    if (!prop) throw Error("请选择要监视的属性");
    const raw = goalEqualsInput.value.trim();
    let equals;
    if (prop.kind === "boolean") {
      if (raw !== "true" && raw !== "false") throw Error("布尔目标请输入 true 或 false");
      equals = raw === "true";
    } else if (prop.kind === "number") {
      const value = Number(raw);
      if (raw === "" || !Number.isFinite(value) || !Number.isFinite(Math.fround(value))) {
        throw Error("请输入有效的数字，例如 0.5。");
      }
      equals = value;
    } else {
      if (raw === "") throw Error("请输入期望的文本或枚举值");
      equals = raw;
    }
    return { op: "expect", kind: "value", path: goalPath, equals };
  }

  function updateGoalCandidates(result) {
    goalCandidates.replaceChildren();
    const coverage = result?.coverage;
    if (!coverage) {
      setHidden(goalCandidates, true);
      return;
    }
    const targets = [...new Set((coverage.semanticActions ?? []).map(item => item?.target?.label).filter(Boolean))].slice(0, 8);
    const events = [...new Set(coverage.events ?? [])].slice(0, 8);
    const nodes = [];
    for (const label of targets) {
      const node = make("button", {
        type: "button",
        class: "wb-choice",
        dataset: { wbAction: "goal-candidate-target" },
        "aria-label": `使用控件候选 ${label}`,
        text: `控件：${label}`,
      });
      node.addEventListener("click", () => {
        targetInput.value = label;
        setGoalKind("target");
      });
      nodes.push(node);
    }
    for (const name of events) {
      const node = make("button", {
        type: "button",
        class: "wb-choice",
        dataset: { wbAction: "goal-candidate-event" },
        "aria-label": `使用事件候选 ${name}`,
        text: `事件：${name}`,
      });
      node.addEventListener("click", () => {
        eventInput.value = name;
        setGoalKind("event");
      });
      nodes.push(node);
    }
    if (!nodes.length) {
      setHidden(goalCandidates, true);
      return;
    }
    setHidden(goalCandidates, false);
    goalCandidates.append(make("span", { class: "text-caption text-muted", text: "候选" }), ...nodes);
  }

  function clearGoalCandidates() {
    goalCandidates.replaceChildren();
    setHidden(goalCandidates, true);
  }

  async function runCoverageAction() {
    if (ui.coverage.running) return;
    const runSnapshot = snapshot;
    if (!runSnapshot?.asset) {
      setError("coverage", "当前没有已加载素材");
      return;
    }
    clearError("coverage");
    let goal = null;
    if (coverageMode === "goal") {
      try {
        goal = buildGoal();
      } catch (error) {
        setError("coverage", error);
        setStatus("coverage", "");
        return;
      }
    }
    const state = ui.coverage;
    const token = ++state.runToken;
    const controller = new AbortController();
    state.controller = controller;
    state.running = true;
    setStatus("coverage", goal ? "正在搜索目标…" : "正在检查覆盖范围…");
    updateControls();
    try {
      const result = await runCoverage({ host, snapshot: runSnapshot, goal, signal: controller.signal });
      if (disposed || token !== state.runToken) return;
      state.result = result;
      if (goal) {
        setStatus(
          "coverage",
          result.status === "reached" ? "目标搜索完成：已找到" :
            result.status === "not-found" ? "目标搜索完成：未找到" : "目标搜索结束：本轮未得出结论",
        );
      } else {
        setStatus(
          "coverage",
          result.status === "different" ? "覆盖检查完成：发现差异" :
            result.status === "no-difference" ? "覆盖检查完成：限定范围内一致" : "覆盖检查结束：达到本轮上限",
        );
      }
      results.coverage(state, coverageMode);
    } catch (error) {
      if (disposed || token !== state.runToken) return;
      if (controller.signal.aborted || error?.name === "AbortError") {
        setStatus("coverage", "已取消");
      } else {
        setError("coverage", error);
        setStatus("coverage", goal ? "目标搜索失败" : "覆盖检查失败");
      }
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        state.controller = null;
        updateControls();
      }
    }
  }

  // ---- AOT ---------------------------------------------------------------

  async function runAotAction() {
    if (ui.aot.running) return;
    if (!snapshot?.asset) {
      setError("aot", "当前没有已加载素材");
      return;
    }
    clearError("aot");
    const state = ui.aot;
    const runSnapshot = snapshot;
    const token = ++state.runToken;
    state.running = true;
    compiler.classList.remove("wb-just-compiled");
    setStatus("aot", "正在编译当前控件…");
    updateControls();
    try {
      const result = await runAotCompile({ host, snapshot: runSnapshot });
      if (disposed || token !== state.runToken) return;
      result.details = JSON.stringify({ mode: result.mode, chars: result.chars, info: result.info }, null, 2);
      state.result = result;
      state.failedKey = null;
      if (active === "aot" && !staleFor("aot", result, snapshot)) compiler.classList.add("wb-just-compiled");
      setStatus("aot", "");
    } catch (error) {
      if (disposed || token !== state.runToken) return;
      state.result = null;
      const raw = error?.message || String(error);
      state.failedKey = aotKey(runSnapshot);
      const detail = /[\u4e00-\u9fff]/.test(raw)
        ? raw
        : "当前素材无法用 AOT 编译，可能包含暂不支持的结构。\n原始诊断：" + raw;
      setError(
        "aot",
        detail + "\n当前素材与记录保持不变。可继续使用 MoonBit 查看与重放。",
      );
      setStatus("aot", "编译未通过");
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        updateControls();
      }
    }
  }

  function downloadAotAction(format) {
    const result = ui.aot.result;
    const asset = snapshot?.asset;
    if (!result || !asset || result.scope !== "aot" || staleFor("aot", result, snapshot)) return;
    clearError("aot");
    try {
      const name = downloadAot({ host, asset, result, format });
      setStatus("aot", `已发起下载 ${name}`);
    } catch (error) {
      setError("aot", error);
      setStatus("aot", "下载未发起");
    }
  }

  async function openExampleAction() {
    const opener = typeof host.openSample === "function"
      ? host.openSample
      : typeof host.selectSample === "function"
        ? host.selectSample
        : null;
    if (!opener) {
      setStatus("aot", "请在「精选样本」中选择「铸造车间」。它使用 AOT 支持的结构。");
      return;
    }
    clearError("aot");
    try {
      const opened = await opener.call(host, "foundry");
      if (disposed) return;
      if (opened === true) setStatus("aot", "已打开可编译示例「铸造车间」");
      else setStatus("aot", "未确认打开可编译示例，请从「精选样本」选择「铸造车间」。");
    } catch (error) {
      if (!disposed) setError("aot", error);
    }
  }

  async function continueMoonbitAction() {
    clearError("aot");
    const setter = typeof host.useRuntime === "function"
      ? host.useRuntime
      : typeof host.setRuntime === "function"
        ? host.setRuntime
        : typeof host.selectRuntime === "function"
          ? host.selectRuntime
          : null;
    if (!setter) {
      if (snapshot?.runtime === "moonbit") {
        setStatus("aot", "当前已在 MoonBit，可继续查看与重放。");
      } else {
        setStatus("aot", "请在「运行时」选择 MoonBit。当前素材与记录保持不变。");
      }
      return;
    }
    try {
      await setter.call(host, "moonbit");
      if (!disposed) setStatus("aot", "已切换到 MoonBit");
    } catch (error) {
      if (!disposed) setError("aot", error);
    }
  }

  // ---- history -----------------------------------------------------------

  async function historyRestoreAction() {
    clearError("history");
    try {
      const restored = await host.restoreBackup();
      if (disposed) return;
      if (restored === true) setStatus("history", "已切回原分支");
      else setStatus("history", "未切回原分支，当前记录没有改变。");
    } catch (error) {
      if (!disposed) {
        setError("history", error);
        setStatus("history", "切回原分支失败");
      }
    }
  }

  async function historyExportTraceAction() {
    clearError("history");
    try {
      const name = await host.exportTrace();
      if (disposed) return;
      if (typeof name === "string" && name) setStatus("history", `已发起下载 ${name}`);
      else setStatus("history", "未导出记录，请稍后再试。");
    } catch (error) {
      if (!disposed) {
        setError("history", error);
        setStatus("history", "导出记录失败");
      }
    }
  }

  function historyExportPageAction() {
    clearError("history");
    setStatus("history", "等待确认是否保存复现页");
    try {
      host.exportPage(result => {
        if (disposed) return;
        if (result?.outcome === "started") {
          setStatus("history", result.name ? `已发起下载 ${result.name}` : "已发起下载复现页");
        } else if (result?.outcome === "failed") {
          setStatus("history", "保存复现页失败");
        } else if (result?.outcome === "unavailable") {
          setStatus("history", "当前无法保存复现页，请稍后再试");
        } else {
          setStatus("history", "已取消保存复现页");
        }
      });
    } catch (error) {
      if (!disposed) {
        setError("history", error);
        setStatus("history", "保存复现页未完成");
      }
    }
  }

  async function runHistoryReplayAction() {
    if (ui.history.running) return;
    if (!snapshot?.asset) {
      setError("history", "当前没有已加载素材");
      return;
    }
    clearError("history");
    const state = ui.history;
    const runSnapshot = snapshot;
    const token = ++state.runToken;
    state.running = true;
    setStatus("history", "正在重放当前记录…");
    updateControls();
    try {
      const result = await runHistoryReplay({ host, snapshot: runSnapshot });
      if (disposed || token !== state.runToken) return;
      state.result = result;
      setStatus("history", `重放完成 · ${result.runtimeLabel} · ${formatDuration(result.elapsedMs)}`);
      results.history(state);
    } catch (error) {
      if (disposed || token !== state.runToken) return;
      if (error?.name === "AbortError") setStatus("history", "已取消");
      else {
        setError("history", error);
        setStatus("history", "重放失败");
      }
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        updateControls();
      }
    }
  }

  // ---- result views ------------------------------------------------------

  const results = createResults({
    host,
    dom,
    setError,
    onCandidates: updateGoalCandidates,
    onDone: finishResult,
  });

  // ---- update and mounting ----------------------------------------------

  function update(next) {
    if (disposed) return;
    const previous = snapshot;
    const fallbackTrace = { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
    snapshot = next
      ? {
        asset: next.asset ?? null,
        trace: next.trace ?? fallbackTrace,
        position: Number.isInteger(next.position) ? next.position : (next.trace?.steps?.length ?? 0),
        runtime: next.runtime ?? "moonbit",
        pair: Boolean(next.pair),
        backup: Boolean(next.backup),
        busy: Boolean(next.busy),
      }
      : {
        asset: null,
        trace: fallbackTrace,
        position: 0,
        runtime: "moonbit",
        pair: false,
        backup: false,
        busy: false,
      };
    if (previous) {
      if (historyKey(previous) !== historyKey(snapshot) && !ui.history.running) {
        setStatus("history", "");
        clearError("history");
      }
      if (aotKey(previous) !== aotKey(snapshot) && !ui.aot.running) {
        setStatus("aot", "");
      }
      if (coverageKey(previous) !== coverageKey(snapshot) && !ui.coverage.running) {
        setStatus("coverage", "");
        clearError("coverage");
      }
    }
    if (ui.aot.failedKey && ui.aot.failedKey !== aotKey(snapshot)) {
      ui.aot.failedKey = null;
      clearError("aot");
    }
    syncHistorySummary();
    syncCoverageCurrent();
    syncGoalWatch();
    syncLocalInfo();
    for (const tool of TOOLS) {
      const stale = staleFor(tool, ui[tool].result, snapshot);
      if (stale !== ui[tool].stale) {
        syncStale(tool);
        if (tool === "coverage" && stale) clearGoalCandidates();
      }
    }
    updateControls();
    renderChrome();
  }

  for (const tool of TOOLS) {
    if (tool === active) {
      actionsSlot.replaceChildren(ui[tool].actionsEl);
      resultSlot.replaceChildren(ui[tool].resultEl);
      if (ui[tool].extraEl) {
        extrasSlot.replaceChildren(ui[tool].extraEl);
        setHidden(extrasSlot, false);
      }
      ui[tool].viewEl.hidden = false;
    }
  }
  results.compare(ui.compare);
  results.coverage(ui.coverage, coverageMode);
  results.history(ui.history);
  syncGoalKind();
  syncLocalInfo();

  let initial;
  try {
    initial = host.current();
  } catch (error) {
    throw Error("无法读取当前工作台状态：" + (error?.message || error));
  }
  update(initial);

  function dispose() {
    if (disposed) return;
    disposed = true;
    for (const tool of TOOLS) {
      const state = ui[tool];
      state.runToken++;
      state.drawToken++;
      state.controller?.abort();
      state.controller = null;
      state.running = false;
    }
    root.replaceChildren();
  }

  return { update, dispose };
}
