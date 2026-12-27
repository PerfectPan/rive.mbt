// Compare the JS and Wasm-GC bridge interfaces on the fixed reference files,
// and check the runtime's backend selection and handle lifetime.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";
import * as jsBridge from "../_build/js/release/build/bridge/bridge.js";
import wasmSource from "../_build/wasm-gc/bridge.wasm.js";
import { createWasmBridge, releaseHandle } from "../packages/host/wasm-bridge.mjs";
import { load } from "./upstream/snapshot.mjs";
import { wasmUnsupported } from "../tools/host-capabilities.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const wasmBytes = new Uint8Array(Buffer.from(wasmSource, "base64"));

function scenario(code, env = {}) {
  const base = { ...process.env };
  delete base.RIVE_BACKEND;
  return spawnSync(process.execPath, ["--input-type=module", "-e", code], {
    cwd: root,
    env: { ...base, ...env },
    encoding: "utf8",
  });
}

function selected(backend) {
  const result = scenario(
    'console.log((await import("./packages/host/runtime.mjs")).backend);',
    backend === undefined ? {} : { RIVE_BACKEND: backend },
  );
  assert.equal(result.status, 0, result.stderr);
  return result.stdout.trim();
}

test("the runtime selects the requested backend and rejects unknown ones", () => {
  assert.equal(selected("js"), "js");
  assert.equal(selected("auto"), wasmUnsupported ? "js" : "wasm-gc");
  if (wasmUnsupported) {
    const forced = scenario('await import("./packages/host/runtime.mjs");', { RIVE_BACKEND: "wasm-gc" });
    assert.notEqual(forced.status, 0);
    assert.match(forced.stderr, /Wasm-GC backend is unavailable/);
  } else {
    assert.equal(selected("wasm-gc"), "wasm-gc");
  }
  const unknown = scenario(
    'await import("./packages/host/runtime.mjs");',
    { RIVE_BACKEND: "bogus" },
  );
  assert.notEqual(unknown.status, 0);
  assert.match(unknown.stderr, /Unknown backend: bogus/);
});

test("automatic selection falls back to JS when Wasm-GC cannot start", () => {
  const fallback = scenario(
    `WebAssembly.compile = async () => {
       throw TypeError("no js-string builtins");
     };
     console.log((await import("./packages/host/runtime.mjs")).backend);`,
  );
  assert.equal(fallback.status, 0, fallback.stderr);
  assert.equal(fallback.stdout.trim(), "js");
  const explicit = scenario(
    `WebAssembly.compile = async () => {
       throw TypeError("no js-string builtins");
     };
     try {
       await import("./packages/host/runtime.mjs");
       console.log("loaded");
     } catch (error) {
       console.log(error.message + "|" + (error.cause?.message ?? ""));
     }`,
    { RIVE_BACKEND: "wasm-gc" },
  );
  assert.equal(explicit.status, 0, explicit.stderr);
  assert.equal(
    explicit.stdout.trim(),
    "Wasm-GC backend is unavailable: no js-string builtins|no js-string builtins",
  );
});

test("the page reads the backend from its query string", () => {
  const result = scenario(
    `globalThis.location = { search: "?backend=js" };
     console.log((await import("./packages/host/runtime.mjs")).backend);`,
  );
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), "js");
  const automatic = scenario(
    `globalThis.location = { search: "" };
     console.log((await import("./packages/host/runtime.mjs")).backend);`,
  );
  assert.equal(automatic.status, 0, automatic.stderr);
  assert.equal(automatic.stdout.trim(), wasmUnsupported ? "js" : "wasm-gc");
});

test("the built page inlines the Wasm-GC module and no third-party script", () => {
  const html = readFileSync(new URL("../index.html", import.meta.url), "utf8");
  assert.match(html, /<script type="module">/);
  for (const name of ["LICENSE", "THIRD_PARTY_NOTICES.md"]) {
    assert.ok(html.includes(readFileSync(new URL("../" + name, import.meta.url), "utf8")), name);
  }
  assert.ok(Buffer.byteLength(html) <= 2.9 * 1024 * 1024);
  const encoded = readFileSync(
    new URL("../_build/wasm-gc/bridge.wasm.js", import.meta.url),
    "utf8",
  );
  const base64 = JSON.parse(encoded.replace(/^export default /, "").replace(/;\s*$/, ""));
  assert.ok(base64.length > 1_000_000);
  assert.ok(html.includes(base64.slice(0, 4096)), "The page must inline the module");
  assert.ok(!html.includes("node_modules/"), "The page must not bundle third-party JS");
});

function sameJson(leftText, rightText, label) {
  const left = JSON.parse(leftText);
  const right = JSON.parse(rightText);
  const same = (a, b, path) => {
    if (typeof a === "number" && typeof b === "number") {
      if (a === b) return;
      const scale = Math.max(1, Math.abs(a), Math.abs(b));
      assert.ok(
        Math.abs(a - b) <= 1e-9 * scale,
        `${label}${path}: ${a} differs from ${b}`,
      );
      return;
    }
    if (Array.isArray(a) && Array.isArray(b)) {
      assert.equal(a.length, b.length, `${label}${path}: length`);
      for (let i = 0; i < a.length; i++) same(a[i], b[i], `${path}[${i}]`);
      return;
    }
    if (a && b && typeof a === "object" && typeof b === "object") {
      assert.deepEqual(
        Object.keys(a).sort(),
        Object.keys(b).sort(),
        `${label}${path}: keys`,
      );
      for (const key of Object.keys(a)) same(a[key], b[key], `${path}.${key}`);
      return;
    }
    assert.equal(a, b, `${label}${path}`);
  };
  same(left, right, "");
}

