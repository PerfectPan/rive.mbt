import { once } from "node:events";
import { closeSync, openSync, readFileSync, statSync, unlinkSync, writeFileSync } from "node:fs";
import { MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";

export function readBytes(file, limit) {
  const stat = statSync(file);
  if (!stat.isFile() || stat.size > limit) throw Error(`Expected a file up to ${limit / 1024 / 1024} MiB`);
  const data = readFileSync(file);
  if (data.length > limit) throw Error("File grew past the size limit");
  return data;
}

function writeNew(path, data) {
  const fd = openSync(path, "wx", 0o600);
  try {
    writeFileSync(fd, data);
    closeSync(fd);
  } catch (error) {
    try { closeSync(fd); } catch {}
    try { unlinkSync(path); } catch {}
    throw error;
  }
  return path;
}

function encodeTrace(trace) {
  const data = JSON.stringify(parseTrace(trace)) + "\n";
  if (Buffer.byteLength(data) > MAX_TRACE_BYTES) throw Error("Recording exceeds 1 MiB");
  return data;
}

export function saveTrace(path, trace) {
  if (!path || !trace) return null;
  return writeNew(path, encodeTrace(trace));
}

// Why: the witness and peer trace belong together. Validate both and roll
// back any file created here before reporting a failure, leaving existing
// files untouched and no partial pair behind.
export function saveTraces(entries) {
  const prepared = entries.map(({ path, trace }) => ({
    path,
    data: path && trace ? encodeTrace(trace) : null,
  }));
  const paths = prepared.filter(entry => entry.data).map(entry => entry.path);
  if (new Set(paths).size !== paths.length) throw Error("Save paths must be different files");
  const created = [];
  try {
    for (const { path, data } of prepared) {
      if (data) created.push(writeNew(path, data));
    }
  } catch (error) {
    const failed = [];
    for (const path of created.reverse()) {
      try { unlinkSync(path); } catch (cause) { failed.push(path + ": " + cause.message); }
    }
    if (failed.length) {
      throw new Error(error.message + "; could not remove " + failed.join(", "), { cause: error });
    }
    throw error;
  }
  return prepared.map(({ path, data }) => data ? path : null);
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
