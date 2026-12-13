import { execFileSync } from "node:child_process";

// On macOS the default CLT SDK can be newer than the selected Xcode linker.
// Ask Xcode for the SDK that matches it, without changing terminal settings.
const env = { ...process.env };
if (process.platform === "darwin" && !env.SDKROOT) {
  env.SDKROOT = execFileSync("xcrun", ["--sdk", "macosx", "--show-sdk-path"], {
    encoding: "utf8",
  }).trim();
}
execFileSync("moon", ["test", ...process.argv.slice(2), "--target", "native"], { env, stdio: "inherit" });
