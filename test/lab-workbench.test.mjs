import assert from "node:assert/strict";
import test from "node:test";
import { createHash } from "node:crypto";
import { createCanvas } from "@napi-rs/canvas";
import { installNodeCanvas } from "../tools/lab/node-canvas.mjs";
import { nodeOfficial } from "../tools/lab/official.mjs";
import { createBackend } from "../packages/lab/session.mjs";
import { generate, CompileError } from "../packages/aot/source.mjs";
import { compileTarget } from "../packages/lab/runtime/compiled.mjs";
import { assetDigest } from "../packages/lab/trace.mjs";
import { gateBoard, gateBytes } from "../tools/artboards/gate.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { Board } from "../tools/artboards/format.mjs";
import {
  MAX_AOT_BYTES,
  MAX_FILE_BYTES,
  searchOptions,
  modeKey,
  prefixTrace,
  coverageKey,
  aotKey,
  historyKey,
  staleFor,
  formatBytes,
  formatDuration,
  formatMode,
  limitLabel,
  describePairStatus,
  describeDifference,
  validateLocalAsset,
  localPairKey,
  makeLocalTrace,
  runBuiltinCompare,
  runLocalPair,
  runCoverage,
  runAotCompile,
  downloadAot,
  runHistoryReplay,
  drawOutcome,
} from "../app/lab/workbench-logic.mjs";
import { mountWorkbench } from "../app/lab/workbench.mjs";
import { historyNote } from "../app/lab/timeline.mjs";

installNodeCanvas({ blobOnly: true });
const official = await nodeOfficial();

const engineForFactory = {
  engineFor(runtime, asset, trace) {
    return createBackend(runtime, asset.bytes, { official });
  },
};
const host = {
  ...engineForFactory,
  gatePair: [gateBytes(0.75), gateBytes(0.9)],
};

async function localAsset(name, bytes) {
  return validateLocalAsset({ name: name + ".riv", size: bytes.length, bytes });
}

function canvasHash(canvas) {
  return createHash("sha256").update(canvas.toBuffer("image/png")).digest("hex");
}

test("keys and stale scopes separate live-bound tools from owned pairs", () => {
  const steps = [
    { op: "input", index: 0, value: 0.75 },
    { op: "advance", seconds: 0 },
  ];
  const trace = { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps };
  const asset = { sha256: "a".repeat(64), bytes: new Uint8Array([1]) };
  const snapshot = {
    asset, trace, position: 1, runtime: "moonbit", pair: false, backup: false, busy: false,
  };
  assert.equal(modeKey(trace), "0/0/-1");
  assert.deepEqual(prefixTrace(snapshot).steps, steps.slice(0, 1));
  const coverage = { key: coverageKey(snapshot), scope: "coverage" };
  const aot = { key: aotKey(snapshot), scope: "aot" };
  const history = { key: historyKey(snapshot), scope: "history" };
  assert.equal(staleFor("coverage", coverage, snapshot), false);
  assert.equal(staleFor("aot", aot, snapshot), false);
  assert.equal(staleFor("history", history, snapshot), false);

  const seeked = { ...snapshot, position: 2 };
  assert.equal(staleFor("coverage", coverage, seeked), true);
  assert.equal(staleFor("aot", aot, seeked), false);
  assert.equal(staleFor("history", history, seeked), true);

  const runtimeChanged = { ...snapshot, runtime: "official" };
  assert.equal(staleFor("coverage", coverage, runtimeChanged), false);
  assert.equal(staleFor("aot", aot, runtimeChanged), false);
  assert.equal(staleFor("history", history, runtimeChanged), true);

  const modeChanged = { ...snapshot, trace: { ...trace, machine: -1, clip: 0 } };
  assert.equal(staleFor("coverage", coverage, modeChanged), true);
  assert.equal(staleFor("aot", aot, modeChanged), true);
  assert.equal(staleFor("history", history, modeChanged), true);

  const assetChanged = { ...snapshot, asset: { ...asset, sha256: "b".repeat(64) } };
  assert.equal(staleFor("coverage", coverage, assetChanged), true);
  assert.equal(staleFor("aot", aot, assetChanged), true);
  assert.equal(staleFor("history", history, assetChanged), true);

  // Built-in/local pair results own their compared files and never go stale.
  assert.equal(staleFor("compare", { scope: "compare", kind: "builtin" }, assetChanged), false);
  assert.equal(staleFor("compare", { scope: "local", kind: "local" }, assetChanged), false);

  const options = searchOptions(new AbortController().signal);
  assert.equal(options.depth, 1);
  assert.equal(options.budget, 8);
  assert.equal(options.grid, 0);
  assert.deepEqual(options.waits, []);
  assert.equal(options.work.remaining, 64);
  assert.equal(options.reduceBudget, 8);
  assert.ok(options.signal);
  assert.equal(searchOptions().signal, undefined);

  assert.equal(describePairStatus("different").label, "存在差异");
  assert.equal(describePairStatus("reached").label, "已找到");
  assert.equal(limitLabel("budget"), "尝试次数上限");
  assert.equal(limitLabel("custom"), "custom");
  assert.equal(formatBytes(2048), "2048 B（2.0 KiB）");
  assert.equal(formatMode({ board: 0, machine: -1, clip: 0 }), "画板 0 · 时间线 0");
  assert.match(formatDuration(12.34), /ms$/);
});

