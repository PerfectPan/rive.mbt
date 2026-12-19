import { createCanvas, DOMMatrix, Image, ImageData, Path2D } from "@napi-rs/canvas";
import { resolveObjectURL } from "node:buffer";

const pending = new Set();

export async function flushOfficialImages() {
  while (pending.size) await Promise.all([...pending]);
}

export function installNodeCanvas({ blobOnly = false } = {}) {
  // Why: the Web SDK gives Image a browser blob URL. Passing its bytes directly
  // keeps a local blob out of the native decoder's path and URL handling.
  class ReferenceImage extends Image {
    set src(value) {
      const blob = typeof value === "string" && value.startsWith("blob:") && resolveObjectURL(value);
      if (!blob) {
        if (blobOnly) throw Error("Expected a local image blob");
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
}
