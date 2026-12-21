import * as v from "valibot";
import { replay } from "../../packages/lab/session.mjs";
import { MAX_TRACE_BYTES } from "../../packages/lab/trace.mjs";
import { failure, saveTrace, send } from "./io.mjs";

const queries = ["snapshot", "trace", "dispose"];
const query = v.strictObject({ op: v.picklist(queries) });
const branch = v.strictObject({ op: v.literal("branch"), until: v.number() });

async function* lines() {
  let pending = "", bytes = 0;
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) {
    bytes += Buffer.byteLength(chunk);
    if (bytes > MAX_TRACE_BYTES) throw Error("Session input exceeds 1 MiB");
    const parts = (pending + chunk).split("\n");
    pending = parts.pop();
    yield* parts;
  }
  if (pending) yield pending;
}

export async function session(backend, trace, { until, save }) {
  let current = await replay(backend, trace, { until });
  let position = until ?? trace.steps.length;
  let count = 0;
  async function restore(until) {
    const next = await replay(backend, current.trace(), { until });
    let snapshot;
    try {
      snapshot = next.driver.read();
    } catch (error) {
      next.dispose();
      throw error;
    }
    const previous = current;
    current = next;
    position = until;
    previous.dispose();
    return snapshot;
  }
  try {
    for await (const line of lines()) {
      if (++count > 4096) throw Error("Session exceeds 4096 requests");
      let result, closing = false;
      try {
        const request = JSON.parse(line);
        if (queries.includes(request?.op)) v.parse(query, request);
        switch (request?.op) {
          case "dispose":
            closing = true;
            result = { disposed: true, saved: save ? saveTrace(save, current.trace()) : null };
            break;
          case "trace":
            result = { trace: current.trace() };
            break;
          case "snapshot":
            result = { snapshot: current.driver.read() };
            break;
          case "branch": {
            const { until } = v.parse(branch, request);
            result = { snapshot: await restore(until) };
            break;
          }
          default: {
            const handled = current.record(request);
            try {
              result = { handled, snapshot: current.driver.read() };
            } catch (error) {
              // Why: dispatch can succeed even when a watched property disappears.
              await restore(position);
              throw error;
            }
            position++;
          }
        }
      } catch (error) {
        await send({ ok: false, position, error: failure(error) });
        if (closing) return;
        continue;
      }
      await send({ ok: true, position, ...result });
      if (closing) return;
    }
    if (save) saveTrace(save, current.trace());
  } finally {
    current.dispose();
  }
}
