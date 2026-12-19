// Run the Node host test suite once per backend. Probe the host before
// forcing the Wasm-GC backend. An unsupported engine still runs the JS suite.
import { spawnSync } from "node:child_process";
import { readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { wasmUnsupported } from "./host-capabilities.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const files = readdirSync(new URL("../test/", import.meta.url))
  .filter((name) => name.endsWith(".test.mjs"))
  .sort()
  .map((name) => `test/${name}`);

function run(backend) {
  const result = spawnSync(process.execPath, ["--test", ...files], {
    cwd: root,
    env: { ...process.env, RIVE_BACKEND: backend },
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
  process.stdout.write(result.stdout ?? "");
  process.stderr.write(result.stderr ?? "");
  if (result.status !== 0) {
    process.exit(result.status ?? 1);
  }
  const summary = /^(?:ℹ|#) tests (\d+)/m.exec(result.stdout ?? "");
  if (!summary) throw Error(`Missing test count for the ${backend} backend`);
  return Number(summary[1]);
}

const js = run("js");
if (wasmUnsupported) {
  console.log(`Skipping the Wasm-GC host tests: Node ${process.versions.node}, ${wasmUnsupported}.`);
} else {
  const wasm = run("wasm-gc");
  if (wasm !== js) {
    throw Error(`Backend test counts differ: js=${js}, wasm-gc=${wasm}`);
  }
}
