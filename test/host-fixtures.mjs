import { createCanvas } from "@napi-rs/canvas";
import { drawFrame } from "../packages/host/canvas.mjs";

export function renderFrame(movie, picture, fonts) {
  const w = Math.round(movie.board.width);
  const h = Math.round(movie.board.height);
  const ctx = createCanvas(w, h).getContext("2d");
  drawFrame(ctx, movie.board, picture, fonts);
  return { ctx, data: ctx.getImageData(0, 0, w, h).data, w, h };
}

export function pixelAt(source, x, y) {
  const ctx = source.getContext ? source.getContext("2d") : source;
  return Array.from(ctx.getImageData(x, y, 1, 1).data);
}

export function pixelDiff(a, b) {
  let diff = 0;
  for (let i = 0; i < a.length; i += 4) {
    if (
      Math.abs(a[i] - b[i]) > 8 ||
      Math.abs(a[i + 1] - b[i + 1]) > 8 ||
      Math.abs(a[i + 2] - b[i + 2]) > 8 ||
      Math.abs(a[i + 3] - b[i + 3]) > 8
    ) {
      diff++;
    }
  }
  return diff;
}

export function pointerMoveSteps(points) {
  return points.map(([x, y]) => ({
    dt: 0.016,
    update(_, movie, sm) {
      sm.pointerMove(x, y, 0);
      movie.pointerMove(x, y);
    },
  }));
}
