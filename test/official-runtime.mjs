// The official renderer and Canvas implementation are test-only. Importing
// the browser bundle never loads these packages.
import { createCanvas, DOMMatrix, Image, ImageData, Path2D } from "@napi-rs/canvas";
import init from "@rive-app/canvas-advanced";
import { readFileSync } from "node:fs";
import { resolveObjectURL } from "node:buffer";

let wasm;
const pending = new Set();

// The Web reference sets image.src to a browser blob URL. Node's canvas
// accepts the same bytes directly and does not require a network request.
class ReferenceImage extends Image {
  set src(value) {
    const blob = typeof value === "string" && value.startsWith("blob:") && resolveObjectURL(value);
    if (!blob) {
      super.src = value;
      return;
    }
    const task = blob.arrayBuffer().then(async (bytes) => {
      super.src = new Uint8Array(bytes);
      await this.decode?.();
    });
    pending.add(task);
    task.then(() => pending.delete(task), () => pending.delete(task));
  }
  get src() {
    return super.src;
  }
}

export async function flushOfficialImages() {
  while (pending.size) await Promise.all([...pending]);
}

export function official() {
  if (!wasm) {
    Object.assign(globalThis, {
      Path2D,
      DOMMatrix,
      Image: ReferenceImage,
      ImageData,
      window: globalThis,
      CSS: { supports: () => false },
      document: {
        createElement(tag) {
          if (tag === "canvas") return createCanvas(4, 4);
          throw Error("Unexpected reference DOM operation: " + tag);
        },
      },
      requestAnimationFrame: () => 1,
      cancelAnimationFrame: () => {},
    }, "navigator" in globalThis ? {} : {
      navigator: { platform: process.platform === "win32" ? "Win32" : "" },
    });
    const binary = new URL("rive.wasm", import.meta.resolve("@rive-app/canvas-advanced"));
    wasm = init({ wasmBinary: readFileSync(binary) });
  }
  return wasm;
}
