import assert from "node:assert/strict";
import test from "node:test";
import { createResults } from "../app/lab/workbench-results.mjs";
import { flush, labDOM } from "./fixtures/lab-dom.mjs";

const trace = { version: 1, steps: [{ op: "observe" }] };
const name = '<img src=x onerror="boom">';

function mount(t) {
  const document = labDOM(t, "<div id=wbResult-compare></div><div id=wbResult-coverage></div><div id=wbResult-history></div>");
  const { HTMLCanvasElement } = document.defaultView;
  const oldContext = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function () {
    return { drawImage: surface => { this.paint = surface.paint; } };
  };
  t.after(() => { HTMLCanvasElement.prototype.getContext = oldContext; });
  const pending = [], errors = [], candidates = [];
  const host = { engineFor(runtime, asset) {
    const deferred = Promise.withResolvers();
    pending.push({ ...deferred, asset, runtime });
    return deferred.promise;
  } };
  return { results: createResults({ host, setError: (_, error) => errors.push(error),
    onCandidates: report => candidates.push(report), onDone() {} }), pending, errors, candidates,
    state(id) { return { id, drawToken: 0, result: null, resultEl: document.getElementById(`wbResult-${id}`) }; },
  };
}

const raw = { nodes: [], events: [name], values: { count: 3 }, inputs: [], focus: true };
function backend(stamp) {
  return { open: async (_, canvas) => ({ width: 12, height: 9,
    read: () => raw, do() {}, draw() { canvas.paint = stamp; }, dispose() {},
  }) };
}

test("late outcome replays cannot replace pixels, captions or errors in the next comparison", async t => {
  const { results, pending, errors, state } = mount(t);
  const pair = state("compare"), root = pair.resultEl;
  results.compare(pair);
  await flush();
  assert.match(root.textContent, /运行对比后/);
  pair.result = { kind: "local", leftName: name, rightName: "new", status: "different",
    backendLabel: "MoonBit", runtime: "moonbit", durationMs: 2, attempts: 1,
    first: { index: 1, op: "observe", field: "events", left: [name], right: [] },
    leftTrace: trace, rightTrace: trace, leftAsset: { id: 1 }, rightAsset: { id: 2 } };
  results.compare(pair);
  await flush();
  assert.deepEqual(pending.map(p => p.asset.id), [1, 2]);
  assert.equal(root.querySelector("img"), null);
  assert.match(root.textContent, /原始差异/);
  assert.equal(root.querySelector("ol").textContent, '{"op":"observe"}');
  pair.result = { ...pair.result, leftAsset: { id: 3 }, rightAsset: { id: 4 } };
  results.compare(pair);
  await flush();
  assert.deepEqual(pending.map(p => p.asset.id), [1, 2, 3, 4]);
  pending[2].resolve(backend("new-left"));
  pending[3].reject(Error("right unavailable"));
  await flush();
  pending[0].resolve(backend("old-left"));
  pending[1].reject(Error("obsolete"));
  await flush();
  assert.deepEqual(errors, ["right unavailable"]);
  const canvases = [...root.querySelectorAll("canvas")];
  assert.deepEqual(canvases.map(canvas => canvas.paint), ["new-left", undefined]);
  assert.deepEqual(canvases.map(canvas => canvas.hidden), [false, true]);
  assert.match(root.querySelector("figcaption").textContent, /旧版 · 12×9/);
  assert.match(root.textContent, /画面回放失败：right unavailable/);
  assert.doesNotMatch(root.textContent, /obsolete/);
});

test("goal witnesses and bounded coverage details remain distinct from history endpoints", async t => {
  const { results, pending, candidates, state } = mount(t);
  const search = state("coverage"), root = search.resultEl;
  const coverage = { observations: 1, events: [name], semanticActions: Array(38).fill({ name }),
    uncovered: { count: 70, items: [{ reason: "budget", via: "grid", name }] },
    inputs: [{ index: 0, name, kind: "number", attempted: true, values: [7], candidates: [2, 7] }] };
  search.result = { kind: "goal", asset: { id: "w" }, goal: { kind: "event", name }, status: "reached",
    durationMs: 3, attempts: 2, position: 0, mode: "board 0", assetName: name, first: { index: 1, op: "observe" },
    witness: trace, coverage, failures: [{ error: name }] };
  results.coverage(search, "goal");
  await flush();
  assert.deepEqual(candidates, [search.result]);
  pending[0].resolve(backend("witness"));
  await flush();
  assert.equal(root.querySelector("canvas").paint, "witness");
  assert.equal(root.querySelector("img"), null);
  assert.match(root.textContent, /到达时的状态：事件：<img/);
  assert.match(root.textContent, /语义动作 38 个/);
  assert.match(root.textContent, /显示 1 \/ 70/);
  assert.match(root.textContent, /尝试次数上限 · 指针网格/);
  assert.match(root.textContent, /候选 2/);
  assert.match(root.textContent, /回放失败 1 条：<img/);
  search.result = { ...search.result, goal: null, kind: "coverage", status: "no-difference" };
  results.coverage(search, "coverage");
  await flush();
  assert.equal(root.querySelector("canvas"), null);
  assert.match(root.textContent, /不比较像素/);
  const history = state("history");
  history.result = { runtimeLabel: "MoonBit", position: 3, total: 6, assetName: name, elapsedMs: 2,
    endpoint: { ...raw, selected: [name], inputs: [null, 1], nodeCount: 4 } };
  results.history(history);
  await flush();
  const historyText = history.resultEl.textContent;
  assert.match(historyText, /位置 3 \/ 6/);
  assert.match(historyText, /count=3/);
  assert.match(historyText, /未设置 \/ 1/);
  assert.equal(history.resultEl.querySelector("img"), null);
});
