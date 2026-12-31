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
import { flush, labDOM } from "./fixtures/lab-dom.mjs";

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

test("Lab includes point animation code only for the selected moving timeline", () => {
  const b = new Board("Sail", 160, 120);
  const sail = b.path(0, "FFB560", [[15, 100], [75, 20], [90, 100]]);
  b.clip("Still", 60, []);
  b.clip("Wind", 60, [[sail.path + 1, 24, [[0, 15], [60, 40]]]]);
  const bytes = b.bytes();
  const support = { core: "/* core */", points: "/* points */" };
  for (const mode of [{ static: true }, { clip: 0 }, { clip: 1 }]) {
    const { contents } = generate(bytes, mode, support);
    assert.ok(contents.includes(support.core));
    assert.equal(contents.includes(support.points), mode.clip === 1);
  }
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

  assert.equal(downloadAot({ host: compileHost, asset, result, format: "html" }), "sky-control.html");
  assert.equal(downloads[1].blob.type, "text/html");
  const page = await downloads[1].blob.text();
  const embedded = page.match(/data:text\/javascript;base64,([^"]+)/);
  assert.equal(Buffer.from(embedded[1], "base64").toString(), result.contents);
  assert.equal(compileCalls, 1);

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

test("difference summaries identify the changed events and values", () => {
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
});

test("workbench mounts on first update and never reports unconfirmed actions as success", async t => {
  const document = labDOM(t, '<section id="workbench"></section>');
  const root = document.getElementById("workbench");
  let pageCallback = null;
  const downloads = [];
  let engine;
  let compile;
  const snapshot = {
    asset: { id: "sky", name: "山湖天色", bytes: new Uint8Array([1, 2]), sha256: "a".repeat(64) },
    trace: { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] },
    position: 0, runtime: "moonbit", pair: false, backup: true, busy: false,
  };
  const workbench = mountWorkbench(root, {
    current: () => snapshot,
    gatePair: [new Uint8Array([1]), new Uint8Array([2])],
    engineFor() { return engine; },
    compileAot(asset) {
      if (asset.id !== "sky") throw new CompileError("unsupported record 435 ViewModel");
      return compile ?? { contents: "export const x = 1" };
    },
    download(name) { downloads.push(name); },
    restoreBackup: async () => false,
    exportTrace: () => false,
    exportPage: callback => { pageCallback = callback; },
    openSample: async () => false,
  });
  assert.equal(root.querySelectorAll("[data-wb-tool]").length, 4);
  const status = document.getElementById("wbStatus");
  const action = name => root.querySelector(`[data-wb-action="${name}"]`);
  assert.match(root.querySelector("#wbCompile").textContent, /山湖天色/);
  await t.test("switching tools hides their controls without moving pickers, drafts or result views", async () => {
    const forms = [...root.querySelectorAll("[data-wb-view]")];
    const results = [...root.querySelectorAll("#wbResult > div")];
    const target = root.querySelector("#wbGoalTarget");
    const expected = root.querySelector("#wbGoalEquals");
    const files = [...root.querySelectorAll('input[type="file"]')];
    const details = files[0].closest("details");
    const exportPage = action("history-export-page");
    assert.equal(forms.length, 4);
    assert.equal(results.length, 3);
    assert.equal(files.length, 2);
    const anchors = [...forms, ...results, ...files, target, expected, details, exportPage]
      .map(node => [node, node.parentNode]);

    async function checkTab(tool) {
      await flush();
      for (const [node, parent] of anchors) {
        assert.ok(root.contains(node));
        assert.equal(node.parentNode, parent);
      }
      for (const form of forms) assert.equal(form.hidden, form.dataset.wbView !== tool);
      for (const result of results) assert.equal(result.hidden, result.id !== "wbResult-" + tool);
      assert.equal(exportPage.parentNode.hidden, tool !== "history");
      assert.equal(details.hidden, tool !== "compare");
      for (const tab of root.querySelectorAll('[role="tab"]')) {
        const selected = tab.id === `wbTab-${tool}`;
        assert.equal(tab.getAttribute("aria-selected"), String(selected));
        assert.equal(tab.getAttribute("tabindex"), selected ? "0" : "-1");
      }
      assert.equal(root.querySelector("#wbPanel").getAttribute("aria-labelledby"), `wbTab-${tool}`);
    }

    root.querySelector("#wbTab-compare").click();
    await checkTab("compare");
    details.setAttribute("open", "");
    root.querySelector("#wbTab-coverage").click();
    await checkTab("coverage");
    action("coverage-mode-goal").click();
    await flush();
    action("coverage-run").click();
    await flush();
    assert.match(root.querySelector("#wbError").textContent, /请输入画面中的控件标签/);
    target.value = "Night";
    target.dispatchEvent(new document.defaultView.Event("input", { bubbles: true }));
    workbench.update({ ...snapshot, trace: { ...snapshot.trace, watch: [
      { path: "ready", kind: "boolean" }, { path: "progress", kind: "number" },
    ] } });
    await flush();
    assert.ok(root.querySelector("#wbError").hidden);
    action("goal-kind-value").click();
    await flush();
    assert.match(expected.placeholder, /true 或 false/);
    const progress = root.querySelector('[data-wb-action="goal-path"][data-path="progress"]');
    progress.click();
    await flush();
    assert.equal(progress.getAttribute("aria-pressed"), "true");
    assert.match(expected.placeholder, /数值/);
    expected.value = "0.75";

    let tool = "coverage";
    for (const [key, next] of [
      ["End", "history"], ["ArrowRight", "aot"], ["ArrowLeft", "history"],
      ["Home", "aot"], ["ArrowDown", "compare"], ["ArrowUp", "aot"], ["ArrowRight", "compare"],
      ["ArrowRight", "coverage"],
    ]) {
      const nextTab = root.querySelector(`#wbTab-${next}`);
      let focused = false;
      nextTab.addEventListener("focus", () => { focused = true; }, { once: true });
      const event = new document.defaultView.Event("keydown", { bubbles: true, cancelable: true });
      event.key = key;
      root.querySelector(`#wbTab-${tool}`).dispatchEvent(event);
      assert.ok(event.defaultPrevented);
      await checkTab(next);
      assert.ok(focused, `key ${key} should focus ${next}`);
      tool = next;
    }
    assert.equal(target.value, "Night");
    assert.equal(expected.value, "0.75");
    assert.equal(action("goal-kind-value").getAttribute("aria-pressed"), "true");
    assert.ok(details.hasAttribute("open"));
  });
  await t.test("clearing a local selection invalidates pending file reads", async () => {
    root.querySelector("#wbTab-compare").click();
    await flush();
    const read = Promise.withResolvers();
    const picker = root.querySelector("#wbOldFile");
    Object.defineProperty(picker, "files", { value: [{ name: "old.riv", size: 3, arrayBuffer: () => read.promise }] });
    picker.dispatchEvent(new document.defaultView.Event("change"));
    await flush();
    assert.equal(action("local-clear").disabled, false);
    action("local-clear").click();
    await flush();
    read.reject(Error("late file read"));
    await flush();
    assert.match(status.textContent, /已清除本地文件/);
    assert.ok(root.querySelector("#wbError").hidden);
    assert.ok(action("local-run").disabled);
  });
  await t.test("cancelling a pending goal search survives switching tabs", async () => {
    root.querySelector("#wbTab-coverage").click();
    await flush();
    action("coverage-mode-goal").click();
    action("goal-kind-target").click();
    await flush();
    root.querySelector("#wbGoalTarget").value = "Night";
    const ready = Promise.withResolvers();
    engine = ready.promise;
    action("coverage-run").click();
    await flush();
    assert.ok(action("coverage-run").disabled);
    assert.equal(action("coverage-cancel").hidden, false);
    root.querySelector("#wbTab-history").click();
    await flush();
    root.querySelector("#wbTab-coverage").click();
    await flush();
    action("coverage-cancel").click();
    await flush();
    assert.match(status.textContent, /正在取消/);
    ready.resolve({ sha256: snapshot.asset.sha256 });
    await flush();
    assert.match(status.textContent, /已取消/);
    assert.ok(root.querySelector("#wbError").hidden);
    assert.ok(action("coverage-cancel").hidden);
    assert.equal(action("coverage-run").disabled, false);
  });
  document.getElementById("wbTab-history").click();
  await flush();
  const exportPageButton = action("history-export-page");
  workbench.update({ ...snapshot, busy: true });
  await flush();
  assert.equal(exportPageButton.disabled, true);
  workbench.update({ ...snapshot, busy: false });
  await flush();
  assert.equal(exportPageButton.disabled, false);

  action("history-export-page").click();
  await flush();
  assert.match(status.textContent, /等待确认/);
  pageCallback({ outcome: "cancelled" });
  await flush();
  assert.match(status.textContent, /取消/);
  assert.doesNotMatch(status.textContent, /已保存|已发起下载/);

  action("history-export-page").click();
  await flush();
  pageCallback({ outcome: "started", name: "sky-replay.html" });
  await flush();
  assert.match(status.textContent, /已发起下载 sky-replay\.html/);

  action("history-restore").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已切回原分支/);

  action("history-export-trace").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已发起下载/);

  document.getElementById("wbTab-aot").click();
  await flush();
  compile = {
    contents: "export const x = 1",
    info: { layouts: [
      { id: 3, name: "帆影", x: 240, y: 0, width: 240, height: 210 },
      { id: 8, name: "", x: 0, y: 210, width: 100, height: 60 },
    ] },
  };
  action("aot-compile").click();
  await flush();
  assert.deepEqual(downloads, []);
  assert.match(root.querySelector("#wbCompile [role=status]").textContent, /编译完成/);
  const layout = root.querySelector("#wbCompile .layout-boxes");
  assert.match(layout.textContent, /帆影/);
  assert.match(layout.textContent, /240 × 210/);
  assert.match(layout.textContent, /#8/);
  assert.ok(root.querySelector(".wb-just-compiled"));
  document.getElementById("wbTab-compare").click();
  await flush();
  document.getElementById("wbTab-aot").click();
  await flush();
  assert.equal(root.querySelector(".wb-just-compiled"), null);
  action("aot-html").click();
  await flush();
  assert.deepEqual(downloads, ["sky-control.html"]);
  const oldDownload = action("aot-download");
  oldDownload.click();
  await flush();
  assert.deepEqual(downloads, ["sky-control.html", "sky.mjs"]);
  const replacement = { ...snapshot, asset: { ...snapshot.asset, id: "other", sha256: "b".repeat(64) } };
  workbench.update(replacement);
  oldDownload.click();
  await flush();
  assert.deepEqual(downloads, ["sky-control.html", "sky.mjs"]);
  assert.equal(action("aot-html"), null);
  assert.equal(root.querySelector("#wbCompile .layout-boxes"), null);
  assert.match(root.textContent, /重新编译/);
  workbench.update(snapshot);
  await flush();
  const pending = Promise.withResolvers();
  compile = pending.promise;
  action("aot-compile").click();
  await flush();
  assert.ok(action("aot-compile").disabled);
  workbench.update(replacement);
  pending.reject(Error("late diagnostic for sky"));
  await flush();
  assert.match(root.textContent, /重新编译/);
  assert.ok(root.querySelector("#wbError").hidden);
  action("aot-compile").click();
  await flush();
  const diagnostic = root.querySelector("#wbError");
  assert.match(diagnostic.textContent, /视图模型.*435 ViewModel/);
  assert.match(diagnostic.textContent, /记录保持不变/);
  action("aot-example").click();
  await flush();
  assert.doesNotMatch(status.textContent, /已打开可编译示例/);
  workbench.update(snapshot);
  await flush();
  action("aot-compile").click();
  await flush();
  assert.match(diagnostic.textContent, /late diagnostic for sky/);
  assert.doesNotMatch(diagnostic.textContent, /不支持/);
  workbench.dispose();
});
