import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { checkout, inspectCheckout, managed, revision } from "../test/upstream/snapshot.mjs";

// Never change a caller's checkout. A new revision gets its own cache entry.
if (managed && !existsSync(checkout)) {
  const parent = dirname(checkout);
  mkdirSync(parent, { recursive: true });
  const stage = mkdtempSync(join(parent, ".fetch-"));
  try {
    const git = (...args) =>
      execFileSync("git", ["-C", stage, ...args], {
        stdio: "inherit",
        env: { ...process.env, GIT_TERMINAL_PROMPT: "0" },
      });
    git("init", "-q");
    git("remote", "add", "origin", "https://github.com/rive-app/rive-runtime.git");
    git("fetch", "--quiet", "--depth=1", "--no-tags", "origin", revision);
    git("checkout", "--quiet", "--detach", revision);
    inspectCheckout(stage);
    try {
      renameSync(stage, checkout);
    } catch (e) {
      if (!["EEXIST", "ENOTEMPTY"].includes(e.code)) throw e;
    }
  } finally {
    if (existsSync(stage)) rmSync(stage, { recursive: true, force: true });
  }
}
const files = inspectCheckout(checkout);
console.log("Rive", revision, "·", files.size, "verified fixture entries ·", checkout);
if (process.argv.includes("--check-schema")) {
  execFileSync("python3", ["tools/generate_schema.py", "--check", checkout], { stdio: "inherit" });
}
