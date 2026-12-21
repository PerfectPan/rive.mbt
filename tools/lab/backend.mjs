import { createHash } from "node:crypto";
import { createBackend, playPrefix } from "../../packages/lab/session.mjs";
import { assetDigest } from "../../packages/lab/trace.mjs";
import { compileTarget } from "../../packages/lab/runtime/compiled.mjs";

let sdk;

export async function backend(runtime, bytes, trace) {
  if (runtime === "official") {
    // The Web SDK reads navigator.platform for keyboard shortcuts on Node 20.
    if (!("navigator" in globalThis)) {
      globalThis.navigator = { platform: process.platform === "win32" ? "Win32" : "" };
    }
    const { nodeOfficial } = await import("./official.mjs");
    if (!sdk) {
      const pending = nodeOfficial();
      sdk = pending;
      pending.catch(() => { if (sdk === pending) sdk = undefined; });
    }
    return createBackend(runtime, bytes, { official: await sdk });
  }
  if (runtime === "aot") {
    const { compile } = await import("../../packages/aot/compile.mjs");
    const { code } = await compile(bytes, compileTarget(trace));
    const module = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
    return createBackend(runtime, bytes, { compiled: { sha256: await assetDigest(bytes), module } });
  }
  return createBackend(runtime, bytes);
}

// Why: a fixed viewport makes pixel checks reproducible and bounds the work
// per sample even when an artboard declares enormous dimensions.
export function withFrames(engine, createCanvas) {
  return {
    ...engine,
    async open(trace) {
      const canvas = createCanvas(160, 100);
      const ctx = canvas.getContext("2d");
      const driver = await engine.open(trace, canvas);
      let pixels = null;
      return {
        ...driver,
        read() {
          const snapshot = driver.read();
          driver.draw();
          pixels = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
          return { ...snapshot, frame: createHash("sha256").update(pixels).digest("hex") };
        },
        framePixels() {
          if (!pixels) throw Error("Frame has not been read");
          return { width: canvas.width, height: canvas.height, rgba: pixels };
        },
      };
    },
  };
}

// Redraw both endpoints from fresh drivers on the exact supplied traces.
// The two drivers are disposed together on every exit path.
export async function captureFramePair(left, right, createCanvas, leftTrace, rightTrace) {
  let a, b;
  try {
    a = await withFrames(left, createCanvas).open(leftTrace);
    b = await withFrames(right, createCanvas).open(rightTrace);
    playPrefix(a, leftTrace.steps);
    const first = a.read();
    playPrefix(b, rightTrace.steps);
    const second = b.read();
    return {
      left: { frame: first.frame, ...a.framePixels() },
      right: { frame: second.frame, ...b.framePixels() },
    };
  } finally {
    try { b?.dispose(); } finally { a?.dispose(); }
  }
}
