import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { opened } from "../movie-scope.mjs";

export const labels = picture => picture.draws.filter(d => d.text).map(d => d.text.paragraphs
  .flatMap(p => p.lines).flatMap(l => l.segments).map(s => s.text).join(""));

export function boardIndex(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return idx;
}

export function scene(bytes, board, check) {
  using movie = opened(bytes);
  movie.select(board, -1, 0);
  movie.picture(0);
  check(movie);
}

export function withPair(bytes, run) {
  const m = new Movie(bytes), peer = new Movie(bytes);
  try {
    run(m, peer);
  } finally {
    m.dispose();
    peer.dispose();
  }
}

export function near(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 0.001, JSON.stringify({ actual, expected }));
}
