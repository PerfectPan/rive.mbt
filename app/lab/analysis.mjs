import { compare } from "../../packages/lab/compare.mjs";
import { explore, sweep } from "../../packages/lab/explore.mjs";
import { selectorFor } from "../../packages/lab/selector.mjs";
import { enhanceSelect } from "../shared/picker.mjs";
import { byId as $ } from "./elements.mjs";
import { mountAnalysisPane } from "./ui/_build/js/release/build/lab.js";
import { bindView } from "./view.mjs";
import { describeDifference, runtimeLabel } from "./workbench-logic.mjs";

let resetHint;
export function hint(id) { resetHint(id); }

function routes({ states, edges, limitedBy }) {
  const names = states.map(({ state }) => state.nodes.filter(n => n.stateFlags & 2).map(n => n.label).join(" / ") ||
    Object.values(state.values).map(String).join(" / "));
  const headers = [...new Set(edges.filter(e => e.target?.role === 12).map(e => e.target.label))];
  const matrix = headers.length === 3 && names.length <= 6 && names.every(Boolean) &&
    edges.length === names.length * headers.length * 2 &&
    names.every((_, i) => headers.every(label => ["tap", "pointer"].every(via =>
      edges.some(e => e.from === i && e.target?.label === label && e.via === via))));
  return {
    states: states.length, edges: edges.length, limited: Boolean(limitedBy.length),
    matrix: matrix ? { headers, rows: names.map((name, i) => [name, headers.map(label => ({
      edge: edges.findIndex(e => e.from === i && e.target?.label === label && e.via === "pointer"),
      selected: edges.filter(e => e.from === i && e.target?.label === label).every(e => e.selected),
    }))]) } : undefined,
    paths: matrix ? [] : edges.flatMap((e, edge) => e.change || e.selected === false ? [{
      edge, from: e.from, via: e.via, target: e.target?.label || e.name || (e.via === "grid"
        ? Math.round(e.steps[0].x) + ", " + Math.round(e.steps[0].y) : ""),
      end: e.to === null ? "未展开" : names[e.to] || "状态 " + e.to,
    }] : []),
  };
}

export function installAnalysis({ current, engine, replace, task }) {
  let id = 0, pending, scanTarget, picker, followEdge, followPoint, reduced, targets, scanState;
  const present = bindView(subscribe => mountAnalysisPane(subscribe, act, () => {
    const next = $("scanTarget");
    if (scanTarget === next) { picker?.sync(); return; }
    picker?.destroy();
    scanTarget = next;
    picker = next ? enhanceSelect(next) : null;
  }));
  const publish = state => present(JSON.stringify({ id, ...state }));
  function invalidate() {
    pending?.abort();
    id++;
    followEdge = followPoint = reduced = targets = scanState = undefined;
  }
  resetHint = hint => { invalidate(); publish({ hint }); };
  function job(label, run) {
    pending?.abort();
    const controller = new AbortController();
    pending = controller;
    const source = current();
    const valid = () => !controller.signal.aborted && source.primary === current().primary;
    return task(async () => {
      if (!valid()) return;
      try { await run(source, controller.signal, valid); }
      catch (error) { if (valid()) throw error; }
      finally { if (pending === controller) pending = undefined; }
    }, label);
  }
  function act(page, name, index) {
    if (page !== id) return;
    const load = (trace, pair) => task(() => { if (page === id) return replace(trace, pair); });
    if (name === "edge") { const trace = followEdge?.(index); if (trace) return load(trace); }
    if (name === "reduce" && reduced) return load(reduced, true);
    if (name === "point") {
      const trace = followPoint?.(index);
      if (!trace) return;
      scanState.selected = index;
      publish({ scan: scanState });
      return load(trace, true);
    }
    if (scanState && ["scan", "pointer", "hold", "semantic"].includes(name)) {
      if (name !== "scan") scanState.probe = name;
      return scan(targets[Number($("scanTarget")?.value ?? 0)], {
        start: $("scanStart").valueAsNumber, end: $("scanEnd").valueAsNumber, interval: $("scanInterval").valueAsNumber,
        via: scanState.probe === "semantic" ? "semantic" : "pointer", hold: scanState.probe === "hold" ? 16 : 0,
      });
    }
  }
  $("explore").onclick = () => {
    invalidate();
    publish({});
    return job("探索中", async ({ primary, trace }, signal, valid) => {
      const seed = { ...trace, steps: [] };
      const grid = primary.driver.read().nodes.length ? 0 : 3;
      const report = await explore(primary.engine, seed, { grid, budget: 48, signal });
      if (!valid()) return;
      followEdge = i => {
        const edge = report.edges[i];
        return edge && { ...seed, steps: [...report.states[edge.from].steps, ...edge.steps] };
      };
      publish({ routes: routes(report) });
    });
  };
  function scan(target, options) {
    id++;
    followPoint = scanState.points = scanState.selected = undefined;
    publish({ scan: scanState });
    return job("扫描中", async ({ primary, trace }, signal, valid) => {
      const seed = { ...trace, steps: [] };
      const right = primary.engine.runtime === "aot" ? "aot" : "moonbit";
      const [leftEngine, rightEngine] = await Promise.all([engine("official"), engine(right)]);
      signal.throwIfAborted();
      const report = await sweep(leftEngine, rightEngine, seed, target, { ...options, signal });
      if (!valid()) return;
      const sides = { left: runtimeLabel(report.left), right: runtimeLabel(report.right) };
      scanState.points = report.samples.map(s => ({ ms: s.ms, missing: Boolean(s.missing),
        difference: s.change ? describeDifference(s.change, sides) : "" }));
      followPoint = i => report.samples[i]?.steps && { ...seed, steps: report.samples[i].steps };
      publish({ scan: scanState });
    });
  }
  $("sweep").onclick = () => {
    invalidate();
    const { nodes } = current().primary.driver.read();
    targets = nodes.filter(n => n.actions?.includes("tap") || n.role === 1 || n.role === 12).map(n => selectorFor(nodes, n));
    if (!targets.length) { publish({ no_targets: true }); return; }
    scanState = { session: id, targets: targets.map(target => target.label), probe: "pointer" };
    return scan(targets[0]);
  };
  $("compare").onclick = () => {
    invalidate();
    publish({});
    return job("比对中", async ({ primary, trace }, signal, valid) => {
      const peer = await engine(primary.engine.runtime === "official" ? "moonbit" : "official");
      signal.throwIfAborted();
      const result = await compare(primary.engine, peer, trace, { shrink: true, budget: 48, everyStep: $("everyStep").checked, signal });
      if (!valid()) return;
      const left = runtimeLabel(result.left), right = runtimeLabel(result.right);
      const difference = { sides: left + " 与 " + right };
      if (!result.equal) {
        const { first } = result;
        reduced = result.reduced.trace;
        difference.witness = { detail: describeDifference(first, { left, right }),
          observation: `第 ${first.index} 步 · ${first.op} · ${first.field}：${JSON.stringify(first.left)} / ${JSON.stringify(first.right)}`,
          original: trace.steps.length, reduced: reduced.steps.length, minimal: result.reduced.minimal };
      }
      publish({ difference });
    });
  };
}
