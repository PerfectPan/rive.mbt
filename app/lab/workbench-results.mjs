import {
  drawOutcome,
  describeEndpoint,
  formatBytes,
  formatDuration,
  formatValue,
  limitLabel,
} from "./workbench-logic.mjs";

// Renders each tool's measured result. All values come from the passed result
// object; outcome canvases are painted asynchronously from fresh backends.
export function createResults({ host, dom, setError, onCandidates, onDone }) {
  const {
    make,
    setText,
    statusChip,
    factsList,
    diffBlock,
    stepsDetails,
    outcomeFigure,
    resultShell,
  } = dom;

  function begin(state) {
    state.drawToken++;
    resultShell(state.resultEl);
    return state.drawToken;
  }

  function emptyResult(state) {
    state.drawToken++;
    state.resultEl.replaceChildren();
    state.resultEl.dataset.stale = "false";
    onDone(state.id);
  }

  function finish(state) {
    onDone(state.id);
  }

  function paintOutcome(state, token, entry, caption, runtime, asset, trace) {
    const run = async () => {
      try {
        const info = await drawOutcome({ host, runtime, asset, trace, canvas: entry.canvas });
        if (state.drawToken !== token) return null;
        setText(entry.title, `${caption} · ${info.width}×${info.height}`);
        return info;
      } catch (error) {
        if (state.drawToken !== token) return null;
        setError(state.id, `${caption} 画面回放失败：${error?.message || error}`);
        return null;
      }
    };
    void run();
  }

  function renderCompare(state) {
    const result = state.result;
    if (!result) {
      emptyResult(state);
      return;
    }
    const token = begin(state);
    const isLocal = result.kind === "local";
    const statusLabel = isLocal && result.status === "no-difference" ? "限定范围内未发现差异" : null;
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: isLocal ? "本地文件对照" : "内置示例对照" }),
      statusChip(result.status, statusLabel),
      make("span", { class: "wb-chip", text: result.backendLabel }),
    ]));
    state.resultEl.append(make("p", {
      class: "wb-note",
      text: isLocal
        ? "仅在本机比较选中的两份文件，不修改当前场景与记录。" +
          (result.method === "composed"
            ? ` 组合输入采样 ${result.composedProbes ?? 0} 条后发现差异。`
            : result.composedProbes
              ? ` 组合输入采样 ${result.composedProbes} 条。`
              : "")
        : "内置示例对照，与当前选中素材无关。",
    }));
    state.resultEl.append(make("p", {
      class: "wb-note",
      text: `旧版：${result.leftName} · 新版：${result.rightName}`,
    }));
    const facts = factsList();
    facts.add("耗时", formatDuration(result.durationMs));
    if (result.status === "different") {
      const steps = result.leftTrace?.steps?.length ?? 0;
      facts.add(
        "复现",
        `${steps} 步 · ${result.minimal ? "已逐项删除并重复验证" : "达到归约上限"} · 尝试 ${result.attempts} 次` +
          (result.failed ? ` · 回放失败 ${result.failed}` : ""),
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    } else if (result.status === "equal" || result.status === "no-difference") {
      facts.add(
        "结论",
        isLocal
          ? "固定范围与组合输入采样内未发现差异；端点采样未发现不代表两份文件完全相同"
          : "限定记录上未发现可观察差异（不证明逐像素一致）",
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    } else {
      facts.add("尝试", `${result.attempts} 次`);
      facts.add(
        "结论",
        isLocal
          ? "固定范围与组合输入采样内未证明一致；未发现差异不代表完全相同"
          : "限定范围内未证明一致；可重新运行或查看限制因素",
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    }
    state.resultEl.append(facts.dl);

    if (result.status === "different" && result.first) {
      state.resultEl.append(diffBlock(result.first));
      const grid = make("div", { class: "wb-outcomes" });
      const left = outcomeFigure(`旧版 · ${result.leftName}`);
      const right = outcomeFigure(`新版 · ${result.rightName}`);
      grid.append(left.figure, right.figure);
      state.resultEl.append(grid);
      paintOutcome(state, token, left, "旧版 · " + result.leftName, result.runtime, result.leftAsset, result.leftTrace);
      paintOutcome(state, token, right, "新版 · " + result.rightName, result.runtime, result.rightAsset, result.rightTrace);
      if (result.leftTrace?.steps) {
        state.resultEl.append(stepsDetails("复现操作（左）", result.leftTrace.steps));
      }
      if (result.rightTrace?.steps &&
        result.rightTrace.steps.length !== result.leftTrace?.steps?.length) {
        state.resultEl.append(stepsDetails("复现操作（右）", result.rightTrace.steps));
      }
    }
    finish(state);
  }

  function renderGoalResult(state, result, token) {
    if (result.status === "reached") {
      state.resultEl.append(make("p", { class: "wb-note", text: "目标在限定范围内可达，已重复验证同一终点。" }));
      if (result.first) {
        state.resultEl.append(make("p", {
          class: "wb-mono",
          text: `命中步骤：第 ${result.first.index} 步 · ${result.first.op}`,
        }));
      }
      const figure = outcomeFigure("MoonBit · 到达画面");
      const endpointText = make("p", { class: "wb-note" });
      state.resultEl.append(figure.figure, endpointText);
      const trace = result.witness;
      if (trace) {
        void drawOutcome({ host, runtime: "moonbit", asset: result.asset, trace, canvas: figure.canvas })
          .then(info => {
            if (state.drawToken !== token) return;
            setText(figure.title, `MoonBit · 到达画面 · ${info.width}×${info.height}`);
            setText(endpointText, "到达点观察：" + describeEndpoint(info.endpoint));
          })
          .catch(error => {
            if (state.drawToken !== token) return;
            setError("coverage", "到达画面回放失败：" + (error?.message || error));
          });
        state.resultEl.append(stepsDetails("目标见证记录", trace.steps));
      }
    } else if (result.status === "not-found") {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "在固定深度、尝试次数与探针上限内未找到目标，没有可用见证记录。",
      }));
    } else {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "已达到本轮范围上限，尚未证明目标不可达；可查看限制因素并重新运行。",
      }));
    }
  }

  function renderCoverageDetails(state, coverage, failures) {
    const details = make("details", { class: "wb-details" });
    details.append(make("summary", { text: "覆盖明细" }));
    const rows = make("ul", { class: "wb-list" });
    for (const input of coverage.inputs ?? []) {
      rows.append(make("li", {
        class: "wb-mono",
        text: `输入 ${input.index} · ${input.name}（${input.kind}）· ${input.attempted ? "已尝试" : "未尝试"} · 取值 ${input.values?.length ?? 0}` +
          (input.candidates?.length ? ` · 候选 ${input.candidates.length}` : "") +
          (input.values?.length ? ` · ${JSON.stringify(input.values)}` : ""),
      }));
    }
    details.append(make("p", {
      class: "wb-note",
      text: `语义动作 ${coverage.semanticActions?.length ?? 0} 个 · 未覆盖 ${coverage.uncovered?.count ?? 0} 项 · 原始变化 ${coverage.rawChanges ?? 0} · 写回回声 ${coverage.writeEchoes ?? 0}`,
    }));
    const actions = coverage.semanticActions ?? [];
    if (actions.length) {
      details.append(make("p", {
        class: "wb-note",
        text: "语义动作：" + actions.slice(0, 32).map(item =>
          `${item.target?.label ?? item.name ?? "控件"}${item.action && item.action !== "tap" ? "·" + item.action : ""}`
        ).join("、") + (actions.length > 32 ? " …" : ""),
      }));
    }
    const uncovered = coverage.uncovered?.items ?? [];
    if (uncovered.length) {
      const list = make("ul", { class: "wb-list" });
      for (const item of uncovered.slice(0, 32)) {
        list.append(make("li", {
          class: "wb-mono",
          text: `${item.reason ? limitLabel(item.reason) : "未覆盖"} · ${item.via ?? "路径"}` +
            (item.name ? " · " + item.name : "") + (item.error ? " · " + item.error : ""),
        }));
      }
      details.append(make("p", {
        class: "wb-note",
        text: `未覆盖明细（显示 ${Math.min(32, uncovered.length)} / ${coverage.uncovered.count}）：`,
      }), list);
    }
    if (failures?.length) {
      details.append(make("p", {
        class: "wb-note",
        text: `回放失败 ${failures.length} 条：` + failures.slice(0, 4).map(item => item.error).join("；"),
      }));
    }
    if (rows.children.length) details.append(rows);
    state.resultEl.append(details);
  }

  function renderCoverage(state, coverageMode) {
    const result = state.result;
    if (!result) {
      emptyResult(state);
      return;
    }
    const token = begin(state);
    const isGoal = result.kind === "goal";
    const statusLabel = isGoal && result.status === "inconclusive" ? "受限未决" : null;
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: isGoal ? "目标搜索" : "覆盖检查" }),
      statusChip(result.status, statusLabel),
      make("span", { class: "wb-chip", text: isGoal ? "MoonBit" : "MoonBit 对 官方 SDK" }),
    ]));
    state.resultEl.append(make("p", {
      class: "wb-note",
      text: `${result.assetName} · ${result.mode} · 前缀 ${result.position} 步` +
        (isGoal ? " · 目标：" + describeGoal(result.goal) : ""),
    }));

    const facts = factsList();
    facts.add("耗时", formatDuration(result.durationMs));
    facts.add("尝试", `${result.attempts} 次`);
    const coverage = result.coverage;
    if (coverage) {
      facts.add("观察状态", `${coverage.observations}${coverage.observationsTruncated ? "（已截断）" : ""}`);
      facts.add("事件", coverage.events?.length ? coverage.events.join("、") : "无");
    }
    if (result.limitedBy?.length) {
      facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    } else if (!isGoal && result.status === "no-difference") {
      facts.add("限制因素", "无（本轮范围内完成）");
    }
    state.resultEl.append(facts.dl);

    if (isGoal) {
      renderGoalResult(state, result, token);
    } else if (result.status === "different" && result.first) {
      state.resultEl.append(diffBlock(result.first));
      const leftTrace = result.reduced?.trace;
      const rightTrace = result.peerTrace;
      if (leftTrace && rightTrace) {
        const grid = make("div", { class: "wb-outcomes" });
        const left = outcomeFigure("MoonBit");
        const right = outcomeFigure("官方 SDK");
        grid.append(left.figure, right.figure);
        state.resultEl.append(grid);
        paintOutcome(state, token, left, "MoonBit", "moonbit", result.asset, leftTrace);
        paintOutcome(state, token, right, "官方 SDK", "official", result.asset, rightTrace);
        state.resultEl.append(stepsDetails("缩减后的复现记录", leftTrace.steps));
      }
    } else if (result.status === "no-difference") {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "在固定范围内完成覆盖，两个后端未出现可观察差异。",
      }));
    } else {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "已达到本轮固定范围上限；未覆盖的路径仍可能存在，不应当视为完整证明。",
      }));
    }

    if (coverage) {
      renderCoverageDetails(state, coverage, result.failures);
      onCandidates(result);
    }
    finish(state);
  }

  function renderAot(state) {
    const result = state.result;
    if (!result) {
      emptyResult(state);
      return;
    }
    begin(state);
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: "AOT 编译结果" }),
      statusChip("compiled"),
      make("span", { class: "wb-chip", text: result.modeLabel }),
    ]));
    const facts = factsList();
    facts.add("输出大小", formatBytes(result.utf8Bytes), true);
    facts.add("耗时", formatDuration(result.elapsedMs));
    facts.add("模式", `${result.modeLabel}（[${result.mode.join(", ")}]）`);
    facts.add("素材", result.assetName);
    facts.add("字符数", String(result.chars), true);
    state.resultEl.append(facts.dl);
    if (result.info) {
      const details = make("details", { class: "wb-details" });
      details.append(make("summary", { text: "编译信息" }));
      let infoText;
      try {
        infoText = JSON.stringify(result.info, null, 2);
      } catch {
        infoText = String(result.info);
      }
      details.append(make("pre", { class: "wb-code", text: infoText }));
      state.resultEl.append(details);
    }
    finish(state);
  }

  function renderHistory(state) {
    const result = state.result;
    if (!result) {
      emptyResult(state);
      return;
    }
    begin(state);
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: "重放结果" }),
      statusChip("replayed"),
      make("span", { class: "wb-chip", text: result.runtimeLabel }),
      make("span", { class: "wb-chip", text: `位置 ${result.position} / ${result.total}` }),
    ]));
    const facts = factsList();
    facts.add("运行时", result.runtimeLabel);
    facts.add("耗时", formatDuration(result.elapsedMs));
    facts.add("事件", result.endpoint.events.length ? result.endpoint.events.join("、") : "无");
    const values = Object.entries(result.endpoint.values)
      .map(([key, value]) => `${key}=${String(value)}`)
      .join(" · ");
    facts.add("属性", values || "无", Boolean(values));
    facts.add(
      "输入",
      result.endpoint.inputs.length
        ? result.endpoint.inputs.map(value => value === null ? "—" : String(value)).join(" / ")
        : "无",
      true,
    );
    facts.add("选中", result.endpoint.selected.length ? result.endpoint.selected.join("、") : "无");
    facts.add("焦点", result.endpoint.focus ? "有" : "无");
    facts.add("节点数", String(result.endpoint.nodeCount));
    facts.add("素材", result.assetName);
    state.resultEl.append(facts.dl);
    finish(state);
  }

  function describeGoal(goal) {
    if (!goal) return "";
    if (goal.kind === "event") return `事件「${goal.name}」= ${String(goal.equals)}`;
    if (goal.kind === "value") return `属性「${goal.path}」= ${formatValue(goal.equals)}`;
    const label = goal.kind === "selected" ? "选中" : goal.kind === "visible" ? "可见" : "聚焦";
    return `控件「${goal.target?.label ?? ""}」${label} = ${String(goal.equals)}`;
  }

  return { compare: renderCompare, coverage: renderCoverage, aot: renderAot, history: renderHistory };
}
