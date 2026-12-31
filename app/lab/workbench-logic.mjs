import { standalonePage } from "../../packages/aot/page.mjs";
import { compare } from "../../packages/lab/compare.mjs";
import { search } from "../../packages/lab/search.mjs";
import { replay } from "../../packages/lab/session.mjs";
import { numericProbes } from "../../packages/lab/numbers.mjs";
import { assetDigest } from "../../packages/lab/trace.mjs";
import { checkedBytes } from "../../packages/lab/guard.mjs";
import { MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { Movie } from "../../packages/host/runtime.mjs";
import { RIV_EXTENSION_MESSAGE, openRivMessage } from "./error-copy.mjs";

export { MAX_FILE_BYTES };

export const MAX_AOT_BYTES = 1024 * 1024;
export const WORK_LIMIT = 64;
export const REDUCE_BUDGET = 8;

export const BUILTIN_GATE_WITNESS = Object.freeze({
  version: 1,
  board: 0,
  machine: 0,
  clip: -1,
  watch: [],
  steps: Object.freeze([
    Object.freeze({ op: "input", index: 0, value: 0.75 }),
    Object.freeze({ op: "input", index: 1, value: 1 }),
    Object.freeze({ op: "advance", seconds: 0 }),
  ]),
});

export function cloneWitness() {
  return {
    ...BUILTIN_GATE_WITNESS,
    watch: [...BUILTIN_GATE_WITNESS.watch],
    steps: BUILTIN_GATE_WITNESS.steps.map(step => ({ ...step })),
  };
}

export function searchOptions(signal) {
  return {
    depth: 1,
    budget: 8,
    grid: 0,
    waits: [],
    reduceBudget: REDUCE_BUDGET,
    work: { remaining: WORK_LIMIT },
    ...(signal ? { signal } : {}),
  };
}

export function runtimeLabel(runtime) {
  if (runtime === "official") return "官方 SDK";
  if (runtime === "aot") return "AOT";
  return "MoonBit";
}

export function modeKey(trace) {
  if (!trace) return "0/0/-1";
  return `${trace.board ?? 0}/${trace.machine ?? 0}/${trace.clip ?? -1}`;
}

export function prefixTrace(snapshot) {
  const trace = snapshot?.trace;
  if (!trace) {
    return { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
  }
  const total = Array.isArray(trace.steps) ? trace.steps.length : 0;
  const raw = Number.isInteger(snapshot?.position) ? snapshot.position : total;
  const position = Math.max(0, Math.min(total, raw));
  return {
    ...trace,
    watch: Array.isArray(trace.watch) ? trace.watch.map(item => ({ ...item })) : [],
    steps: Array.isArray(trace.steps) ? trace.steps.slice(0, position) : [],
  };
}

function assetSha(snapshot) {
  return snapshot?.asset?.sha256 ?? "";
}

export function coverageKey(snapshot) {
  if (!snapshot?.asset) return "coverage:none";
  const prefix = prefixTrace(snapshot);
  return [
    "coverage",
    assetSha(snapshot),
    modeKey(snapshot.trace),
    prefix.steps.length,
    JSON.stringify(prefix.steps),
  ].join("|");
}

export function aotKey(snapshot) {
  if (!snapshot?.asset) return "aot:none";
  return ["aot", assetSha(snapshot), modeKey(snapshot.trace)].join("|");
}

export function historyKey(snapshot) {
  if (!snapshot?.asset) return "history:none";
  const prefix = prefixTrace(snapshot);
  return [
    "history",
    assetSha(snapshot),
    snapshot.runtime ?? "moonbit",
    modeKey(snapshot.trace),
    Number.isInteger(snapshot.position) ? snapshot.position : prefix.steps.length,
    JSON.stringify(prefix.steps),
  ].join("|");
}

// Built-in and local pair results own their compared files and stay valid
// across live sample switches. Only the three live-bound tools can go stale.
export function staleFor(tool, result, snapshot) {
  if (!result) return false;
  if (tool === "coverage") return result.key !== coverageKey(snapshot);
  if (tool === "aot") return result.key !== aotKey(snapshot);
  if (tool === "history") return result.key !== historyKey(snapshot);
  return false;
}

export function formatBytes(bytes) {
  const value = Number(bytes) || 0;
  if (value < 1024) return `${value} B`;
  if (value < 1024 * 1024) return `${value} B（${(value / 1024).toFixed(1)} KiB）`;
  return `${value} B（${(value / (1024 * 1024)).toFixed(2)} MiB）`;
}

export function formatDuration(ms) {
  const value = Number(ms);
  if (!Number.isFinite(value)) return "—";
  if (value >= 1000) return `${(value / 1000).toFixed(2)} s`;
  return `${value.toFixed(1)} ms`;
}

export function formatMode(trace) {
  if (!trace) return "静态画板";
  const board = trace.board ?? 0;
  const machine = trace.machine ?? -1;
  const clip = trace.clip ?? -1;
  if (machine >= 0) return `画板 ${board} · 状态机 ${machine}`;
  if (clip >= 0) return `画板 ${board} · 时间线 ${clip}`;
  return `画板 ${board} · 静态画板`;
}

export function formatValue(value) {
  if (value === undefined) return "无";
  try {
    const text = JSON.stringify(value);
    return text === undefined ? String(value) : text;
  } catch {
    return String(value);
  }
}

const FIELD_LABELS = {
  events: "事件", focus: "键盘焦点", "inputs.length": "输入数量",
  "nodes.length": "控件数量", frame: "画面帧",
};
const NODE_FIELDS = {
  label: "标签", role: "角色", parent: "父级", stateFlags: "状态", traitFlags: "特征",
  bounds: "边界", value: "值", hint: "提示", headingLevel: "标题级别",
};

function differenceFieldLabel(field) {
  if (!field) return "结果";
  if (Object.hasOwn(FIELD_LABELS, field)) return FIELD_LABELS[field];
  if (field.startsWith("values.")) return "属性 " + field.slice(7);
  if (field.startsWith("inputs[")) return "输入 " + field.slice(7, -1);
  const node = /^nodes\[(\d+)\]\.(.+)$/.exec(field);
  if (node) return `控件 ${node[1]} 的${NODE_FIELDS[node[2]] || node[2]}`;
  return field;
}

export function describeDifference(first, { left = "旧版", right = "新版" } = {}) {
  if (!first) return "";
  if (first.field === "events" && Array.isArray(first.left) && Array.isArray(first.right)) {
    const leftEvents = first.left.map(String);
    const rightEvents = first.right.map(String);
    if (leftEvents.length && !rightEvents.length) {
      return `${left}触发事件 ${leftEvents.join("、")}，${right}没有触发。`;
    }
    if (rightEvents.length && !leftEvents.length) {
      return `${right}触发事件 ${rightEvents.join("、")}，${left}没有触发。`;
    }
    if (leftEvents.length && rightEvents.length) {
      return `${left}触发事件 ${leftEvents.join("、")}，${right}触发事件 ${rightEvents.join("、")}。`;
    }
  }
  const field = differenceFieldLabel(first.field);
  const step = Number.isInteger(first.index) && first.index > 0
    ? `第 ${first.index} 步${first.op ? `（${first.op}）` : ""}后，`
    : "";
  return `${step}${left}的${field}为 ${formatValue(first.left)}，${right}为 ${formatValue(first.right)}。`;
}

const LIMIT_LABELS = {
  budget: "尝试次数上限",
  depth: "探索深度上限",
  grid: "指针位置扫描上限",
  steps: "总步数上限",
  choices: "候选操作数量上限",
  capabilities: "运行时能力限制",
  replay: "回放失败",
  "total-budget": "总尝试次数上限",
  edges: "控件边缘采样上限",
  boundaries: "数值边界采样已截断",
  observations: "观察状态数量上限",
};

export function limitLabel(reason) {
  return LIMIT_LABELS[reason] ?? String(reason);
}

export function describePairStatus(status) {
  if (status === "different") return { label: "存在差异", tone: "bad" };
  if (status === "equal" || status === "no-difference") return { label: "限定范围内一致", tone: "ok" };
  if (status === "inconclusive") return { label: "本轮未得出结论", tone: "warn" };
  if (status === "compiled") return { label: "编译成功", tone: "ok" };
  if (status === "replayed") return { label: "重放完成", tone: "ok" };
  if (status === "reached") return { label: "已找到", tone: "ok" };
  if (status === "not-found") return { label: "未找到", tone: "warn" };
  return { label: String(status), tone: "warn" };
}

export function summarizeObservation(snapshot) {
  const nodes = snapshot?.nodes ?? [];
  const selected = nodes
    .filter(node => (node.stateFlags & 2) !== 0)
    .map(node => node.label || `控件 ${node.key ?? ""}`);
  return {
    events: [...(snapshot?.events ?? [])],
    values: { ...(snapshot?.values ?? {}) },
    inputs: [...(snapshot?.inputs ?? [])],
    focus: Boolean(snapshot?.focus),
    nodeCount: nodes.length,
    selected,
  };
}

export function describeEndpoint(endpoint) {
  if (!endpoint) return "";
  const parts = [];
  parts.push("事件：" + (endpoint.events.length ? endpoint.events.join("、") : "无"));
  const values = Object.values(endpoint.values);
  parts.push("属性：" + (values.length ? values.map(String).join(" / ") : "无"));
  if (endpoint.selected.length) parts.push("选中：" + endpoint.selected.join("、"));
  if (endpoint.focus) parts.push("键盘焦点：有");
  return parts.join(" · ");
}

export function gatePairAssets(gatePair) {
  if (!Array.isArray(gatePair) || gatePair.length !== 2 ||
    !(gatePair[0] instanceof Uint8Array) || !(gatePair[1] instanceof Uint8Array) ||
    !gatePair[0].length || !gatePair[1].length) {
    throw Error("内置对照字节不可用（host.gatePair 需要旧版和新版两份字节）");
  }
  return [
    {
      id: "gate-old",
      name: "旧版（门槛 75%）",
      bytes: new Uint8Array(gatePair[0]),
    },
    {
      id: "gate-new",
      name: "新版（门槛 90%）",
      bytes: new Uint8Array(gatePair[1]),
    },
  ];
}

function pairResult({
  scope, kind, left, right, first, reduced, peerTrace = null, witness, trace, pairKey = "",
  runtime, backendLabel, fallbackReason = null, status, attempts, failed,
  minimal, limitedBy = [], coverage = null, method = "", composedProbes = 0, started,
}) {
  const reducedReport = reduced ?? null;
  // Each side keeps its own asset-bound trace. search() returns a left trace
  // and separately a peer trace carrying the right digest; losing it makes the
  // right outcome fail the SHA-256 gate even though the witness is valid.
  const leftTrace = reducedReport?.trace ?? trace ?? witness;
  const rightTrace = peerTrace ?? reducedReport?.trace ?? trace ?? witness;
  return {
    scope,
    kind,
    pairKey,
    runtime,
    backendLabel,
    fallbackReason,
    leftName: left.name,
    rightName: right.name,
    leftAsset: left,
    rightAsset: right,
    status,
    equal: status === "equal",
    first: first ?? null,
    reduced: reducedReport,
    witness: trace ?? witness ?? null,
    leftTrace,
    rightTrace,
    attempts: attempts ?? reducedReport?.attempts ?? 0,
    failed: failed ?? reducedReport?.failed ?? 0,
    minimal: minimal ?? reducedReport?.minimal ?? false,
    limitedBy,
    coverage,
    method,
    composedProbes,
    durationMs: performance.now() - started,
  };
}

export async function runBuiltinCompare({ host, signal, runtime = "official" } = {}) {
  const [left, right] = gatePairAssets(host?.gatePair);
  const trace = cloneWitness();
  const started = performance.now();
  const used = runtime;
  const label = runtimeLabel(used);
  let leftBackend;
  let rightBackend;
  try {
    // Both sides must come from the same backend. Allocate into locals first so
    // a failure on the right can never leave the left backend paired with an
    // undefined peer, and surface the real initialization error without a
    // silent fallback to another runtime.
    const first = await host.engineFor(used, left, trace);
    const second = await host.engineFor(used, right, trace);
    leftBackend = first;
    rightBackend = second;
  } catch (error) {
    if (signal?.aborted || error?.name === "AbortError") throw error;
    const message = error?.message || String(error);
    throw new Error(`${label} 初始化失败：${message}`, { cause: error });
  }
  const report = await compare(leftBackend, rightBackend, trace, {
    shrink: true,
    budget: 16,
    signal,
  });
  const status = report.equal ? "equal" : "different";
  return pairResult({
    scope: "compare",
    kind: "builtin",
    left,
    right,
    first: report.first ?? null,
    reduced: report.reduced ?? null,
    witness: trace,
    trace,
    runtime: used,
    backendLabel: label,
    status,
    attempts: report.reduced?.attempts ?? 0,
    failed: report.reduced?.failed ?? 0,
    minimal: report.reduced?.minimal ?? false,
    method: "witness",
    started,
  });
}

export async function validateLocalAsset({ name, size, bytes } = {}) {
  if (typeof name !== "string" || !name.toLowerCase().endsWith(".riv")) {
    throw Error(RIV_EXTENSION_MESSAGE);
  }
  if (!(bytes instanceof Uint8Array)) throw Error("无法读取本地文件内容，请重新选择文件。");
  const declared = Number.isFinite(size) ? size : bytes.length;
  if (declared <= 0 || bytes.length <= 0) throw Error("文件是空的，请选择非空的 .riv 文件。");
  if (declared > MAX_FILE_BYTES || bytes.length > MAX_FILE_BYTES) {
    throw Error("文件超过 16 MiB 上限，请换用不超过 16 MiB 的 .riv 文件。");
  }
  let copy;
  try {
    copy = checkedBytes(bytes);
  } catch (error) {
    throw Error(openRivMessage(error?.message || String(error), { preflight: true }), { cause: error });
  }
  const sha256 = await assetDigest(copy);
  let movie;
  try {
    movie = new Movie(copy);
    const boards = movie.info?.boards ?? [];
    if (!boards.length) {
      throw Error("这个 .riv 文件里没有画板，无法对照。请换用包含画板的文件。");
    }
    const board = boards[0];
    const machine = board.machines?.length ? 0 : -1;
    const clip = machine < 0 && board.timelines?.length ? 0 : -1;
    return {
      id: name,
      name,
      bytes: copy,
      sha256,
      board: 0,
      machine,
      clip,
      boardName: board.name || "画板 1",
      width: board.width,
      height: board.height,
    };
  } finally {
    movie?.dispose();
  }
}

export function localPairKey(left, right) {
  if (!left || !right) return "";
  return `${left.sha256}:${right.sha256}`;
}

export function makeLocalTrace(left, right) {
  if (!left || !right) throw Error("请先选择旧版和新版 .riv 文件。");
  if (left.width !== right.width || left.height !== right.height) {
    throw Error("两份文件的画板尺寸不同，无法对照。请换用画板尺寸相同的文件。\n原始诊断：Incompatible artboard dimensions");
  }
  if (left.machine !== right.machine || left.clip !== right.clip) {
    throw Error("两份文件的播放模式不同，无法对照。请换用播放模式相同的文件。\n原始诊断：Incompatible playback mode");
  }
  return {
    version: 1,
    board: left.board,
    machine: left.machine,
    clip: left.clip,
    watch: [],
    steps: [],
  };
}

function sameInputs(left, right) {
  if (left.length !== right.length) return false;
  return left.every((item, index) => {
    const peer = right[index];
    return peer && item.name === peer.name && item.kind === peer.kind;
  });
}

async function readInputs(backend, trace) {
  const driver = await backend.open(trace);
  try {
    return driver.inputs ?? [];
  } finally {
    driver.dispose();
  }
}

// A single-action search cannot combine a numeric condition with a trigger.
// After the fixed bounded search, probe one real composed input trace derived
// from the actual input schema; accept it only when compare reports a witness.
async function probeComposedPair(leftBackend, rightBackend, base, signal, remaining) {
  const outcome = { report: null, trace: null, probes: 0, skipped: false };
  if (!(remaining > 0) || typeof leftBackend.boundaries !== "function" ||
    typeof rightBackend.boundaries !== "function") {
    outcome.skipped = true;
    return outcome;
  }
  const leftInputs = await readInputs(leftBackend, base);
  if (!leftInputs.length) return outcome;
  const rightInputs = await readInputs(rightBackend, base);
  if (!sameInputs(leftInputs, rightInputs)) return outcome;
  let numbers = new Map();
  try {
    const report = await numericProbes([leftBackend, rightBackend], base, leftInputs);
    numbers = report.numbers;
  } catch {
    numbers = new Map();
  }
  const numericSlots = [];
  for (const [index, input] of leftInputs.entries()) {
    if (input.kind === "number") numericSlots.push(index);
  }
  const candidateValues = index => {
    const values = numbers instanceof Map && numbers.has(index)
      ? [...numbers.get(index)].filter(value => Number.isFinite(value) && Number.isFinite(Math.fround(value)))
      : [];
    return values.length ? values : [0.5, 1];
  };
  // Bound the composed sample explicitly: at most three candidate values and
  // no more than the remaining shared work allowance. A sampled endpoint that
  // matches is not evidence that the two files are completely identical.
  const candidates = numericSlots.length ? candidateValues(numericSlots[0]).slice(0, 3) : [null];
  for (const candidate of candidates) {
    if (outcome.probes >= remaining) {
      outcome.skipped = true;
      break;
    }
    signal?.throwIfAborted?.();
    const steps = [];
    for (const [index, input] of leftInputs.entries()) {
      if (input.kind === "trigger") {
        steps.push({ op: "input", index, value: 1 });
      } else if (input.kind === "boolean") {
        steps.push({ op: "input", index, value: 1 });
      } else if (input.kind === "number") {
        const value = numericSlots[0] === index && candidate !== null
          ? candidate
          : candidateValues(index)[0];
        steps.push({ op: "input", index, value });
      }
    }
    if (!steps.length) continue;
    steps.push({ op: "advance", seconds: 0 });
    const trace = {
      version: 1,
      board: base.board,
      machine: base.machine,
      clip: base.clip,
      watch: [],
      steps,
    };
    outcome.probes++;
    let report;
    try {
      report = await compare(leftBackend, rightBackend, trace, {
        shrink: true,
        budget: Math.max(1, Math.min(8, remaining - outcome.probes)),
        signal,
      });
    } catch (error) {
      if (signal?.aborted || error?.name === "AbortError") throw error;
      continue;
    }
    if (!report.equal) {
      outcome.report = report;
      outcome.trace = trace;
      return outcome;
    }
  }
  return outcome;
}

export async function runLocalPair({ host, left, right, signal } = {}) {
  if (!left || !right) throw Error("请先选择旧版和新版 .riv 文件。");
  const base = makeLocalTrace(left, right);
  const started = performance.now();
  const pairKey = localPairKey(left, right);
  const leftBackend = await host.engineFor("moonbit", left, base);
  const rightBackend = await host.engineFor("moonbit", right, base);
  signal?.throwIfAborted?.();
  const options = searchOptions(signal);
  let report;
  try {
    report = await search(leftBackend, base, {
      right: rightBackend,
      ...options,
    });
  } catch (error) {
    if (error?.code === "incompatible" && /^Incompatible input/.test(error.message || "")) {
      throw Error("两份文件的输入项不一致（名称、类型或顺序不同），无法对照。请换用输入项相同的文件。\n原始诊断：" + error.message, { cause: error });
    }
    throw error;
  }
  if (report.status === "different") {
    return pairResult({
      scope: "local",
      kind: "local",
      pairKey,
      left,
      right,
      first: report.first,
      reduced: report.reduced,
      peerTrace: report.peerTrace ?? null,
      witness: report.reduced?.trace ?? base,
      trace: base,
      runtime: "moonbit",
      backendLabel: "MoonBit 双实例",
      status: "different",
      attempts: report.reduced?.attempts ?? 0,
      failed: report.reduced?.failed ?? 0,
      minimal: report.reduced?.minimal ?? false,
      limitedBy: report.limitedBy ?? [],
      coverage: report.coverage ?? null,
      method: "search",
      started,
    });
  }
  const remaining = options.work?.remaining ?? 0;
  const composed = await probeComposedPair(leftBackend, rightBackend, base, signal, remaining);
  if (composed.report) {
    const { report: compared, trace } = composed;
    return pairResult({
      scope: "local",
      kind: "local",
      pairKey,
      left,
      right,
      first: compared.first,
      reduced: compared.reduced,
      witness: trace,
      trace,
      runtime: "moonbit",
      backendLabel: "MoonBit 双实例",
      status: "different",
      attempts: compared.reduced?.attempts ?? 0,
      failed: compared.reduced?.failed ?? 0,
      minimal: compared.reduced?.minimal ?? false,
      limitedBy: [],
      method: "composed",
      composedProbes: composed.probes,
      started,
    });
  }
  return pairResult({
    scope: "local",
    kind: "local",
    pairKey,
    left,
    right,
    first: null,
    reduced: null,
    witness: base,
    trace: base,
    runtime: "moonbit",
    backendLabel: "MoonBit 双实例",
    status: report.status,
    attempts: report.attempts,
    failed: report.failures?.length ?? 0,
    limitedBy: report.limitedBy ?? [],
    coverage: report.coverage ?? null,
    method: "search",
    composedProbes: composed.probes,
    started,
  });
}

export async function runCoverage({ host, snapshot, goal = null, signal } = {}) {
  const asset = snapshot?.asset;
  if (!asset) throw Error("当前没有已加载素材");
  const prefix = prefixTrace(snapshot);
  const key = coverageKey(snapshot);
  const started = performance.now();
  const left = await host.engineFor("moonbit", asset, prefix);
  let report;
  if (goal) {
    report = await search(left, prefix, {
      goal,
      ...searchOptions(signal),
    });
  } else {
    const right = await host.engineFor("official", asset, prefix);
    report = await search(left, prefix, {
      right,
      ...searchOptions(signal),
    });
  }
  return {
    scope: "coverage",
    kind: goal ? "goal" : "coverage",
    key,
    asset,
    assetName: asset.name,
    assetSha: asset.sha256,
    mode: formatMode(prefix),
    position: snapshot.position ?? prefix.steps.length,
    goal,
    status: report.status,
    first: report.first ?? null,
    reduced: report.reduced ?? null,
    peerTrace: report.peerTrace ?? null,
    witness: report.trace ?? null,
    coverage: report.coverage ?? null,
    limitedBy: report.limitedBy ?? [],
    attempts: report.attempts ?? 0,
    failures: report.failures ?? [],
    durationMs: performance.now() - started,
  };
}

export async function drawOutcome({ host, runtime, asset, trace, canvas }) {
  if (!canvas) throw Error("缺少结果画布");
  if (!asset) throw Error("结果缺少素材");
  if (!trace) throw Error("结果缺少操作记录");
  const backend = await host.engineFor(runtime, asset, trace);
  const session = await replay(backend, trace, { canvas });
  try {
    const { driver } = session;
    const width = driver.width;
    const height = driver.height;
    const scale = Math.min(2, 520 / Math.max(1, width, height));
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
    const draws = driver.draw();
    return {
      width,
      height,
      draws,
      endpoint: summarizeObservation(driver.read()),
    };
  } finally {
    session.dispose();
  }
}

export async function runAotCompile({ host, snapshot } = {}) {
  const asset = snapshot?.asset;
  if (!asset) throw Error("当前没有已加载素材");
  const size = asset.bytes?.length ?? 0;
  if (size > MAX_AOT_BYTES) {
    throw Error(`文件超过 AOT 编译上限（1 MiB），当前 ${formatBytes(size)}。请换用不超过 1 MiB 的 .riv 文件。`);
  }
  const trace = prefixTrace(snapshot);
  const key = aotKey(snapshot);
  const started = performance.now();
  const compiled = await host.compileAot(asset, trace);
  const elapsedMs = performance.now() - started;
  const contents = compiled?.contents;
  if (typeof contents !== "string") throw Error("AOT 编译器没有返回模块内容");
  const mode = Array.isArray(compiled.mode)
    ? [...compiled.mode]
    : [trace.board ?? 0, trace.machine ?? -1, trace.clip ?? -1];
  return {
    scope: "aot",
    key,
    asset,
    assetName: asset.name,
    assetSha: asset.sha256,
    contents,
    info: compiled.info ?? null,
    mode,
    modeLabel: formatMode(trace),
    utf8Bytes: new TextEncoder().encode(contents).length,
    chars: contents.length,
    elapsedMs,
  };
}

export function downloadAot({ host, asset, result, format = "mjs" } = {}) {
  if (!result || typeof result.contents !== "string") throw Error("没有可下载的编译结果");
  if (!asset) throw Error("当前没有已加载素材");
  if (format === "html") {
    const name = `${asset.id || "rive"}-control.html`;
    const html = standalonePage(new TextEncoder().encode(result.contents), result.info ?? undefined);
    host.download(name, new Blob([html], { type: "text/html" }));
    return name;
  }
  if (format !== "mjs") throw Error("不支持的控件格式");
  const name = `${asset.id || "rive"}.mjs`;
  host.download(name, new Blob([result.contents], { type: "text/javascript" }));
  return name;
}

export async function runHistoryReplay({ host, snapshot } = {}) {
  const asset = snapshot?.asset;
  if (!asset) throw Error("当前没有已加载素材");
  const runtime = snapshot.runtime ?? "moonbit";
  const prefix = prefixTrace(snapshot);
  const position = Number.isInteger(snapshot.position)
    ? Math.max(0, Math.min(prefix.steps.length, snapshot.position))
    : prefix.steps.length;
  const key = historyKey(snapshot);
  const started = performance.now();
  const backend = await host.engineFor(runtime, asset, prefix);
  const session = await replay(backend, prefix, { until: position });
  try {
    const endpoint = summarizeObservation(session.driver.read());
    return {
      scope: "history",
      key,
      assetName: asset.name,
      runtime,
      runtimeLabel: runtimeLabel(runtime),
      position,
      total: snapshot.trace?.steps?.length ?? 0,
      endpoint,
      elapsedMs: performance.now() - started,
    };
  } finally {
    session.dispose();
  }
}
