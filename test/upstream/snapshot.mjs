// Only the revision and the Git tree ID are stored in this package. All
// upstream sources, binaries and fonts belong to a separate Git checkout.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const revision = "d3a30b84d72cb40da768504f835a9514f287bc18";
const expectedTree = "64fedb161ca239738203e9e72e91b9c35a165458";
const cache = process.env.XDG_CACHE_HOME ||
  join(homedir(), process.platform === "darwin" ? "Library/Caches" : ".cache");
const submodule = fileURLToPath(new URL("../../vendor/rive-runtime/", import.meta.url));
const supplied = process.env.RIVE_RUNTIME_DIR ||
  (existsSync(join(submodule, ".git")) ? submodule : undefined);
export const managed = !supplied;
export const checkout = supplied ? resolve(supplied) : join(cache, "rive.mbt", "rive-runtime", revision);
const unitPrefix = "tests/unit_tests/assets/";
const webPrefix = "tests/web_scripting/";
let ids;

export function inspectCheckout(directory) {
  if (!existsSync(join(directory, ".git"))) {
    throw Error("Missing external Rive checkout. Run npm run fixtures.");
  }
  const git = (...args) =>
    execFileSync("git", ["-C", directory, ...args], { encoding: "utf8", maxBuffer: 4 * 1024 * 1024 });
  assert.equal(git("rev-parse", "HEAD").trim(), revision, "Wrong Rive commit in " + directory);
  assert.equal(git("rev-parse", "HEAD:tests").trim(), expectedTree, "Wrong tests tree");
  git("diff", "--no-ext-diff", "--quiet", "HEAD", "--", "tests");
  const files = new Map();
  for (const entry of git("ls-tree", "-r", "-z", "HEAD", "--", unitPrefix, webPrefix).split("\0")) {
    const match = /^100(?:644|755) blob ([a-f0-9]{40})\t(.+\.riv)$/.exec(entry);
    if (match) files.set(match[2], match[1]);
  }
  assert.equal(files.size, 641, "Unexpected Rive fixture count");
  return files;
}

function readVerified(prefix, name) {
  ids ??= inspectCheckout(checkout);
  const digest = ids.get(prefix + name);
  assert.ok(digest, "Unlisted upstream fixture: " + name);
  const data = readFileSync(join(checkout, prefix, name));
  const actual = createHash("sha1").update("blob " + data.length + "\0").update(data).digest("hex");
  assert.equal(actual, digest, name);
  return data;
}

export function load(name) {
  return readVerified(unitPrefix, name);
}

// Why: layout expectations live beside the binary fixtures. Read their
// pinned Git objects directly so the .riv inventory still counts files only.
export function loadLayoutExpect(name) {
  assert.match(name, /^matrix(?:_image|_font)?$/);
  ids ??= inspectCheckout(checkout);
  return execFileSync("git", [
    "-C", checkout, "cat-file", "blob", `${revision}:${unitPrefix}layout/matrix/${name}.expect`,
  ], { encoding: "utf8" });
}

export function corpus() {
  ids ??= inspectCheckout(checkout);
  return [{ name: "unit_tests", prefix: unitPrefix }, { name: "web_scripting", prefix: webPrefix }].map((
    { name, prefix },
  ) => ({
    name,
    files: [...ids.keys()].filter((s) => s.startsWith(prefix)).map((s) => s.slice(prefix.length)).sort(),
    read: (file) => readVerified(prefix, file),
  }));
}
