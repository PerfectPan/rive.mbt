import init from "@rive-app/canvas-advanced";
import { openRivMessage } from "./error-copy.mjs";
import wasmBinary from "@rive-app/canvas-advanced/rive.wasm";
import { generate } from "../../packages/aot/source.mjs";
import { decodeBase64 } from "../../packages/host/asset.mjs";
import { Movie } from "../../packages/host/runtime.mjs";
import { assetDigest, parseTrace } from "../../packages/lab/trace.mjs";
import { compileTarget } from "../../packages/lab/runtime/compiled.mjs";
import { createBackend } from "../../packages/lab/session.mjs";
import { playbackFor } from "./timeline.mjs";

const prelude = LAB_PRELUDE;
let sdk;

export const titles = { moonbit: "MoonBit", official: "官方 SDK", aot: "AOT" };
export const examples = LAB_EXAMPLES.map(({ data, ...meta }) => ({
  ...meta, bytes: decodeBase64(data),
}));

export async function describeAsset(asset) {
  const { bytes } = asset;
  let movie;
  try {
    movie = new Movie(bytes);
  } catch (error) {
    throw Error(openRivMessage(error?.message || String(error)), { cause: error });
  }
  try {
    if (!movie.info.boards.length) {
      throw Error("这个 .riv 文件里没有画板，无法打开。请换用包含画板的文件。");
    }
    return { ...asset, sha256: await assetDigest(bytes), boards: movie.info.boards };
  } finally {
    movie.dispose();
  }
}

export function selection(asset, board = 0, mode = playbackFor(asset.boards[board])) {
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

// Workbench compiles the current selection without installing an AOT view or
// mutating the selected asset. The existing AOT runtime path stays separate.
export function compileAot(asset, trace) {
  if (asset.bytes.length > 1024 * 1024) {
    throw Error("文件超过 AOT 编译上限（1 MiB），请换用不超过 1 MiB 的 .riv 文件。");
  }
  const { board, machine, clip } = trace;
  const { contents, info } = generate(asset.bytes, compileTarget(trace), prelude);
  return { contents, info, mode: [board, machine, clip] };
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
