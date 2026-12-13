import { execFileSync } from "node:child_process";

execFileSync("moon", ["info"], { stdio: "inherit" });
// Why: a diff alone misses the first generated interface of a new package.
const pending = execFileSync("git", [
  "ls-files", "--modified", "--others", "--exclude-standard", "--", "*.mbti",
], { encoding: "utf8" });
if (pending) {
  console.error("Review and stage the generated MoonBit interfaces:\n" + pending);
  process.exitCode = 1;
}
