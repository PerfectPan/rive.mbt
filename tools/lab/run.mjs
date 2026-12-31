import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";
import * as v from "valibot";
import { backend, withFrames } from "./backend.mjs";
import { gateBytes } from "../artboards/gate.mjs";
import { compare } from "../../packages/lab/compare.mjs";
import { explore, limit, sweep } from "../../packages/lab/explore.mjs";
import { replay } from "../../packages/lab/session.mjs";
import { assetDigest, MAX_STEPS, MAX_TRACE_BYTES, parseStep, parseTrace } from "../../packages/lab/trace.mjs";
import { MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { scriptReason } from "../../packages/host/mode-guidance.mjs";
import { pulseBytes } from "../artboards/pulse.mjs";
import { skyBytes } from "../artboards/sky.mjs";
import { session } from "./agent.mjs";
import { failure, readBytes, saveTrace, saveTraces, send } from "./io.mjs";
import { runAllDiff, searchDiffPair } from "./all.mjs";

const engine = v.picklist(["moonbit", "official", "aot"]);
const number = v.pipe(v.string(), v.decimal(), v.transform(Number));
const integer = (low, high) => v.pipe(number, v.integer(), v.minValue(low), v.maxValue(high));
const path = v.pipe(v.string(), v.nonEmpty());
const samples = ["@signal", "@orbit", "@airship", "@radio", "@koi"];
const option = (schema, text) => v.pipe(schema, v.description(text));
const common = {
  help: option(v.boolean(), "Show usage and examples for all commands or a single command."),
  version: option(v.boolean(), "Print the package name and version."),
  runtime: option(engine, engine.options.join("|") + ". Default moonbit, sweep official. AOT compiles this asset locally."),
  board: option(number, "Zero-based artboard index."),
  machine: option(number, "Zero-based machine index. Use --machine=-1 for a static board."),
  clip: option(number, "Zero-based clip index. Mutually exclusive with --machine."),
  watch: option(v.array(path), "Repeat path:boolean|number|string|enum|color to replace trace watches. Colors use exact lowercase #rrggbbaa. @sky defaults to mode:enum, @pulse to lastPressed:string."),
};
function commonFor(command) {
  if (command !== "mutate") return common;
  const { clip, ...fields } = common;
  return fields;
}
const until = option(number, "Play the first N steps before returning or starting the session.");
const save = option(path, "Create a new trace file. Existing files are never overwritten.");
const against = option(engine, "Right runtime. Default official for compare and moonbit for sweep.");
const probeOptions = {
  depth: option(number, "Maximum action depth, 0..8. Default 2. Use 0 to check a supplied trace only."),
  budget: option(number, "Maximum generated histories, 1..512. Default 64."),
  grid: option(number, "Extra clicks per axis, 0..16. Default 0."),
  "hit-edges": option(v.boolean(), "Add bounded pointer clicks just inside and outside transformed closed vector outline bounds from the initial pose. Heuristic only; skips masks, non-vector content and degenerate geometry."),
  number: option(v.array(path), "Extra numeric input as index:value, repeatable, up to 256."),
  wait: option(v.array(number), "Additional wait action in ms (1..60000), repeatable, up to 32."),
};
const commands = {
  diff: {
    summary: "Compare the original asset with its replacement and reduce a repeatable difference to the steps that expose it.",
    options: {
      ...probeOptions, save,
      all: option(v.boolean(), "Check every artboard selection. Cannot combine with --board, --machine, --clip, --watch, --save, --save-peer or a trace record."),
      "total-budget": option(number, "Limit comparison probes across all selections with --all (1..4096, default 512)."),
      "save-peer": option(path, "Save the matching trace bound to the second asset."),
      against: option(engine, "Right runtime. Defaults to the left runtime."),
      bounds: option(number, "Include semantic bounds with this absolute tolerance."),
      pixels: option(v.boolean(), "Also compare exact Canvas RGBA at 160x100 and report changed pixels, max channel delta and bounds rectangle."),
    },
    notes: [
      "Check each board's machines or, without machines, its clips or static pose.",
      "Pair by index, kind and name. Read mismatch for incompatible selections and inputs.",
      "Use reduced.trace for the original and peerTrace for the candidate.",
      "Initial checks, failed opens, reduction and verification count against --total-budget. Exhaustion appears in limitedBy.",
      "Incomplete cases take precedence (exit 2). Otherwise a difference exits 1 and no difference exits 0.",
    ].join(" "),
    example: "node tools/lab.mjs diff @gate @gate-next --runtime official",
  },
  reach: {
    summary: "Find a repeatable trace to an observable goal.",
    options: {
      ...probeOptions, save,
      goal: option(path, "Required JSON expect step. The op key can be omitted."),
      "assert-goal": option(v.boolean(), "Append an expect step to the saved trace when the goal is reached. Requires --save."),
    },
    example: `node tools/lab.mjs reach @sky --goal '{"kind":"selected","target":{"label":"Night"},"equals":true}'`,
  },
  coverage: {
    summary: "Report observed states, exercised inputs, semantic actions and emitted events within a search budget.",
    options: probeOptions,
    example: "node tools/lab.mjs coverage @radio --number 0:93 --depth 1",
  },
  mutate: {
    summary: "Trial numeric transition threshold changes against supplied recordings.",
    options: {
      discover: option(v.boolean(), "Search for a reduced source-bound witness for a missed change."),
      depth: option(number, "Maximum discovery action depth, 0..8. Default 2."),
      budget: option(number, "Maximum discovery histories, 1..512. Default 64."),
      limit: option(number, "Maximum eligible sites to trial, 1..32. Default 8."),
      pixels: option(v.boolean(), "Compare exact Canvas RGBA frames at 160x100."),
      save,
    },
    example: "node tools/lab.mjs mutate @gate trace.json --discover --pixels --save witness.json",
    outcomes: { detected: 0, missed: 1, inconclusive: 2, "no-sites": 2 },
  },
  tui: {
    summary: "Open the interactive terminal view, or print one frame with --once.",
    options: {
      once: option(v.boolean(), "Print one frame and exit without needing a TTY."),
      cols: option(integer(1, 512), "Content columns, 1..512. Default 80."),
      rows: option(integer(1, 256), "Content rows, 1..256. Default 20."),
      save,
    },
    example: "node tools/lab.mjs tui @sky --once --cols 64 --rows 20",
  },
  inspect: {
    summary: "List boards, selected inputs, capabilities and a snapshot.",
    options: {},
    example: "node tools/lab.mjs inspect @signal --runtime aot",
  },
  replay: {
    summary: "Replay a trace and optionally save the played prefix.",
    options: { until, save },
    example: "node tools/lab.mjs replay @sky day.json --until 1",
  },
  session: {
    summary: "Send one trace step or control per JSON line. Branch keeps the first N steps. Save on dispose or EOF.",
    options: { until, save },
    controls: [{ op: "snapshot" }, { op: "trace" }, { op: "branch", until: 0 }, { op: "dispose" }],
    example: `printf '%s\\n' '{"op":"act","target":{"label":"Day"}}' '{"op":"advance","seconds":0}' | node tools/lab.mjs session @sky --save day.json`,
  },
  compare: {
    summary: "Compare observations and optionally save the reduced witness or first differing prefix.",
    options: {
      against, save,
      shrink: option(v.boolean(), "Reduce the trace while preserving the observed difference."),
      "every-step": option(v.boolean(), "Compare all observations after every step."),
      bounds: option(number, "Include node bounds with this absolute tolerance."),
    },
    example: "node tools/lab.mjs compare @sky day.json --every-step --shrink --save witness.json",
  },
  explore: {
    summary: "Try actions and optionally save the first path with an observed effect.",
    options: {
      depth: option(number, "Maximum action depth, default 2."),
      budget: option(number, "Maximum action attempts, default 64."),
      grid: option(number, "Samples per axis, default 0."),
      save,
    },
    example: "node tools/lab.mjs explore @sky --depth 1",
  },
  sweep: {
    summary: "Compare clicks at a shared point and optionally save the first differing sample.",
    options: {
      against, save,
      label: option(path, "Semantic target, default Pulse."),
      start: option(number, "First sample in ms, default 1450."),
      end: option(number, "Last sample in ms, default 1550."),
      interval: option(number, "Sample spacing in ms, default 2."),
      via: option(v.picklist(["pointer", "semantic"]), "Use center pointer coordinates (default) or a semantic tap."),
      hold: option(number, "Pointer hold in ms, default 0."),
    },
    example: "node tools/lab.mjs sweep @pulse --label Pulse --start 1480 --end 1520 --interval 10",
  },
};

function help(command) {
  const names = command ? [command] : Object.keys(commands);
  const assets = `<asset.riv|@sky|@pulse|@gate|@gate-next|${samples.join("|")}>`;
  const usage = command === "mutate"
    ? `node tools/lab.mjs mutate ${assets} [trace.json ...] [options]`
    : `node tools/lab.mjs ${names.join("|")} ${assets} <second.riv if diff> [trace.json] [options]`;
  const describe = fields => Object.fromEntries(Object.entries(fields).map(([name, schema]) =>
    ["--" + name, v.getDescription(schema)]));
  return {
    usage,
    common: describe(commonFor(command)),
    selection: "Without a trace or mode, select the first machine, first clip or static board in that order.",
    ...(command === undefined || command === "mutate"
      ? { note: "Every command accepts --clip except mutate, which selects one board and machine." }
      : {}),
    ...Object.fromEntries(names.map(name => {
      const { options, ...details } = commands[name];
      return [name, { ...details, options: describe(options) }];
    })),
    limits: `16 MiB asset (1 MiB for AOT), 1 MiB trace, ${MAX_STEPS} steps, 30 s per command; interactive tui has no wrapper timeout. Session allows 5 min, 4096 lines and 1 MiB of stdin. Output is limited to 16 MiB.`,
    exit: { 0: "success", 1: "observed difference, goal not found or missed mutation", 2: "invalid request, inconclusive or failed run, no-sites mutation or runtime failure" },
  };
}

function options() {
  const args = process.argv.slice(2);
  const command = args[0]?.startsWith("-") ? undefined : args.shift();
  if (command !== undefined && !Object.hasOwn(commands, command)) throw Error("Expected a lab command. See --help.");
  const fields = { ...commonFor(command), ...commands[command]?.options };
  const { values, positionals } = parseArgs({
    args, allowPositionals: true,
    options: Object.fromEntries(Object.entries(fields).map(([name, schema]) => [
      name, { type: schema.type === "boolean" ? "boolean" : "string", multiple: schema.type === "array" },
    ])),
  });
  if (values.help || values.version) return { command, flags: values };
  if (!command) throw Error("Expected a lab command. See --help.");
  const [asset, ...rest] = positionals;
  const peer = command === "diff" ? rest.shift() : undefined;
  if (!asset) throw Error("Expected <asset.riv|@sample> [trace.json]. See --help.");
  if (command === "mutate") {
    if (rest.length > 8) throw Error("Expected at most 8 traces for mutate. See --help.");
  } else if (rest.length > 1) {
    throw Error("Expected <asset.riv|@sample> [trace.json]. See --help.");
  }
  const [file] = rest;
  if (command === "diff" && !peer) throw Error("Expected two assets for diff");
  const parsed = v.safeParse(v.partial(v.strictObject(fields)), values, { abortEarly: true });
  if (!parsed.success) {
    const [issue] = parsed.issues;
    throw Error("--" + v.getDotPath(issue) + " " + issue.message);
  }
  const flags = parsed.output;
  if (flags.machine !== undefined && flags.clip !== undefined) throw Error("Choose --machine or --clip");
  if (command === "reach" && !flags.goal) throw Error("Missing --goal");
  if (command === "reach" && flags["assert-goal"] && !flags.save) {
    throw Error("--assert-goal requires --save");
  }
  if (command === "diff" && flags.all) {
    for (const name of ["board", "machine", "clip", "watch", "save", "save-peer"]) {
      if (flags[name] !== undefined) throw Error("diff --all cannot be combined with --" + name);
    }
    if (file !== undefined) throw Error("diff --all does not accept a trace record");
  }
  if (command === "diff" && flags["total-budget"] !== undefined && !flags.all) {
    throw Error("--total-budget requires --all");
  }
  if (command === "diff" && flags.save && flags.save === flags["save-peer"]) {
    throw Error("--save and --save-peer must name different files");
  }
  if (command === "mutate" && flags.save && !flags.discover) {
    throw Error("--save requires --discover");
  }
  if (command === "mutate") return { command, asset, files: rest, flags };
  return { command, asset, peer, file, flags };
}

function source(asset) {
  if (asset === "@gate" || asset === "@gate-next") {
    return { bytes: gateBytes(asset === "@gate" ? 0.75 : 0.9), watch: [] };
  }
  if (asset === "@sky") return { bytes: skyBytes(), watch: [{ path: "mode", kind: "enum" }] };
  if (asset === "@pulse") return { bytes: pulseBytes(), watch: [{ path: "lastPressed", kind: "string" }] };
  if (samples.includes(asset)) {
    asset = new URL("../../examples/" + asset.slice(1) + ".riv", import.meta.url);
  } else if (!/\.riv$/i.test(asset)) {
    throw Error("Expected a .riv or a built-in sample. See --help.");
  }
  return { bytes: readBytes(asset, MAX_FILE_BYTES), watch: [] };
}

async function readBoards(bytes) {
  const { Movie } = await import("../../packages/host/runtime.mjs");
  const movie = new Movie(bytes);
  try {
    return movie.info.boards;
  } finally {
    movie.dispose();
  }
}

function publicBoard(b) {
  return {
    name: b.name, width: b.width, height: b.height,
    machines: b.machines.map(m => m.name), clips: b.timelines.map(t => t.name),
  };
}

async function listBoards(bytes) {
  return (await readBoards(bytes)).map(publicBoard);
}

function displayName(value) {
  const text = String(value ?? "").replace(/\s+/g, " ").trim();
  return text.length > 48 ? text.slice(0, 45) + "..." : text;
}

function inspectOptions(boards, boardIndex) {
  const board = boards?.[boardIndex];
  if (!board) return "";
  const prefix = boardIndex === 0 ? "" : "--board " + boardIndex + " ";
  const items = [];
  board.machines.forEach((m, i) => {
    if (!m.unsupported) items.push({
      flag: prefix + "--machine " + i,
      name: displayName(m.name || "state machine " + (i + 1)),
    });
  });
  board.timelines.forEach((timeline, i) => items.push({
    flag: prefix + "--clip " + i,
    name: displayName(timeline?.name || "timeline " + (i + 1)),
  }));
  items.push({ flag: prefix + "--machine=-1", name: "static board" });
  const shown = items.slice(0, 6);
  let text = shown.map(item => item.flag + " (" + item.name + ")").join(", ");
  if (items.length > shown.length) text += ", and " + (items.length - shown.length) + " more";
  return text;
}

function inspectGuidance(error, boards, trace) {
  if (trace.machine < 0) return null;
  const board = boards?.[trace.board];
  const machine = board?.machines?.[trace.machine];
  const reason = machine?.unsupported;
  if (!reason) return null;
  const message = String(error?.message ?? error);
  const match = /^(?:Failure: [^\n]* FAILED: )?unsupported state machine: ([^\n]+)$/.exec(message);
  if (!match || match[1] !== reason) return null;
  const kind = scriptReason(reason);
  const description = kind
    ? "uses a " + kind.en + " (" + reason + "); embedded scripts do not execute"
    : "is unsupported (" + reason + ")";
  return "State machine " + trace.machine + " \"" +
    displayName(machine.name || "state machine " + (trace.machine + 1)) + "\" on board " +
    trace.board + " \"" + displayName(board.name || "board " + trace.board) + "\" " +
    description + ". Available options: " + inspectOptions(boards, trace.board) + ".";
}

function field(spec) {
  const split = spec.lastIndexOf(":");
  if (split < 1) throw Error("Expected --watch path:kind");
  return { path: spec.slice(0, split), kind: spec.slice(split + 1) };
}

function traceInput(raw, watch, flags) {
  const input = { watch, ...raw };
  if (flags.board !== undefined) input.board = flags.board;
  if (flags.watch) input.watch = flags.watch.map(field);
  const mode = flags.machine !== undefined || flags.clip !== undefined;
  if (mode) {
    input.machine = flags.machine ?? -1;
    input.clip = flags.clip ?? -1;
  }
  return { input, mode };
}

async function load({ asset, command, file, files, flags }) {
  const { bytes, watch } = source(asset);
  const paths = command === "mutate" ? files ?? [] : file === undefined ? [] : [file];
  const raws = paths.length ? paths.map(path =>
    JSON.parse(readBytes(path, MAX_TRACE_BYTES).toString("utf8"))) : [{ version: 1, steps: [] }];
  const prepared = raws.map(raw => traceInput(raw, watch, flags));
  const mode = flags.machine !== undefined || flags.clip !== undefined;
  const traces = prepared.map(({ input }) => parseTrace(input));
  const automatic = paths.length === 0 && !mode;
  const boardDetails = automatic || command === "inspect" ? await readBoards(bytes) : undefined;
  const boards = boardDetails ? boardDetails.map(publicBoard) : undefined;
  if (automatic) {
    const trace = traces[0];
    const board = boards[trace.board];
    if (!board) throw Error("Unknown artboard " + trace.board);
    trace.machine = board.machines.length ? 0 : -1;
    trace.clip = trace.machine < 0 && board.clips.length ? 0 : -1;
  }
  if (command === "mutate") {
    const sha256 = await assetDigest(bytes);
    for (const trace of traces) {
      if (trace.sha256 && trace.sha256 !== sha256) throw Error("Trace asset SHA-256 mismatch");
    }
    const [first] = traces;
    if (traces.some(t => t.board !== first.board || t.machine !== first.machine || t.clip !== first.clip)) {
      throw Error("Mutate traces must share the same board, machine and clip");
    }
    return { bytes, boards, traces, sha256 };
  }
  return { bytes, boards, boardDetails, trace: traces[0] };
}

function goalStep(spec) {
  if (!spec) return undefined;
  let raw;
  try { raw = JSON.parse(spec); } catch { throw Error("Expected --goal to be valid JSON"); }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw Error("Expected --goal to be a JSON object");
  }
  if (raw.op !== undefined && raw.op !== "expect") throw Error("Expected --goal op expect");
  const value = raw.op === "expect" ? raw : { op: "expect", ...raw };
  try { return parseStep(value); } catch (error) {
    throw new Error("Invalid --goal: " + error.message, { cause: error });
  }
}

