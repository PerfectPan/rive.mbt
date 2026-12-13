import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";
import { official } from "./official-runtime.mjs";
import { corpus, load } from "./upstream/snapshot.mjs";

test("the pinned upstream corpus contains 547 runtime and 94 scripting fixtures", () => {
  const suites = corpus();
  assert.deepEqual(suites.map((x) => [x.name, x.files.length]), [["unit_tests", 547], [
    "web_scripting",
    94,
  ]]);
  for (const suite of suites) {
    for (const name of suite.files) {
      const data = suite.read(name);
      assert.equal(data.subarray(0, 4).toString("ascii"), "RIVE", name);
    }
  }
  assert.throws(() => load("../untracked.riv"), /Unlisted/);
});

test("the reference runtime opens the 23 pinned comparison files and 40 artboards", async () => {
  const hashes = JSON.parse(readFileSync(new URL("./upstream-hashes.json", import.meta.url)));
  const R = await official();
  let boards = 0;
  assert.equal(Object.keys(hashes).length, 23);
  for (const [name, digest] of Object.entries(hashes)) {
    const data = load(name + ".riv");
    assert.equal(createHash("sha256").update(data).digest("hex"), digest, name);
    const file = await R.load(new Uint8Array(data), undefined, false);
    assert.ok(file, name);
    try {
      boards += file.artboardCount();
    } finally {
      file.delete();
    }
  }
  assert.equal(boards, 40);
});

test("the upstream light switch toggles off and on at the authored hit location", async () => {
  const R = await official();
  const file = await R.load(new Uint8Array(load("light_switch.riv")), undefined, false);
  const art = file.artboardByIndex(0);
  const machine = new R.StateMachineInstance(art.stateMachineByIndex(0), art);
  try {
    machine.advanceAndApply(0);
    const on = machine.input(0).asBool();
    assert.equal(on.name, "On");
    assert.equal(on.value, true);
    for (const expected of [false, true]) {
      machine.pointerDown(150, 258, 0);
      machine.pointerUp(150, 258, 0);
      machine.advanceAndApply(0);
      assert.equal(on.value, expected);
    }
  } finally {
    machine.delete();
    art.delete();
    file.delete();
  }
});