test("built-in gate comparison finds the real witness, reduces it, and draws both outcomes", async () => {
  for (const runtime of ["official", "moonbit"]) {
    const result = await runBuiltinCompare({ host, runtime });
    assert.equal(result.status, "different");
    assert.equal(result.runtime, runtime);
    assert.equal(result.first.field, "events");
    assert.deepEqual(result.first.left, ["Success"]);
    assert.deepEqual(result.first.right, []);
    assert.equal(runtime === "official" ? result.first.index : result.first.index, runtime === "official" ? 3 : 2);
    assert.equal(result.reduced.minimal, true);
    assert.equal(result.reduced.trace.steps.length, runtime === "official" ? 3 : 2);
    assert.equal(result.leftTrace.sha256, undefined);
    assert.equal(result.rightTrace.sha256, undefined);

    const leftCanvas = createCanvas(320, 160);
    const rightCanvas = createCanvas(320, 160);
    const left = await drawOutcome({
      host, runtime, asset: result.leftAsset, trace: result.leftTrace, canvas: leftCanvas,
    });
    const right = await drawOutcome({
      host, runtime, asset: result.rightAsset, trace: result.rightTrace, canvas: rightCanvas,
    });
    assert.equal(left.width, 320);
    assert.equal(right.width, 320);
    assert.deepEqual(left.endpoint.events, ["Success"]);
    assert.deepEqual(right.endpoint.events, []);
    assert.notEqual(canvasHash(leftCanvas), canvasHash(rightCanvas));
  }
});

test("built-in compare surfaces right-backend failure and never silently switches runtime", async () => {
  const calls = [];
  const failing = {
    ...host,
    engineFor(runtime, asset, trace) {
      calls.push([runtime, asset.id]);
      if (runtime === "official" && asset.id === "gate-new") {
        return Promise.reject(Error("Right SDK refused"));
      }
      return host.engineFor(runtime, asset, trace);
    },
  };
  await assert.rejects(
    runBuiltinCompare({ host: failing }),
    error => /官方 SDK 初始化失败/.test(error.message) &&
      /Right SDK refused/.test(error.message) &&
      error.cause?.message === "Right SDK refused",
  );
  assert.deepEqual(calls, [["official", "gate-old"], ["official", "gate-new"]]);
});

test("local validation enforces extension, size, guard and metadata", async () => {
  const valid = await localAsset("gate", gateBytes(0.75));
  assert.equal(valid.name, "gate.riv");
  assert.equal(valid.sha256.length, 64);
  assert.equal(valid.board, 0);
  assert.equal(valid.machine, 0);
  assert.equal(valid.clip, -1);
  assert.equal(valid.width, 320);
  assert.equal(valid.height, 160);
  await assert.rejects(
    validateLocalAsset({ name: "notes.txt", size: 1, bytes: new Uint8Array([1]) }),
    /\.riv/,
  );
  await assert.rejects(
    validateLocalAsset({ name: "huge.riv", size: MAX_FILE_BYTES + 1, bytes: new Uint8Array(1) }),
    /16 MiB/,
  );
  await assert.rejects(
    validateLocalAsset({ name: "broken.riv", size: 2, bytes: new Uint8Array([1, 2]) }),
    /Cannot open this file/,
  );
});

