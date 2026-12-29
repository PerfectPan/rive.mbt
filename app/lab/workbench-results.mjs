import { mountWorkbenchResult } from "./ui/_build/js/release/build/lab.js";
import { MAX_STEPS } from "../../packages/lab/trace.mjs";
import {
  describeDifference, drawOutcome, formatDuration, formatValue, limitLabel, runtimeLabel,
} from "./workbench-logic.mjs";

const short = value => {
  const text = String(value ?? "");
  return text.length > 4096 ? text.slice(0, 4095) + "…" : text;
};

function labels(items, project = short) {
  const result = (items ?? []).slice(0, 64).map(project);
  if (items?.length > 64) result.push("…");
  return result;
}

function steps(trace) {
  return trace?.steps ? trace.steps.slice(0, MAX_STEPS).map(step => short(JSON.stringify(step))) : undefined;
}

function difference(first, peers) {
  if (!first?.field) return undefined;
  return {
    index: first.index, op: short(first.op), field: short(first.field),
    left: short(formatValue(first.left)), right: short(formatValue(first.right)),
    description: short(describeDifference(first, peers)),
    targets: labels(first.targets, chain => labels(chain, part => short(part.label)).filter(Boolean).join(" / "))
      .filter(Boolean).map(short),
  };
}

function compareReport(result) {
  const hasWitness = result.status === "different" && result.first;
  return {
    local_pair: result.kind === "local", left: short(result.leftName), right: short(result.rightName),
    status: result.status, backend: result.backendLabel, duration: formatDuration(result.durationMs),
    probe_method: result.method ?? "", probes: result.composedProbes ?? 0, attempts: result.attempts ?? 0,
    failed: result.failed ?? 0, minimal: Boolean(result.minimal), limits: labels(result.limitedBy, limitLabel),
    first: difference(result.first), left_steps: hasWitness ? steps(result.leftTrace) : undefined,
    right_steps: hasWitness && result.rightTrace?.steps.length !== result.leftTrace?.steps.length ? steps(result.rightTrace) : undefined,
  };
}

function endpoint(observation) {
  return {
    events: labels(observation.events), values: Object.entries(observation.values).slice(0, 64)
      .map(([key, value]) => [short(key), short(value)]),
    inputs: labels(observation.inputs),
    selected: labels(observation.selected), focus: Boolean(observation.focus), nodes: observation.nodeCount,
  };
}

function historyReport(result) {
  return {
    runtime: result.runtimeLabel, position: result.position, total: result.total, asset: short(result.assetName),
    duration: formatDuration(result.elapsedMs), endpoint: endpoint(result.endpoint),
  };
}

function coverageReport(result) {
  const c = result.coverage;
  const goal = result.goal;
  const actions = c?.semanticActions ?? [];
  const inputs = c?.inputs ?? [];
  const failures = result.failures ?? [];
  return {
    status: result.status, asset: short(result.assetName), mode: result.mode, position: result.position,
    duration: formatDuration(result.durationMs), attempts: result.attempts, limits: labels(result.limitedBy, limitLabel),
    goal: goal ? { kind: goal.kind, name: short(goal.name ?? goal.path ?? goal.target?.label),
      value: short(formatValue(goal.equals)), negative: goal.equals === false } : undefined,
    first: difference(result.first, { left: runtimeLabel("moonbit"), right: runtimeLabel("official") }),
    reached: result.kind === "goal" && result.first ? { index: result.first.index, op: short(result.first.op) } : undefined,
    steps: result.kind === "goal" ? steps(result.witness) : result.peerTrace ? steps(result.reduced?.trace) : undefined,
    coverage: c ? {
      observations: c.observations, truncated: Boolean(c.observationsTruncated), events: labels(c.events),
      raw_changes: c.rawChanges ?? 0, echoes: c.writeEchoes ?? 0,
      action_count: actions.length, actions: actions.slice(0, 32).map(item => ({
        name: short(item.target?.label ?? item.name), action: short(item.action),
      })),
      uncovered_count: c.uncovered?.count ?? 0, uncovered: (c.uncovered?.items ?? []).slice(0, 32).map(item => ({
        reason: item.reason ? short(limitLabel(item.reason)) : "", via: short(item.via),
        name: short(item.name), error: short(item.error),
      })),
      input_count: inputs.length, inputs: inputs.slice(0, 128).map(input => ({
        index: input.index, name: short(input.name), kind: input.kind, attempted: Boolean(input.attempted),
        count: input.values?.length ?? 0, candidates: input.candidates?.length ?? 0,
        values: input.values?.length ? short(JSON.stringify(input.values)) : "",
      })),
    } : undefined,
    failure_count: failures.length, failures: failures.slice(0, 4).map(item => short(item.error)),
  };
}

export function createResults({ host, setError, onCandidates, onDone }) {
  const regions = new WeakMap();

  function render(state, mode, report, frames) {
    const token = ++state.drawToken;
    const payload = report ? JSON.stringify(report) : "";
    let region = regions.get(state);
    if (!region) {
      region = {};
      regions.set(state, region);
      mountWorkbenchResult(state.resultEl.id, mode, (replace, updateFrame) => {
        region.replace = replace;
        region.updateFrame = updateFrame;
        region.send?.();
      }, readyToken => {
        if (readyToken === state.drawToken) region.paint?.();
      });
    }
    region.send = () => {
      region.send = undefined;
      region.replace(token, mode, payload);
    };
    region.paint = () => {
      region.paint = undefined;
      for (const [slot, frame] of frames.entries()) void paint(slot, frame);
    };
    if (region.replace) region.send();
    onDone(state.id);

    async function paint(slot, [runtime, asset, trace]) {
      const canvas = state.resultEl.querySelector(`[data-outcome="${slot}"]`);
      if (!canvas || token !== state.drawToken) return;
      try {
        // Why: a late SDK replay may draw after the next result has reused this canvas.
        // Keep its pixels private until the currently displayed result is confirmed.
        const surface = canvas.ownerDocument.createElement("canvas");
        const info = await drawOutcome({ host, runtime, asset, trace, canvas: surface });
        if (token !== state.drawToken) return;
        canvas.width = surface.width;
        canvas.height = surface.height;
        canvas.getContext("2d").drawImage(surface, 0, 0);
        region.updateFrame(token, slot, `${info.width}×${info.height}`,
          mode === "goal" ? JSON.stringify(endpoint(info.endpoint)) : "", "");
      } catch (error) {
        if (token !== state.drawToken) return;
        const message = short(error?.message || error);
        region.updateFrame(token, slot, "", "", message);
        setError(state.id, message);
      }
    }
  }

  return {
    compare(state) {
      const r = state.result;
      const frames = r?.status === "different" && r.first ? [
        [r.runtime, r.leftAsset, r.leftTrace], [r.runtime, r.rightAsset, r.rightTrace],
      ] : [];
      render(state, "compare", r && compareReport(r), frames);
    },
    coverage(state, mode) {
      const r = state.result;
      const frames = r?.kind === "goal" && r.status === "reached" && r.witness
        ? [["moonbit", r.asset, r.witness]]
        : r?.kind === "coverage" && r.status === "different" && r.first && r.reduced?.trace && r.peerTrace
          ? [["moonbit", r.asset, r.reduced.trace], ["official", r.asset, r.peerTrace]] : [];
      if (r?.coverage) onCandidates(r);
      render(state, r?.kind ?? mode, r && coverageReport(r), frames);
    },
    history(state) {
      const r = state.result;
      render(state, "history", r && historyReport(r), []);
    },
  };
}
