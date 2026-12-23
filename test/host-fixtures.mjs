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
