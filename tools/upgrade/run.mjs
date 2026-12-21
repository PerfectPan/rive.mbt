import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import * as v from "valibot";
import { checkedBytes } from "../../packages/lab/guard.mjs";
import { MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";
import { MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { readBytes, saveTrace } from "../lab/io.mjs";
import { installNodeCanvas } from "../lab/node-canvas.mjs";
import { compareLayout } from "./compare.mjs";
import { comparePointers } from "./pointer.mjs";
import { render } from "./render.mjs";

const index = v.pipe(v.string(), v.digits(), v.transform(Number), v.safeInteger());
const probe = process.argv[2];
const pointer = probe === "pointer";
const dimension = v.pipe(index, v.minValue(1), v.maxValue(32));
const request = v.object({
  base: v.pipe(v.string(), v.nonEmpty()),
  candidate: v.optional(v.pipe(v.string(), v.nonEmpty())),
  board: v.optional(index, "0"),
  ...(pointer ? {
    machine: v.optional(index, "0"),
    columns: v.optional(dimension, "16"), rows: v.optional(dimension, "8"),
    save: v.optional(v.pipe(v.string(), v.nonEmpty())),
    replay: v.optional(v.pipe(v.string(), v.nonEmpty())),
  } : {
    machine: v.optional(v.union([v.picklist(["none", "auto"]), index]), "auto"),
    limit: v.optional(v.pipe(index, v.minValue(1), v.maxValue(16)), "16"),
    offset: v.optional(index, "0"),
  }),
  steps: v.optional(v.pipe(
    v.string(), v.transform((raw) => "[" + raw + "]"), v.parseJson(),
    v.array(v.pipe(v.number(), v.minValue(0), v.maxValue(10))),
    v.minLength(1), v.maxLength(60), v.check((steps) => steps.reduce((a, b) => a + b, 0) <= 10),
  ), pointer ? "1" : "0," + 1 / 60),
});

async function sdk(directory) {
  const { version } = v.parse(v.object({
    name: v.literal("@rive-app/canvas-advanced"),
    version: v.pipe(v.string(), v.nonEmpty()),
  }), JSON.parse(readFileSync(join(directory, "package.json"), "utf8")));
  const { default: init } = await import(pathToFileURL(join(directory, "canvas_advanced.mjs")));
  const runtime = await init({ wasmBinary: readFileSync(join(directory, "rive.wasm")) });
  return { version, runtime };
}

async function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true, args: process.argv.slice(3),
    options: Object.fromEntries(Object.keys(request.entries).map((name) => [name, { type: "string" }])),
  });
  if (!["pointer", "layout"].includes(probe) || positionals.length !== 1 || !values.base) {
    throw Error("Expected layout|pointer <asset.riv> --base <local-sdk-dir>. See --help.");
  }
  const parsed = v.safeParse(request, values, { abortEarly: true });
  if (!parsed.success) {
    const issue = parsed.issues[0];
    throw Error("--" + v.getDotPath(issue) + " " + issue.message);
  }
  const { base, candidate, board, machine, steps, limit, offset, replay, save, columns, rows } = parsed.output;
  if (pointer && rows * columns > 512) throw Error("Expected at most 512 grid points");
  if (replay && Object.keys(values).some(k => !["base", "candidate", "replay"].includes(k))) {
    throw Error("Replay takes selection and timing only from the saved trace");
  }
  const saved = replay ? parseTrace(JSON.parse(readBytes(replay, MAX_TRACE_BYTES).toString("utf8"))) : undefined;
  if (saved && (!saved.sha256 || saved.machine < 0 || saved.watch.length ||
    !saved.steps.some(s => s.op.startsWith("pointer")) ||
    !saved.steps.every(s => ["advance", "pointerMove", "pointerUp", "pointerDown"].includes(s.op)))) {
    throw Error("Expected a saved pointer trace with an asset digest and a state machine");
  }
  const bytes = checkedBytes(readBytes(positionals[0], MAX_FILE_BYTES));

  installNodeCanvas({ blobOnly: true });
  globalThis.fetch = () => { throw Error("Network requests disabled"); };
  const before = await sdk(base);
  const after = await sdk(candidate ?? dirname(fileURLToPath(import.meta.resolve("@rive-app/canvas-advanced"))));
  if (pointer) {
    const report = await comparePointers(before, after, bytes, parsed.output, saved);
    saveTrace(save, report.witness?.trace);
    return { probe, base: before.version, candidate: after.version, ...report };
  }
  const options = { board, machine: machine === "none" ? null : machine, steps };
  const sample = async (input) => ({
    base: await render(before.runtime, input, options),
    candidate: await render(after.runtime, input, options),
  });
  const { status, ...report } = await compareLayout(bytes, sample, limit, offset);
  return { status, base: before.version, candidate: after.version, renderer: "Canvas 2D", ...report };
}

// Why: some SDK versions log capability warnings to stdout for every load.
// Preserve them once alongside the result, keeping stdout a single JSON value.
const warnings = new Set();
console.log = console.warn = console.error = (...parts) => {
  if (warnings.size < 16) warnings.add(parts.join(" ").slice(0, 512));
};
let report;
try {
  report = await main();
} catch (error) {
  report = { status: "error", error: String(error?.message ?? error) };
}
process.exitCode = report.status === "equal" ? 0 : report.status === "different" ? 1 : 2;
process.stdout.write(JSON.stringify({ ...report, warnings: [...warnings] }, null, 2) + "\n");
