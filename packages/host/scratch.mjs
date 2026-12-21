export const MAX_SCRATCH_DIM = 2048;

export function createScratchCanvas(ctx, width, height) {
  try {
    if (typeof OffscreenCanvas === "function") return new OffscreenCanvas(width, height);
    if (typeof document !== "undefined" && document.createElement) {
      const canvas = document.createElement("canvas");
      canvas.width = width;
      canvas.height = height;
      return canvas;
    }
    // Why: a server-side Canvas can create a compatible target without a DOM.
    return new ctx.canvas.constructor(width, height);
  } catch {
    return null;
  }
}
