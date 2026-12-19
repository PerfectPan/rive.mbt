import init from "@rive-app/canvas-advanced";
import wasmBinary from "@rive-app/canvas-advanced/rive.wasm";
import { generate } from "../../aot/source.mjs";
import { decodeBase64 } from "../../web/asset.mjs";
import { Movie } from "../../web/runtime.mjs";
import { assetDigest, parseTrace } from "../trace.mjs";
import { compileTarget } from "../runtime/compiled.mjs";
import { createBackend } from "../session.mjs";

const prelude = LAB_PRELUDE;
let sdk;

export const titles = { moonbit: "MoonBit", official: "官方", aot: "AOT" };
export const examples = LAB_EXAMPLES.map(({ data, ...meta }) => ({
  ...meta, bytes: decodeBase64(data),
}));

function playback(board) {
  const machine = board.default_machine >= 0 ? board.default_machine : board.machines.length ? 0 : -1;
  const clip = machine === -1 && board.timelines.length ? 0 : -1;
  return { machine, clip };
}

export async function describeAsset(asset) {
  const { bytes } = asset;
  const movie = new Movie(bytes);
  try {
    if (!movie.info.boards.length) throw Error("文件没有画板");
    return { ...asset, sha256: await assetDigest(bytes), boards: movie.info.boards };
  } finally {
    movie.dispose();
  }
}

export function selection(asset, board = 0, mode = playback(asset.boards[board])) {
  const movie = new Movie(asset.bytes);
  try {
    if (mode.clip < 0 && mode.machine < 0) movie.selectStatic(board);
    else movie.select(board, mode.clip, mode.machine);
    const watch = movie.vmProperties()
      .filter(p => ["enum", "number", "boolean", "string"].includes(p.kind))
      .slice(0, 12).map(p => ({ path: p.name, kind: p.kind }));
    return parseTrace({ version: 1, sha256: asset.sha256, board, ...mode, watch, steps: [] });
  } finally {
    movie.dispose();
  }
}

export function checkSelection(asset, trace) {
  const b = asset.boards[trace.board];
  if (!b || trace.machine >= b.machines.length || trace.clip >= b.timelines.length) {
    throw Error("当前文件中没有记录指定的画板或播放模式");
  }
  if (trace.sha256 && trace.sha256 !== asset.sha256) throw Error("记录与当前文件的 SHA-256 不一致");
  trace.sha256 = asset.sha256;
}

async function compile(asset, trace) {
  const { board, machine, clip } = trace;
  if (!asset.artifact || ![board, machine, clip].every((v, i) => v === asset.artifact.mode[i])) {
    const { contents } = generate(asset.bytes, compileTarget(trace), prelude);
    // Only the local compiler can create this module. Neither .riv files nor
    // imported recordings can provide a JS source or a module URL.
    const blob = new Blob([contents], { type: "text/javascript" });
    const url = URL.createObjectURL(blob);
    try {
      const module = await import(url);
      asset.artifact = { module, blob, sha256: asset.sha256, mode: [board, machine, clip] };
    } finally {
      URL.revokeObjectURL(url);
    }
  }
  return asset.artifact;
}

export async function engineFor(runtime, asset, trace) {
  const options = {};
  if (runtime === "official") {
    sdk ??= init({ wasmBinary });
    options.official = await sdk;
  }
  if (runtime === "aot") options.compiled = await compile(asset, trace);
  return createBackend(runtime, asset.bytes, options);
}

export function download(name, blob) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}
