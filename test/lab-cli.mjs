// Runs the lab CLI from a test, with a scratch directory per test.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

export const cli = fileURLToPath(new URL("../tools/lab.mjs", import.meta.url));

export function directory(t) {
  const dir = mkdtempSync(join(tmpdir(), "rive-lab-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

export function invoke(args, input, cwd) {
  return spawnSync(process.execPath, [cli, ...args], { encoding: "utf8", input, cwd });
}

export function json(args, status = 0) {
  const result = invoke(args);
  assert.equal(result.status, status, result.stderr || result.stdout);
  return JSON.parse(result.stdout);
}

export function failure(args) {
  const result = invoke(args);
  assert.equal(result.status, 2, args.join(" ") + "\n" + (result.stderr || result.stdout));
  assert.match(result.stderr, /"error":/, args.join(" "));
  return result.stderr;
}
