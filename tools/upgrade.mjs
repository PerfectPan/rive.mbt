import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const end = args.indexOf("--");
if (args.slice(0, end < 0 ? args.length : end).includes("--help")) {
  console.log(`node tools/upgrade.mjs layout|pointer <asset.riv> --base <local-sdk-dir> [options]

Use trusted local @rive-app/canvas-advanced directories. The SDKs run code.
  --candidate <dir>       Defaults to the installed SDK
  --board <index>         Zero-based artboard, default 0
  --machine <index>       Defaults to the first machine. Layout mode also accepts none.
  --steps <seconds,...>   Initial steps, default 0,1/60 (layout) or 1 (pointer)

Layout:
  --limit <1..16>         Maximum layout fields to try, default 16
  --offset <index>        Zero-based start in the file-wide field list, default 0
  Use nextOffset to continue until null. eligible counts all nonzero layout x/y
  fields. Each trial identifies its file object by index and byte position by offset.
Pointer:
  --columns <1..32>       Grid columns, default 16
  --rows <1..32>          Grid rows, default 8
  --save <new.json>       Write a reduced pointer witness if found
  --replay <trace.json>   Replay a saved pointer witness on the same file

Layout compares the final Canvas 2D frame. Pointer tests up to 512 grid points.
All runs have a 30 s wall clock budget. A difference does not determine which version is correct.
Exit 0 for equal, 1 for different, 2 for inconclusive or invalid requests.`);
} else {
  // Why: a timer in the same event loop cannot interrupt synchronous Wasm.
  // The SDK also needs DOM globals that belong only in the rendering process.
  const worker = fileURLToPath(new URL("./upgrade/run.mjs", import.meta.url));
  const result = spawnSync(process.execPath, [worker, ...args], {
    timeout: 30_000, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "inherit"],
  });
  if (result.error || !result.stdout?.length) {
    const error = result.error?.code === "ETIMEDOUT" ? "Exceeded 30 s budget" :
      result.error?.message ?? "Renderer stopped without a result";
    console.log(JSON.stringify({ status: "error", error }));
    process.exitCode = 2;
  } else {
    process.stdout.write(result.stdout);
    process.exitCode = result.status ?? 2;
  }
}