function numberSamples(flags) {
  return (flags.number ?? []).map(spec => {
    const [index, value, ...rest] = spec.split(":");
    if (rest.length || !/^\d+$/.test(index) || !value?.trim() ||
      !Number.isSafeInteger(Number(index)) || Number(index) > 0x7fffffff ||
      !/^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$/.test(value)) {
      throw Error("Expected --number index:value");
    }
    const parsed = Number(value);
    if (!Number.isFinite(parsed) || !Number.isFinite(Math.fround(parsed))) {
      throw Error("Expected --number to be a finite Float32 value");
    }
    return { index: Number(index), value: parsed };
  });
}

function probeFlags(flags) {
  const depth = flags.depth ?? 2, budget = flags.budget ?? 64, grid = flags.grid ?? 0;
  const numbers = numberSamples(flags);
  const waits = flags.wait ?? [];
  const bounds = flags.bounds;
  const goal = goalStep(flags.goal);
  limit("depth", depth, 0, 8);
  limit("budget", budget, 1, 512);
  limit("grid", grid, 0, 16);
  limit("number samples", numbers.length, 0, 256);
  limit("wait samples", waits.length, 0, 32);
  for (const ms of waits) limit("wait", ms, 1, 60000);
  if (bounds !== undefined && (!Number.isFinite(bounds) || bounds < 0)) {
    throw RangeError("Invalid bounds tolerance");
  }
  return { depth, budget, grid, numbers, waits, bounds, goal, hitEdges: Boolean(flags["hit-edges"]) };
}

