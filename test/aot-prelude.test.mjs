import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { CompileError, generate } from "../packages/aot/source.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { buildAotPrelude } from "../tools/lab/aot-prelude.mjs";
import { load } from "./upstream/snapshot.mjs";

const koi = readFileSync(new URL("../examples/koi.riv", import.meta.url));

const splitNames = [
  "motion", "curve", "rig", "pointer", "model", "points", "callbacks",
  "reversals", "boolean", "scalar", "timed",
];

function splitMarkers(extra = {}) {
  return {
    split: true,
    core: "/*core*/",
    ...Object.fromEntries(splitNames.map(name => [name, `/*${name}*/`])),
    ...extra,
  };
}

function count(text, needle) {
  return text.split(needle).length - 1;
}

function curveBoard() {
  const b = new Board("Curve", 120, 80);
  const box = b.rect(0, 10, 10, 40, 40, 0, "E0663C");
  const curve = b.add(28, { 5: 0, 63: 0.42, 64: 0, 65: 0.58, 66: 1 });
  b.clip("Move", 60, [[box.id, 13, [[0, 10, 1, curve], [60, 90]]]]);
  return b.bytes();
}

function linearBoard() {
  const b = new Board("Linear", 120, 80);
  const box = b.rect(0, 10, 10, 40, 40, 0, "E0663C");
  b.clip("Move", 60, [[box.id, 13, [[0, 10], [60, 90]]]]);
  return b.bytes();
}

function pointsBoard() {
  const b = new Board("Sail", 160, 120);
  const sail = b.path(0, "FFB560", [[15, 100], [75, 20], [90, 100]]);
  b.clip("Still", 60, []);
  b.clip("Wind", 60, [[sail.path + 1, 24, [[0, 15], [60, 40]]]]);
  return b.bytes();
}

function nestedCurvedFixture() {
  const scene = new Board("Scene", 120, 80);
  const host = scene.add(92, { 4: "Repeat", 5: 0, 13: 20, 14: 20, 197: 1 });
  scene.add(96, { 5: host, 198: 0, 199: 1, 201: true });
  const leaf = new Board("Leaf", 60, 40);
  const oval = leaf.oval(0, 5, 5, 20, 20, "BD4730");
  const interpolator = leaf.add(28, { 63: .22, 64: .5, 65: .62, 66: .94 });
  leaf.clip("Local", 60, [
    [oval.id, 13, [[0, 5, 2, interpolator], [40, 25], [60, 5]]],
  ], 1);
  return packBoards([scene, leaf]);
}