test("the Wasm-GC module and adapter expose every JS bridge function", {
  skip: wasmUnsupported,
}, async () => {
  const names = Object.keys(jsBridge).sort();
  const { backend, ...adapter } = await createWasmBridge(wasmBytes);
  assert.equal(backend, "wasm-gc");
  assert.deepEqual(Object.keys(adapter).sort(), names);
  const module = await WebAssembly.compile(wasmBytes);
  const functions = WebAssembly.Module.exports(module)
    .filter(({ kind }) => kind === "function")
    .map(({ name }) => name);
  assert.deepEqual(functions.sort(), [...names, "reserveRive", "stagedRive", "releaseRive"].sort());
});

test("both bridge interfaces agree on the 23 fixed reference files", {
  skip: wasmUnsupported,
}, async () => {
  const wasmBridge = await createWasmBridge(wasmBytes);
  const hashes = JSON.parse(
    readFileSync(new URL("./upstream-hashes.json", import.meta.url), "utf8"),
  );
  assert.equal(Object.keys(hashes).length, 23);
  const compare = (name, steps) => {
    const data = new Uint8Array(load(name + ".riv"));
    const js = jsBridge.loadRive(data);
    const wasm = wasmBridge.loadRive(data);
    sameJson(
      jsBridge.describeRive(js),
      wasmBridge.describeRive(wasm),
      `${name}: describe`,
    );
    const info = JSON.parse(jsBridge.describeRive(js));
    for (let index = 0; index < (info.assets?.length ?? 0); index++) {
      assert.deepEqual(
        jsBridge.assetBytesRive(js, index),
        wasmBridge.assetBytesRive(wasm, index),
        `${name}: asset ${index}`,
      );
    }
    for (const font of info.fonts ?? []) {
      assert.deepEqual(
        jsBridge.fontBytesRive(js, font.index),
        wasmBridge.fontBytesRive(wasm, font.index),
        `${name}: font ${font.index}`,
      );
    }
    for (const mode of modesFor(info)) {
      assert.equal(
        jsBridge.selectRive(js, mode.board, mode.clip, mode.machine),
        wasmBridge.selectRive(wasm, mode.board, mode.clip, mode.machine),
        `${name}: select ${JSON.stringify(mode)}`,
      );
      for (const { seconds, seek } of steps) {
        sameJson(
          jsBridge.frameRive(js, seconds, seek),
          wasmBridge.frameRive(wasm, seconds, seek),
          `${name}: frame ${JSON.stringify(mode)} at ${seconds} seek=${seek}`,
        );
        sameJson(
          jsBridge.eventsRive(js),
          wasmBridge.eventsRive(wasm),
          `${name}: events ${JSON.stringify(mode)}`,
        );
        sameJson(
          jsBridge.semanticNodesRive(js),
          wasmBridge.semanticNodesRive(wasm),
          `${name}: semantic nodes ${JSON.stringify(mode)}`,
        );
      }
    }
  };
  const steps = [
    { seconds: 0, seek: false },
    { seconds: 0.16, seek: false },
    { seconds: 0.5, seek: false },
    { seconds: 0.25, seek: true },
  ];
  for (const name of Object.keys(hashes)) {
    compare(name, steps);
  }
});

function modesFor(info) {
  const modes = [];
  for (const [board, entry] of info.boards.entries()) {
    if (entry.timelines.length > 0) {
      modes.push({ board, clip: 0, machine: -1 });
    }
    if (entry.machines.length > 0) {
      modes.push({ board, clip: -1, machine: 0 });
    }
    if (entry.timelines.length === 0 && entry.machines.length === 0) {
      modes.push({ board, clip: -1, machine: -1 });
    }
  }
  return modes;
}

test("releasing a handle makes its methods safe and frees its slot", {
  skip: wasmUnsupported,
}, async () => {
  const Original = globalThis.FinalizationRegistry;
  const registered = [];
  class Spy {
    constructor(callback) {
      this.callback = callback;
    }
    register(target, held) {
      registered.push([this.callback, held]);
    }
    unregister() {}
  }
  globalThis.FinalizationRegistry = Spy;
  let bridge;
  try {
    bridge = await createWasmBridge(wasmBytes);
  } finally {
    globalThis.FinalizationRegistry = Original;
  }
  const bytes = new Uint8Array(readFileSync(new URL("../examples/koi.riv", import.meta.url)));
  const handle = bridge.loadRive(bytes);
  assert.equal(JSON.parse(bridge.describeRive(handle)).error, undefined);
  assert.equal(registered.length, 1);
  registered[0][0](registered[0][1]);
  assert.ok(JSON.parse(bridge.describeRive(handle)).error);
  assert.ok(JSON.parse(bridge.frameRive(handle, 0, false)).error);
  assert.deepEqual([...bridge.assetBytesRive(handle, 0)], []);
  assert.equal(bridge.pointerRive(handle, 0, 0), false);
  const next = bridge.loadRive(bytes);
  assert.equal(JSON.parse(bridge.describeRive(next)).error, undefined);
  assert.equal(registered.length, 2);
  assert.ok(JSON.parse(bridge.describeRive(null)).error);
  const eager = bridge.loadRive(bytes);
  assert.equal(JSON.parse(bridge.describeRive(eager)).error, undefined);
  releaseHandle(eager);
  assert.ok(JSON.parse(bridge.describeRive(eager)).error);
  releaseHandle(eager);
  const replacement = bridge.loadRive(bytes);
  assert.equal(JSON.parse(bridge.describeRive(replacement)).error, undefined);
  assert.ok(JSON.parse(bridge.describeRive(eager)).error, "a released slot must not alias its next owner");
  releaseHandle(replacement);
});
