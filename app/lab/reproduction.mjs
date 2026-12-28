import * as v from "valibot";
import { encodeBase64, decodeBase64, MAX_FILE_BYTES } from "../../packages/host/asset.mjs";
import { MAX_TRACE_BYTES, parseTrace } from "../../packages/lab/trace.mjs";

const local = v.strictObject({
  name: v.pipe(v.string(), v.maxLength(1024)),
  bytes: v.pipe(v.string(), v.maxLength(4 * Math.ceil(MAX_FILE_BYTES / 3))),
});
const recording = v.strictObject({
  asset: v.union([v.string(), local]),
  runtime: v.picklist(["moonbit", "official", "aot"]),
  pair: v.boolean(),
  trace: v.unknown(),
});

export function checkedTrace(trace) {
  const encoded = JSON.stringify(trace);
  if (new TextEncoder().encode(encoded).length > MAX_TRACE_BYTES) throw Error("记录超过 1 MiB，请退回较早的步骤再导出。");
  return encoded;
}

// Use the pristine template, never a copy of the live DOM (which could
// contain other open files, inputs or extensions). JSON is inert script data.
export function packPage(template, program, { asset, runtime, pair, trace }) {
  checkedTrace(trace);
  const source = asset.id === "local" ? { name: asset.name, bytes: encodeBase64(asset.bytes) } : asset.id;
  const payload = JSON.stringify({ asset: source, runtime, pair, trace }).replaceAll("<", "\\u003c");
  return template.replace("/* SCRIPT */", () => program)
    .replace('id="recording">null', () => 'id="recording">' + payload);
}

export function unpackPage(raw, examples) {
  let parsed;
  try {
    parsed = v.parse(recording, raw);
  } catch (error) {
    throw Error("复现页内容不完整或格式不符，请重新保存复现页。", { cause: error });
  }
  const { asset, runtime, pair, trace } = parsed;
  const item = typeof asset === "string" ? examples.find(e => e.id === asset) : {
    id: "local", name: asset.name, bytes: decodeBase64(asset.bytes), topic: "复现文件",
  };
  if (!item || item.bytes.length > MAX_FILE_BYTES) {
    throw Error("无法读取复现页中的素材，请重新保存复现页。");
  }
  checkedTrace(trace);
  let log;
  try {
    log = parseTrace(trace);
  } catch (error) {
    throw Error("复现页里的操作记录格式不符，请重新保存复现页。", { cause: error });
  }
  if (!log.sha256) throw Error("复现页里的记录缺少文件摘要（SHA-256），请重新保存复现页。");
  return { item, runtime, pair, log };
}