test("AOT split prelude chooses helpers from plan fields, not program strings", () => {
  const markers = splitMarkers();
  const tricky = new Board(splitNames.map(name => `/*${name}*/`).join(" "), 40, 40);
  tricky.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const staticCode = generate(tricky.bytes(), { static: true }, markers).contents;
  assert.equal(count(staticCode, "/*core*/"), 1);
  for (const name of splitNames) {
    assert.equal(count(staticCode, `/*${name}*/`), 1, `${name} marker is data only`);
  }
  assert.ok(!staticCode.includes("globalThis"));

  const linear = generate(linearBoard(), { clip: 0 }, markers).contents;
  assert.ok(linear.includes("/*core*/"));
  assert.ok(linear.includes("/*motion*/"));
  assert.ok(!linear.includes("/*curve*/"));
  assert.ok(!linear.includes("/*rig*/"));
  assert.ok(!linear.includes("/*pointer*/"));
  assert.ok(!linear.includes("/*model*/"));

  const curved = generate(curveBoard(), { clip: 0 }, markers).contents;
  assert.ok(curved.includes("/*core*/"));
  assert.ok(curved.includes("/*motion*/"));
  assert.ok(curved.includes("/*curve*/"));
  assert.ok(!curved.includes("/*rig*/"));

  const pulse = generate(pulseBytes(), { machine: 0 }, markers).contents;
  assert.ok(pulse.includes("/*pointer*/"));
  assert.ok(pulse.includes("/*model*/"));

  const enumCode = generate(load("semantic/tabtest.riv"), { machine: 0 }, markers).contents;
  assert.ok(enumCode.includes("/*model*/"));
  for (const [bytes, label] of [
    [load("nested_artboard_opacity.riv"), "nested opacity"],
    [load("library_export_test.riv"), "nested library"],
  ]) {
    const code = generate(bytes, {}, markers).contents;
    assert.ok(code.includes("/*core*/"), label);
    assert.ok(code.includes("/*motion*/"), label);
    for (const name of ["curve", "rig", "model"]) {
      assert.ok(!code.includes(`/*${name}*/`), `${label} omits ${name}`);
    }
  }
  const nestedCurved = generate(nestedCurvedFixture(), { static: true }, markers).contents;
  assert.ok(nestedCurved.includes("/*motion*/"));
  assert.ok(nestedCurved.includes("/*curve*/"));
  assert.ok(!nestedCurved.includes("/*rig*/"));
  assert.ok(!nestedCurved.includes("/*model*/"));
  const nestedRig = generate(koi, { clip: 0 }, markers).contents;
  assert.ok(nestedRig.includes("/*motion*/"));
  assert.ok(nestedRig.includes("/*rig*/"));
  assert.ok(!nestedRig.includes("/*curve*/"));
  assert.ok(!nestedRig.includes("/*model*/"));

  const reversible = generate(load("early_exit_reversal_blend.riv"), { machine: 0 }, markers).contents;
  assert.ok(reversible.includes("/*core*/"));
  assert.ok(reversible.includes("/*reversals*/"));
  assert.ok(!reversible.includes("/*motion*/"));
  assert.ok(!reversible.includes("/*curve*/"));

  for (const [bytes, options, included, excluded] of [
    [load("timeline_event_test.riv"), { machine: 0 }, "callbacks", "points"],
    [load("scripted_boolean.riv"), { machine: 0 }, "boolean", "scalar"],
    [load("scripted_color.riv"), { machine: 0 }, "scalar", "timed"],
    [load("data_converter_interpolator_reset.riv"), { machine: 0 }, "timed", "scalar"],
  ]) {
    const code = generate(bytes, options, markers).contents;
    assert.ok(code.includes(`/*${included}*/`), included);
    assert.ok(!code.includes(`/*${excluded}*/`), excluded);
  }
  const points = generate(pointsBoard(), { clip: 1 }, markers).contents;
  assert.ok(points.includes("/*core*/"));
  assert.ok(points.includes("/*points*/"));
});

test("AOT keeps legacy object and string preludes unchanged", () => {
  const plain = new Board("Plain", 40, 40);
  plain.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  const bytes = plain.bytes();
  const legacy = {
    core: "/*core*/", motion: "/*motion*/", points: "/*points*/",
    callbacks: "/*callbacks*/", reversals: "/*reversals*/",
    boolean: "/*boolean*/", scalar: "/*scalar*/", timed: "/*timed*/",
  };
  const legacyCode = generate(bytes, { static: true }, legacy).contents;
  assert.ok(legacyCode.includes("/*core*/"));
  for (const key of ["motion", "points", "callbacks", "reversals", "boolean", "scalar", "timed"]) {
    assert.ok(!legacyCode.includes(`/*${key}*/`), `legacy ignores ${key}`);
  }
  const asString = generate(bytes, { static: true }, "/* prelude */").contents;
  assert.ok(asString.includes("/* prelude */"));
  assert.ok(!asString.includes("/*motion*/"));
  const noPrelude = generate(bytes, { static: true }).contents;
  assert.ok(noPrelude.includes('from "./player.mjs"'));
  assert.ok(!noPrelude.includes("/*core*/"));

  const reversed = generate(load("early_exit_reversal.riv"), { machine: 0 }, {
    core: "/*core*/", reversals: "/*reversals*/", boolean: "/*boolean*/",
  }).contents;
  assert.ok(reversed.includes("/*core*/"));
  assert.ok(reversed.includes("/*reversals*/"));
  assert.ok(reversed.includes("/*boolean*/"));
  assert.ok(reversed.indexOf("/*core*/") < reversed.indexOf("/*reversals*/"));
  assert.ok(reversed.indexOf("/*reversals*/") < reversed.indexOf("/*boolean*/"));
});

