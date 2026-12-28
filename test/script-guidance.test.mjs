import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";
import {
  fallbackMode,
  machineProblem,
  modeFromValue,
  modeNotice,
  modeValue,
  scriptReason,
  unsupportedLabel,
} from "../packages/host/mode-guidance.mjs";
import { previewHasStaticOption } from "../packages/host/preview-logic.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { directory, failure, invoke, json } from "./lab-cli.mjs";
import { load } from "./upstream/snapshot.mjs";

function boardsOf(name) {
  const movie = new Movie(load(name));
  try {
    return movie.info.boards;
  } finally {
    movie.dispose();
  }
}

test("scripted guidance names the real board, machine and type for the pinned fixtures", () => {
  const listener = boardsOf("listener_action_inputs.riv")[0];
  assert.equal(listener.name, "Artboard");
  assert.equal(listener.machines[0].name, "State Machine 1");
  assert.equal(listener.machines[0].unsupported, "ScriptedTransitionCondition");
  assert.deepEqual(fallbackMode(listener), { machine: -1, clip: 0 });
  const listenerNotice = modeNotice(listener, fallbackMode(listener));
  assert.match(listenerNotice, /画板「Artboard」/);
  assert.match(listenerNotice, /状态机「State Machine 1」/);
  assert.match(listenerNotice, /ScriptedTransitionCondition/);
  assert.match(listenerNotice, /当前播放：时间线「green」/);
  assert.match(listenerNotice, /嵌入脚本不会执行/);
  assert.match(listenerNotice, /可选模式：2 条时间线、静态画板。/);
  assert.equal(scriptReason("ScriptedTransitionCondition").en, "scripted transition condition");
  assert.equal(unsupportedLabel("ScriptedTransitionCondition"), "脚本切换条件（ScriptedTransitionCondition）");

  const interpolator = boardsOf("scripted_interpolator_transition_converter.riv")[0];
  assert.equal(interpolator.name, "Main");
  assert.equal(interpolator.machines[0].name, "Machine");
  assert.equal(interpolator.machines[0].unsupported, "ScriptedInterpolator");
  assert.deepEqual(fallbackMode(interpolator), { machine: -1, clip: 0 });
  const interpolatorNotice = modeNotice(interpolator, fallbackMode(interpolator));
  assert.match(interpolatorNotice, /画板「Main」/);
  assert.match(interpolatorNotice, /状态机「Machine」/);
  assert.match(interpolatorNotice, /脚本插值（ScriptedInterpolator）/);
  assert.match(interpolatorNotice, /当前播放：时间线「A」/);

  const transition = boardsOf("scripted_transition_condition.riv")[0];
  assert.equal(transition.name, "Artboard");
  assert.equal(transition.machines[0].unsupported, "ScriptedTransitionCondition");
  assert.deepEqual(fallbackMode(transition), { machine: -1, clip: 0 });
  assert.match(modeNotice(transition, fallbackMode(transition)), /当前播放：时间线「Timeline 3」/);
});

test("preview offers true static selection on script-limited boards with timelines", () => {
  const board = boardsOf("listener_action_inputs.riv")[0];
  assert.equal(previewHasStaticOption(board), true);
  assert.equal(previewHasStaticOption({
    machines: [{ unsupported: "" }], timelines: [{ name: "T" }],
  }), false);
  assert.equal(previewHasStaticOption({
    machines: [{ unsupported: "" }], timelines: [],
  }), true);
  const movie = new Movie(load("listener_action_inputs.riv"));
  try {
    movie.selectStatic(0);
    assert.deepEqual(movie.picture().clips, []);
    movie.select(0, -1, -1);
    assert.deepEqual(movie.picture().clips, [0]);
  } finally {
    movie.dispose();
  }
});

