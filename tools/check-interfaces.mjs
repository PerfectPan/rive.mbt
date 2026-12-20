import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

execFileSync("moon", ["info"], { stdio: "inherit" });
// Why: a diff alone misses the first generated interface of a new package.
const pending = execFileSync("git", [
  "ls-files", "--modified", "--others", "--exclude-standard", "--", "*.mbti",
], { encoding: "utf8" });
if (pending) {
  console.error("Review and stage the generated MoonBit interfaces:\n" + pending);
  process.exitCode = 1;
}

// Why: the compiler decides which declarations and methods appear in the public API.
execFileSync("moon", ["doc"], { stdio: "inherit" });
for (const pkg of ["PerfectPan/rive", "PerfectPan/rive/player", "PerfectPan/rive/bridge", "PerfectPan/rive/inspection", "PerfectPan/rive/aot", "PerfectPan/rive/tui"]) {
  const { types, errors, values } = JSON.parse(readFileSync(`_build/doc/${pkg}/package_data.json`, "utf8"));
  const items = [...types, ...errors, ...values, ...types.flatMap((type) => type.methods)];
  for (const item of items) {
    if (!item.docstring.trim()) {
      console.error(`${pkg}/${item.loc.file}:${item.loc.line}: missing API documentation for ${item.name}`);
      process.exitCode = 1;
    }
  }
}
