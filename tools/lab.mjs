import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const end = args.indexOf("--");
const options = end < 0 ? args : args.slice(0, end);
const interactive = options[0] === "tui" && !options.includes("--once");

if (interactive) {
  // Why: the interactive TUI owns stdout, raw mode and signal cleanup. Running
  // it in this process avoids an orphaned child and forwards signals normally.
  await import("./lab/run.mjs");
} else {
  // Why: a timer on the SDK's own event loop cannot interrupt synchronous Wasm.
  const run = fileURLToPath(new URL("./lab/run.mjs", import.meta.url));
  const seconds = options[0] === "session" ? 300 : 30;
  const result = spawnSync(process.execPath, [run, ...args], {
    timeout: seconds * 1000, killSignal: "SIGKILL", stdio: "inherit",
  });
  if (result.error || result.signal) {
    const error = result.error?.code === "ETIMEDOUT" ? `Exceeded ${seconds} s budget` :
      result.error?.message ?? `Runtime stopped with ${result.signal}`;
    process.stderr.write(JSON.stringify({ error }) + "\n");
    process.exitCode = 2;
  } else {
    process.exitCode = result.status;
  }
}
