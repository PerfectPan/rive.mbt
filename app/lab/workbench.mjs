import { mountWorkbenchForms } from "./ui/_build/js/release/build/lab.js";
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
import { createResults } from "./workbench-results.mjs";
import { CompileError } from "../../packages/aot/source.mjs";
import { isColorCss } from "../../packages/lab/trace.mjs";
import { aotRejection } from "./error-copy.mjs";

const TOOLS = ["aot", "compare", "coverage", "history"];

export function mountWorkbench(root, host) {
  if (!root || !root.ownerDocument) throw Error("工作台缺少挂载节点");
  if (!host || typeof host !== "object") throw Error("工作台缺少宿主接口");
  for (const name of ["current", "engineFor", "compileAot", "download", "restoreBackup", "exportTrace", "exportPage"]) {
    if (typeof host[name] !== "function") throw Error(`工作台宿主接口缺少 ${name}`);
  }
  gatePairAssets(host.gatePair);

  const doc = root.ownerDocument;
  let snapshot = null;
  let active = "aot";
  let disposed = false;
  let coverageMode = "coverage";
  let goalKind = "target";
  let goalPath = "";
  let watchEntries = [];
  let targets = [];
  let events = [];
  const local = { old: null, new: null };
  const pendingFile = { old: null, new: null };
  const ui = Object.fromEntries(TOOLS.map(id => [id, {
    id, status: "就绪", error: "", failedKey: null, result: null, resultEl: null,
    stale: false, running: false, controller: null, runToken: 0, drawToken: 0,
  }]));
  let observeView;

  function setStatus(tool, text) {
    if (disposed || ui[tool].status === text) return;
    ui[tool].status = text;
    if (active === tool) publishView();
  }

  function setError(tool, error) {
    if (disposed) return;
    const message = error === null || error === undefined
      ? ""
      : typeof error === "string"
        ? error
        : error.message || String(error);
    if (ui[tool].error === message) return;
    ui[tool].error = message;
    if (active === tool) publishView();
  }

  function clearError(tool) {
    setError(tool, null);
  }

  function present() {
    const asset = snapshot?.asset;
    const trace = snapshot?.trace;
    const { result, failedKey, running } = ui.aot;
    const mode = formatMode(trace);
    const describe = asset => asset ? {
      name: asset.name, digest: asset.sha256,
      info: `${formatBytes(asset.bytes.length)} · ${formatMode(asset)}`,
    } : undefined;
    return JSON.stringify({
      active, status: ui[active].status, error: ui[active].error,
      name: asset?.name ?? "", loaded: Boolean(asset), mode, total: trace?.steps?.length ?? 0,
      position: snapshot?.position ?? 0, runtime: runtimeLabel(snapshot?.runtime),
      backup: Boolean(snapshot?.backup), busy: Boolean(snapshot?.busy),
      digest: asset?.sha256 ?? trace?.sha256 ?? "",
      compare_running: ui.compare.running, local_pending: Boolean(pendingFile.old || pendingFile.new),
      old_file: describe(local.old), new_file: describe(local.new),
      coverage_running: ui.coverage.running, coverage_stale: ui.coverage.stale, goal_mode: coverageMode === "goal",
      goal_kind: goalKind, goal_path: goalPath, watch: watchEntries, targets, events,
      history_running: ui.history.running, history_stale: ui.history.stale,
      compiler: {
        name: asset?.name ?? "", mode: asset ? mode : "", size: asset ? formatBytes(asset.bytes.length) : "",
        busy: Boolean(snapshot?.busy || running), failed: Boolean(asset && failedKey && failedKey === aotKey(snapshot)),
        example: asset?.id !== "foundry", stale: Boolean(result && staleFor("aot", result, snapshot)),
        output: result ? formatBytes(result.utf8Bytes) : "", elapsed: result ? formatDuration(result.elapsedMs) : "",
        info: result?.details ?? "",
        layout_count: result?.info?.layouts?.length ?? 0,
        layouts: result?.info?.layouts?.slice(0, 32) ?? [],
        layout_only: result?.info?.layoutOnly === true,
      },
    });
  }

  function publishView() {
    if (!disposed && observeView) observeView(present());
  }

  async function act(key, value) {
    if (disposed) return;
    if (key === "tab") return selectTab(value);
    const tool = active;
    try {
      if (tool === "aot" && !ui.aot.running && !snapshot?.busy) {
        switch (key) {
          case "aot-compile": return await runAotAction();
          case "aot-download": return downloadAotAction("mjs");
          case "aot-html": return downloadAotAction("html");
          case "aot-example": return await openExampleAction();
          case "aot-continue-moonbit": return await continueMoonbitAction();
        }
      }
      if (tool === "compare" && !ui.compare.running) {
        switch (key) {
          case "compare-run": return await runBuiltinCompareAction();
          case "local-old": return oldInput.click();
          case "local-new": return newInput.click();
          case "local-run": return await runLocalCompareAction();
          case "local-clear": return clearLocal();
        }
      }
      if (tool === "coverage") {
        if (ui.coverage.running) {
          if (key === "coverage-cancel" && ui.coverage.controller) {
            setStatus("coverage", "正在取消…");
            ui.coverage.controller.abort();
          }
          return;
        }
        switch (key) {
          case "coverage-run": if (!snapshot?.busy) await runCoverageAction(); return;
          case "coverage-mode-goal": return setCoverageMode("goal");
          case "coverage-mode-coverage": return setCoverageMode("coverage");
          case "goal-kind-target": return setGoalKind("target");
          case "goal-kind-event": return setGoalKind("event");
          case "goal-kind-value": return setGoalKind("value");
          case "goal-path":
            if (!watchEntries.some(item => item.path === value)) return;
            goalPath = value;
            clearCoverageFeedback();
            publishView();
            return;
          case "goal-candidate-target":
            if (!targets.includes(value)) return;
            targetInput.value = value;
            return setGoalKind("target");
          case "goal-candidate-event":
            if (!events.includes(value)) return;
            eventInput.value = value;
            return setGoalKind("event");
        }
      }
      if (tool === "history" && snapshot?.asset && !snapshot.busy) {
        switch (key) {
          case "history-replay": return await runHistoryReplayAction();
          case "history-restore": if (snapshot.backup) await historyRestoreAction(); return;
          case "history-export-trace": return await historyExportTraceAction();
          case "history-export-page": return historyExportPageAction();
        }
      }
    } catch (error) {
      setError(tool, error);
    }
  }

  let initial;
  try {
    initial = host.current();
  } catch (error) {
    throw Error("无法读取当前工作台状态：" + (error?.message || error));
  }
  update(initial);
  const initialId = root.id;
  if (!initialId) {
    let id = "wbMount";
    while (doc.getElementById(id)) id += "-";
    root.id = id;
  }
  try {
    mountWorkbenchForms(root.id, present(), observe => {
      observeView = observe;
      publishView();
    }, act);
  } finally {
    if (!initialId) root.removeAttribute("id");
  }
  const header = root.querySelector("#wbHeader");
  const panel = root.querySelector("#wbPanel");
  const compiler = root.querySelector("#wbCompile");
  const targetInput = root.querySelector("#wbGoalTarget");
  const eventInput = root.querySelector("#wbGoalEvent");
  const goalEqualsInput = root.querySelector("#wbGoalEquals");
  const oldInput = root.querySelector("#wbOldFile");
  const newInput = root.querySelector("#wbNewFile");
  for (const tool of ["compare", "coverage", "history"]) {
    ui[tool].resultEl = root.querySelector("#wbResult-" + tool);
  }
  for (const [side, node] of [["old", oldInput], ["new", newInput]]) {
    node.addEventListener("change", () => {
      const file = node.files?.[0];
      node.value = "";
      if (file && !disposed) void chooseLocal(side, file);
    });
  }
  for (const node of [targetInput, eventInput, goalEqualsInput]) {
    node.addEventListener("input", clearCoverageFeedback);
  }
  panel.addEventListener("animationend", event => {
    if (event.animationName === "resize-panel") panel.removeAttribute("data-resizing");
  });
  compiler.addEventListener("animationend", event => {
    if (event.animationName === "offer-download") compiler.classList.remove("wb-just-compiled");
  });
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
    const tab = header.querySelector("#wbTab-" + TOOLS[next]);
    tab.click();
    tab.focus();
  });

  function selectTab(next) {
    if (disposed || !TOOLS.includes(next) || next === active) return;
    const animate = window.matchMedia?.("(prefers-reduced-motion: no-preference)").matches;
    const fromHeight = animate && panel.getBoundingClientRect().height;
    panel.removeAttribute("data-resizing");
    compiler.classList.remove("wb-just-compiled");
    active = next;
    publishView();
    if (animate) queueMicrotask(() => window.requestAnimationFrame(() => {
      if (disposed || active !== next) return;
      const toHeight = panel.getBoundingClientRect().height;
      if (fromHeight !== toHeight) {
        panel.style.setProperty("--panel-from", fromHeight + "px");
        panel.style.setProperty("--panel-to", toHeight + "px");
        panel.setAttribute("data-resizing", "");
      }
    }));
  }

  function syncStale(tool) {
    const state = ui[tool];
    const stale = staleFor(tool, state.result, snapshot);
    state.stale = stale;
    if (tool === "aot" && stale) compiler.classList.remove("wb-just-compiled");
  }

  function finishResult(tool) {
    syncStale(tool);
    publishView();
  }

  // ---- local pair selection ---------------------------------------------

  async function chooseLocal(side, file) {
    if (ui.compare.running) return;
    pendingFile[side] = file;
    setStatus("compare", "正在验证本地文件…");
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      if (disposed || pendingFile[side] !== file) return;
      const asset = await validateLocalAsset({ name: file.name, size: file.size, bytes });
      if (disposed || pendingFile[side] !== file) return;
      local[side] = asset;
      clearError("compare");
      const key = localPairKey(local.old, local.new);
      if (ui.compare.result?.kind === "local" && ui.compare.result.pairKey !== key) {
        ui.compare.result = null;
        results.compare(ui.compare);
      }
      if (!pendingFile[side === "old" ? "new" : "old"]) {
        setStatus("compare", local.old && local.new ? "本地文件已验证，可运行本地对照" : "本地文件已验证，请选择另一份");
      }
    } catch (error) {
      if (!disposed && pendingFile[side] === file) {
        setError("compare", error);
        setStatus("compare", "本地文件验证失败");
      }
    } finally {
      if (!disposed && pendingFile[side] === file) {
        pendingFile[side] = null;
        publishView();
      }
    }
  }

  function clearLocal() {
    if (ui.compare.running) return;
    pendingFile.old = null;
    pendingFile.new = null;
    local.old = null;
    local.new = null;
    if (ui.compare.result?.kind === "local") {
      ui.compare.result = null;
      results.compare(ui.compare);
    }
    clearError("compare");
    setStatus("compare", "已清除本地文件");
    publishView();
  }

  async function runBuiltinCompareAction() {
    if (ui.compare.running || pendingFile.old || pendingFile.new) return;
    clearError("compare");
    const state = ui.compare;
    const token = ++state.runToken;
    const controller = new AbortController();
    state.controller = controller;
    state.running = true;
    setStatus("compare", "正在比较内置示例…");
    publishView();
    try {
      const result = await runBuiltinCompare({ host, signal: controller.signal, runtime: "official" });
      if (disposed || token !== state.runToken) return;
      state.result = result;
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
        publishView();
      }
    }
  }

  async function runLocalCompareAction() {
    if (ui.compare.running || pendingFile.old || pendingFile.new) return;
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
    publishView();
    try {
      const result = await runLocalPair({ host, left: local.old, right: local.new, signal: controller.signal });
      if (disposed || token !== state.runToken) return;
      state.result = result;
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
        publishView();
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
    clearCoverageFeedback();
    publishView();
    if (!ui.coverage.result) results.coverage(ui.coverage, coverageMode);
  }

  function setGoalKind(kind) {
    if (!["target", "event", "value"].includes(kind)) return;
    goalKind = kind;
    clearCoverageFeedback();
    publishView();
  }

  function syncGoalWatch() {
    const watch = Array.isArray(snapshot?.trace?.watch) ? snapshot.trace.watch : [];
    watchEntries = watch.map(({ path, kind }) => ({ path, kind }));
    if (!watchEntries.some(item => item.path === goalPath)) goalPath = watchEntries[0]?.path ?? "";
  }

  function buildGoal() {
    const hasCandidates = targets.length > 0 || events.length > 0;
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
    } else if (prop.kind === "color") {
      if (!isColorCss(raw)) {
        throw Error("请输入颜色值 #rrggbbaa（小写十六进制），例如 #ff8800cc。");
      }
      equals = raw;
    } else {
      if (raw === "") throw Error("请输入期望的文本或枚举值");
      equals = raw;
    }
    return { op: "expect", kind: "value", path: goalPath, equals };
  }

  function updateGoalCandidates(result) {
    const coverage = result?.coverage;
    if (!coverage || staleFor("coverage", result, snapshot)) {
      clearGoalCandidates();
      return;
    }
    targets = [...new Set((coverage.semanticActions ?? []).map(item => item?.target?.label).filter(Boolean))].slice(0, 8);
    events = [...new Set(coverage.events ?? [])].slice(0, 8);
    publishView();
  }

  function clearGoalCandidates() {
    targets = [];
    events = [];
    publishView();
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
    publishView();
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
        publishView();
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
    publishView();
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
      const detail = error instanceof CompileError ? aotRejection(error.message) : error?.message || String(error);
      state.failedKey = aotKey(runSnapshot);
      setError(
        "aot",
        detail + "\n当前素材与记录保持不变。可继续使用 MoonBit 查看与重放。",
      );
      setStatus("aot", "编译未通过");
    } finally {
      if (!disposed && token === state.runToken) {
        state.running = false;
        publishView();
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
    publishView();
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
        publishView();
      }
    }
  }

  // ---- result views ------------------------------------------------------

  const results = createResults({
    host,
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
      if (aotKey(previous) !== aotKey(snapshot)) {
        // A compile for the previous asset or mode cannot publish a module or a diagnostic for this one.
        ui.aot.runToken++;
        ui.aot.running = false;
        ui.aot.failedKey = null;
        setStatus("aot", "");
        clearError("aot");
      }
      if (coverageKey(previous) !== coverageKey(snapshot) && !ui.coverage.running) {
        setStatus("coverage", "");
        clearError("coverage");
      }
    }
    syncGoalWatch();
    for (const tool of TOOLS) {
      const stale = staleFor(tool, ui[tool].result, snapshot);
      if (stale !== ui[tool].stale) {
        syncStale(tool);
        if (tool === "coverage" && stale) clearGoalCandidates();
      }
    }
    publishView();
  }

  results.compare(ui.compare);
  results.coverage(ui.coverage, coverageMode);
  results.history(ui.history);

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
