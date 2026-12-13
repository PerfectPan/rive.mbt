// Run explicitly after building the pinned native test dependencies. Write a
// candidate report only. A test run must never bless its own expectations.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { checkout, corpus, revision } from "../test/upstream/snapshot.mjs";

const suites = corpus();
const build = process.argv[2];
if (!build) throw Error("Pass the upstream unit-test build directory containing unit_tests.make");
const dir = fileURLToPath(new URL("../_build/reports/", import.meta.url));
const oracle = fileURLToPath(new URL("../test/upstream/", import.meta.url));
const binary = join(dir, "rive-catalog");
mkdirSync(dir, { recursive: true });
execFileSync("make", [
  "-C", resolve(build), "-f", join(oracle, "catalog.mk"), "catalog",
  "OUTPUT=" + binary, "SOURCE=" + join(oracle, "catalog.cpp"),
], { stdio: "inherit" });

const decode = (value) => Buffer.from(value, "hex").toString("utf8");
function board(field) {
  const [w, h, clips, machines, name, ...tracks] = field.split(",");
  assert.equal(tracks.length, Number(clips) + Number(machines));
  return [
    decode(name), Math.fround(Number(w)), Math.fround(Number(h)),
    tracks.slice(0, Number(clips)).map(decode), tracks.slice(Number(clips)).map(decode),
  ];
}

const reference = { revision, suites: {} };
for (const suite of suites) {
  for (const file of suite.files) suite.read(file);
  const table = join(dir, suite.name + ".tsv");
  const assets = suite.name === "unit_tests" ? "unit_tests/assets" : "web_scripting";
  execFileSync(binary, [join(checkout, "tests", assets), table], {
    input: suite.files.join("\n") + "\n",
    cwd: dir,
    stdio: ["pipe", "ignore", "inherit"],
  });
  const rows = readFileSync(table, "utf8").trimEnd().split("\n");
  assert.equal(rows.length, suite.files.length);
  const malformed = [];
  const catalog = rows.map((row, i) => {
    const file = suite.files[i];
    if (row === "malformed") {
      malformed.push(file);
      return [file, null];
    }
    const [count, ...fields] = row.split("\t");
    assert.equal(fields.length, Number(count), file);
    return [file, fields.map(board)];
  });
  writeFileSync(join(dir, "native-" + suite.name + ".json"), JSON.stringify(catalog));
  reference.suites[suite.name] = {
    malformed,
    sha256: createHash("sha256").update(JSON.stringify(catalog)).digest("hex"),
  };
}
const output = join(dir, "native-catalog.json");
writeFileSync(output, JSON.stringify(reference, null, 2) + "\n");
console.log("Review the generated reference at", output);