test("local single-step pair keeps per-side traces bound to each file hash", async () => {
  const early = await localAsset("early", gateBytes(-0.1));
  const after = await localAsset("after", gateBytes(0.9));
  const result = await runLocalPair({ host, left: early, right: after });
  assert.equal(result.status, "different");
  assert.equal(result.leftTrace.sha256, early.sha256);
  assert.equal(result.rightTrace.sha256, after.sha256);
  assert.notEqual(result.leftTrace.sha256, result.rightTrace.sha256);
  assert.equal(result.reduced.first.field, "events");
  assert.deepEqual(result.first.left, ["Success"]);
  assert.deepEqual(result.first.right, []);

  const leftCanvas = createCanvas(320, 160);
  const rightCanvas = createCanvas(320, 160);
  const left = await drawOutcome({
    host, runtime: "moonbit", asset: result.leftAsset, trace: result.leftTrace, canvas: leftCanvas,
  });
  const right = await drawOutcome({
    host, runtime: "moonbit", asset: result.rightAsset, trace: result.rightTrace, canvas: rightCanvas,
  });
  assert.deepEqual(left.endpoint.events, ["Success"]);
  assert.deepEqual(right.endpoint.events, []);
  assert.notEqual(canvasHash(leftCanvas), canvasHash(rightCanvas));
});

test("local pair reports constrained conclusions, self-comparison and incompatible input", async () => {
  const low = await localAsset("low", gateBytes(0.75));
  const high = await localAsset("high", gateBytes(0.9));
  const pair = await runLocalPair({ host, left: low, right: high });
  assert.equal(pair.status, "different");
  assert.equal(pair.method, "composed");
  assert.ok(pair.composedProbes <= 3);
  assert.equal(pair.leftTrace.sha256, undefined);
  assert.equal(pair.rightTrace.sha256, undefined);

  const reverse = await runLocalPair({ host, left: high, right: low });
  assert.equal(reverse.status, "different");
  assert.deepEqual(reverse.first.left, []);
  assert.deepEqual(reverse.first.right, ["Success"]);

  const same = await runLocalPair({ host, left: low, right: low });
  assert.notEqual(same.status, "different");
  assert.equal(same.equal, false);
  assert.ok(same.composedProbes >= 0 && same.composedProbes <= 3);
  assert.equal(localPairKey(low, low), low.sha256 + ":" + low.sha256);

  const renamed = await localAsset("renamed", gateBoard(0.75, { progress: "score" }).bytes());
  await assert.rejects(
    runLocalPair({ host, left: low, right: renamed }),
    /Incompatible input names, kinds or order/,
  );
  const wide = await localAsset("wide", gateBoard(0.75, { width: 200 }).bytes());
  assert.throws(() => makeLocalTrace(low, wide), /Incompatible artboard dimensions/);
});