test("AOT split prelude rejects missing required groups at generation", () => {
  const linear = linearBoard();
  const missing = splitMarkers();
  delete missing.motion;
  assert.throws(
    () => generate(linear, { clip: 0 }, missing),
    error => error instanceof CompileError && /motion/.test(error.message),
  );
  assert.throws(
    () => generate(linear, { clip: 0 }, splitMarkers({ motion: "" })),
    error => error instanceof CompileError && /motion/.test(error.message),
  );
  assert.throws(
    () => generate(linear, { clip: 0 }, splitMarkers({ motion: 1 })),
    error => error instanceof CompileError && /motion/.test(error.message),
  );
  const missingCore = splitMarkers();
  delete missingCore.core;
  const still = new Board("Still", 40, 40);
  still.rect(0, 5, 5, 20, 20, 0, "EEAA33");
  assert.throws(
    () => generate(still.bytes(), { static: true }, missingCore),
    error => error instanceof CompileError && /core/.test(error.message),
  );
  const partial = splitMarkers();
  for (const name of ["curve", "rig", "pointer", "model", "points", "callbacks",
    "reversals", "boolean", "scalar", "timed"]) delete partial[name];
  const code = generate(linear, { clip: 0 }, partial).contents;
  assert.ok(code.includes("/*core*/"));
  assert.ok(code.includes("/*motion*/"));
});

test("AOT real Lab prelude builds and runs the selected helper groups", async () => {
  const prelude = await buildAotPrelude();
  assert.equal(prelude.split, true);
  assert.ok(prelude.core.startsWith("/*!\n"));
  assert.ok(prelude.core.includes(readFileSync(new URL("../LICENSE", import.meta.url), "utf8").trim()));
  assert.ok(prelude.core.includes("let __labCore;"));
  assert.ok(!prelude.core.includes("globalThis"));
  assert.ok(!prelude.core.includes("var support="));
  for (const name of ["core", ...splitNames]) {
    assert.equal(typeof prelude[name], "string", name);
    assert.ok(prelude[name].length > 0, name);
    assert.ok(prelude[name].includes("let __lab"), name);
    assert.ok(prelude[name].includes("const ["), name);
  }

  const still = new Board("Still", 80, 60);
  still.rect(0, 5, 5, 40, 30, 0, "EEAA33");
  const cases = [
    ["static", still.bytes(), { static: true }],
    ["linear", linearBoard(), { clip: 0 }],
    ["curve", curveBoard(), { clip: 0 }],
    ["string/pointer", pulseBytes(), { machine: 0 }],
    ["listener", gateBytes(0.75), { machine: 0 }],
    ["nested", load("nested_artboard_opacity.riv"), {}],
    ["nested curve", nestedCurvedFixture(), { static: true }],
    ["nested rig", koi, { clip: 0 }],
    ["reversal", load("early_exit_reversal_blend.riv"), { machine: 0 }],
    ["boolean", load("scripted_boolean.riv"), { machine: 0 }],
    ["scalar", load("scripted_color.riv"), { machine: 0 }],
    ["timed", load("data_converter_interpolator_reset.riv"), { machine: 0 }],
    ["callbacks", load("timeline_event_test.riv"), { machine: 0 }],
    ["points", pointsBoard(), { clip: 1 }],
  ];
  for (const [label, bytes, options] of cases) {
    const { contents, info } = generate(bytes, options, prelude);
    assert.ok(!contents.includes("globalThis"), label);
    const esm = await import("data:text/javascript;base64," + Buffer.from(contents).toString("base64"));
    assert.deepEqual(esm.info, info, label);
    const canvas = createCanvas(
      Math.max(1, Math.ceil(info.width)), Math.max(1, Math.ceil(info.height)));
    const player = esm.createPlayer();
    try {
      player.draw(canvas.getContext("2d"));
      player.advance(1 / 60);
      player.draw(canvas.getContext("2d"));
      if (typeof player.semanticNodes === "function") player.semanticNodes();
      if (info.pointer) {
        player.pointerDown(1, 1, 0);
        player.pointerUp(1, 1, 0);
        player.pointerMove(1, 1);
        player.pointerExit(1, 1);
      }
      assert.ok(Array.isArray(player.current().clips), label);
    } finally {
      player.dispose();
    }
  }
});
