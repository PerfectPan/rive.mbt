import { once } from "node:events";
import { readFileSync, statSync, writeFileSync } from "node:fs";
import { MAX_TRACE_BYTES, parseTrace } from "../../lab/trace.mjs";

export function readBytes(file, limit) {
  const stat = statSync(file);
  if (!stat.isFile() || stat.size > limit) throw Error(`Expected a file up to ${limit / 1024 / 1024} MiB`);
  const data = readFileSync(file);
  if (data.length > limit) throw Error("File grew past the size limit");
  return data;
}

export function saveTrace(path, trace) {
  if (!path || !trace) return null;
  const data = JSON.stringify(parseTrace(trace)) + "\n";
  if (Buffer.byteLength(data) > MAX_TRACE_BYTES) throw Error("Recording exceeds 1 MiB");
  writeFileSync(path, data, { flag: "wx", mode: 0o600 });
  return path;
}

let remaining = 16 * 1024 * 1024;
export async function send(value) {
  const line = JSON.stringify(value) + "\n";
  remaining -= Buffer.byteLength(line);
  if (remaining < 0) throw Error("Output exceeds 16 MiB");
  if (!process.stdout.write(line)) await once(process.stdout, "drain");
}

export function failure(error) {
  process.exitCode = 2;
  const message = String(error?.message ?? error).slice(0, 2048);
  process.stderr.write(JSON.stringify({ error: message }) + "\n");
  return message;
}
