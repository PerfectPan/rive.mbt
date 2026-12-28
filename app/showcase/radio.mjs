// A single independent radio player for the #runtime tuning example. It draws
// only when tune() changes the real numeric input; there is no animation loop.
import { Movie } from "../../packages/host/runtime.mjs";
import { decodeBase64 } from "../../packages/host/asset.mjs";
import { drawFrame } from "../../packages/host/canvas.mjs";

const STEP_SECONDS = 1 / 60;

export function createRadio(canvas, radioBase64) {
  if (!canvas || typeof canvas.getContext !== "function") {
    throw TypeError("createRadio requires a canvas element");
  }
  if (typeof radioBase64 !== "string" || radioBase64.length === 0) {
    throw TypeError("createRadio requires the embedded radio sample");
  }
  const ctx = canvas.getContext("2d");
  if (!ctx) throw Error("Canvas 2D is unavailable");
  let movie;
  try {
    movie = new Movie(decodeBase64(radioBase64));
    movie.select(0, -1, 0);
  } catch (error) {
    movie?.dispose();
    throw error;
  }
  let disposed = false;
  function dispose() {
    if (disposed) return;
    disposed = true;
    movie?.dispose();
    movie = null;
  }
  function tune(mhz) {
    if (disposed) return;
    try {
      if (typeof mhz !== "number" || !Number.isFinite(mhz)) {
        throw TypeError("Radio frequency must be a finite number");
      }
      movie.input(0, mhz);
      movie.advance(STEP_SECONDS);
      drawFrame(ctx, movie.board, movie.picture());
    } catch (error) {
      dispose();
      throw error;
    }
  }
  return { tune, dispose };
}