test("fallback keeps usable machines before timelines and preserves explicit selections", async () => {
  const { canAutoFallback, labMode } = await import("../app/lab/timeline.mjs");
  const scripted = {
    name: "Board", default_machine: 0,
    machines: [
      { name: "Scripted", unsupported: "ScriptedTransitionCondition" },
      { name: "Safe", unsupported: "" },
    ],
    timelines: [{ name: "Clip" }],
  };
  assert.deepEqual(fallbackMode(scripted), { machine: 1, clip: -1 });
  const notice = modeNotice(scripted, fallbackMode(scripted));
  assert.match(notice, /默认状态机「Scripted」/);
  assert.match(notice, /当前播放：状态机「Safe」/);
  assert.match(notice, /可选模式：1 台受支持状态机、1 条时间线、静态画板。/);

  const onlyScripted = {
    name: "Only", default_machine: 0,
    machines: [{ name: "Scripted", unsupported: "ScriptedInterpolator" }],
    timelines: [],
  };
  assert.deepEqual(fallbackMode(onlyScripted), { machine: -1, clip: -1 });
  assert.equal(modeValue(fallbackMode(onlyScripted)), "static");
  assert.deepEqual(modeFromValue("static"), { machine: -1, clip: -1 });
  assert.match(modeNotice(onlyScripted, fallbackMode(onlyScripted)), /可选模式：静态画板。/);
  assert.doesNotMatch(modeNotice(onlyScripted, fallbackMode(onlyScripted)), /可选模式：.*(状态机|时间线)/);
  const unnamed = { ...onlyScripted, name: "" };
  assert.match(modeNotice(unnamed, fallbackMode(unnamed), 4), /画板「5」/);
  assert.match(machineProblem(unnamed, 0, 4), /画板「5」/);
  const bare = {
    name: "", default_machine: 0,
    machines: [{ name: "", unsupported: "ScriptedTransitionCondition" }],
    timelines: [{ name: "" }],
  };
  const bareNotice = modeNotice(bare, { machine: -1, clip: 0 }, 2);
  assert.match(bareNotice, /画板「3」的默认状态机「1」/);
  assert.match(bareNotice, /当前播放：时间线「1」/);
  assert.doesNotMatch(bareNotice, /状态机「状态机|时间线「时间线/);

  const normal = {
    name: "Normal", default_machine: 0,
    machines: [{ name: "Default", unsupported: "" }, { name: "Other", unsupported: "" }],
    timelines: [{ name: "Clip" }],
  };
  assert.deepEqual(fallbackMode(normal), { machine: 0, clip: -1 });
  assert.equal(modeNotice(normal, fallbackMode(normal)), "");

  assert.deepEqual(labMode(scripted, { machine: 0, clip: -1 }, true), { machine: 0, clip: -1 });
  assert.deepEqual(labMode(scripted, undefined, true), { machine: 1, clip: -1 });
  assert.deepEqual(labMode(scripted, undefined, false), { machine: 0, clip: -1 });
  assert.match(machineProblem(scripted, 0), /画板「Board」.*状态机「Scripted」.*ScriptedTransitionCondition/);
  assert.equal(machineProblem(scripted, 1), "");

  const unknown = {
    name: "Raw", default_machine: 0,
    machines: [{ name: "List", unsupported: "BindablePropertyList" }],
    timelines: [{ name: "Clip" }],
  };
  const rawNotice = modeNotice(unknown, fallbackMode(unknown));
  assert.match(rawNotice, /BindablePropertyList/);
  assert.doesNotMatch(rawNotice, /脚本/);
  assert.equal(unsupportedLabel("BindablePropertyList"), "BindablePropertyList");

  assert.equal(canAutoFallback({ runtime: "moonbit", pair: false, steps: 0, backup: null }), true);
  assert.equal(canAutoFallback({ runtime: "official", pair: false, steps: 0, backup: null }), false);
  assert.equal(canAutoFallback({ runtime: "moonbit", pair: true, steps: 0, backup: null }), false);
  assert.equal(canAutoFallback({ runtime: "moonbit", pair: false, steps: 1, backup: null }), false);
  assert.equal(canAutoFallback({ runtime: "moonbit", pair: false, steps: 0, backup: {} }), false);
});

test("selection validation keeps checksum errors before scripted guidance and leaves SDK paths alone", async () => {
  const { checkSelection } = await import("../app/lab/timeline.mjs");
  const board = {
    name: "Board", default_machine: 0,
    machines: [{ name: "M", unsupported: "ScriptedTransitionCondition" }],
    timelines: [{ name: "T" }],
  };
  const asset = { sha256: "current", boards: [board] };
  const mismatch = { version: 1, board: 0, machine: 0, clip: -1, sha256: "old", steps: [] };
  assert.throws(() => checkSelection(asset, mismatch, "moonbit"), /SHA-256/);
  assert.throws(() => checkSelection(asset, mismatch, "official"), /SHA-256/);
  const matching = { ...mismatch, sha256: "current" };
  assert.throws(() => checkSelection(asset, matching, "moonbit"), /ScriptedTransitionCondition/);
  assert.doesNotThrow(() => checkSelection(asset, { ...matching }, "official"));
  assert.doesNotThrow(() => checkSelection(asset, { ...matching }, "aot"));

  const limited = {
    sha256: "current",
    boards: [{
      name: "Board", default_machine: 0,
      machines: [{ name: "M", unsupported: "BindablePropertyList" }], timelines: [],
    }],
  };
  assert.throws(() => checkSelection(limited, { ...matching }, "moonbit"), /BindablePropertyList/);
  assert.doesNotThrow(() => checkSelection(limited, { ...matching }, "official"));
});

