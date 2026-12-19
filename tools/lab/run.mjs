import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";
import * as v from "valibot";
import { compare } from "../../lab/compare.mjs";
import { explore, sweep } from "../../lab/explore.mjs";
import { createBackend, replay } from "../../lab/session.mjs";
import { assetDigest, MAX_STEPS, MAX_TRACE_BYTES, parseTrace } from "../../lab/trace.mjs";
import { MAX_FILE_BYTES } from "../../web/asset.mjs";
import { pulseBytes } from "../artboards/pulse.mjs";
import { skyBytes } from "../artboards/sky.mjs";
import { session } from "./agent.mjs";
import { failure, readBytes, saveTrace, send } from "./io.mjs";

const engine = v.picklist(["moonbit", "official", "aot"]);
const number = v.pipe(v.string(), v.decimal(), v.transform(Number));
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
  watch: option(v.array(path), "Repeat path:boolean|number|string|enum to replace trace watches. @sky defaults to mode:enum, @pulse to lastPressed:string."),
};
const until = option(number, "Play the first N steps before returning or starting the session.");
const save = option(path, "Create a new trace file. Existing files are never overwritten.");
const against = option(engine, "Right runtime. Default official for compare and moonbit for sweep.");
const commands = {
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
  const describe = fields => Object.fromEntries(Object.entries(fields).map(([name, schema]) =>
    ["--" + name, v.getDescription(schema)]));
  return {
    usage: `node tools/lab.mjs ${names.join("|")} <asset.riv|@sky|@pulse|${samples.join("|")}> [trace.json] [options]`,
    common: describe(common),
    selection: "Without a trace or mode, select the first machine, first clip or static board in that order.",
    ...Object.fromEntries(names.map(name => {
      const { options, ...details } = commands[name];
      return [name, { ...details, options: describe(options) }];
    })),
    limits: `16 MiB asset (1 MiB for AOT), 1 MiB trace, ${MAX_STEPS} steps, 30 s per command. Session allows 5 min, 4096 lines and 1 MiB of stdin. Output is limited to 16 MiB.`,
    exit: { 0: "success", 1: "observed difference", 2: "invalid request, incomplete sweep or runtime failure" },
  };
}

function options() {
  const args = process.argv.slice(2);
  const command = args[0]?.startsWith("-") ? undefined : args.shift();
  if (command !== undefined && !Object.hasOwn(commands, command)) throw Error("Expected a lab command. See --help.");
  const fields = { ...common, ...commands[command]?.options };
  const { values, positionals } = parseArgs({
    args, allowPositionals: true,
    options: Object.fromEntries(Object.entries(fields).map(([name, schema]) => [
      name, { type: schema.type === "boolean" ? "boolean" : "string", multiple: schema.type === "array" },
    ])),
  });
  if (values.help || values.version) return { command, flags: values };
  if (!command) throw Error("Expected a lab command. See --help.");
  const [asset, file] = positionals;
  if (!asset || positionals.length > 2) throw Error("Expected <asset.riv|@sample> [trace.json]. See --help.");
  const parsed = v.safeParse(v.partial(v.strictObject(fields)), values, { abortEarly: true });
  if (!parsed.success) {
    const [issue] = parsed.issues;
    throw Error("--" + v.getDotPath(issue) + " " + issue.message);
  }
  const flags = parsed.output;
  if (flags.machine !== undefined && flags.clip !== undefined) throw Error("Choose --machine or --clip");
  return { command, asset, file, flags };
}

function source(asset) {
  if (asset === "@sky") return { bytes: skyBytes(), watch: [{ path: "mode", kind: "enum" }] };
  if (asset === "@pulse") return { bytes: pulseBytes(), watch: [{ path: "lastPressed", kind: "string" }] };
  if (samples.includes(asset)) {
    asset = new URL("../../examples/" + asset.slice(1) + ".riv", import.meta.url);
  } else if (!/\.riv$/i.test(asset)) {
    throw Error("Expected a .riv or a built-in sample. See --help.");
  }
  return { bytes: readBytes(asset, MAX_FILE_BYTES), watch: [] };
}

async function listBoards(bytes) {
  const { Movie } = await import("../../web/runtime.mjs");
  const movie = new Movie(bytes);
  try {
    return movie.info.boards.map(b => ({
      name: b.name, width: b.width, height: b.height,
      machines: b.machines.map(m => m.name), clips: b.timelines.map(t => t.name),
    }));
  } finally {
    movie.dispose();
  }
}

function field(spec) {
  const split = spec.lastIndexOf(":");
  if (split < 1) throw Error("Expected --watch path:kind");
  return { path: spec.slice(0, split), kind: spec.slice(split + 1) };
}

async function load({ asset, command, file, flags }) {
  const { bytes, watch } = source(asset);
  const raw = file === undefined ? { version: 1, steps: [] } :
    JSON.parse(readBytes(file, MAX_TRACE_BYTES).toString("utf8"));
  const input = { watch, ...raw };
  if (flags.board !== undefined) input.board = flags.board;
  if (flags.watch) input.watch = flags.watch.map(field);
  const mode = flags.machine !== undefined || flags.clip !== undefined;
  if (mode) {
    input.machine = flags.machine ?? -1;
    input.clip = flags.clip ?? -1;
  }
  const trace = parseTrace(input);
  const automatic = file === undefined && !mode;
  const boards = automatic || command === "inspect" ? await listBoards(bytes) : undefined;
  if (automatic) {
    const board = boards[trace.board];
    if (!board) throw Error("Unknown artboard " + trace.board);
    trace.machine = board.machines.length ? 0 : -1;
    trace.clip = trace.machine < 0 && board.clips.length ? 0 : -1;
  }
  return { bytes, boards, trace };
}

async function backend(runtime, bytes, { board, machine, clip }) {
  if (runtime === "official") {
    // The Web SDK reads navigator.platform for keyboard shortcuts. Keep
    // the Node 20 fallback in the CLI child, outside the adapter library.
    if (!("navigator" in globalThis)) {
      globalThis.navigator = { platform: process.platform === "win32" ? "Win32" : "" };
    }
    const { nodeOfficial } = await import("./official.mjs");
    return createBackend(runtime, bytes, { official: await nodeOfficial() });
  }
  if (runtime === "aot") {
    const { compile } = await import("../../aot/compile.mjs");
    const target = { board };
    if (machine >= 0) target.machine = machine;
    if (clip >= 0) target.clip = clip;
    const { code } = await compile(bytes, target);
    const module = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
    return createBackend(runtime, bytes, { compiled: { sha256: await assetDigest(bytes), module } });
  }
  return createBackend(runtime, bytes);
}

async function run() {
  const request = options();
  const { command, flags } = request;
  if (flags.help) return process.stdout.write(JSON.stringify(help(command), null, 2) + "\n");
  if (flags.version) {
    const { name, version } = JSON.parse(readFileSync(new URL("../../package.json", import.meta.url), "utf8"));
    return send({ name, version });
  }
  const { bytes, boards, trace } = await load(request);
  const runtime = flags.runtime ?? (command === "sweep" ? "official" : "moonbit");
  const left = await backend(runtime, bytes, trace);
  trace.sha256 ??= left.sha256;
  const { steps, ...selection } = trace;
  if (command === "session") return session(left, trace, flags);

  let report, witness;
  if (command === "inspect" || command === "replay") {
    const handled = [];
    const live = await replay(left, trace, { until: flags.until, visit: (_, value) => handled.push(value) });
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