function mutateFlags(flags) {
  const limitCount = flags.limit ?? 8;
  const depth = flags.depth ?? 2;
  const budget = flags.budget ?? 64;
  limit("limit", limitCount, 1, 32);
  limit("depth", depth, 0, 8);
  limit("budget", budget, 1, 512);
  return { discover: Boolean(flags.discover), limit: limitCount, depth, budget };
}

function mutateExitCode(report) {
  if (report.status === "detected") {
    const sites = Array.isArray(report.sites) ? report.sites : [];
    if (!sites.length) return 2;
    if (sites.some(site => site?.status === "missed")) return 1;
    return sites.every(site => site?.status === "detected") ? 0 : 2;
  }
  return report.status === "missed" ? 1 : 2;
}

let nodeCanvasReady = false;
async function canvasFactory() {
  if (!nodeCanvasReady) {
    const { installNodeCanvas } = await import("./node-canvas.mjs");
    installNodeCanvas({ blobOnly: true });
    nodeCanvasReady = true;
  }
  return (await import("@napi-rs/canvas")).createCanvas;
}

async function runSearch({ command, flags, peer, probe }, left, trace, canvas, bytes) {
  const peerBytes = peer ? source(peer).bytes : undefined;
  const { rhs, result, pixels } = await searchDiffPair({
    flags, probe, left, trace, canvas, bytes, peerBytes,
  });
  const { steps, ...selection } = trace;
  const witness = result.reduced?.trace ?? result.trace;
  // Why: callers use the reported trace to reproduce the original search endpoint.
  const savedWitness = command === "reach" && flags["assert-goal"] &&
    result.status === "reached" ? { ...witness, steps: [...witness.steps, probe.goal] } : witness;
  const [saved, savedPeer] = saveTraces([
    { path: flags.save, trace: savedWitness },
    { path: flags["save-peer"], trace: result.peerTrace },
  ]);
  await send({
    ...selection, command, runtime: left.runtime, against: rhs?.runtime, candidateSha256: rhs?.sha256,
    ...result, ...(pixels ? { pixels } : {}), saved, savedPeer,
  });
  if (result.status === "different" || result.status === "not-found") process.exitCode = 1;
  if (result.status === "inconclusive") process.exitCode = 2;
}