test("MoonBit Lab draw reports zero commands only for empty frames", async () => {
  const { createCanvas } = await import("@napi-rs/canvas");
  const { openMoonBit } = await import("../packages/lab/runtime/moonbit.mjs");
  const empty = await openMoonBit(load("scripted_interpolator_transition_converter.riv"), {
    board: 0, machine: -1, clip: 0, watch: [], canvas: createCanvas(160, 100),
  });
  try {
    assert.equal(empty.draw(), 0);
    assert.equal(empty.draw(), 0);
  } finally {
    empty.dispose();
  }
  const visible = await openMoonBit(load("listener_action_inputs.riv"), {
    board: 0, machine: -1, clip: 0, watch: [], canvas: createCanvas(160, 100),
  });
  try {
    assert.equal(visible.draw(), 2);
  } finally {
    visible.dispose();
  }
});

test("inspect reports scripted selection errors with bounded executable flags", t => {
  const dir = directory(t);
  const listener = join(dir, "neutral.riv");
  writeFileSync(listener, load("listener_action_inputs.riv"));
  const failed = invoke(["inspect", listener]);
  assert.equal(failed.status, 2, failed.stderr);
  assert.equal(failed.stdout, "");
  const lines = failed.stderr.trim().split("\n");
  assert.equal(lines.length, 1);
  const error = JSON.parse(lines[0]).error;
  assert.match(error, /Artboard/);
  assert.match(error, /State Machine 1/);
  assert.match(error, /ScriptedTransitionCondition/);
  assert.match(error, /embedded scripts do not execute/);
  assert.doesNotMatch(error, /\.mbt:\d|FAILED:|player\/playback/);
  assert.match(error, /--clip 0/);
  assert.match(error, /--clip 1/);
  assert.match(error, /--machine=-1/);
  assert.doesNotMatch(error, /--clip 0\s+["']green/);
  assert.match(error, /green/);
  assert.match(error, /red/);

  const report = json(["inspect", listener, "--clip", "0"]);
  assert.equal(report.clip, 0);
  assert.equal(report.machine, -1);
  assert.deepEqual(Object.keys(report.boards[0]).sort(), ["clips", "height", "machines", "name", "width"]);
  assert.deepEqual(report.boards[0].machines, ["State Machine 1"]);
  assert.deepEqual(report.boards[0].clips, ["green", "red"]);

  const interpolator = join(dir, "zero.riv");
  writeFileSync(interpolator, load("scripted_interpolator_transition_converter.riv"));
  const interpolatorError = JSON.parse(failure(["inspect", interpolator])).error;
  assert.match(interpolatorError, /scripted interpolation \(ScriptedInterpolator\)/);
  assert.match(interpolatorError, /--clip 0/);
  assert.match(interpolatorError, /--clip 1/);
  const zeroDraws = json(["inspect", interpolator, "--clip", "0"]);
  assert.equal(zeroDraws.clip, 0);

  const transition = join(dir, "third.riv");
  writeFileSync(transition, load("scripted_transition_condition.riv"));
  const transitionError = JSON.parse(failure(["inspect", transition])).error;
  assert.match(transitionError, /Timeline 3/);
  assert.match(transitionError, /--clip 2/);

  const replay = invoke(["replay", listener]);
  assert.equal(replay.status, 2);
  assert.doesNotMatch(replay.stderr, /Available options/);

  const invalid = join(dir, "invalid.riv");
  writeFileSync(invalid, "not a riv");
  const invalidError = failure(["inspect", invalid]);
  assert.doesNotMatch(invalidError, /Available options/);
  assert.doesNotMatch(invalidError, /--clip/);
});