test("coverage and goal search use fresh backends, bounded options and leave the snapshot untouched", async () => {
  const bytes = skyBytes();
  const asset = { id: "sky", name: "山湖天色", bytes, sha256: await assetDigest(bytes) };
  const trace = {
    version: 1, sha256: asset.sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "mode", kind: "enum" }], steps: [],
  };
  const snapshot = { asset, trace, position: 0, runtime: "moonbit", pair: false, backup: false, busy: false };
  const beforeTrace = structuredClone(trace);
  const beforeBytes = Buffer.from(bytes);

  const coverage = await runCoverage({ host, snapshot });
  assert.equal(coverage.status, "no-difference");
  assert.equal(coverage.attempts, 6);
  assert.deepEqual(coverage.limitedBy, []);
  assert.ok(coverage.coverage.observations > 0);
  assert.equal(coverage.asset, asset);
  assert.equal(coverage.key, coverageKey(snapshot));
  assert.ok(coverage.durationMs >= 0);

  const goal = await runCoverage({
    host, snapshot, goal: { op: "expect", kind: "value", path: "mode", equals: "Night" },
  });
  assert.equal(goal.kind, "goal");
  assert.equal(goal.status, "reached");
  assert.equal(goal.attempts, 5);
  assert.equal(goal.witness.steps.at(-1).op, "advance");
  const canvas = createCanvas(300, 150);
  const hit = await drawOutcome({
    host, runtime: "moonbit", asset, trace: goal.witness, canvas,
  });
  assert.equal(hit.endpoint.values.mode, "Night");

  assert.deepEqual(trace, beforeTrace);
  assert.deepEqual(Buffer.from(bytes), beforeBytes);
  assert.equal(snapshot.position, 0);
  assert.equal(snapshot.runtime, "moonbit");
});

