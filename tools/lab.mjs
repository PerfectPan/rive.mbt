import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);

// Why: a timer on the SDK's own event loop cannot interrupt synchronous Wasm.
const run = fileURLToPath(new URL("./lab/run.mjs", import.meta.url));
const seconds = args[0] === "session" ? 300 : 30;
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
