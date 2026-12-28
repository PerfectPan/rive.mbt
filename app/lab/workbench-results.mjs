import {
  drawOutcome,
  describeDifference,
  describeEndpoint,
  formatBytes,
  formatDuration,
  formatValue,
  limitLabel,
} from "./workbench-logic.mjs";

const VIA_LABELS = {
  semantic: "语义操作", pointer: "指针操作", grid: "指针网格",
  input: "输入", wait: "等待", edge: "边缘采样", tap: "点击",
};

function viaLabel(via) {
  return VIA_LABELS[via] || via || "路径";
}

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
    const leftTitle = isLocal ? "旧版" : result.leftName;
    const rightTitle = isLocal ? "新版" : result.rightName;
    const statusLabel = isLocal && result.status === "no-difference" ? "限定范围内未发现差异" : null;
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: isLocal ? "本地文件对照" : "内置示例对照" }),
      statusChip(result.status, statusLabel),
      make("span", { class: "wb-chip", text: result.backendLabel }),
    ]));
    state.resultEl.append(make("p", {
      class: "wb-note",
      text: isLocal
        ? `本机文件对照：旧版 ${result.leftName}，新版 ${result.rightName}。不修改当前素材与记录。` +
          (result.method === "composed"
            ? ` 尝试 ${result.composedProbes ?? 0} 组组合输入后发现差异。`
            : result.composedProbes
              ? ` 尝试了 ${result.composedProbes} 组组合输入。`
              : "")
        : "内置示例对照，与当前素材无关。",
    }));
    if (result.status === "different" && result.first) {
      state.resultEl.append(make("p", { class: "wb-diff-head" }, [
        make("strong", { text: describeDifference(result.first) }),
      ]));
    }
    const facts = factsList();
    facts.add("耗时", formatDuration(result.durationMs));
    if (result.status === "different") {
      const steps = result.leftTrace?.steps?.length ?? 0;
      facts.add(
        "复现步骤",
        `${steps} 步 · ${result.minimal ? "已逐项删除并复测" : "缩减达到尝试上限"} · 尝试 ${result.attempts} 次` +
          (result.failed ? ` · 回放失败 ${result.failed}` : ""),
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    } else if (result.status === "equal" || result.status === "no-difference") {
      facts.add(
        "结论",
        isLocal
          ? "在固定范围与组合输入采样内未发现差异。未发现差异不代表两份文件完全相同。"
          : "在这条记录上未发现可观察差异，不证明逐像素一致。",
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    } else {
      facts.add("尝试", `${result.attempts} 次`);
      facts.add(
        "结论",
        "本轮检查未完成，暂时无法判断。请查看限制因素。",
      );
      if (result.limitedBy?.length) facts.add("限制因素", result.limitedBy.map(limitLabel).join("、"));
    }
    state.resultEl.append(facts.dl);

    if (result.status === "different" && result.first) {
      const raw = make("details", { class: "wb-details" });
      raw.append(make("summary", { text: "原始差异" }), diffBlock(result.first, leftTitle, rightTitle));
      state.resultEl.append(raw);
      const grid = make("div", { class: "wb-outcomes" });
      const left = outcomeFigure(leftTitle);
      const right = outcomeFigure(rightTitle);
      grid.append(left.figure, right.figure);
      state.resultEl.append(grid);
      paintOutcome(state, token, left, leftTitle, result.runtime, result.leftAsset, result.leftTrace);
      paintOutcome(state, token, right, rightTitle, result.runtime, result.rightAsset, result.rightTrace);
      if (result.leftTrace?.steps) {
        state.resultEl.append(stepsDetails("旧版复现步骤", result.leftTrace.steps));
      }
      if (result.rightTrace?.steps &&
        result.rightTrace.steps.length !== result.leftTrace?.steps?.length) {
        state.resultEl.append(stepsDetails("新版复现步骤", result.rightTrace.steps));
      }
    }
    finish(state);
  }

  function renderGoalResult(state, result, token) {
    if (result.status === "reached") {
      state.resultEl.append(make("p", { class: "wb-note", text: "已在本轮范围内找到目标，并再次验证了同一终点。" }));
      if (result.first) {
        state.resultEl.append(make("p", {
          class: "wb-mono",
          text: `达成步骤：第 ${result.first.index} 步 · ${result.first.op}`,
        }));
      }
      const figure = outcomeFigure("MoonBit · 到达目标时的画面");
      const endpointText = make("p", { class: "wb-note" });
      state.resultEl.append(figure.figure, endpointText);
      const trace = result.witness;
      if (trace) {
        void drawOutcome({ host, runtime: "moonbit", asset: result.asset, trace, canvas: figure.canvas })
          .then(info => {
            if (state.drawToken !== token) return;
            setText(figure.title, `MoonBit · 到达目标时的画面 · ${info.width}×${info.height}`);
            setText(endpointText, "到达时的状态：" + describeEndpoint(info.endpoint));
          })
          .catch(error => {
            if (state.drawToken !== token) return;
            setError("coverage", "到达画面回放失败：" + (error?.message || error));
          });
        state.resultEl.append(stepsDetails("目标复现步骤", trace.steps));
      }
    } else if (result.status === "not-found") {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "在本轮限定的深度和尝试次数内未找到目标，没有可复现的步骤。可查看限制因素后重新运行。",
      }));
    } else {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "本轮检查未完成，暂时无法判断目标是否可达。请查看限制因素后重新运行。",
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
      text: `语义动作 ${coverage.semanticActions?.length ?? 0} 个 · 未覆盖 ${coverage.uncovered?.count ?? 0} 项 · 其它状态或事件变化 ${coverage.rawChanges ?? 0} 次 · 仅输入值更新 ${coverage.writeEchoes ?? 0} 次`,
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
          text: `${item.reason ? limitLabel(item.reason) : "未覆盖"} · ${viaLabel(item.via)}` +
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
        text: `回放失败 ${failures.length} 条：` + failures.slice(0, 4).map(item => item.error).join("。"),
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
    state.resultEl.append(make("div", { class: "wb-result-head" }, [
      make("h3", { class: "wb-result-title", text: isGoal ? "目标搜索" : "覆盖检查" }),
      statusChip(result.status),
      make("span", { class: "wb-chip", text: isGoal ? "MoonBit" : "MoonBit 对比官方 SDK" }),
    ]));
    state.resultEl.append(make("p", {
      class: "wb-note",
      text: `${result.assetName} · ${result.mode} · ` +
        (result.position > 0 ? `使用前 ${result.position} 步记录` : "从起点开始") +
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
      state.resultEl.append(make("p", { class: "wb-diff-head" }, [
        make("strong", { text: describeDifference(result.first, { left: "MoonBit", right: "官方 SDK" }) }),
      ]));
      const raw = make("details", { class: "wb-details" });
      raw.append(make("summary", { text: "原始差异" }), diffBlock(result.first, "MoonBit", "官方 SDK"));
      state.resultEl.append(raw);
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
        state.resultEl.append(stepsDetails("缩减后的复现步骤", leftTrace.steps));
      }
    } else if (result.status === "no-difference") {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "已在固定范围内完成覆盖，MoonBit 与官方 SDK 未发现可观察差异（不比较像素）。",
      }));
    } else {
      state.resultEl.append(make("p", {
        class: "wb-note",
        text: "本轮检查未完成，暂时无法判断。请查看限制因素。",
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
        ? result.endpoint.inputs.map(value => value === null ? "未设置" : String(value)).join(" / ")
        : "无",
      true,
    );
    facts.add("选中", result.endpoint.selected.length ? result.endpoint.selected.join("、") : "无");
    facts.add("键盘焦点", result.endpoint.focus ? "有" : "无");
    facts.add("语义节点数", String(result.endpoint.nodeCount));
    facts.add("素材", result.assetName);
    state.resultEl.append(facts.dl);
    finish(state);
  }

  function describeGoal(goal) {
    if (!goal) return "";
    if (goal.kind === "event") {
      return (goal.equals === false ? "不触发事件" : "触发事件") + `「${goal.name}」`;
    }
    if (goal.kind === "value") return `属性「${goal.path}」为 ${formatValue(goal.equals)}`;
    const label = goal.target?.label ?? "";
    if (goal.kind === "visible") return (goal.equals === false ? "隐藏" : "显示") + `「${label}」`;
    if (goal.kind === "focused") return (goal.equals === false ? "未聚焦" : "聚焦") + `「${label}」`;
    return (goal.equals === false ? "未选中" : "选中") + `「${label}」`;
  }

  return { compare: renderCompare, coverage: renderCoverage, aot: renderAot, history: renderHistory };
}
