import assert from "node:assert/strict";
import test from "node:test";
import { execFileSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { probeGrid } from "../tools/upgrade/pointer.mjs";
import { parseTrace } from "../packages/lab/trace.mjs";
import { createBackend } from "../packages/lab/session.mjs";
import { checkout, load } from "./upstream/snapshot.mjs";

test("a lost listener is localized against a no-input control and exported as a short witness", async () => {
  const player = await createBackend("moonbit", load("light_switch.riv"));
  const muted = {
    runtime: "no-listener",
    async open(trace) {
      const d = await player.open(trace);
      return { ...d, do(s) { if (!s.op.startsWith("pointer")) return d.do(s); } };
    },
  };
  const trace = parseTrace({ version: 1, steps: [{ op: "advance", seconds: 1 }] });
  const result = await probeGrid(player, muted, trace, 5, 5);
  assert.equal(result.status, "different");
  assert.equal(result.candidateActive, 0);
  assert.ok(result.baseActive > 0 && result.baseActive < 25);
  assert.equal(result.points[0].input, "On");
  assert.equal(result.witness.first.op, "pointerDown");
  assert.equal(result.witness.minimal, true);
  assert.equal(result.witness.trace.steps.length, 1);
  assert.deepEqual(result.witness.first.left, 0);
  assert.deepEqual(result.witness.first.right, 1);
  assert.equal((await probeGrid(muted, muted, trace, 2, 2)).status, "inconclusive");
});

test("the installed SDK can scan its own file twice with fresh inputs at every point", () => {
  load("light_switch.riv");
  const command = fileURLToPath(new URL("../tools/upgrade.mjs", import.meta.url));
  const report = JSON.parse(execFileSync(process.execPath, [command, "pointer",
    join(checkout, "tests/unit_tests/assets/light_switch.riv"),
    "--base", dirname(fileURLToPath(import.meta.resolve("@rive-app/canvas-advanced"))),
    "--columns", "5", "--rows", "5"], { encoding: "utf8" }));
  assert.equal(report.status, "equal");
  assert.equal(report.tested, 25);
  assert.equal(report.points.length, 0);
  assert.ok(report.baseActive > 0 && report.baseActive < 25);
  assert.equal(report.baseActive, report.candidateActive);
});