async function runMutate(request, settings) {
  const { flags } = request;
  const runtime = flags.runtime ?? "moonbit";
  const { bytes, traces, sha256 } = await load(request);
  const canvas = flags.pixels ? await canvasFactory() : undefined;
  const { mutate } = await import("../../packages/lab/mutations.mjs");
  const openBackend = async (candidateBytes, trace) => {
    const engine = await backend(runtime, candidateBytes, trace);
    return canvas ? withFrames(engine, canvas) : engine;
  };
  const report = await mutate(bytes, traces, {
    openBackend, discover: settings.discover,
    limit: settings.limit, depth: settings.depth, budget: settings.budget,
  });
  const saved = saveTrace(flags.save, report.witness);
  const { steps, ...selection } = traces[0];
  await send({ ...selection, sha256, command: "mutate", runtime, ...report, saved });
  process.exitCode = mutateExitCode(report);
}

async function run() {
  const request = options();
  const { command, flags } = request;
  if (flags.help) return process.stdout.write(JSON.stringify(help(command), null, 2) + "\n");
  if (flags.version) {
    const { name, version } = JSON.parse(readFileSync(new URL("../../package.json", import.meta.url), "utf8"));
    return send({ name, version });
  }
  if (command === "mutate") return runMutate(request, mutateFlags(flags));
  const searchCommand = ["diff", "reach", "coverage"].includes(command);
  if (searchCommand) request.probe = probeFlags(flags);
  if (command === "diff" && flags.all) {
    return runAllDiff(request, { source, listBoards, canvasFactory });
  }
  const { bytes, boards, boardDetails, trace } = await load(request);
  const runtime = flags.runtime ?? (command === "sweep" ? "official" : "moonbit");
  let canvas;
  // Why: the official SDK and text rendering expect a DOM-like host before
  // initialization, including for a TUI with no pixel comparison flag.
  if (command === "tui") await canvasFactory();
  if (flags.pixels) canvas = await canvasFactory();
  const left = await backend(runtime, bytes, trace);
  if (trace.sha256 && trace.sha256 !== left.sha256) throw Error("Trace asset SHA-256 mismatch");
  trace.sha256 = left.sha256;
  const { steps, ...selection } = trace;
  if (command === "session") return session(left, trace, flags);
  if (command === "tui") {
    const { runTerminal } = await import("./terminal.mjs");
    const backends = new Map([[runtime, Promise.resolve(left)]]);
    const openBackend = runtime => {
      if (!backends.has(runtime)) {
        const pending = backend(runtime, bytes, trace);
        backends.set(runtime, pending);
        pending.catch(() => { if (backends.get(runtime) === pending) backends.delete(runtime); });
      }
      return backends.get(runtime);
    };
    await runTerminal({ left, trace, flags, openBackend });
    return;
  }
  if (searchCommand) return runSearch(request, left, trace, canvas, bytes);

  let report, witness;
  if (command === "inspect" || command === "replay") {
    const handled = [];
    let live;
    try {
      live = await replay(left, trace, { until: flags.until, visit: (_, value) => handled.push(value) });
    } catch (error) {
      if (command === "inspect" && runtime === "moonbit") {
        const guidance = inspectGuidance(error, boardDetails, trace);
        if (guidance) throw Error(guidance);
      }
      throw error;
    }
    try {
      const { width, height, inputs, capabilities } = live.driver;
      report = {
        runtime, width, height, inputs, capabilities, position: handled.length, snapshot: live.driver.read(),
        ...(command === "inspect" ? { boards } : { handled }),
      };
      if (flags.save) witness = live.trace();
    } finally {
      live.dispose();
    }
  } else if (command === "explore") {
    report = await explore(left, trace, flags);
    const edge = report.edges.find(e => e.change);
    if (edge) witness = { ...trace, steps: [...steps, ...report.states[edge.from].steps, ...edge.steps] };
  } else {
    const against = flags.against ?? (command === "sweep" ? "moonbit" : "official");
    const right = against === runtime ? left : await backend(against, bytes, trace);
    if (command === "compare") {
      report = await compare(left, right, trace, {
        bounds: flags.bounds, shrink: flags.shrink, everyStep: flags["every-step"],
      });
      if (report.first) witness = report.reduced?.trace ?? { ...trace, steps: steps.slice(0, report.first.index) };
    } else {
      report = await sweep(left, right, trace, { label: flags.label ?? "Pulse" }, flags);
      const first = report.samples.find(sample => sample.change);
      if (first) witness = { ...trace, steps: [...steps, ...first.steps] };
      report.equal = first ? false : report.samples.some(s => s.missing) ? null : true;
      if (report.equal === null) failure("Sweep target missing at one or more samples");
    }
    if (report.equal === false) process.exitCode = 1;
  }
  const saved = saveTrace(flags.save, witness);
  await send({ ...selection, ...report, saved });
}

// Why: the SDK can log once per load. Keep warnings off the JSON protocol.
const warnings = new Set();
console.log = console.info = console.warn = console.error = console.debug = (...args) => {
  const warning = args.join(" ").slice(0, 512);
  if (warnings.size >= 16 || warnings.has(warning)) return;
  warnings.add(warning);
  process.stderr.write(JSON.stringify({ warning }) + "\n");
};
try {
  await run();
} catch (error) {
  failure(error);
}