test("bounded search abort releases its instances and surfaces an abort", async () => {
  const controller = new AbortController();
  const stats = { active: 0, opened: 0 };
  const bytes = new Uint8Array([1, 2, 3]);
  const sha256 = await assetDigest(bytes);
  const fake = runtime => ({
    runtime,
    sha256,
    async boundaries() {
      return { sha256, entries: [], truncated: false };
    },
    async open() {
      stats.opened++;
      stats.active++;
      let closed = false;
      return {
        width: 10,
        height: 10,
        inputs: [{ name: "flag", kind: "boolean", initial: 0 }],
        capabilities: ["advance", "input"],
        read() {
          return { nodes: [], focus: false, values: {}, events: [], inputs: [0] };
        },
        do(step) {
          if (step.op === "advance") controller.abort();
          return null;
        },
        dispose() {
          if (closed) return;
          closed = true;
          stats.active--;
        },
      };
    },
  });
  const asset = { id: "fake", name: "Fake", bytes, sha256 };
  const trace = { version: 1, sha256, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
  const snapshot = { asset, trace, position: 0, runtime: "moonbit", pair: false, backup: false, busy: false };
  const fakeHost = {
    async engineFor(runtime) {
      return fake(runtime);
    },
  };
  await assert.rejects(
    runCoverage({ host: fakeHost, snapshot, signal: controller.signal }),
    error => error?.name === "AbortError" || /abort/i.test(error?.message || ""),
  );
  assert.ok(stats.opened >= 2);
  assert.equal(stats.active, 0);
});

test("AOT compile reports real UTF-8 size, refuses oversize, and preserves compiler errors", async () => {
  const bytes = skyBytes();
  const sha256 = await assetDigest(bytes);
  const asset = { id: "sky", name: "山湖天色", bytes, sha256 };
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1, watch: [], steps: [],
  };
  const snapshot = { asset, trace, position: 0, runtime: "moonbit", pair: false, backup: false, busy: false };
  const downloads = [];
  let compileCalls = 0;
  const compileHost = {
    ...host,
    compileAot(asset, compiledTrace) {
      compileCalls++;
      const { contents, info } = generate(asset.bytes, compileTarget(compiledTrace), "/* prelude */");
      return { contents, info, mode: [compiledTrace.board, compiledTrace.machine, compiledTrace.clip] };
    },
    download(name, blob) {
      downloads.push({ name, blob });
    },
  };
  const result = await runAotCompile({ host: compileHost, snapshot });
  assert.equal(result.scope, "aot");
  assert.equal(result.utf8Bytes, new TextEncoder().encode(result.contents).length);
  assert.ok(result.utf8Bytes > 0);
  assert.deepEqual(result.mode, [0, 0, -1]);
  assert.ok(result.elapsedMs >= 0);
  assert.equal(result.key, aotKey(snapshot));
  const name = downloadAot({ host: compileHost, asset, result });
  assert.equal(name, "sky.mjs");
  assert.equal(downloads.length, 1);
  assert.equal(downloads[0].name, "sky.mjs");
  assert.equal(await downloads[0].blob.text(), result.contents);

  const seeked = { ...snapshot, position: 0 };
  assert.equal(staleFor("aot", result, seeked), false);

  const huge = new Uint8Array(MAX_AOT_BYTES + 1);
  const hugeSnapshot = {
    ...snapshot,
    asset: { ...asset, bytes: huge, sha256: "c".repeat(64) },
  };
  compileCalls = 0;
  await assert.rejects(
    runAotCompile({
      host: { ...compileHost, compileAot() { compileCalls++; return compileHost.compileAot(asset, trace); } },
      snapshot: hugeSnapshot,
    }),
    /1 MiB/,
  );
  assert.equal(compileCalls, 0);

  const unsupported = new Board("Unsupported track", 160, 100);
  const shape = unsupported.oval(0, 15, 15, 25, 25, "EE4499");
  unsupported.clip("Morph", 60, [[shape.path, 20, [[0, 10], [60, 40]]]]);
  const badBytes = unsupported.bytes();
  const badAsset = { id: "bad", name: "Bad", bytes: badBytes, sha256: await assetDigest(badBytes) };
  const badTrace = { version: 1, sha256: badAsset.sha256, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
  const badSnapshot = { ...snapshot, asset: badAsset, trace: badTrace };
  await assert.rejects(
    runAotCompile({ host: compileHost, snapshot: badSnapshot }),
    error => error instanceof CompileError && /unsupported animated property/.test(error.message),
  );
});

test("history replay uses the selected runtime and reports the real prefix endpoint", async () => {
  const bytes = skyBytes();
  const sha256 = await assetDigest(bytes);
  const asset = { id: "sky", name: "山湖天色", bytes, sha256 };
  const steps = [
    { op: "set", path: "mode", kind: "enum", value: "Night" },
    { op: "advance", seconds: 0 },
  ];
  const trace = {
    version: 1, sha256, board: 0, machine: 0, clip: -1,
    watch: [{ path: "mode", kind: "enum" }], steps,
  };
  const called = [];
  const replayHost = {
    ...host,
    engineFor(runtime, target, traceInput) {
      called.push(runtime);
      return host.engineFor(runtime, target, traceInput);
    },
  };
  const snapshot = {
    asset, trace, position: 2, runtime: "official", pair: false, backup: false, busy: false,
  };
  const result = await runHistoryReplay({ host: replayHost, snapshot });
  assert.deepEqual(called, ["official"]);
  assert.equal(result.runtime, "official");
  assert.equal(result.runtimeLabel, "官方 SDK");
  assert.equal(result.position, 2);
  assert.equal(result.total, 2);
  assert.equal(result.endpoint.values.mode, "Night");
  assert.deepEqual(result.endpoint.selected, ["Night"]);
  assert.ok(result.elapsedMs >= 0);
  assert.equal(result.key, historyKey(snapshot));
  assert.equal(staleFor("history", result, snapshot), false);
  assert.equal(staleFor("history", result, { ...snapshot, runtime: "moonbit" }), true);
  assert.equal(staleFor("history", result, { ...snapshot, position: 1 }), true);
  assert.equal(snapshot.position, 2);
});

test("difference summary and history notes follow real data and context", () => {
  assert.equal(
    describeDifference({ field: "events", left: ["Success"], right: [] }),
    "旧版触发事件 Success，新版没有触发。",
  );
  assert.equal(
    describeDifference({ field: "events", left: [], right: ["Done"] }, { left: "MoonBit", right: "官方 SDK" }),
    "官方 SDK触发事件 Done，MoonBit没有触发。",
  );
  assert.match(
    describeDifference({ field: "values.mode", left: "Day", right: "Night" }, { left: "MoonBit", right: "官方 SDK" }),
    /MoonBit.*属性 mode.*"Day".*官方 SDK.*"Night"/,
  );
  assert.match(historyNote({ log: { steps: [] }, position: 0, backup: false }), /还没有操作记录/);
  assert.match(historyNote({ log: { steps: [] }, position: 0, backup: true }), /切回原分支/);
  assert.match(historyNote({ log: { steps: [{ op: "advance", seconds: 0 }] }, position: 0, backup: false }), /创建新分支/);
});

function fakeDocument() {
  const doc = { nodes: [], byId: new Map() };
  doc.createTextNode = text => ({ text, children: [] });
  doc.createElement = tagName => {
    const node = {
      tagName: tagName.toUpperCase(), ownerDocument: doc, children: [], dataset: {},
      listeners: {}, hidden: false, disabled: false, textContent: "", className: "",
      setAttribute(name, value) {
        this[name] = String(value);
        if (name === "id") doc.byId.set(String(value), this);
      },
      append(...items) {
        for (const item of items.flat()) {
          if (item === null || item === undefined || item === false) continue;
          this.children.push(typeof item === "string" ? doc.createTextNode(item) : item);
        }
      },
      replaceChildren(...items) {
        this.children = [];
        this.append(...items);
      },
      addEventListener(type, fn) {
        (this.listeners[type] ||= []).push(fn);
      },
      removeEventListener(type, fn) {
        this.listeners[type] = (this.listeners[type] || []).filter(item => item !== fn);
      },
      querySelectorAll(selector) {
        const tags = selector.split(",").map(part => part.trim().toUpperCase());
        const out = [];
        const walk = current => {
          for (const child of current.children) {
            if (child.tagName && tags.includes(child.tagName)) out.push(child);
            if (child.children) walk(child);
          }
        };
        walk(this);
        return out;
      },
      querySelector(selector) {
        if (!selector.startsWith(".")) return this.querySelectorAll(selector)[0] ?? null;
        const cls = selector.slice(1);
        const find = current => {
          for (const child of current.children) {
            if (String(child.className || "").split(/\s+/).includes(cls)) return child;
            const hit = child.children ? find(child) : null;
            if (hit) return hit;
          }
          return null;
        };
        return find(this);
      },
      click() {
        for (const fn of [...(this.listeners.click || [])]) fn({ target: this });
      },
      remove() {},
    };
    doc.nodes.push(node);
    return node;
  };
  return doc;
}

const flush = () => new Promise(resolve => setTimeout(resolve, 0));

test("workbench mounts on first update and never reports unconfirmed actions as success", async () => {
  const document = fakeDocument();
  const root = document.createElement("section");
  let pageCallback = null;
  let opened = false;
  let restored = false;
  const snapshot = {
    asset: { id: "sky", name: "山湖天色", bytes: new Uint8Array([1, 2]), sha256: "a".repeat(64) },
    trace: { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] },
    position: 0, runtime: "moonbit", pair: false, backup: true, busy: false,
  };
  const workbench = mountWorkbench(root, {
    current: () => snapshot,
    gatePair: [new Uint8Array([1]), new Uint8Array([2])],
    engineFor() { throw Error("unused"); },
    compileAot() { throw Error("unused"); },
    download() {},
    restoreBackup: async () => restored,
    exportTrace: () => false,
    exportPage: callback => { pageCallback = callback; },
    openSample: async () => opened,
  });
  assert.equal(document.nodes.filter(node => node.dataset.wbTool).length, 4);
  const status = document.byId.get("wbStatus");
  const action = name => document.nodes.find(node => node.dataset.wbAction === name);
  const exportPageButton = action("history-export-page");
  workbench.update({ ...snapshot, busy: true });
  assert.equal(exportPageButton.disabled, true);
  workbench.update({ ...snapshot, busy: false });
  assert.equal(exportPageButton.disabled, false);
  document.nodes.find(node => node.dataset.wbTool === "history").click();

  action("history-export-page").click();
  await flush();
  assert.match(status.textContent, /等待确认/);
  pageCallback({ outcome: "cancelled" });
  assert.match(status.textContent, /取消/);
  assert.doesNotMatch(status.textContent, /已保存|已发起下载/);

  action("history-export-page").click();
  await flush();
  pageCallback({ outcome: "started", name: "sky-replay.html" });
  assert.match(status.textContent, /已发起下载 sky-replay\.html/);

  action("history-restore").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已切回原分支/);

  action("history-export-trace").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已发起下载/);

  document.nodes.find(node => node.dataset.wbTool === "aot").click();
  action("aot-example").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已打开可编译示例/);
  workbench.dispose();
});
