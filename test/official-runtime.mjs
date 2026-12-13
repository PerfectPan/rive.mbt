// The official renderer and Canvas implementation are test-only. Importing
// the browser bundle never loads these packages.
import { createCanvas, DOMMatrix, Image, ImageData, Path2D } from "@napi-rs/canvas";
import init from "@rive-app/canvas-advanced";
import { readFileSync } from "node:fs";
let wasm;
export function official() {
  if (!wasm) {
    Object.assign(globalThis, {
      Path2D,
      DOMMatrix,
      Image,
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
    });
    const binary = new URL("rive.wasm", import.meta.resolve("@rive-app/canvas-advanced"));
    wasm = init({ wasmBinary: readFileSync(binary) });
  }
  return wasm;
}
