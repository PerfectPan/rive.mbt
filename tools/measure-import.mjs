// Measure importing every pinned corpus file on both bridge backends in Node.
// A round calls `loadRive` once per file; the Wasm-GC handle is released after
// each file so the loop does not retain every parsed document, matching the
// JS handle that becomes unreachable after its iteration. Each backend runs in
// its own process, warms up once, then reports the median of timed rounds.
// The Wasm-GC import must stay within one third of the JS import.
//
//   node tools/measure-import.mjs [rounds]
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));

function median(values) {
  const sorted = [...values].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2
    ? sorted[middle]
    : (sorted[middle - 1] + sorted[middle]) / 2;
}

async function worker(backend, rounds) {
  const [jsBridge, wasmModule, { createWasmBridge, releaseHandle }, { corpus }] =
    await Promise.all([
      import("../_build/js/release/build/bridge/bridge.js"),
      import("../_build/wasm-gc/bridge.wasm.js"),
      import("../packages/host/wasm-bridge.mjs"),
      import("../test/upstream/snapshot.mjs"),
    ]);
  const bridge = backend === "js"
    ? jsBridge
    : await createWasmBridge(new Uint8Array(Buffer.from(wasmModule.default, "base64")));
  const release = backend === "wasm-gc";
  const files = [];
  let bytes = 0;
  for (const suite of corpus()) {
    for (const name of suite.files) {
      const data = suite.read(name);
      files.push(new Uint8Array(data));
      bytes += data.length;
    }
  }
  let loaded = 0;
  for (const data of files) {
    const handle = bridge.loadRive(data);
    if (!JSON.parse(bridge.describeRive(handle)).error) loaded++;
    if (release) releaseHandle(handle);
  }
  const times = [];
  for (let round = 0; round < rounds; round++) {
    globalThis.gc?.();
    const started = performance.now();
    for (const data of files) {
      const handle = bridge.loadRive(data);
      if (release) releaseHandle(handle);
    }
    times.push(performance.now() - started);
    await new Promise((resolve) => setImmediate(resolve));
  }
  console.log(
    JSON.stringify({
      backend,
      files: files.length,
      loaded,
      bytes,
      times: times.map((t) => Math.round(t)),
      median: median(times),
    }),
  );
}

function measure(backend, rounds) {
  const result = spawnSync(
    process.execPath,
    ["--expose-gc", fileURLToPath(import.meta.url), "--worker", backend, String(rounds)],
    {
      cwd: root,
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
    },
  );
  if (result.status !== 0) {
    process.stderr.write(result.stderr || result.stdout || "");
    throw Error(`${backend} worker failed with status ${result.status}`);
  }
  return JSON.parse(result.stdout.trim());
}

const workerIndex = process.argv.indexOf("--worker");
if (workerIndex >= 0) {
  await worker(process.argv[workerIndex + 1], Number(process.argv[workerIndex + 2]));
} else {
  const rounds = Number(process.argv[2] ?? 5);
  if (!Number.isInteger(rounds) || rounds < 1) {
    throw Error("usage: node tools/measure-import.mjs [rounds]");
  }
  const js = measure("js", rounds);
  const wasm = measure("wasm-gc", rounds);
  for (const row of [js, wasm]) {
    console.log(
      `${row.backend}: ${row.files} files (${row.loaded} loaded), ` +
        `${(row.bytes / 1048576).toFixed(1)} MiB, ` +
        `median ${row.median.toFixed(0)} ms (${row.times.join(", ")} ms)`,
    );
  }
  const ratio = wasm.median / js.median;
  console.log(`ratio: ${ratio.toFixed(3)} (limit 0.333)`);
  if (js.files !== wasm.files || js.loaded !== wasm.loaded) {
    throw Error("The backends reported different file counts");
  }
  if (ratio > 1 / 3) {
    throw Error(
      `Wasm-GC import is ${ratio.toFixed(3)} of JS, above one third`,
    );
  }
}
